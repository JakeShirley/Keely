#!/usr/bin/env python3
"""Train and export Keely's quantized CIFG LSTM neural language model (KLM1).

Model architecture (inspired by Gboard's on-device CIFG LSTM):
  * Vocabulary: 12,000 words (0=<unk>, 1=<s>, 2=</s>, 3..11999=top words)
  * Embedding dim: 96 (tied input embedding and output projection)
  * Single-layer CIFG LSTM: hidden dim 512 (3 gates: f, g, o; input gate i = 1 - f)
  * Projection: hidden (512) -> embed (96) -> logits (12,000)
  * Quantization: symmetric per-row int8 weights + float32 scales (~2.4 MB)

Training data (downloaded on demand into .build/lmgen):
  * Tatoeba English sentences (CC BY 2.0 FR) — everyday English sentences
  * OPUS OpenSubtitles v2018 English sample — real spoken/conversational dialogue
  * Keely's Tools/dictgen/common_en_US.txt (kept in vocab) and
    Tools/dictgen/blocklist_en_US.txt (excluded from vocab)

Usage:
  py -3 Tools/lmgen/train_lm.py [--epochs 4] [--out Packages/KeyboardEngine/Sources/TextEngine/Resources/en_US.klm]
"""

import argparse
import bz2
import collections
import gzip
import math
import os
import re
import struct
import time
import unicodedata
import urllib.request
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
BUILD_DIR = REPO / ".build" / "lmgen"
DEFAULT_OUT = REPO / "Packages" / "KeyboardEngine" / "Sources" / "TextEngine" / "Resources" / "en_US.klm"
COMMON_WORDS_PATH = REPO / "Tools" / "dictgen" / "common_en_US.txt"
BLOCKLIST_PATH = REPO / "Tools" / "dictgen" / "blocklist_en_US.txt"

TATOEBA_URL = "https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2"
OPENSUB_URL = "https://object.pouta.csc.fi/OPUS-OpenSubtitles/v2018/mono/en.txt.gz"

KLM1_MAGIC = 0x314D4C4B  # "KLM1" little-endian
HEADER_SIZE = 64

UNK_ID = 0
BOS_ID = 1
EOS_ID = 2

WORD_RE = re.compile(r"[A-Za-z]+(?:['\u2019][A-Za-z]+)?")
SENT_SPLIT_RE = re.compile(r"[.!?\n]+")
TOM_MARY_RE = re.compile(r"\b(?:Tom|Mary)\b")

# Proper contractions / pronouns that should preserve capitalization in display form.
ALWAYS_CAP = {
    "i": "I", "i'm": "I'm", "i've": "I've", "i'll": "I'll", "i'd": "I'd",
    "monday": "Monday", "tuesday": "Tuesday", "wednesday": "Wednesday",
    "thursday": "Thursday", "friday": "Friday", "saturday": "Saturday", "sunday": "Sunday",
    "january": "January", "february": "February", "march": "March", "april": "April",
    "june": "June", "july": "July", "august": "August", "september": "September",
    "october": "October", "november": "November", "december": "December",
    "english": "English", "american": "American", "christmas": "Christmas",
    "ok": "OK", "tv": "TV",
}


def fold_key(word: str) -> bytes:
    """Matches Swift LexiconKey.fold: lowercase, drop apostrophes & diacritics."""
    out = bytearray()
    for ch in word:
        o = ord(ch)
        if o < 0x80:
            if o == 0x27:
                continue
            out.append(o + 0x20 if 0x41 <= o <= 0x5A else o)
        elif o in (0x2018, 0x2019):
            continue
        else:
            norm = unicodedata.normalize("NFKD", ch)
            for c in norm:
                if unicodedata.category(c) != "Mn":
                    out.extend(c.lower().encode("utf-8"))
    return bytes(out)


def read_list_file(path: Path) -> list[str]:
    if not path.exists():
        return []
    out = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line)
    return out


def download_corpora(opensub_lines: int) -> list[list[str]]:
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    sentences: list[list[str]] = []

    # 1. Tatoeba English sentences
    tatoeba_path = BUILD_DIR / "eng_sentences.tsv.bz2"
    if not tatoeba_path.exists():
        print(f"Downloading Tatoeba English sentences -> {tatoeba_path} ...", flush=True)
        tmp_path = tatoeba_path.with_suffix(tatoeba_path.suffix + ".tmp")
        try:
            urllib.request.urlretrieve(TATOEBA_URL, tmp_path)
            os.replace(tmp_path, tatoeba_path)
        except BaseException:
            tmp_path.unlink(missing_ok=True)
            raise
    print("Reading Tatoeba sentences ...", flush=True)
    with bz2.open(tatoeba_path, "rt", encoding="utf-8", errors="ignore") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3:
                continue
            text = parts[2].replace("\u2019", "'")
            # Tatoeba has >500k synthetic sentences (~25%) starring "Tom" and "Mary".
            if TOM_MARY_RE.search(text):
                continue
            for seg in SENT_SPLIT_RE.split(text):
                toks = WORD_RE.findall(seg)
                if 2 <= len(toks) <= 32:
                    sentences.append(toks)
    print(f"  Tatoeba sentences: {len(sentences):,}", flush=True)

    # 2. Streamed sample of OPUS OpenSubtitles English (conversational dialogue)
    sub_cache = BUILD_DIR / f"opensub_{opensub_lines}.txt"
    if not sub_cache.exists():
        print(f"Streaming {opensub_lines:,} lines from OPUS OpenSubtitles -> {sub_cache} ...", flush=True)
        tmp_sub = sub_cache.with_suffix(sub_cache.suffix + ".tmp")
        req = urllib.request.Request(OPENSUB_URL, headers={"User-Agent": "Keely-LMGen/1.0"})
        try:
            with urllib.request.urlopen(req, timeout=30) as resp, gzip.GzipFile(fileobj=resp) as gz, \
                    tmp_sub.open("w", encoding="utf-8") as out_f:
                count = 0
                for raw in gz:
                    line = raw.decode("utf-8", errors="ignore").strip()
                    if line:
                        out_f.write(line + "\n")
                        count += 1
                        if count >= opensub_lines:
                            break
            os.replace(tmp_sub, sub_cache)
        except BaseException:
            tmp_sub.unlink(missing_ok=True)
            raise
    print("Reading OpenSubtitles sample ...", flush=True)
    sub_count = 0
    with sub_cache.open("r", encoding="utf-8") as f:
        for line in f:
            text = line.replace("\u2019", "'")
            for seg in SENT_SPLIT_RE.split(text):
                toks = WORD_RE.findall(seg)
                if 2 <= len(toks) <= 32:
                    sentences.append(toks)
                    sub_count += 1
    print(f"  OpenSubtitles sentences: {sub_count:,} (total: {len(sentences):,})", flush=True)
    return sentences


def normalize_token(tok: str) -> str:
    low = tok.lower()
    if low in ALWAYS_CAP:
        return ALWAYS_CAP[low]
    return low


def build_vocab(sentences: list[list[str]], vocab_size: int) -> tuple[list[str], dict[bytes, int]]:
    blocklist = set(w.lower() for w in read_list_file(BLOCKLIST_PATH))
    common_words = read_list_file(COMMON_WORDS_PATH)

    counts: collections.Counter[str] = collections.Counter()
    for sent in sentences:
        for tok in sent:
            w = normalize_token(tok)
            if len(w) <= 20 and w.lower() not in blocklist:
                counts[w] += 1

    # Ensure Keely's curated chat words are eligible in the vocabulary.
    for w in common_words:
        w_clean = w.replace("\u2019", "'")
        if w_clean.lower() not in blocklist and WORD_RE.fullmatch(w_clean):
            counts[w_clean] = max(counts[w_clean], 500)

    vocab = ["<unk>", "<s>", "</s>"]
    folded_to_id: dict[bytes, int] = {}

    for word, _ in counts.most_common():
        if len(vocab) >= vocab_size:
            break
        fk = fold_key(word)
        if not fk or fk in folded_to_id:
            continue
        folded_to_id[fk] = len(vocab)
        vocab.append(word)

    print(f"Vocabulary built: {len(vocab):,} entries", flush=True)
    return vocab, folded_to_id


def encode_corpus(sentences: list[list[str]], folded_to_id: dict[bytes, int]) -> np.ndarray:
    ids = []
    for sent in sentences:
        ids.append(BOS_ID)
        for tok in sent:
            fk = fold_key(tok)
            ids.append(folded_to_id.get(fk, UNK_ID))
        ids.append(EOS_ID)
    arr = np.array(ids, dtype=np.int32)
    unk_rate = float(np.mean(arr == UNK_ID)) * 100.0
    print(f"Encoded tokens: {len(arr):,} (UNK rate: {unk_rate:.2f}%)", flush=True)
    return arr


class CIFGLSTM(nn.Module):
    """Single-layer Coupled Input-Forget Gate LSTM with tied embeddings."""

    def __init__(self, vocab_size: int, embed_dim: int = 96, hidden_dim: int = 512, dropout: float = 0.1):
        super().__init__()
        self.vocab_size = vocab_size
        self.embed_dim = embed_dim
        self.hidden_dim = hidden_dim

        self.embed = nn.Embedding(vocab_size, embed_dim)
        self.w_ih = nn.Linear(embed_dim, 3 * hidden_dim, bias=False)
        self.w_hh = nn.Linear(hidden_dim, 3 * hidden_dim, bias=False)
        self.b_h = nn.Parameter(torch.zeros(3 * hidden_dim))
        self.proj = nn.Linear(hidden_dim, embed_dim, bias=True)
        self.b_out = nn.Parameter(torch.zeros(vocab_size))
        self.drop = nn.Dropout(dropout)

        nn.init.uniform_(self.embed.weight, -0.1, 0.1)
        nn.init.xavier_uniform_(self.w_ih.weight)
        nn.init.orthogonal_(self.w_hh.weight)
        nn.init.xavier_uniform_(self.proj.weight)
        with torch.no_grad():
            self.b_h[:hidden_dim].fill_(1.0)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        B, T = x.shape
        emb = self.drop(self.embed(x))  # [B, T, E]
        ih = self.w_ih(emb) + self.b_h  # [B, T, 3H]

        h = emb.new_zeros((B, self.hidden_dim))
        c = emb.new_zeros((B, self.hidden_dim))
        outputs = []
        H = self.hidden_dim
        for t in range(T):
            gates = ih[:, t, :] + self.w_hh(h)
            f = torch.sigmoid(gates[:, :H])
            g = torch.tanh(gates[:, H:2 * H])
            o = torch.sigmoid(gates[:, 2 * H:])
            c = f * c + (1.0 - f) * g
            h = o * torch.tanh(c)
            outputs.append(h)

        out = self.drop(torch.stack(outputs, dim=1))  # [B, T, H]
        p = self.proj(out)  # [B, T, E]
        logits = F.linear(p, self.embed.weight, self.b_out)  # [B, T, V]
        return logits


def quantize_rowwise_int8(tensor: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Symmetric per-row int8 quantization: float ~= int8 * scale."""
    assert tensor.ndim == 2
    max_abs = np.max(np.abs(tensor), axis=1).astype(np.float32)
    scales = np.where(max_abs > 1e-8, max_abs / 127.0, 1.0).astype(np.float32)
    q = np.clip(np.round(tensor / scales[:, None]), -127, 127).astype(np.int8)
    return scales, q


def align4(buf: bytearray) -> None:
    rem = len(buf) % 4
    if rem:
        buf.extend(b"\x00" * (4 - rem))


def write_klm1(model: CIFGLSTM, vocab: list[str], out_path: Path) -> None:
    V = len(vocab)
    E = model.embed_dim
    H = model.hidden_dim

    strings = bytearray()
    vocab_table = bytearray()
    folded_entries: list[tuple[bytes, int]] = []

    for vid, word in enumerate(vocab):
        w_bytes = word.encode("utf-8")
        off = len(strings)
        strings.extend(w_bytes)
        vocab_table.extend(struct.pack("<IHH", off, len(w_bytes), 0))
        fk = fold_key(word) if vid >= 3 else word.encode("utf-8")
        folded_entries.append((fk, vid))

    folded_entries.sort(key=lambda pair: pair[0])
    folded_index = bytearray()
    for fk, vid in folded_entries:
        off = len(strings)
        strings.extend(fk)
        folded_index.extend(struct.pack("<IHH", off, len(fk), vid))

    buf = bytearray(HEADER_SIZE)
    vocab_table_off = len(buf)
    buf.extend(vocab_table)
    align4(buf)

    folded_index_off = len(buf)
    buf.extend(folded_index)
    align4(buf)

    strings_off = len(buf)
    buf.extend(strings)
    strings_len = len(strings)
    while len(buf) % 16 != 0:
        buf.append(0)

    weights_off = len(buf)

    sd = {k: v.detach().cpu().float().numpy() for k, v in model.state_dict().items()}

    def append_qmat(mat: np.ndarray) -> None:
        scales, q = quantize_rowwise_int8(mat)
        buf.extend(scales.astype("<f4").tobytes())
        buf.extend(q.tobytes())
        align4(buf)

    def append_f32(vec: np.ndarray) -> None:
        buf.extend(vec.astype("<f4").tobytes())
        align4(buf)

    append_qmat(sd["embed.weight"])    # [V, E]
    append_qmat(sd["w_ih.weight"])     # [3H, E]
    append_qmat(sd["w_hh.weight"])     # [3H, H]
    append_f32(sd["b_h"])              # [3H]
    append_qmat(sd["proj.weight"])     # [E, H]
    append_f32(sd["proj.bias"])        # [E]
    append_f32(sd["b_out"])            # [V]

    header = struct.pack(
        "<10I24x",
        KLM1_MAGIC,
        1,  # version
        V,
        E,
        H,
        vocab_table_off,
        folded_index_off,
        strings_off,
        strings_len,
        weights_off,
    )
    buf[:HEADER_SIZE] = header

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(buf)
    print(f"Wrote {out_path} ({len(buf):,} bytes, {len(buf) / (1024 * 1024):.2f} MB)", flush=True)


def verify_klm1(path: Path, model: CIFGLSTM) -> None:
    """Reference KLM1 reader & quantized forward pass parity check."""
    data = path.read_bytes()
    magic, ver, V, E, H, vt_off, fi_off, s_off, s_len, w_off = struct.unpack_from("<10I", data, 0)
    assert magic == KLM1_MAGIC and ver == 1

    vocab = []
    for i in range(V):
        off, length, _ = struct.unpack_from("<IHH", data, vt_off + i * 8)
        vocab.append(data[s_off + off:s_off + off + length].decode("utf-8"))

    folded = {}
    for i in range(V):
        off, length, vid = struct.unpack_from("<IHH", data, fi_off + i * 8)
        folded[data[s_off + off:s_off + off + length]] = vid

    pos = w_off

    def read_qmat(rows: int, cols: int) -> np.ndarray:
        nonlocal pos
        scales = np.frombuffer(data, dtype="<f4", count=rows, offset=pos)
        pos += rows * 4
        q = np.frombuffer(data, dtype=np.int8, count=rows * cols, offset=pos).reshape(rows, cols)
        pos += rows * cols
        if pos % 4:
            pos += 4 - (pos % 4)
        return q.astype(np.float32) * scales[:, None]

    def read_f32(n: int) -> np.ndarray:
        nonlocal pos
        v = np.frombuffer(data, dtype="<f4", count=n, offset=pos).copy()
        pos += n * 4
        if pos % 4:
            pos += 4 - (pos % 4)
        return v

    emb = read_qmat(V, E)
    w_ih = read_qmat(3 * H, E)
    w_hh = read_qmat(3 * H, H)
    b_h = read_f32(3 * H)
    w_proj = read_qmat(E, H)
    b_proj = read_f32(E)
    b_out = read_f32(V)
    assert pos == len(data), f"trailing bytes: {pos} != {len(data)}"

    def predict(words: list[str], top_k: int = 5):
        toks = [BOS_ID] + [folded.get(fold_key(w), UNK_ID) for w in words]
        h = np.zeros(H, dtype=np.float32)
        c = np.zeros(H, dtype=np.float32)
        for tid in toks:
            x = emb[tid]
            z = b_h + w_ih @ x + w_hh @ h
            f = 1.0 / (1.0 + np.exp(-z[:H]))
            g = np.tanh(z[H:2 * H])
            o = 1.0 / (1.0 + np.exp(-z[2 * H:]))
            c = f * c + (1.0 - f) * g
            h = o * np.tanh(c)
        p = b_proj + w_proj @ h
        logits = b_out + emb @ p
        logits = logits - np.max(logits)
        log_probs = logits - np.log(np.sum(np.exp(logits)))
        log_probs[:3] = -1e9
        top = np.argsort(-log_probs)[:top_k]
        return [(vocab[i], float(log_probs[i])) for i in top], log_probs

    prompts = [
        [],
        ["I", "am", "on", "my"],
        ["see", "you"],
        ["let", "me"],
        ["how", "are"],
        ["what", "do", "you"],
        ["thank"],
        ["I", "don't", "know", "what"],
        ["are", "you", "going", "to"],
        ["sounds"],
    ]
    model.eval()
    device = next(model.parameters()).device
    max_diff = 0.0
    print("\nSample predictions from quantized KLM1:", flush=True)
    for words in prompts:
        preds, q_lp = predict(words)
        toks = [BOS_ID] + [folded.get(fold_key(w), UNK_ID) for w in words]
        with torch.no_grad():
            t_logits = model(torch.tensor([toks], dtype=torch.long, device=device))[0, -1]
            t_lp = F.log_softmax(t_logits, dim=-1).cpu().numpy()
            t_lp[:3] = -1e9
        diff = float(np.max(np.abs(q_lp[3:] - t_lp[3:])))
        max_diff = max(max_diff, diff)
        label = " ".join(words) if words else "<sentence start>"
        print(f"  {label:28s} -> {[w for w, _ in preds]}", flush=True)
    print(f"Max float32 vs int8 log-prob diff: {max_diff:.4f}", flush=True)


def train(args):
    torch.manual_seed(42)
    np.random.seed(42)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Training on: {device}", flush=True)

    sentences = download_corpora(args.opensub_lines)
    rng = np.random.default_rng(42)
    perm = rng.permutation(len(sentences))
    sentences = [sentences[i] for i in perm]

    vocab, folded_to_id = build_vocab(sentences, args.vocab_size)
    tokens = encode_corpus(sentences, folded_to_id)

    split = int(len(tokens) * 0.98)
    train_toks = tokens[:split]
    val_toks = tokens[split:]

    def make_batches(arr: np.ndarray, batch_size: int, seq_len: int):
        usable = (len(arr) - 1) // (batch_size * seq_len) * (batch_size * seq_len)
        x = arr[:usable].reshape(batch_size, -1)
        y = arr[1:usable + 1].reshape(batch_size, -1)
        return x, y

    train_x, train_y = make_batches(train_toks, args.batch_size, args.seq_len)
    val_x, val_y = make_batches(val_toks, args.batch_size, args.seq_len)
    n_steps = train_x.shape[1] // args.seq_len
    n_val_steps = max(1, val_x.shape[1] // args.seq_len)
    print(f"Train steps/epoch: {n_steps:,}, Val steps: {n_val_steps:,}", flush=True)

    model = CIFGLSTM(len(vocab), args.embed_dim, args.hidden_dim, dropout=0.1).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(f"Model parameters: {n_params:,}", flush=True)

    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs * n_steps)
    scaler = torch.amp.GradScaler("cuda", enabled=(device.type == "cuda"))

    best_val = float("inf")
    best_state = None

    for epoch in range(1, args.epochs + 1):
        t0 = time.time()
        model.train()
        total_loss = 0.0
        for step in range(n_steps):
            s = step * args.seq_len
            bx = torch.from_numpy(train_x[:, s:s + args.seq_len]).long().to(device, non_blocking=True)
            by = torch.from_numpy(train_y[:, s:s + args.seq_len]).long().to(device, non_blocking=True)

            optimizer.zero_grad(set_to_none=True)
            with torch.amp.autocast("cuda", enabled=(device.type == "cuda")):
                logits = model(bx)
                loss = F.cross_entropy(logits.reshape(-1, len(vocab)), by.reshape(-1), ignore_index=UNK_ID)
            scaler.scale(loss).backward()
            scaler.unscale_(optimizer)
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            scaler.step(optimizer)
            scaler.update()
            scheduler.step()
            total_loss += float(loss.item())

        model.eval()
        val_loss = 0.0
        with torch.no_grad():
            for step in range(n_val_steps):
                s = step * args.seq_len
                bx = torch.from_numpy(val_x[:, s:s + args.seq_len]).long().to(device)
                by = torch.from_numpy(val_y[:, s:s + args.seq_len]).long().to(device)
                with torch.amp.autocast("cuda", enabled=(device.type == "cuda")):
                    logits = model(bx)
                    loss = F.cross_entropy(logits.reshape(-1, len(vocab)), by.reshape(-1), ignore_index=UNK_ID)
                val_loss += float(loss.item())

        tr = total_loss / n_steps
        vl = val_loss / n_val_steps
        dt = time.time() - t0
        print(f"Epoch {epoch}/{args.epochs} ({dt:.1f}s) train_loss={tr:.3f} (ppl={math.exp(tr):.1f}) val_loss={vl:.3f} (ppl={math.exp(vl):.1f})", flush=True)
        if vl < best_val:
            best_val = vl
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    if best_state is not None:
        model.load_state_dict(best_state)
    out_path = Path(args.out)
    write_klm1(model, vocab, out_path)
    verify_klm1(out_path, model)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--vocab-size", type=int, default=12000)
    p.add_argument("--embed-dim", type=int, default=96)
    p.add_argument("--hidden-dim", type=int, default=512)
    p.add_argument("--opensub-lines", type=int, default=1_500_000)
    p.add_argument("--batch-size", type=int, default=256)
    p.add_argument("--seq-len", type=int, default=32)
    p.add_argument("--epochs", type=int, default=4)
    p.add_argument("--lr", type=float, default=3e-3)
    p.add_argument("--out", type=str, default=str(DEFAULT_OUT))
    train(p.parse_args())

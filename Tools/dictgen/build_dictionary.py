#!/usr/bin/env python3
"""Build the en-US lexicon resources for TextEngine.

Sources:
  * Helium314/aosp-dictionaries `main_en_US__experimental` word list
    (https://codeberg.org/Helium314/aosp-dictionaries). About 280k words with
    frequencies and next-word data, derived from the Leipzig Corpora
    Collection (CC BY 4.0). See THIRD_PARTY_NOTICES.txt for attribution and
    the open question about the compiled list's license.
  * Hand-authored overlays in this folder:
      common_en_US.txt   chat words, ranked (adds missing ones like "lol" and
                         keeps them high)
      bigrams_en_US.txt  common next-word pairs; the Helium list leaves out the
                         most frequent words as next words ("thank" -> "you",
                         "going" -> "to") and has no sentence-start data
      blocklist_en_US.txt never-suggest words (plus the list's
                         possibly_offensive flags)

Intermediate TSVs (UTF-8, tab separated) in .build/dictgen:
  en_US.words.tsv     word<TAB>freq(1-65535)
  en_US.bigrams.tsv   prev<TAB>next<TAB>weight(1-100)
Shipped in Sources/TextEngine/Resources:
  en_US.klx           memory-mapped binary compiled by `klx-compile`
                      (TextEngine/LexiconBuilder.swift), so the keyboard
                      never compiles on device
  en_US.blocklist.txt one lowercase word per line

The list's `f` (15-254) is a linear rescaling of ln(corpus count); it is
mapped to freq = exp(f * ln(65535) / 254) so the engine's ln(freq) keeps the
relative spacing.

Usage: build_dictionary.py [--wordlist FILE] [--out DIR]
"""

import argparse
import math
import os
import re
import subprocess
import sys
import urllib.request

WORDLIST_URL = ("https://codeberg.org/Helium314/aosp-dictionaries/raw/branch/main/"
                "wordlists/main_en_US__experimental.combined")
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
DEFAULT_OUT = os.path.join(REPO, "Packages", "KeyboardEngine", "Sources", "TextEngine", "Resources")

F_SCALE = math.log(65535) / 254
WORD_RE = re.compile(r"^ word=([^,]+),f=(\d+)(.*)$")
BIGRAM_RE = re.compile(r"^  bigram=([^,]+),f=(\d+)")
# Typed without an apostrophe these are almost always the contraction; demote
# so autocorrect prefers "can't" over "cant".
DEMOTE = ("cant", "wont", "dont", "didnt", "doesnt", "isnt", "wasnt", "arent", "werent",
          "couldnt", "shouldnt", "wouldnt", "hasnt", "havent", "hadnt", "ive", "youre", "theyre")


def read_lines(path):
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if line and not line.startswith("#"):
                yield line


def acceptable(word):
    return 0 < len(word) <= 24 and not any(ch.isdigit() or ch in " ./&_" for ch in word)


def freq_from_f(f):
    return max(1, min(65535, round(math.exp(f * F_SCALE))))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--wordlist", help="path to main_en_US__experimental.combined (downloaded if omitted)")
    ap.add_argument("--out", default=DEFAULT_OUT)
    args = ap.parse_args()

    path = args.wordlist
    if not path:
        path = os.path.join(REPO, ".build", "dictgen", "main_en_US__experimental.combined")
        if not os.path.exists(path):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            print(f"Downloading {WORDLIST_URL}", file=sys.stderr)
            urllib.request.urlretrieve(WORDLIST_URL, path)

    freq = {}
    next_words = {}  # prev -> [next, ...] in rank order
    offensive = set()
    current = None
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.rstrip("\n")
            m = WORD_RE.match(line)
            if m:
                word, f, attrs = m.group(1), int(m.group(2)), m.group(3)
                current = None
                if "not_a_word=true" in attrs or not acceptable(word):
                    continue
                if "possibly_offensive=true" in attrs and word == word.lower():
                    offensive.add(word)
                freq[word] = max(freq.get(word, 0), freq_from_f(f))
                current = word
                continue
            b = BIGRAM_RE.match(line)
            if b and current and acceptable(b.group(1)):
                next_words.setdefault(current, []).append(b.group(1))

    # Curated chat ranking: add missing words and raise common ones.
    lower_index = {}
    for w in freq:
        lower_index.setdefault(w.lower(), []).append(w)
    seen = set()
    for rank, word in enumerate(read_lines(os.path.join(HERE, "common_en_US.txt"))):
        key = word.lower()
        if key in seen:
            continue
        seen.add(key)
        floor = freq_from_f(max(150, 225 - rank * 0.25))
        for v in lower_index.get(key, []):
            if v != word:
                freq.pop(v, None)  # prefer the curated casing ("I", "I'm")
        freq[word] = max(freq.get(word, 0), floor)

    for w in DEMOTE:
        if w in freq:
            freq[w] = min(freq[w], freq_from_f(60))

    # Next words: hand-written pairs first (weights 1-100), then the list's
    # ranked pairs with Zipf-like weights 60, 30, 20, ...
    bigrams = {}
    for line in read_lines(os.path.join(HERE, "bigrams_en_US.txt")):
        parts = line.split("\t")
        if len(parts) == 3:
            prev = parts[0] if parts[0] == "<s>" else parts[0].lower()
            bigrams[(prev, parts[1])] = max(bigrams.get((prev, parts[1]), 0), 40 + int(parts[2]) * 60 // 100)
    for prev, nexts in next_words.items():
        for rank, nxt in enumerate(nexts, start=1):
            if nxt not in freq:
                continue
            key = (prev.lower(), nxt)
            bigrams[key] = max(bigrams.get(key, 0), max(1, 60 // rank))

    os.makedirs(args.out, exist_ok=True)
    tsv_dir = os.path.join(REPO, ".build", "dictgen")
    os.makedirs(tsv_dir, exist_ok=True)
    words_tsv = os.path.join(tsv_dir, "en_US.words.tsv")
    bigrams_tsv = os.path.join(tsv_dir, "en_US.bigrams.tsv")
    with open(words_tsv, "w", encoding="utf-8") as f:
        for word, value in sorted(freq.items(), key=lambda kv: (-kv[1], kv[0])):
            f.write(f"{word}\t{value}\n")
    with open(bigrams_tsv, "w", encoding="utf-8") as f:
        for (prev, nxt), weight in sorted(bigrams.items(), key=lambda kv: (kv[0][0], -kv[1], kv[0][1])):
            f.write(f"{prev}\t{nxt}\t{min(100, weight)}\n")
    block = set(w.lower() for w in read_lines(os.path.join(HERE, "blocklist_en_US.txt"))) | offensive
    with open(os.path.join(args.out, "en_US.blocklist.txt"), "w", encoding="utf-8") as f:
        for w in sorted(block):
            f.write(w + "\n")
    print(f"Wrote {len(freq)} words, {len(bigrams)} next-word pairs, {len(block)} blocked words", file=sys.stderr)
    klx = os.path.join(args.out, "en_US.klx")
    if not os.path.exists(klx):
        open(klx, "wb").close()  # the package lists it as a resource; build needs it present
    subprocess.run(["swift", "run", "-c", "release", "--package-path", os.path.join(REPO, "Packages", "KeyboardEngine"),
                    "klx-compile", words_tsv, bigrams_tsv, os.path.join(args.out, "en_US.klx")], check=True)


if __name__ == "__main__":
    main()

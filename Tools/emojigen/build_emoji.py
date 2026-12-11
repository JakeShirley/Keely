#!/usr/bin/env python3
"""Build EmojiKit's emoji table from Unicode data.

Sources (Unicode License v3, permissive; see THIRD_PARTY_NOTICES.txt):
  * https://unicode.org/Public/emoji/<ver>/emoji-test.txt  (order, groups, versions)
  * CLDR common/annotations/en.xml + annotationsDerived/en.xml (names, keywords)

Output: <out>/emoji_en.tsv with lines
  category<TAB>emoji<TAB>name<TAB>keyword|keyword...<TAB>skinTones(0/1)

Categories follow the keyboard's tabs: smileys, nature, food, activity,
travel, objects, symbols, flags. ("People & Body" folds into smileys, like the
reference keyboard.) Only fully-qualified emoji up to --max-version are kept
so that every glyph renders on the minimum supported iOS (26.0 => Emoji 16.0).

Usage: build_emoji.py [--emoji-version 16.0] [--max-version 16.0] [--out DIR]
"""

import argparse
import os
import re
import sys
import urllib.request
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
DEFAULT_OUT = os.path.join(REPO, "Packages", "KeyboardEngine", "Sources", "EmojiKit", "Resources")
CLDR_TAG = "release-46"
CLDR_BASE = f"https://raw.githubusercontent.com/unicode-org/cldr/{CLDR_TAG}/common"

GROUP_TO_CATEGORY = {
    "Smileys & Emotion": "smileys",
    "People & Body": "smileys",
    "Animals & Nature": "nature",
    "Food & Drink": "food",
    "Activities": "activity",
    "Travel & Places": "travel",
    "Objects": "objects",
    "Symbols": "symbols",
    "Flags": "flags",
}
SKIN_TONES = ["\U0001F3FB", "\U0001F3FC", "\U0001F3FD", "\U0001F3FE", "\U0001F3FF"]
LINE_RE = re.compile(r"^([0-9A-F ]+?)\s*;\s*fully-qualified\s*#\s*(\S+)\s+E(\d+\.\d+)\s+(.*)$")


def fetch(url, cache):
    path = os.path.join(cache, re.sub(r"[^A-Za-z0-9.]+", "_", url))
    if not os.path.exists(path):
        print(f"Downloading {url}", file=sys.stderr)
        os.makedirs(cache, exist_ok=True)
        with open(path, "wb") as f:
            f.write(urllib.request.urlopen(url).read())
    with open(path, encoding="utf-8") as f:
        return f.read()


def load_annotations(xml_text, into):
    root = ET.fromstring(xml_text)
    for node in root.iter("annotation"):
        cp = node.get("cp")
        text = (node.text or "").strip()
        entry = into.setdefault(cp, {"name": None, "keywords": []})
        if node.get("type") == "tts":
            entry["name"] = entry["name"] or text
        else:
            for kw in text.split("|"):
                kw = kw.strip()
                if kw and kw not in entry["keywords"]:
                    entry["keywords"].append(kw)


def strip_fe0f(s):
    return s.replace("\uFE0F", "")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--emoji-version", default="16.0")
    ap.add_argument("--max-version", type=float, default=16.0)
    ap.add_argument("--out", default=DEFAULT_OUT)
    args = ap.parse_args()
    cache = os.path.join(REPO, ".build", "emoji-cache")

    test = fetch(f"https://unicode.org/Public/emoji/{args.emoji_version}/emoji-test.txt", cache)
    ann = {}
    load_annotations(fetch(f"{CLDR_BASE}/annotations/en.xml", cache), ann)
    load_annotations(fetch(f"{CLDR_BASE}/annotationsDerived/en.xml", cache), ann)

    rows = []
    index = {}
    group = None
    for line in test.splitlines():
        if line.startswith("# group:"):
            group = line.split(":", 1)[1].strip()
            continue
        m = LINE_RE.match(line)
        if not m or group not in GROUP_TO_CATEGORY:
            continue
        emoji, version, fallback_name = m.group(2), float(m.group(3)), m.group(4).strip()
        if version > args.max_version:
            continue
        if any(t in emoji for t in SKIN_TONES):
            # Mark the base (tone removed) as tone-capable instead of listing variants.
            base = emoji
            for t in SKIN_TONES:
                base = base.replace(t, "")
            key = strip_fe0f(base)
            if key in index and sum(emoji.count(t) for t in SKIN_TONES) == 1:
                rows[index[key]][4] = 1
            continue
        a = ann.get(emoji) or ann.get(strip_fe0f(emoji)) or {"name": None, "keywords": []}
        name = a["name"] or fallback_name
        keywords = [k for k in a["keywords"] if k.lower() != name.lower()]
        index[strip_fe0f(emoji)] = len(rows)
        rows.append([GROUP_TO_CATEGORY[group], emoji, name, "|".join(keywords), 0])

    os.makedirs(args.out, exist_ok=True)
    out = os.path.join(args.out, "emoji_en.tsv")
    with open(out, "w", encoding="utf-8") as f:
        for cat, emoji, name, kws, tones in rows:
            f.write(f"{cat}\t{emoji}\t{name}\t{kws}\t{tones}\n")
    print(f"Wrote {len(rows)} emoji to {out}", file=sys.stderr)


if __name__ == "__main__":
    main()

"""US place names for the en-US lexicon and the nearby-places index.

All sources are US Government works in the public domain:
  * Census Bureau 2020 Gazetteer files (places and counties): names and
    internal points.
  * Census Bureau Vintage 2024 population estimates (sub-est2024.csv):
    populations of incorporated places and counties.
  * USGS Geographic Names Information System (GNIS) Domestic Names:
    unincorporated communities, neighborhoods and natural features
    (rivers, lakes, mountains, passes, ...).

Multi-word names are split into words ("Snoqualmie Pass" -> "Snoqualmie").
Words that are ordinary English words in the base list ("Fall", "City",
"Pass") are dropped, so only the distinctive part of a name is kept.

Two outputs:
  * `klx_words`: notable place words missing from the base list, with a
    deliberately low frequency so they are recognized, capitalized and
    completed but rarely win an autocorrection on their own.
  * the nearby index (`write_index`, format "KPL1", read by
    PlaceKit/PlaceIndex.swift): every place word with a location and an
    importance, used by the app to boost names near the user.
"""

import math
import os
import re
import struct
import sys
import unicodedata
import urllib.request
import zipfile

GAZ_BASE = "https://www2.census.gov/geo/docs/maps-data/data/gazetteer/2020_Gazetteer/"
SOURCES = {
    "2020_Gaz_place_national.txt": GAZ_BASE + "2020_Gaz_place_national.zip",
    "2020_Gaz_counties_national.txt": GAZ_BASE + "2020_Gaz_counties_national.zip",
    "sub-est2024.csv": "https://www2.census.gov/programs-surveys/popest/datasets/2020-2024/cities/totals/sub-est2024.csv",
    "DomesticNames_National.txt": "https://prd-tnm.s3.amazonaws.com/StagedProducts/GeographicNames/"
                                  "DomesticNames/DomesticNames_National_Text.zip",
}

# GNIS classes kept, with the population-equivalent used as their importance.
FEATURE_WEIGHT = {
    "Populated Place": 300,
    "Range": 3000, "Glacier": 1500, "Sea": 3000,
    "Falls": 800, "Gap": 800, "Summit": 300, "Lake": 300, "Reservoir": 300,
    "Stream": 300, "Island": 400, "Bay": 400, "Cape": 300, "Valley": 300,
    "Basin": 300, "Beach": 300, "Rapids": 300, "Channel": 300, "Crater": 500,
    "Arch": 300, "Pillar": 300, "Ridge": 200,
}
CDP_POPULATION = 1500  # CDPs have no population in the estimates file
KIND_PLACE, KIND_COUNTY, KIND_FEATURE = 0, 1, 2

TOKEN_RE = re.compile(r"[^\W\d_][^\W\d_']*(?:'[^\W\d_]+)?")
MIN_LENGTH = 4
# A place word is left out of the lexicon when it is one typo away from a
# word at least this frequent (raw lexicon frequency): typing that word's
# typo must still autocorrect rather than become a "known" place name.
COMMON_WORD_FREQ = 30
# Lexicon place words need this importance (log10 of population or
# population-equivalent, plus a bonus for names shared by several features).
LEXICON_MIN_IMPORTANCE = 2.7
MAX_IMPORTANCE = 7.0


def fetch(cache_dir):
    paths = {}
    for name, url in SOURCES.items():
        path = os.path.join(cache_dir, name)
        if not os.path.exists(path):
            target = path + (".zip" if url.endswith(".zip") else "")
            print(f"Downloading {url}", file=sys.stderr)
            urllib.request.urlretrieve(url, target)
            if url.endswith(".zip"):
                with zipfile.ZipFile(target) as z:
                    member = next(m for m in z.namelist() if m.endswith(name))
                    with z.open(member) as src, open(path, "wb") as dst:
                        dst.write(src.read())
                os.remove(target)
        paths[name] = path
    return paths


def fold(word):
    return "".join(c for c in unicodedata.normalize("NFKD", word.lower()) if c.isascii() and c.isalpha())


def tokens(name):
    for t in TOKEN_RE.findall(name):
        letters = t.replace("'", "")
        if len(letters) < MIN_LENGTH or not t[0].isupper() or letters.isupper():
            continue
        yield t


def read_populations(path):
    """(state fips, place or county fips, kind) -> population."""
    pops = {}
    with open(path, encoding="latin-1") as f:
        header = f.readline().strip().split(",")
        col = {h: i for i, h in enumerate(header)}
        for line in f:
            r = line.rstrip("\n").split(",")
            try:
                pop = int(r[col["POPESTIMATE2024"]])
            except ValueError:
                continue
            if r[col["SUMLEV"]] == "162":
                pops[(r[col["STATE"]], r[col["PLACE"]], KIND_PLACE)] = pop
            elif r[col["SUMLEV"]] == "050":
                pops[(r[col["STATE"]], r[col["COUNTY"]], KIND_COUNTY)] = pop
    return pops


def read_gazetteer(path, kind, pops):
    with open(path, encoding="utf-8") as f:
        f.readline()
        for line in f:
            r = [c.strip() for c in line.split("\t")]
            geoid = r[1]
            lat, lon = float(r[-2]), float(r[-1])
            if kind == KIND_PLACE:
                pop = pops.get((geoid[:2], geoid[2:], kind), CDP_POPULATION)
            else:
                pop = pops.get((geoid[:2], geoid[2:], kind), 1000)
            yield r[3], lat, lon, max(pop, 1), kind


def read_gnis(path):
    with open(path, encoding="utf-8-sig") as f:
        header = f.readline().rstrip("\n").split("|")
        col = {h: i for i, h in enumerate(header)}
        for line in f:
            r = line.rstrip("\n").split("|")
            weight = FEATURE_WEIGHT.get(r[col["feature_class"]])
            if weight is None or "(historical)" in r[col["feature_name"]]:
                continue
            try:
                lat, lon = float(r[col["prim_lat_dec"]]), float(r[col["prim_long_dec"]])
            except ValueError:
                continue
            if lat == 0 and lon == 0:
                continue
            kind = KIND_PLACE if r[col["feature_class"]] == "Populated Place" else KIND_FEATURE
            yield r[col["feature_name"]], lat, lon, weight, kind


def edits1(word):
    letters = "abcdefghijklmnopqrstuvwxyz"
    splits = [(word[:i], word[i:]) for i in range(len(word) + 1)]
    for a, b in splits:
        if b:
            yield a + b[1:]
            for c in letters:
                if c != b[0]:
                    yield a + c + b[1:]
        if len(b) > 1:
            yield a + b[1] + b[0] + b[2:]
        for c in letters:
            yield a + c + b


def build(cache_dir, freq):
    """Returns (klx_words {word: freq}, index entries [(word, lat, lon, importance, kind)])."""
    paths = fetch(cache_dir)
    pops = read_populations(paths["sub-est2024.csv"])
    lower_words = {w for w in freq if w == w.lower()}
    known_any_case = {w.lower() for w in freq}
    common = {fold(w) for w, v in freq.items() if v >= COMMON_WORD_FREQ}

    # (word, cell) -> [lat sum, lon sum, n, max importance, kind]
    cells = {}
    national = {}  # word -> [max importance, feature count]
    rejected = {}

    def near_common(word):
        key = word.lower()
        if key not in rejected:
            folded = fold(word)
            rejected[key] = folded in common or any(e in common for e in edits1(folded))
        return rejected[key]

    def add(name, lat, lon, pop, kind):
        imp = min(MAX_IMPORTANCE, math.log10(pop))
        for word in tokens(name):
            if word.lower() in lower_words:
                continue  # ordinary English word ("Fall", "Lake", "Pass")
            cell = (word, round(lat * 4), round(lon * 4))
            c = cells.get(cell)
            if c is None:
                cells[cell] = [lat, lon, 1, imp, kind]
            else:
                c[0] += lat; c[1] += lon; c[2] += 1
                if imp > c[3]:
                    c[3], c[4] = imp, kind
            n = national.setdefault(word, [0.0, 0])
            n[0] = max(n[0], imp)
            n[1] += 1

    for row in read_gazetteer(paths["2020_Gaz_place_national.txt"], KIND_PLACE, pops):
        add(*row)
    for row in read_gazetteer(paths["2020_Gaz_counties_national.txt"], KIND_COUNTY, pops):
        add(*row)
    for row in read_gnis(paths["DomesticNames_National.txt"]):
        add(*row)

    # One casing per word: the most common spelling wins ("McKinney" over "Mckinney").
    casing = {}
    for word, (_, count) in national.items():
        k = word.lower()
        if k not in casing or count > national[casing[k]][1]:
            casing[k] = word

    klx_words = {}
    for word, (imp, count) in national.items():
        if casing[word.lower()] != word or word.lower() in known_any_case or near_common(word):
            continue
        score = imp + 0.5 * math.log10(count)
        if score < LEXICON_MIN_IMPORTANCE:
            continue
        f = max(25, min(80, round(5 + 10 * score)))
        klx_words[word] = f

    entries = []
    for (word, _, _), (lat_sum, lon_sum, n, imp, kind) in cells.items():
        word = casing[word.lower()]
        known = word.lower() in known_any_case
        if near_common(word) and not known:
            continue
        if known and kind == KIND_FEATURE and imp < math.log10(FEATURE_WEIGHT["Falls"]):
            continue  # "Smith Creek": the word is already a name; only boost it for real places
        entries.append((word, lat_sum / n, lon_sum / n, imp, kind))
    entries.sort(key=lambda e: (e[1], e[2], e[0]))
    return klx_words, entries


def write_index(path, entries):
    """KPL1: header, newline-separated word pool, then 10-byte entries.

    header  magic "KPL1", u32 word count, u32 entry count, u32 pool bytes
    pool    UTF-8 words joined by "\\n", sorted
    entry   i16 lat*100, i16 lon*100, u32 word index, u8 importance*36, u8 kind
    All little-endian.
    """
    words = sorted({e[0] for e in entries})
    index = {w: i for i, w in enumerate(words)}
    pool = "\n".join(words).encode("utf-8")
    out = bytearray(b"KPL1")
    out += struct.pack("<III", len(words), len(entries), len(pool))
    out += pool
    for word, lat, lon, imp, kind in entries:
        out += struct.pack("<hhIBB", round(lat * 100), round(lon * 100), index[word],
                           min(255, round(imp * 36)), kind)
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "wb") as f:
        f.write(out)
    return len(words), len(entries), len(out)

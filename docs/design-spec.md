# Design spec

This is the visual and interaction source of truth for the keyboard. Values
come from reference screenshots of the reference keyboard (dark theme, iPhone
Duo outer display, 1398 × 2034 px @3x; `docs/reference/IMG_0240–0244.PNG`,
kept local and not committed) and from our own simulator renders. Tokens live
in code at:

- Colors: `Packages/KeyboardEngine/Sources/Theming/Theme.swift` (`KeyboardPalette`)
- Sizes: `Packages/KeyboardEngine/Sources/KeyboardCore/LayoutEngine.swift` (`LayoutMetrics.standard`)
- Key arrangement: `Packages/KeyboardEngine/Sources/KeyboardCore/KeyboardLayout.swift` (`EnglishUSLayout`)

Status legend: **M** = measured from a reference capture, **V** = verified in
our simulator render against a reference, **A** = approximation that needs a
capture.

## Container geometry (iOS 26/27)

- iOS insets the keyboard container about 7 pt on each side on the Duo, so
  the keyboard view is **452 pt** wide on a 466 pt screen. On iPhone 17 Pro the
  view spans the full 402 pt. Always lay out proportionally to the view's
  actual width. **M/V**
- On Face ID iPhones the system draws its own globe and dictation row below
  the keyboard view. In that case `needsInputModeSwitchKey` is false and we
  omit our globe key. The ~35 pt gap under the reference keyboard's last row
  is this system region, not padding. **V**
- iOS 26+ draws the keyboard on a rounded Liquid Glass panel (dark ≈ `#222223`).
  Default and glass themes draw **no background**, so keys sit directly on that
  panel and every corner, margin and the globe/dictation row match it. Color and
  photo themes draw a rounded card (20 pt continuous corners) nested inside the
  panel instead of a hard rectangle. The toolbar never paints its own band. **V**
- The system ignores a height constraint on the input view itself. Height
  must come from Auto Layout content: a content view pinned to all edges with
  a 999-priority height constraint (see `KeyboardViewController.installHeightConstraint`). **V**

## Color tokens — dark (default dark theme)

| Token | Value | Status |
|---|---|---|
| `background` (key area) | `#1E1E1E` (used only when the theme is painted; default themes show the system panel) | M |
| `toolbarBackground` | `#212121` | M |
| `keyFill` (letters, symbols, space) | `#424242` | M/V |
| `functionKeyFill` (shift, 123/ABC/#+=, globe, emoji, period, return, backspace) | `#303030` | M/V |
| `keyText` | `#FCFCFC` | M |
| `accent` (selected tab underline, action return key, selection) | `#5383EC` | M |
| `searchFieldFill` / selected chip | `#424242` | M |
| `placeholderText` | `#8A8A8A` | M |
| `divider` (toolbar) | `#1C1C1C` | M |
| `secondaryText` (hints, muted toolbar icons) | `#9E9E9E` | A |
| `popupFill` (key preview / alternates) | `#555555` | A |

## Color tokens — light

All values are **A**: light-theme captures are still needed. Current values:
background `#E8EAED`, toolbar `#EEF0F2`, key `#FFFFFF`, function key
`#C9CDD3`, text `#202124`, accent `#1A73E8`, key shadow `#0000002E` (1 pt
bottom edge).

## Size tokens

Phone portrait. Measured on Duo, with ratios applied to the actual view width.

| Token | Value | Status |
|---|---|---|
| Side margin inside the view | 4 pt (0.9% of width, min 3) | M/V |
| Key width (10-key row) | 39 pt on a 452 pt view (derived) | M/V |
| Horizontal gap | 6 pt (1.33% of width, min 5) | M/V |
| Key height | 45 pt (42 pt when width < 380) | M/V |
| Row gap | 11 pt (row pitch 56 pt) | M/V |
| Corner radius | 5 pt | M |
| Toolbar height | 56 pt (50 pt when width < 380) | M/V |
| Bottom padding inside the view | 6 pt | V |
| Letter font | SF 24 pt regular (the reference uses Google Sans; we deliberately use the system font) | A |
| Function label font | SF 16 pt medium | A |

Phone landscape: key 33 pt, row gap 5, toolbar 38, gap 6, margin 2% (**A**,
rendered and usable; no reference capture yet). iPad portrait: key 58 pt, gap
10, toolbar 52; iPad landscape: key 72 pt, gap 12 (**A**).

### Row widths (in key pitches, 10 per row)

- **123 page bottom row:** ABC 1.25 · globe 1.13 · emoji 1.10 · space (rest) ·
  return 2.50. Measured: ABC 150 px, return ~318 px. **M/V**
- **Letters page bottom row:** 123 1.25 · globe 1.13 (when needed) · emoji 1.10
  · space · `.` 1.0 · return 1.75. The `.` and return widths are **A**.
- **Row 3, letters:** shift 1.25 · 0.25 spacer · z–m · 0.25 spacer · backspace 1.25 (**A**).
- **Row 3, 123 / #+=:** toggle 1.25 · 0.25 spacer · 5 × 1.4 · 0.25 spacer ·
  backspace 1.25. **M/V**
- **Row 2, letters:** indented 0.5 on each side. Taps in the indent hit `a` / `l`.

### Touch targets

Every point of the key area maps to exactly one key: gaps, spacers and edges
are split at their midpoints. A unit test enforces this.

## Toolbar

- **Idle (no word being typed):**
  - One next-word prediction.
  - Emoji search shortcut (smiley with a magnifier badge). It replaces translate.
  - GIF search shortcut ("GIF" with a magnifier badge). It replaces sticker search.
  - The shortcut icons are muted (`secondaryText`).
- **While typing:** three slots, with the best guess in the center. When autocorrect will apply:
  - Left: the literal word in quotes.
  - Center: the correction, in bold.
  - Right: an alternative or an emoji suggestion.
- **Swipe-left on backspace:** the toolbar shows `Delete “…”` in red with strikethrough. iOS keyboards can't select host text, so this replaces the reference's selection highlight.

## Panels

The emoji, GIF and emoticon panels share the full keyboard height. **M/V**, compared against IMG_0241/0243/0244.

- **Search field:** 40 pt tall, 8 pt radius, `searchFieldFill`. The GIF panel shows "Powered by GIPHY" right-aligned inside it.
- **Emoji grid:** scrolls horizontally, 3 rows on phones, with sections separated by gaps (recents, then categories).
- **Emoji category bar:** clock, smiley, leaf, food, ball, car, lightbulb, heart, flag. The selected item gets a circle in `searchFieldFill`.
- **GIF grid:** scrolls horizontally, 1 row on phones and 2 when taller than 220 pt. Item width follows the GIF's aspect ratio.
- **GIF chips:** RECENTLY USED, TRENDING, then #hashtags. The selected chip is a pill.
- **Emoticons:** variable-width chips, horizontal scroll, with the category bar labeled by each category's first emoticon.
- **Tab bar (44 pt):** ABC · 😊 · GIF · :-) · ⌫. The selected tab is tinted with the accent color and has a 32 × 3 pt underline. The reference's sticker tab is out of scope for v1.

## Interaction

| Behavior | Value | Status |
|---|---|---|
| Character commit | on touch up; a new touch commits pending taps (rollover) | implemented |
| Key preview | bubble above the key; width = key + 10 pt (min 44), height = 1.1 × key height, never above the view top | A (needs capture) |
| Long-press delay | 300 ms default (setting 200–600 ms) | A |
| Alternates picker | cells 1 pitch wide above the key, first item preselected, slide to choose | A (needs capture) |
| Top-row long-press | digit first (q→1 …); small digit hints shown | A (verify hints) |
| Backspace repeat | 450 ms delay, then every 70 ms; word deletion after ~1.5 s | A |
| Emoji search | like the reference but without its logo band (no branding, 46 pt shorter): 6 pt top gap; a card (8 pt side insets, 8 pt corners, soft shadow) holding a 3-row × 40 pt horizontally scrolling results grid, a 1 pt divider, and a 40 pt search row (← · query · ⓧ); 6 pt gap; keys; return reads "Search". Results show before typing (recents, then popular) so there's never an empty band; matches list each skin-tone variant. Landscape phones: 1 results row. GIF search shows only the card's search row. | M/V |
| Swipe-left delete | starts after 12 pt; +1 word per ~0.8 pitch; with this on, a single backspace commits on touch up so a slow swipe never turns into repeat-delete | A |
| Spacebar cursor | starts after 12 pt; 1 character per ~0.33 pitch; labels hidden while dragging | A |
| Shift | tap toggles; double-tap within 350 ms locks caps | A |
| Double-space period | second space within 1 s after a letter, digit or closing quote | A |
| Feedback | haptic on touch down (light, 0.55); optional click sound | A |

## Captures still needed

These are the exact captures needed to replace the **A** values above. Take
3× PNG screenshots in dark and light themes unless noted, plus 120 fps screen
recordings for timing.

1. **Letters page:**
   - lowercase, shift on, and caps lock, on iPhone 17 Pro and Duo.
   - Confirm the bottom-row label ("123" vs "?123"), whether top-row digit hints are shown, and the `.` and return widths.
2. **Light theme:**
   - The letters, 123, emoji and GIF panels.
   - Sample every color token in the light table.
3. **Key preview popup:**
   - Press and hold a top-row key and a middle-row key, in a screenshot and a 120 fps video.
   - We need the bubble size, offset, corner radius, font size, and show/hide timing.
4. **Long-press alternates picker:**
   - `e` (shows the digit and accents), `.` on the letters page, and `$`.
   - We need cell size, highlight color and shape, default selection, and the long-press delay (from video).
5. **Suggestion strip while typing:**
   - A misspelling with autocorrect pending (`teh`) and a correctly spelled partial word (`hel`).
   - Right after an autocorrection.
   - Right after backspace-undo.
   - An emoji suggestion (`pizza`).
   - We need font weight, quotes and divider color.
6. **Idle toolbar on a non-Duo iPhone and on iPad** (portrait), to confirm the icon sizes and spacing.
7. **Landscape** on iPhone and Duo (letters and 123 pages), for key heights, toolbar height and margins.
8. **iPad:**
   - Portrait and landscape letters pages.
   - Floating keyboard, if the reference supports it.
9. **Gestures (120 fps video):**
   - A spacebar cursor drag, to see what the keys show while dragging.
   - A backspace hold, for repeat timing and word acceleration.
10. **Haptics:** whether the reference fires on touch down or touch up, and how strong. Describe or record with sound on.

When a capture lands, put it in `docs/reference/` (PNGs there are git-ignored because they contain private messages), measure it
with `docs/reference/kbmeasure.py`, update the token in code and in this table,
and change its status to **M**.

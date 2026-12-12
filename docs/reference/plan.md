# Plan: Gboard-feel iOS keyboard (JakeShirley/ios-keyboard)

## Problem
Build an iOS keyboard extension that is a drop-in replacement for Gboard on iOS. Same layout, panels and feel, modernized for the iOS 26 (Liquid Glass) era, without Gboard's modern-iOS bugs. It will ship on the App Store.

Full research report: `files/gboard-research.md`. Measurement script: `files/kbmeasure.py`.

## Key facts from research
- Gboard iOS has been frozen at v2.3.19 since May 2022. Our parity target is that feature set, not Android Gboard.
- Most "reverts to Apple keyboard" reports are the extension being terminated for memory use. iOS gives no crash log and silently swaps keyboards. The real ceiling is about 60–70 MB, so we budget **40 MB or less**.
- Other Gboard bugs on iOS 26/27 and iPhone Duo:
  - Stuck or oversized key popups on Duo.
  - Theme lost in dark mode.
  - Settings not saving.
  - No auto-capitalization at the start of a new message.
  - Typing lag.
  - "null" name in the keyboards list.
  - Crashes.
- **Platform limits:**
  - No secure fields or phone pads.
  - Cursor movement by character offset only, so spacebar cursor is horizontal only.
  - Read-only selection.
  - No microphone.
  - Popups cannot draw above the view's top edge.
  - Images (GIFs) cannot be inserted directly; they go through the pasteboard, which needs Full Access.
- **App Store guideline 4.4.1:**
  - Core typing must work without Full Access or network.
  - The keyboard must not launch other apps.
  - No Google branding or assets: no "G" logo, Emoji Kitchen, or Gboard name.
- The **Tenor API was shut down on 2026-06-30**. Klipy and Giphy are the replacements.
- **KeyboardKit is closed-source and commercial,** and its standard licenses validate over the network. Build from scratch instead, using giellakbd-ios (MIT/Apache) as a reference.

## Confirmed scope (v1)
- **Platforms:** iPhone, iPad, iPhone Duo; portrait and landscape; iOS 26 minimum.
- **Typing:** tap typing, autocorrect and predictions.
- **Gestures:** spacebar cursor control; swipe-left on backspace deletes words; long-press for accents and symbols.
- **Emoji:** emoji panel and emoji search.
- **Emoticons tab:** in the reference screenshots and cheap to add.
- **GIFs.**
- **Themes:** colors and photos.
- **Optional number row,** off by default (a deviation from stock Gboard).
- **Language:** English (US) only. The architecture must allow more languages.
- **Out of v1:** glide typing, voice, stickers, Emoji Kitchen, translate, Google search, clipboard manager, one-handed mode, handwriting.

## Measured visual spec (Duo, dark theme, from IMG_0240–0244, 1398 px width, assumed @3x)
| Token | Value |
|---|---|
| Keyboard background | `#1E1E1E` (keys area), `#212121` (toolbar and panels) |
| Letter/symbol key | `#424242` |
| Function key (123/#+=/ABC/globe/emoji/return/backspace) | `#303030` |
| Key text and icons | `#FCFCFC` |
| Accent (selected tab underline, active icon) | `#5383EC` |
| Search field background / selected chip | `#424242`; placeholder text `#8A8A8A` |
| Toolbar divider | `#1C1C1C` |
| Side margins | about 33 px (2.4% of width) |
| Key width | 115 px (8.2% of width) |
| Horizontal gap | 18 px (1.3% of width) |
| Key height / vertical gap | 135 px / 33 px (row pitch 168 px) |
| Key corner radius | about 15 px (about 5 pt) |
| Toolbar height | about 168 px (y 1115–1283) |
| Bottom inset below the last row | about 105 px |

**Layout notes**
- **Bottom row (123 page):** ABC 150 px, globe, emoji, wide space bar, then return about 318 px. All are function color except the space bar, which uses the letter color.
- **Row 3:** wide symbol keys, with #+= and backspace about 150 px.
- **Panels:** search field at the top, content, a category or chip bar, then the bottom tab bar (ABC · 😊 · sticker · GIF · :-) · ⌫). The selected tab has a blue underline.

**Still to capture:**
- Letters page: lowercase, shift, caps.
- Light theme.
- Key popup.
- Long-press accent picker.
- Suggestion strip while typing, plus autocorrect and undo.
- Toolbar idle state on non-Duo iPhone and on iPad.
- Landscape.

## Bug-free strategy (Gboard bug → mitigation)
- **Jetsam revert:**
  - Memory-mapped dictionaries.
  - Bounded image and GIF caches with downsampled thumbnails.
  - UIKit/CALayer key rendering (no heavy SwiftUI on the hot path).
  - Tear down in `deinit`.
  - A memory regression test in CI with a 40 MB budget.
- **Launch lag:** render the keyboard first, then load the dictionary lazily off the main thread. The first frame should paint within about 100 ms.
- **Dropped keystrokes:** custom multi-touch handling with rollover and no gesture-recognizer delays, all on the main thread with no allocation per key.
- **Duo and iPad popups:** popups are always drawn inside the view, using the toolbar as headroom. Layout is size-class and width aware, and tested on Duo folded and unfolded and on iPad floating.
- **Themes lost in dark mode:** separate light and dark theme slots, stored in the App Group. The container app writes them, and the keyboard only reads, so it works without Full Access.
- **Settings not saving:** same approach. Only the container app writes.
- **No auto-cap on a new message:** treat a `documentIdentifier` change or empty context as the start of a sentence, and re-evaluate on `textDidChange`.
- **"null" name:** set `CFBundleDisplayName` correctly and localize it for both the app and the extension.
- **Full Access distrust:** core typing needs no Full Access. GIF copy and sync are the only gated features, and each explains clearly why.

## Todos (also in SQL)
1. **repo-setup:** Create `JakeShirley/ios-keyboard` and register it in the app.
   - Xcode project: container app, keyboard extension and App Group.
   - SwiftPM modules: `KeyboardCore` (layout and input state), `TextEngine`, `Theming`, `EmojiKit`, `GifKit`.
   - Minimum iOS 26; CI build.
2. **reference-capture:** The user captures the missing screenshots and 120 fps videos.
   - Write `docs/design-spec.md` with measured tokens per device and orientation.
3. **theme-tokens:** Build the token system (dark and light).
   - Spike: does a Liquid Glass or system keyboard background render behind an extension `UIInputView` on iOS 26?
4. **layout-engine:** Proportional layouts for iPhone, iPad and Duo in both orientations.
   - Pages: letters, 123 and #+=.
   - Optional number row.
   - Globe key only when `needsInputModeSwitchKey` is true.
   - Height constraint.
5. **key-interaction:**
   - Touch handling: multi-touch rollover.
   - Key preview popups.
   - Long-press picker with slide-to-select.
   - Shift and double-tap caps lock.
   - Click sound and haptics, tested with and without Full Access.
6. **gestures:**
   - Spacebar drag moves the cursor.
   - Backspace hold repeats and accelerates.
   - Swipe-left on backspace deletes words, with a highlight preview.
7. **text-engine:**
   - A text-document proxy wrapper that tracks context and handles host races.
   - Auto-cap, and double-space types a period.
   - Respect the field's input traits.
   - Autocorrect: a spatial touch model, plus a memory-mapped unigram/bigram dictionary, plus the personal dictionary.
   - Undo autocorrect on backspace, and block offensive words.
8. **suggestion-strip:** Three slots with dividers, a middle "best" slot, tap to accept and long-press to forget.
   - Idle toolbar content replaces the Gboard G, translate and search buttons (decision pending).
9. **dictionary-data:** Choose an en-US word list and frequency data with a license compatible with a closed App Store app.
   - Build a pipeline that produces a compact binary format.
10. **emoji-panel:**
    - Uses the Apple emoji font.
    - Categories: recents, smileys, nature, food, activity, travel, objects, symbols, flags.
    - Skin-tone long-press.
    - Offline search using CLDR annotations.
    - Emoji suggestions in the strip.
11. **emoticons-panel:** Variable-width chip grid with a category bar.
12. **gif-panel:**
    - Provider protocol, with Klipy as the default.
    - Recently used, trending and hashtag chips.
    - Two-column masonry grid; search.
    - Insert by copy-to-pasteboard with a toast.
    - Full Access gate UX.
    - Provider attribution.
13. **themes:** Built-in colors and gradients, photo themes imported and downsampled in the container app, a key-borders toggle, and a live preview.
14. **multilingual-arch:** Per-locale layout and dictionary bundles, plus a language-switch model. Only en-US ships.
15. **container-app:**
    - Onboarding: add the keyboard, then explain Full Access.
    - Settings, mirroring Gboard: auto-correct, auto-cap, emoji suggestions, block offensive words, character preview, caps lock, period shortcut, number row, sound and haptics.
    - Themes.
    - Clear dictionary.
    - Privacy.
16. **hardening:**
    - Memory, launch-time and typing-latency tests.
    - Device test matrix: iPhone, Duo, iPad and landscape.
    - Unit tests and XCUITests.
17. **app-store-prep:** Name and branding (no Google marks), privacy label, 4.4.1 checklist, GIF attribution, screenshots.

## Decisions
- **GIF provider:** Giphy, behind a provider protocol so Klipy can be swapped in. Show "Powered by GIPHY" attribution. A production key is needed before release.
- **Idle toolbar:** a settings/menu button (where the G was), predictions, and emoji-search and GIF-search shortcuts (where translate and sticker search were).
- **App name:** decide later; it is part of App Store prep.
- **Implementation:** create the repo, then delegate the work to a coding session in that repo. No PRs unless you ask for one.

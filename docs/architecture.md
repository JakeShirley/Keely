# Architecture

```mermaid
flowchart LR
  subgraph App["Container app (SwiftUI)"]
    Home[Onboarding / Try it] --> Settings
    Settings --> AG[(App Group defaults + files)]
    Themes[Themes + photo import] --> AG
  end
  subgraph Ext["Keyboard extension (UIKit / CALayer)"]
    KVC[KeyboardViewController] --> KV[KeyboardView: keys, touches, popups]
    KVC --> TB[ToolbarView]
    KVC --> Panels[Emoji / GIF / Emoticon panels]
    KVC --> IC[InputController]
    IC --> Proxy[ProxyDocument -> textDocumentProxy]
  end
  AG -- read-only --> KVC
  subgraph Engine["Packages/KeyboardEngine (Foundation only, host-testable)"]
    Core[KeyboardCore: layouts, LayoutEngine, InputController, settings]
    Text[TextEngine: Lexicon mmap, SuggestionEngine, PersonalDictionary, TextContext]
    Th[Theming] 
    Em[EmojiKit]
    Gif[GifKit: GifProvider, Giphy, Tenor-compatible/Klipy]
    Place[PlaceKit: PlaceIndex, app only]
  end
  Settings --> Place
  IC --> Core --> Text
```

## Modules

| Module | Responsibility | Key types |
|---|---|---|
| `TextEngine` | Dictionary format, neural LM, autocorrect, predictions, learning, text context | `Lexicon`, `LexiconBuilder`, `LexiconStore`, `NeuralLanguageModel`, `SuggestionEngine`, `PersonalDictionary`, `TextContext`, `TextDocument` |
| `KeyboardCore` | Layouts, geometry, input state machine, settings | `EnglishUSLayout`, `LayoutEngine`, `LayoutMetrics`, `InputController`, `KeyboardSettings`, `SettingsStore`, `LanguageRegistry`, `MemoryProbe` |
| `Theming` | Palettes, built-in, glass and photo themes, light/dark slots | `KeyboardPalette`, `KeyboardTheme`, `ThemeStore` |
| `EmojiKit` | Emoji data, search, suggestions, skin tones, recents, emoticons | `EmojiStore`, `SkinTone`, `EmojiRecents`, `Emoticons` |
| `GifKit` | GIF backend abstraction and cache | `GifProvider`, `GiphyProvider`, `TenorCompatibleProvider`, `GifDataCache`, `GifRecents` |
| `PlaceKit` | US place index; ranks names near a location (container app only) | `PlaceIndex` |
| `KeyboardExtension` | UIKit view layer only; no typing logic | `KeyboardViewController`, `KeyboardView`, `KeyLayer`, `ToolbarView`, panels |
| `App` | Settings writer, onboarding, themes | `AppModel`, `HomeView`, `OnboardingView`, `TryItScreen`, `TypingSettingsView` (and the other settings pages), `ThemesView` |

All typing behavior lives in `InputController`, which only sees the
`TextDocument` protocol. It is unit tested end to end against
`InMemoryTextDocument`, and the extension adapts the real proxy.

## Layout and appearance

Size tokens live in `LayoutMetrics` (`KeyboardCore/LayoutEngine.swift`), colors
in `KeyboardPalette` (`Theming/Theme.swift`) and key arrangement in
`EnglishUSLayout` (`KeyboardCore/KeyboardLayout.swift`).

- **Proportional layout.** iOS insets the keyboard container (about 7 pt per
  side on the Duo, so the view is 452 pt on a 466 pt screen), so geometry
  always derives from the view's actual width.
- **Gap-free hit map.** Every point of the key area maps to exactly one key;
  gaps, spacers and edges split at their midpoints. A unit test enforces this.
- **System globe row.** On Face ID iPhones the system draws its own globe and
  dictation row below the keyboard, `needsInputModeSwitchKey` is false, and we
  omit our globe key.
- **Liquid Glass panel.** iOS 26+ draws the keyboard on a rounded glass panel.
  Default and glass themes paint no background, so keys sit directly on it.
  Color and photo themes draw a rounded card (20 pt continuous corners) inside
  the panel. The toolbar never paints its own band.
- **Height.** The system ignores height constraints on the input view itself.
  Height comes from a content view pinned to all edges with a 999-priority
  height constraint (`KeyboardViewController.installHeightConstraint`).

## Typing pipeline

1. **Touch down:** `KeyboardView` hit-tests a gap-free hit map, fires haptic/click feedback, shows the preview and arms the long-press timer.
2. **Touch up**, or another finger landing (rollover), commits the key as `.action(.character(c), touchOffset)`. The touch offset from the key center, in key pitches, feeds the spatial model.
3. `InputController.insertCharacter` inserts into the proxy, appends a `TypedKey` to the composing word, updates shift, and refreshes the suggestion strip.
4. **On a delimiter** (space, punctuation or return), `commitWord` asks `SuggestionEngine` for an autocorrection. If there is one, it replaces the word and remembers `(original, corrected, delimiter)`, so an immediate backspace restores the original and learns it.
   Tapping a word or emoji in the suggestion strip adds a trailing space unless **Space after suggestion** is off (like Gboard's setting). With it off, a picked word stays the composing word, and the next delimiter commits it without autocorrecting it again.
5. **`SuggestionEngine`** runs a weighted Damerau-Levenshtein search over the lexicon's implicit trie:
   - Substitution cost is the squared distance from the touch point to the candidate key's center.
   - Repeated letters, transpositions and apostrophes are cheap.
   - Vowel-for-vowel swaps are cheap too, since they're usually spelling mistakes ("seperate").
   - Score = ln(frequency) − 1.5 × cost, plus up to 2 points from previous-word bigrams and up to 3 points from the multi-word `NeuralLanguageModel` (`en_US.klm`), which rescores both corrections and completions without penalizing out-of-vocabulary words.
   - Likely continuations also get a direct check for a shared typing offset. If at least three nearby misses point mostly the same way, the engine charges once for the shift plus the remaining touch error. This can recover "pretty dhbby" → "pretty funny" outside the normal search budget.
   - Nearby place names (opt-in) get a frequency floor of ln ≈ 4.5–7, enough to beat rare words but not everyday ones (ln ≈ 8–11).
   - Unknown words are also read as two words: a missed space ("ofthe" → "of the") or a bottom-row letter that was really a sloppy space-bar tap ("thisnis" → "this is", costed by the touch's distance to the space bar). A split scores by its rarer half, plus a bonus when the pair is a known bigram, so it only wins when both halves are everyday words.
   - Completions come from the prefix range. Predictions blend multi-word `NeuralLanguageModel` probabilities with user-learned pairs and curated/corpus bigrams.

Typing never waits for the dictionary. The lexicon and neural language model
load off the main thread, and until then keys, auto-cap, double-space period
and every gesture work without them.

## Neural language model (KLM1)

`TextEngine/Resources/en_US.klm` (~2.4 MB) is a Gboard-inspired single-layer
Coupled Input-Forget Gate (CIFG) LSTM (12k vocabulary, 96-dim tied embeddings,
512 hidden units) with symmetric per-row `int8` weights and `float32` scales.
Like `en_US.klx`, it is trained offline (`Tools/lmgen/train_lm.py`, `make lm`)
and memory-mapped with `.alwaysMapped`. Inference uses `Accelerate` (`vDSP`)
with 64-row float tiling and runs **once per completed word**, caching the
~48 KB log-probability vector so every mid-word keystroke is an `O(1)` lookup.

## Dictionary format (KLX1)

A sorted array of 12-byte entries (folded key, display word, u16 frequency)
plus a bigram table and a string pool. It's memory-mapped with
`.alwaysMapped`, so ~295k words cost almost no dirty memory.

The file (`TextEngine/Resources/en_US.klx`, ~10 MB) is **compiled on the Mac
and shipped prebuilt**, never compiled on device:

1. `Tools/dictgen/build_dictionary.py` merges the Helium314 word list with the
   hand-authored overlays into TSVs in `.build/dictgen`.
2. It then runs the package's `klx-compile` tool (same `LexiconBuilder` the
   tests use) to write the binary.

Mapping it at keyboard launch takes milliseconds. On-device compiling cost
1.5 s and a ~23 MB transient spike, too close to the jetsam limit.

## Place names

`Tools/dictgen/places.py` builds both place outputs from public-domain data:
Census Gazetteer places and counties, Census population estimates, and USGS
GNIS communities and natural features. Names are split into words, and words
that are ordinary English ("Fall", "Pass") or one typo from a common word
are dropped.

- **In the lexicon:** about 16k notable names the word list lacks
  ("Snoqualmie", "Puyallup") at a low frequency. They are known, capitalized
  ("snoqualmie" -> "Snoqualmie") and completed everywhere, but rarely win an
  autocorrection on their own.
- **Nearby (opt-in):** `PlaceKit/Resources/us_places.kpl` (~2.3 MB, app
  bundle only) holds every place word with its location and importance
  (log10 population). With **Nearby place names** on, the app uses
  approximate location. With Always access it starts significant-change
  monitoring, so iOS relaunches it in the background (`AppDelegate` ->
  `NearbyPlacesUpdater.start()`) after moves of roughly 500 m or more. With
  While Using access it updates when opened (at most every 15 minutes). It
  ranks names by importance minus distance / 40 km and writes
  the top 500 names and weights to the App Group
  (`SettingsStore.nearbyPlaces`). The keyboard never sees the location. The
  `SuggestionEngine` boosts those names and also completes and corrects the
  ones the lexicon lacks.

## Reliability

Third-party keyboards on modern iOS commonly fail in the ways below. Each has
a specific mitigation.

| Failure mode | Mitigation | Where |
|---|---|---|
| Keyboard dies and reverts to the Apple keyboard (jetsam) | Memory-mapped dictionary; CALayer keys; GIF frames decoded incrementally (`CGAnimateImageDataWithBlock`); bounded caches (6 MB GIF bytes); panels created lazily and released on disappear or memory warning; 40 MB budget test (`test0ColdEngineLoadStaysWithinMemoryBudget`: about 1.7 MB added for a cold start) | `Lexicon`, `PanelViews.swift`, `KeyboardViewController.didReceiveMemoryWarning` |
| Launch lag | Keys render immediately; the prebuilt lexicon is memory-mapped and emoji data loads on a background queue | `loadEngineInBackground`, `LexiconStore` |
| Dropped keystrokes / typing lag | Raw `touchesBegan/Moved/Ended` with multi-touch rollover, no gesture-recognizer delays; ~2 ms suggestion lookups (release) | `KeyboardView`, `SuggestionEngine` |
| Stuck or oversized popups on Duo / iPad | Popups drawn in an overlay inside our view (never above its top edge), sized from the layout, hidden on every touch end or cancel; proportional layout from the actual view width | `KeyPopupLayer`, `LayoutMetrics` |
| Bottom row clipped / wrong height on iOS 26+ | Height comes from a pinned Auto Layout content view (the system ignores constraints on the input view) | `installHeightConstraint` |
| Theme lost in dark mode | Independent light and dark theme slots; resolution falls back to the same appearance's default; re-resolved on appearance and text changes | `ThemeSelection`, `ThemeStore.resolve` |
| Settings not saving | Only the container app writes; the keyboard only reads (reads work without Full Access); tolerant decoding keeps old settings when new keys are added | `SettingsStore`, `KeyboardSettings.init(from:)` |
| No auto-cap at the start of a new message | Empty or nil context counts as a sentence start; a `documentIdentifier` change resets state | `TextContext.isSentenceStart`, `InputController.textDidChange/reset` |
| Crash on `documentIdentifier` bridging | Read through Objective-C so nil maps to a fallback (found by our hosted tests) | `ProxyDocument.documentIdentifier` |
| "null" next to the keyboard name | `CFBundleDisplayName` and `CFBundleName` set for both app and extension from `Branding.xcconfig` | `project.yml` |
| Full Access distrust | Typing, autocorrect, emoji, themes and settings need no Full Access; only GIF search and copy are gated, with an in-panel explanation | `GifPanelView.gate`, `FullAccessView` |
| Autocorrect offensive substitutions | Blocklist with inflections, never suggested unless typed literally (setting) | `SuggestionEngine.isBlocked` |

## Adding a language

1. Add a `KeyboardLayoutProvider` (rows plus a `KeyGeometry` for the spatial model).
2. Generate `<locale>.words.tsv` / `.bigrams.tsv` / `.blocklist.txt` with a pipeline like `Tools/dictgen`.
3. Register a `LanguagePack` in `LanguageRegistry.all`.

Nothing else is language-specific. The settings model already stores a
`languages` list for multi-language switching.

## Privacy and platform constraints

- No secure or phone-pad fields (iOS always uses the system keyboard).
- Cursor movement is horizontal only (character offsets).
- No text selection or microphone. Apple's dictation key stays available below the keyboard.
- GIFs are copied to the pasteboard, never inserted directly, and only with Full Access.
- Nothing typed leaves the device. Network use is limited to GIF requests.

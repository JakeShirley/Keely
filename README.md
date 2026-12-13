# Keely

Keely is a fast, private keyboard for iPhone, iPad and iPhone Duo. It's
heavily inspired by Gboard and built from scratch for iOS 26 and later, with
Liquid Glass styling, portrait and landscape layouts, and typing that works
entirely on device.

## Features

- **Typing:** tap typing with multi-touch rollover, key previews, and long-press accents and symbols (digits on the top row).
- **Autocorrect and suggestions:**
  - Spatial autocorrect with backspace-to-undo, including run-together words ("thisnis" → "this is").
  - Completions and next-word predictions.
  - A personal dictionary that learns on device.
  - US town, river and mountain names, with optional boosting of names near you.
  - Offensive-word blocking.
  - Long-press a suggestion to forget it.
- **Gestures:**
  - Spacebar drag moves the cursor.
  - Backspace hold repeats, accelerating to whole words.
  - **Swipe left on backspace** deletes words, with a preview in the strip.
- **Typing helpers:** auto-capitalization, double-space period, caps lock, and an optional number row (off by default).
- **Emoji, emoticons and GIFs:**
  - Emoji panel with offline search, skin tones and recents.
  - Emoji suggestions in the strip.
  - Emoticons panel.
  - GIF panel (GIPHY, swappable to Klipy) with search, trending and hashtag chips, and recents. Tapping a GIF copies it for pasting.
- **Themes:**
  - Built-in colors and Liquid Glass themes.
  - Photo themes imported in the app.
  - Separate light and dark theme slots.
- **Accessibility:** VoiceOver support for every key and toolbar button.

Not yet supported: glide typing, voice input, stickers, translation, search
and a clipboard manager.

## Privacy

Typing, autocorrect, emoji, themes and settings work entirely on device,
without Full Access or a network connection, and Keely has no analytics of its
own. Nearby place names (off by default) use your approximate location in the
app, in the background with Always access; the keyboard receives just a list
of names. GIFs are the exception: searching and copying GIFs needs Full Access,
search terms are sent to GIPHY, and copying a GIF sends GIPHY's share ping.

## Requirements

- iOS 26 or later.
- To build: Xcode 27.2 (iOS 27 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

## Getting started

```sh
brew install xcodegen
make project            # generates Keely.xcodeproj (git-ignored)
open Keely.xcodeproj
```

1. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` and set your `DEVELOPMENT_TEAM` (and optionally a GIPHY key).
   - **First device build only:** open the project in Xcode and view each target's Signing & Capabilities once. Xcode then registers the App Group with Apple; `xcodebuild` can't create App Groups on its own.
2. Run the **Keely** scheme.
3. Enable the keyboard in Settings › General › Keyboard › Keyboards.

On first launch the app walks you through setup (reopen it from **Setup guide**). Use **Try it out** on the home screen to test the keyboard.

## Project layout

```
App/                      SwiftUI container app (settings writer, onboarding, themes)
KeyboardExtension/        UIKit keyboard extension (CALayer keys, panels)
KeyboardExtensionTests/   Simulator-hosted tests of the real view controller
KeyboardUITests/          UI tests that type on the real keyboard
Packages/KeyboardEngine/  Swift package: KeyboardCore, TextEngine, Theming, EmojiKit, GifKit
Tools/                    Data pipelines (dictionary, emoji), icon generator, CI helpers
Config/                   Branding, secrets (git-ignored) and export options
.github/                  CI, release and TestFlight workflows
docs/                     Architecture, testing, CI and releases
```

## Testing

```sh
make test-engine        # engine tests on the Mac host
make test-sim           # hosted + UI tests on a simulator
```

See [docs/testing.md](docs/testing.md), including how to enable the keyboard
in a simulator for the UI tests, and the on-device latency and typing-accuracy
benchmarks.

## CI and releases

Every pull request and push to `main` runs the engine tests, builds the app and
runs the hosted unit tests on a simulator. Commits follow
[Conventional Commits](https://www.conventionalcommits.org/). After CI passes
on `main`, semantic-release tags the next version (e.g. `0.1.0`), publishes a
GitHub release and uploads the build to TestFlight. Builds take their version
and in-app **What's new** history from the release tags. See
[docs/ci.md](docs/ci.md) for workflows, versioning and required secrets.

## Data

`make data` regenerates the dictionary and the emoji table:
- **Dictionary:** Helium314's `main_en_US__experimental` word list (about 280k words, frequencies and next-word pairs, built from the Leipzig Corpora Collection, CC BY 4.0). It's merged with the hand-authored chat words, next-word pairs and blocklist in `Tools/dictgen/`.
- **Place names:** US Census Gazetteer and population estimates plus USGS GNIS names (public domain). Notable names join the dictionary, and every name with its location goes into the app's nearby-places index (`Tools/dictgen/places.py`).
- **Emoji:** Unicode emoji-test and CLDR (Unicode License).

See [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt).

## Documentation

- [Architecture](docs/architecture.md): modules, typing pipeline, layout, dictionary format and reliability.
- [Testing](docs/testing.md): unit, simulator, UI and on-device tests.
- [CI, releases and TestFlight](docs/ci.md).

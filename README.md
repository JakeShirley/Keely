# Keely

An iOS keyboard that types and feels like Gboard, modernized for iOS 26/27
and without Gboard's iOS bugs. It runs on iPhone, iPad and iPhone Duo, in
portrait and landscape, with iOS 26 as the minimum.

See [Renaming](#renaming) to change the product name. The project uses no
Google or Gboard branding or assets.

## Features (v1)

- **Typing:** tap typing with multi-touch rollover, key previews, and long-press accents and symbols (digits on the top row).
- **Autocorrect and suggestions:**
  - Spatial autocorrect with backspace-to-undo.
  - Completions and next-word predictions.
  - A personal dictionary that learns on device.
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
- **Full Access:** core typing needs none. Only GIFs require it, and the panel explains why.
- **Accessibility:** VoiceOver support for every key and toolbar button.

Not in v1: glide typing, voice, stickers, Emoji Kitchen, translate, search, clipboard manager.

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

## Layout

```
App/                      SwiftUI container app (settings writer, onboarding, themes)
KeyboardExtension/        UIKit keyboard extension (CALayer keys, panels)
KeyboardExtensionTests/   Simulator-hosted tests of the real view controller
KeyboardUITests/          UI tests that type on the real keyboard
Packages/KeyboardEngine/  Swift package: KeyboardCore, TextEngine, Theming, EmojiKit, GifKit
Tools/                    Data pipelines (dictionary, emoji), icon generator, CI helpers
Config/                   Branding, secrets (git-ignored) and export options
.github/                  CI, release and TestFlight workflows
docs/                     design spec, architecture, testing, App Store checklist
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

Every PR and push to `main` runs the engine tests, builds the app and runs the
hosted unit tests on a simulator (GitHub's `xcode-27` image, Xcode 27.2).
Commits follow [Conventional Commits](https://www.conventionalcommits.org/).
After CI passes on `main`, semantic-release turns them into the next version tag
(e.g. `0.1.0`) and a GitHub release, and the release is uploaded to
TestFlight. Nothing is committed back to `main`: builds take their version from
the latest tag and bundle the release history for the app's **What's new**
screen (`Tools/release/stamp-build.sh`). TestFlight uploads need these repository
secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` and
`GIPHY_API_KEY`. See [docs/ci.md](docs/ci.md).

## Data

`make data` regenerates the dictionary and the emoji table:
- **Dictionary:** Helium314's `main_en_US__experimental` word list (about 280k words, frequencies and next-word pairs, built from the Leipzig Corpora Collection, CC BY 4.0). It's merged with the hand-authored chat words, next-word pairs and blocklist in `Tools/dictgen/`.
- **Emoji:** Unicode emoji-test and CLDR (Unicode License).

See `THIRD_PARTY_NOTICES.txt`, and the open license question in `docs/app-store-checklist.md`.

## Renaming

1. Edit `Config/Branding.xcconfig` (display names, bundle ID prefix, App Group).
2. Edit `name`, `PRODUCT_NAME`, `TEST_HOST` and the two `application-groups` entitlement values in `project.yml`.
3. Run `make project`.

Code reads the product name from Info.plist, so nothing else changes.

## Docs

- [Design spec](docs/design-spec.md): measured tokens and the captures still needed.
- [Architecture](docs/architecture.md): modules, pipeline, bug → mitigation table.
- [App Store checklist](docs/app-store-checklist.md).
- [CI, releases and TestFlight](docs/ci.md).

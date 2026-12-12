# Testing

## 1. Engine unit tests (Mac host, seconds)

```sh
make test-engine        # = cd Packages/KeyboardEngine && swift test
```

The engine tests span TextEngine, KeyboardCore, Theming, EmojiKit and
GifKit. They cover:

- Autocorrect quality against the real 155k-word lexicon (`teh`→`the`, `dont`→`don't`, spatial touches).
- Full typing flows through `InputController` (autocorrect and undo, double-space period, auto-cap, strip contents, word deletion, cursor, host resync).
- Layout geometry against the reference measurements, plus a gap-free hit map.
- GIF provider decoding and errors with a stubbed `URLProtocol` (no network).

Suggestion latency is asserted on the fastest of five passes (< 250 ms per word
in debug, to tolerate slow hosted runners; a dev Mac measures about 60 ms). A release run
(`swift test -c release`) measures about 2 ms per word.

## 2. Hosted extension tests and UI tests (simulator)

```sh
make sim                                          # once: creates "Keely-iPhone17Pro" with the keyboard enabled
make test-sim
make sim test-sim SIM=Keely-Duo SIM_TYPE="iPhone Duo"
```

- **`KeyboardExtensionTests`** compiles the extension sources into a test bundle hosted by the app. It checks:
  - The real `KeyboardViewController` renders every key at the right height.
  - Keys fit the Duo width.
  - Proxy trait mapping.
  - **Memory budget:** a cold start (dictionary compiled from scratch, then mapped) must add less than 40 MB (measured about 1.7 MB).
  - **Keystroke latency** (`KeystrokeLatencyTests`): touch-down to text-inserted time per key, with its mean, p95 and max printed. On an iPhone Duo a Release build averages about 0.7 ms (p95 2.5 ms); Debug builds are roughly 8× slower, so judge feel on Release builds.
- **`KeyboardUITests`** types on the real keyboard extension in the app's "Try it out" screen:
  - Autocorrect, then backspace-undo.
  - Double-space period and predictions.
  - The numbers page.
  - The emoji panel, then the GIF panel's Full Access gate.
  - Emoji search inserting 🍕.
  - Landscape.
  - Taps in the gaps between keys still type (regression: a fully transparent keyboard background let those touches fall through to the app).

  These tests **skip** unless the keyboard is enabled in the simulator. `make sim` does this; manually:

```sh
SIM=<simulator udid>
xcrun simctl spawn $SIM defaults write .GlobalPreferences AppleKeyboards -array \
  "com.jakeshirley.keely.keyboard" "en_US@sw=QWERTY;hw=Automatic" "emoji@sw=Emoji"
xcrun simctl spawn $SIM defaults write .GlobalPreferences AppleKeyboardsExpanded -bool YES
xcrun simctl shutdown $SIM && xcrun simctl boot $SIM
```

Launch arguments used by the tests (also handy for manual QA):

- `-focusTryIt`: open straight into the "Try it out" screen with its field focused, so the keyboard appears.
- `-showOnboarding`: always show the first-run setup guide.
- `-skipOnboarding`: never show the setup guide automatically (it otherwise appears until setup is done or skipped, unless the keyboard was already enabled before the guide was started; a guide interrupted by the app being terminated resumes on its saved page).
- `-resetKeyboardData`: clear learned words and recents, using the same App Group path as "Clear my dictionary".

Screenshots are attached to the result bundle (`xcrun xcresulttool export attachments --path <xcresult> --output-path <dir>`).

## 3. Demo recording

`make demo` (after `make sim`) runs `KeyboardUITests/DemoTourUITests`, a
scripted tour that is skipped in normal test runs. It records the simulator
screen to `.build/demo/raw.mp4` and saves named screenshots in
`.build/demo/demo.xcresult`. Add `SIM=Keely-Duo` to record on the Duo.

## 4. Typing-accuracy benchmark (device)

`KeyboardUITests/TypingBenchmarkUITests` types eight phrases with seeded,
Gaussian-scattered taps (σ 7 pt, landing 3 pt low) aimed at each key's
accessibility frame, so different keyboards receive identical touches. It
reports word accuracy and character error rate (`BENCH <keyboard> realistic:
words x/61, CER y`) and attaches the samples and key geometry as JSON. It works
with any keyboard that exposes letter keys to accessibility, which makes it
useful for comparing against other keyboards.

```sh
# Settings › Developer › Enable UI Automation must be on.
TEST_RUNNER_KEELY_BENCH=1 TEST_RUNNER_KEELY_BENCH_WANT=Keely \
  xcodebuild -project Keely.xcodeproj -scheme Keely -configuration Release \
  -destination "id=<device udid>" -allowProvisioningUpdates test \
  -only-testing:KeyboardUITests/TypingBenchmarkUITests
```

`KEELY_BENCH_WANT` (`Keely` or `Other`) taps the globe until that keyboard is
active; without it the test uses whichever keyboard is up.

## 5. Still to verify on hardware

The simulator can't cover:
- Haptics with Full Access on and off.
- Key-click sound.
- Real memory limits (run the extension under Instruments, Allocations + VM Tracker, on the lowest-RAM device you support).
- Duo fold/unfold transitions.
- iPad floating keyboard.
- Stage Manager.
- GIF search with a real GIPHY key.

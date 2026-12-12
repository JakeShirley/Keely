Agent is idle (waiting for messages). agent_id: b09bfd67-3ec7-417a-bdd3-f0fe948e4ad8, agent_type: research, status: idle, description: Research Gboard iOS features/visuals/bugs, elapsed: 308s, total_turns: 1

[Turn 0]
# Gboard-for-iOS clone: fact-finding report (as of 2026-12-10)

**Confidence tags:** **[V]** = verified in a primary or first-party source I read directly. **[S]** = secondary or anecdotal source (articles, App Store reviews, search snippets). **[I]** = my inference.

**Source caveats:**
- Reddit blocked direct fetches (JS challenge). Reddit claims below come from search-result snippets only and are tagged [S].
- Apple Developer Forums also blocked fetches. Forum claims come from snippets.
- I could not find exact Gboard iOS hex colors, key dimensions, or corner radii in any public source. Section 2 says what is verified and how to measure the rest.

---

## 0. Headline findings

1. **Gboard for iOS has been frozen since 2022.** The iTunes Lookup API returns version 2.3.19, released 2022-05-02, with minimum iOS 12.0, 86.8 MB, and about 61.3K ratings averaging 4.06 [V]. Sources: https://itunes.apple.com/lookup?id=1091700242&country=us and https://apps.apple.com/us/app/gboard-the-google-keyboard/id1091700242. The 2.3.19 release note is only "Cantonese Jyutping improvements". Beebom (June 2026) says there has been "no meaningful update in close to four years" [S]: https://gadgets.beebom.com/stories/i-want-google-to-fix-gboard-on-ios-app.
2. **Ignore "Gboard 2.0 for iOS" articles.** winprotips.blog (https://winprotips.blog/google-gboard-2-ios-update-features) claims generative AI and a new theme engine. That contradicts the App Store metadata above, which shows no update since 2022. It looks like AI-generated slop [I]. The Android Gboard (v17.x, Material 3 Expressive, Gemini features) is a separate product that is actively developed: https://9to5google.com/2026/06/04/gboard-shortcuts-redesign-beta-wide/.
3. **"Exactly like Gboard iOS" means cloning a 2022-era feature set.** It is much smaller than Android Gboard. The 2022 iOS app also does not match modern iOS design: reviews ask for iOS 26/27 visual updates.
4. **Today is Dec 2026, so iOS 27 is current.** iOS 27 shipped 2026-09-14. The foldable iPhone Duo launched 2026-10-23 with iOS 27.1 (https://www.apple.com/ae/newsroom/2026/09/apple-unveils-iphone-duo/). Gboard users report breakage on Duo and iOS 26/27 (Section 3). Target iOS 17 through 27.x plus Duo and iPad.

---

## 1. Gboard iOS feature inventory

### 1a. Confirmed present on iOS

| Feature | Evidence |
|---|---|
| **Glide typing** with a customizable trail color and size (a review calls it the "swipe tail"). Not all languages support it. | Help: https://support.google.com/gboard/answer/2811346?co=GENIE.Platform%3DiOS [V]. Trail customization: App Store review 2026-09-26 [S]. |
| **Spacebar swipe moves the cursor** (horizontal only). | Help: https://support.google.com/gboard/answer/2842292?co=GENIE.Platform%3DiOS [V]. Horizontal-only: reviews 2026-09-08 and 2026-09-26 [S]. |
| **Caps lock** on double-tap of Shift. Setting "Enable caps lock". | Help 2842292 [V]. Setting names: https://www.wikihow.com/Edit-Gboard-Keyboard-Settings [S]. |
| **Long-press for accents and symbols.** | Help 2842292 [V]. |
| **Number access by long-pressing the top letter row.** There is no dedicated number row. Many reviews (Aug–Dec 2026) beg for one. | Make Tech Easier: https://www.maketecheasier.com/add-number-row-android-keyboard/ [S]. Reviews [S]. |
| **Emoji panel** (key in bottom row), emoji search, emoji suggestions. | App Store text [V]. wikiHow settings list [S]. |
| **GIF search** (Tenor-backed). | Help 2842292 [V]. |
| **Stickers.** | App Store text says "Create or share stickers" [V]. |
| **Google Search in the keyboard**, via a "Google" button at the top-left. It returns instant results, Image search, and cards that you paste. It requires Full Access. Search settings include predictive search, contacts search, location, and clear history. | Help: https://support.google.com/gboard/answer/9058099?co=GENIE.Platform%3DiOS [V]. Search settings: https://www.wikihow.tech/Edit-Gboard-Search-Settings [S]. Still present in Aug 2026: a review asks Google to remove the top-left Search button [S]. |
| **Translate-as-you-type.** Open the features menu, choose Translate, pick languages, and see a live preview. | Help: https://support.google.com/gboard/answer/7421372?co=GENIE.Platform%3DiOS [V]. |
| **Voice typing.** The mic button says "Speak now". Spoken punctuation commands work. A "Replace a word" flow exists. | Help: https://support.google.com/gboard/answer/2781851?co=GENIE.Platform%3DiOS [V]. Mechanism: see Section 3. |
| **Suggestion strip.** Tap to accept, long-press a suggestion to remove it. Add to dictionary. Suggestion types are configurable. | Help: https://support.google.com/gboard/answer/7068415?co=GENIE.Platform%3DiOS [V]. |
| **Themes.** Colors, photo backgrounds, and gradients, from the container app's "Gboard Themes". | Help: https://support.google.com/gboard/answer/6102154?co=GENIE.Platform%3DiOS [V]. |
| **Multilingual.** Up to 3 languages at once. Switch by long-pressing the globe key (as Google's help describes). Morse code layout. | Help: https://support.google.com/gboard/answer/6380730?co=GENIE.Platform%3DiOS [V]. Morse: https://support.google.com/gboard/answer/9011881?co=GENIE.Platform%3DiOS [V]. |
| **Personal dictionary.** Words are stored on-device only, with "Clear my dictionary" in the app. | Help: https://support.google.com/gboard/answer/9058584?co=GENIE.Platform%3DiOS [V]. |

### 1b. Container-app settings screen (as best documented)

**Top-level entries**
- Keyboard settings.
- Languages.
- Gboard Themes.
- Search settings.
- Enabling full access (setup walkthrough).

**Keyboard settings toggles (all on by default per Google)**
- Glide typing.
- Emoji suggestions.
- Auto-correction.
- Auto-capitalization.
- Block offensive words.
- Character preview (key popups).
- Enable caps lock.
- Show lowercase letters.
- "." shortcut (double-space period).
- Voice input.
- Clear my dictionary.
- Plus a glide-trail option.

**Sources:** Google Help 6380730, 6102154, and 9058584 [V] for the entries and "all options on by default". The exact toggle list is from wikiHow (https://www.wikihow.com/Edit-Gboard-Keyboard-Settings) [S]. There is no authoritative single list. Verify against a real install.

**Haptics.** One reviewer (2026-08-10) says haptics need two iOS settings plus one Gboard setting, and you must "tap and hold the settings gear" to get it to work [S]. This suggests a gear key in the bottom row that opens a settings popup. Haptics also depend on iOS Settings → Sounds & Haptics → Keyboard Feedback (https://support.apple.com/en-la/102463) [V], and on Full Access (Section 4).

### 1c. Platform and language facts
- App Store languages: the description lists about 58 languages (Afrikaans … Zulu) [V]. Google's help page lists a much longer set, including Hinglish and minority languages, and appears to be Android-centric [V/I].
- Reviews say Burmese, Kurdish Sorani, Punjabi (Gurmukhi) and Amharic voice are missing on iOS [S].
- Layouts documented for iOS: QWERTY and language-native layouts. Gboard has no documented AZERTY/QWERTZ chooser on iOS; those arrive via the language choice [I]. Verify on a device.
- Full Access is only needed for Search, voice, GIFs and similar. Turning Full Access off keeps typing and glide working but disables search [S, wikiHow Search page]. Apple's guideline 4.4.1 requires this graceful degradation (Section 4).

### 1d. Android Gboard features NOT on iOS
| Feature | Evidence |
|---|---|
| Handwriting | Help 9108773: "Handwriting is not yet available on Gboard for iPhone or iPad" [V]. |
| Resize height or width, floating keyboard, one-handed mode | Beebom [S]. Reviews ask for taller or one-handed layouts [S]. |
| Clipboard manager, pinned clips | Beebom [S]. Reviews (Oct–Nov 2026) [S]. Google's clipboard help (10742542) rendered under the iOS filter but I could not confirm it is iOS-specific. |
| Emoji Kitchen mashups | Make Tech Easier: "currently limited to Android" https://www.maketecheasier.com/use-emoji-kitchen-iphone/ [S]. A Vietnamese review (2026-08-24) complains that emoji combining does not work on iPad [S]. |
| Dedicated number row | Reviews [S]. |
| Swipe-left-on-backspace to delete words | Beebom lists it as missing on iOS [S]. Not independently verified. |
| Vertical cursor movement | Reviews 2026-09-08 and 2026-09-26 [S]. This is also a platform limit (Section 4). |
| Android extras: proofread "Fix it", writing tools, Rambler voice cleanup, sign-to-text, Gemini voice, tone adjustment | Help index: https://support.google.com/gboard?hl=en [V] for Android. Beebom lists the Gemini ones as Android-only [S]. The iOS help tab shows some of these pages, but they are likely Android text, so do not treat them as iOS features. |
| Material You dynamic color | Android-only [I]. |

**Conflict:** Beebom lists the spacebar trackpad as missing on iOS. Google's own iOS help (2842292) and user reviews show a horizontal spacebar swipe exists. Treat Beebom's list as over-broad.

### 1e. GIF backend and licensing
- Google shut down the **Tenor API on 2026-06-30**. It stopped accepting new integrations on 2026-01-13 [V]. Sources: https://arstechnica.com/gadgets/2026/06/google-kills-tenor-gif-api-forcing-changes-at-x-discord-and-more/ and https://www.heise.de/news/Google-kappt-Tenor-Zugang-Apps-muessen-GIF-Suche-ersetzen-11350258.html.
- Tenor continues inside Google's own products (Gboard, Messages, Chat, GIF Keyboard apps). Third parties get errors.
- Replacements [S]:
  - **Klipy** is Tenor-compatible. Swap the base URL and key. It reports a free tier with a 100 calls/hour test key. Production keys come via a partner panel with no published price, and attribution is required. WhatsApp, Discord and Bluesky use it. It was founded by Tenor's founder. Sources: https://iroi.ro/blog/posts/2026-06-01-best-tenor-api-alternatives and https://agentdeals.dev/tenor-alternatives.
  - **Giphy** also has Tenor-compatible endpoints. It has a free beta key at 100 calls/hour. Production use is paid.
- Emoji Kitchen: Google's original assets are Google-copyrighted. Third-party sites say so explicitly (https://www.emojikitchen.info/terms) [S]. No public license was found permitting redistribution in a competing keyboard [I]. Google's Noto Emoji base art is open: fonts are SIL OFL 1.1, and tools and most images are Apache 2.0 (https://github.com/googlefonts/noto-emoji) [V]. An unofficial project makes its own mashups from Noto art (https://github.com/iebb/emoji-kitchen-ext) [S]. For a clone, generate your own mashups from Noto artwork.

---

## 2. Visual and interaction spec

**What is verified**
- On iPhone, the system fixes keyboard **width = screen width**. You control only height, via an Auto Layout constraint on the input view controller's view [V]: https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface.
- Legacy system "letters view" heights are 216 pt portrait / 162 pt landscape on iPhone, and 264 pt / 352 pt on iPad. These exclude the top bar and number row [S]: https://stackoverflow.com/questions/11284321/what-is-the-height-of-iphones-onscreen-keyboard and https://readmedium.com/list-of-the-official-ios-keyboards-heights-and-how-to-calculate-them-c2b844ef54b9 (snippet only). Modern Face ID devices are different.
- **Do not hardcode.** Measure UIResponder keyboard frames on real devices (iPhone SE, 15/16/17/18 Pro Max, Duo, iPad) with the system keyboard in each orientation.
- On Face ID iPhones, iOS draws its own **globe and dictation row below your view** and sets `needsInputModeSwitchKey = false`. Setting `hasDictationKey = true` suppresses the system dictation button [V]: https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard and https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface.
- That system row explains reviewer complaints about "a blank gray space at the bottom" (2026-12-03) and "two emoji buttons" (2026-12-06). The system's globe and emoji row sits beside Gboard's own emoji key [I].
- Duo (iOS 27.1): the system globe and dictation buttons may inset or overlay a custom keyboard unpredictably. A `reservedRegions` API was reported not to work inside keyboard extensions in the beta [S]: https://developer.apple.com/forums/thread/847963.
- iPadOS: test floating and compact-width modes [V], from the same Apple article above.

**UI elements observable from Google help text and reviews** [V/S]
- Top strip: a "Google" search button at the left, a features-menu button, and the suggestion area. Google Help describes tapping "Open features menu" and "Google" at the top.
- Bottom row: 123 key, globe (if needed), emoji key, gear (settings), spacebar, **always-present period key**, return. There is no comma in the bottom row (review 2026-11-11). The gear is reported as crowded and misclick-prone (review 2026-11-30).
- Key popups ("Character preview") appear on press. One reviewer says they cannot be turned off even though a toggle exists (2026-12-04).
- No separate number row. The top row has long-press digits.
- Glide: colored trail with configurable size and color.
- Themes: colors, gradients, and custom photo backgrounds, with a keyboard-side preview. Known bug: custom themes revert to the system theme in dark mode or after switching keyboards (reviews 2026-09-20, 2026-10-04, 2026-09-22).

**Not found, so measure from a device:** key sizes, spacing, corner radius, hex colors, fonts, popup geometry, animation timings, haptic style and intensity. Gboard's iOS UI is not documented. Android Gboard uses a Material palette with dynamic color [S] (https://en.todoandroid.es/Custom-Gboard-themes%3A-A-complete-guide-with-hex-colors/), but that is not evidence for the iOS app's palette.

**Recommended approach** [I]:
1. Install Gboard from the App Store.
2. Take 3x screenshots on several devices, in light and dark.
3. Sample colors and measure sizes in pixels, divided by scale.
4. Record 120 fps screen video for popup and animation timing.
5. Check the bottom-row layout and popup behavior on iPhone, Duo and iPad.

**Popup platform limit.** Apple's archived guide says a custom keyboard cannot draw artwork above the top edge of its primary view [V]: https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html. Top-row popups must therefore be drawn inside your view, for example by using the suggestion strip area as popup headroom. This is the likely Gboard design given its taller top bar [I].

---

## 3. Known Gboard-iOS bugs and complaints on modern iOS

All items are from App Store reviews (https://itunes.apple.com/us/rss/customerreviews/id=1091700242/sortby=mostrecent/json, which gave 500 reviews through 2026-07-30 to 2026-12-09, all on v2.3.19) [S] unless stated. Cause attribution is mine [I] unless Apple or Google documents it.

| Issue | Evidence | Cause |
|---|---|---|
| Keyboard dies after ~5s and reverts to the Apple keyboard, or "turns off randomly" | Reviews 2026-08-29, 2026-08-07, 2026-08-05 ("since iOS26"), 2026-09-05. Also an App Store review quote "randomly switches back to the iPhone keyboard" (apps.apple.com reviews page snippet). | Likely jetsam kill or host-app switching (platform) [I]. See memory limits (Section 4). Possibly worse in Gboard because it is unmaintained [I]. |
| Gboard disappears from the Keyboards list, or needs reinstalling | Reviews 2026-08-12, 2026-10-27, 2026-11-08. Google Help documents this: it can vanish after an update. | Google-documented iOS behavior [V]: https://support.google.com/gboard/answer/9058584?co=GENIE.Platform%3DiOS. Likely Apple extension registration plus an unmaintained app [I]. |
| "null" next to the Gboard name in Settings | Google Help documents the fix (remove and re-add) [V]. | Gboard packaging or display-name bug; Google acknowledges it. |
| Crashes and freezes, especially on iOS 26/27 and Duo | Reviews 2026-10-12 ("constantly crashes on iOS 27"), 2026-11-15, 2026-08-13. | Mostly Gboard being unmaintained; some is Apple instability. |
| Stuck oversized key-preview popups on Duo | Reviews 2026-11-06 and 2026-11-27. | Gboard (unupdated for the new form factor). |
| Typing lag and dropped keystrokes | Reviews 2026-09-28, 2026-11-02, 2026-08-11. Also iOS 26's own keyboard lag, unfixed in 26.3 per https://www.macobserver.com/news/ios-26-3-keyboard-issues-whats-fixed-and-whats-not/. | Both Gboard and Apple. |
| Voice typing: mic opens another app, freezes, or crashes; the "hide mic" toggle is broken; the first dictated word is not capitalized; Persian, Bengali, Farsi and Amharic voice poor | Reviews 2026-11-15, 2026-08-10, 2026-08-15, 2026-09-15, 2026-08-09, 2026-09-06. | **Platform limit plus Gboard.** Extensions cannot record audio (below). Gboard's workaround apparently bounces through an app [I]. Capitalization is a Gboard bug. |
| Autocorrect quality (wrong words, offensive substitutions) | Reviews 2026-09-08, 2026-09-22, 2026-09-03, 2026-08-25 (Ukrainian), 2026-08-15 | Gboard model/dictionary quality. Offensive-word filter exists as a setting. |
| Not capitalizing at the start of a new message or reply | Reviews 2026-08-13, 2026-08-27 | Gboard bug. The context-before-input handling may mishandle empty fields [I]. |
| Glide accuracy regressions | Reviews 2026-08-17, 2026-09-19 | Gboard (some reviews praise it, e.g. 2026-09-26). |
| Custom theme does not stick in dark mode, or ignores the chosen theme on iPad | Reviews 2026-09-20, 2026-09-22, 2026-10-04 | Gboard bug. |
| Settings do not save or apply (number row, period key) | Reviews 2026-08-16, 2026-09-10, 2026-11-09 | Gboard, or the shared-container write failing without Full Access (platform) [I]. |
| Not matching iOS 26/27 visual design ("needs Liquid Glass") | Reviews 2026-12-01, 2026-09-15 | Gboard unupdated. Apple's Liquid Glass is documented at https://www.apple.com/au/newsroom/2025/06/apple-introduces-a-delightful-and-elegant-new-software-design/ [V]. Whether the system keyboard itself changed is not covered by a source I read. |
| No taller/resizable or one-handed layout; no clipboard; no number row; no dictionary sync | Many reviews. "Not saving my dictionary on iPhone" 2026-12-01. | Missing features. Height resizing is possible via Auto Layout [V], so this is not an Apple limit. |
| Cannot type in secure or phone-pad fields | Expected | **Apple platform behavior** [V]: https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface. |
| Dictation unavailable inside the keyboard | Review 2026-10-19 | **Platform**: no microphone in extensions. |
| Language gaps, and Chinese punctuation clipping on iOS 18.7.8 | Reviews 2026-09-16, 2026-10-07, 2026-09-10 | Gboard. |
| Full Access distrust | Reviews 2026-12-07, 2026-08-06 | Apple's Full Access warning plus privacy concerns. Gboard needs it for search and voice. |
| 4+ years without updates | Reviews 2026-09-28, 2026-10-02, and others | Google. |

**Apple-side keyboard problem:** iOS 26 itself has typing lag, key misregistration and glitches (Mac Observer, Feb 2026). A new third-party keyboard will inherit these [I].

---

## 4. iOS keyboard-extension platform constraints

**Memory**
- Real-world ceiling is roughly **60–70 MB**. KeyboardKit docs say "~60-70 MB", with instant termination above it: https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/ [S].
- An engineering write-up measured about 60 MB of `phys_footprint` [S]: https://douhouse.com/engineering/ios-keyboard-extension-three-hard-constraints/. Termination leaves no crash log, and iOS just reverts to the previous keyboard. That is exactly the "reverts to Apple keyboard" symptom in Section 3.
- Findings from that article [S]:
  - Memory-map dictionaries (`Data(options: .mappedIfSafe)`). It took the baseline from 52 MB to 27 MB.
  - `UIInputViewController` retains its view across host apps. Tear down the view in `deinit`, deferred one main-queue turn, not in `viewWillDisappear`.
  - Avoid dispatching to `DispatchQueue.global()` per language switch.
- The ~50 MB figure on GitHub (https://github.com/agent67-atlas/apple-developer-guide/blob/main/docs/keyboard-extensions.md) is lower-quality and disagrees with the above [S]. Treat the limit as device- and iOS-dependent and budget 40 MB or less.
- Large ML models are risky. Core ML or custom models must be memory-mapped and small [I].

**Text proxy (UITextDocumentProxy)** — API surface from https://developer.apple.com/documentation/uikit/uitextdocumentproxy.md [V]:
- `documentContextBeforeInput` and `documentContextAfterInput`, `selectedText`, `hasText`, `insertText`, `deleteBackward`, `adjustTextPosition(byCharacterOffset:)`, `setMarkedText` and `unmarkText` (marked text can render autocomplete), `documentIdentifier`, and `documentInputMode`. Apple's "Handling text interactions" article: https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards.
- Notes from the Apple docs:
  - **Cursor movement is by character offset only.** There is no vertical or line API. This is the platform reason Gboard's spacebar cursor is horizontal-only [I from V].
  - Apple's article implements autocapitalization by shifting the cursor and re-inserting the character.
  - Selection is read-only. The archived guide says a custom keyboard cannot select text or reach the host's edit menu [V].
  - It also says there are no inline autocorrect controls near the insertion point [V].
- `UITextInputDelegate` callbacks (`textWillChange` and friends) receive a nil argument [V].
- Context length limits and stale-context behavior (context is often truncated to the current paragraph, and `adjustTextPosition` can race with the host) are widely reported but not covered by the Apple pages I read. Verify empirically [I].
- Keyboard-type traits (`keyboardType`, `returnKeyType`, `autocapitalizationType`, smart quotes) are available through the proxy [V]. A "no suggestions" trait should be respected.

**Fields and apps where it never appears** [V]:
- Secure text fields and phone pads (`phonePad`, `namePhonePad`) force the system keyboard.
- Apps can opt out of all third-party keyboards via `shouldAllowExtensionPointIdentifier`.

**Globe key and dictation**
- Use `needsInputModeSwitchKey`, `handleInputModeList(from:with:)` and `advanceToNextInputMode()` [V].
- Face ID iPhones show the system globe and dictation row below your view [V].

**Full Access (open access)** — https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard [V]
- Without it: no network, no writing to the App Group container (reading is allowed), and no microphone or speaker access. Common-words lexicon (`UILexicon`) and text shortcuts still work.
- With it: network, shared-container writes, Location and Contacts (with permission), iCloud, and so on.
- Detect via `hasFullAccess`.
- The system pasteboard also needs it, and shared-container writes fail silently without it [S, douhouse].
- **Haptics:** a 2022 Stack Overflow thread reports `UIImpactFeedbackGenerator` fails in extensions with Core Haptics errors, and says it needs Full Access: https://stackoverflow.com/questions/72099369/how-to-use-uiimpactfeedbackgenerator-in-a-keyboard-extension-app [S]. KeyboardKit says full access is required for haptic feedback (https://deepwiki.com/KeyboardKit/KeyboardKit/2.1-basic-setup) [S]. The douhouse article says haptics need no permission [S].
- Treat haptic permission as **conflicting**. Test on iOS 17, 26 and 27 with Full Access on and off.
- **Key click sound:** `AudioServicesPlaySystemSound` needs no Full Access and respects the silent switch [S, douhouse]. Alternatively `UIDevice.playInputClick()` with `UIInputViewAudioFeedback`, which only sounds if the user enabled Keyboard Clicks [V]: https://developer.apple.com/documentation/uikit/uiinputviewaudiofeedback/enableinputclickswhenvisible.

**Microphone / dictation**
- Apple documents "No access to microphone and speaker" without open access [V], and the archived guide says extensions have no mic access at all [V].
- A Feb 2025 Apple Developer Forums report says recording fails even with Full Access plus mic permission (AVAudio error 561145187, FB16791704) [S, via https://transcribier.com/iphone-dictation-keyboard].
- All third-party voice keyboards use the pattern "keyboard triggers recording in the container app, then text is inserted" (Transcribier; KeyboardKit says the same, per Transcribier) [S].
- **Option for a clone:** set `hasDictationKey = true` to let Apple's own dictation mic appear. Be aware that does not replicate Gboard's cloud voice typing.
- Guideline 4.4.1 says keyboards must not launch other apps besides Settings. Bouncing to your own app is a review risk [V on the rule; I on the risk].

**App Store Review Guideline 4.4.1** [V]: https://developer.apple.com/app-store/review/guidelines/ (§4.4.1). Keyboard extensions:
- Must provide keyboard input functionality.
- Must follow Sticker guidelines if they include images or emoji.
- Must provide a way to the next keyboard.
- **Must remain functional without full network access and without requiring Full Access.**
- Must collect user activity only to enhance the keyboard on the device.
- **Must not** launch other apps besides Settings.
- **Must not** repurpose keyboard buttons for other behaviors, for example holding Return to launch the camera.
- The containing app needs real utility. See also Apple's "Leverage your containing app" section (the interface article above).

**On-device autocorrect and glide**
- `UITextChecker` provides `guesses` and `completions` [V]: https://developer.apple.com/documentation/uikit/uitextchecker. A community note says `completions` returns alphabetical order, not ranked [S]: https://github.com/Emasoft/emasoft-complete-ios-app-authoring/blob/main/skills/text-editing/references/spell-autocorrect.md. It is too weak to match Gboard quality, so you need your own n-gram or neural model [I].
- `UILexicon` supplies contacts' unpaired names, text shortcuts, and common words, with Full Access off [V].
- Glide typing is entirely your own implementation. See Section 5.
- Gesture input requires a gesture overlay across the whole view. Prototypes exist (below).

**iOS 26 / 27 specifics**
- I found no Apple documentation of new keyboard-extension APIs in iOS 26 or 27. The iOS 27 UIKit roundup has none (https://ikyle.me/blog/2026/whats-new-in-uikit-ios-27) [S]. The Duo globe/dictation inset issue is the notable change (Section 2). The main modern risk is system keyboard bugs and form factors.
- `selectedText` and `setMarkedText` are current documented API [V].

---

## 5. Existing open-source and commercial references

| Resource | What it gives | License / notes |
|---|---|---|
| **KeyboardKit** (https://github.com/KeyboardKit/KeyboardKit) | SwiftUI keyboard engine: layouts, callouts, themes, feedback, dictation helper, App Group sync. | **Closed-source, binary framework, commercial.** README says "closed-source". LICENSE: "free to start using", pro features need a license, no reverse engineering [V]. 1.9k stars. **Pro pricing:** $50/month (1 language, autocomplete and autocorrect), $150 (5 languages, AI, in-keyboard typing, split keyboard), $500 (110+ languages, emoji keyboard, themes, clipboard, dictation, swipe-typing support). Business needs a company above $10M revenue or an app above $1M [V]: https://keyboardkit.com/pricing. **No glide engine:** KeyboardKit 11 adds only a drag-overlay for gesture capture and requires you to supply the decoder (https://keyboardkit.com/blog/2026/10/01/keyboardkit-11-is-out) [V]. **Standard licenses validate over the network, so they need Full Access.** That conflicts with guideline 4.4.1 unless you use the offline Business tier [V]. |
| **giellakbd-ios** (https://github.com/divvun/giellakbd-ios) | Open-source re-implementation of Apple's keyboard, built for localized layouts. | MIT / Apache dual [V]. Good base for layout engine and popups. |
| **tasty-imitation-keyboard** (https://github.com/archagon/tasty-imitation-keyboard) | Imitation of the iOS 8 keyboard, Swift. | Old, iOS 8-era; use as architecture reference only [I]. |
| **GlideTypeAI** (https://github.com/daniel-silva-perez/GlideTypeAI) | iOS keyboard with an offline pure-Swift swipe decoder (shape score + letter-sequence + context), candidate bar, space gestures. | Early MVP. I did not verify its license or quality. |
| **KanaShark** (https://github.com/toyoshin5/KanaShark) | SwiftPM SHARK2-based gesture typing (Japanese). | License unverified. Useful as a SHARK2 reference [S]. |
| **FlorisBoard** (https://github.com/florisboard/florisboard) | Android keyboard with a Kotlin statistical glide classifier scoring candidates by path proximity to key positions (https://deepwiki.com/florisboard/florisboard/7.2-glide-typing) [S]. | I did not verify the license in this session. Check the repo's LICENSE before reusing. |
| **HeliBoard / OpenBoard / AOSP LatinIME** | Dictionaries, suggestion engine design. | HeliBoard is GPL v3 over Apache 2.0 AOSP code. **Glide typing there needs a closed-source library** [V]: https://github.com/HeliBorg/HeliBoard. GPL is incompatible with App Store distribution of proprietary code in practice [I]. Use for design reference only. |
| **SHARK2 (Kristensson & Zhai 2004)** | The standard gesture-typing algorithm. | Academic paper; not cited in my fetched sources beyond KanaShark and GlideTypeAI, so verify the reference yourself [I]. |
| **wordfreq** (https://github.com/rspeer/wordfreq/blob/master/NOTICE.md) | Multilingual word frequency data. | Code Apache 2.0, data CC BY-SA 4.0 with per-source terms (OpenSubtitles attribution, etc.) [V]. **Share-alike affects redistributed word lists.** Get a legal opinion before shipping derived dictionaries in a closed app. |
| **Noto Emoji** (https://github.com/googlefonts/noto-emoji) | Emoji artwork. | Fonts OFL 1.1, tools and most images Apache 2.0 [V]. |

**Other iOS keyboard references:** Apple HIG on onscreen keyboards is linked from the Apple docs above. Figma community iOS keyboard kits give approximate system layout measurements, but I did not read their numbers: https://www.figma.com/community/file/1052896510224445653/ios-keyboard-kit.

---

## 6. Gaps and what I could not verify
- Gboard iOS visual specs: hex colors, fonts, exact dimensions, corner radii, popup shape, animation timing, haptic style. No public source found.
- Whether Gboard iOS supports swipe-left-on-backspace word deletion. Beebom says no, but unverified.
- Whether iOS 26 or 27 changed keyboard-extension memory limits or added new APIs. I found no first-party statement.
- Exact `documentContextBeforeInput` length limits.
- Gboard's real voice-typing mechanism on iOS. Reviews hint it hands off to an app (the mic "takes you to some app" and a "Google keyboard app" screen appears), but this is inferred, not confirmed.
- Reddit r/gboard and r/iphone threads (e.g. https://www.reddit.com/r/gboard/comments/14zdudw/is_the_ios_version_abandoned/, https://www.reddit.com/r/gboard/comments/1plxjk2/why_is_gboard_on_ios_such_a_pos/): only snippets were readable. The first is from 2023; one snippet says "Glad Gboard still works on iOS17" and another says auto-capitalization at sentence start and shortcuts stopped working under iOS 17 [S].
- MacRumors forums and Apple Developer Forums threads: not readable by fetch.
- The App Store ratings average and count come from the lookup endpoint snapshot, and the review text from the iTunes RSS feed. Both are anecdotal.

## 7. Practical implications for the build (inferences)
1. Budget memory under about 40 MB. Memory-map dictionaries and word indexes. Test on a low-RAM device with background apps open.
2. Design for Full Access off by default (guideline 4.4.1). Gate GIFs, search and the shared App Group on it, and show clear explanations instead of dead controls.
3. Voice: use `hasDictationKey = true` for Apple dictation, or accept review risk with an app hand-off.
4. Glide: write your own SHARK2-style decoder with a compact language model. Neither KeyboardKit nor Apple provides one.
5. GIFs: use Klipy or Giphy (Tenor's third-party API is gone). Respect their attribution and key rules.
6. Do not copy Emoji Kitchen or Gboard branding and assets. Use Noto-based or original art.
7. Expect a pixel-matching job based on screenshots and video from a real Gboard install. Measure on several devices, including Duo and iPad.
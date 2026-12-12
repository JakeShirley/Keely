# App Store preparation

## Guideline 4.4.1 (keyboard extensions) checklist

- [x] **Provides keyboard input.** Full QWERTY with numbers and symbols.
- [x] **Works without Full Access and without network.** Typing, autocorrect, predictions, emoji, emoticons, themes and settings need neither. GIFs show an explanatory gate instead of failing.
- [x] **Provides a way to the next keyboard.** Our globe key appears when `needsInputModeSwitchKey` is true; it calls `handleInputModeList`, or `advanceToNextInputMode` under VoiceOver.
- [x] **Does not launch other apps.** The keyboard never opens URLs.
- [x] **Does not repurpose keys.** Long-presses only show alternates.
- [x] **Collects user activity only on device, to improve the keyboard.** The personal dictionary stays in the extension container; there is no analytics.
- [x] **Emoji/images follow sticker guidelines.** Apple Color Emoji font only; GIFs come from GIPHY under its terms, with "Powered by GIPHY" attribution.
- [x] **The container app has real utility.** Onboarding, settings, themes with photo import, privacy, Full Access explanation, and a try-it field.

## Branding

- [x] No Google or Gboard name, logo or assets. The toolbar has no equivalent of the "G" button; no Emoji Kitchen.
- [x] **Product name:** Keely (`Config/Branding.xcconfig`; see README › Renaming).
- [ ] Final app icon. The current icon (`Tools/icon/make_icon.py`) is an original placeholder.
- [ ] Trademark search for the chosen name.

## Data licenses (see `THIRD_PARTY_NOTICES.txt`, shown in the app under Acknowledgements)

- [ ] **Helium314 `main_en_US__experimental` word list (dictionary + next-word data). Confirm the license before release.** Its source lists (Leipzig Corpora Collection) are CC BY 4.0, which is fine with attribution. But the repository's top-level LICENSE is GPL-3 and its README doesn't say which license covers the compiled list. Ask the author (Helium314 on Codeberg) to confirm CC BY 4.0 for the list. Fallback: rebuild equivalent data directly from the Leipzig corpora (CC BY), as Tools/dictgen's inputs are swappable.
- [x] **Unicode emoji data and CLDR annotations:** Unicode License v3; the notice is included.
- [x] **Curated frequency ranking, bigrams and blocklist:** authored for this project.
- [ ] Avoid wordfreq and OpenSubtitles lists (CC BY-SA), FUTO models (FUTO Source First License) and GPL dictionaries.

## GIFs

- [ ] Get a **production GIPHY API key** (the beta key is rate-limited to 100 calls/hour). Put it in `Config/Secrets.xcconfig`. Without a key the GIF panel says GIF search isn't set up.
- [ ] Confirm GIPHY's SDK/API terms for keyboards: attribution placement, analytics pingbacks (implemented via `onsent`), and content rating (`pg-13` today).
- [x] **Klipy fallback.** Klipy is available through `TenorCompatibleProvider.klipy` (`KLIPY_API_KEY`). Verify its base URL with Klipy.

## Privacy nutrition label (proposed)

- **Data not collected.** Typed text, learned words and recents never leave the device.
- **GIF search terms** go to GIPHY only when the user searches with Full Access on. List this as "Search history, not linked to the user, not used for tracking", or confirm GIPHY's processing terms first.
- **Privacy policy URL:** required. Base it on the in-app Privacy screen.

## Release engineering

- [ ] Set `DEVELOPMENT_TEAM` and register the App Group `group.<bundle prefix>` for both targets.
- [ ] Localize `CFBundleDisplayName` if more locales ship. Both targets already set it, which avoids the "null" name in Settings.
- [ ] Screenshots: iPhone 6.9", iPhone Duo, iPad 13". Use `-focusTryIt` for keyboard shots.
- [ ] Run memory profiling on device (see docs/testing.md §3).

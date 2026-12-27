# Common tasks. Requires Xcode 27+ and XcodeGen (`brew install xcodegen`).
SIM ?= Keely-iPhone17Pro
SIM_TYPE ?= iPhone 17 Pro
DEST ?= platform=iOS Simulator,name=$(SIM)

.PHONY: project build sim test test-engine test-sim demo data lm icon clean

project:            ## Stamp the version and changelog, then generate Keely.xcodeproj from project.yml
	Tools/release/stamp-build.sh
	xcodegen generate

build: project      ## Build app + keyboard for the simulator
	xcodebuild -project Keely.xcodeproj -scheme Keely -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/xcode build CODE_SIGN_IDENTITY=-

sim:                ## Create the test simulator ($(SIM)) with the keyboard enabled
	@xcrun simctl list devices | grep -q "$(SIM) (" || xcrun simctl create "$(SIM)" "$(SIM_TYPE)"
	xcrun simctl boot "$(SIM)" 2>/dev/null || true
	xcrun simctl spawn "$(SIM)" defaults write .GlobalPreferences AppleKeyboards -array "com.jakeshirley.keely.keyboard" "en_US@sw=QWERTY;hw=Automatic" "emoji@sw=Emoji"
	xcrun simctl spawn "$(SIM)" defaults write .GlobalPreferences AppleKeyboardsExpanded -bool YES
	xcrun simctl shutdown "$(SIM)" && xcrun simctl boot "$(SIM)"

test: test-engine test-sim

test-engine:        ## Engine unit tests on the Mac host (fast)
	cd Packages/KeyboardEngine && swift test

test-sim: project   ## Hosted + UI tests on $(SIM) (run `make sim` once; UI tests skip unless the keyboard is enabled)
	xcodebuild -project Keely.xcodeproj -scheme Keely -destination '$(DEST)' -derivedDataPath .build/xcode test CODE_SIGN_IDENTITY=-

demo:               ## Record the scripted feature tour on $(SIM) to .build/demo (video + screenshots in demo.xcresult)
	Tools/record_demo.sh "$(SIM)" .build/demo

data:               ## Regenerate dictionary, place and emoji data (downloads Helium314 / Census / USGS GNIS / Unicode / CLDR)
	python3 Tools/dictgen/build_dictionary.py
	python3 Tools/emojigen/build_emoji.py

lm:                 ## Retrain and quantize the bundled neural language model (en_US.klm, requires PyTorch)
	python3 Tools/lmgen/train_lm.py

icon:               ## Regenerate the placeholder app icon
	python3 Tools/icon/make_icon.py

clean:
	rm -rf .build Keely.xcodeproj Packages/KeyboardEngine/.build

#!/bin/bash
# Records the scripted feature tour (KeyboardUITests/DemoTourUITests) on a
# simulator. Usage: Tools/record_demo.sh [simulator-name] [output-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
SIM=${1:-Keely-iPhone17Pro}
OUT=${2:-.build/demo}
mkdir -p "$OUT"
UDID=$(xcrun simctl list devices | grep "$SIM (" | head -1 | grep -oE '[0-9A-F-]{36}')
xcodegen generate -q
xcrun simctl boot "$UDID" 2>/dev/null || true
LOG="$OUT/xcodebuild.log"
rm -rf "$OUT/demo.xcresult"
TEST_RUNNER_KEELY_DEMO=1 xcodebuild -project Keely.xcodeproj -scheme Keely -destination "id=$UDID" \
  -derivedDataPath .build/xcode test CODE_SIGN_IDENTITY=- -only-testing:KeyboardUITests/DemoTourUITests \
  -resultBundlePath "$OUT/demo.xcresult" > "$LOG" 2>&1 &
XCB=$!
# Start recording once the tour starts so the video skips the build.
until grep -q "testDemoTour\]' started" "$LOG" 2>/dev/null; do
  kill -0 $XCB 2>/dev/null || { echo "xcodebuild exited early; see $LOG"; exit 1; }
  sleep 0.5
done
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/raw.mp4" > /dev/null 2>&1 &
REC=$!
wait $XCB || true
kill -INT $REC; wait $REC || true
grep -E "Test Case .*(passed|failed|skipped)" "$LOG" || true
echo "video: $OUT/raw.mp4"

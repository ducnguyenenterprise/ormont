#!/bin/sh
# Saves a picture of every screen and state on one simulator, in light and dark, portrait and landscape.
#
#   ios/capture-screens.sh <simulator-udid> <output-folder>
#
# SERVER=http://127.0.0.1:8080 adds the sync screens; start `ormont-server` there first.
# APPEARANCES and ORIENTATIONS narrow the run; TEXT_SIZE sets a Dynamic Type category.
# DERIVED_DATA keeps build output where you want it.
set -eu

udid=$1
mkdir -p "$2"
output=$(cd "$2" && pwd)
project=$(cd "$(dirname "$0")" && pwd)/Ormont.xcodeproj
derived=${DERIVED_DATA:-${TMPDIR:-/tmp}/ormont-screens}

run() {
  xcodebuild -project "$project" -scheme Ormont -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath "$derived" -skipMacroValidation -quiet "$@"
}

# The simulator saves what the screen shows as a portrait picture, whichever way it is held.
turn_upright() {
  for picture in "$1"/*.png; do
    size=$(sips -g pixelWidth -g pixelHeight "$picture" | awk '/pixel/ { printf "%s ", $2 }')
    if [ "${size%% *}" -lt "$(echo "$size" | awk '{ print $2 }')" ]; then
      sips -r 270 "$picture" >/dev/null
    fi
  done
}

xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3
xcrun simctl privacy "$udid" revoke location com.ormont.app
# A new simulator would otherwise cover the first keyboard with a typing tip.
xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
run build-for-testing

for appearance in ${APPEARANCES:-light dark}; do
  for orientation in ${ORIENTATIONS:-portrait landscape}; do
    export TEST_RUNNER_SHOTS_DIR="$output/$appearance-$orientation"
    xcrun simctl ui "$udid" appearance "$appearance"
    export TEST_RUNNER_SHOTS_APPEARANCE="$appearance"
    export TEST_RUNNER_SHOTS_ORIENTATION="$orientation"
    if [ -n "${SERVER:-}" ]; then export TEST_RUNNER_SHOTS_SERVER="$SERVER"; fi
    if [ -n "${TEXT_SIZE:-}" ]; then export TEST_RUNNER_SHOTS_TEXT_SIZE="$TEXT_SIZE"; fi
    run test-without-building -only-testing:OrmontUITests/ScreenshotTests \
      -only-testing:OrmontTests/ScreenRenderTests ||
      echo "Some captures failed for $appearance $orientation." >&2
    if [ "$orientation" = landscape ]; then turn_upright "$output/$appearance-$orientation"; fi
  done
done

xcrun simctl status_bar "$udid" clear
xcrun simctl ui "$udid" appearance light

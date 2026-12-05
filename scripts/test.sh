#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# Pass a full xcodebuild destination if your simulator differs.
destination="${1:-platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0}"
xcodegen generate
# Live generation needs downloaded system assets, independently of API availability.
# Opt in on a prepared runtime with a second --live-ai argument.
model_checks=()
if [[ "${2:-}" != "--live-ai" ]]; then
  model_checks=(-skip-testing:WatchWorkoutProTests/OnDeviceWorkoutAITests/testAvailableModelGeneratesValidatedDraftWithoutSaving)
fi
xcodebuild -project WatchWorkoutPro.xcodeproj -scheme WatchWorkoutPro \
  -destination "$destination" -derivedDataPath build \
  -parallel-testing-enabled NO -collect-test-diagnostics never "${model_checks[@]}" test

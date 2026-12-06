#!/bin/bash
set -euo pipefail
id="$1"
app=nl.jknaapen.fladder
xcrun simctl install "$id" build/ios/iphonesimulator/Runner.app
data="$(xcrun simctl get_app_container "$id" "$app" data)/tmp"
mkdir -p "$data"
cp .github/ios-smoke/clip.mp4 "$data/clip.mp4"
swiftc .github/ios-smoke/colors.swift -o "$RUNNER_TEMP/colors"
# Debug Flutter engines require a debugger on some simulator runtimes.
flutter run -d "$id" --debug --flavor production --use-application-binary build/ios/iphonesimulator/Runner.app -t lib/ios_smoke.dart > "$RUNNER_TEMP/flutter-run.log" 2>&1 &
trap 'tail -100 "$RUNNER_TEMP/flutter-run.log"; cat "$data/failure" "$data/events" 2>/dev/null || true' EXIT
for i in {1..100}; do
  [[ -f "$data/failure" ]] && exit 1
  [[ -f "$data/ready" ]] && break
  sleep 1
done
cat "$data/ready"
original_pid="$(sed -E 's/pid=([0-9]+).*/\1/' "$data/ready")"
moving_video() {
  local seen_red=0 seen_blue=0
  for i in {1..18}; do
    xcrun simctl io "$id" screenshot "$RUNNER_TEMP/frame.png" 2>/dev/null
    local color
    color="$("$RUNNER_TEMP/colors" "$RUNNER_TEMP/frame.png")"
    [[ "$color" == red ]] && seen_red=1
    [[ "$color" == blue ]] && seen_blue=1
    if [[ "$seen_red" == 1 && "$seen_blue" == 1 ]]; then
      echo "Observed both video colors on screen ($1)"
      return 0
    fi
    sleep 0.3
  done
  echo "Missing changing video ($1)"
  return 1
}
moving_video inline
if grep -q 'supported=true' "$data/ready"; then
  echo start > "$data/command"
  for i in {1..20}; do [[ -f "$data/manual" ]] && break; sleep 1; done
  grep -q true "$data/manual"
  grep -q 'state true' "$data/events"
  xcrun simctl launch "$id" com.apple.Preferences
  moving_video 'manual PiP over Settings'
  returned_pid="$(xcrun simctl launch "$id" "$app" | awk '{print $NF}')"
  [[ "$returned_pid" == "$original_pid" ]]
  echo stop > "$data/command"
  for i in {1..12}; do grep -q 'state false' "$data/events" && break; sleep 1; done
  grep -q 'state false' "$data/events"
  echo arm > "$data/command"
  for i in {1..12}; do [[ -f "$data/armed" ]] && break; sleep 1; done
  grep -q true "$data/armed"
  moving_video 'inline before automatic PiP'
  xcrun simctl launch "$id" com.apple.Preferences
  moving_video 'automatic PiP over Settings'
  [[ "$(grep -c 'state true' "$data/events")" -ge 2 ]]
  returned_pid="$(xcrun simctl launch "$id" "$app" | awk '{print $NF}')"
  [[ "$returned_pid" == "$original_pid" ]]
  echo stop > "$data/command"
  sleep 2
else
  echo "AVKit reported PiP unavailable on this simulator"
fi
for i in {1..3}; do
  xcrun simctl launch "$id" com.apple.Preferences
  sleep 2
  returned_pid="$(xcrun simctl launch "$id" "$app" | awk '{print $NF}')"
  [[ "$returned_pid" == "$original_pid" ]]
  moving_video "return $i (same PID)"
done

#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
root=${BUILD_ROOT:-"$HOME/.cache/screenshots-polish/miradita"}
export TMPDIR="$HOME/.cache/screenshots-polish/tmp"
mkdir -p "$TMPDIR" "$root/raw"
spec=scripts/screenshots.json
field() { plutil -extract "$1" raw -o - "$spec"; }
build() {
  nice -n 10 xcodebuild -jobs 3 -project Miradita.xcodeproj -scheme "$1" \
    -configuration Debug -destination "$2" -derivedDataPath "$root/dd-$1" "${@:3}" build
}
sim() {
  python3 -c 'import subprocess, sys
subprocess.run(["xcrun", "simctl", *sys.argv[1:]], timeout=120, check=True)' "$@"
}
lookup_udid() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
d = json.load(sys.stdin)
target = sys.argv[1]
for devs in d["devices"].values():
    for dev in devs:
        if dev["name"] == target:
            print(dev["udid"])
            sys.exit(0)
' "$1"
}
capture_sim() (
  target=$1; dev=$2; scheme=$3; bundle=$4; is_tv=$5; shift 5
  id=$(lookup_udid "$dev")
  if [[ -z "$id" ]]; then
    id=$(xcrun simctl create "Miradita-$target-$$" "$dev")
    trap 'xcrun simctl delete "$id"' EXIT
  else
    trap 'xcrun simctl shutdown "$id" 2>/dev/null || true' EXIT
  fi
  xcrun simctl bootstatus "$id" -b
  sleep 5
  if [[ "$is_tv" == "0" ]]; then
    sim status_bar "$id" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
  fi
  prod=$([[ "$is_tv" == "1" ]] && echo "Debug-appletvsimulator" || echo "Debug-iphonesimulator")
  if ! xcrun simctl install "$id" "$root/dd-$scheme/Build/Products/$prod/$scheme.app"; then
    xcrun simctl shutdown "$id" 2>/dev/null || true
    xcrun simctl bootstatus "$id" -b
    sleep 5
    sim install "$id" "$root/dd-$scheme/Build/Products/$prod/$scheme.app"
  fi
  mkdir -p "$root/raw/$target"
  for slide_spec in "$@"; do
    sid=${slide_spec%%:*}
    arg=${slide_spec#*:}
    xcrun simctl terminate "$id" "$bundle" 2>/dev/null || true
    sleep 1
    if [[ -n "$arg" ]]; then
      sim launch "$id" "$bundle" "$arg"
    else
      sim launch "$id" "$bundle"
    fi
    sleep 7
    sim io "$id" screenshot "$root/raw/$target/$sid.png"
  done
)

mobile=$(field app.scheme)
mobile_id=$(field app.bundle_id)
build "$mobile" "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
capture_sim iphone-6-9 "iPhone 18 Pro Max" "$mobile" "$mobile_id" 0 "dashboard:" "showcase:--screenshot-showcase" "host:--screenshot-host"
capture_sim ipad-13 "iPad Pro 13-inch (M5)" "$mobile" "$mobile_id" 0 "dashboard:" "showcase:--screenshot-showcase" "host:--screenshot-host"

tv=$(field targets.apple-tv.scheme)
tv_id=$(field targets.apple-tv.bundle_id)
build "$tv" "generic/platform=tvOS Simulator" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
capture_sim apple-tv "Apple TV 4K (4th generation) (at 1080p)" "$tv" "$tv_id" 1 "dashboard:" "showcase:--screenshot-showcase"

mac=$(field targets.macos.scheme)
build "$mac" "platform=macOS" CODE_SIGNING_ALLOWED=NO
mkdir -p "$root/raw/macos"
nice -n 10 swift scripts/capture-window.swift "$root/dd-$mac/Build/Products/Debug/$mac.app" "$root/raw/macos/dashboard.png"
nice -n 10 swift scripts/capture-window.swift "$root/dd-$mac/Build/Products/Debug/$mac.app" "$root/raw/macos/showcase.png" --screenshot-showcase
nice -n 10 swift scripts/capture-window.swift "$root/dd-$mac/Build/Products/Debug/$mac.app" "$root/raw/macos/host.png" --screenshot-host

nice -n 10 uv run --with pillow==12.2.0 python scripts/frame_asc_screenshots.py "$root/raw"

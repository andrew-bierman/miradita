#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=${BUILD_ROOT:-"$PWD/.build/screenshots"}
export TMPDIR="$root/tmp"
mkdir -p "$TMPDIR" "$root/raw"
spec=scripts/screenshots.json
field() { plutil -extract "$1" raw -o - "$spec"; }
build() {
  nice -n 10 xcodebuild -jobs 3 -project Miradita.xcodeproj -scheme "$1" \
    -configuration Release -destination "$2" -derivedDataPath "$root/$1" "${@:3}" build
}
# A newly booted simulator can report ready while its installation service hangs.
sim() {
  python3 -c 'import subprocess, sys
subprocess.run(["xcrun", "simctl", *sys.argv[1:]], timeout=120, check=True)' "$@"
}
capture() (
  id=$(xcrun simctl create "Miradita-$1-$$" "$2")
  trap 'xcrun simctl delete "$id"' EXIT
  for round in 1 2; do
    if [[ "$round" == 2 ]]; then sim shutdown "$id"; fi
    xcrun simctl bootstatus "$id" -b
    sim install "$id" "$root/$mobile/Build/Products/Release-iphonesimulator/$mobile.app" || continue
    sim launch "$id" "$(field app.bundle_id)" || continue
    for attempt in {1..8}; do
      sleep 6
      sim io "$id" screenshot "$root/raw/$1.png" || break
      if nice -n 10 swift scripts/check-demo.swift "$root/raw/$1.png"; then
        exit 0
      fi
    done
  done
  echo "Dashboard did not load on $1" >&2
  exit 1
)
mobile=$(field app.scheme)
# Simulator-only ad hoc signing embeds the app identifier required by Keychain.
build "$mobile" 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
capture iphone-6-9 'iPhone 17 Pro Max'
capture ipad-13 'iPad Pro 13-inch (M5)'
mac=$(field targets.macos.scheme)
build "$mac" 'platform=macOS' CODE_SIGNING_ALLOWED=NO
nice -n 10 swift scripts/capture-window.swift "$root/$mac/Build/Products/Release/$mac.app" "$root/raw/macos.png"
nice -n 10 swift scripts/check-demo.swift "$root/raw/macos.png"
nice -n 10 uv run --with pillow==12.2.0 python scripts/frame_asc_screenshots.py "$root/raw"

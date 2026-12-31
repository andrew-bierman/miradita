#!/usr/bin/env bash
# Regenerate every App Store screenshot on a Mac: build, capture real app screens, frame them.
# usage: scripts/app_store_screenshots.sh [iphone-6-9 ipad-13 apple-tv macos]   (default: all)
# Uses its own throwaway simulators and launches the Mac app hidden, so nothing appears on screen.
# Never uploads anything; App Store Connect is only changed by the asc-submit workflow.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
root=${BUILD_ROOT:-"$HOME/.cache/miradita-screenshots"}
raw="$root/raw"
spec=scripts/screenshots.json
mkdir -p "$raw"

query() { python3 -I -c 'import json,sys
value = json.load(open(sys.argv[1]))
for key in sys.argv[2].split("/"): value = value[key]
print(" ".join(value) if isinstance(value, list) else " ".join(value.keys()) if isinstance(value, dict) else value)' "$spec" "$1"; }

# The asset catalog holds only launcher icons, which no capture shows. Leaving it out also avoids
# actool failing without a message on some Xcode 27 installs.
build() { # scheme destination derived-data [settings...]
  local scheme=$1 destination=$2 data=$3; shift 3
  nice -n 10 xcodebuild -jobs 3 -project Miradita.xcodeproj -scheme "$scheme" -configuration Debug \
    -destination "$destination" -derivedDataPath "$data" \
    EXCLUDED_SOURCE_FILE_NAMES=Assets.xcassets ASSETCATALOG_COMPILER_APPICON_NAME= "$@" build \
    > "$root/build-$scheme.log" 2>&1 || { grep -E "error:|BUILD" "$root/build-$scheme.log" >&2; exit 1; }
}

sim=""
cleanup() { if [[ -n "$sim" ]]; then xcrun simctl shutdown "$sim" 2>/dev/null || true; xcrun simctl delete "$sim" || true; sim=""; fi; }
trap cleanup EXIT

capture_simulator() { # target
  local target=$1 platform scheme bundle sdk device scene
  platform=$(query "targets/$target/platform")
  if [[ $platform == tvos ]]; then scheme=Miradita bundle=local.miradita.BeszelTV sdk=appletvsimulator
  else scheme=MiraditaMobile bundle=local.miradita.BeszelMobile sdk=iphonesimulator; fi
  device=$(query "targets/$target/simulator")
  sim=$(xcrun simctl create "MiraditaShots-$target" "$device")
  xcrun simctl boot "$sim"
  xcrun simctl bootstatus "$sim" >/dev/null
  # Larger system text keeps a wide screen readable at store thumbnail size.
  local text_size
  text_size=$(query "targets/$target/text_size" 2>/dev/null) && xcrun simctl ui "$sim" content_size "$text_size"
  build "$scheme" "id=$sim" "$root/dd-$scheme" CODE_SIGN_IDENTITY=-
  xcrun simctl install "$sim" "$root/dd-$scheme/Build/Products/Debug-$sdk/$scheme.app"
  rm -rf "${raw:?}/$target"; mkdir -p "$raw/$target"
  for scene in $(query "targets/$target/slides"); do
    xcrun simctl terminate "$sim" "$bundle" 2>/dev/null || true
    # The status bar matches the sample times the app prints.
    [[ $platform == tvos ]] || xcrun simctl status_bar "$sim" override --time "$(python3 -I -c 'import datetime; print(datetime.datetime.now().astimezone().isoformat(timespec="milliseconds"))')" \
      --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
    xcrun simctl launch "$sim" "$bundle" --screenshot "$scene" --screenshot-appearance dark >/dev/null
    sleep "${SETTLE_SECONDS:-12}"
    xcrun simctl io "$sim" screenshot "$raw/$target/$scene.png"
  done
  cleanup
}

capture_mac() {
  # A separate bundle id keeps captures away from the preferences of an installed app.
  build MiraditaMac "platform=macOS" "$root/dd-MiraditaMac" CODE_SIGNING_ALLOWED=NO \
    PRODUCT_BUNDLE_IDENTIFIER=local.miradita.screenshots
  rm -rf "${raw:?}/macos"; mkdir -p "$raw/macos"
  local scene
  for scene in $(query "targets/macos/slides"); do
    # -j launches hidden; the app moves its window off every screen before drawing it there.
    open -n -g -j -W --stderr "$root/mac-window.log" "$root/dd-MiraditaMac/Build/Products/Debug/MiraditaMac.app" --args \
      -ApplePersistenceIgnoreState YES -showsMenuBarExtra NO --screenshot "$scene" --screenshot-window "$raw/macos/$scene.png"
    [[ -s "$raw/macos/$scene.png" ]] || { echo "Mac capture failed: $scene" >&2; tail -5 "$root/mac-window.log" >&2; exit 1; }
  done
}

targets=("$@")
[[ ${#targets[@]} -gt 0 ]] || read -r -a targets <<<"$(query targets)"
for target in "${targets[@]}"; do
  if [[ $target == macos ]]; then capture_mac; else capture_simulator "$target"; fi
done

nice -n 10 uv run --with pillow==12.2.0 --with resvg_py python scripts/frame_asc_screenshots.py "$raw" "${targets[@]}"

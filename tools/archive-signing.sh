#!/bin/bash
# Signing for TestFlight on a fresh runner, without a development certificate.
#
#   archive-signing.sh sign <app.xcarchive> <entitlements> <team id> <bundle id>
#     Ad hoc signs the app of an unsigned archive with its entitlements. The export reads them from
#     that signature and signs again with the cloud-managed distribution certificate.
#   archive-signing.sh verify <exported .ipa or .pkg>
#     Fails when the exported app lost the iCloud entitlement, before anything is uploaded.
set -euo pipefail

work="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:?}}/signing.XXXXXX")"
trap 'rm -rf "$work"' EXIT

only_app() {
  local apps
  apps="$(find "$1" -type d -name '*.app' -prune)"
  if [ -z "$apps" ] || [ "$(printf '%s\n' "$apps" | wc -l)" -ne 1 ]; then
    echo "::error::Expected one app under $1, found: ${apps:-none}" >&2
    return 1
  fi
  printf '%s\n' "$apps"
}

case "${1:-}" in
  sign)
    archive="$2" source="$3" team="$4" bundle="$5"
    app="$(only_app "$archive/Products/Applications")"
    sed -e "s/\$(TeamIdentifierPrefix)/$team./g" -e "s/\$(CFBundleIdentifier)/$bundle/g" "$source" > "$work/resolved.entitlements"
    if grep -q '\$(' "$work/resolved.entitlements"; then
      echo "::error::$source uses a build setting this script does not resolve" >&2
      exit 1
    fi
    codesign --force --sign - --entitlements "$work/resolved.entitlements" "$app"
    codesign --verify --strict "$app"
    ;;
  verify)
    case "$2" in
      *.ipa) unzip -q "$2" -d "$work/out" ;;
      *.pkg) pkgutil --expand-full "$2" "$work/out" ;;
      *) echo "::error::Not an .ipa or .pkg: $2" >&2; exit 1 ;;
    esac
    app="$(only_app "$work/out")"
    codesign -d --entitlements - --xml "$app" > "$work/signed.plist"
    if ! grep -q 'com.apple.developer.ubiquity-kvstore-identifier' "$work/signed.plist"; then
      echo "::error::$2 lost the iCloud key-value store entitlement" >&2
      exit 1
    fi
    ;;
  *)
    echo "usage: $0 sign <archive> <entitlements> <team> <bundle> | verify <ipa|pkg>" >&2
    exit 2
    ;;
esac

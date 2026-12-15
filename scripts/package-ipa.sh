#!/usr/bin/env bash
# Packages an unsigned xcarchive into an IPA that sideloading tools can re-sign
# with working widgets.
#
# Usage: scripts/package-ipa.sh <path/to/AmgiApp.xcarchive> <output.ipa>
#
# An archive built with CODE_SIGNING_ALLOWED=NO carries no entitlements at all.
# AltStore, SideStore, Sideloadly and ESign read them from the binary to decide
# what to request, so they never asked for the App Group and the widget could not
# read the app's decks. Ad-hoc signing needs no certificate and puts the
# entitlement back for them to find.
set -euo pipefail

ARCHIVE="$1"
OUTPUT="$2"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Only the App Group, for both bundles: the app's own entitlements file also asks
# for hardened-process capabilities that personal signing profiles don't grant.
ENTITLEMENTS="$ROOT/AmgiApp/AmgiWidget.entitlements"
APP_GROUP="group.com.amgiapp"

APP="$(find "$ARCHIVE/Products/Applications" -maxdepth 1 -name '*.app' | head -n 1)"
if [ -z "$APP" ]; then
  echo "ERROR: no .app found in $ARCHIVE" >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/Payload"
ditto "$APP" "$STAGE/Payload/$(basename "$APP")"
APP="$STAGE/Payload/$(basename "$APP")"
# codesign rejects bundles carrying Finder metadata.
xattr -cr "$APP"

# Inside out: a bundle's signature covers the code nested in it.
while IFS= read -r -d '' code; do
  codesign --force --sign - --timestamp=none "$code"
done < <(find "$APP" -depth \( -name '*.framework' -o -name '*.dylib' \) -print0)

sign_with_app_group() {
  codesign --force --sign - --timestamp=none --generate-entitlement-der \
    --entitlements "$ENTITLEMENTS" "$1"
  local embedded
  embedded="$(codesign -d --entitlements - --xml "$1" 2>/dev/null)"
  case "$embedded" in
    *"$APP_GROUP"*) echo "App Group embedded in $(basename "$1")" ;;
    *) echo "ERROR: $(basename "$1") is missing $APP_GROUP" >&2; return 1 ;;
  esac
}

WIDGET="$APP/PlugIns/AmgiWidget.appex"
if [ ! -d "$WIDGET" ]; then
  echo "ERROR: the widget extension is missing from $(basename "$APP")" >&2
  exit 1
fi
sign_with_app_group "$WIDGET"
sign_with_app_group "$APP"

mkdir -p "$(dirname "$OUTPUT")"
OUTPUT="$(cd "$(dirname "$OUTPUT")" && pwd)/$(basename "$OUTPUT")"
rm -f "$OUTPUT"
(cd "$STAGE" && zip -qry "$OUTPUT" Payload)
ls -lh "$OUTPUT"

#!/bin/bash
# Notarize and staple build/Followspot.app, then write build/Followspot.zip.
#
# Needs an App Store Connect API key (Team key, "Developer" access or higher):
#   NOTARY_KEY_PATH    path to the AuthKey_XXXXXXXXXX.p8 file
#   NOTARY_KEY_ID      the key's ID
#   NOTARY_ISSUER_ID   the issuer ID shown above the keys list in App Store Connect
# The app must already be signed with a Developer ID Application identity (bundle.sh).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Followspot.app"
ZIP="build/Followspot.zip"

codesign --verify --strict --verbose=2 "$APP"
codesign -dv "$APP" 2>&1 | grep -q "Authority=Developer ID Application" \
  || { echo "error: $APP is not signed with a Developer ID Application identity" >&2; exit 1; }

# notarytool takes a zip; the stapled app is zipped again afterwards for distribution.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" \
  --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" \
  --wait --timeout 30m
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Notarized $ZIP"

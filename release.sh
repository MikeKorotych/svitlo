#!/bin/bash
# Робить build/Svitlo-<версія>.dmg, який відкриється на будь-якому Mac: підписаний Developer ID і перевірений в Apple.
# Один раз перед першим запуском: xcrun notarytool store-credentials "${NOTARY_PROFILE:-notary}" --apple-id … --team-id …
set -euo pipefail
cd "$(dirname "$0")"
app="build/Svitlo.app"
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"([^"]+)".*/\1/')}"
[ -n "$identity" ] || { echo "Немає сертифіката Developer ID Application"; exit 1; }
ARCHS="arm64 x86_64" TIMESTAMP="--timestamp" SIGN_IDENTITY="$identity" ./build-app.sh --only-build
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
image="build/Svitlo-$version.dmg"
[ -f "notes/$version.md" ] || { echo "Немає notes/$version.md"; exit 1; }

notarize() { xcrun notarytool submit "$1" --keychain-profile "${NOTARY_PROFILE:-notary}" --wait; }

if [ "${1:-}" != "--draft" ]; then
  # Програма отримує власний квиток, щоб відкриватися без мережі й після того, як її перетягнуто з образу.
  ditto -c -k --keepParent "$app" "build/Svitlo.zip"
  notarize "build/Svitlo.zip"
  rm "build/Svitlo.zip"
  xcrun stapler staple "$app"
fi

folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
ditto "$app" "$folder/Svitlo.app"
ln -s /Applications "$folder/Applications"
rm -f "$image"
hdiutil create -quiet -volname "Світло" -srcfolder "$folder" -format UDZO "$image"
codesign --force --timestamp --sign "$identity" "$image"
if [ "${1:-}" != "--draft" ]; then
  notarize "$image"
  xcrun stapler staple "$image"
  spctl --assess --type open --context context:primary-signature --verbose "$image"
fi
./Tools/appcast.sh "$app" "$image" "notes/$version.md"
shasum -a 256 "$image"

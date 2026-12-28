#!/bin/bash
# Збирає «Світло» і кладе в ~/Applications. Запуск: ./build-app.sh [--open | --only-build]
# Потрібен Xcode. Проєкт Svitlo.xcodeproj описано в project.yml: після змін у ньому запустіть xcodegen generate.
set -euo pipefail
cd "$(dirname "$0")"
certificate() { security find-identity -v -p codesigning | grep "$1" | head -1 | sed -E 's/.*"([^"]+)".*/\1/' || true; }
identity="${SIGN_IDENTITY:-$(certificate 'Developer ID Application')}"
identity="${identity:-$(certificate 'Apple Development')}"
[ -n "$identity" ] || { echo "Немає сертифіката для підпису. Без нього віджет не побачить місць, доданих у програмі: додайте свій Apple ID в Xcode."; exit 1; }
# Team ID з сертифіката: з нього починається назва групи, через яку програма передає місця віджету.
team="$(security find-certificate -c "$identity" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/ *organizationalUnitName *= //p' | head -1)"
# `ARCHS="arm64 x86_64"` збирає для обох видів Mac.
xcodebuild -quiet -project Svitlo.xcodeproj -scheme Svitlo -configuration Release -derivedDataPath build/xcode -jobs "${JOBS:-6}" \
  ARCHS="${ARCHS:-$(uname -m)}" ONLY_ACTIVE_ARCH=NO DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$identity" \
  PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build
app="build/Svitlo.app"
rm -rf "$app"
ditto build/xcode/Build/Products/Release/Svitlo.app "$app"
cp NOTICE "$app/Contents/Resources/NOTICE"
# Оновлення ставить Sparkle. Його служба завантаження зайва: у «Світла» є власний доступ до мережі.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
rm -rf "$sparkle/Versions/B/XPCServices/Downloader.xpc"
for part in "$sparkle/Versions/B/XPCServices/Installer.xpc" "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" \
  "$app/Contents/PlugIns/SvitloWidgetExtension.appex" "$app"; do
  codesign --force --options runtime --preserve-metadata=entitlements "${TIMESTAMP:---timestamp=none}" --sign "$identity" "$part"
done
codesign --verify --deep --strict "$app"
if [ "${1:-}" = "--only-build" ]; then exit 0; fi
installed="$HOME/Applications/Svitlo.app"
mkdir -p "$HOME/Applications"
pkill -x Svitlo || true
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Svitlo >/dev/null || break; sleep 0.3; done
rm -rf "$installed"
ditto "$app" "$installed"
echo "$installed"
if [ "${1:-}" = "--open" ]; then open "$installed" || { sleep 1; open "$installed"; }; fi

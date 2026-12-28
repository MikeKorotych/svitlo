#!/bin/bash
# Викладає на GitHub версію, яку зробив release.sh. Усі встановлені копії побачать її протягом години.
# Запускати на main, коли все закомічено. Спершу реліз: стрічка не може називати файл, якого ще немає.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw build/Svitlo.app/Contents/Info.plist)"
image="build/Svitlo-$version.dmg"
[ "$(git branch --show-current)" = main ] && [ -z "$(git status --porcelain)" ] || { echo "Спершу закомітьте все на main"; exit 1; }
grep -q "<sparkle:shortVersionString>$version<" build/appcast.xml || { echo "build/appcast.xml від іншої версії"; exit 1; }
git push origin main:main
gh release create "v$version" "$image" build/appcast.xml --target "$(git rev-parse HEAD)" --title "Світло $version" --notes-file "notes/$version.md"
cp build/appcast.xml appcast.xml
git add appcast.xml
git commit -q -m "Стрічка оновлень: $version"
git push origin main:main
# Версію називає і Homebrew. Його репозиторій лежить поруч із цим.
if [ -x ../homebrew-tap/bump.sh ]; then ../homebrew-tap/bump.sh svitlo "$version" "$PWD/$image"; fi

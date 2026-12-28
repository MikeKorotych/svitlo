#!/bin/bash
# appcast.sh <програма> <образ або zip> <notes.md> [адреса файла]: пише appcast.xml поруч із файлом.
# З нього встановлені копії дізнаються про нову версію. І файл, і стрічку підписано ключем зі Зв’язки (обліковий запис
# com.mikekorotych.zapas): він спільний для «Світла», «Пульсу» й «Запасу», а кожна стрічка називає свою програму.
# Без цього ключа оновлення не отримає ніхто, тож тримайте його копію.
set -euo pipefail
app="$1" file="$2" notes="$3"
tools="$(cd "$(dirname "$0")/.." && pwd)/build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin" account="com.mikekorotych.zapas"
of() { plutil -extract "$1" raw "$app/Contents/Info.plist"; }
version="$(of CFBundleShortVersionString)" out="$(dirname "$file")/appcast.xml"
address="${4:-https://github.com/MikeKorotych/svitlo/releases/download/v$version/$(basename "$file")}"
grep -q '^- ' "$notes" || { echo "У $notes немає списку змін"; exit 1; }
if grep -q ']]>' "$notes"; then echo "]]> не може стояти в $notes"; exit 1; fi
signature="$("$tools/sign_update" --account "$account" "$file")"
cat > "$out" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Світло</title>
    <sparkle:bundleIdentifier>$(of CFBundleIdentifier)</sparkle:bundleIdentifier>
    <item>
      <title>Світло $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$(of CFBundleVersion)</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(of LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <description sparkle:format="plain-text"><![CDATA[$(cat "$notes")]]></description>
      <enclosure url="$address" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
XML
"$tools/sign_update" --account "$account" "$out" >/dev/null
"$tools/sign_update" --account "$account" --verify "$out"
echo "$out"

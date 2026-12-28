#!/bin/sh
# Рендерить PNG усіх розмірів віджета: ./Tests/render-previews.sh [тека], типово build/previews/
set -e
cd "$(dirname "$0")/.."
OUT_DIR="${1:-build/previews}"
BIN=$(mktemp -d)
swiftc -parse-as-library -O -o "$BIN/render" Shared/Schedule.swift Shared/Sources.swift Shared/Regions.swift Shared/Places.swift \
  Shared/ThemeModel.swift Shared/WidgetTheme.swift Shared/ScheduleViews.swift Tests/RenderPreviews.swift
"$BIN/render" Tests/fixtures "$OUT_DIR"
echo "→ $OUT_DIR"

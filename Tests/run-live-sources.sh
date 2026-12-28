#!/bin/sh
set -e
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
swiftc -parse-as-library -o "$OUT/live" Shared/Schedule.swift Shared/Sources.swift Shared/Regions.swift Shared/Places.swift Shared/ThemeModel.swift Tests/LiveSources.swift
"$OUT/live"

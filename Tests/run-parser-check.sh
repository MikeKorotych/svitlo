#!/bin/sh
set -e
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
swiftc -parse-as-library -o "$OUT/check" Shared/Schedule.swift Shared/Sources.swift Shared/Regions.swift Shared/Places.swift Shared/ThemeModel.swift App/NotificationPlanner.swift App/ScheduleChanges.swift App/Release.swift Tests/ParserCheck.swift
"$OUT/check" Tests/fixtures

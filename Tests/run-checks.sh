#!/bin/sh
# Deterministic checks for trip maths, calibration and the route catalog. Extra arguments (--live, --write-bundle) pass through.
set -e
cd "$(dirname "$0")/.."
out="${TMPDIR:-/tmp}/portal-checks"
swiftc -swift-version 6 Portal/App/Greeting.swift Portal/Measurement/Trip.swift Portal/Measurement/SpeedWindow.swift Portal/Measurement/TripSummary.swift Portal/Measurement/HistoryStore.swift \
    Portal/Vehicle/Vehicle.swift Portal/Catalog/*.swift Tests/TripChecks.swift Tests/CatalogChecks.swift -o "$out"
"$out" "$@"

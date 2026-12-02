#!/usr/bin/env bash
# run.sh — copy capture/ + shared/ into the app's e2e folder, run Playwright against the running app, clean up
# Usage: ./run.sh <app-dir> [--grep "<area>"]   · the app must already be running (baseURL from its playwright config)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"            # manuals/<role>/capture
SHARED="$HERE/../../shared"
APP="$(cd "$1" && pwd)"; shift
# DEST must sit inside the app's Playwright testDir (check its playwright.config) — change "e2e" if it differs
DEST="$APP/${TEST_DIR:-e2e}/manual-shots-$(basename "$(dirname "$HERE")")"
rm -rf "$DEST"; mkdir -p "$DEST" "$HERE/../screenshots"
cp "$HERE"/*.ts "$SHARED"/*.ts "$DEST/"
trap 'rm -rf "$DEST"' EXIT                       # capture code never stays in the app's test suite
cd "$APP"
MANUAL_SHOTS=1 MANUAL_SHOTS_DIR="$HERE/../screenshots" \
  npx playwright test "$DEST/manual-shots.spec.ts" --workers=1 --reporter=line ${PROJECT:+--project="$PROJECT"} "$@"
# with several projects in the config and no PROJECT set, each project re-shoots and overwrites the same PNGs

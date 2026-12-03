#!/usr/bin/env bash
# The shell ↔ web contract end to end, without a device (docs/family-app/03-plan.md §6 step 4a): exports the real
# injected scripts from Dart, then loads the BUILT By Heart and Cheder Flashcards bundles in Playwright's Chromium.
#
# Needs: Flutter on PATH, `npm ci && npm run build` done in apps/baalpeh and apps/cheder-flashcards (the Playwright
# package comes from the Flashcards one), and Playwright's Chromium installed. Not part of CI.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$(cd "$here/.." && pwd)"
apps="$(cd "$app/.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

(cd "$app" && TLT_EXPORT_SCRIPTS="$out" flutter test test/e2e/export_scripts_test.dart >/dev/null)
node "$here/contract_e2e/run.mjs" "$out/scripts.json" "$apps/baalpeh/dist" "$apps/cheder-flashcards/dist"

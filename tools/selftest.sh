#!/usr/bin/env bash
# Runs the Dev Notes self-test (src/selftest.vala) against the installed
# Flatpak, in a temporary folder with in-memory settings: your notes and
# settings are not touched. Usage: tools/selftest.sh [output-dir]
set -euo pipefail
APP_ID=io.github.ronaldomafra.DevNotes
OUT="${1:-$(mktemp -d /tmp/devnotes-selftest.XXXXXX)}"
mkdir -p "$OUT"
echo "Self-test folder: $OUT"
# Only the app window counts: devnotes-mcp (run by agents) shares the app ID.
if pgrep -f "^(/app/bin/)?$APP_ID( |$)" >/dev/null; then
	echo "Close Dev Notes before running the self-test." >&2
	exit 2
fi
flatpak run \
	--filesystem="$OUT" \
	--env=DEVNOTES_SELFTEST="$OUT" \
	--env=GSETTINGS_BACKEND=memory \
	--env=XDG_CONFIG_HOME="$OUT/config" \
	--env=XDG_DATA_HOME="$OUT/data" \
	--env=XDG_CACHE_HOME="$OUT/cache" \
	"$APP_ID" 2>&1 | tee "$OUT/selftest.log"

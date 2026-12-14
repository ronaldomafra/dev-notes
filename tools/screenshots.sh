#!/usr/bin/env bash
# Regenerates the README screenshots (docs/images/*.png) with the installed
# Flatpak, using sample notes in a temporary folder and in-memory settings:
# your notes and settings are not touched. Close Dev Notes first.
# Usage: tools/screenshots.sh
set -euo pipefail
APP_ID=io.github.ronaldomafra.DevNotes
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGES="$ROOT/docs/images"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/devnotes-shots.XXXXXX")"
mkdir -p "$IMAGES"
# Only the app window counts: devnotes-mcp (run by agents) shares the app ID.
if pgrep -f "^(/app/bin/)?$APP_ID( |$)" >/dev/null; then
	echo "Close Dev Notes before taking the screenshots." >&2
	exit 2
fi
flatpak run \
	--filesystem="$WORK" \
	--filesystem="$IMAGES" \
	--env=DEVNOTES_SELFTEST="$WORK" \
	--env=DEVNOTES_DOCSHOTS="$IMAGES" \
	--env=GSETTINGS_BACKEND=memory \
	--env=XDG_CONFIG_HOME="$WORK/config" \
	--env=XDG_DATA_HOME="$WORK/data" \
	--env=XDG_CACHE_HOME="$WORK/cache" \
	"$APP_ID" 2>&1 | grep -E "SHOT|ERROR|DOCSHOTS|INFO" || true
echo "Screenshots in $IMAGES"

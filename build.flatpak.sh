#! /usr/bin/env bash
# Compila e instala o Dev Notes localmente (usuário) via Flatpak.
# Não interfere no Folio (com.toolstack.Folio): ID, configurações e pasta de notas são separados.
set -euo pipefail

APP_ID=io.github.ronaldomafra.DevNotes
ROOTDIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOTDIR"

if command -v flatpak-builder >/dev/null 2>&1; then
	BUILDER=(flatpak-builder)
else
	BUILDER=(flatpak run --filesystem="$ROOTDIR" org.flatpak.Builder)
fi

"${BUILDER[@]}" --user --install --force-clean --state-dir=flatpak/builder-state \
	flatpak/build "$APP_ID.json"

echo
echo "Instalado. Execute com: flatpak run $APP_ID"

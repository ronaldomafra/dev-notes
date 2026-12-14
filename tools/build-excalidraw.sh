#!/usr/bin/env bash
# Remonta o editor de desenho (Excalidraw, MIT) em web/excalidraw/app/.
#
# Só o desenvolvedor roda, e só para atualizar a versão (precisa de internet para
# o npm). Montar o Flatpak e usar o app não precisam de internet: app/ fica
# guardado no repositório. Versões fixas em web/excalidraw/package.json.
# Para atualizar: apague web/excalidraw/app/ e rode de novo.
set -euo pipefail

DIR="$(cd "$(dirname "$0")/../web/excalidraw" && pwd)"
cd "$DIR"

if [ -d app ] && [ -n "$(ls -A app)" ]; then
	echo "web/excalidraw/app/ já existe. Apague a pasta antes de remontar." >&2
	exit 1
fi

npm ci --no-audit --no-fund
npx vite build

# Fontes do traço à mão (sem Xiaolai, a fonte chinesa de ~13 MB).
PKG=node_modules/@excalidraw/excalidraw
rsync -a --exclude='Xiaolai/' "$PKG/dist/prod/fonts/" app/fonts/
cat > app/VERSION <<EOT
@excalidraw/excalidraw $(node -p "require('./$PKG/package.json').version") (https://github.com/excalidraw/excalidraw), MIT
Gerado por tools/build-excalidraw.sh
EOT
curl -fsSL -o app/LICENSE "https://raw.githubusercontent.com/excalidraw/excalidraw/master/LICENSE"

du -sh app

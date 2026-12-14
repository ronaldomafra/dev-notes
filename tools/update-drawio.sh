#!/usr/bin/env bash
# Monta a versão enxuta do draw.io (jgraph/drawio, Apache-2.0) em web/drawio/.
#
# Uso: tools/update-drawio.sh [versão] [sha256-do-draw.war]
#   Sem argumentos usa a versão fixada abaixo.
#
# Só o desenvolvedor roda (precisa de internet). Montar o Flatpak e usar o app
# não precisam de internet: o resultado fica guardado no repositório.
# Para atualizar: apague web/drawio/ e rode de novo com a versão nova.
set -euo pipefail

VERSION="${1:-32.8.3}"
SHA256="${2:-2aaaa5f736f2db4ab25c24ded49869d00a631856bc7f54bb23a22478fbf65470}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/web/drawio"

if [ -d "$DEST" ] && [ -n "$(ls -A "$DEST")" ]; then
	echo "web/drawio/ já existe. Apague a pasta antes de atualizar." >&2
	exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Baixando draw.io v$VERSION…"
curl -fsSL -o "$WORK/draw.war" \
	"https://github.com/jgraph/drawio/releases/download/v$VERSION/draw.war"
echo "$SHA256  $WORK/draw.war" | sha256sum -c -
unzip -q "$WORK/draw.war" -d "$WORK/full"

# Lista do que entra (o resto fica de fora). Carregado no início:
# index.html → js/bootstrap.js → js/PreConfig.js → js/app.min.js → js/PostConfig.js.
# Carregado sob demanda: extensions.min.js (Mermaid, ELK), stencils/formas, idioma.
mkdir -p "$DEST"
rsync -a --prune-empty-dirs \
	--include='/index.html' \
	--include='/favicon.ico' \
	--include='/js/' \
	--include='/js/bootstrap.js' \
	--include='/js/main.js' \
	--include='/js/PreConfig.js' \
	--include='/js/PostConfig.js' \
	--include='/js/app.min.js' \
	--include='/js/extensions.min.js' \
	--include='/js/stencils.min.js' \
	--include='/js/shapes-14-6-5.min.js' \
	--include='/js/mermaid/***' \
	--include='/js/elk/***' \
	--include='/styles/***' \
	--include='/mxgraph/' \
	--include='/mxgraph/css/***' \
	--include='/mxgraph/images/***' \
	--include='/images/' \
	--exclude='/images/sidebar-*' \
	--include='/images/***' \
	--include='/img/' \
	--exclude='/img/lib/' \
	--include='/img/***' \
	--include='/shapes/***' \
	--include='/stencils/***' \
	--include='/resources/' \
	--include='/resources/dia.txt' \
	--include='/resources/dia_pt-br.txt' \
	--exclude='*' \
	"$WORK/full/" "$DEST/"

# Configuração local: sem servidores externos.
cat > "$DEST/js/PreConfig.js" <<'EOF'
// Dev Notes: draw.io embutido, sem internet.
window.DRAWIO_PUBLIC_BUILD = true;
window.EXPORT_URL = null;
window.DRAWIO_BASE_URL = null;
window.DRAWIO_VIEWER_URL = null;
window.DRAWIO_LIGHTBOX_URL = null;
window.DRAW_MATH_URL = null;
// Diagrama sem compressão dentro do .drawio.svg: legível e com diff no git.
window.DRAWIO_CONFIG = { compressXml: false };
urlParams['sync'] = 'manual';
urlParams['offline'] = '1';
urlParams['stealth'] = '1';
urlParams['gapi'] = '0';
urlParams['db'] = '0';
urlParams['od'] = '0';
urlParams['gh'] = '0';
urlParams['gl'] = '0';
urlParams['tr'] = '0';
urlParams['picker'] = '0';
urlParams['math'] = '0';
urlParams['plugins'] = '0';
EOF

cat >> "$DEST/js/PostConfig.js" <<'JS'

// Dev Notes: guarda a interface do editor em window.devnotesUi (o app usa para
// trocar a aparência e o autoteste para inspecionar o diagrama).
(function () {
	var main = App.main;
	App.main = function (a, b) {
		return main.call(this, a, b || function () {
			var ui = new App(new Editor('0' == urlParams['chrome'] || 'min' == uiTheme,
				null, null, null, '0' != urlParams['chrome']));
			window.devnotesUi = ui;
			return ui;
		});
	};
})();
JS

cat > "$DEST/VERSION" <<EOF
draw.io v$VERSION (https://github.com/jgraph/drawio), Apache-2.0
draw.war sha256 $SHA256
Versão enxuta gerada por tools/update-drawio.sh
EOF
curl -fsSL -o "$DEST/LICENSE" "https://raw.githubusercontent.com/jgraph/drawio/v$VERSION/LICENSE"

du -sh "$DEST"

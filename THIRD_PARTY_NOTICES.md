# Third-party notices

Dev Notes is licensed under the **GNU General Public License v3.0 or later** (see [COPYING](COPYING)).
It is based on, and bundles, the following projects:

| Project | Where | License |
|---|---|---|
| [Folio](https://github.com/toolstack/Folio) (Greg Ross, Zagura and contributors), itself a fork of [Paper](https://gitlab.com/posidon_software/paper) | The whole app | GPL-3.0-or-later |
| [Mermaid](https://github.com/mermaid-js/mermaid) | `src/mermaid/mermaid.min.js` | MIT — [src/mermaid/LICENSE.mermaid](src/mermaid/LICENSE.mermaid) |
| [marked](https://github.com/markedjs/marked) 18.4.1 | `src/mermaid/marked.min.js` (reading mode) | MIT — [src/mermaid/LICENSE.marked](src/mermaid/LICENSE.marked) |
| [draw.io](https://github.com/jgraph/drawio) (JGraph Ltd), trimmed web app | `web/drawio/` | Apache-2.0 — [web/drawio/LICENSE](web/drawio/LICENSE) |
| [Excalidraw](https://github.com/excalidraw/excalidraw) | `web/excalidraw/app/` (built from `web/excalidraw/src/`) | MIT — [web/excalidraw/app/LICENSE](web/excalidraw/app/LICENSE) |
| Excalidraw fonts (Excalifont, Virgil, Nunito, Lilita One, Comic Shanns, Cascadia Code, Liberation Sans, Assistant) | `web/excalidraw/app/fonts/` | SIL Open Font License 1.1 / MIT (see each font's project) |
| React, React DOM | `web/excalidraw/app/assets/` | MIT |

"draw.io" is a trademark of JGraph Ltd. Dev Notes is not affiliated with or endorsed by JGraph or
Excalidraw; inside the app the editors are called "Diagram Editor" and "Drawing Editor".

How the bundled editors are produced (only needed to update them; building the app needs no internet):

- `tools/update-drawio.sh [version] [sha256]` — downloads a draw.io release, keeps only what the editor
  uses and turns off online features.
- `tools/build-excalidraw.sh` — builds `web/excalidraw/app/` from `web/excalidraw/src/` with npm
  (versions pinned in `web/excalidraw/package.json`).

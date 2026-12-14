# <img src="data/icons/hicolor/scalable/apps/io.github.ronaldomafra.DevNotes.svg" height="56" align="top"/> Dev Notes

**Markdown notes for developers on GNOME, with diagrams and free drawing that work fully offline.**

Dev Notes is a fork of [Folio](https://github.com/toolstack/Folio). It keeps Folio's clean, almost WYSIWYG Markdown editor and adds what I missed while coding: folders, Mermaid diagrams, an embedded **draw.io** editor, an embedded **Excalidraw** whiteboard, a notebook overview, and notebooks that point to any folder on disk, such as a project's `docs/`.

Notes stay as plain `.md` files and drawings as `.svg` files next to them, so git, VS Code, Obsidian and GitHub can all read them.

🇧🇷 [Leia em português](README.pt-BR.md)

![Dev Notes: a note with its Mermaid diagram](docs/images/01-main.png)

## Features

- **Markdown editor**:
  - almost WYSIWYG;
  - headings, bold, italic, strike-through, highlight, links, code, lists, checklists, quotes, code blocks, tables and images.
- **Floating toolbar**:
  - drag it anywhere, or dock it to any side of the editor;
  - text width and margins are set right from the toolbar.
- **Folders** inside notebooks, shown as a tree. Notes can be dragged between folders.
- **Notebook overview**: cards for folders and notes that you can arrange freely, with a preview when you hover over a card.
- **Mermaid**: ` ```mermaid ` blocks are drawn live in a side panel as you type, and each diagram can be exported as SVG.
- **draw.io editor (embedded)**:
  - turn a Mermaid diagram into a draw.io diagram, or start a new one;
  - move shapes, connect them, then annotate with the pencil, loose text and sticky notes.
- **Excalidraw whiteboard (embedded)**: hand-drawn sketches and free drawing.
- **Drawings stay in the note**:
  - each drawing is saved as `assets/<note>-….drawio.svg` or `….excalidraw.svg` and linked in the note with `![…](…)`;
  - it shows up in the note's preview panel, and a click on **Edit** opens it again;
  - the file is a normal SVG that still holds the editable drawing.
- **Notebooks anywhere on disk**: point a notebook to an existing folder. Changes made by other programs are picked up automatically.
- **Works offline**: draw.io, Excalidraw and Mermaid are bundled in the app, and the app has no network permission.
- Runs **next to Folio**: separate app ID, settings and notes folder.

## Installing

Dev Notes is not on Flathub yet. Build and install it locally with Flatpak:

```bash
# Once: Flatpak tools and the GNOME 50 SDK
sudo apt install flatpak flatpak-builder        # or your distribution's equivalent
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.gnome.Sdk//50 org.gnome.Platform//50

# Build and install (user install)
git clone https://github.com/ronaldomafra/dev-notes.git
cd dev-notes
./build.flatpak.sh

# Run
flatpak run io.github.ronaldomafra.DevNotes
```

Published releases also come with a `DevNotes.flatpak` bundle (built by the GitHub workflow). Install it with `flatpak install --user DevNotes.flatpak`.

Notes are stored in `~/.var/app/io.github.ronaldomafra.DevNotes/data`. To change that, go to **Preferences → Notes Storage Location**, or point each notebook to its own folder.

## How to use

### 1. Notebooks, folders and notes

- **Notebooks** are in the narrow column on the left. Create one with the menu (☰) → **New Notebook** (`Ctrl+Shift+N`).
  - In the **Location** field, pick an existing folder (for example `~/projects/my-app/docs`) to edit the files that are already there.
- **Folders**: the folder button at the top of the list (`Ctrl+Alt+N`).
- **Notes**: `+` (`Ctrl+N`). A new note goes into the selected folder.
- To move a note, drag it onto a folder, or use **Move to Folder…** in its menu.

### 2. Writing

The toolbar floats over the editor:

- drag it by its handle (⠿);
- **Toolbar Position** docks it at the top, bottom, left or right, and sets its opacity;
- **Text Width and Margins** (`↔`) sets the width of the text.

| Shortcut | Action | Shortcut | Action |
|---|---|---|---|
| `Ctrl+B` | Bold | `Ctrl+Shift+L` | Bulleted list |
| `Ctrl+I` | Italic | `Ctrl+Shift+O` | Numbered list |
| `Ctrl+T` | Strike-through | `Ctrl+Shift+X` | Checklist |
| `Ctrl+H` | Highlight | `Ctrl+Shift+Q` | Quote |
| `Ctrl+K` | Link | `Ctrl+Shift+C` | Code block |
| `Ctrl+Enter` | Horizontal rule | `Ctrl+Shift+T` | Table |
| `Ctrl+F` | Search notes | `Ctrl+S` | Save |
| `Ctrl+Shift+G` | Notebook overview | `F9` | Show or hide the sidebar |

### 3. Mermaid diagrams

Write a ` ```mermaid ` block, or use the toolbar's **Insert Mermaid Diagram** button. The **Diagram Preview** panel opens by itself and redraws the diagram as you type:

- a syntax error is shown under the diagram, and the last valid drawing stays;
- a click on the diagram moves the cursor to its code;
- hover over a diagram to **Copy SVG** or **Save SVG…**.

### 4. Notebook overview

The grid button next to the sidebar button (`Ctrl+Shift+G`) shows the current notebook or folder as cards:

- hover over a note to read it without opening it;
- hover over a folder to see what is inside;
- drag cards anywhere, like a desktop; drop a note on a folder card to move it there. **Arrange** (grid button or right-click on the background) sorts them by name or by last edit;
- click to open.

![Notebook overview with a note preview](docs/images/02-overview.png)

### 5. Editing a diagram with draw.io: shapes, pencil and notes

Hover over a diagram in the preview panel and click **Edit**. The Mermaid diagram opens in draw.io, in its own window:

- move shapes, connect them, and add new ones from the shape library;
- use the **pencil** (freehand) to circle things, write loose text, or add sticky notes;
- the **Editor Appearance** menu in the header switches the draw.io layout: *Whiteboard* (the default), *Classic* (shape library) or *Hand-drawn sketch*;
- **Save** (`Ctrl+S`) writes `assets/<note>-diagrama-N.drawio.svg`.

![draw.io with a pencil circle, loose text and a sticky note](docs/images/03-drawio.png)

After the first save, the note links to the drawing. The original Mermaid code stays below the link as a backup (` ```mermaid-original `), so you can still read it or reimport it. From now on the panel shows the drawing:

- **Edit** opens the drawing again;
- **Reimport from Mermaid** replaces the drawing with the diagram from the backup code.

![The note now shows the edited drawing](docs/images/04-note-with-drawing.png)

### 6. Drawings and new diagrams from the toolbar

- **Insert draw.io Diagram** opens an empty draw.io diagram.
- **Insert Drawing** opens an Excalidraw whiteboard for free drawing and hand-drawn sketches.

When you save, the drawing goes to `assets/` and its link is placed where the cursor was. The app menu also has **New Diagram**, **New Drawing** and **Open Diagram or Drawing…**, for drawings that don't belong to a note.

![Excalidraw whiteboard](docs/images/05-excalidraw.png)

![A note with a draw.io diagram and an Excalidraw drawing](docs/images/06-note-with-drawings.png)

The files are ordinary SVGs. They show up in any Markdown viewer (GitHub included), and the editable drawing is saved inside the SVG.

## Development

| What | How |
|---|---|
| Build and install the Flatpak | `./build.flatpak.sh` |
| Automated end-to-end test (drives the real app) | `tools/selftest.sh <output-dir>`: prints `PASS`/`FAIL` and saves screenshots. Close Dev Notes first. |
| Regenerate the README screenshots | `tools/screenshots.sh`: uses sample notes in a temporary folder; your notes are not touched. |
| Update the embedded draw.io | `tools/update-drawio.sh <version> <sha256>`: downloads `draw.war` and copies the trimmed app into `web/drawio` |
| Rebuild the embedded Excalidraw | `tools/build-excalidraw.sh`: `npm ci` + Vite, output in `web/excalidraw/app` (needs Node.js; only when changing `web/excalidraw/src`) |

Code map:

- `src/ui/edit_view/`: editor, preview panel and the note ↔ drawing flow.
- `src/ui/diagram/`: the draw.io/Excalidraw editor window.
- `src/mermaid/`: preview page and draw.io host page.
- `web/`: the embedded editors.

Plans and decisions are in [docs/BACKLOG.md](docs/BACKLOG.md) and [docs/PLANO-DIAGRAMAS.md](docs/PLANO-DIAGRAMAS.md), both in Portuguese.

Internal class names stay `Folio.*`, to make merging from upstream easier.

## Credits and licenses

- Dev Notes is licensed under **GPL-3.0-or-later**, like Folio. See [COPYING](COPYING).
- Based on [Folio](https://github.com/toolstack/Folio) by Greg Ross and contributors, itself a fork of [Paper](https://gitlab.com/posidon_software/paper) by Zagura.
- Embedded components:
  - [draw.io](https://github.com/jgraph/drawio): Apache-2.0, © JGraph Ltd;
  - [Excalidraw](https://github.com/excalidraw/excalidraw): MIT;
  - [Mermaid](https://github.com/mermaid-js/mermaid): MIT.
- Details, versions and trademark notes: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Dev Notes is not affiliated with, or endorsed by, the Folio, draw.io/JGraph, Excalidraw or Mermaid projects.

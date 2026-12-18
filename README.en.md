# <img src="data/icons/hicolor/scalable/apps/io.github.ronaldomafra.DevNotes.svg" height="56" align="top"/> Dev Notes

**Markdown notes for developers on GNOME, with diagrams and free drawing that work fully offline.**

Dev Notes is a fork of [Folio](https://github.com/toolstack/Folio). It keeps Folio's clean, almost WYSIWYG Markdown editor and adds what I missed while coding: folders, Mermaid diagrams, an embedded **draw.io** editor, an embedded **Excalidraw** whiteboard, notes formatted like on GitHub, your projects' documentation inside the app (without copying), and an **MCP server** so agents such as Claude Code and Codex can read and write your notes.

Notes stay as plain `.md` files and drawings as `.svg` files next to them, so git, VS Code, Obsidian and GitHub can all read them.

🇧🇷 [Leia em português](README.md)

![Dev Notes: a note with its Mermaid diagram](docs/images/01-main.png)

## What's different from Folio

| | Folio | Dev Notes |
|---|---|---|
| Organization | notebooks with notes | notebooks with **folders in a tree**, card overview |
| Reading | the editor only | a note opens **formatted** (tables, links between notes, images, diagrams); `Ctrl+R` edits |
| Tables in the editor | text with `\|` | a **grid** until the cursor enters it |
| Diagrams | — | live **Mermaid**; embedded **draw.io** and **Excalidraw**, offline; the drawing is an editable `.svg` next to the note |
| Project documentation | — | **notebooks in any folder** and **linked folders** (the project's `docs/` inside the notebook, no copy, read-only until you allow editing) |
| AI agents | — | **MCP server** (`devnotes-mcp`): the agent searches, reads and creates notes, links folders and makes draw.io diagrams, asking before it touches your project folders |

### In day-to-day development

- **Project docs live next to the code** and show up in the app: link `~/projects/app/docs` to a notebook and browse the README, ADRs and guides formatted, with the links between them working.

  ![A project's docs folder linked into the notebook, read formatted](docs/images/07-reading-linked-folder.png)

- **The agent writes with you.** Ask Claude Code or Codex: *"document the payment flow in Backend/Payment flow, with a diagram"*. It creates the note and a real draw.io diagram that you open and adjust in the app's editor. The screenshot below came out exactly like that: the screenshot script calls `devnotes-mcp` the way an agent would (`create_note`, then `create_diagram`).

  ![A note and a draw.io diagram created by an agent through the MCP server](docs/images/09-mcp-agent-note.png)

- **Context for the agent**: it searches your notes (`search_notes`) and reads the linked docs before touching the code, and you see everything it wrote in the app, as plain `.md` files you can keep in git.

## Features

- **Markdown editor**:
  - almost WYSIWYG;
  - headings, bold, italic, strike-through, highlight, links, code, lists, checklists, quotes, code blocks, tables and images.
- **Floating toolbar**:
  - drag it anywhere, or dock it to any side of the editor;
  - text width and margins are set right from the toolbar.
- **Folders** inside notebooks, shown as a tree. Notes and folders are organized by drag and drop; **F2** renames; the list can be widened by its edge.
- **Autosave**: the note is written a moment after you stop typing and when you leave the window.
- **Notebook overview**: cards for folders and notes that you can arrange freely, with a preview when you hover over a card.
- **Formatted notes**: a note opens as a page (tables, links between notes, images, diagrams); **Ctrl+R** or the pencil in the header switch to editing, and a double-click edits that spot. In the editor, tables show as a grid until the cursor enters them.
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
- **Linked folders**: show a project's docs folder inside a notebook, live and without copying. It stays read-only until you allow editing.
- **MCP server for agents** (Claude Code, Codex…): the agent reads, searches and creates notes, links project folders and makes draw.io diagrams. It asks for your permission before changing project folders.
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
- **Drag and drop** organizes notes and folders: onto a folder, it goes in; onto a note, into that note's folder; onto the empty part of the list, to the root. There's also **Move to Folder…** in the note menu.
- **F2** renames the selected folder or note (in the editor, the open note).
- To see long names, **drag the right edge of the list** to widen it; a double-click on the edge resets it.
- Notes are **saved automatically** 2 s after you stop typing and when you leave the window (Preferences → Enable autosave).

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
| `Ctrl+R` | Switch between reading and editing | `F2` | Rename folder or note |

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

### 7. Linked folders

In the notebook menu (right-click the notebook), **Link Folder…** picks a folder on your computer, for example `~/projects/app-x/docs`. It shows up inside the notebook with a link icon, and a notebook can have as many linked folders as you want:

- only `.md` and `.txt` files are shown; `.git`, `node_modules`, `build` and the like are left out;
- nothing is copied: changes in the folder show up in the app on their own;
- notes open **read-only**. The **Allow Editing** button unlocks that folder until you close the app;
- when linking, you can give the folder a **nickname**, its name in the notebook. To change it later, use **Rename…** in the folder menu; the folder on disk keeps its own name;
- **Unlink Folder…** (folder menu) removes the link and leaves the files where they are;
- you can also link a folder that holds the notebook itself (the folder above it, for example): the notebook's part isn't listed twice.

### 8. Formatted notes (reading mode)

Notes open **formatted**, like on GitHub: tables with a grid, highlighted code, images, links, Mermaid diagrams and drawings.

- **Ctrl+R** or the pencil in the header switch between reading and editing;
- a **double-click** on a passage opens the editor at that line;
- links to other notes (`[Guide](Guides/01%20-%20Jira.md)`) open the note in the app; web links go to the browser;
- new or empty notes open in the editor;
- to always open in the editor, turn off **Preferences → Open notes formatted**.

In the **editor**, tables show as a grid too. Click it, or move the cursor into it, and the `|` text comes back for editing; the file never changes because of the grid.

![A table shown as a grid in the editor](docs/images/08-table-grid-editor.png)

The page has no network access, and scripts written inside a note don't run.

### 9. MCP server for agents

Dev Notes comes with an [MCP](https://modelcontextprotocol.io) server (`devnotes-mcp`) for agents like Claude Code and Codex. It is part of the Flatpak and needs neither Node nor Python.

```bash
# Claude Code
claude mcp add dev-notes -- flatpak run --command=devnotes-mcp io.github.ronaldomafra.DevNotes
```

```toml
# Codex (~/.codex/config.toml)
[mcp_servers.dev-notes]
command = "flatpak"
args = ["run", "--command=devnotes-mcp", "io.github.ronaldomafra.DevNotes"]
```

Things to ask the agent:

- "See what's in `~/projects/app-x/docs` and link it to the *App X* notebook."
- "Create the note *Backend/Login flow* with a draw.io diagram of the flow."
- "Turn the Mermaid in the *Auth flow* note into a draw.io diagram."

| Tools | What they do |
|---|---|
| `list_notebooks`, `list_notes`, `read_note`, `search_notes` | read and search |
| `create_notebook`, `create_folder`, `create_note`, `update_note`, `add_mermaid`, `delete_note` | write (deleting goes to the app's trash) |
| `scan_folder`, `read_file`, `link_folder`, `unlink_folder`, `rename_linked_folder` | look at a folder on your computer and link it to a notebook |
| `create_diagram`, `convert_mermaid_block`, `read_diagram`, `update_diagram` | editable draw.io diagrams, in the same format as the app |

**Permissions**: in Dev Notes' own storage the agent works without asking. To change an external notebook or a linked folder (your project folders), it asks first: in the agent's own chat when the agent supports it, otherwise in a Dev Notes window. The choices are *once*, *for this session* or *deny*. With `--read-only`, the server offers only the reading tools. `~/.var/app/io.github.ronaldomafra.DevNotes/cache/dev-notes/mcp.log` lists the agents that connected.

## Development

| What | How |
|---|---|
| Build and install the Flatpak | `./build.flatpak.sh` |
| Automated end-to-end test (drives the real app) | `tools/selftest.sh <output-dir>`: prints `PASS`/`FAIL` and saves screenshots. Close Dev Notes first. |
| Regenerate the README screenshots | `tools/screenshots.sh`: uses sample notes in a temporary folder; your notes are not touched. |
| Test the MCP server (`devnotes-mcp`) | `tools/mcp-test.sh`: talks to the server in a temporary folder and checks the answers. Needs a graphical session (draw.io runs off screen). |
| Update the embedded draw.io | `tools/update-drawio.sh <version> <sha256>`: downloads `draw.war` and copies the trimmed app into `web/drawio` |
| Rebuild the embedded Excalidraw | `tools/build-excalidraw.sh`: `npm ci` + Vite, output in `web/excalidraw/app` (needs Node.js; only when changing `web/excalidraw/src`) |

Code map:

- `src/ui/edit_view/`: editor, preview panel and the note ↔ drawing flow.
- `src/ui/diagram/`: the draw.io/Excalidraw editor window.
- `src/mermaid/`: preview page, reading-mode page (`reader.html`, with `marked`) and draw.io host page.
- `src/ui/widgets/markdown/`: the Markdown editor and the table grid (`table_grid.vala`).
- `lib/linked_folders.vala`: linked folders.
- `mcp/`: the MCP server (`devnotes-mcp`); plan and decisions in [docs/PLANO-MCP.md](docs/PLANO-MCP.md) (Portuguese).
- `web/`: the embedded editors.

Plans and decisions are in [docs/BACKLOG.md](docs/BACKLOG.md) and [docs/PLANO-DIAGRAMAS.md](docs/PLANO-DIAGRAMAS.md), both in Portuguese.

Internal class names stay `Folio.*`, to make merging from upstream easier.

## Credits and licenses

- Dev Notes is licensed under **GPL-3.0-or-later**, like Folio. See [COPYING](COPYING).
- Based on [Folio](https://github.com/toolstack/Folio) by Greg Ross and contributors, itself a fork of [Paper](https://gitlab.com/posidon_software/paper) by Zagura.
- Embedded components:
  - [draw.io](https://github.com/jgraph/drawio): Apache-2.0, © JGraph Ltd;
  - [Excalidraw](https://github.com/excalidraw/excalidraw): MIT;
  - [Mermaid](https://github.com/mermaid-js/mermaid): MIT;
  - [marked](https://github.com/markedjs/marked): MIT.
- Details, versions and trademark notes: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Dev Notes is not affiliated with, or endorsed by, the Folio, draw.io/JGraph, Excalidraw, Mermaid or marked projects.

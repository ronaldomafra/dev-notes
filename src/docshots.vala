// Screenshots for the README (docs/images), run with tools/screenshots.sh.
// Like the self-test, it works in a temporary folder with in-memory settings
// (DEVNOTES_SELFTEST=<dir>) and drives the real window; the pictures go to
// DEVNOTES_DOCSHOTS=<dir>.
public class Folio.DocShots : Object {

	private Window window;
	private string dir;
	private string out_dir;
	private const string NOTEBOOK = "My Project";

	public DocShots (Window window, string dir, string out_dir) {
		this.window = window;
		this.dir = dir;
		this.out_dir = out_dir;
	}

	private async void wait (uint ms) {
		Timeout.add (ms, wait.callback);
		yield;
	}

	private async bool wait_for (owned Gtk.CustomFilterFunc cond, uint timeout_ms) {
		uint waited = 0;
		while (!cond (null)) {
			if (waited >= timeout_ms) return false;
			yield wait (100);
			waited += 100;
		}
		return true;
	}

	private void save (Gdk.Texture texture, string name) {
		DirUtils.create_with_parents (out_dir, 0755);
		texture.save_to_png (@"$out_dir/$name.png");
		print ("SHOT: %s/%s.png\n", out_dir, name);
	}

	private bool shot (string name, Gtk.Window? of = null) {
		Gtk.Window target = of ?? window;
		var paintable = new Gtk.WidgetPaintable (target);
		var snapshot = new Gtk.Snapshot ();
		paintable.snapshot (snapshot, target.get_width (), target.get_height ());
		var node = snapshot.to_node ();
		if (node == null) {
			print ("INFO: %s: nothing drawn (mapped %s, %dx%d)\n", name, target.get_mapped ().to_string (),
				target.get_width (), target.get_height ());
			return false;
		}
		save (target.get_renderer ().render_texture (node, null), name);
		return true;
	}

	// The main window, brought back to the front after an editor window closed.
	private async void main_shot (string name) {
		var settings = new Settings (Config.APP_ID);
		settings.set_boolean ("mermaid-preview", false);
		yield wait (200);
		settings.set_int ("mermaid-preview-width", 560);
		settings.set_boolean ("mermaid-preview", true);
		yield wait (2500);
		for (int i = 0; i < 5; i++) {
			window.present ();
			yield wait (600);
			if (shot (name)) return;
		}
	}

	// Editor windows: the whole window when GTK can draw it, else the page.
	private async void editor_shot (string name, DiagramEditorWindow ed) {
		if (shot (name, ed)) return;
		var texture = yield ed.snapshot_page ();
		if (texture != null) save (texture, name);
	}

	private void put (string rel, string text) {
		var path = @"$dir/data/$NOTEBOOK/$rel";
		DirUtils.create_with_parents (Path.get_dirname (path), 0755);
		try {
			GLib.FileUtils.set_contents (path, text);
		} catch (Error e) {
			print ("ERROR: %s\n", e.message);
		}
	}

	private Note? find_note (string name) {
		var nb = window.window_model.notebook;
		if (nb == null || nb.loaded_notes == null) return null;
		foreach (var n in nb.loaded_notes) if (n.name == name) return n;
		return null;
	}

	public async void run () {
		var model = window.window_model;
		yield wait (800);

		var color = Gdk.RGBA ();
		color.parse ("#3584e4");
		try {
			model.create_notebook (new NotebookInfo (NOTEBOOK, color));
		} catch (Error e) {
			print ("ERROR: %s\n", e.message);
			finish ();
			return;
		}

		put ("Backend/Auth flow.md", AUTH_FLOW);
		put ("Backend/Database indexes.md", "# Database indexes\n\nAdd a composite index on `(user_id, created_at)` for the timeline query.\n\n| Table | Index | Status |\n|---|---|---|\n| `posts` | `(user_id, created_at)` | **in review** |\n| `comments` | `(post_id)` | done |\n| `likes` | `(user_id, post_id)` unique | done |\n\n- [x] Measure with `EXPLAIN ANALYZE`\n- [ ] Create the index concurrently\n");
		put ("Android/Room migrations.md", "# Room migrations\n\nMigration 4 → 5 adds the **updatedAt** column. Use `AutoMigration` when possible.\n\n## Tasks\n\n- [x] Write the migration\n- [ ] Test on a real device\n- [ ] Update the docs\n\n```kotlin\nval MIGRATION_4_5 = object : Migration(4, 5) {}\n```\n");
		put ("Android/Gradle tips.md", "# Gradle tips\n\nUse the **configuration cache** and version catalogs. Keep build logic in `build-logic/`.\n");
		put ("Release checklist.md", "# Release checklist\n\n- [x] Bump the version\n- [x] Update the changelog\n- [ ] Tag the release\n- [ ] Publish the Flatpak bundle\n\n> Ship small, ship often.\n");
		put ("Ideas.md", "# Ideas\n\nKeyboard-first navigation: `Ctrl+K` for search, `Ctrl+P` to jump between notes.\n");
		yield wait (1800);

		// 1. A note with formatting and its live Mermaid diagram.
		var note = find_note ("Auth flow");
		if (note == null) {
			print ("ERROR: note not found\n");
			finish ();
			return;
		}
		model.select_note (note);
		window.navigate_to_edit_view ();
		new Settings (Config.APP_ID).set_int ("mermaid-preview-width", 560);
		new Settings (Config.APP_ID).set_boolean ("mermaid-preview", true);
		yield wait (3500);
		var buffer = model.current_buffer;
		Gtk.TextIter start;
		buffer.get_start_iter (out start);
		buffer.place_cursor (start);
		yield wait (800);
		shot ("01-main");

		// 2. Notebook overview, with the preview of a note under the pointer.
		model.select_root ();
		window.show_overview ();
		yield wait (1500);
		var ov = window.overview;
		ov.simulated_pointer = true;
		ov.arrange ("name");
		yield wait (400);
		ov.simulate_hover ("note:Release checklist.md");
		yield wait (900);
		shot ("02-overview");
		ov.hover_at (-1, -1);
		ov.simulate_hover ("folder:Backend");
		yield wait (900);
		shot ("02b-overview-folder");
		ov.hover_at (-1, -1);
		yield wait (300);

		// 3. "Edit" on the Mermaid diagram: draw.io, with pencil and notes.
		note = find_note ("Auth flow");
		model.select_note (note);
		window.navigate_to_edit_view ();
		yield wait (3000);
		var editor = window.editor;
		var ed = editor.edit_diagram (0);
		if (ed == null) {
			print ("ERROR: no diagram editor\n");
			finish ();
			return;
		}
		yield wait_for (() => ed.loaded, 30000);
		yield wait (1500);
		var annotated = yield ed.eval ("(function(){ try { return " + ANNOTATE_DRAWIO + "; } catch (e) { return 'JS error: ' + e + ' ' + e.stack; } })()");
		print ("INFO: draw.io annotations: %s\n", annotated);
		yield wait (1200);
		yield editor_shot ("03-drawio", ed);

		ed.request_save ();
		yield wait_for (() => !ed.dirty, 15000);
		yield wait (500);
		ed.destroy ();
		yield wait (2500);
		buffer = model.current_buffer;
		buffer.get_start_iter (out start);
		buffer.place_cursor (start);
		yield wait (500);
		yield main_shot ("04-note-with-drawing");

		// 5. Free drawing (Excalidraw) from the note toolbar.
		Gtk.TextIter end;
		buffer.get_end_iter (out end);
		buffer.place_cursor (end);
		var ex = editor.new_drawing_in_note (DiagramKind.EXCALIDRAW);
		yield wait_for (() => ex.page_ready && ex.loaded, 30000);
		yield wait (800);
		yield ex.eval (EXCALIDRAW_DEMO);
		yield wait_for (() => ex.loaded, 10000);
		yield wait (1500);
		yield editor_shot ("05-excalidraw", ex);
		ex.request_save ();
		yield wait (1500);
		ex.destroy ();
		yield wait (2500);
		yield main_shot ("06-note-with-drawings");

		yield reading_and_links ();
		yield table_grid ();
		yield mcp_note ();

		finish ();
	}

	private async void close_preview () {
		new Settings (Config.APP_ID).set_boolean ("mermaid-preview", false);
		yield wait (300);
	}

	// Opens a note formatted and waits until the page is drawn.
	private async void open_reading (Note note) {
		var drawn = false;
		var handler = window.editor.reader_rendered.connect (() => drawn = true);
		new Settings (Config.APP_ID).set_boolean ("open-in-reading-mode", true);
		model_select (note);
		for (int i = 0; i < 80 && !drawn; i++) yield wait (100);
		window.editor.disconnect (handler);
		if (!window.editor.reading) window.toggle_reading ();
		yield wait (2500);
	}

	private void model_select (Note note) {
		window.window_model.select_note (note);
		window.navigate_to_edit_view ();
	}

	// 7. A project's docs folder linked into the notebook, read formatted.
	private async void reading_and_links () {
		var src = @"$dir/projects/mobile-app/docs";
		put_abs (@"$src/README.md", PROJECT_README);
		put_abs (@"$src/architecture/modules.md", "# Modules\n\nOne Gradle module per feature; `core` holds what is shared.\n");
		put_abs (@"$src/adr/0001-kotlin-multiplatform.md", "# ADR 0001: Kotlin Multiplatform\n\nShare the domain and data layers between Android and iOS.\n");
		put_abs (@"$src/adr/0002-offline-sync.md", "# ADR 0002: Offline sync\n\nLocal database first; the server is updated in the background.\n");
		put_abs (@"$src/guides/release.md", "# Release guide\n\nTag, build and publish.\n");
		var nb = window.window_model.notebook as LocalNotebook;
		if (nb == null) return;
		try {
			LinkedFolders.add (nb, src, "Mobile app docs");
		} catch (Error e) {
			print ("ERROR: link: %s\n", e.message);
			return;
		}
		window.window_model.reload_current_notebook ();
		yield wait (1500);
		Note? readme = null;
		foreach (var n in nb.loaded_notes) if (n.rel_path == "Mobile app docs/README.md") readme = n;
		if (readme == null) {
			print ("ERROR: linked README not found\n");
			return;
		}
		yield close_preview ();
		yield open_reading (readme);
		shot ("07-reading-linked-folder");
	}

	// 8. The same kind of table in the editor: a grid until the cursor enters.
	private async void table_grid () {
		new Settings (Config.APP_ID).set_boolean ("open-in-reading-mode", false);
		var note = find_note ("Database indexes");
		if (note == null) return;
		model_select (note);
		yield wait (1200);
		if (window.editor.reading) window.toggle_reading ();
		var buffer = window.window_model.current_buffer;
		Gtk.TextIter start;
		buffer.get_start_iter (out start);
		buffer.place_cursor (start);
		yield wait (1500);
		shot ("08-table-grid-editor");
	}

	// 9. A note and a draw.io diagram made by an agent: the real devnotes-mcp
	// server, called the way Claude Code or Codex call it.
	private async void mcp_note () {
		try {
			var launcher = new SubprocessLauncher (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE);
			launcher.setenv ("DEVNOTES_NOTES_DIR", @"$dir/data", true);
			launcher.setenv ("DEVNOTES_CONFIG_HOME", @"$dir/config", true);
			launcher.setenv ("DEVNOTES_CACHE_HOME", @"$dir/cache", true);
			var proc = launcher.spawnv ({ "devnotes-mcp" });
			var input = proc.get_stdin_pipe ();
			var output = new DataInputStream (proc.get_stdout_pipe ());
			int id = 0;
			string[] calls = {
				"""{"jsonrpc":"2.0","id":ID,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"docshots","version":"1"}}}""",
				"""{"jsonrpc":"2.0","method":"notifications/initialized"}""",
				"""{"jsonrpc":"2.0","id":ID,"method":"tools/call","params":{"name":"create_note","arguments":{"notebook":"My Project","path":"Backend/Payment flow.md","content":""" + jstr (PAYMENT_NOTE) + "}}}",
				"""{"jsonrpc":"2.0","id":ID,"method":"tools/call","params":{"name":"create_diagram","arguments":{"notebook":"My Project","path":"Backend/Payment flow.md","caption":"Payment flow","after_heading":"Flow","mermaid":""" + jstr (PAYMENT_DIAGRAM) + "}}}",
			};
			foreach (var call in calls) {
				var notify = !call.contains ("\"id\":ID");
				var line = notify ? call : call.replace ("\"id\":ID", @"\"id\":$(++id)");
				yield input.write_all_async ((line + "\n").data, Priority.DEFAULT, null, null);
				if (notify) continue;
				var reply = yield output.read_line_async ();
				print ("INFO: mcp %d -> %s\n", id, reply == null ? "(none)" : reply.substring (0, int.min (reply.length, 160)));
			}
			yield input.close_async ();
			yield proc.wait_async ();
		} catch (Error e) {
			print ("ERROR: mcp: %s\n", e.message);
			return;
		}
		yield wait (2500);
		window.window_model.reload_current_notebook ();
		yield wait (1000);
		var note = find_note ("Payment flow");
		if (note == null) {
			print ("ERROR: the agent's note is missing\n");
			return;
		}
		yield open_reading (note);
		shot ("09-mcp-agent-note");
	}

	private static string jstr (string s) {
		var node = new Json.Node (Json.NodeType.VALUE);
		node.set_string (s);
		return Json.to_string (node, false);
	}

	private void put_abs (string path, string text) {
		DirUtils.create_with_parents (Path.get_dirname (path), 0755);
		try {
			GLib.FileUtils.set_contents (path, text);
		} catch (Error e) {
			print ("ERROR: %s\n", e.message);
		}
	}

	private const string PROJECT_README = """# Mobile app

Documentation of the app, kept next to the code in `docs/`.

| Area | Where | Owner |
|---|---|---|
| Architecture | [modules](architecture/modules.md) | Platform team |
| Decisions | [ADR 0001](adr/0001-kotlin-multiplatform.md), [ADR 0002](adr/0002-offline-sync.md) | Everyone |
| Releases | [release guide](guides/release.md) | Mobile team |

## Layers

```mermaid
flowchart LR
    UI[Compose UI] --> VM[ViewModel]
    VM --> UC[Use cases]
    UC --> R[(Repository)]
    R --> DB[(Local DB)]
    R --> API[REST API]
```

> **Tip:** the `shared` module builds for Android and iOS.
""";

	private const string PAYMENT_NOTE = """# Payment flow

Card payments go through the **payments service**; the app never sees the card number.

## Flow

## Notes

- Webhooks are retried for 24 h.
- Refunds use the same `payment_id`.
""";

	private const string PAYMENT_DIAGRAM = """flowchart LR
    A[Checkout] --> B[Payments service]
    B --> C{Approved?}
    C -->|yes| D[Order confirmed]
    C -->|no| E[Show error]
    B -.webhook.-> F[Ledger]
""";

	private void finish () {
		print ("DOCSHOTS: done\n");
		window.window_model.is_unsaved = false;
		window.get_application ().quit ();
	}

	private const string AUTH_FLOW = """# Auth flow

The mobile app signs in through the **API Gateway**. Tokens are short-lived *JWTs*; the refresh token is rotated on every use.

## Steps

1. The app sends the credentials to `/login`
2. The gateway checks the token on every request
3. Expired tokens go through `/refresh`

```mermaid
flowchart LR
    A[Mobile app] -->|login| B(API Gateway)
    B --> C{Token valid?}
    C -->|yes| D[Service]
    C -->|no| E[Refresh token]
    E --> B
```

- [x] Rotate refresh tokens
- [ ] Cache the JWKS in the gateway
""";

	// Pencil stroke (real pointer events), a loose red note and a sticky note.
	// Pencil loop (real pointer events) around the decision, a loose red note
	// and a sticky note; then fit everything in the window.
	private const string ANNOTATE_DRAWIO = """(function(){
		const w = document.getElementById('f').contentWindow;
		const ui = w.devnotesUi;
		const g = ui.editor.graph;
		const fit = () => { g.fit(60); g.zoomTo(Math.min(g.view.scale, 1.15)); g.center(); };
		fit();
		let dec = null, last = null;
		for (const cell of Object.values(g.model.cells)) {
			if (!g.model.isVertex(cell)) continue;
			const label = String(g.getLabel(cell) || '').replace(/<[^>]*>/g, '');
			if (label.indexOf('Token valid') >= 0) dec = cell;
			if (label.indexOf('Refresh token') >= 0) last = cell;
		}
		if (dec == null) return 'decision not found: ' + Object.values(g.model.cells).map(c => g.getLabel(c)).join(' | ');
		const ds = g.view.getState(dec);
		const box = ds.shape.node.getBoundingClientRect();
		const ox = box.left + box.width / 2, oy = box.top + box.height / 2;
		const rx = box.width * 0.85, ry = box.height * 0.85;
		const c = g.container;
		ui.actions.get('insertFreehand').funct();
		const fire = (type, x, y, buttons) => c.dispatchEvent(new w.PointerEvent(type, {
			bubbles: true, cancelable: true, pointerId: 1, pointerType: 'mouse', isPrimary: true,
			clientX: x, clientY: y, buttons: buttons, button: 0, view: w }));
		fire('pointerdown', ox + rx, oy, 1);
		let a = 0;
		for (let i = 1; i <= 70; i++) {
			a = i / 70 * Math.PI * 2.15;
			fire('pointermove', ox + Math.cos(a) * rx * (1 + i / 400), oy - Math.sin(a) * ry, 1);
		}
		fire('pointerup', ox + Math.cos(a) * rx, oy - Math.sin(a) * ry, 0);
		ui.actions.get('insertFreehand').funct();
		const s = g.view.scale, t = g.view.translate;
		const p = g.getDefaultParent();
		const mx = ds.getCenterX() / s - t.x, my = ds.y / s - t.y;
		g.insertVertex(p, null, 'Cache the JWKS here!', mx - 40, my - 75, 210, 30,
			'text;html=1;align=left;verticalAlign=middle;fontSize=18;fontStyle=1;fontColor=#E01B24;');
		const ls = g.view.getState(last);
		const lx = ls ? ls.x / s - t.x : mx + 150, ly = ls ? (ls.y + ls.height) / s - t.y : my + 150;
		g.insertVertex(p, null, 'TODO: rate-limit /refresh', lx - 20, ly + 40, 180, 70,
			'shape=note;whiteSpace=wrap;html=1;size=14;fillColor=#FFF2CC;strokeColor=#D6B656;fontColor=#333333;fontSize=14;');
		g.clearSelection();
		fit();
		return 'ok';
	})()""";

	// A small sketch, loaded as an .excalidraw.svg (scene in the SVG).
	private const string EXCALIDRAW_DEMO = """(function(){
		const base = { angle: 0, strokeColor: '#1e1e1e', backgroundColor: 'transparent', fillStyle: 'hachure',
			strokeWidth: 2, strokeStyle: 'solid', roughness: 1, opacity: 100, groupIds: [], roundness: null,
			seed: 7, version: 1, versionNonce: 1, isDeleted: false, boundElements: null, link: null, locked: false };
		const text = (id, x, y, s, size, color) => Object.assign({}, base, { id, type: 'text', x, y, width: s.length * size * 0.55,
			height: size * 1.25, text: s, originalText: s, fontSize: size, fontFamily: 5, textAlign: 'left',
			verticalAlign: 'top', containerId: null, autoResize: true, lineHeight: 1.25, strokeColor: color || '#1e1e1e' });
		const wave = [];
		for (let i = 0; i <= 60; i++) wave.push([i * 5, Math.sin(i / 6) * 18]);
		const els = [
			text('t1', 60, 40, 'Sprint idea: offline sync', 36, '#1971c2'),
			Object.assign({}, base, { id: 'r1', type: 'rectangle', x: 60, y: 130, width: 200, height: 110,
				backgroundColor: '#a5d8ff', roundness: { type: 3 } }),
			text('t2', 90, 168, 'Local DB', 26),
			Object.assign({}, base, { id: 'e1', type: 'ellipse', x: 470, y: 125, width: 210, height: 120,
				backgroundColor: '#b2f2bb' }),
			text('t3', 520, 168, 'Server', 26),
			Object.assign({}, base, { id: 'a1', type: 'arrow', x: 275, y: 185, width: 180, height: 0,
				points: [[0, 0], [180, 0]], startArrowhead: null, endArrowhead: 'arrow', startBinding: null, endBinding: null }),
			text('t4', 300, 145, 'sync', 22, '#e8590c'),
			Object.assign({}, base, { id: 'f1', type: 'freedraw', x: 90, y: 320, width: 300, height: 36,
				points: wave, pressures: [], simulatePressure: true, lastCommittedPoint: null, strokeColor: '#e03131' }),
			text('t5', 420, 300, 'conflicts? last write wins', 24, '#e03131'),
		];
		const scene = { type: 'excalidraw', version: 2, source: 'dev-notes', elements: els,
			appState: { viewBackgroundColor: '#ffffff' }, files: {} };
		const payload = btoa(JSON.stringify({ version: '1', encoding: 'bstring', compressed: false,
			encoded: JSON.stringify(scene) }));
		const svg = '<svg xmlns="http://www.w3.org/2000/svg"><!-- svg-source:excalidraw -->' +
			'<!-- payload-type:application/vnd.excalidraw+json --><!-- payload-version:2 -->' +
			'<!-- payload-start -->' + payload + '<!-- payload-end --></svg>';
		DevNotes.load({ svg });
		return 'ok';
	})()""";
}

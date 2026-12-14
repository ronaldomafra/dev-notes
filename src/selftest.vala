// Self-test of the Dev Notes features, run with DEVNOTES_SELFTEST=<dir>
// (see tools/selftest.sh). It works in <dir> only: a temporary notes folder
// and in-memory settings. It drives the real window, prints PASS/FAIL lines,
// saves screenshots to <dir>/shots and quits.
public class Folio.SelfTest : Object {

	private Window window;
	private string dir;
	private int failures = 0;

	public SelfTest (Window window, string dir) {
		this.window = window;
		this.dir = dir;
	}

	public static void prepare_settings (string dir) {
		var settings = new Settings (Config.APP_ID);
		settings.set_string ("notes-dir", dir + "/data");
		settings.set_string ("trash-dir", dir + "/data");
		settings.set_boolean ("mermaid-preview", true);
		var state = new Settings (@"$(Config.APP_ID).WindowState");
		state.set_string ("note", "");
		state.set_boolean ("maximized", false);
		state.set_int ("width", 1400);
		state.set_int ("height", 900);
	}

	private void check (bool ok, string what) {
		if (!ok) failures++;
		print ("%s: %s\n", ok ? "PASS" : "FAIL", what);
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

	private void screenshot (string name, Gtk.Window? of = null) {
		Gtk.Window target = of ?? window;
		var w = target.get_width ();
		var h = target.get_height ();
		var paintable = new Gtk.WidgetPaintable (target);
		var snapshot = new Gtk.Snapshot ();
		paintable.snapshot (snapshot, w, h);
		var node = snapshot.to_node ();
		if (node == null) {
			print ("INFO: screenshot %s: nothing drawn (mapped %s, %dx%d)\n", name, target.get_mapped ().to_string (), w, h);
			return;
		}
		var texture = target.get_renderer ().render_texture (node, null);
		var path = @"$dir/shots/$name.png";
		DirUtils.create_with_parents (@"$dir/shots", 0755);
		texture.save_to_png (path);
		print ("INFO: screenshot %s\n", path);
	}

	private string folder_of (string rel) {
		return @"$dir/data/Selftest/$rel";
	}

	public async void run () {
		var model = window.window_model;
		yield wait (800);

		// Notebook
		try {
			model.create_notebook (new NotebookInfo ("Selftest"));
		} catch (Error e) {
			check (false, "create notebook: " + e.message);
			finish ();
			return;
		}
		check (model.notebook != null && model.notebook.name == "Selftest", "notebook created and selected");

		// Folders: the header button / Ctrl+Alt+N create at the root
		// (request_new_folder ("") preselects the root).
		window.create_folder_from_ui ("", "Alpha");
		window.create_folder_from_ui ("", "Beta");
		check (GLib.FileUtils.test (folder_of ("Alpha"), FileTest.IS_DIR), "folder Alpha at root");
		check (GLib.FileUtils.test (folder_of ("Beta"), FileTest.IS_DIR), "second folder Beta also at root (not inside Alpha)");
		window.create_folder_from_ui ("Alpha", "Sub");
		check (GLib.FileUtils.test (folder_of ("Alpha/Sub"), FileTest.IS_DIR), "subfolder via \"New Folder Here\"");
		check (model.current_folder == "", "creating folders doesn't change the target folder");

		// Notes: root, then inside a folder
		window.create_note_in_folder ("");
		yield wait (200);
		check (model.note != null && model.note.folder == "", "new note at root");
		window.create_note_in_folder ("Alpha/Sub");
		yield wait (200);
		check (model.note != null && model.note.folder == "Alpha/Sub", "new note inside Alpha/Sub");
		var nested = model.note;
		check (model.find_position (nested) >= 0, "nested note visible in the tree");

		// Root selection resets the target
		model.select_root ();
		check (model.current_folder == "" && model.note == nested, "clicking the empty area targets the root, note stays open");

		// Move note to another folder
		window.try_move_note_to_folder (nested, "Beta");
		check (GLib.FileUtils.test (folder_of ("Beta/" + nested.file_name), FileTest.EXISTS), "move note to folder Beta");

		yield wait (500);
		screenshot ("01-folders");

		// Mermaid preview
		var editor = window.editor;
		window.navigate_to_edit_view ();
		var buffer = model.current_buffer;
		buffer.begin_user_action ();
		buffer.set_text ("# Diagram\n\n```mermaid\nflowchart TD\n    A[Start] --> B{Decision}\n    B -->|Yes| C[OK]\n    B -->|No| D[Retry]\n```\n\nText after.\n");
		buffer.end_user_action ();

		var shown = yield wait_for (() => editor.preview_visible, 3000);
		check (shown, "preview pane shown for a note with a mermaid block");
		var ready = yield wait_for (() => editor.preview_is_ready, 15000);
		check (ready, "preview page loaded (mermaid.js ready)");
		yield wait (2500);
		var svgs = yield editor.eval_in_preview ("String(document.querySelectorAll('.diagram .content svg').length)");
		check (svgs == "1", @"diagram rendered as SVG (count=$svgs)");
		var has_mermaid = yield editor.eval_in_preview ("String(typeof mermaid)");
		print ("INFO: typeof mermaid = %s\n", has_mermaid);
		var diag = yield editor.eval_in_preview ("location.href + ' | scripts=' + document.scripts.length + ' | errors=' + JSON.stringify(window.__errors || [])");
		print ("INFO: page = %s\n", diag);
		var err = yield editor.eval_in_preview ("String(document.querySelector('.diagram .error') ? document.querySelector('.diagram .error').textContent : '')");
		print ("INFO: diagram error text = '%s'\n", err);
		print ("INFO: preview pane width = %d\n", editor.preview_pane_width);
		check (editor.preview_pane_width >= 150, "preview pane has a usable width");
		screenshot ("02-mermaid");

		// Syntax error keeps the old drawing and shows a message
		buffer.set_text ("```mermaid\nflowchart TD\n    A[Start] --> \n```\n");
		yield wait (2500);
		var has_error = yield editor.eval_in_preview ("String(document.querySelector('.diagram.has-error') != null)");
		check (has_error == "true", "syntax error is reported in the preview");
		screenshot ("03-mermaid-error");

		// Clicking a diagram moves the cursor to its code
		buffer.set_text ("Intro\n\n```mermaid\nflowchart LR\n    X --> Y\n```\n");
		Gtk.TextIter start_iter;
		buffer.get_start_iter (out start_iter);
		buffer.place_cursor (start_iter);
		yield wait (2500);
		yield editor.eval_in_preview ("document.querySelector('.diagram').click(); 'ok'");
		yield wait (500);
		Gtk.TextIter cursor;
		buffer.get_iter_at_mark (out cursor, buffer.get_insert ());
		check (cursor.get_line () == 3, @"click on diagram jumps to its code (line $(cursor.get_line ()))");
		var active = yield editor.eval_in_preview ("String(document.querySelectorAll('.diagram.active').length)");
		check (active == "1", "block under the cursor is highlighted");

		// Turning the preview off hides the pane
		new Settings (Config.APP_ID).set_boolean ("mermaid-preview", false);
		yield wait (300);
		check (!editor.preview_visible, "toggle off hides the preview");
		new Settings (Config.APP_ID).set_boolean ("mermaid-preview", true);
		yield wait (300);
		check (editor.preview_visible, "toggle on shows it again");

		// Embedded editors (draw.io, Excalidraw), offline
		yield diagram_tests ();

		// Notebook overview
		yield overview_tests ();

		// External notebook: a folder outside the notes dir
		var ext = @"$dir/project/docs";
		DirUtils.create_with_parents (ext + "/guide", 0755);
		try {
			GLib.FileUtils.set_contents (ext + "/readme.md", "# Readme\n");
			GLib.FileUtils.set_contents (ext + "/guide/intro.md", "# Intro\n");
			GLib.FileUtils.set_contents (ext + "/main.c", "int main(){}\n");
		} catch (Error e) {}
		var info = new NotebookInfo ("Project Docs");
		info.custom_path = ext;
		window.try_create_notebook (info);
		yield wait (300);
		var nb = model.notebook;
		check (nb != null && nb.name == "Project Docs" && nb.is_external, "external notebook created and opened");
		check (model.current_folder == "", "opening a notebook targets its root");
		if (nb != null) {
			check (nb.loaded_notes.size == 2, @"external notebook lists only notes ($(nb.loaded_notes.size))");
			check (!GLib.FileUtils.test (ext + "/.config", FileTest.EXISTS), "nothing written into the external folder");
			try {
				GLib.FileUtils.set_contents (ext + "/guide/written-by-other-app.md", "hello\n");
			} catch (Error e) {}
			yield wait (1500);
			var seen = false;
			foreach (var n in nb.loaded_notes) if (n.name == "written-by-other-app") seen = true;
			check (seen, "file created by another program shows up automatically");
			yield wait (300);
			check (model.current_folder == "", "list reloads don't change the target folder");
			window.create_note_in_folder (model.current_folder);
			yield wait (200);
			check (model.note != null && model.note.folder == "" && GLib.FileUtils.test (ext + "/" + model.note.file_name, FileTest.EXISTS),
				"new note goes to the external folder root");
			window.create_folder_from_ui ("", "From App");
			check (GLib.FileUtils.test (ext + "/From App", FileTest.IS_DIR), "folder created inside the external folder");
			yield wait (500);
			screenshot ("04-external");
			window.try_delete_notebook (nb);
			check (GLib.FileUtils.test (ext + "/readme.md", FileTest.EXISTS)
				&& model.notebook_provider.find_notebook ("Project Docs") == null,
				"removing the external notebook keeps its files");
		}

		// No WebKit data inside the notes folder
		check (!GLib.FileUtils.test (@"$dir/data/$(Config.APP_ID)", FileTest.EXISTS), "WebKit left no folder in the notes dir");
		check (model.notebook_provider.find_notebook (Config.APP_ID) == null, "no bogus notebook from the app data folder");

		finish ();
	}

	private void put (string rel, string text) {
		try {
			GLib.FileUtils.set_contents (folder_of (rel), text);
		} catch (Error e) {
			check (false, "write " + rel + ": " + e.message);
		}
	}

	private async void editor_shot (string name, DiagramEditorWindow ed) {
		var texture = yield ed.snapshot_page ();
		if (texture == null) {
			print ("INFO: screenshot %s: no page snapshot\n", name);
			return;
		}
		DirUtils.create_with_parents (@"$dir/shots", 0755);
		texture.save_to_png (@"$dir/shots/$name.png");
		print ("INFO: screenshot %s/shots/%s.png\n", dir, name);
	}

	private string read_text (string path) {
		try {
			string text;
			GLib.FileUtils.get_contents (path, out text);
			return text;
		} catch (Error e) {
			return "";
		}
	}

	private async void diagram_tests () {
		var editor = window.editor;
		var buffer = window.window_model.current_buffer;
		buffer.set_text ("# Fluxo\n\n```mermaid\nflowchart TD\n    A[Início] --> B{Pronto?}\n    B -->|Sim| C[Salvar]\n    B -->|Não| A\n```\n");
		yield wait (2500);

		// draw.io: Mermaid → editable diagram
		var t0 = get_monotonic_time ();
		var ed = editor.edit_diagram (0);
		check (ed != null, "\"Edit\" on a Mermaid diagram opens the diagram editor");
		if (ed == null) return;
		var ready = yield wait_for (() => ed.page_ready, 30000);
		check (ready, "draw.io loaded offline (embed init)");
		var loaded = yield wait_for (() => ed.loaded, 30000);
		check (loaded, "Mermaid imported into draw.io");
		print ("INFO: draw.io ready+import in %lld ms\n", (get_monotonic_time () - t0) / 1000);
		yield wait (2000);
		var xml = yield ed.eval ("DevNotes.lastXml()");
		print ("INFO: draw.io model: %d chars, vertex cells %d\n", xml.length, xml.split ("vertex=\"1\"").length - 1);
		check (xml.contains ("Salvar") && xml.contains ("Pronto?"), "Mermaid nodes became draw.io shapes");
		check (xml.contains ("vertex=\"1\"") && !xml.contains ("shape=image"), "shapes are editable (not a single image)");
		yield editor_shot ("10-drawio-mermaid", ed);

		// Whiteboard tools: pencil (freehand), loose text, sticky notes.
		var tools = yield ed.eval ("""(function(){
			const d = document.getElementById('f').contentWindow.document;
			return [...d.querySelectorAll('[title]')].map(e => e.getAttribute('title')).filter(t => t).join(' | ');
		})()""");
		print ("INFO: draw.io tool titles: %s\n", tools);
		check (tools.down ().contains ("mão livre"), "pencil (freehand) tool visible in the editor");
		check (tools.contains ("Texto"), "text tool visible in the editor");

		// Draw a stroke with the pencil through real pointer events.
		var before = yield ed.eval ("String(DevNotes.ui().editor.graph.model.getDescendants(DevNotes.ui().editor.graph.model.root).length)");
		var stroke = yield ed.eval ("""(function(){
			const w = document.getElementById('f').contentWindow;
			const ui = w.devnotesUi;
			ui.actions.get('insertFreehand').funct();
			const c = ui.editor.graph.container;
			const r = c.getBoundingClientRect();
			const fire = (type, x, y, buttons) => c.dispatchEvent(new w.PointerEvent(type, {
				bubbles: true, cancelable: true, pointerId: 1, pointerType: 'mouse', isPrimary: true,
				clientX: r.left + x, clientY: r.top + y, buttons: buttons, button: 0, view: w }));
			fire('pointerdown', 420, 200, 1);
			for (let i = 1; i <= 40; i++) fire('pointermove', 420 + i * 6, 200 + Math.sin(i / 4) * 40, 1);
			fire('pointerup', 660, 200, 0);
			return 'ok';
		})()""");
		yield wait (800);
		var after = yield ed.eval ("String(DevNotes.ui().editor.graph.model.getDescendants(DevNotes.ui().editor.graph.model.root).length)");
		print ("INFO: freehand: %s, cells %s -> %s\n", stroke, before, after);
		check (int.parse (after) > int.parse (before), "pencil stroke added to the diagram");
		yield ed.eval ("""(function(){
			const g = DevNotes.ui().editor.graph;
			g.insertVertex(g.getDefaultParent(), null, 'Anotação solta na tela', 420, 300, 180, 30,
				'text;html=1;align=left;verticalAlign=middle;fontSize=16;');
			return 'ok';
		})()""");
		yield wait (600);
		check (ed.dirty, "drawing on the diagram marks it as changed");
		yield editor_shot ("10b-drawio-whiteboard", ed);

		// Appearance: classic and hand-drawn sketch, keeping the diagram.
		ed.activate_action_variant ("editor.ui", new Variant.string ("kennedy"));
		var re1 = yield wait_for (() => ed.loaded, 30000);
		yield wait (1500);
		var xml_k = yield ed.eval ("DevNotes.lastXml()");
		check (re1 && xml_k.contains ("Anotação solta"), "switching to the classic look keeps the drawing");
		check (ed.dirty, "unsaved changes survive the appearance change");
		yield editor_shot ("10c-drawio-classic", ed);
		ed.activate_action_variant ("editor.ui", new Variant.string ("sketch"));
		yield wait_for (() => ed.loaded, 30000);
		yield wait (1500);
		yield editor_shot ("10d-drawio-sketch", ed);
		ed.activate_action_variant ("editor.ui", new Variant.string ("simple"));
		yield wait_for (() => ed.loaded, 30000);
		yield wait (1000);

		// First save: the note gets the image; the Mermaid code stays as a reference.
		var drawio_path = ed.target.get_path ();
		check (drawio_path.has_suffix ("-diagrama-1.drawio.svg") && "/assets/" in drawio_path,
			"converted diagram goes to assets/<note>-diagrama-1.drawio.svg");
		ed.request_save ();
		var saved = yield wait_for (() => GLib.FileUtils.test (drawio_path, FileTest.EXISTS), 15000);
		var svg = read_text (drawio_path);
		check (saved && svg.contains ("<svg") && svg.contains ("content=\""), "saved .drawio.svg (image + editable diagram)");
		check (svg.contains ("Salvar"), "saved image shows the diagram text");
		check (svg.contains ("&lt;mxGraphModel"), "diagram stored uncompressed (readable, diffable)");
		check (!ed.dirty, "editor is clean after saving");
		yield wait (500);
		Gtk.TextIter ba, bb;
		buffer.get_bounds (out ba, out bb);
		var note = buffer.get_text (ba, bb, true);
		print ("INFO: note after conversion:\n%s\n", note);
		var link = "assets/" + Path.get_basename (drawio_path);
		check (note.contains ("![Diagrama](" + link + ")"), "note shows the diagram image");
		check (note.contains ("```mermaid-original drawio=" + link) && note.contains ("A[Início] --> B{Pronto?}"),
			"Mermaid code kept in the note as a reference");
		check (!note.contains ("```mermaid\n"), "the Mermaid block is no longer drawn");
		ed.destroy ();
		yield wait (2500);
		var imgs = yield editor.eval_in_preview ("String(document.querySelectorAll('.diagram.image img').length) + '/' + document.querySelectorAll('.diagram').length");
		check (imgs == "1/1", @"preview shows the drawing instead of the Mermaid diagram ($imgs)");
		screenshot ("11a-note-with-drawing");

		// Edit again from the preview: opens the drawing, offers reimport.
		var again = editor.edit_diagram (0);
		check (again != null, "\"Edit\" on the drawing opens it");
		if (again != null) {
			var ok = yield wait_for (() => again.loaded, 30000);
			yield wait (1000);
			var xml2 = yield again.eval ("DevNotes.lastXml()");
			check (ok && xml2.contains ("Salvar"), "reopening the .drawio.svg restores the diagram");
			check (xml2.contains ("Anotação solta"), "pencil stroke and loose text were saved");
			check (!again.dirty, "reopened diagram is not marked as changed");
			check (again.mermaid_source != null && again.mermaid_source.contains ("Pronto?"),
				"\"Reimport from Mermaid\" available (code found in the note)");
			yield editor_shot ("11-drawio-reopen", again);
			again.reimport_now ();
			var re = yield wait_for (() => again.loaded, 30000);
			yield wait (1000);
			var xml3 = yield again.eval ("DevNotes.lastXml()");
			check (re && xml3.contains ("Pronto?") && !xml3.contains ("Anotação solta"),
				"reimport replaces the drawing with the Mermaid diagram");
			check (again.dirty, "reimported diagram is marked as changed");
			again.destroy ();
		}

		// Toolbar: new draw.io diagram inserted at the cursor.
		Gtk.TextIter endi;
		buffer.get_end_iter (out endi);
		buffer.place_cursor (endi);
		var nd = editor.new_drawing_in_note (DiagramKind.DRAWIO);
		var nd_ok = yield wait_for (() => nd != null && nd.loaded, 30000);
		check (nd_ok, "toolbar \"Insert draw.io Diagram\" opens an empty diagram");
		if (nd_ok) {
			yield nd.eval ("""(function(){
				const g = DevNotes.ui().editor.graph;
				g.insertVertex(g.getDefaultParent(), null, 'Novo quadro', 40, 40, 140, 60, 'rounded=1;whiteSpace=wrap;');
				return 'ok';
			})()""");
			yield wait (500);
			var nd_path = nd.target.get_path ();
			nd.request_save ();
			yield wait_for (() => GLib.FileUtils.test (nd_path, FileTest.EXISTS), 15000);
			yield wait (500);
			buffer.get_bounds (out ba, out bb);
			note = buffer.get_text (ba, bb, true);
			check (nd_path.has_suffix ("-diagrama-2.drawio.svg")
				&& note.contains ("![Diagrama](assets/" + Path.get_basename (nd_path) + ")"),
				"new diagram saved and linked in the note");
			nd.destroy ();
		}

		// Excalidraw: free drawing, also from the toolbar.
		t0 = get_monotonic_time ();
		var ex = editor.new_drawing_in_note (DiagramKind.EXCALIDRAW);
		var ex_ready = yield wait_for (() => ex.page_ready && ex.loaded, 30000);
		check (ex_ready, "Excalidraw loaded offline");
		print ("INFO: Excalidraw ready in %lld ms\n", (get_monotonic_time () - t0) / 1000);
		yield ex.eval ("DevNotes.addTestText('Olá Dev Notes'); 'ok'");
		yield wait (1500);
		var count = yield ex.eval ("String(DevNotes.elementCount())");
		check (count == "1", @"text added through the API ($count)");
		check (ex.dirty, "drawing marked as changed");
		var fonts = yield ex.eval ("String([...document.fonts].filter(f => f.status == 'loaded').map(f => f.family).join(','))");
		print ("INFO: Excalidraw fonts loaded: %s\n", fonts);
		check (fonts.contains ("Excalifont"), "hand-drawn font loaded from the app");
		yield editor_shot ("12-excalidraw", ex);

		var ex_path = ex.target.get_path ();
		ex.request_save ();
		var ex_saved = yield wait_for (() => GLib.FileUtils.test (ex_path, FileTest.EXISTS), 15000);
		var ex_svg = read_text (ex_path);
		check (ex_saved && ex_svg.contains ("<svg") && ex_svg.contains ("payload-type:application/vnd.excalidraw+json"),
			"saved .excalidraw.svg (image + editable drawing)");
		yield wait (500);
		buffer.get_bounds (out ba, out bb);
		note = buffer.get_text (ba, bb, true);
		check (note.contains ("![Desenho](assets/" + Path.get_basename (ex_path) + ")"), "drawing linked in the note");
		ex.destroy ();
		yield wait (2500);
		var imgs3 = yield editor.eval_in_preview ("String(document.querySelectorAll('.diagram.image img').length)");
		check (imgs3 == "3", @"preview shows the three drawings ($imgs3)");
		screenshot ("13-note-with-drawings");

		try {
			var ex2 = DiagramEditorWindow.open_file (window, File.new_for_path (ex_path));
			ex2.present ();
			var ok = yield wait_for (() => ex2.loaded, 30000);
			yield wait (800);
			var c2 = yield ex2.eval ("String(DevNotes.elementCount())");
			check (ok && c2 == "1", @"reopening the .excalidraw.svg restores the drawing ($c2)");
			check (!ex2.dirty, "reopened drawing is not marked as changed");
			ex2.destroy ();
		} catch (Error e) {
			check (false, "reopen .excalidraw.svg: " + e.message);
		}

		// Everything the editors asked for is inside the app.
		var missing = string.joinv (", ", EditorScheme.missing.to_array ());
		print ("INFO: devnotes:// not found: %s\n", missing == "" ? "(none)" : missing);
		var missing_code = false;
		foreach (var m in EditorScheme.missing)
			if (m.has_suffix (".js") || m.has_suffix (".css") || m.has_suffix (".txt")) missing_code = true;
		check (!missing_code, "no script, style or language file missing from the trimmed editors");
	}

	private async void overview_tests () {
		var model = window.window_model;
		var settings = new Settings (Config.APP_ID);
		put ("Alpha/Room migrations.md", "# Room migrations\n\nMigration 4 → 5 adds the **updatedAt** column. Use `AutoMigration` when possible.\n\n## Tasks\n\n- [x] Write the migration\n- [ ] Test on a real device\n- [ ] Update the [docs](https://example.com)\n\n```kotlin\nval MIGRATION_4_5 = object : Migration(4, 5) {}\n```\n");
		put ("Alpha/Gradle tips.md", "# Gradle tips\n\nUse the configuration cache and version catalogs.\n");
		put ("Beta/Ktor auth JWT.md", "# Ktor auth JWT\n\nConfigure the Authentication plugin with jwt, validate claims, refresh token rotation.\n\n```mermaid\nflowchart LR\n  A --> B\n```\n");
		put ("Shortcut ideas.md", "Ctrl+K for global search, Ctrl+P to switch notes, Alt+arrows to move between folders.\n");
		yield wait (1500);

		window.show_overview ();
		yield wait (600);
		var ov = window.overview;
		check (model.note == null && ov.get_mapped (), "overview shown when the note is closed");
		check (ov.title_text == "Selftest", @"overview title is the notebook ($(ov.title_text))");
		check (ov.folder_card_count == 2, @"overview lists the 2 root folders ($(ov.folder_card_count))");
		check (ov.note_card_count == 2, @"overview lists the root notes ($(ov.note_card_count))");
		// Let the reload after the save settle before looking at the cards.
		yield wait (1200);
		screenshot ("05-overview");

		settings.set_boolean ("overview-subfolders", true);
		yield wait (400);
		check (ov.note_card_count >= 5, @"\"Subfolders\" also shows the notes of the folders ($(ov.note_card_count))");

		// Hover: the real hover handler, then the preview is on the canvas.
		ov.simulated_pointer = true;
		var room_key = "note:Alpha/Room migrations.md";
		check (ov.card_for (room_key) != null, "card for a note inside a folder");
		ov.simulate_hover (room_key);
		yield wait (800);
		check (ov.preview_visible, "hovering a note card shows its preview");
		if (ov.preview_visible) screenshot ("06-overview-note-preview");
		ov.hover_at (-1, -1);
		yield wait (500);
		check (!ov.preview_visible, "the preview goes away when the pointer leaves");
		ov.simulate_hover ("folder:Alpha");
		yield wait (800);
		check (ov.preview_visible, "hovering a folder card shows its content");
		if (ov.preview_visible) screenshot ("06-overview-folder-preview");
		ov.simulate_hover_preview_note (0);
		yield wait (700);
		check (ov.note_in_folder_preview_visible, "hovering a note in the folder preview shows the note preview");
		if (ov.note_in_folder_preview_visible) screenshot ("06-overview-folder-note-preview");
		ov.hover_at (-1, -1);
		yield wait (500);

		// Free placement: drag a card anywhere; it stays there.
		int x0, y0, x1, y1;
		ov.position_of ("folder:Beta", out x0, out y0);
		ov.simulate_drag ("folder:Beta", 437, 301);
		ov.position_of ("folder:Beta", out x1, out y1);
		check (x1 >= x0 + 430 && y1 >= y0 + 294, @"dragged card moved freely ($x0,$y0 → $x1,$y1)");
		ov.refresh ();
		int x2, y2;
		ov.position_of ("folder:Beta", out x2, out y2);
		check (x2 == x1 && y2 == y1, "position kept after a refresh");
		var beta_card = ov.card_for ("folder:Beta");
		check (beta_card != null && beta_card.get_next_sibling () == null, "the moved card stays on top after a refresh");
		check (GLib.FileUtils.test (ov.layout_file, FileTest.EXISTS), "positions saved in the config dir");
		check (!GLib.FileUtils.test (folder_of (".devnotes"), FileTest.EXISTS), "nothing written into the notebook for the layout");

		// A click (no movement) opens; checked below with a note.
		// Drop a note on a folder card: moves it into the folder.
		var shortcut_key = "note:Shortcut ideas.md";
		int sx, sy, bx, by;
		ov.position_of (shortcut_key, out sx, out sy);
		ov.position_of ("folder:Beta", out bx, out by);
		check (sx >= 0 && bx >= 0, "note and folder cards found for the drop");
		if (sx >= 0 && bx >= 0) {
			ov.simulate_drag (shortcut_key, bx - sx + 20, by - sy + 20);
			yield wait (800);
			check (GLib.FileUtils.test (folder_of ("Beta/Shortcut ideas.md"), FileTest.EXISTS), "note dropped on a folder card is moved into it");
		}
		screenshot ("07-overview-free");

		// Arrange tidies everything into a grid again.
		ov.arrange ("name");
		yield wait (300);
		int ax, ay;
		ov.position_of ("folder:Alpha", out ax, out ay);
		check (ax == 24 && ay == 24, @"arrange by name puts Alpha first ($ax,$ay)");
		screenshot ("07-overview-arranged");

		// Open a folder: the overview shows it, new notes go there.
		ov.open_folder ("Alpha");
		yield wait (400);
		check (ov.title_text == "Alpha" && model.current_folder == "Alpha", "opening a folder card shows the folder");
		check (ov.folder_card_count == 1, @"subfolder Sub listed ($(ov.folder_card_count))");
		screenshot ("08-overview-folder");

		// Open a note from the overview
		var gradle = model.try_get_note_from_path ("Selftest/Alpha/Gradle tips");
		if (gradle != null) {
			// A click without moving: the drag handler opens the card.
			ov.simulate_drag ("note:Alpha/Gradle tips.md", 0, 0);
			yield wait (400);
			check (model.note == gradle && !ov.get_mapped (), "clicking a note card opens the note");
			screenshot ("09-note-from-overview");
		}

		// Closing the note returns to the overview of its folder
		window.show_overview ();
		yield wait (400);
		check (ov.get_mapped () && ov.title_text == "Alpha", "back to the overview of the note's folder");

		// Option off: the old empty page
		settings.set_boolean ("notebook-overview", false);
		yield wait (300);
		check (!ov.get_mapped (), "overview hidden when the option is off");
		settings.set_boolean ("notebook-overview", true);
		yield wait (300);
		check (ov.get_mapped (), "overview back when the option is on");
		ov.open_folder ("");
		yield wait (300);
	}

	private void finish () {
		print ("RESULT: %s (%d failures)\n", failures == 0 ? "ALL PASS" : "FAILED", failures);
		var app = window.get_application ();
		window.window_model.is_unsaved = false;
		app.quit ();
	}
}

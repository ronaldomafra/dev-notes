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
		// The older checks type in the editor; reading mode has its own part.
		settings.set_boolean ("open-in-reading-mode", false);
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
			// A folder linked into an external notebook (nothing written there)
			var other = @"$dir/other-docs";
			DirUtils.create_with_parents (other, 0755);
			try { GLib.FileUtils.set_contents (other + "/spec.md", "# Spec\n"); } catch (Error e) {}
			var ext_nb = nb as LocalNotebook;
			try {
				LinkedFolders.add (ext_nb, other);
				model.reload_current_notebook ();
				yield wait (300);
				var linked_seen = false;
				foreach (var n in nb.loaded_notes) if (n.rel_path == "other-docs/spec.md" && n.link != null) linked_seen = true;
				check (linked_seen && !GLib.FileUtils.test (ext + "/other-docs", FileTest.EXISTS),
					"folder linked into an external notebook (nothing written in it)");
			} catch (Error e) {
				check (false, "link into an external notebook: " + e.message);
			}
			screenshot ("04-external");
			window.try_delete_notebook (nb);
			check (GLib.FileUtils.test (ext + "/readme.md", FileTest.EXISTS)
				&& model.notebook_provider.find_notebook ("Project Docs") == null,
				"removing the external notebook keeps its files");
		}

		// Linked folder: a project folder inside a notebook, without copying
		yield linked_tests ();

		// Reading mode: the note formatted (tables, links, drawings)
		yield reading_tests ();

		// Autosave: typed text reaches the disk without switching notes
		yield autosave_tests ();

		// Editing stays editing while autosave runs
		yield edit_mode_stays_tests ();

		// F2, drag and drop of folders, width of the notes list
		yield organize_tests ();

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

	// All files under `root` with their contents (to compare before/after).
	private string tree_snapshot (string root) {
		var sb = new StringBuilder ();
		snapshot_dir (File.new_for_path (root), "", sb);
		return sb.str;
	}

	private void snapshot_dir (File dir, string rel, StringBuilder sb) {
		try {
			var names = new Gee.ArrayList<string> ();
			var en = dir.enumerate_children (FileAttribute.STANDARD_NAME, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
			FileInfo fi;
			while ((fi = en.next_file ()) != null) names.add (fi.get_name ());
			names.sort ();
			foreach (var name in names) {
				var child = dir.get_child (name);
				var r = rel == "" ? name : rel + "/" + name;
				if (child.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS) == FileType.DIRECTORY) {
					sb.append (r + "/\n");
					snapshot_dir (child, r, sb);
				} else {
					string text = "";
					try { GLib.FileUtils.get_contents (child.get_path (), out text); } catch (Error e) {}
					sb.append (r + "=" + text + "\n");
				}
			}
		} catch (Error e) {}
	}

	private async void organize_tests () {
		var model = window.window_model;
		var nb = model.notebook as LocalNotebook;
		if (nb == null) return;
		var app = window.get_application ();
		var accels = app.get_accels_for_action ("win.rename-selected");
		check (accels.length > 0 && accels[0] == "F2", "F2 renames");
		window.rename_selected ();
		yield wait (300);
		var popup = window.visible_dialog as NoteCreatePopup;
		check (popup != null, "F2 in the editor opens the rename of the open note");
		if (window.visible_dialog != null) window.visible_dialog.force_close ();
		yield wait (200);

		// Folders, dropped like the list does
		DirUtils.create_with_parents (folder_of ("Drag/Inner"), 0755);
		try { GLib.FileUtils.set_contents (folder_of ("Drag/Inner/moved.md"), "# Moved\n"); } catch (Error e) {}
		DirUtils.create_with_parents (folder_of ("Target"), 0755);
		model.reload_current_notebook ();
		yield wait (800);
		var inner = new NoteFolder (nb, "Drag/Inner");
		var v = Value (typeof (NoteFolder));
		v.set_object (inner);
		window.drop_into (v, "Target");
		yield wait (500);
		check (GLib.FileUtils.test (folder_of ("Target/Inner/moved.md"), FileTest.EXISTS)
			&& !GLib.FileUtils.test (folder_of ("Drag/Inner"), FileTest.EXISTS), "a folder dropped on a folder moves into it");
		var found = false;
		foreach (var n in nb.loaded_notes) if (n.rel_path == "Target/Inner/moved.md") found = true;
		check (found && nb.folders.contains ("Target/Inner"), "the notes list follows the moved folder");
		var back = new NoteFolder (nb, "Target/Inner");
		v.set_object (back);
		window.drop_into (v, "");
		yield wait (500);
		check (GLib.FileUtils.test (folder_of ("Inner/moved.md"), FileTest.EXISTS), "a folder dropped on the empty list goes to the root");
		var outer = new NoteFolder (nb, "Target");
		v.set_object (outer);
		window.drop_into (v, "Target");
		check (GLib.FileUtils.test (folder_of ("Target"), FileTest.IS_DIR), "a folder can't be dropped into itself");
		Note? moved = null;
		foreach (var n in nb.loaded_notes) if (n.rel_path == "Inner/moved.md") moved = n;
		if (moved != null) {
			var nv = Value (typeof (Note));
			nv.set_object (moved);
			window.drop_into (nv, "Target");
			yield wait (500);
			check (GLib.FileUtils.test (folder_of ("Target/moved.md"), FileTest.EXISTS), "a note dropped on a folder moves into it");
		}

		// Width of the notes list
		var before = window.leaflet_sidebar_width ();
		window.set_sidebar_width (before + 150);
		yield wait (400);
		var after = window.leaflet_sidebar_width ();
		check (after >= before + 140, @"the notes list can be made wider ($before → $after)");
		screenshot ("10-wide-sidebar");
		window.set_sidebar_width (before);
		yield wait (200);
	}

	private async void edit_mode_stays_tests () {
		var model = window.window_model;
		var nb = model.notebook;
		Note? docs = null;
		foreach (var n in nb.loaded_notes) if (n.rel_path == "Docs.md") docs = n;
		if (docs == null) return;
		new Settings (Config.APP_ID).set_boolean ("open-in-reading-mode", true);
		model.select_note (docs);
		yield wait (800);
		check (window.editor.reading, "the note opens formatted");
		window.toggle_reading ();
		check (!window.editor.reading, "switched to editing");
		var buffer = model.current_buffer;
		Gtk.TextIter end;
		buffer.get_end_iter (out end);
		buffer.place_cursor (end);
		for (int round = 0; round < 2; round++) {
			buffer.begin_user_action ();
			buffer.insert_at_cursor (@"\nTyping $round.", -1);
			buffer.end_user_action ();
			yield wait (3500);   // autosave runs
		}
		check (!model.is_unsaved, "the typing was saved");
		check (!window.editor.reading && window.editor.buffer == buffer,
			"after autosave the note is still being edited, in the same text");
		// The list showing the same note again keeps the mode too
		model.update_note (null);
		model.select_note (docs);
		yield wait (500);
		check (!window.editor.reading, "the same note shown again keeps editing");
		new Settings (Config.APP_ID).set_boolean ("open-in-reading-mode", false);
	}

	private async void autosave_tests () {
		var model = window.window_model;
		window.create_note_in_folder ("");
		yield wait (400);
		var note = model.note;
		check (note != null, "note for autosave");
		if (note == null) return;
		window.navigate_to_edit_view ();
		var buffer = model.current_buffer;
		buffer.begin_user_action ();
		buffer.insert_at_cursor ("# Autosave\n\nTyped text.\n", -1);
		buffer.end_user_action ();
		check (model.is_unsaved, "typing marks the note unsaved");
		yield wait (3200);
		string disk = "";
		try { GLib.FileUtils.get_contents (note.path, out disk); } catch (Error e) {}
		check (disk.contains ("Typed text.") && !model.is_unsaved, "the note is saved a moment after typing stops");
		check (window.editor.buffer == buffer && model.current_buffer == buffer,
			"autosave keeps the same text in the editor (cursor and undo stay)");

		// Changes made without "user action" (toolbar, code) are saved too
		buffer.insert_at_cursor ("Inserted by code.\n", -1);
		yield wait (3200);
		try { GLib.FileUtils.get_contents (note.path, out disk); } catch (Error e) {}
		check (disk.contains ("Inserted by code."), "any change of the text is saved");

		// Another program changes the open note: the editor shows the new
		// text, and typing after that is not lost.
		yield wait (1100);   // a different modification time
		try { GLib.FileUtils.set_contents (note.path, "# Autosave\n\nChanged by an agent.\n"); } catch (Error e) {}
		var shown = false;
		for (int i = 0; i < 40 && !shown; i++) {
			yield wait (100);
			shown = window.editor.buffer == model.current_buffer
				&& model.current_buffer.text.contains ("Changed by an agent.");
		}
		check (shown, "a note changed on disk shows the new text in the editor");
		var b2 = model.current_buffer;
		Gtk.TextIter end;
		b2.get_end_iter (out end);
		b2.place_cursor (end);
		b2.begin_user_action ();
		b2.insert_at_cursor ("Typed after the change.\n", -1);
		b2.end_user_action ();
		yield wait (3200);
		try { GLib.FileUtils.get_contents (note.path, out disk); } catch (Error e) {}
		check (disk.contains ("Changed by an agent.") && disk.contains ("Typed after the change."),
			"typing after an outside change is saved with it");

		// Leaving the window saves at once
		b2.insert_at_cursor ("Before leaving.\n", -1);
		window.save_current_note ();
		try { GLib.FileUtils.get_contents (note.path, out disk); } catch (Error e) {}
		check (disk.contains ("Before leaving."), "saving on demand writes at once");
	}

	private async void reading_tests () {
		var model = window.window_model;
		var nb = model.notebook_provider.find_notebook ("Selftest") as LocalNotebook;
		if (nb == null) return;
		model.select_notebook (nb);
		yield wait (300);
		var md = "# Documentation\n\nModules, one per **area**:\n\n| Module | What it documents |\n| --- | --- |\n"
			+ "| `kmp-architecture/` | The shared module |\n| [bridge](Beta/Bridge.md) | Legacy seams |\n\n"
			+ "## Where to start\n\n```mermaid\nflowchart LR\n  A --> B\n```\n\n<img src=x onerror=\"document.title='pwned'\">\n\n"
			+ "![Diagrama](assets/docs-diagrama-1.drawio.svg)\n";
		try {
			GLib.FileUtils.set_contents (folder_of ("Docs.md"), md);
			GLib.FileUtils.set_contents (folder_of ("Beta/Bridge.md"), "# Bridge\n");
			DirUtils.create_with_parents (folder_of ("assets"), 0755);
			GLib.FileUtils.set_contents (folder_of ("assets/docs-diagrama-1.drawio.svg"),
				"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"120\" height=\"40\"><rect width=\"120\" height=\"40\" fill=\"#3584e4\"/></svg>");
		} catch (Error e) {}
		model.reload_current_notebook ();
		yield wait (400);
		Note? docs = null;
		foreach (var n in nb.loaded_notes) if (n.rel_path == "Docs.md") docs = n;
		check (docs != null, "note for reading mode");
		if (docs == null) return;

		new Settings (Config.APP_ID).set_boolean ("open-in-reading-mode", true);
		var tables = -1;
		var handler = window.editor.reader_rendered.connect ((n) => tables = n);
		model.select_note (docs);
		for (int i = 0; i < 60 && tables < 0; i++) yield wait (100);
		check (window.editor.reading, "Markdown notes open formatted (reading mode)");
		check (tables == 1, @"the table is drawn as a table ($tables)");
		yield wait (1200);
		screenshot ("07-reading");
		window.editor.disconnect (handler);

		var web = find_reader (window.editor);
		check (web != null, "reading page exists");
		if (web != null) {
			var svgs = yield eval_in (web, "document.querySelectorAll('.mermaid-block svg').length");
			check (svgs == "1", @"Mermaid drawn in the page ($svgs)");
			var cells = yield eval_in (web, "Array.from(document.querySelectorAll('td code')).map(e => e.textContent).join(',')");
			check (cells == "kmp-architecture/", @"inline code inside cells ($cells)");
			var img = yield eval_in (web, "document.querySelector('img.drawing').naturalWidth");
			check (img == "120", @"drawings next to the note are shown (width $img)");
			var title = yield eval_in (web, "document.title");
			check (title != "pwned", "scripts written in a note don't run");
			var href = yield eval_in (web, "document.querySelector('td a').href");
			check (href == File.new_for_path (folder_of ("Beta/Bridge.md")).get_uri (), @"links resolve next to the note ($href)");
			// Clicking a link to another note opens it
			yield eval_in (web, "document.querySelector('td a').click(); 1");
			yield wait (500);
			check (model.note != null && model.note.rel_path == "Beta/Bridge.md", "a link to another note opens it");
			yield wait (500);
			var h1 = yield eval_in (web, "(document.querySelector('h1') || {}).textContent");
			check (window.editor.reading && h1 == "Bridge", @"the other note is drawn when moving between notes ($h1)");
			model.select_note (docs);
			yield wait (600);
			h1 = yield eval_in (web, "(document.querySelector('h1') || {}).textContent");
			check (h1 == "Documentation", @"and back again ($h1)");
		}

		// Toggle: editing and back
		model.select_note (docs);
		yield wait (500);
		window.toggle_reading ();
		check (!window.editor.reading, "Ctrl+R switches to editing");
		window.toggle_reading ();
		check (window.editor.reading, "and back to the formatted note");
		// Double-click on a block edits at its line
		if (web != null) {
			yield eval_in (web, "document.querySelector('[data-line] table').closest('[data-line]').dispatchEvent(new MouseEvent('dblclick', {bubbles: true})); 1");
			yield wait (400);
			Gtk.TextIter cur;
			model.current_buffer.get_iter_at_mark (out cur, model.current_buffer.get_insert ());
			check (!window.editor.reading && cur.get_line () == 4, @"double-click edits at that block (line $(cur.get_line ()))");
		}
		// In the editor, a table is a grid until the cursor enters it
		var view = window.editor.markdown;
		Gtk.TextIter top;
		model.current_buffer.get_start_iter (out top);
		model.current_buffer.place_cursor (top);
		yield wait (600);
		check (view.tables != null && view.tables.count == 1, @"editor shows the table as a grid ($(view.tables != null ? view.tables.count : -1))");
		screenshot ("08-table-grid");
		Gtk.TextIter in_table;
		model.current_buffer.get_iter_at_line (out in_table, 5);
		model.current_buffer.place_cursor (in_table);
		yield wait (500);
		check (view.tables.count == 0 && count_grids (view) == 0, @"the cursor in the table shows its text for editing (grids drawn: $(count_grids (view)))");
		screenshot ("09-table-text");
		model.current_buffer.place_cursor (top);
		yield wait (500);
		check (view.tables.count == 1, "leaving the table shows the grid again");
		check (model.current_buffer.get_all_text () == md, "the grid never changes the note's text");

		// Optional: real notes put in <test dir>/sample-notes, read one by one
		var sample = @"$dir/sample-notes";
		if (GLib.FileUtils.test (sample, FileTest.IS_DIR)) {
			var info = new NotebookInfo ("Sample Notes");
			info.custom_path = sample;
			window.try_create_notebook (info);
			yield wait (500);
			var snb = model.notebook;
			var drawn = 0, total = 0;
			if (snb != null) {
				var list = new Gee.ArrayList<Note> ();
				list.add_all (snb.loaded_notes);
				foreach (var n in list) {
					if (!n.is_markdown) continue;
					total++;
					model.select_note (n);
					var page = "";
					for (int i = 0; i < 30; i++) {
						yield wait (100);
						page = yield eval_in (web, "document.getElementById('doc').textContent.length + ':' + document.querySelectorAll('[data-line]').length");
						if (window.editor.reading && !page.has_prefix ("0:") && page != "") break;
					}
					var blocks = int.parse (page.split (":")[page.contains (":") ? 1 : 0]);
					print ("INFO: sample %s -> %s\n", n.rel_path, page);
					if (window.editor.reading && blocks > 0) drawn++;
					if (total == 1) {
						yield wait (1500);
						screenshot ("10-sample");
					}
				}
				window.try_delete_notebook (snb);
			}
			check (total > 0 && drawn == total, @"every sample note is drawn when moving between them ($drawn/$total)");
			model.select_notebook (nb);
			yield wait (300);
		}

		// New notes open for writing
		window.create_note_in_folder ("");
		yield wait (300);
		check (model.note != null && !window.editor.reading, "a new note opens for editing");
		new Settings (Config.APP_ID).set_boolean ("open-in-reading-mode", false);
	}

	private int count_grids (Gtk.Widget w) {
		int n = w.has_css_class ("md-table-grid") ? 1 : 0;
		for (var c = w.get_first_child (); c != null; c = c.get_next_sibling ()) n += count_grids (c);
		return n;
	}

	private WebKit.WebView? find_reader (Gtk.Widget w) {
		for (var c = w.get_first_child (); c != null; c = c.get_next_sibling ()) {
			if (c is WebKit.WebView && c.visible && c.get_parent () is Gtk.Overlay) return (WebKit.WebView) c;
			var r = find_reader (c);
			if (r != null) return r;
		}
		return null;
	}

	private async string eval_in (WebKit.WebView web, string js) {
		try {
			var v = yield web.evaluate_javascript (js, -1, null, null, null);
			return v.to_string ();
		} catch (Error e) {
			return "error: " + e.message;
		}
	}

	private async void linked_tests () {
		var model = window.window_model;
		var proj = @"$dir/project2";
		DirUtils.create_with_parents (proj + "/docs/api", 0755);
		DirUtils.create_with_parents (proj + "/node_modules/pkg", 0755);
		DirUtils.create_with_parents (proj + "/src", 0755);
		try {
			GLib.FileUtils.set_contents (proj + "/README.md", "# Project 2\n");
			GLib.FileUtils.set_contents (proj + "/notes.txt", "plain\n");
			GLib.FileUtils.set_contents (proj + "/docs/api/login.md", "# Login\n\nOriginal.\n");
			GLib.FileUtils.set_contents (proj + "/src/main.c", "int main(){}\n");
			GLib.FileUtils.set_contents (proj + "/node_modules/pkg/readme.md", "# pkg\n");
		} catch (Error e) {}
		var before = tree_snapshot (proj);

		var nb = model.notebook_provider.find_notebook ("Selftest") as LocalNotebook;
		check (nb != null, "Selftest notebook still there for the linked folder");
		if (nb == null) return;
		model.select_notebook (nb);
		yield wait (300);
		LinkedFolder? link = null;
		try {
			link = LinkedFolders.add (nb, proj);
		} catch (Error e) {
			check (false, "link a folder: " + e.message);
			return;
		}
		model.reload_current_notebook ();
		yield wait (400);
		check (link.name == "project2" && nb.folders.contains ("project2"), "linked folder shows in the notebook");
		check (!GLib.FileUtils.test (@"$dir/data/Selftest/project2", FileTest.EXISTS), "nothing copied into the notebook");

		var linked = new Gee.ArrayList<string> ();
		Note? login = null;
		foreach (var n in nb.loaded_notes) {
			if (n.link == null) continue;
			linked.add (n.rel_path);
			if (n.rel_path == "project2/docs/api/login.md") login = n;
		}
		linked.sort ();
		check (string.joinv (",", linked.to_array ()) == "project2/README.md,project2/docs/api/login.md,project2/notes.txt",
			"linked folder lists only .md/.txt, skipping node_modules (" + string.joinv (",", linked.to_array ()) + ")");
		check (login != null && login.path == proj + "/docs/api/login.md", "linked note reads the file in place");
		try {
			LinkedFolders.add (nb, proj);
			check (false, "linking the same folder twice is refused");
		} catch (Error e) {
			check (true, "linking the same folder twice is refused");
		}
		if (login == null) return;

		// Read-only until allowed
		model.select_note (login);
		yield wait (500);
		check (window.editor.link_locked, "linked note opens read-only");
		var bold = window.lookup_action ("format-bold") as SimpleAction;
		check (bold != null && !bold.enabled, "formatting is off for a read-only linked note");
		model.current_buffer.insert_at_cursor ("CHANGED ", -1);
		model.is_unsaved = true;
		window.save_current_note ();
		yield wait (200);
		check (tree_snapshot (proj) == before, "a read-only linked note is never written");
		window.editor.edit_diagram (0);
		window.try_move_note_to_folder (login, "");
		check (GLib.FileUtils.test (proj + "/docs/api/login.md", FileTest.EXISTS), "notes can't leave the linked folder");
		screenshot ("05-linked-readonly");

		// Changes made by other programs show up
		try {
			GLib.FileUtils.set_contents (proj + "/docs/new-from-editor.md", "# New\n");
		} catch (Error e) {}
		yield wait (1500);
		var seen = false;
		foreach (var n in nb.loaded_notes) if (n.rel_path == "project2/docs/new-from-editor.md") seen = true;
		check (seen, "file created in the linked folder by another program shows up");

		// Allowed: edits go to the file in place
		LinkedFolders.allow_edit (link.source);
		model.select_note (null);
		yield wait (100);
		foreach (var n in nb.loaded_notes) if (n.rel_path == "project2/docs/api/login.md") login = n;
		model.select_note (login);
		yield wait (500);
		check (!window.editor.link_locked && bold.enabled, "after \"Allow Editing\" the note can be edited");
		Gtk.TextIter end;
		model.current_buffer.get_end_iter (out end);
		model.current_buffer.insert (ref end, "Edited in Dev Notes.\n", -1);
		model.is_unsaved = true;
		window.save_current_note ();
		yield wait (200);
		string text = "";
		try { GLib.FileUtils.get_contents (proj + "/docs/api/login.md", out text); } catch (Error e) {}
		check (text.has_suffix ("Edited in Dev Notes.\n"), "allowed edit is saved to the linked file");
		screenshot ("06-linked-editable");

		// More than one link in the same notebook, through the app's dialogs
		var proj3 = @"$dir/project3";
		var proj4 = @"$dir/data";   // holds the notebook itself
		DirUtils.create_with_parents (proj3 + "/sub", 0755);
		try { GLib.FileUtils.set_contents (proj3 + "/sub/three.md", "# Three\n"); } catch (Error e) {}
		foreach (var src in new string[] { proj3, proj4 }) {
			window.link_folder_from_ui (nb, src);
			yield wait (200);
			var dialog = window.visible_dialog as Adw.AlertDialog;
			check (dialog != null, "the name dialog opens for " + Path.get_basename (src));
			if (dialog != null) {
				dialog.response ("ok");
				dialog.force_close ();
			}
			yield wait (400);
		}
		var names = new Gee.ArrayList<string> ();
		foreach (var l in LinkedFolders.for_notebook (nb.name)) names.add (l.name);
		check (names.size == 3 && names.contains ("project3") && names.contains ("data"),
			"several folders linked in one notebook (" + string.joinv (",", names.to_array ()) + ")");
		var three = false, own_twice = false;
		foreach (var n in nb.loaded_notes) {
			if (n.rel_path == "project3/sub/three.md") three = true;
			if (n.rel_path.has_prefix ("data/Selftest/")) own_twice = true;
		}
		check (three && nb.folders.contains ("data"), "every linked folder shows its notes");
		check (!own_twice, "a linked folder that holds the notebook doesn't list the notebook again");
		try {
			LinkedFolders.remove (nb.name, "project3");
			LinkedFolders.remove (nb.name, "data");
		} catch (Error e) {}
		model.reload_current_notebook ();
		yield wait (300);

		// Nickname: only the name in the notebook changes
		model.select_note (null);
		try {
			link = LinkedFolders.rename (nb, link.name, "Project docs");
		} catch (Error e) {
			check (false, "rename link: " + e.message);
		}
		model.reload_current_notebook ();
		yield wait (300);
		var renamed_ok = false;
		foreach (var n in nb.loaded_notes) if (n.rel_path == "Project docs/docs/api/login.md" && n.path == proj + "/docs/api/login.md") renamed_ok = true;
		check (renamed_ok && nb.folders.contains ("Project docs") && !nb.folders.contains ("project2")
			&& GLib.FileUtils.test (proj, FileTest.IS_DIR), "linked folder renamed in the notebook; the folder on disk keeps its name");
		try {
			LinkedFolders.rename (nb, link.name, "Alpha");
			check (false, "a nickname can't take an existing folder's name");
		} catch (Error e) {
			check (true, "a nickname can't take an existing folder's name");
		}

		// Unlink: the folder leaves the notebook, its files stay
		model.select_note (null);
		try {
			LinkedFolders.remove (link.notebook, link.name);
		} catch (Error e) {}
		model.reload_current_notebook ();
		yield wait (300);
		check (!nb.folders.contains ("Project docs"), "unlinked folder leaves the notebook");
		check (GLib.FileUtils.test (proj + "/README.md", FileTest.EXISTS) && GLib.FileUtils.test (proj + "/src/main.c", FileTest.EXISTS),
			"unlinking keeps the folder's files");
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

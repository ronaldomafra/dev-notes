
public class Folio.WindowModel : Object {

	public signal void state_changed (State state, NoteContainer? container, bool is_clicked = false);
	public signal void note_changed (Note? note);
	public signal void present_dialog (Adw.Dialog dialog);
	public signal void navigate_to_notes ();
	// The open note's text was loaded again from disk (changed by another
	// program): the editor must show the new buffer.
	public signal void buffer_replaced ();

	public Provider notebook_provider;

	public NoteContainer? note_container { get; private set; default = null; }
	public Note? note { get; private set; default = null; }

	public Notebook? notebook { get { return (note_container is Notebook) ? note_container as Notebook : null; } }

	public State state { get; private set; }

	public GtkMarkdown.Buffer? current_buffer { get; private set; }

	private uint autosave_source = 0;

	// Every buffer of an open note goes through here: any change marks the
	// note unsaved and saves it shortly after the typing stops.
	private void set_buffer (GtkMarkdown.Buffer? buffer) {
		if (current_buffer != null) current_buffer.changed.disconnect (on_buffer_changed);
		current_buffer = buffer;
		if (buffer != null) buffer.changed.connect (on_buffer_changed);
	}

	private void on_buffer_changed () {
		is_unsaved = true;
		schedule_autosave ();
	}

	public void schedule_autosave () {
		if (autosave_source != 0) Source.remove (autosave_source);
		autosave_source = 0;
		var settings = new Settings (Config.APP_ID);
		if (!settings.get_boolean ("enable-autosave")) return;
		var delay = settings.get_int ("autosave-interval").clamp (1, 60);
		autosave_source = Timeout.add_seconds (delay, () => {
			autosave_source = 0;
			if (is_unsaved) save_note ();
			return Source.REMOVE;
		});
	}

	public bool is_unsaved { get; set; }

	public enum State {
		NOTEBOOK,
		NO_NOTEBOOK,
		ALL,
		TRASH
	}

	public Gtk.SingleSelection? notes_model { get; private set; default = null; }

	// Folder (relative to the notebook) where new notes/folders are created:
	// the folder of the selected row.
	public string current_folder { get; set; default = ""; }

	// True when the notes list shows the notebook as a tree of folders (a
	// notebook is open and there's no search); false for flat lists.
	public bool tree_mode { get; private set; default = false; }

	// Set while the notes model is rebuilt in place, so the view can keep its
	// scroll position.
	public bool keep_scroll = false;

	private Gee.HashSet<string> expanded_folders = new Gee.HashSet<string> ();
	private bool selecting_quietly = false;
	private Gee.ArrayList<FileMonitor> dir_monitors = new Gee.ArrayList<FileMonitor> ();
	private uint reload_source = 0;
	public Gtk.SingleSelection notebooks_model { get; private set; }

	public FuzzyStringSorter search_sorter { get; default = new FuzzyStringSorter (
			new Gtk.PropertyExpression (typeof (Note), null, "name")); }

	private SimpleNoteContainer all_notes;
	private Window window;
	private string search_for_notebook;
	private string search_for_note;

	construct {
		{
			var settings = new Settings (Config.APP_ID);
			var path = settings.get_string ("notes-dir");
			var notes_dir = path.has_prefix ("~/") ? Environment.get_home_dir () + path[1:] : path;

			notebook_provider = new Provider (Strings.TRASH);
			try {
				notebook_provider.set_directory (notes_dir);
				notebook_provider.load ();
			} catch (Error e) {}
		}

		all_notes = new SimpleNoteContainer (Strings.ALL_NOTES, notebook_provider.get_all_notes);
		update_notebooks ();
		watch_linked_folders ();

		{
			var settings = new Settings (@"$(Config.APP_ID).WindowState");
			var note_path = settings.get_string ("note");
			var note = try_get_note_from_path (note_path);
			if (note != null)
				open_note_in_notebook (note);
		}
	}

	// After a save: the list shows the new time (and re-sorts when sorted
	// by time). It never re-selects the note: that reopened it, and the
	// editor jumped to the formatted view while the user was typing.
	private void _update_note_list_item_timestamp (Window? window = null) {
		if (window != null) this.window = window;
		if (this.window != null) this.window.on_note_saved ();
	}

	public void set_window (Window window) {
		this.window = window;
	}

	public void save_note ( Window? window = null) {
		if (window != null) {
			this.window = window;
		}

		// A note of a linked folder is only written once the user allowed it.
		if (note != null && note.link != null && !note.link.editable) {
			is_unsaved = false;
			return;
		}

		if (note != null && is_unsaved) {
			// Autosave runs often: one question about a changed file at a time.
			if (conflict_open) return;
			bool result = note.validate_save ();

			if (!result) {
				conflict_open = true;
				var confirm = new Adw.AlertDialog (
					Strings.FILE_CHANGED_ON_DISK,
					Strings.FILE_CHANGED_DIALOG_TRIPLE);
				confirm.add_responses (
					"reload", Strings.FILE_CHANGED_RELOAD,
					"overwrite", Strings.FILE_CHANGED_OVERWRITE,
					"cancel", Strings.FILE_CHANGED_CANCEL);
				confirm.set_default_response ("reload");
				confirm.set_close_response ("cancel");
				confirm.response.connect (on_confirm_response_changed);
				present_dialog (confirm);
			} else {
				note.save (current_buffer.get_all_text ());
				is_unsaved = false;
				_update_note_list_item_timestamp (this.window);
			}
		}
	}

	private bool conflict_open = false;

	private void on_confirm_response_changed (string response) {
		conflict_open = false;
		switch (response) {
			case "reload":
				set_buffer (new GtkMarkdown.Buffer (note.load_text ()));
				buffer_replaced ();
				note.update_note_time ();
				is_unsaved = false;
				_update_note_list_item_timestamp (this.window);
				break;
			case "overwrite":
				note.save (current_buffer.get_all_text ());
				is_unsaved = false;
				_update_note_list_item_timestamp (this.window);
				break;
			default:
				break;
		}
	}

	public void select_note_at (uint i) requires (notes_model != null) {
		if (i == -1) notes_model.unselect_item (notes_model.selected);
		else {
			notes_model.select_item (i, true);
			navigate_to_notes ();
		}
	}

	public void select_notebook_at (uint i) requires (notebooks_model != null) {
		if (i == -1) notebooks_model.unselect_item (notebooks_model.selected);
		else notebooks_model.select_item (i, true);
	}

	public void select_notebook (Notebook? notebook_to_select) requires (notebooks_model != null) {
		if (notebook_to_select == null) {
			select_notebook_at (-1);
			return;
		}

		this.search_for_notebook = notebook_to_select.name;

		var n = notebook_provider.notebooks
			.first_match (match_notebook_name);
		int i = notebook_provider.notebooks.index_of (n);
		select_notebook_at (i);
	}

	private bool match_notebook_name (Notebook it) {
		return it.name == this.search_for_notebook;
	}

	public void select_note (Note? note_to_select) {
		if (notes_model == null) return;
		if (note_to_select == null) {
			select_note_at (-1);
			return;
		}
		var i = find_position (note_to_select);
		if (i >= 0) select_note_at (i);
		navigate_to_notes ();
	}

	// The Note or NoteFolder at position `i` of the notes list.
	public Object? item_at (uint i) {
		if (notes_model == null) return null;
		var obj = notes_model.get_item (i);
		var row = obj as Gtk.TreeListRow;
		return row != null ? row.item : obj;
	}

	// Position of `n` in the notes list (expanding its folders if needed).
	public int find_position (Note n) {
		if (notes_model == null) return -1;
		if (tree_mode) expand_folder (n.folder);
		var count = notes_model.get_n_items ();
		for (uint i = 0; i < count; i++) {
			if (item_at (i) == n) return (int) i;
		}
		return -1;
	}

	public int find_folder_position (string folder) {
		if (notes_model == null || !tree_mode) return -1;
		var count = notes_model.get_n_items ();
		for (uint i = 0; i < count; i++) {
			var f = item_at (i) as NoteFolder;
			if (f != null && f.rel_path == folder) return (int) i;
		}
		return -1;
	}

	// Expands `folder` and all its parents in the tree.
	public void expand_folder (string folder) {
		if (folder == "" || notes_model == null || !tree_mode) return;
		var parts = folder.split ("/");
		var acc = "";
		foreach (var part in parts) {
			acc = acc == "" ? part : @"$acc/$part";
			expanded_folders.add (acc);
			var i = find_folder_position (acc);
			if (i < 0) return;
			var row = notes_model.get_item (i) as Gtk.TreeListRow;
			if (row != null && !row.expanded) row.expanded = true;
		}
	}

	// The first note at or below position `pos`, or else above it.
	public Note? note_near (int pos) {
		if (notes_model == null) return null;
		var count = (int) notes_model.get_n_items ();
		for (int i = int.max (pos, 0); i < count; i++) {
			var n = item_at (i) as Note;
			if (n != null) return n;
		}
		for (int i = int.min (pos, count) - 1; i >= 0; i--) {
			var n = item_at (i) as Note;
			if (n != null) return n;
		}
		return null;
	}

	// Makes the notebook root the target for new notes/folders (clicking the
	// empty part of the list). The open note stays open.
	public void select_root () {
		if (notes_model == null) return;
		current_folder = "";
		var i = notes_model.selected;
		if (i == Gtk.INVALID_LIST_POSITION) return;
		if (item_at (i) is NoteFolder) {
			selecting_quietly = true;
			notes_model.unselect_item (i);
			selecting_quietly = false;
		}
	}

	public void set_folder_expanded (string folder, bool expanded) {
		if (expanded) expanded_folders.add (folder);
		else expanded_folders.remove (folder);
	}

	public void update_selected_note () requires (notes_model != null) {
		select_note_at (notes_model.selected);
		if (notes_model.selected != -1)
			notes_model.selection_changed (notes_model.selected, 1);
	}
	public void update_selected_notebook () requires (notebooks_model != null) {
		select_notebook_at (notebooks_model.selected);
		if (notebooks_model.selected != -1)
			notebooks_model.selection_changed (notebooks_model.selected, 1);
	}

	public void set_notebook (Notebook? notebook) {
		update_state (notebook == null ? State.NO_NOTEBOOK : State.NOTEBOOK, notebook); }

	public void set_trash (Trash trash) { update_state (State.TRASH, trash); }

	public void set_all () { update_state (State.ALL, all_notes); }

	private void update_state (State state, NoteContainer? container = null) {
		var is_different = this.note_container != container;
		var last_container = this.note_container;

		if (is_different) {
			update_note (null);
			expanded_folders.clear ();
			current_folder = "";
		} else {
			collect_expanded ();
		}

		this.note_container = container;
		this.state = state;

		if (container != null) {
			container.load ();
			notes_model = create_notes_model ();
			apply_expanded ();
		} else {
			notes_model = null;
			tree_mode = false;
		}

		watch_notebook (state == State.NOTEBOOK ? notebook : null);

		state_changed (state, note_container);

		if (notes_model != null)
			update_selected_note ();

		if (last_container != null && last_container != container && state != State.ALL)
			last_container.unload ();
	}

	/*
	 * Notes list model: a tree of folders + notes for a notebook, or a flat
	 * (searchable) list for search, "All Notes" and the trash.
	 */

	private Gtk.SingleSelection create_notes_model () {
		ListModel model;
		var nb = notebook;
		var query = search_sorter.target;
		tree_mode = state == State.NOTEBOOK && nb != null && (query == null || query == "");
		if (tree_mode) {
			model = new Gtk.TreeListModel (build_folder_children (nb, ""), false, false, create_child_model);
		} else {
			model = new Gtk.SortListModel (note_container, search_sorter);
		}
		var selection = new Gtk.SingleSelection (model);
		selection.can_unselect = true;
		selection.autoselect = false;
		selection.selection_changed.connect (on_model_selection_changed);
		return selection;
	}

	private ListModel? create_child_model (Object item) {
		var folder = item as NoteFolder;
		if (folder == null) return null;
		return build_folder_children (folder.notebook, folder.rel_path);
	}

	private ListStore build_folder_children (Notebook nb, string folder) {
		var store = new ListStore (typeof (Object));
		foreach (var f in nb.folders) {
			var slash = f.last_index_of_char ('/');
			var parent = slash == -1 ? "" : f.substring (0, slash);
			if (parent == folder) store.append (new NoteFolder (nb, f));
		}
		nb.load ();
		foreach (var n in nb.loaded_notes) {
			if (n.folder == folder) store.append (n);
		}
		return store;
	}

	private void collect_expanded () {
		if (notes_model == null || !tree_mode) return;
		var count = notes_model.get_n_items ();
		for (uint i = 0; i < count; i++) {
			var row = notes_model.get_item (i) as Gtk.TreeListRow;
			if (row == null) continue;
			var f = row.item as NoteFolder;
			if (f == null) continue;
			if (row.expanded) expanded_folders.add (f.rel_path);
			else expanded_folders.remove (f.rel_path);
		}
	}

	private void apply_expanded () {
		if (notes_model == null || !tree_mode) return;
		for (uint i = 0; i < notes_model.get_n_items (); i++) {
			var row = notes_model.get_item (i) as Gtk.TreeListRow;
			if (row == null) continue;
			var f = row.item as NoteFolder;
			if (f != null && expanded_folders.contains (f.rel_path)) row.expanded = true;
		}
	}

	// Rebuilds the notes list (after notes/folders change), keeping expanded
	// folders, scroll position and the selected note.
	public void refresh_notes_view () {
		if (note_container == null) return;
		collect_expanded ();
		keep_scroll = true;
		selecting_quietly = true;
		notes_model = create_notes_model ();
		apply_expanded ();
		if (note != null) {
			var i = find_position (note);
			if (i >= 0) notes_model.select_item (i, true);
		}
		selecting_quietly = false;
		keep_scroll = false;
	}

	private void on_model_selection_changed () {
		if (selecting_quietly) return;
		var i = notes_model.selected;
		if (i == Gtk.INVALID_LIST_POSITION) {
			update_note (null);
			return;
		}
		var item = item_at (i);
		if (item is NoteFolder) {
			// Selecting a folder keeps the open note. The target folder for
			// new items only changes on an explicit click (FolderRow), not
			// when the list selects a row by itself.
			return;
		}
		var n = item as Note;
		if (n != null) {
			current_folder = n.folder;
			update_note (n);
		} else {
			update_note (null);
		}
	}

	/*
	 * Watching the open notebook's folders, so files created, deleted or
	 * renamed by other programs show up.
	 */

	// Folders linked or unlinked elsewhere (e.g. by an agent through the MCP
	// server) show up without reopening the notebook.
	private FileMonitor? links_monitor = null;

	private void watch_linked_folders () {
		try {
			links_monitor = File.new_for_path (LinkedFolders.registry_path ()).monitor_file (FileMonitorFlags.WATCH_MOVES, null);
			links_monitor.changed.connect ((file, other, event) => {
				if (event != FileMonitorEvent.CHANGES_DONE_HINT && event != FileMonitorEvent.CREATED
					&& event != FileMonitorEvent.DELETED && event != FileMonitorEvent.MOVED_IN
					&& event != FileMonitorEvent.RENAMED) return;
				if (reload_source != 0) Source.remove (reload_source);
				reload_source = Timeout.add (400, on_reload_timeout);
			});
		} catch (Error e) {}
	}

	private void watch_notebook (Notebook? nb) {
		foreach (var m in dir_monitors) m.cancel ();
		dir_monitors.clear ();
		var lnb = nb as LocalNotebook;
		if (lnb == null || !lnb.available) return;
		add_dir_monitor (lnb.path);
		// folder_path: folders of linked folders are watched where they are.
		foreach (var f in lnb.folders) add_dir_monitor (lnb.folder_path (f));
	}

	private void add_dir_monitor (string dir_path) {
		try {
			var m = File.new_for_path (dir_path).monitor_directory (FileMonitorFlags.WATCH_MOVES, null);
			m.changed.connect (on_dir_changed);
			dir_monitors.add (m);
		} catch (Error e) {}
	}

	private void on_dir_changed (FileMonitor monitor, File file, File? other, FileMonitorEvent event) {
		switch (event) {
			case FileMonitorEvent.CREATED:
			case FileMonitorEvent.DELETED:
			case FileMonitorEvent.MOVED_IN:
			case FileMonitorEvent.MOVED_OUT:
			case FileMonitorEvent.RENAMED:
				break;
			default:
				return;
		}
		// Saving goes through a hidden temporary file that is renamed over
		// the note: that's not a change of the notebook's contents.
		var name = file.get_basename () ?? "";
		if (name.has_prefix (".")) return;
		if (reload_source != 0) Source.remove (reload_source);
		reload_source = Timeout.add (400, on_reload_timeout);
	}

	private bool on_reload_timeout () {
		reload_source = 0;
		reload_current_notebook ();
		return Source.REMOVE;
	}

	public void reload_current_notebook () {
		if (state != State.NOTEBOOK) return;
		var nb = notebook as LocalNotebook;
		if (nb == null) return;
		if (nb.reload ()) {
			watch_notebook (nb);
			refresh_notes_view ();
		}
	}

	private FileMonitor _monitor = null;

	private void _monitor_note (Note note, Window? window) {
		if (window != null) {
			this.window = window;
		}

		File file = File.new_for_path (note.path);

		if (_monitor != null) {
			_monitor.cancel();
		}

		// Setup a monitor to watch for changes on disk.
		if (file != null) {
			try {
				_monitor = file.monitor_file (FileMonitorFlags.WATCH_HARD_LINKS);
				_monitor.changed.connect (on_monitor_changed);
			} catch (Error e) {}
		}
	}

	private void on_monitor_changed (FileMonitor monitor, File file, File? other, FileMonitorEvent event) {
		// Late events of a note that is no longer open (closed for the
		// overview, or another note opened) are ignored.
		if (note == null || file.get_path () != note.path) return;
		switch (event) {
			case FileMonitorEvent.CHANGES_DONE_HINT:
				FileInfo file_info;
				DateTime file_time;
				try {
					file_info = file.query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
					file_time = file_info.get_modification_date_time ();
				} catch (Error e) {
					file_time = new DateTime.now ();
				}

				if (!note.time_modified.equal (file_time)) {
					if (is_unsaved) {
						is_unsaved = false;
						var confirm = new Adw.AlertDialog (
							Strings.FILE_CHANGED_ON_DISK,
							Strings.FILE_CHANGED_DIALOG_DOUBLE);
						confirm.add_responses (
							"reload", Strings.FILE_CHANGED_RELOAD,
							"overwrite", Strings.FILE_CHANGED_OVERWRITE);
						confirm.close_response = "overwrite";
						confirm.default_response = "overwrite";
						confirm.response.connect (on_confirm_response);
						present_dialog (confirm);
					} else {
						set_buffer (new GtkMarkdown.Buffer (note.load_text ()));
						buffer_replaced ();
						note.update_note_time ();
						_update_note_list_item_timestamp (this.window);
					}
				}

				break;
			case FileMonitorEvent.CREATED:
			case FileMonitorEvent.ATTRIBUTE_CHANGED:
			case FileMonitorEvent.PRE_UNMOUNT:
			case FileMonitorEvent.UNMOUNTED:
			case FileMonitorEvent.MOVED:
			case FileMonitorEvent.RENAMED:
			case FileMonitorEvent.CHANGED:
			case FileMonitorEvent.DELETED:
			case FileMonitorEvent.MOVED_IN:
			case FileMonitorEvent.MOVED_OUT:
			default:
				break;
		}
	}

	private void on_confirm_response (string response) {
		switch (response) {
			case "reload":
				set_buffer (new GtkMarkdown.Buffer (note.load_text ()));
				buffer_replaced ();
				is_unsaved = false;
				note.update_note_time ();
				_update_note_list_item_timestamp (this.window);
				break;
			default:
				note.save (current_buffer.get_all_text ());
				note.update_note_time ();
				_update_note_list_item_timestamp (this.window);
				break;
		}
	}

	public GtkMarkdown.Buffer? update_note (Note? note, Window? window = null) {
		if (window != null) {
			this.window = window;
		}

		if (this.note == note) return current_buffer;
		save_note (window);
		this.note = note;
		is_unsaved = false;
		if (note != null) {
			set_buffer (new GtkMarkdown.Buffer (note.load_text ()));
			_monitor_note (note, window);
			var settings = new Settings (@"$(Config.APP_ID).WindowState");
			settings.set_string ("note", note.id);
		} else {
			set_buffer (null);
			if (_monitor != null) {
				_monitor.cancel ();
				_monitor = null;
			}
		}

		note_changed (note);

		return current_buffer;
	}

	public void open_note_in_notebook (Note note)
		requires (notebooks_model != null)
		requires (note.notebook != null) {
		select_notebook (note.notebook);
		select_note (note);
	}

	public Notebook create_notebook (NotebookInfo info) throws ProviderError requires (notebooks_model != null) {
		var notebook = notebook_provider.new_notebook (info);
		select_notebook (notebook);
		update_selected_notebook ();
		return notebook;
	}

	public Note create_note (string name) throws ProviderError requires (notes_model != null) {
		var n = notebook.new_note (name, "md", target_folder ());
		refresh_notes_view ();
		var i = find_position (n);
		if (i >= 0) select_note_at (i);
		update_note (n);
		return n;
	}

	// Folder where new notes go: the current one, if it still exists.
	public string target_folder () {
		var nb = notebook;
		if (nb == null || current_folder == "") return "";
		return nb.folders.contains (current_folder) ? current_folder : "";
	}

	/*
	 * Folders
	 */

	public string create_folder (string parent, string name) throws ProviderError {
		var nb = notebook as LocalNotebook;
		if (nb == null) throw new ProviderError.COULDNT_CREATE_FILE ("No notebook");
		var folder = nb.new_folder (parent, name);
		watch_notebook (nb);
		refresh_notes_view ();
		// Show the new folder, but don't make it the target of the next
		// note/folder: that stays where the user put it.
		expand_folder (parent);
		return folder;
	}

	public string rename_folder (string folder, string new_name) throws ProviderError {
		var nb = notebook as LocalNotebook;
		if (nb == null) throw new ProviderError.COULDNT_CREATE_FILE ("No notebook");
		collect_expanded ();
		var renamed = nb.rename_folder (folder, new_name);
		return after_folder_moved (nb, folder, renamed);
	}

	// Moves a folder into `parent` ("" = root) of the open notebook.
	public string move_folder (string folder, string parent) throws ProviderError {
		var nb = notebook as LocalNotebook;
		if (nb == null) throw new ProviderError.COULDNT_MOVE ("No notebook");
		collect_expanded ();
		var moved = nb.move_folder (folder, parent);
		if (moved == folder) return folder;
		if (parent != "") expanded_folders.add (parent);
		return after_folder_moved (nb, folder, moved);
	}

	private string after_folder_moved (LocalNotebook nb, string folder, string renamed) {
		// Keep the moved folders expanded.
		var updated = new Gee.HashSet<string> ();
		foreach (var f in expanded_folders) {
			if (f == folder) updated.add (renamed);
			else if (f.has_prefix (folder + "/")) updated.add (renamed + f.substring (folder.length));
			else updated.add (f);
		}
		expanded_folders = updated;
		if (current_folder == folder || current_folder.has_prefix (folder + "/"))
			current_folder = renamed + current_folder.substring (folder.length);
		if (note != null && note.notebook == nb) _monitor_note (note, null);
		watch_notebook (nb);
		// Don't let collect_expanded () (in refresh) read the old rows.
		tree_mode = false;
		refresh_notes_view ();
		return renamed;
	}

	public void delete_folder (string folder) throws ProviderError {
		var nb = notebook as LocalNotebook;
		if (nb == null) throw new ProviderError.COULDNT_DELETE ("No notebook");
		if (note != null && note.notebook == nb && (note.folder == folder || note.folder.has_prefix (folder + "/"))) {
			update_note (null);
		}
		nb.delete_folder (folder);
		if (current_folder == folder || current_folder.has_prefix (folder + "/")) current_folder = "";
		watch_notebook (nb);
		refresh_notes_view ();
	}

	public void move_note_to_folder (Note n, string folder) throws ProviderError {
		var nb = n.notebook as LocalNotebook;
		if (nb == null) throw new ProviderError.COULDNT_MOVE ("No notebook");
		nb.move_note_to_folder (n, folder);
		if (n == note) _monitor_note (n, null);
		if (state == State.NOTEBOOK) {
			watch_notebook (nb);
			refresh_notes_view ();
		}
	}

	public void change_notebook (Notebook notebook, NotebookInfo info) throws ProviderError {
		notebook_provider.change_notebook (notebook, info);
		if (note_container == notebook) {
			set_notebook (notebook);
		}
		update_notebooks ();
	}

	public void change_note (Note note, string name, string extension = note.extension, bool do_update = true)
		throws ProviderError requires (note.notebook != null) {
		note.notebook.change_note (note, name, extension);
		if (do_update) {
			update_note (note);
		}
	}

	public void delete_notebook (Notebook notebook) throws ProviderError {
		set_notebook (null);
		notebook_provider.delete_notebook (notebook);
		update_selected_notebook ();
	}

	public void restore_note (Note note) throws ProviderError {
		notebook_provider.trash.restore_note (note);
	}

	public bool move_note (Note note, Notebook dest_notebook)
		requires (notebooks_model != null)
		requires (note.notebook != null) {
		var l = note.notebook.loaded_notes;
		if (l != null) {
			var i = l.index_of (note);
			l.remove_at (i);
			note.notebook.items_changed (i, 1, 0);
		}
		set_notebook (null);
		update_note (null);
		var file = File.new_for_path (note.path);
		var dest_path = @"$(dest_notebook.path)/$(note.file_name)";
		var dest = File.new_for_path (dest_path);
		if (dest.query_exists ()) {
			return false;
		}
		try {
			file.move (dest, FileCopyFlags.NONE);
		} catch (Error e) {
			return false;
		}
		select_notebook (dest_notebook);
		return true;
	}

	public void empty_trash () {
		try {
			notebook_provider.trash.delete_all ();
		} catch (Error e) {}
	}

	public Note? try_get_note_from_path (string path) {
		if (path.length == 0)
			return null;
		// "<notebook>/<folder…>/<note name>"
		var slash = path.index_of_char ('/');
		if (slash <= 0)
			return null;
		var notebook = notebook_provider.find_notebook (path.substring (0, slash));
		if (notebook == null)
			return null;
		notebook.load ();
		var rel = path.substring (slash + 1);
		foreach (var n in notebook.loaded_notes) {
			if (n.rel_id == rel) return n;
		}
		return null;
	}

	public string generate_new_note_name (int i = 0, string? full_name = null) requires (notebook != null) {
		var name = "";
		var folder = target_folder ();
		if (full_name != null && full_name != "") {
			name = i == 0 ? full_name : @"$full_name $i";
		} else {
			name = i == 0 ? Strings.NEW_NOTE_NAME : Strings.NEW_NOTE_NAME_X.printf (i);
		}
		foreach (var n in notebook.loaded_notes) {
			if (n.folder == folder && n.name == name)
				return generate_new_note_name (++i, full_name);
		}
		return name;
	}

	public void search (string? query) {
		search_sorter.target = query ?? "";
		var want_tree = state == State.NOTEBOOK && notebook != null && (query == null || query == "");
		if (want_tree != tree_mode && note_container != null) {
			if (!want_tree) collect_expanded ();
			tree_mode = false;
			refresh_notes_view ();
		}
	}

	public void update_notebooks () {
		var model = new Gtk.SingleSelection (notebook_provider);
		model.can_unselect = true;
		model.autoselect = false;
		model.selection_changed.connect (on_notebook_model_selection_changed);
		notebooks_model = model;
		update_selected_notebook ();
	}

	private void on_notebook_model_selection_changed () {
		var i = notebooks_model.selected;
		var notebooks = notebook_provider.notebooks;
		if (i < notebooks.size && i != Gtk.INVALID_LIST_POSITION) {
			set_notebook (notebooks[(int) i]);
		}
	}
}

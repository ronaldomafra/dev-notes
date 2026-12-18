using Gee;
using NaturalCollate;

public class Folio.LocalNotebook : Object, ListModel, NoteContainer, Notebook {

	// Maximum folder depth scanned inside a notebook.
	private const int MAX_DEPTH = 12;

	public string name { get { return info.name; } }

	public string path {
		owned get {
			if (info.custom_path != null) return info.custom_path;
			return @"$(provider.notes_dir)/$name";
		}
	}

	public NotebookInfo info {
		get { return _info; }
	}

	public Gee.List<Note>? loaded_notes {
		get { return _loaded_notes; }
	}

	public Gee.List<string> folders {
		owned get {
			load ();
			return _folders;
		}
	}

	// False when the notebook folder doesn't exist (e.g. an external folder
	// that was moved or deleted).
	public bool available {
		get { return File.new_for_path (path).query_file_type (0) == FileType.DIRECTORY; }
	}

	ArrayList<Note>? _loaded_notes = null;
	Gee.List<LinkedFolder> _links = new ArrayList<LinkedFolder> ();

	// Linked folders shown in this notebook (see linked_folders.vala).
	public Gee.List<LinkedFolder> links {
		get { return _links; }
	}

	// The link that `folder` (relative to the notebook) belongs to, if any.
	public LinkedFolder? link_for (string folder) {
		foreach (var l in _links) {
			if (l.contains (folder)) return l;
		}
		return null;
	}
	ArrayList<string> _folders = new ArrayList<string> ();

	NotebookInfo _info;
	Provider provider;

	private bool disable_hidden_trash;
	private int note_sort_order;

	construct {
		var settings = new Settings (Config.APP_ID);
		disable_hidden_trash = settings.get_boolean ("disable-hidden-trash");
		note_sort_order = settings.get_int ("note-sort-order");
	}

	public LocalNotebook (Provider provider, NotebookInfo info) {
		this.provider = provider;
		this._info = info;
	}

	/*
	 * Loading
	 */

	public void load () {
		if (_loaded_notes != null) return;
		var notes = new ArrayList<Note> ();
		var folders = new ArrayList<string> ();
		scan (notes, folders);
		_loaded_notes = notes;
		_folders = folders;
		sort_notes (note_sort_order);
	}

	// Re-reads the notebook folder, keeping the Note objects of the files that
	// are still there (so open notes stay valid). Returns true if anything
	// (notes or folders) changed.
	public bool reload () {
		if (_loaded_notes == null) {
			load ();
			return true;
		}
		var notes = new ArrayList<Note> ();
		var folders = new ArrayList<string> ();
		scan (notes, folders);

		var existing = new HashMap<string, Note> ();
		foreach (var n in _loaded_notes) existing[n.rel_path] = n;

		var changed = notes.size != _loaded_notes.size || !folders.contains_all (_folders) || !_folders.contains_all (folders);
		var merged = new ArrayList<Note> ();
		foreach (var n in notes) {
			var old = existing[n.rel_path];
			if (old != null) {
				old.set_time_modified (n.time_modified);
				old.set_link (n.link);
				merged.add (old);
			} else {
				changed = true;
				merged.add (n);
			}
		}
		if (!changed) return false;

		var old_size = _loaded_notes.size;
		_loaded_notes = merged;
		_folders = folders;
		sort_notes (note_sort_order);
		items_changed (0, old_size, _loaded_notes.size);
		return true;
	}

	private void scan (ArrayList<Note> notes, ArrayList<string> folders) {
		var dir = File.new_for_path (path);
		if (dir.query_file_type (0) != FileType.DIRECTORY) {
			if (info.is_external)
				warning ("Notebook \"%s\": folder %s not found", name, path);
			return;
		}
		scan_dir (dir, "", 0, notes, folders);

		// Linked folders: always listed (even when empty or missing), with
		// only the file types chosen for the link.
		_links = LinkedFolders.for_notebook (name);
		foreach (var link in _links) {
			if (!folders.contains (link.name)) folders.add (link.name);
			if (link.available)
				scan_linked_dir (File.new_for_path (link.source), link.name, 0, link, notes, folders);
		}
		folders.sort ((a, b) => NaturalCollate.compare (a.down (), b.down ()));
	}

	// Like scan_dir, for a linked folder. Returns true if it holds notes.
	private bool scan_linked_dir (File dir, string rel, int depth, LinkedFolder link,
			ArrayList<Note> notes, ArrayList<string> folders) {
		bool has_notes = false;
		try {
			var enumerator = dir.enumerate_children (
				FileAttribute.STANDARD_NAME + "," +
				FileAttribute.STANDARD_TYPE + "," +
				FileAttribute.TIME_MODIFIED + "," +
				FileAttribute.STANDARD_DISPLAY_NAME,
				FileQueryInfoFlags.NOFOLLOW_SYMLINKS
			);
			FileInfo file_info;
			while ((file_info = enumerator.next_file ()) != null) {
				var file_name = file_info.get_display_name ();
				if (file_name[0] == '.') continue;
				var type = file_info.get_file_type ();
				if (type == FileType.DIRECTORY) {
					if (depth >= MAX_DEPTH || link.excludes_dir (file_name)) continue;
					// A link to a folder that holds this notebook: the
					// notebook's own files are already listed.
					var child = enumerator.get_child (file_info);
					if (child.get_path () == Provider.normalize_path (path)) continue;
					var child_rel = @"$rel/$file_name";
					if (scan_linked_dir (child, child_rel, depth + 1, link, notes, folders)) {
						folders.add (child_rel);
						has_notes = true;
					}
					continue;
				}
				if (type != FileType.REGULAR || !link.accepts_file (file_name)) continue;
				var dot_i = file_name.last_index_of_char ('.');
				var mod = file_info.get_modification_date_time ();
				var mod_time = mod == null ? new DateTime.now_local () : mod.to_timezone (new TimeZone.local ());
				var note = new Note (file_name.substring (0, dot_i), file_name.substring (dot_i + 1), this, mod_time, rel);
				note.set_link (link);
				notes.add (note);
				has_notes = true;
			}
		} catch (Error e) {
			warning ("Linked folder \"%s\": couldn't read %s: %s", link.name, dir.get_path (), e.message);
		}
		return has_notes;
	}

	// Scans `dir` (at `rel` inside the notebook). Returns true if the folder
	// should be listed: it contains notes (at any depth) or is empty.
	private bool scan_dir (File dir, string rel, int depth, ArrayList<Note> notes, ArrayList<string> folders) {
		bool has_entries = false;
		bool has_notes = false;
		try {
			var enumerator = dir.enumerate_children (
				FileAttribute.STANDARD_NAME + "," +
				FileAttribute.STANDARD_TYPE + "," +
				FileAttribute.STANDARD_IS_SYMLINK + "," +
				FileAttribute.TIME_MODIFIED + "," +
				FileAttribute.STANDARD_CONTENT_TYPE + "," +
				FileAttribute.STANDARD_DISPLAY_NAME,
				FileQueryInfoFlags.NOFOLLOW_SYMLINKS
			);
			FileInfo file_info;
			while ((file_info = enumerator.next_file ()) != null) {
				var file_name = file_info.get_display_name ();
				if (file_name[0] == '.') continue;
				has_entries = true;

				var type = file_info.get_file_type ();
				if (type == FileType.DIRECTORY) {
					if (depth >= MAX_DEPTH) continue;
					var child_rel = rel == "" ? file_name : @"$rel/$file_name";
					if (scan_dir (enumerator.get_child (file_info), child_rel, depth + 1, notes, folders)) {
						folders.add (child_rel);
						has_notes = true;
					}
					continue;
				}
				if (type != FileType.REGULAR) continue;

				var note = note_from_info (file_info, rel);
				if (note != null) {
					notes.add (note);
					has_notes = true;
				}
			}
		} catch (Error e) {
			warning ("Notebook \"%s\": couldn't read %s: %s", name, dir.get_path (), e.message);
		}
		return has_notes || !has_entries;
	}

	private Note? note_from_info (FileInfo file_info, string folder) {
		var file_name = file_info.get_display_name ();
		var dot_i = file_name.last_index_of_char ('.');
		if (dot_i <= 0) return null;
		var extension = file_name.substring (dot_i + 1);
		var note_name = file_name.substring (0, dot_i);

		if (info.is_external) {
			// External folders usually hold other things (code, images…):
			// only show markdown and plain text files.
			var ext = extension.down ();
			if (ext != "md" && ext != "markdown" && ext != "txt") return null;
		} else {
			var content_type = file_info.get_content_type ();
			if (content_type == null || !(content_type.has_prefix ("text") || content_type.has_prefix ("application")))
				return null;
		}
		var mod = file_info.get_modification_date_time ();
		var mod_time = mod == null ? new DateTime.now_local () : mod.to_timezone (new TimeZone.local ());
		return new Note (note_name, extension, this, mod_time, folder);
	}

	public void sort_notes (int note_sort_order) {
		this.note_sort_order = note_sort_order;
		if (_loaded_notes == null) return;

		switch (note_sort_order) {
			case 1:
				_loaded_notes.sort ((a, b) => a.time_modified.compare(b.time_modified));
				break;
			case 2:
				_loaded_notes.sort ((a, b) => strcmp (a.name, b.name));
				break;
			case 3:
				_loaded_notes.sort ((a, b) => strcmp (b.name, a.name));
				break;
			case 4:
				_loaded_notes.sort ((a, b) => NaturalCollate.compare (a.name, b.name));
				break;
			case 5:
				_loaded_notes.sort ((a, b) => NaturalCollate.compare (b.name, a.name));
				break;
			default:
				_loaded_notes.sort ((a, b) => b.time_modified.compare(a.time_modified));
				break;
		}
	}

	public void unload () {
		_loaded_notes = null;
	}

	public void change (Provider provider, NotebookInfo info) {
		this.provider = provider;
		this._info = info;
	}

	/*
	 * Notes
	 */

	// Path on disk of `folder` (relative to the notebook); folders inside a
	// linked folder are in the linked folder on disk.
	public string folder_path (string folder) {
		if (folder == "") return path;
		var link = link_for (folder);
		if (link != null) return link.path_for (folder);
		return @"$path/$folder";
	}

	public Note new_note (string name, string extension, string folder = "") throws ProviderError {
		load ();
		var dir_path = folder_path (folder);
		var file_name = @"$name.$extension";
		var note_path = @"$dir_path/$file_name";
		var file = File.new_for_path (note_path);
		if (file.query_exists ()) {
			throw new ProviderError.ALREADY_EXISTS (@"Note \"$name\" already exists in $(this.name)");
		}
		try {
			var dir = File.new_for_path (dir_path);
			if (!dir.query_exists ()) dir.make_directory_with_parents ();
			file.create (FileCreateFlags.NONE);
		} catch (Error e) {
			 throw new ProviderError.COULDNT_CREATE_FILE("Couldn't create note at \"$note_path\"");
		}
		var note = new Note (name, extension, this, new DateTime.now_local (), folder);
		note.set_link (link_for (folder));
		_loaded_notes.insert (0, note);
		if (folder != "" && !_folders.contains (folder)) add_folder_entries (folder);
		items_changed (0, 0, 1);
		return note;
	}

	public void change_note (Note note, string name, string extension) throws ProviderError {
		load ();
		if (note.name != name || note.extension != extension) {
			var original_path = note.path;
			var original_file = File.new_for_path (original_path);
			var file_name = @"$name.$extension";
			var new_path = @"$(folder_path (note.folder))/$file_name";
			var file = File.new_for_path (new_path);
			if (file.query_exists ()) {
				throw new ProviderError.ALREADY_EXISTS (@"Note at $new_path already exists");
			}
			try {
				original_file.set_display_name(file_name);
			} catch (Error e) {
				throw new ProviderError.COULDNT_CREATE_FILE (@"Couldn't change $original_path to $new_path: $(e.message)");
			}

			note.change (name, extension, this, new DateTime.now_local ());
			int i = _loaded_notes.index_of (note);
			items_changed (i, 1, 1);
		}
	}

	private string trash_root {
		owned get {
			return disable_hidden_trash
				? @"$(provider.trash_dir)/Trash/$name"
				: @"$(provider.trash_dir)/.trash/$name";
		}
	}

	public void delete_note (Note note) throws ProviderError {
		load ();
		var note_path = note.path;
		var file = File.new_for_path (note_path);
		if (!file.query_exists ()) {
			throw new ProviderError.COULDNT_DELETE (@"Couldn't delete note at $note_path");
		}
		if (note.link != null) {
			// The file belongs to the linked folder: the system trash puts it
			// back in its own place when restored.
			try {
				file.trash ();
			} catch (Error e) {
				throw new ProviderError.COULDNT_DELETE (@"Couldn't move $note_path to the trash: $(e.message)");
			}
			int j = _loaded_notes.index_of (note);
			_loaded_notes.remove_at (j);
			items_changed (j, 1, 0);
			return;
		}
		var trashed_dir_path = note.folder == "" ? trash_root : @"$trash_root/$(note.folder)";
		var trashed_path = @"$trashed_dir_path/$(note.file_name)";
		try {
			var trashed_dir = File.new_for_path (trashed_dir_path);
			if (!trashed_dir.query_exists ()) {
				trashed_dir.make_directory_with_parents ();
			}
			var trashed_file = File.new_for_path (trashed_path);
			file.move (trashed_file, FileCopyFlags.OVERWRITE);
			provider.trash.unload ();
		} catch (Error e) {
			throw new ProviderError.COULDNT_DELETE (@"Couldn't move note from $note_path, to $trashed_path");
		}
		int i = _loaded_notes.index_of (note);
		_loaded_notes.remove_at (i);
		items_changed (i, 1, 0);
	}

	// Moves a note to another folder of this notebook.
	public void move_note_to_folder (Note note, string folder) throws ProviderError {
		load ();
		if (note.folder == folder) return;
		if (link_for (note.folder) != link_for (folder)) {
			throw new ProviderError.COULDNT_MOVE ("Notes can't be moved into or out of a linked folder");
		}
		var src = File.new_for_path (note.path);
		var dest_dir = File.new_for_path (folder_path (folder));
		var dest = dest_dir.get_child (note.file_name);
		if (dest.query_exists ()) {
			throw new ProviderError.ALREADY_EXISTS (@"Note at $(dest.get_path ()) already exists");
		}
		try {
			if (!dest_dir.query_exists ()) dest_dir.make_directory_with_parents ();
			src.move (dest, FileCopyFlags.NONE);
		} catch (Error e) {
			throw new ProviderError.COULDNT_MOVE (@"Couldn't move $(note.path): $(e.message)");
		}
		note.set_folder (folder);
		if (folder != "" && !_folders.contains (folder)) add_folder_entries (folder);
		int i = _loaded_notes.index_of (note);
		items_changed (i, 1, 1);
	}

	/*
	 * Folders
	 */

	// Adds `folder` and its parents to the folder list.
	private void add_folder_entries (string folder) {
		var parts = folder.split ("/");
		var acc = "";
		foreach (var part in parts) {
			acc = acc == "" ? part : @"$acc/$part";
			if (!_folders.contains (acc)) _folders.add (acc);
		}
		_folders.sort ((a, b) => NaturalCollate.compare (a.down (), b.down ()));
	}

	public static bool is_valid_folder_name (string name) {
		var n = name.strip ();
		return n != "" && n != "." && n != ".." && !n.contains ("/") && n[0] != '.';
	}

	// Creates `name` inside `parent` ("" = root). Returns the new folder path.
	public string new_folder (string parent, string name) throws ProviderError {
		load ();
		var folder = parent == "" ? name.strip () : @"$parent/$(name.strip ())";
		var dir = File.new_for_path (folder_path (folder));
		if (dir.query_exists ()) {
			throw new ProviderError.ALREADY_EXISTS (@"Folder $(dir.get_path ()) already exists");
		}
		try {
			dir.make_directory_with_parents ();
		} catch (Error e) {
			throw new ProviderError.COULDNT_CREATE_FILE (@"Couldn't create folder $(dir.get_path ()): $(e.message)");
		}
		add_folder_entries (folder);
		items_changed (0, 0, 0);
		return folder;
	}

	// Renames the last segment of `folder`. Returns the new folder path.
	public string rename_folder (string folder, string new_name) throws ProviderError {
		load ();
		var slash = folder.last_index_of_char ('/');
		var parent = slash == -1 ? "" : folder.substring (0, slash);
		var renamed = parent == "" ? new_name.strip () : @"$parent/$(new_name.strip ())";
		if (renamed == folder) return folder;
		var src = File.new_for_path (folder_path (folder));
		var dest = File.new_for_path (folder_path (renamed));
		if (link_for (folder) != null) {
			throw new ProviderError.COULDNT_MOVE ("A linked folder is renamed in your files, not in Dev Notes");
		}
		if (dest.query_exists ()) {
			throw new ProviderError.ALREADY_EXISTS (@"Folder $(dest.get_path ()) already exists");
		}
		try {
			src.set_display_name (new_name.strip ());
		} catch (Error e) {
			throw new ProviderError.COULDNT_CREATE_FILE (@"Couldn't rename folder $(src.get_path ()): $(e.message)");
		}
		relocated (folder, renamed);
		return renamed;
	}

	// Moves a folder (with everything in it) into `parent` ("" = the root).
	// Returns its new path.
	public string move_folder (string folder, string parent) throws ProviderError {
		load ();
		var slash = folder.last_index_of_char ('/');
		var name = slash == -1 ? folder : folder.substring (slash + 1);
		var moved = parent == "" ? name : @"$parent/$name";
		if (moved == folder) return folder;
		if (parent == folder || parent.has_prefix (folder + "/"))
			throw new ProviderError.COULDNT_MOVE ("A folder can't go inside itself");
		if (link_for (folder) != null || (parent != "" && link_for (parent) != null))
			throw new ProviderError.COULDNT_MOVE ("Folders can't be moved into or out of a linked folder");
		var src = File.new_for_path (folder_path (folder));
		var dest = File.new_for_path (folder_path (moved));
		if (dest.query_exists ())
			throw new ProviderError.ALREADY_EXISTS (@"Folder $(dest.get_path ()) already exists");
		try {
			src.move (dest, FileCopyFlags.NONE);
		} catch (Error e) {
			throw new ProviderError.COULDNT_MOVE (@"Couldn't move folder $(src.get_path ()): $(e.message)");
		}
		relocated (folder, moved);
		return moved;
	}

	// After a folder got a new path: the existing Note objects only get
	// their folder updated, and the folder list follows.
	private void relocated (string folder, string renamed) {
		foreach (var n in _loaded_notes) {
			var f = n.folder;
			if (f == folder) n.set_folder (renamed);
			else if (f.has_prefix (folder + "/")) n.set_folder (renamed + f.substring (folder.length));
		}
		var folders = new ArrayList<string> ();
		foreach (var f in _folders) {
			if (f == folder) folders.add (renamed);
			else if (f.has_prefix (folder + "/")) folders.add (renamed + f.substring (folder.length));
			else folders.add (f);
		}
		folders.sort ((a, b) => NaturalCollate.compare (a.down (), b.down ()));
		_folders = folders;
		items_changed (0, _loaded_notes.size, _loaded_notes.size);
	}

	// Moves a folder (and everything in it) to the trash, keeping its
	// structure so notes can be restored to the same place.
	public void delete_folder (string folder) throws ProviderError {
		load ();
		if (link_for (folder) != null) {
			throw new ProviderError.COULDNT_DELETE ("Use \"Unlink Folder\" for a linked folder; its files stay where they are");
		}
		var src = File.new_for_path (folder_path (folder));
		if (!src.query_exists ()) {
			throw new ProviderError.COULDNT_DELETE (@"Folder $(src.get_path ()) doesn't exist");
		}
		var dest = File.new_for_path (@"$trash_root/$folder");
		try {
			FileUtils.move_tree (src, dest);
		} catch (Error e) {
			throw new ProviderError.COULDNT_DELETE (@"Couldn't move folder $(src.get_path ()) to the trash: $(e.message)");
		}
		provider.trash.unload ();

		var old_size = _loaded_notes.size;
		var remaining = new ArrayList<Note> ();
		foreach (var n in _loaded_notes) {
			if (n.folder != folder && !n.folder.has_prefix (folder + "/")) remaining.add (n);
		}
		_loaded_notes = remaining;
		var folders = new ArrayList<string> ();
		foreach (var f in _folders) {
			if (f != folder && !f.has_prefix (folder + "/")) folders.add (f);
		}
		_folders = folders;
		items_changed (0, old_size, _loaded_notes.size);
	}

	// Number of notes inside `folder`, including subfolders.
	public uint count_notes_in (string folder) {
		load ();
		uint c = 0;
		foreach (var n in _loaded_notes) {
			if (n.folder == folder || n.folder.has_prefix (folder + "/")) c++;
		}
		return c;
	}

	/*
	 * ListModel
	 */

	public Type get_item_type () {
		return typeof (Note);
	}

	public uint get_n_items () {
		load ();
		return _loaded_notes.size;
	}

	public uint get_index_of(Note? note){
		load ();
		if (note != null && _loaded_notes != null){
			return loaded_notes.index_of (note);
		}
		return -1;
	}

	public Object? get_item (uint i) {
		load ();
		return (i >= _loaded_notes.size) ? null : _loaded_notes.@get((int) i);
	}
}

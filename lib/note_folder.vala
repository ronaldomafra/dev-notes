// A folder inside a notebook, as shown in the notes tree.
public class Folio.NoteFolder : Object {

	public Notebook notebook { get; construct; }

	// Path relative to the notebook root ("a", "a/b"…).
	public string rel_path { get; construct; }

	public string name {
		owned get {
			var i = rel_path.last_index_of_char ('/');
			return i == -1 ? rel_path : rel_path.substring (i + 1);
		}
	}

	public string parent_path {
		owned get {
			var i = rel_path.last_index_of_char ('/');
			return i == -1 ? "" : rel_path.substring (0, i);
		}
	}

	public string path {
		owned get {
			var local = notebook as LocalNotebook;
			if (local != null) return local.folder_path (rel_path);
			return @"$(notebook.path)/$rel_path";
		}
	}

	// The linked folder this folder is (or is inside of), if any.
	public LinkedFolder? link {
		owned get {
			var local = notebook as LocalNotebook;
			return local != null ? local.link_for (rel_path) : null;
		}
	}

	public bool is_link_root {
		get { var l = link; return l != null && l.name == rel_path; }
	}

	public NoteFolder (Notebook notebook, string rel_path) {
		Object (notebook: notebook, rel_path: rel_path);
	}
}

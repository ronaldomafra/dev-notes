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
		owned get { return @"$(notebook.path)/$rel_path"; }
	}

	public NoteFolder (Notebook notebook, string rel_path) {
		Object (notebook: notebook, rel_path: rel_path);
	}
}

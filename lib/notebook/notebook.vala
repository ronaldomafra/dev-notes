using Gee;

public interface Folio.Notebook : Object, ListModel, NoteContainer {

	public Gdk.RGBA color { get { return info.color; } }
	public NotebookIconType icon_type { get { return info.icon_type; } }

	public abstract NotebookInfo info { get; }

	public abstract string path { owned get; }

	// True when the notebook points to a folder outside the notes directory.
	public bool is_external { get { return info.is_external; } }

	// Folders of the notebook, relative to its root ("a", "a/b"…), sorted.
	public abstract Gee.List<string> folders { owned get; }

	public abstract Note new_note (string name, string extension = "md", string folder = "") throws ProviderError;
	public abstract void change_note (Note note, string name, string extension = note.extension) throws ProviderError;
	public abstract void delete_note (Note note) throws ProviderError;
	public abstract uint get_index_of(Note? note);
	public abstract void sort_notes (int note_sort_order);

	public bool equals (Notebook other) {
		return this.name == other.name;
	}
}

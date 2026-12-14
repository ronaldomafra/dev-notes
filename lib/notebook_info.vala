
public class Folio.NotebookInfo {

	public string name;
	public Gdk.RGBA color;
	public NotebookIconType icon_type;
	public string? icon_name;
	public DateTime time_modified;
	public string? custom_icon_label;
	// Folder of an external notebook (anywhere on disk). null = a folder
	// inside the notes directory, named after the notebook.
	public string? custom_path;

	public NotebookInfo (
		string name,
		Gdk.RGBA color = Gdk.RGBA (),
		NotebookIconType icon_type = NotebookIconType.DEFAULT,
		string? icon_name = null,
		DateTime? time_modified = null,
		string? custom_icon_label = null,
		string? custom_path = null
	) {
		this.name = name;
		this.color = color;
		this.icon_type = icon_type;
		this.icon_name = icon_name;
		this.time_modified = time_modified == null ? new DateTime.now () : time_modified;
		this.custom_icon_label = custom_icon_label;
		this.custom_path = custom_path;
	}

	public bool is_external { get { return custom_path != null; } }

	public NotebookInfo copy () {
		return new NotebookInfo (name, color, icon_type, icon_name, time_modified, custom_icon_label, custom_path);
	}
}

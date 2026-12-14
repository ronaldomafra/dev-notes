
[GtkTemplate (ui = "/io/github/ronaldomafra/DevNotes/notebooks_bar/notebook_menu.ui")]
public class Folio.NotebookMenuPopover : Gtk.Popover {

	[GtkChild]
	unowned Gtk.Button button_edit;

	[GtkChild]
	unowned Gtk.Button button_trash;

	[GtkChild]
	unowned Gtk.Button button_open_folder;

	[GtkChild]
	unowned Gtk.Label trash_label;

	[GtkChild]
	unowned Gtk.Button button_link_folder;

	private Window window;
	private Notebook notebook;

	public NotebookMenuPopover (Window window, Notebook notebook) {
		this.window = window;
		this.notebook = notebook;

		button_edit.clicked.connect (on_button_edit_clicked);
		button_trash.clicked.connect (on_button_trash_clicked);
		button_open_folder.clicked.connect (on_button_open_folder_clicked);
		button_link_folder.clicked.connect (() => {
			popdown ();
			window.request_link_folder (notebook);
		});
		if (notebook.is_external) trash_label.label = _("Remove from Dev Notes");
	}

	private void on_button_open_folder_clicked () {
		popdown ();
		window.open_folder (notebook.path);
	}

	private void on_button_edit_clicked () {
		popdown ();
		window.request_edit_notebook (notebook);
	}

	private void on_button_trash_clicked () {
		popdown ();
		window.request_delete_notebook (notebook);
	}
}

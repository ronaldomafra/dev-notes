
[GtkTemplate (ui = "/io/github/ronaldomafra/DevNotes/sidebar/note_menu.ui")]
public class Folio.NoteMenuPopover : Gtk.Popover {

	[GtkChild]
	unowned Gtk.Button button_edit;

	[GtkChild]
	unowned Gtk.Button button_move;

	[GtkChild]
	unowned Gtk.Button button_move_folder;

	[GtkChild]
	unowned Gtk.Button button_recover;

	[GtkChild]
	unowned Gtk.Button button_trash;

	[GtkChild]
	unowned Gtk.Button button_delete;

	[GtkChild]
	unowned Gtk.Button button_open_containing_dir;

	private Window window;
	private Note note;

	public NoteMenuPopover (
		Window window,
		Note note,
		bool is_in_trash,
		Runnable rename
	) {
		this.window = window;
		this.note = note;

		if (is_in_trash) {
			button_edit.visible = false;
			button_trash.visible = false;
			button_move.visible = false;
			button_move_folder.visible = false;
			button_recover.clicked.connect (on_button_recover_clicked);
			button_delete.clicked.connect (on_button_delete_clicked);
		} else {
			button_recover.visible = false;
			button_delete.visible = false;
			button_move.clicked.connect (on_button_move_clicked);
			button_move_folder.visible = note.notebook is LocalNotebook;
			button_move_folder.clicked.connect (on_button_move_folder_clicked);
			// We have to leave this lambda as Vala doesn't support copying the delegate rename function.
			button_edit.clicked.connect (() => {
				popdown ();
				rename ();
			});
			button_trash.clicked.connect (on_button_trash_clicked);
		}

		button_open_containing_dir.clicked.connect (on_button_open_containing_dir_clicked);
	}

	private void on_button_recover_clicked () {
		popdown ();
		window.try_restore_note (note);
	}

	private void on_button_delete_clicked () {
		popdown ();
		window.request_delete_note (note, true);
	}

	private void on_button_move_clicked () {
		popdown ();
		window.request_move_note (note);
	}

	private void on_button_move_folder_clicked () {
		popdown ();
		window.request_move_note_to_folder (note);
	}

	private void on_button_trash_clicked () {
		popdown ();
		window.try_delete_note (note);
	}

	private void on_button_open_containing_dir_clicked () {
		popdown ();
		var dir = File.new_for_path (note.path).get_parent ();
		window.open_folder (dir != null ? dir.get_path () : note.notebook.path);
	}
}

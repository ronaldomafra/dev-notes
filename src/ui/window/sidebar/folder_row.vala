// Row of a folder in the notes tree: click toggles it, right click (or long
// press) opens its menu, and notes can be dropped on it.
public class Folio.FolderRow : Gtk.Box {

	public NoteFolder? folder { get; private set; default = null; }

	private Window window;
	private Gtk.Image icon;
	private Gtk.Label label;
	private Gtk.Label count;
	private Gtk.TreeListRow? row = null;
	private ulong expanded_handler = 0;
	private Gtk.Popover? popover = null;

	public FolderRow (Window window) {
		Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 8);
		this.window = window;
		add_css_class ("folder-row");

		icon = new Gtk.Image.from_icon_name ("folder-symbolic");
		label = new Gtk.Label (null) {
			xalign = 0,
			hexpand = true,
			ellipsize = Pango.EllipsizeMode.END,
		};
		label.add_css_class ("heading");
		count = new Gtk.Label (null);
		count.add_css_class ("caption");
		count.add_css_class ("dim-label");
		append (icon);
		append (label);
		append (count);

		var click = new Gtk.GestureClick () { button = Gdk.BUTTON_PRIMARY };
		click.released.connect (on_click_released);
		add_controller (click);

		var right_click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY };
		right_click.pressed.connect (on_right_click);
		add_controller (right_click);

		var long_press = new Gtk.GestureLongPress ();
		long_press.pressed.connect (on_long_press);
		add_controller (long_press);

		// Folders can be dragged too (not linked ones: they live elsewhere).
		var drag = new Gtk.DragSource () { actions = Gdk.DragAction.MOVE };
		drag.prepare.connect (() => {
			if (folder == null || folder.link != null) return null;
			var v = Value (typeof (NoteFolder));
			v.set_object (folder);
			return new Gdk.ContentProvider.for_value (v);
		});
		drag.drag_begin.connect (() => {
			add_css_class ("dragged");
			drag.set_icon (new Gtk.WidgetPaintable (this), 0, 0);
		});
		drag.drag_end.connect (() => remove_css_class ("dragged"));
		add_controller (drag);

		var drop_target = new Gtk.DropTarget (Type.INVALID, Gdk.DragAction.MOVE);
		drop_target.set_gtypes ({ typeof (Note), typeof (NoteFolder) });
		drop_target.preload = true;
		drop_target.drop.connect (on_drop);
		drop_target.enter.connect (on_drop_enter);
		drop_target.leave.connect (on_drop_leave);
		add_controller (drop_target);
	}

	public void bind (NoteFolder folder, Gtk.TreeListRow? row) {
		unbind ();
		this.folder = folder;
		this.row = row;
		label.label = folder.name;
		var link = folder.link;
		tooltip_text = link != null && folder.is_link_root
			? _("Linked folder: %s").printf (link.source)
			: folder.rel_path;
		var lnb = folder.notebook as LocalNotebook;
		var n = lnb != null ? lnb.count_notes_in (folder.rel_path) : 0;
		count.label = n > 0 ? n.to_string () : "";
		if (row != null) {
			expanded_handler = row.notify["expanded"].connect (update_icon);
		}
		update_icon ();
	}

	public void unbind () {
		if (row != null && expanded_handler != 0) {
			row.disconnect (expanded_handler);
		}
		expanded_handler = 0;
		row = null;
		folder = null;
	}

	private void update_icon () {
		if (folder != null && folder.is_link_root) {
			icon.icon_name = "insert-link-symbolic";
			return;
		}
		icon.icon_name = (row != null && row.expanded) ? "folder-open-symbolic" : "folder-symbolic";
	}

	private void on_click_released (int n_press, double x, double y) {
		if (n_press == 1 && folder != null) {
			// New notes/folders go into the folder the user clicked.
			window.window_model.current_folder = folder.rel_path;
		}
		if (n_press == 1 && row != null) {
			row.expanded = !row.expanded;
		}
	}

	private void on_right_click (int n_press, double x, double y) {
		show_menu ();
	}

	private void on_long_press (double x, double y) {
		show_menu ();
	}

	private bool on_drop (Value value, double x, double y) {
		remove_css_class ("drop-target");
		if (folder == null) return false;
		return window.drop_into (value, folder.rel_path);
	}

	private Gdk.DragAction on_drop_enter (double x, double y) {
		add_css_class ("drop-target");
		return Gdk.DragAction.MOVE;
	}

	private void on_drop_leave () {
		remove_css_class ("drop-target");
	}

	private Gtk.Button menu_button (string text) {
		var button = new Gtk.Button ();
		button.add_css_class ("flat");
		button.add_css_class ("modelbutton");
		button.child = new Gtk.Label (text) { halign = Gtk.Align.START };
		return button;
	}

	private void show_menu () {
		if (folder == null) return;
		if (popover != null) popover.popdown ();
		var f = folder;

		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
		var new_note = menu_button (_("New Note Here"));
		var new_folder = menu_button (_("New Folder Here…"));
		var rename = menu_button (_("Rename…"));
		var open = menu_button (_("Open Containing Folder"));
		var trash = menu_button (_("Move to Trash"));
		var unlink = menu_button (_("Unlink Folder…"));
		box.append (new_note);
		box.append (new_folder);
		// A linked folder is renamed or deleted in the user's files, not here.
		var linked = f.link != null;
		// The root of a link can be renamed: only its name in the notebook.
		if (!linked || f.is_link_root) box.append (rename);
		box.append (open);
		if (!linked) box.append (trash);
		if (f.is_link_root) box.append (unlink);

		var p = new Gtk.Popover () {
			child = box,
			has_arrow = true,
			autohide = true,
			position = Gtk.PositionType.BOTTOM,
		};
		p.add_css_class ("custom-popover-menu");
		p.set_parent (label);
		p.closed.connect (() => {
			p.unparent ();
			if (popover == p) popover = null;
		});

		new_note.clicked.connect (() => { p.popdown (); window.create_note_in_folder (f.rel_path); });
		new_folder.clicked.connect (() => { p.popdown (); window.request_new_folder (f.rel_path); });
		rename.clicked.connect (() => { p.popdown (); window.request_rename_folder (f); });
		open.clicked.connect (() => { p.popdown (); window.open_folder (f.path); });
		trash.clicked.connect (() => { p.popdown (); window.request_delete_folder (f); });
		unlink.clicked.connect (() => { p.popdown (); window.request_unlink_folder (f); });

		popover = p;
		p.popup ();
	}
}

// Content of a row in the notes list: a note card or a folder row, inside a
// tree expander (which indents it and shows the folder arrow).
public class Folio.SidebarItem : Gtk.Box {

	public Gtk.TreeExpander expander;
	public NoteCard note_card;
	public FolderRow folder_row;

	public SidebarItem (Window window) {
		Object (orientation: Gtk.Orientation.VERTICAL);
		add_css_class ("sidebar-item");

		note_card = new NoteCard ();
		note_card.window = window;
		folder_row = new FolderRow (window);

		var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) { hexpand = true };
		content.append (note_card);
		content.append (folder_row);

		expander = new Gtk.TreeExpander () {
			child = content,
			indent_for_icon = false,
		};
		append (expander);
	}

	public void bind (Object? item) {
		var row = item as Gtk.TreeListRow;
		var obj = row != null ? row.item : item;
		expander.list_row = row;

		var folder = obj as NoteFolder;
		var note = obj as Note;
		folder_row.visible = folder != null;
		note_card.visible = note != null;
		expander.hide_expander = folder == null;
		// A note sits under its folder's name, not under its arrow: one step
		// further in than the arrow, so it reads as inside the folder.
		// (In a notebook without folders the notes stay flush left.)
		expander.indent_for_icon = note != null && note.notebook != null && note.notebook.folders.size > 0;
		if (folder != null) {
			add_css_class ("folder");
			folder_row.bind (folder, row);
		} else {
			remove_css_class ("folder");
			folder_row.unbind ();
		}
		if (note != null) note_card.note = note;
		if (note != null && note_card.has_css_class ("compact")) add_css_class ("compact");
		else remove_css_class ("compact");
	}
}

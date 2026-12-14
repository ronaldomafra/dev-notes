// Overview of a notebook (or of one of its folders) shown in the main area
// when no note is open. It works like a desktop: folder and note cards lie
// on a canvas, can be dragged anywhere and stay where they are dropped.
// Dropping a note on a folder moves it there. Hovering a card shows a
// preview of its content.

// Positions of the cards, per notebook folder. Kept in the config dir, so
// nothing is written into the notebook folder.
public class Folio.OverviewLayout : Object {

	public class Pos {
		public int x;
		public int y;
		public int z;  // stacking: higher is on top
		public Pos (int x, int y, int z = 0) { this.x = x; this.y = y; this.z = z; }
	}

	private static OverviewLayout? instance = null;

	public static OverviewLayout get_default () {
		if (instance == null) instance = new OverviewLayout ();
		return instance;
	}

	private KeyFile kf = new KeyFile ();
	private string file_path;

	construct {
		var dir = Path.build_filename (Environment.get_user_config_dir (), "dev-notes");
		file_path = Path.build_filename (dir, "overview-layout.ini");
		try {
			kf.load_from_file (file_path, KeyFileFlags.NONE);
		} catch (Error e) {
			// Nothing saved yet.
		}
	}

	public string path { get { return file_path; } }

	private static string group_for (Notebook nb, string level) {
		return Uri.escape_string (nb.path + "|" + level, null, false);
	}

	// key → position. Entries are saved as "x,y,z,key" (the key may hold commas).
	public Gee.HashMap<string, Pos> load (Notebook nb, string level) {
		var map = new Gee.HashMap<string, Pos> ();
		string[] entries = {};
		try {
			entries = kf.get_string_list (group_for (nb, level), "positions");
		} catch (Error e) {
			return map;
		}
		foreach (var e in entries) {
			var parts = e.split (",", 4);
			if (parts.length != 4) continue;
			map.set (parts[3], new Pos (int.parse (parts[0]), int.parse (parts[1]), int.parse (parts[2])));
		}
		return map;
	}

	public void save (Notebook nb, string level, Gee.Map<string, Pos> map) {
		var entries = new string[] {};
		foreach (var e in map.entries) {
			entries += @"$(e.value.x),$(e.value.y),$(e.value.z),$(e.key)";
		}
		kf.set_string_list (group_for (nb, level), "positions", entries);
		try {
			DirUtils.create_with_parents (Path.get_dirname (file_path), 0755);
			GLib.FileUtils.set_contents (file_path, kf.to_data ());
		} catch (Error e) {
			warning ("Couldn't save the overview layout: %s", e.message);
		}
	}
}

// A row of a folder preview; `note` is set for note rows (hovering them
// shows the note preview next to the folder preview).
public class Folio.OverviewPreviewRow : Gtk.Button {
	public Note? note = null;
}

// A card on the overview canvas.
public abstract class Folio.OverviewCard : Gtk.Box {

	public weak NotebookOverview overview;
	public string key { get; protected set; default = ""; }

	protected OverviewCard (NotebookOverview overview) {
		Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
		this.overview = overview;
		add_css_class ("overview-card");
		focusable = true;
		var keys = new Gtk.EventControllerKey ();
		keys.key_pressed.connect ((keyval, code, state) => {
			if (keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter || keyval == Gdk.Key.space) {
				activate_card ();
				return true;
			}
			if (keyval == Gdk.Key.Menu) {
				show_menu ();
				return true;
			}
			return false;
		});
		add_controller (keys);
	}

	public abstract void activate_card ();
	public abstract Gtk.Widget build_preview ();
	public abstract void show_menu ();

	protected delegate void Action ();

	protected Gtk.Widget preview_row (string icon_name, string text, string? date, Note? note, owned Action action) {
		var is_folder = note == null;
		var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
		var icon = new Gtk.Image.from_icon_name (icon_name);
		if (is_folder) icon.add_css_class ("overview-folder-icon");
		else icon.add_css_class ("dim-label");
		row.append (icon);
		row.append (new Gtk.Label (text) { xalign = 0, hexpand = true, ellipsize = Pango.EllipsizeMode.END });
		if (date != null) {
			var d = new Gtk.Label (date);
			d.add_css_class ("caption");
			d.add_css_class ("dim-label");
			row.append (d);
		}
		var button = new OverviewPreviewRow () { child = row };
		button.note = note;
		button.add_css_class ("flat");
		button.add_css_class ("overview-popup-row");
		button.clicked.connect (() => {
			overview.hide_preview ();
			action ();
		});
		return button;
	}

	protected Gtk.Label dim (string text, bool caption = true) {
		var l = new Gtk.Label (text) { xalign = 0, ellipsize = Pango.EllipsizeMode.END };
		if (caption) l.add_css_class ("caption");
		l.add_css_class ("dim-label");
		return l;
	}
}

public class Folio.OverviewFolderCard : OverviewCard {

	public NoteFolder folder { get; private set; }

	public OverviewFolderCard (NotebookOverview overview, NoteFolder folder, NotebookOverview.FolderStats stats) {
		base (overview);
		this.folder = folder;
		key = "folder:" + folder.rel_path;
		add_css_class ("folder");
		width_request = NotebookOverview.CARD_W;
		height_request = NotebookOverview.FOLDER_H;

		var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { margin_bottom = 12 };
		var icon = new Gtk.Image.from_icon_name (folder.is_link_root ? "insert-link-symbolic" : "folder-symbolic") {
			pixel_size = 24,
			halign = Gtk.Align.START,
			hexpand = true,
		};
		icon.add_css_class ("overview-folder-icon");
		top.append (icon);
		top.append (dim (stats.latest != null ? NoteCard.short_date (stats.latest) : ""));
		append (top);
		var name = new Gtk.Label (folder.name) { xalign = 0, ellipsize = Pango.EllipsizeMode.END };
		name.add_css_class ("heading");
		append (name);
		append (dim (stats.summary (), false));

		update_property (Gtk.AccessibleProperty.LABEL, @"$(folder.name), $(stats.summary ())", -1);
	}

	public override void activate_card () {
		overview.open_folder (folder.rel_path);
	}

	public override Gtk.Widget build_preview () {
		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) { width_request = 340 };

		var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
		header.add_css_class ("overview-popup-header");
		var icon = new Gtk.Image.from_icon_name (folder.is_link_root ? "insert-link-symbolic" : "folder-symbolic");
		icon.add_css_class ("overview-folder-icon");
		var title = new Gtk.Label (folder.name) { xalign = 0, hexpand = true, ellipsize = Pango.EllipsizeMode.END };
		title.add_css_class ("heading");
		header.append (icon);
		header.append (title);
		header.append (dim (overview.stats_for (folder.rel_path).summary ()));
		box.append (header);
		box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

		var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
		list.add_css_class ("overview-popup-list");
		const int MAX = 10;
		int shown = 0;
		var subfolders = overview.subfolders_of (folder.rel_path);
		var notes = overview.notes_in (folder.rel_path);
		foreach (var f in subfolders) {
			if (shown++ >= MAX) break;
			var path = f;
			list.append (preview_row ("folder-symbolic", Path.get_basename (f), null, null,
				() => overview.open_folder (path)));
		}
		foreach (var n in notes) {
			if (shown++ >= MAX) break;
			var note = n;
			list.append (preview_row ("text-x-generic-symbolic", n.name, NoteCard.short_date (n.time_modified), note,
				() => overview.open_note (note)));
		}
		var total = subfolders.size + notes.size;
		if (total == 0) {
			var empty = dim (_("Empty folder"), false);
			empty.margin_start = 8;
			empty.margin_top = 6;
			empty.margin_bottom = 6;
			list.append (empty);
		} else if (total > MAX) {
			var more = dim (_("and %d more…").printf (total - MAX));
			more.margin_start = 8;
			more.margin_top = 4;
			list.append (more);
		}
		box.append (list);
		box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

		var footer = dim (_("Click to open the folder"));
		footer.add_css_class ("overview-popup-footer");
		box.append (footer);
		return box;
	}

	public override void show_menu () {
		var w = overview.window;
		var f = folder;
		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
		var p = new Gtk.Popover () {
			child = box,
			has_arrow = true,
			autohide = true,
			position = Gtk.PositionType.BOTTOM,
		};
		p.add_css_class ("custom-popover-menu");
		box.append (NotebookOverview.menu_button (p, _("Open"), () => overview.open_folder (f.rel_path)));
		box.append (NotebookOverview.menu_button (p, _("New Note Here"), () => w.create_note_in_folder (f.rel_path)));
		box.append (NotebookOverview.menu_button (p, _("New Folder Here…"), () => w.request_new_folder (f.rel_path)));
		box.append (NotebookOverview.menu_button (p, _("Rename…"), () => w.request_rename_folder (f)));
		box.append (NotebookOverview.menu_button (p, _("Open Containing Folder"), () => w.open_folder (f.path)));
		box.append (NotebookOverview.menu_button (p, _("Move to Trash"), () => w.request_delete_folder (f)));
		p.set_parent (this);
		p.closed.connect (() => p.unparent ());
		p.popup ();
	}
}

public class Folio.OverviewNoteCard : OverviewCard {

	public Note note { get; private set; }

	public OverviewNoteCard (NotebookOverview overview, Note note, string level) {
		base (overview);
		this.note = note;
		key = "note:" + note.rel_path;
		add_css_class ("note");
		width_request = NotebookOverview.CARD_W;
		height_request = NotebookOverview.NOTE_H;

		var info = overview.note_info (note);

		var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
		var icon = new Gtk.Image.from_icon_name ("text-x-generic-symbolic");
		icon.add_css_class ("dim-label");
		var title = new Gtk.Label (note.is_markdown ? note.name : note.file_name) {
			xalign = 0,
			hexpand = true,
			ellipsize = Pango.EllipsizeMode.END,
		};
		title.add_css_class ("heading");
		top.append (icon);
		top.append (title);
		append (top);

		var excerpt = new Gtk.Label (info.excerpt == "" ? _("Empty note") : info.excerpt) {
			xalign = 0,
			yalign = 0,
			wrap = true,
			wrap_mode = Pango.WrapMode.WORD_CHAR,
			max_width_chars = 30,
			lines = 3,
			ellipsize = Pango.EllipsizeMode.END,
			vexpand = true,
			margin_top = 10,
		};
		excerpt.add_css_class ("dim-label");
		append (excerpt);

		var bottom = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { margin_top = 10 };
		// The folder chip is shown only for notes of a subfolder.
		if (note.folder != level) {
			var rel = level == "" ? note.folder : note.folder.substring (level.length + 1);
			var chip = new Gtk.Label (rel) { ellipsize = Pango.EllipsizeMode.MIDDLE, max_width_chars = 20 };
			chip.add_css_class ("overview-chip");
			chip.add_css_class ("caption");
			bottom.append (chip);
		}
		bottom.append (new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { hexpand = true });
		bottom.append (dim (NoteCard.short_date (note.time_modified)));
		append (bottom);

		update_property (Gtk.AccessibleProperty.LABEL, note.name, -1);
	}

	public override void activate_card () {
		overview.open_note (note);
	}

	public override Gtk.Widget build_preview () {
		return overview.note_preview (note);
	}

	public override void show_menu () {
		var popover = new NoteMenuPopover (overview.window, note, false, do_rename);
		popover.autohide = true;
		popover.has_arrow = true;
		popover.position = Gtk.PositionType.BOTTOM;
		popover.set_parent (this);
		popover.closed.connect (() => popover.unparent ());
		popover.popup ();
	}

	private void do_rename () {
		overview.window.request_rename_note (note);
	}
}

public class Folio.NotebookOverview : Gtk.Box {

	public const int CARD_W = 280;
	public const int FOLDER_H = 108;
	public const int NOTE_H = 168;
	private const int PAD = 24;
	private const int GAP = 20;
	private const int SNAP = 4;

	public class FolderStats {
		public int folders = 0;
		public int notes = 0;
		public DateTime? latest = null;

		public string summary () {
			var parts = new string[] {};
			if (folders > 0) parts += ngettext ("%d folder", "%d folders", folders).printf (folders);
			if (notes > 0) parts += ngettext ("%d note", "%d notes", notes).printf (notes);
			if (parts.length == 0) return _("Empty");
			return string.joinv (" · ", parts);
		}
	}

	public class NoteInfo {
		public string text = "";
		public string excerpt = "";
		public int words = 0;
		public int64 mtime = 0;
	}

	public weak Window window;
	// Self-test: the real pointer (maybe over the window) is ignored.
	public bool simulated_pointer = false;

	private Settings settings;
	private Notebook? nb = null;
	private string level = "";
	private uint refresh_id = 0;
	private Gee.HashMap<string, NoteInfo> info_cache = new Gee.HashMap<string, NoteInfo> ();
	private Gee.ArrayList<OverviewCard> cards = new Gee.ArrayList<OverviewCard> ();
	private Gee.HashMap<string, OverviewLayout.Pos> positions = new Gee.HashMap<string, OverviewLayout.Pos> ();

	private Gtk.ScrolledWindow scroller;
	private Gtk.Overlay canvas;
	private Gtk.Fixed fixed;
	private Gtk.Box crumbs;
	private Gtk.Label title;
	private Gtk.Label stats_label;
	private Gtk.CheckButton subfolders_check;
	private Gtk.Box empty_box;

	// Dragging a card
	private OverviewCard? drag_card = null;
	private double drag_start_x = 0;
	private double drag_start_y = 0;
	private double drag_press_x = 0;
	private double drag_press_y = 0;
	private bool dragging = false;
	private OverviewFolderCard? drop_folder = null;

	// Hover preview (and, inside a folder preview, the preview of the
	// note row under the pointer)
	private Gtk.Widget? sub_preview = null;
	private Note? sub_note = null;
	private Note? sub_hover_note = null;
	private uint sub_show_id = 0;
	private uint sub_hide_id = 0;
	private Gtk.Widget? preview = null;
	private OverviewCard? preview_card = null;
	private OverviewCard? hover_card = null;
	private uint show_id = 0;
	private uint hide_id = 0;

	public NotebookOverview (Window window) {
		Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
		this.window = window;
		add_css_class ("notebook-overview");
		settings = new Settings (Config.APP_ID);

		// Header: breadcrumbs, title, stats and the view controls.
		var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12) {
			margin_top = 20,
			margin_bottom = 8,
			margin_start = 36,
			margin_end = 36,
		};
		var head_text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { hexpand = true };
		crumbs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
		title = new Gtk.Label (null) { xalign = 0, ellipsize = Pango.EllipsizeMode.END };
		title.add_css_class ("title-1");
		stats_label = new Gtk.Label (null) { xalign = 0 };
		stats_label.add_css_class ("dim-label");
		head_text.append (crumbs);
		head_text.append (title);
		head_text.append (stats_label);
		head.append (head_text);

		var controls = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { valign = Gtk.Align.END };
		subfolders_check = new Gtk.CheckButton.with_label (_("Subfolders")) {
			tooltip_text = _("Also show the notes of the subfolders"),
			active = settings.get_boolean ("overview-subfolders"),
		};
		subfolders_check.toggled.connect (() => {
			settings.set_boolean ("overview-subfolders", subfolders_check.active);
		});
		var arrange_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
		var arrange_popover = new Gtk.Popover () { child = arrange_box };
		arrange_popover.add_css_class ("custom-popover-menu");
		arrange_box.append (menu_button (arrange_popover, _("Arrange by Last Edited"), () => arrange ("recent")));
		arrange_box.append (menu_button (arrange_popover, _("Arrange by Name"), () => arrange ("name")));
		var arrange_button = new Gtk.MenuButton () {
			icon_name = "view-grid-symbolic",
			tooltip_text = _("Arrange"),
			popover = arrange_popover,
		};
		controls.append (subfolders_check);
		controls.append (arrange_button);
		head.append (controls);
		append (head);

		// Canvas: the cards lie on a Gtk.Fixed; the preview and the empty
		// message are overlays on top of it.
		fixed = new Gtk.Fixed () { hexpand = true, vexpand = true };
		fixed.add_css_class ("overview-canvas");
		canvas = new Gtk.Overlay () { child = fixed, hexpand = true, vexpand = true };

		empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
			halign = Gtk.Align.CENTER,
			valign = Gtk.Align.CENTER,
			visible = false,
		};
		var empty_label = new Gtk.Label (_("This folder is empty"));
		empty_label.add_css_class ("title-3");
		empty_label.add_css_class ("dim-label");
		var empty_buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12) { halign = Gtk.Align.CENTER };
		var new_note = new Gtk.Button.with_label (_("New Note"));
		new_note.add_css_class ("pill");
		new_note.add_css_class ("suggested-action");
		new_note.clicked.connect (() => window.create_note_in_folder (level));
		var new_folder = new Gtk.Button.with_label (_("New Folder"));
		new_folder.add_css_class ("pill");
		new_folder.clicked.connect (() => window.request_new_folder (level));
		empty_buttons.append (new_note);
		empty_buttons.append (new_folder);
		empty_box.append (empty_label);
		empty_box.append (empty_buttons);
		canvas.add_overlay (empty_box);

		scroller = new Gtk.ScrolledWindow () {
			hexpand = true,
			vexpand = true,
			child = canvas,
		};
		append (scroller);

		// Drag (move a card, or click it), right click (menus) and hover.
		var drag = new Gtk.GestureDrag () { button = Gdk.BUTTON_PRIMARY };
		drag.drag_begin.connect (on_drag_begin);
		drag.drag_update.connect (on_drag_update);
		drag.drag_end.connect (on_drag_end);
		fixed.add_controller (drag);

		var right_click = new Gtk.GestureClick () { button = Gdk.BUTTON_SECONDARY };
		right_click.pressed.connect (on_right_click);
		fixed.add_controller (right_click);

		var motion = new Gtk.EventControllerMotion ();
		motion.motion.connect ((x, y) => { if (!simulated_pointer) hover_at (x, y); });
		motion.leave.connect (() => { if (!simulated_pointer) hover_at (-1, -1); });
		canvas.add_controller (motion);

		settings.changed["overview-subfolders"].connect (() => {
			subfolders_check.active = settings.get_boolean ("overview-subfolders");
			queue_refresh ();
		});
	}

	public static Gtk.Button menu_button (Gtk.Popover p, string text, owned Callback action) {
		var button = new Gtk.Button ();
		button.add_css_class ("flat");
		button.add_css_class ("modelbutton");
		button.child = new Gtk.Label (text) { halign = Gtk.Align.START };
		button.clicked.connect (() => {
			p.popdown ();
			action ();
		});
		return button;
	}

	public delegate void Callback ();

	public void queue_refresh () {
		if (refresh_id != 0) return;
		refresh_id = Idle.add (() => {
			refresh_id = 0;
			refresh ();
			return Source.REMOVE;
		});
	}

	/*
	 * Data
	 */

	public string current_level { get { return level; } }

	private static string parent_of (string path) {
		var slash = path.last_index_of_char ('/');
		return slash == -1 ? "" : path.substring (0, slash);
	}

	private static bool is_inside (string folder, string level) {
		return level == "" || folder == level || folder.has_prefix (level + "/");
	}

	public Gee.List<string> subfolders_of (string folder) {
		var list = new Gee.ArrayList<string> ();
		if (nb == null) return list;
		foreach (var f in nb.folders) if (parent_of (f) == folder) list.add (f);
		list.sort ((a, b) => a.collate (b));
		return list;
	}

	public Gee.List<Note> notes_in (string folder) {
		var list = new Gee.ArrayList<Note> ();
		if (nb == null || nb.loaded_notes == null) return list;
		foreach (var n in nb.loaded_notes) if (n.folder == folder) list.add (n);
		list.sort ((a, b) => b.time_modified.compare (a.time_modified));
		return list;
	}

	public FolderStats stats_for (string folder) {
		var s = new FolderStats ();
		if (nb == null) return s;
		foreach (var f in nb.folders) if (parent_of (f) == folder) s.folders++;
		if (nb.loaded_notes != null) {
			foreach (var n in nb.loaded_notes) {
				if (n.folder == folder) s.notes++;
				if (n.folder == folder || n.folder.has_prefix (folder + "/")) {
					if (s.latest == null || n.time_modified.compare (s.latest) > 0) s.latest = n.time_modified;
				}
			}
		}
		return s;
	}

	// Text, excerpt and word count of a note, cached until the file changes.
	public NoteInfo note_info (Note note) {
		var path = note.path;
		var mtime = note.time_modified.to_unix ();
		var info = info_cache.get (path);
		if (info != null && info.mtime == mtime) return info;
		info = new NoteInfo ();
		info.mtime = mtime;
		try {
			string text;
			GLib.FileUtils.get_contents (path, out text);
			if (!text.validate ()) text = text.make_valid ();
			info.text = text;
		} catch (Error e) {
			info.text = "";
		}
		if (note.is_markdown) {
			info.excerpt = MarkdownPreview.excerpt (info.text, note.name, 220);
		} else {
			info.excerpt = info.text.strip ();
			if (info.excerpt.char_count () > 220) info.excerpt = info.excerpt.substring (0, info.excerpt.index_of_nth_char (220)) + "…";
		}
		info.words = MarkdownPreview.count_words (info.text);
		info_cache.set (path, info);
		return info;
	}

	// Preview of a note: only its content (the name is on the card).
	public Gtk.Widget note_preview (Note note) {
		var info = note_info (note);
		var body = MarkdownPreview.render (info.text, note.name, 16);
		body.add_css_class ("overview-popup-body");
		body.width_request = 380;
		return body;
	}

	/*
	 * Building
	 */

	public void refresh () {
		if (refresh_id != 0) { Source.remove (refresh_id); refresh_id = 0; }
		if (dragging) {
			// Rebuild once the card is dropped.
			queue_refresh ();
			return;
		}
		var notebook = window.window_model.notebook;
		var changed_notebook = notebook != nb;
		nb = notebook;
		hide_preview ();
		hover_card = null;
		foreach (var c in cards) fixed.remove (c);
		cards.clear ();
		if (nb == null) return;
		nb.load ();

		var new_level = window.window_model.target_folder ();
		if (changed_notebook) info_cache.clear ();
		if (changed_notebook || new_level != level) {
			scroller.hadjustment.value = 0;
			scroller.vadjustment.value = 0;
		}
		level = new_level;
		build_header ();

		// Folders of this level, then its notes (and those of its
		// subfolders, if asked).
		foreach (var f in subfolders_of (level)) {
			cards.add (new OverviewFolderCard (this, new NoteFolder (nb, f), stats_for (f)));
		}
		var with_subfolders = settings.get_boolean ("overview-subfolders");
		var notes = new Gee.ArrayList<Note> ();
		if (nb.loaded_notes != null) {
			foreach (var n in nb.loaded_notes) {
				if (n.folder == level || (with_subfolders && is_inside (n.folder, level))) notes.add (n);
			}
		}
		notes.sort ((a, b) => b.time_modified.compare (a.time_modified));
		foreach (var n in notes) cards.add (new OverviewNoteCard (this, n, level));

		// Saved positions; new cards go to the first free spot.
		positions = OverviewLayout.get_default ().load (nb, level);
		var keys = new Gee.HashSet<string> ();
		foreach (var c in cards) keys.add (c.key);
		var stale = new Gee.ArrayList<string> ();
		foreach (var k in positions.keys) if (!keys.contains (k)) stale.add (k);
		foreach (var k in stale) positions.unset (k);

		var placed = new Gee.ArrayList<OverviewCard> ();
		var unplaced = new Gee.ArrayList<OverviewCard> ();
		foreach (var c in cards) {
			if (positions.has_key (c.key)) placed.add (c);
			else unplaced.add (c);
		}
		// Bottom to top, as they were stacked.
		placed.sort ((a, b) => positions.get (a.key).z - positions.get (b.key).z);
		foreach (var c in placed) {
			var p = positions.get (c.key);
			fixed.put (c, p.x, p.y);
		}
		foreach (var c in unplaced) {
			var p = free_spot (c);
			p.z = top_z () + 1;
			positions.set (c.key, p);
			fixed.put (c, p.x, p.y);
		}
		if (unplaced.size > 0 || stale.size > 0) save_positions ();

		update_canvas_size ();
		empty_box.visible = cards.size == 0;
	}

	private int top_z () {
		int z = 0;
		foreach (var p in positions.values) z = int.max (z, p.z);
		return z;
	}

	private void save_positions () {
		if (nb == null) return;
		OverviewLayout.get_default ().save (nb, level, positions);
	}

	private int card_height (OverviewCard c) {
		return (c is OverviewFolderCard) ? FOLDER_H : NOTE_H;
	}

	private int columns () {
		var w = scroller.get_width ();
		if (w <= 0) w = 1000;
		return int.max (1, (w - PAD) / (CARD_W + GAP));
	}

	private bool overlaps (int x, int y, int w, int h) {
		foreach (var e in positions.entries) {
			var ow = CARD_W;
			var oh = e.key.has_prefix ("folder:") ? FOLDER_H : NOTE_H;
			if (x < e.value.x + ow + GAP / 2 && e.value.x < x + w + GAP / 2
			&&  y < e.value.y + oh + GAP / 2 && e.value.y < y + h + GAP / 2) return true;
		}
		return false;
	}

	// First spot, row by row on the column grid, where the card fits.
	private OverviewLayout.Pos free_spot (OverviewCard c) {
		var cols = columns ();
		var h = card_height (c);
		for (int y = PAD; y < 100000; y += GAP) {
			for (int col = 0; col < cols; col++) {
				var x = PAD + col * (CARD_W + GAP);
				if (!overlaps (x, y, CARD_W, h)) return new OverviewLayout.Pos (x, y);
			}
		}
		return new OverviewLayout.Pos (PAD, PAD);
	}

	// Tidy grid: folders first, then the notes, in the given order.
	public void arrange (string by) {
		if (nb == null) return;
		var folders = new Gee.ArrayList<OverviewCard> ();
		var notes = new Gee.ArrayList<OverviewCard> ();
		foreach (var c in cards) {
			if (c is OverviewFolderCard) folders.add (c);
			else notes.add (c);
		}
		if (by == "name") {
			folders.sort ((a, b) => ((OverviewFolderCard) a).folder.name.collate (((OverviewFolderCard) b).folder.name));
			notes.sort ((a, b) => ((OverviewNoteCard) a).note.name.collate (((OverviewNoteCard) b).note.name));
		} else {
			folders.sort ((a, b) => {
				var da = stats_for (((OverviewFolderCard) a).folder.rel_path).latest;
				var db = stats_for (((OverviewFolderCard) b).folder.rel_path).latest;
				if (da == null || db == null) return da == null ? (db == null ? 0 : 1) : -1;
				return db.compare (da);
			});
			notes.sort ((a, b) => ((OverviewNoteCard) b).note.time_modified.compare (((OverviewNoteCard) a).note.time_modified));
		}
		positions.clear ();
		var cols = columns ();
		var y = PAD;
		y = lay_out_row_major (folders, cols, y, FOLDER_H);
		if (folders.size > 0 && notes.size > 0) y += GAP;
		lay_out_row_major (notes, cols, y, NOTE_H);
		save_positions ();
		update_canvas_size ();
	}

	private int lay_out_row_major (Gee.List<OverviewCard> list, int cols, int y0, int h) {
		int i = 0;
		var y = y0;
		foreach (var c in list) {
			var col = i % cols;
			if (i > 0 && col == 0) y += h + GAP;
			var x = PAD + col * (CARD_W + GAP);
			positions.set (c.key, new OverviewLayout.Pos (x, y));
			fixed.move (c, x, y);
			i++;
		}
		return list.size > 0 ? y + h + GAP : y0;
	}

	private void update_canvas_size () {
		int w = 0, h = 0;
		foreach (var c in cards) {
			var p = positions.get (c.key);
			if (p == null) continue;
			w = int.max (w, p.x + CARD_W);
			h = int.max (h, p.y + card_height (c));
		}
		fixed.set_size_request (w + PAD * 4, h + PAD * 4);
	}

	private void build_header () {
		Gtk.Widget? c;
		while ((c = crumbs.get_first_child ()) != null) crumbs.remove (c);

		if (level == "") {
			var l = new Gtk.Label (_("Notebook")) { xalign = 0 };
			l.add_css_class ("dim-label");
			crumbs.append (l);
			title.label = nb.name;
		} else {
			crumbs.append (crumb (nb.name, ""));
			var parts = level.split ("/");
			var acc = "";
			for (int i = 0; i < parts.length - 1; i++) {
				acc = acc == "" ? parts[i] : @"$acc/$(parts[i])";
				crumbs.append (separator ());
				crumbs.append (crumb (parts[i], acc));
			}
			crumbs.append (separator ());
			title.label = parts[parts.length - 1];
		}

		int folders = 0, notes = 0;
		foreach (var f in nb.folders) if (parent_of (f) == level) folders++;
		if (nb.loaded_notes != null) {
			foreach (var n in nb.loaded_notes) if (is_inside (n.folder, level)) notes++;
		}
		var stat_parts = new string[] {};
		stat_parts += ngettext ("%d folder", "%d folders", folders).printf (folders);
		stat_parts += ngettext ("%d note", "%d notes", notes).printf (notes);
		stats_label.label = string.joinv (" · ", stat_parts);
	}

	private Gtk.Widget crumb (string text, string target) {
		var b = new Gtk.Button.with_label (text);
		b.add_css_class ("flat");
		b.add_css_class ("overview-crumb");
		b.clicked.connect (() => open_folder (target));
		return b;
	}

	private Gtk.Widget separator () {
		var l = new Gtk.Label ("›") { margin_start = 2, margin_end = 2 };
		l.add_css_class ("dim-label");
		return l;
	}

	/*
	 * Pointer: drag, click, menus
	 */

	// The top-most card under (x, y) of the canvas, if any.
	private OverviewCard? card_at (double x, double y, OverviewCard? except = null, bool folders_only = false) {
		for (var w = fixed.get_last_child (); w != null; w = w.get_prev_sibling ()) {
			var card = w as OverviewCard;
			if (card == null || card == except) continue;
			if (folders_only && !(card is OverviewFolderCard)) continue;
			var p = positions.get (card.key);
			if (p == null) continue;
			if (x >= p.x && x < p.x + CARD_W && y >= p.y && y < p.y + card_height (card)) return card;
		}
		return null;
	}

	private void on_drag_begin (Gtk.GestureDrag gesture, double x, double y) {
		drag_card = card_at (x, y);
		dragging = false;
		if (drag_card == null) {
			gesture.set_state (Gtk.EventSequenceState.DENIED);
			return;
		}
		var start = positions.get (drag_card.key);
		drag_start_x = start.x;
		drag_start_y = start.y;
		drag_press_x = x;
		drag_press_y = y;
		drag_card.grab_focus ();
	}

	private void on_drag_update (Gtk.GestureDrag gesture, double dx, double dy) {
		if (drag_card == null) return;
		if (!dragging) {
			if (dx * dx + dy * dy < 36) return;
			dragging = true;
			gesture.set_state (Gtk.EventSequenceState.CLAIMED);
			hide_preview ();
			// On top of the others while it moves.
			drag_card.insert_before (fixed, null);
			drag_card.add_css_class ("dragged");
		}
		var nx = double.max (0, drag_start_x + dx);
		var ny = double.max (0, drag_start_y + dy);
		fixed.move (drag_card, nx, ny);

		// A note over a folder: dropping it moves it there.
		OverviewFolderCard? target = null;
		if (drag_card is OverviewNoteCard) {
			target = card_at (drag_press_x + dx, drag_press_y + dy, drag_card, true) as OverviewFolderCard;
		}
		if (target != drop_folder) {
			if (drop_folder != null) drop_folder.remove_css_class ("drop-into");
			drop_folder = target;
			if (drop_folder != null) drop_folder.add_css_class ("drop-into");
		}
	}

	private void on_drag_end (Gtk.GestureDrag gesture, double dx, double dy) {
		var card = drag_card;
		drag_card = null;
		if (card == null) return;
		if (!dragging) {
			// A click.
			card.activate_card ();
			return;
		}
		dragging = false;
		card.remove_css_class ("dragged");
		var folder = drop_folder;
		if (drop_folder != null) {
			drop_folder.remove_css_class ("drop-into");
			drop_folder = null;
		}
		if (folder != null && card is OverviewNoteCard) {
			drop_into_folder (((OverviewNoteCard) card).note, folder.folder.rel_path);
			return;
		}
		var nx = (int) double.max (0, drag_start_x + dx);
		var ny = (int) double.max (0, drag_start_y + dy);
		place_card (card.key, nx, ny);
	}

	// Moves a card to (x, y) and saves the position (end of a drag).
	public void place_card (string key, int x, int y) {
		var card = card_for (key);
		if (card == null) return;
		x = (x + SNAP / 2) / SNAP * SNAP;
		y = (y + SNAP / 2) / SNAP * SNAP;
		fixed.move (card, x, y);
		// The moved card stays on top.
		card.insert_before (fixed, null);
		var old = positions.get (key);
		var z = (old != null && old.z == top_z ()) ? old.z : top_z () + 1;
		positions.set (key, new OverviewLayout.Pos (x, y, z));
		save_positions ();
		update_canvas_size ();
	}

	public void drop_into_folder (Note note, string folder) {
		if (note.folder == folder) {
			queue_refresh ();
			return;
		}
		positions.unset ("note:" + note.rel_path);
		save_positions ();
		window.try_move_note_to_folder (note, folder);
		queue_refresh ();
	}

	private void on_right_click (Gtk.GestureClick gesture, int n, double x, double y) {
		hide_preview ();
		var card = card_at (x, y);
		if (card != null) {
			card.show_menu ();
			return;
		}
		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
		var p = new Gtk.Popover () {
			child = box,
			has_arrow = true,
			autohide = true,
			position = Gtk.PositionType.BOTTOM,
		};
		Gdk.Rectangle at = { (int) x, (int) y, 1, 1 };
		p.pointing_to = at;
		p.add_css_class ("custom-popover-menu");
		var lvl = level;
		box.append (menu_button (p, _("New Note"), () => window.create_note_in_folder (lvl)));
		box.append (menu_button (p, _("New Folder…"), () => window.request_new_folder (lvl)));
		box.append (menu_button (p, _("Arrange by Last Edited"), () => arrange ("recent")));
		box.append (menu_button (p, _("Arrange by Name"), () => arrange ("name")));
		p.set_parent (fixed);
		p.closed.connect (() => p.unparent ());
		p.popup ();
	}

	/*
	 * Hover preview: drawn on the canvas itself (an overlay), next to the
	 * card, so it doesn't depend on popup windows.
	 */

	private bool in_widget (Gtk.Widget? w, double x, double y) {
		if (w == null) return false;
		Graphene.Rect bounds;
		if (!w.compute_bounds (canvas, out bounds)) return false;
		return x >= bounds.origin.x && x < bounds.origin.x + bounds.size.width
			&& y >= bounds.origin.y && y < bounds.origin.y + bounds.size.height;
	}

	// Pointer at (x, y) of the canvas; (-1, -1) when it left.
	public void hover_at (double x, double y) {
		if (dragging || drag_card != null) return;
		if (in_widget (sub_preview, x, y)) {
			// Rows crossed on the way here don't replace it.
			cancel_hide ();
			cancel_sub_hide ();
			if (sub_show_id != 0) { Source.remove (sub_show_id); sub_show_id = 0; }
			sub_hover_note = sub_note;
			return;
		}
		if (in_widget (preview, x, y)) {
			cancel_hide ();
			hover_preview_row (x, y);
			return;
		}
		var card = x < 0 ? null : card_at (x, y);
		if (card == hover_card) {
			if (card != null && card == preview_card) cancel_hide ();
			return;
		}
		hover_card = card;
		if (show_id != 0) { Source.remove (show_id); show_id = 0; }
		if (preview != null) schedule_hide ();
		if (card != null) {
			show_id = Timeout.add (preview == null ? 450 : 150, () => {
				show_id = 0;
				if (hover_card != null) show_preview (hover_card);
				return Source.REMOVE;
			});
		}
	}

	// The pointer is over the folder preview: a note row under it gets its
	// own preview next to the folder preview.
	private void hover_preview_row (double x, double y) {
		OverviewPreviewRow? row = null;
		for (var w = canvas.pick (x, y, Gtk.PickFlags.DEFAULT); w != null && w != canvas; w = w.parent) {
			row = w as OverviewPreviewRow;
			if (row != null) break;
		}
		var note = row != null ? row.note : null;
		if (note == sub_hover_note) {
			if (note != null && note == sub_note) cancel_sub_hide ();
			return;
		}
		sub_hover_note = note;
		if (sub_show_id != 0) { Source.remove (sub_show_id); sub_show_id = 0; }
		if (sub_preview != null) schedule_sub_hide ();
		if (note != null) {
			var r = row;
			sub_show_id = Timeout.add (sub_preview == null ? 300 : 150, () => {
				sub_show_id = 0;
				if (sub_hover_note == note) show_sub_preview (r, note);
				return Source.REMOVE;
			});
		}
	}

	private void cancel_sub_hide () {
		if (sub_hide_id != 0) { Source.remove (sub_hide_id); sub_hide_id = 0; }
	}

	private void schedule_sub_hide () {
		if (sub_hide_id != 0) return;
		sub_hide_id = Timeout.add (250, () => {
			sub_hide_id = 0;
			hide_sub_preview ();
			return Source.REMOVE;
		});
	}

	private void show_sub_preview (Gtk.Widget row, Note note) {
		hide_sub_preview ();
		if (preview == null) return;
		Graphene.Rect pb, rb;
		var ok_p = preview.compute_bounds (canvas, out pb);
		var ok_r = row.compute_bounds (canvas, out rb);
		if (!ok_p || !ok_r) return;
		var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
			halign = Gtk.Align.START,
			valign = Gtk.Align.START,
		};
		frame.add_css_class ("overview-preview");
		frame.append (note_preview (note));
		int min_w, nat_w, min_h, nat_h, b1, b2;
		frame.measure (Gtk.Orientation.HORIZONTAL, -1, out min_w, out nat_w, out b1, out b2);
		frame.measure (Gtk.Orientation.VERTICAL, nat_w, out min_h, out nat_h, out b1, out b2);
		// Beside the folder preview (right, else left); if neither side
		// has room, under it.
		var cw = canvas.get_width ();
		var top = (int) scroller.vadjustment.value + 8;
		var bottom = (int) (scroller.vadjustment.value + scroller.get_height ()) - 8;
		int x, y;
		var right = (int) (pb.origin.x + pb.size.width) + 6;
		var left = (int) pb.origin.x - nat_w - 6;
		if (right + nat_w <= cw || left >= 0) {
			x = right + nat_w <= cw ? right : left;
			y = (int) rb.origin.y - 12;
			if (y + nat_h > bottom) y = bottom - nat_h;
		} else {
			x = int.min ((int) pb.origin.x, int.max (0, cw - nat_w));
			y = (int) (pb.origin.y + pb.size.height) + 6;
		}
		y = int.max (y, top);
		frame.margin_start = x;
		frame.margin_top = y;
		canvas.add_overlay (frame);
		sub_preview = frame;
		sub_note = note;
	}

	private void hide_sub_preview () {
		cancel_sub_hide ();
		if (sub_preview != null) {
			canvas.remove_overlay (sub_preview);
			sub_preview = null;
		}
		sub_note = null;
	}

	private void cancel_hide () {
		if (hide_id != 0) { Source.remove (hide_id); hide_id = 0; }
	}

	private void schedule_hide () {
		if (hide_id != 0) return;
		hide_id = Timeout.add (250, () => {
			hide_id = 0;
			hide_preview ();
			return Source.REMOVE;
		});
	}

	public void show_preview (OverviewCard card) {
		hide_preview ();
		var content = card.build_preview ();
		var frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
			halign = Gtk.Align.START,
			valign = Gtk.Align.START,
		};
		frame.add_css_class ("overview-preview");
		frame.append (content);

		// Right of the card if it fits, else left; kept inside the canvas.
		var pos = positions.get (card.key);
		if (pos == null) return;
		double cx = pos.x, cy = pos.y;
		int min_w, nat_w, min_h, nat_h, b1, b2;
		frame.measure (Gtk.Orientation.HORIZONTAL, -1, out min_w, out nat_w, out b1, out b2);
		frame.measure (Gtk.Orientation.VERTICAL, nat_w, out min_h, out nat_h, out b1, out b2);
		var cw = canvas.get_width ();
		var ch = int.max (canvas.get_height (), (int) scroller.vadjustment.value + scroller.get_height ());
		var x = (int) cx + CARD_W + 12;
		if (x + nat_w > cw) x = (int) cx - nat_w - 12;
		if (x < 0) x = int.max (0, cw - nat_w);
		var visible_bottom = (int) (scroller.vadjustment.value + scroller.get_height ());
		var y = (int) cy;
		if (y + nat_h > visible_bottom) y = visible_bottom - nat_h - 8;
		y = int.max (y, (int) scroller.vadjustment.value + 8);
		y = int.min (y, int.max (0, ch - nat_h));
		frame.margin_start = x;
		frame.margin_top = y;

		canvas.add_overlay (frame);
		preview = frame;
		preview_card = card;
		card.add_css_class ("previewed");
	}

	public void hide_preview () {
		hide_sub_preview ();
		sub_hover_note = null;
		if (sub_show_id != 0) { Source.remove (sub_show_id); sub_show_id = 0; }
		cancel_hide ();
		if (show_id != 0) { Source.remove (show_id); show_id = 0; }
		if (preview != null) {
			canvas.remove_overlay (preview);
			preview = null;
		}
		if (preview_card != null) {
			preview_card.remove_css_class ("previewed");
			preview_card = null;
		}
	}

	/*
	 * Actions
	 */

	public void open_folder (string folder) {
		hide_preview ();
		var model = window.window_model;
		model.current_folder = folder;
		model.expand_folder (folder);
		refresh ();
	}

	public void open_note (Note note) {
		hide_preview ();
		window.window_model.select_note (note);
		window.navigate_to_edit_view ();
	}

	/*
	 * Self-test hooks
	 */

	public int folder_card_count {
		get { int n = 0; foreach (var c in cards) if (c is OverviewFolderCard) n++; return n; }
	}
	public int note_card_count {
		get { int n = 0; foreach (var c in cards) if (c is OverviewNoteCard) n++; return n; }
	}
	public string title_text { get { return title.label; } }
	public bool preview_visible { get { return preview != null && preview.get_mapped (); } }
	public bool note_in_folder_preview_visible { get { return sub_preview != null && sub_preview.get_mapped (); } }

	// Moves the pointer onto the n-th note row of the folder preview.
	public void simulate_hover_preview_note (int n) {
		if (preview == null) return;
		var rows = new Gee.ArrayList<Gtk.Widget> ();
		collect_note_rows (preview, rows);
		if (n >= rows.size) return;
		Graphene.Rect b;
		if (!rows[n].compute_bounds (canvas, out b)) return;
		hover_at (b.origin.x + b.size.width / 2, b.origin.y + b.size.height / 2);
	}

	private void collect_note_rows (Gtk.Widget w, Gee.List<Gtk.Widget> rows) {
		var row = w as OverviewPreviewRow;
		if (row != null && row.note != null) rows.add (row);
		for (var c = w.get_first_child (); c != null; c = c.get_next_sibling ()) collect_note_rows (c, rows);
	}
	public Gtk.Widget? preview_widget { get { return preview; } }
	public string layout_file { owned get { return OverviewLayout.get_default ().path; } }

	public OverviewCard? card_for (string key) {
		foreach (var c in cards) if (c.key == key) return c;
		return null;
	}

	// Canvas position of a card, or (-1, -1).
	public void position_of (string key, out int x, out int y) {
		x = -1;
		y = -1;
		var p = positions.get (key);
		if (p == null || card_for (key) == null) return;
		x = p.x;
		y = p.y;
	}

	// Runs the real drag handlers: press on the card, move by (dx, dy), release.
	public void simulate_drag (string key, double dx, double dy) {
		int x, y;
		position_of (key, out x, out y);
		if (x < 0) return;
		var gesture = new Gtk.GestureDrag ();
		on_drag_begin (gesture, x + 20, y + 20);
		on_drag_update (gesture, dx / 2, dy / 2);
		on_drag_update (gesture, dx, dy);
		on_drag_end (gesture, dx, dy);
	}

	// Moves the pointer to the middle of a card (real hover handler).
	public void simulate_hover (string key) {
		int x, y;
		position_of (key, out x, out y);
		if (x < 0) return;
		hover_at (x + CARD_W / 2, y + 30);
	}
}


[GtkTemplate (ui = "/io/github/ronaldomafra/DevNotes/toolbar.ui")]
public class Folio.Toolbar : Gtk.Box {

	public const string POSITION_FLOATING = "floating";
	public const string POSITION_TOP = "top";
	public const string POSITION_BOTTOM = "bottom";
	public const string POSITION_LEFT = "left";
	public const string POSITION_RIGHT = "right";

	// Kept for compatibility with Folio.Window: the toolbar no longer has a
	// "compact" variant (it scrolls instead), so it is never compacted.
	public bool compacted {
		get { return false; }
	}

	public int heading_i { get; set; }

	public bool cheatsheet_enabled { get; set; }

	// Current placement, one of the POSITION_* constants.
	public string placement { get; private set; default = POSITION_FLOATING; }

	public bool floating {
		get { return placement == POSITION_FLOATING; }
	}

	// True while one of the toolbar's popovers is open.
	public bool popover_open { get; private set; default = false; }

	public signal void heading_i_changed (int i);
	public signal void reset_position_requested ();

	[GtkChild] public unowned Gtk.Box drag_handle;
	[GtkChild] unowned Gtk.ScrolledWindow scroller;
	[GtkChild] unowned Gtk.Box bar;
	[GtkChild] unowned Gtk.Box fixed_bar;
	[GtkChild] unowned Gtk.Box spacer;
	[GtkChild] unowned Gtk.MenuButton heading_button;
	[GtkChild] unowned Gtk.Popover heading_popover;
	[GtkChild] unowned Gtk.Box heading_box;
	[GtkChild] unowned Gtk.MenuButton width_button;
	[GtkChild] unowned Gtk.Popover width_popover;
	[GtkChild] unowned Gtk.CheckButton limit_width_check;
	[GtkChild] unowned Gtk.Scale width_scale;
	[GtkChild] unowned Gtk.Scale margin_scale;
	[GtkChild] unowned Gtk.MenuButton position_button;
	[GtkChild] unowned Gtk.Popover position_popover;
	[GtkChild] unowned Gtk.CheckButton pos_floating;
	[GtkChild] unowned Gtk.CheckButton pos_top;
	[GtkChild] unowned Gtk.CheckButton pos_bottom;
	[GtkChild] unowned Gtk.CheckButton pos_left;
	[GtkChild] unowned Gtk.CheckButton pos_right;
	[GtkChild] unowned Gtk.Scale opacity_scale;
	[GtkChild] unowned Gtk.Button reset_position_button;
	[GtkChild] unowned Gtk.ToggleButton preview_button;

	private Settings settings;
	private bool syncing = false;
	private Gtk.Button[] heading_buttons = {};

	private const int DEFAULT_LIMITED_WIDTH = 720;

	construct {
		settings = new Settings (Config.APP_ID);
		settings.bind ("cheatsheet-enabled", this, "cheatsheet-enabled", SettingsBindFlags.DEFAULT);
		settings.bind ("mermaid-preview", preview_button, "active", SettingsBindFlags.DEFAULT);

		build_heading_popover ();
		notify["heading-i"].connect (update_heading_label);
		update_heading_label ();

		// Text width / margins popover.
		width_popover.show.connect (sync_width_controls);
		limit_width_check.toggled.connect (on_width_controls_changed);
		width_scale.value_changed.connect (on_width_controls_changed);
		margin_scale.value_changed.connect (() => {
			if (syncing) return;
			settings.set_int ("note-side-margin", (int) margin_scale.get_value ());
		});

		// Position popover.
		position_popover.show.connect (sync_position_controls);
		pos_floating.toggled.connect (on_position_controls_changed);
		pos_top.toggled.connect (on_position_controls_changed);
		pos_bottom.toggled.connect (on_position_controls_changed);
		pos_left.toggled.connect (on_position_controls_changed);
		pos_right.toggled.connect (on_position_controls_changed);
		opacity_scale.value_changed.connect (() => {
			if (syncing) return;
			settings.set_double ("toolbar-opacity", opacity_scale.get_value ());
		});
		reset_position_button.clicked.connect (() => {
			settings.set_int ("toolbar-float-x", -1);
			settings.set_int ("toolbar-float-y", -1);
			reset_position_requested ();
			position_popover.popdown ();
		});

		foreach (var popover in new Gtk.Popover[] { heading_popover, width_popover, position_popover }) {
			popover.show.connect (update_popover_open);
			popover.closed.connect (update_popover_open);
		}

		apply_placement (settings.get_string ("toolbar-position"));
	}

	private void update_popover_open () {
		popover_open = heading_popover.visible || width_popover.visible || position_popover.visible;
	}

	private void build_heading_popover () {
		string[] labels = {
			_("Plain Text"),
			_("Heading 1"),
			_("Heading 2"),
			_("Heading 3"),
			_("Heading 4"),
			_("Heading 5"),
			_("Heading 6"),
		};
		for (int i = 0; i < labels.length; i++) {
			var label = new Gtk.Label (labels[i]) { xalign = 0 };
			if (i > 0) label.add_css_class (@"heading-preview-$i");
			var button = new Gtk.Button () { child = label };
			button.add_css_class ("flat");
			int level = i;
			button.clicked.connect (() => {
				heading_popover.popdown ();
				heading_i_changed (level);
			});
			heading_box.append (button);
			heading_buttons += button;
		}
	}

	private void update_heading_label () {
		heading_button.label = heading_i <= 0 ? "¶" : @"H$heading_i";
		for (int i = 0; i < heading_buttons.length; i++) {
			if (i == heading_i)
				heading_buttons[i].add_css_class ("current");
			else
				heading_buttons[i].remove_css_class ("current");
		}
	}

	private void sync_width_controls () {
		syncing = true;
		var w = settings.get_int ("note-max-width");
		limit_width_check.active = w != -1;
		width_scale.set_value (w == -1 ? DEFAULT_LIMITED_WIDTH : w);
		width_scale.sensitive = w != -1;
		margin_scale.set_value (settings.get_int ("note-side-margin"));
		syncing = false;
	}

	private void on_width_controls_changed () {
		if (syncing) return;
		width_scale.sensitive = limit_width_check.active;
		settings.set_int ("note-max-width", limit_width_check.active ? (int) width_scale.get_value () : -1);
	}

	private void sync_position_controls () {
		syncing = true;
		pos_floating.active = placement == POSITION_FLOATING;
		pos_top.active = placement == POSITION_TOP;
		pos_bottom.active = placement == POSITION_BOTTOM;
		pos_left.active = placement == POSITION_LEFT;
		pos_right.active = placement == POSITION_RIGHT;
		opacity_scale.set_value (settings.get_double ("toolbar-opacity"));
		syncing = false;
	}

	private void on_position_controls_changed () {
		if (syncing) return;
		string p;
		if (pos_top.active) p = POSITION_TOP;
		else if (pos_bottom.active) p = POSITION_BOTTOM;
		else if (pos_left.active) p = POSITION_LEFT;
		else if (pos_right.active) p = POSITION_RIGHT;
		else p = POSITION_FLOATING;
		if (p != placement) {
			position_popover.popdown ();
			settings.set_string ("toolbar-position", p);
		}
	}

	// Applies a placement: orientation, styling, handle and popover directions.
	// The actual re-parenting is done by Folio.EditView.
	public void apply_placement (string p) {
		switch (p) {
			case POSITION_TOP:
			case POSITION_BOTTOM:
			case POSITION_LEFT:
			case POSITION_RIGHT:
				placement = p;
				break;
			default:
				placement = POSITION_FLOATING;
				break;
		}

		var vertical = placement == POSITION_LEFT || placement == POSITION_RIGHT;
		var o = vertical ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
		var cross = vertical ? Gtk.Orientation.HORIZONTAL : Gtk.Orientation.VERTICAL;

		orientation = o;
		bar.orientation = o;
		fixed_bar.orientation = o;
		foreach (var box in new Gtk.Box[] { bar, fixed_bar }) {
			for (var child = box.get_first_child (); child != null; child = child.get_next_sibling ()) {
				if (child is Gtk.Separator) ((Gtk.Separator) child).orientation = cross;
			}
		}

		scroller.hscrollbar_policy = vertical ? Gtk.PolicyType.NEVER : Gtk.PolicyType.AUTOMATIC;
		scroller.vscrollbar_policy = vertical ? Gtk.PolicyType.AUTOMATIC : Gtk.PolicyType.NEVER;

		drag_handle.visible = floating;
		spacer.visible = !floating;

		remove_css_class ("floating");
		remove_css_class ("docked");
		remove_css_class ("docked-top");
		remove_css_class ("docked-bottom");
		remove_css_class ("docked-left");
		remove_css_class ("docked-right");
		if (floating) {
			add_css_class ("floating");
		} else {
			add_css_class ("docked");
			add_css_class (@"docked-$placement");
		}

		Gtk.ArrowType dir;
		switch (placement) {
			case POSITION_TOP: dir = Gtk.ArrowType.DOWN; break;
			case POSITION_LEFT: dir = Gtk.ArrowType.RIGHT; break;
			case POSITION_RIGHT: dir = Gtk.ArrowType.LEFT; break;
			default: dir = Gtk.ArrowType.UP; break;
		}
		heading_button.direction = dir;
		width_button.direction = dir;
		position_button.direction = dir;
	}

	// Kept for compatibility: the toolbar scrolls when it doesn't fit.
	public void resize_toolbar () {
	}
}


[GtkTemplate (ui = "/io/github/ronaldomafra/DevNotes/edit_view.ui")]
public class Folio.EditView : Gtk.Box {

	public bool toolbar_enabled { get; set; }

	public bool is_editable { get; set; }

	public int scale { get; set; default = 100; }

	public bool text_mode {
		set {
			markdown_view.text_mode = value;
			is_text_mode = value;
			schedule_preview_update (0);
		}
	}

	public const int MIN_SCALE = 10;
	public const int MAX_SCALE = 600;

	public Gdk.RGBA theme_color {
		get { return markdown_view.theme_color; }
		set {
			markdown_view.theme_color = value;
		}
	}

	public Gtk.TextBuffer buffer {
		get { return markdown_view.buffer; }
		set {
			if (markdown_view.buffer != null) markdown_view.buffer.changed.disconnect (on_buffer_changed_for_reader);
			markdown_view.buffer = value;
			// A note reloaded from disk while being read is drawn again.
			if (value != null) value.changed.connect (on_buffer_changed_for_reader);
			// Another note while reading: draw it (the mode itself didn't change).
			if (reading) render_reader ();
			Gtk.TextIter start;
			markdown_view.buffer.get_start_iter (out start);
			markdown_view.buffer.place_cursor (start);
		}
	}

	private void on_buffer_changed_for_reader () {
		if (reading) render_reader ();
	}

	public GtkMarkdown.View markdown { get { return markdown_view; } }

	public Toolbar toolbar;
	[GtkChild] unowned GtkMarkdown.View markdown_view;
	[GtkChild] public unowned Gtk.ScrolledWindow scrolled_window;
	[GtkChild] unowned Gtk.Overlay overlay;
	[GtkChild] unowned Gtk.Box dock_top;
	[GtkChild] unowned Gtk.Box dock_bottom;
	[GtkChild] unowned Gtk.Box dock_left;
	[GtkChild] unowned Gtk.Box dock_right;
	[GtkChild] unowned Gtk.Paned preview_paned;
	[GtkChild] unowned Gtk.Box preview_box;
	[GtkChild] unowned Gtk.Box preview_container;
	[GtkChild] unowned Gtk.Button preview_close_button;

	// Mermaid preview (a WebKit view created the first time it's needed).
	private WebKit.WebView? preview_web = null;
	private bool preview_ready = false;
	private bool preview_dark = false;
	private bool is_text_mode = false;
	private uint preview_update_source = 0;
	private uint preview_width_source = 0;
	private bool preview_positioning = false;
	private int[] block_starts = {};
	private int[] block_ends = {};
	// Per preview item: "" for a ```mermaid block, else the link of a
	// .drawio.svg / .excalidraw.svg image as written in the note.
	private string[] item_images = {};
	// Image path → "mtime|data URI", so unchanged drawings aren't re-read.
	private Gee.HashMap<string, string> image_cache = new Gee.HashMap<string, string> ();
	private int preview_active = -2;
	private Gtk.TextBuffer? watched_buffer = null;
	private ulong buffer_changed_handler = 0;

	// Height of the (overlaid) header bar of the edit view.
	private const int HEADER_HEIGHT = 47;
	// Minimum distance between the floating toolbar and the editor's edges.
	private const int FLOAT_EDGE = 8;

	// Floating toolbar position (overlay coordinates, -1 = default).
	private int float_x = -1;
	private int float_y = -1;
	// Position actually used in the last allocation (after clamping).
	private int float_alloc_x = 0;
	private int float_alloc_y = 0;
	private int drag_start_x = 0;
	private int drag_start_y = 0;
	private Gtk.GestureDrag toolbar_drag;
	private bool toolbar_hovered = false;
	private bool toolbar_dragging = false;
	private Adw.TimedAnimation? opacity_animation = null;

	private Adw.ToastOverlay toast_overlay = null;
	private Gtk.CssProvider note_font_provider = new Gtk.CssProvider ();
	private Gtk.CssProvider font_scale_provider = new Gtk.CssProvider ();
	private Gtk.GestureClick click_controller;
	private Settings settings;
	private Gtk.EventControllerScroll scroll_controller;
	private GtkMarkdown.ListIndenter list_indenter;

	construct {
		settings = new Settings (Config.APP_ID);

		toolbar = new Toolbar () {
			hexpand = false,
			vexpand = false,
		};
		setup_toolbar ();
		set_side_margin (settings.get_int ("note-side-margin"));
		settings.changed["note-side-margin"].connect (() => set_side_margin (settings.get_int ("note-side-margin")));

		setup_preview ();

		set_note_font (settings.get_string ("note-font"), settings.get_string ("line-spacing"));
 		set_max_width (settings.get_int ("note-max-width"));
		markdown_view.set_show_line_numbers (settings.get_boolean ("show-line-numbers"));

		markdown_view.notify["text-mode"].connect (update_toolbar_visibility);

		markdown_view.notify["buffer"].connect (on_buffer_change);
		toolbar.heading_i_changed.connect (on_heading_i_changed);

		click_controller = new Gtk.GestureClick () {
			button = Gdk.BUTTON_PRIMARY
		};

		click_controller.released.connect (click_controller_released);

		markdown_view.add_controller (click_controller);

		scrolled_window.get_vscrollbar ().margin_top = 48;

		list_indenter = new GtkMarkdown.ListIndenter ();
		markdown_view.indenter = list_indenter;

		var tab_controller = new Gtk.EventControllerKey ();
		tab_controller.propagation_phase = Gtk.PropagationPhase.CAPTURE;
		tab_controller.key_pressed.connect ((keyval, keycode, state) => {
			if (!list_indenter.automatic_lists) return false;
			if ((state & (Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) != 0) return false;
			if (keyval == Gdk.Key.Tab) return markdown_view.try_indent_empty_list_item ();
			if (keyval == Gdk.Key.BackSpace) return markdown_view.try_outdent_empty_list_item ();
			return false;
		});
		markdown_view.add_controller (tab_controller);

		settings.bind ("automatic-lists", list_indenter, "automatic-lists", SettingsBindFlags.DEFAULT);
		settings.bind ("toolbar-enabled", this, "toolbar-enabled", SettingsBindFlags.DEFAULT);
		settings.bind ("url-detection-level", markdown_view, "url-detection-level", SettingsBindFlags.DEFAULT);
		settings.changed["note-font"].connect (on_settings_line_spacing_changed);
		settings.changed["line-spacing"].connect (on_settings_line_spacing_changed);
		settings.changed["note-max-width"].connect (on_settings_note_max_width_change);

		var window_state = new Settings (@"$(Config.APP_ID).WindowState");
		var prefs_scale = window_state.get_int ("text-scale");
		scale = prefs_scale;
		window_state.bind ("text-scale", this, "scale", SettingsBindFlags.DEFAULT);

		notify["toolbar-enabled"].connect (update_toolbar_visibility);
		notify["is-editable"].connect (on_is_editable_changed);
		update_toolbar_visibility ();

		notify["scale"].connect(set_font_scale);

		scroll_controller = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.DISCRETE | Gtk.EventControllerScrollFlags.VERTICAL);
		scroll_controller.scroll.connect (on_scroll_controller_change);
		markdown_view.add_controller (scroll_controller);
	}

	private void on_is_editable_changed () {
		update_toolbar_visibility ();
		markdown_view.sensitive = is_editable;
	}

	/*
	 * Linked folders: their notes are read-only until the user allows editing.
	 */

	public signal void link_edit_requested (LinkedFolder link);

	private Adw.Banner? link_banner = null;
	private LinkedFolder? shown_link = null;

	// True while the open note is in a linked folder the user hasn't allowed
	// to edit: no typing, no toolbar, no new drawings.
	public bool link_locked {
		get { return shown_link != null && !shown_link.editable; }
	}

	public void set_link (LinkedFolder? link) {
		shown_link = link;
		if (link_banner == null) {
			// Below the header bar, which floats over the top of the editor.
			link_banner = new Adw.Banner ("") { button_label = _("Allow Editing"), margin_top = HEADER_HEIGHT };
			link_banner.button_clicked.connect (() => {
				if (shown_link != null) link_edit_requested (shown_link);
			});
			insert_child_after (link_banner, null);
		}
		var locked = link_locked;
		if (link != null) {
			link_banner.title = locked
				? _("Linked folder “%s” — read-only. The file is in %s").printf (link.name, link.source)
				: _("Linked folder “%s” — editing allowed until Dev Notes closes").printf (link.name);
			link_banner.button_label = locked ? _("Allow Editing") : null;
		}
		// Hidden (no space, no margin) for ordinary notes.
		link_banner.visible = link != null;
		link_banner.revealed = link != null;
		markdown_view.editable = !locked;
		update_toolbar_visibility ();
	}

	private bool refuse_if_link_locked () {
		if (!link_locked) return false;
		toast (_("This note is in a linked folder: allow editing first"));
		return true;
	}

	private bool on_scroll_controller_change (double dx, double dy) {
		var state = scroll_controller.get_current_event_state ();
		if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
			if (dy < 0)
				zoom_in ();
			else zoom_out ();
			return true;
		}
		return false;
	}

	private void on_buffer_change () {
		markdown_view.buffer.notify["cursor-position"].connect (on_buffer_and_cursor_position_change);

		if (watched_buffer != null && buffer_changed_handler != 0) {
			watched_buffer.disconnect (buffer_changed_handler);
		}
		watched_buffer = markdown_view.buffer;
		buffer_changed_handler = watched_buffer.changed.connect (on_buffer_text_changed);
		preview_active = -2;
		schedule_preview_update (0);
	}

	private void on_buffer_text_changed () {
		schedule_preview_update (300);
	}

	private void on_buffer_and_cursor_position_change () {
		var ins = markdown_view.buffer.get_insert ();
		Gtk.TextIter cur;
		markdown_view.buffer.get_iter_at_mark (out cur, ins);
		toolbar.heading_i = (int) markdown_view.get_title_level (cur.get_line ());
		update_preview_active (cur.get_line ());
	}

	private void on_heading_i_changed (int i) {
		var ins = markdown_view.buffer.get_insert ();
		Gtk.TextIter cur;
		markdown_view.buffer.get_iter_at_mark (out cur, ins);
		markdown_view.set_title_level (cur.get_line (), i);
	}

	private void click_controller_released () {
		var state = click_controller.get_current_event_state ();
		if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
			var ins = markdown_view.buffer.get_insert ();
			Gtk.TextIter cur;
			markdown_view.buffer.get_iter_at_mark (out cur, ins);
			var text_tag_url = markdown_view.buffer.tag_table.lookup ("markdown-link");

			if (cur.has_tag (text_tag_url)) {
				Gtk.TextIter start_url, end_url;
				string url_text = "";
				if (!markdown_view.check_if_in_link (markdown_view, out url_text)) {
					start_url = cur;
					end_url = cur;
					start_url.backward_to_tag_toggle (text_tag_url);
					end_url.forward_to_tag_toggle (text_tag_url);

					url_text = markdown_view.buffer.get_slice (start_url, end_url, true);
					url_text = url_text.chomp ().chug ();

					//var last_one = url_text.substring (-1, 1);
					var last_two = url_text.substring (-2, 2);

					// Strip off any markdown formatting tags from the end of the url.
					if (last_two == "**" || last_two == "__" || last_two == "~~" || last_two == "==") {
						url_text = url_text.substring (0, url_text.length - 2);
					}
					if (last_two == "*" || last_two == "_") {
						url_text = url_text.substring (0, url_text.length - 1);
					}
				}

				// Check to see if we have an e-mail link to open.
				// check_if_email_link will validate a real url for us.
				if (markdown_view.check_if_email_link (url_text)) {
					if (!url_text.contains ("://"))
						url_text = "mailto:" + url_text;

					try {
						GLib.AppInfo.launch_default_for_uri (url_text, null);
					} catch (Error e) {
						toast (Strings.COULDNT_FIND_APP_TO_HANDLE_URIS);
					}
				} else if ( ( url_text.substring (0,2) == "./" ) ||
					( url_text.substring (0, 3) == "../" ) ||
					( url_text.down ().substring (0, 9) == "file://./" ) ||
					( url_text.down ().substring (0, 10) == "file://../" )
					) {
					if (url_text.down ().substring (0, 7) == "file://" ) {
						url_text = url_text.substring (7, -1);
					}
					var window = (Folio.Window)get_ancestor (typeof (Folio.Window));
					var app = (Folio.Application)window.get_application ();
					var window_model = app.window_model;
					// Is this a link to another note in the current notebook?
					if ( ( url_text[0] == '.' && url_text[1] == '/' ) ) {
						url_text = window_model.notebook.name + url_text.substring (1, -1);
					}
					// Is this a link to another note in another notebook?
					if ( ( url_text[0] == '.' && url_text[1] == '.' && url_text[2] == '/' ) ) {
						url_text = url_text.substring (3, -1);
					}
					// Trim off the .md extension if it exists.
					if (url_text.substring (-3, -1) == ".md") {
						url_text = url_text.substring (0, url_text.length - 3);
					}
					// Try and get the note object.
					var note = window_model.try_get_note_from_path (url_text);
					if (note != null)
						window_model.open_note_in_notebook (note);
					else
						toast ("Failed to find note!");
				}
				else {
					// Since it wasn't an e-mail address, check to see if we have a valid url
					// to open.  check_if_bare_link will validate a real url for us.
					if (markdown_view.check_if_bare_link (url_text)) {
						// If it's bare, add in http by default.
						if (!url_text.contains ("://"))
							url_text = "http://" + url_text;
						try {
							GLib.AppInfo.launch_default_for_uri (url_text, null);
						} catch (Error e) {
							toast (Strings.COULDNT_FIND_APP_TO_HANDLE_URIS);
						}
					} else {
						toast (Strings.COULDNT_FIND_APP_TO_HANDLE_URIS);
					}
				}
			}
		}
	}

	private void on_settings_line_spacing_changed () {
		setup_preview ();

		set_note_font (settings.get_string ("note-font"), settings.get_string ("line-spacing"));
	}

	private void on_settings_note_max_width_change () {
		set_max_width (settings.get_int ("note-max-width"));
	}

	public void resize_toolbar () {
		toolbar.resize_toolbar ();
	}

	private void toast (string text) {
		if (toast_overlay == null) {
			toast_overlay = (Adw.ToastOverlay)get_ancestor (typeof (Adw.ToastOverlay));
		}
		var toast = new Adw.Toast (text);
		toast_overlay.add_toast (toast);
	}

	public void zoom_in () {
		var new_scale = scale + 10;
		if (new_scale <= MAX_SCALE)
			scale = new_scale;
	}

	public void zoom_out () {
		var new_scale = scale - 10;
		if (new_scale >= MIN_SCALE)
			scale = new_scale;
	}

	public void on_dark_changed (bool dark) {
		markdown_view.dark = dark;
		preview_dark = dark;
		schedule_preview_update (0);
		if (reading) render_reader ();
	}

	/*
	 * Reading mode: the note drawn as a page (tables, links, images, Mermaid,
	 * drawings) by marked.js in a WebView. Double-click edits at that spot.
	 */

	public signal void reading_changed ();
	public signal void open_link_requested (string uri);
	// Self-test: tables drawn in the last rendering.
	public signal void reader_rendered (int tables);

	private WebKit.WebView? reader_web = null;
	private bool reader_ready = false;
	private string reader_font = "";
	private string reader_size = "";
	private uint reader_source = 0;
	private bool _reading = false;

	public bool reading {
		get { return _reading; }
		set {
			if (_reading == value) return;
			_reading = value;
			if (value) ensure_reader ();
			if (reader_web != null) reader_web.visible = value;
			scrolled_window.visible = !value;
			update_toolbar_visibility ();
			schedule_preview_update (0);
			if (value) render_reader ();
			else markdown_view.grab_focus ();
			reading_changed ();
		}
	}

	private void ensure_reader () {
		if (reader_web != null) return;
		reader_web = new WebKit.WebView ();
		reader_web.hexpand = true;
		reader_web.vexpand = true;
		reader_web.visible = false;
		if (Environment.get_variable ("DEVNOTES_SELFTEST") != null)
			reader_web.get_settings ().enable_write_console_messages_to_stdout = true;
		var transparent = Gdk.RGBA ();
		transparent.parse ("rgba(0,0,0,0)");
		reader_web.set_background_color (transparent);
		reader_web.get_settings ().enable_back_forward_navigation_gestures = false;
		notify["scale"].connect (() => { if (reading) render_reader (); });
		// The page asks the app to follow links; WebKit never navigates.
		reader_web.decide_policy.connect ((decision, type) => {
			if (type == WebKit.PolicyDecisionType.NEW_WINDOW_ACTION) {
				decision.ignore ();
				return true;
			}
			if (type == WebKit.PolicyDecisionType.NAVIGATION_ACTION) {
				var nav = ((WebKit.NavigationPolicyDecision) decision).navigation_action;
				if (nav.get_navigation_type () != WebKit.NavigationType.OTHER) {
					decision.ignore ();
					return true;
				}
			}
			return false;
		});

		var manager = reader_web.get_user_content_manager ();
		manager.register_script_message_handler ("devnotes", null);
		manager.script_message_received["devnotes"].connect (on_reader_message);
		var base_path = "/io/github/ronaldomafra/DevNotes/mermaid/";
		try {
			foreach (var js in new string[] { "marked.min.js", "mermaid.min.js" }) {
				var data = resources_lookup_data (base_path + js, ResourceLookupFlags.NONE);
				manager.add_script (new WebKit.UserScript ((string) data.get_data (),
					WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.START, null, null));
			}
			var page = (string) resources_lookup_data (base_path + "reader.html", ResourceLookupFlags.NONE).get_data ();
			// Only our script runs in the page (see its Content-Security-Policy).
			page = page.replace ("@NONCE@", Uuid.string_random ().replace ("-", ""));
			overlay.add_overlay (reader_web);
			// file:/// base: images and drawings next to the note load from disk.
			reader_web.load_html (page, "file:///");
		} catch (Error e) {
			warning ("Reading mode unavailable: %s", e.message);
		}
	}

	private void on_reader_message (JSC.Value value) {
		var msg = value.to_string ();
		if (msg == "ready") {
			reader_ready = true;
			render_reader ();
			return;
		}
		var colon = msg.index_of_char (':');
		if (colon < 0) return;
		var kind = msg.substring (0, colon);
		var arg = msg.substring (colon + 1);
		switch (kind) {
			case "rendered":
				reader_rendered (int.parse (arg));
				break;
			case "edit":
				reading = false;
				Gtk.TextIter at;
				markdown_view.buffer.get_iter_at_line (out at, int.parse (arg));
				markdown_view.buffer.place_cursor (at);
				Idle.add (() => {
					markdown_view.scroll_to_mark (markdown_view.buffer.get_insert (), 0.1, true, 0, 0.2);
					return Source.REMOVE;
				});
				break;
			case "drawing":
				edit_drawing (arg);
				break;
			case "open":
				open_link_requested (arg);
				break;
		}
	}

	// Coalesces changes (typing elsewhere, reloads from disk) into one render.
	public void render_reader () {
		if (reader_source != 0) Source.remove (reader_source);
		reader_source = Timeout.add (60, () => {
			reader_source = 0;
			do_render_reader ();
			return Source.REMOVE;
		});
	}

	private void do_render_reader () {
		if (!reading || reader_web == null || !reader_ready) return;
		var dir = current_note_directory ();
		var o = new Json.Object ();
		// With hidden text (tables shown as grids hide their lines).
		Gtk.TextIter a, b;
		markdown_view.buffer.get_bounds (out a, out b);
		o.set_string_member ("markdown", markdown_view.buffer.get_text (a, b, true));
		o.set_string_member ("base", dir != null ? File.new_for_path (dir).get_uri () + "/" : "file:///");
		o.set_boolean_member ("dark", preview_dark);
		o.set_string_member ("empty", _("Empty note. Double-click to write."));
		if (reader_font != "") o.set_string_member ("font", @"'$reader_font', system-ui, sans-serif");
		if (reader_size != "") o.set_string_member ("size", "calc(%s * %.2f)".printf (reader_size, scale / 100.0));
		var w = settings.get_int ("note-max-width");
		o.set_string_member ("width", w > 0 ? @"$(w)px" : "none");
		var node = new Json.Node (Json.NodeType.OBJECT);
		node.set_object (o);
		reader_web.evaluate_javascript.begin ("devnotesRender(%s);true".printf (Json.to_string (node, false)),
			-1, null, null, null);
	}

	public void set_line_numbers () {
		var settings = new Settings (Config.APP_ID);
		markdown_view.set_show_line_numbers (settings.get_boolean ("show-line-numbers"));
	}

	private void format_selection (string affix, string second_affix) {
		var buffer = markdown_view.buffer;

		buffer.begin_user_action ();

		if ( !markdown_view.remove_formatting (markdown_view, affix) &&
			 !markdown_view.remove_formatting (markdown_view, second_affix))
			{
			Gtk.TextIter selection_start, selection_end, cursor;
			Gtk.TextMark cursor_mark, selection_start_mark, selection_end_mark;
			buffer.get_selection_bounds (out selection_start, out selection_end);
			buffer.get_iter_at_mark (out cursor, buffer.get_insert ());
			cursor_mark = buffer.create_mark (null, cursor, true);
			selection_start_mark = buffer.create_mark (null, selection_start, true);
			selection_end_mark = buffer.create_mark (null, selection_end, true);

			var is_selected = true;

			if (selection_start.equal (selection_end)) {
				is_selected = false;

				find_word_selection (ref selection_start, ref selection_end);

				buffer.select_range (selection_start, selection_end);
				selection_start_mark = buffer.create_mark (null, selection_start, true);
				selection_end_mark = buffer.create_mark (null, selection_end, true);
			}

			buffer.insert (ref selection_start, affix, affix.length);

			buffer.get_selection_bounds (out selection_start, out selection_end);
			buffer.insert (ref selection_end, affix, affix.length);

			buffer.get_iter_at_mark (out selection_start, selection_start_mark);
			buffer.get_iter_at_mark (out cursor, cursor_mark);

			if (cursor.equal (selection_start)) {
				cursor.forward_chars (affix.length);
			}

			buffer.place_cursor (cursor);

			if (is_selected) {
				buffer.get_iter_at_mark (out selection_start, selection_start_mark);
				buffer.get_iter_at_mark (out selection_end, selection_end_mark);
				selection_end.forward_chars (affix.length);
				buffer.select_range (selection_start, selection_end);
			} else {
				buffer.select_range (cursor, cursor);
			}

			markdown_view.grab_focus ();
		}

		buffer.end_user_action ();
	}

	public void format_selection_bold () {
		format_selection("**", "__");
	}

	public void format_selection_italic () {
		format_selection("_", "*");
	}

	public void format_selection_strikethrough () {
		format_selection("~~", "~");
	}

	public void format_selection_highlight () {
		format_selection("==", "");
	}

	public void insert_link () {
		var buffer = markdown_view.buffer;
		buffer.begin_user_action ();

		if (!markdown_view.check_if_in_link (markdown_view)) {
			var url_found = false;
			Gtk.TextIter selection_start, selection_end;
			buffer.get_selection_bounds (out selection_start, out selection_end);

			if (selection_start.equal (selection_end)) {
				find_word_selection (ref selection_start, ref selection_end);

				buffer.select_range (selection_start, selection_end);
			}

			buffer.get_selection_bounds (out selection_start, out selection_end);
			var selection_text = buffer.get_slice (selection_start, selection_end, true);
			url_found = markdown_view.check_if_bare_link (selection_text);

			Gtk.TextMark start_mark, end_mark;
			buffer.get_selection_bounds (out selection_start, out selection_end);
			// Make sure our marks in in ascending order to simplify things later.
			if (selection_start.compare (selection_end) > 1) {
				start_mark = buffer.create_mark (null, selection_end, true);
				end_mark = buffer.create_mark (null, selection_start, true);
			} else {
				start_mark = buffer.create_mark (null, selection_start, true);
				end_mark = buffer.create_mark (null, selection_end, true);
			}

			var no_text = selection_start.compare (selection_end) == 0;

			// Insert the prepending characters.
			{
				buffer.get_iter_at_mark (out selection_start, start_mark);
				if (url_found) {
					// If there is a url, insert an empty link text brace set and the opening url brace.
					buffer.insert (ref selection_start, "[](", 3);
				} else {
					if (no_text) {
						// If start and end are the same (aka no text selected), insert a complete link set.
						buffer.insert (ref selection_start, "[Link]()", 8);
					} else {
						// Otherwise, just insert the opening link text brace set.
						buffer.insert (ref selection_start, "[", 1);
					}
				}
			}

			// Insert the postpending characters.
			{
				buffer.get_iter_at_mark (out selection_end, end_mark);
				if (url_found) {
					// If there is a url, insert the closing url brace.
					buffer.insert (ref selection_end, ")", 1);
				} else {
					// If start and end are not the same (aka some text selected), insert the closing url brace.
					// We don't have to handle the other case here as for no text selected we have already insert
					// the complete brace set.
					if (!no_text) {
						buffer.insert (ref selection_end, "]()", 3);
					}
				}
			}
			buffer.get_iter_at_mark (out selection_start, start_mark);
			buffer.get_iter_at_mark (out selection_end, end_mark);
			if (url_found || no_text) {
				selection_start.forward_char ();
				buffer.place_cursor (selection_start);
			} else {
				selection_end.forward_chars (2);
				buffer.place_cursor (selection_end);
			}
		}

		markdown_view.grab_focus ();
		buffer.end_user_action ();
	}

	public void insert_code_span () {
		format_selection("`", "");
	}

	public void insert_horizontal_rule () {
		var buffer = markdown_view.buffer;

		buffer.begin_user_action ();

		var mark = buffer.get_selection_bound ();
		Gtk.TextIter iter, current_line_start, current_line_end;
		buffer.get_iter_at_mark (out iter, mark);
		current_line_start = iter.copy ();
		current_line_start.backward_line ();
		current_line_start.forward_char ();
		current_line_end = iter.copy ();
		current_line_end.forward_line ();
		current_line_end.backward_char ();

		string current_line = buffer.get_slice (current_line_start, current_line_end, true);

		if (current_line != "- - -") {
			current_line_start.backward_char ();
			current_line_start.forward_line ();
			buffer.insert (ref current_line_start, "- - -\n", 6);
			buffer.get_iter_at_mark (out iter, mark);
			buffer.place_cursor (iter);
		}

		markdown_view.grab_focus ();

		buffer.end_user_action ();
	}

	/*
	 * Line based formatting: lists, checklists and quotes.
	 */

	private enum LinePrefix {
		BULLET,
		NUMBERED,
		CHECKLIST,
		QUOTE,
	}

	private static Regex? re_checklist = null;
	private static Regex? re_bullet = null;
	private static Regex? re_numbered = null;
	private static Regex? re_quote = null;
	private static Regex? re_any_list = null;

	private static void ensure_prefix_regexes () {
		if (re_any_list != null) return;
		try {
			re_checklist = new Regex ("^[-*+][ \\t]+\\[[ xX]\\][ \\t]*");
			re_bullet = new Regex ("^[-*+][ \\t]+");
			re_numbered = new Regex ("^[0-9]+[.)][ \\t]+");
			re_quote = new Regex ("^>[ \\t]?");
			re_any_list = new Regex ("^(?:[-*+][ \\t]+\\[[ xX]\\][ \\t]*|[-*+][ \\t]+|[0-9]+[.)][ \\t]+)");
		} catch (RegexError e) {
			critical ("Invalid prefix regex: %s", e.message);
		}
	}

	private static bool line_has_prefix (LinePrefix kind, string body) {
		ensure_prefix_regexes ();
		switch (kind) {
			case LinePrefix.CHECKLIST: return re_checklist.match (body);
			case LinePrefix.BULLET: return re_bullet.match (body) && !re_checklist.match (body);
			case LinePrefix.NUMBERED: return re_numbered.match (body);
			default: return re_quote.match (body);
		}
	}

	private static string strip_regex (Regex re, string body) {
		MatchInfo info;
		if (re.match (body, 0, out info)) {
			int start, end;
			info.fetch_pos (0, out start, out end);
			return body.substring (end);
		}
		return body;
	}

	private string get_line_text (int line, out Gtk.TextIter start, out Gtk.TextIter end) {
		var buffer = markdown_view.buffer;
		buffer.get_iter_at_line (out start, line);
		end = start;
		if (!end.ends_line ()) end.forward_to_line_end ();
		return buffer.get_slice (start, end, true);
	}

	private void replace_line_text (int line, string text) {
		Gtk.TextIter start, end;
		get_line_text (line, out start, out end);
		var buffer = markdown_view.buffer;
		buffer.delete (ref start, ref end);
		buffer.insert (ref start, text, -1);
	}

	private void toggle_line_prefix (LinePrefix kind) {
		ensure_prefix_regexes ();
		var buffer = markdown_view.buffer;

		Gtk.TextIter sel_start, sel_end;
		buffer.get_selection_bounds (out sel_start, out sel_end);
		int first = sel_start.get_line ();
		int last = sel_end.get_line ();
		// A selection ending at the very start of a line doesn't include it.
		if (last > first && sel_end.starts_line ()) last--;
		bool multi = last > first;

		// Remove the prefix if every (non empty) line already has it.
		bool all_have = true;
		for (int l = first; l <= last; l++) {
			Gtk.TextIter a, b;
			var text = get_line_text (l, out a, out b);
			if (multi && text.strip () == "") continue;
			var body = text.chug ();
			if (!line_has_prefix (kind, body)) {
				all_have = false;
				break;
			}
		}

		buffer.begin_user_action ();
		int number = 1;
		for (int l = first; l <= last; l++) {
			Gtk.TextIter a, b;
			var text = get_line_text (l, out a, out b);
			if (multi && text.strip () == "") continue;

			var body = text.chug ();
			var indent = text.substring (0, text.length - body.length);
			string new_body;

			if (kind == LinePrefix.QUOTE) {
				new_body = all_have ? strip_regex (re_quote, body) : "> " + body;
			} else if (all_have) {
				new_body = strip_regex (re_any_list, body);
			} else {
				var content = strip_regex (re_any_list, body);
				switch (kind) {
					case LinePrefix.BULLET: new_body = "- " + content; break;
					case LinePrefix.NUMBERED: new_body = @"$number. " + content; number++; break;
					default: new_body = "- [ ] " + content; break;
				}
			}
			replace_line_text (l, indent + new_body);
		}

		// Put the cursor at the end of the last changed line.
		Gtk.TextIter cursor_start, cursor;
		get_line_text (last, out cursor_start, out cursor);
		if (multi) {
			Gtk.TextIter first_start, first_end;
			get_line_text (first, out first_start, out first_end);
			buffer.select_range (first_start, cursor);
		} else {
			buffer.place_cursor (cursor);
		}
		buffer.end_user_action ();
		markdown_view.grab_focus ();
	}

	public void format_bullet_list () { toggle_line_prefix (LinePrefix.BULLET); }
	public void format_numbered_list () { toggle_line_prefix (LinePrefix.NUMBERED); }
	public void format_checklist () { toggle_line_prefix (LinePrefix.CHECKLIST); }
	public void format_quote () { toggle_line_prefix (LinePrefix.QUOTE); }

	/*
	 * Block insertion: code blocks, tables, mermaid diagrams and images.
	 */

	// Makes sure `iter` is on an empty line (followed only by a line break or
	// the end of the buffer), inserting a line break after the current line if
	// needed.
	private void move_to_new_line (ref Gtk.TextIter iter) {
		var buffer = markdown_view.buffer;
		if (iter.starts_line () && iter.ends_line ()) return;
		if (!iter.ends_line ()) iter.forward_to_line_end ();
		buffer.insert (ref iter, "\n", -1);
	}

	// Inserts `block` on its own line(s) at the cursor. The cursor is then
	// placed `cursor_offset` characters after the start of the block.
	private void insert_block (string block, int cursor_offset) {
		var buffer = markdown_view.buffer;
		buffer.begin_user_action ();

		Gtk.TextIter iter;
		buffer.get_iter_at_mark (out iter, buffer.get_insert ());
		move_to_new_line (ref iter);
		var start_mark = buffer.create_mark (null, iter, true);

		buffer.insert (ref iter, block, -1);

		Gtk.TextIter cursor;
		buffer.get_iter_at_mark (out cursor, start_mark);
		cursor.forward_chars (cursor_offset);
		buffer.place_cursor (cursor);
		buffer.delete_mark (start_mark);

		buffer.end_user_action ();
		markdown_view.grab_focus ();
	}

	public void insert_code_block () {
		var buffer = markdown_view.buffer;
		Gtk.TextIter sel_start, sel_end;
		if (buffer.get_selection_bounds (out sel_start, out sel_end)) {
			// Wrap the selected lines in a fenced block.
			buffer.begin_user_action ();
			sel_start.set_line_offset (0);
			if (!(sel_end.starts_line () && sel_end.get_line () > sel_start.get_line ())) {
				if (!sel_end.ends_line ()) sel_end.forward_to_line_end ();
			} else {
				sel_end.backward_char ();
			}
			var start_mark = buffer.create_mark (null, sel_start, true);
			buffer.insert (ref sel_end, "\n```", -1);
			Gtk.TextIter s;
			buffer.get_iter_at_mark (out s, start_mark);
			buffer.insert (ref s, "```\n", -1);
			// Cursor right after the opening fence, to type the language.
			buffer.get_iter_at_mark (out s, start_mark);
			s.forward_chars (3);
			buffer.place_cursor (s);
			buffer.delete_mark (start_mark);
			buffer.end_user_action ();
			markdown_view.grab_focus ();
			return;
		}
		// Empty block, cursor after the fence to type the language.
		insert_block ("```\n\n```", 3);
	}

	public void insert_table () {
		var header = "| %s | %s | %s |".printf (_("Column 1"), _("Column 2"), _("Column 3"));
		var block = header + "\n| --- | --- | --- |\n|  |  |  |";
		// Cursor on the first cell of the first body row.
		insert_block (block, block.char_count () - "|  |  |  |".char_count () + 2);
	}

	public void insert_mermaid () {
		var block = "```mermaid\nflowchart TD\n    A[Start] --> B{Decision}\n    B -->|Yes| C[Result 1]\n    B -->|No| D[Result 2]\n```";
		insert_block (block, "```mermaid\n".char_count ());
		// Show the live preview next to the new diagram.
		settings.set_boolean ("mermaid-preview", true);
	}

	/*
	 * Mermaid preview: a pane next to the editor that draws the ```mermaid
	 * blocks of the note while they're edited. Clicking a diagram moves the
	 * cursor to its code; the block under the cursor is highlighted.
	 */

	private void setup_preview () {
		settings.changed["mermaid-preview"].connect (() => schedule_preview_update (0));
		preview_close_button.clicked.connect (() => settings.set_boolean ("mermaid-preview", false));
		preview_paned.notify["position"].connect (on_preview_paned_position);
		preview_box.notify["visible"].connect (() => {
			if (preview_box.visible) restore_preview_width ();
		});
	}

	private void restore_preview_width () {
		Idle.add (() => {
			var width = preview_paned.get_width ();
			if (width <= 0) return Source.REMOVE;
			preview_positioning = true;
			preview_paned.position = int.max (200, width - settings.get_int ("mermaid-preview-width"));
			preview_positioning = false;
			return Source.REMOVE;
		});
	}

	private void on_preview_paned_position () {
		if (preview_positioning || !preview_box.visible) return;
		var width = preview_paned.get_width () - preview_paned.position;
		if (width < 200) return;
		if (preview_width_source != 0) Source.remove (preview_width_source);
		preview_width_source = Timeout.add (400, () => {
			preview_width_source = 0;
			settings.set_int ("mermaid-preview-width", int.min (width, 2000));
			return Source.REMOVE;
		});
	}

	private void schedule_preview_update (uint delay) {
		if (preview_update_source != 0) Source.remove (preview_update_source);
		preview_update_source = Timeout.add (delay, () => {
			preview_update_source = 0;
			update_preview ();
			return Source.REMOVE;
		});
	}

	private static Regex? drawing_link_regex = null;

	// Links to editable drawings (.drawio.svg / .excalidraw.svg) on a line.
	private static string[] drawing_links (string line) {
		string[] links = {};
		if (!(".drawio.svg" in line || ".excalidraw.svg" in line)) return links;
		try {
			if (drawing_link_regex == null)
				drawing_link_regex = new Regex ("!\\[[^\\]]*\\]\\(\\s*<?([^)>\\s]+\\.(?:drawio|excalidraw)\\.svg)>?\\s*\\)");
			MatchInfo m;
			drawing_link_regex.match (line, 0, out m);
			while (m.matches ()) {
				links += m.fetch (1);
				m.next ();
			}
		} catch (RegexError e) {}
		return links;
	}

	// Finds the preview items of the note, in order: ```mermaid blocks (code +
	// line range) and links to editable drawings (code "", see item_images).
	private string[] scan_mermaid_blocks () {
		string[] codes = {};
		int[] starts = {};
		int[] ends = {};
		string[] images = {};
		var buffer = markdown_view.buffer;
		if (buffer == null) {
			block_starts = starts;
			block_ends = ends;
			item_images = images;
			return codes;
		}
		Gtk.TextIter a, b;
		buffer.get_bounds (out a, out b);
		var lines = buffer.get_text (a, b, true).split ("\n");

		int i = 0;
		while (i < lines.length) {
			var line = lines[i].strip ();
			string fence;
			if (!opens_mermaid (line, out fence)) {
				if (line.has_prefix ("```") || line.has_prefix ("~~~")) {
					// Other code block: skip it (links inside aren't images).
					var f = line.has_prefix ("```") ? "```" : "~~~";
					i++;
					while (i < lines.length && !lines[i].strip ().has_prefix (f)) i++;
					i++;
					continue;
				}
				foreach (var link in drawing_links (lines[i])) {
					codes += "";
					starts += i;
					ends += i;
					images += link;
				}
				i++;
				continue;
			}
			var start = i;
			var code = new StringBuilder ();
			i++;
			while (i < lines.length) {
				var l = lines[i].strip ();
				if (l.has_prefix (fence) && l.replace (fence.substring (0, 1), "").strip () == "") break;
				if (code.len > 0) code.append_c ('\n');
				code.append (lines[i]);
				i++;
			}
			codes += code.str;
			starts += start;
			ends += int.min (i, lines.length - 1);
			images += "";
			i++;
		}
		block_starts = starts;
		block_ends = ends;
		item_images = images;
		return codes;
	}

	private static bool opens_mermaid (string line, out string fence) {
		fence = "";
		char c;
		if (line.has_prefix ("```")) c = '`';
		else if (line.has_prefix ("~~~")) c = '~';
		else return false;
		int n = 0;
		while (n < line.length && line[n] == c) n++;
		fence = line.substring (0, n);
		var info = line.substring (n).strip ().down ();
		return info == "mermaid" || info.has_prefix ("mermaid ") || info.has_prefix ("mermaid{");
	}

	private int block_at_line (int line) {
		for (int i = 0; i < block_starts.length; i++) {
			if (line >= block_starts[i] && line <= block_ends[i]) return i;
		}
		return -1;
	}

	private void update_preview () {
		var codes = scan_mermaid_blocks ();
		// Reading mode draws the diagrams in the page itself.
		var show = settings.get_boolean ("mermaid-preview") && !is_text_mode && !reading && codes.length > 0;
		preview_box.visible = show;
		if (!show) return;

		ensure_preview ();
		if (!preview_ready) return; // Sent again once the page has loaded.

		var ins = markdown_view.buffer.get_insert ();
		Gtk.TextIter cur;
		markdown_view.buffer.get_iter_at_mark (out cur, ins);
		preview_active = block_at_line (cur.get_line ());

		var js = new StringBuilder ("devnotesUpdate({\"dark\":");
		js.append (preview_dark ? "true" : "false");
		js.append (",\"active\":");
		js.append (preview_active.to_string ());
		js.append (",\"strings\":{\"empty\":");
		js.append (js_string (_("No diagrams in this note")));
		js.append (",\"edit\":");
		js.append (js_string (_("Edit")));
		js.append (",\"copy\":");
		js.append (js_string (_("Copy SVG")));
		js.append (",\"save\":");
		js.append (js_string (_("Save SVG…")));
		js.append (",\"diagram\":");
		js.append (js_string (_("Diagram %d")));
		js.append (",\"missing\":");
		js.append (js_string (_("File not found: %s")));
		js.append ("},\"blocks\":[");
		for (int i = 0; i < codes.length; i++) {
			if (i > 0) js.append_c (',');
			if (item_images[i] == "") {
				js.append (js_string (codes[i]));
				continue;
			}
			var file = drawing_file (item_images[i]);
			string key, data;
			drawing_data (file, out key, out data);
			js.append ("{\"name\":");
			js.append (js_string (file != null ? file.get_basename () : item_images[i]));
			js.append (",\"key\":");
			js.append (js_string (key));
			js.append (",\"src\":");
			js.append (js_string (data));
			js.append_c ('}');
		}
		js.append ("]});");
		run_preview_js (js.str);
	}

	private void update_preview_active (int line) {
		if (preview_web == null || !preview_ready || !preview_box.visible) return;
		var active = block_at_line (line);
		if (active == preview_active) return;
		preview_active = active;
		run_preview_js (@"devnotesSetActive($active);");
	}

	// For the self-test.
	public bool preview_visible { get { return preview_box.visible; } }
	public bool preview_is_ready { get { return preview_ready; } }
	public int preview_pane_width { get { return preview_box.get_width (); } }

	public async string? eval_in_preview (string script) {
		if (preview_web == null) return null;
		try {
			var v = yield preview_web.evaluate_javascript (script, -1, null, null, null);
			return v.to_string ();
		} catch (Error e) {
			return "error: " + e.message;
		}
	}

	private void run_preview_js (string script) {
		// "; true": the result (often a Promise) is not needed.
		preview_web.evaluate_javascript.begin (script + "\n;true", -1, null, null, null, (obj, res) => {
			try {
				preview_web.evaluate_javascript.end (res);
			} catch (Error e) {
				warning ("Mermaid preview: %s", e.message);
			}
		});
	}

	private void ensure_preview () {
		if (preview_web != null) return;
		// Ephemeral session: the preview keeps no cookies, cache or other
		// website data on disk (WebKit would otherwise create a folder in the
		// app's data dir, which is also the default notes folder).
		preview_web = (WebKit.WebView) Object.@new (typeof (WebKit.WebView),
			"network-session", new WebKit.NetworkSession.ephemeral ());
		preview_web.hexpand = true;
		preview_web.vexpand = true;
		if (Environment.get_variable ("DEVNOTES_SELFTEST") != null)
			preview_web.get_settings ().enable_write_console_messages_to_stdout = true;
		var transparent = Gdk.RGBA ();
		transparent.parse ("rgba(0,0,0,0)");
		preview_web.set_background_color (transparent);
		preview_web.get_settings ().enable_back_forward_navigation_gestures = false;

		var manager = preview_web.get_user_content_manager ();
		manager.register_script_message_handler ("devnotes", null);
		manager.script_message_received["devnotes"].connect (on_preview_message);

		// WebKit can't load resource:// URIs here, so the page and mermaid.js
		// are read from the GResource and handed over directly.
		var base_path = "/io/github/ronaldomafra/DevNotes/mermaid/";
		try {
			var mermaid_js = resources_lookup_data (base_path + "mermaid.min.js", ResourceLookupFlags.NONE);
			manager.add_script (new WebKit.UserScript (
				(string) mermaid_js.get_data (),
				WebKit.UserContentInjectedFrames.TOP_FRAME,
				WebKit.UserScriptInjectionTime.START,
				null, null));
			var page = resources_lookup_data (base_path + "preview.html", ResourceLookupFlags.NONE);
			preview_container.append (preview_web);
			preview_web.load_html ((string) page.get_data (), null);
		} catch (Error e) {
			warning ("Mermaid preview unavailable: %s", e.message);
		}
	}

	private void on_preview_message (JSC.Value value) {
		var msg = value.to_string ();
		if (msg == "ready") {
			preview_ready = true;
			update_preview ();
			return;
		}
		var parts = msg.split (":", 3);
		if (parts.length < 2) return;
		var index = int.parse (parts[1]);
		switch (parts[0]) {
			case "jump":
				jump_to_block (index);
				break;
			case "edit":
				edit_diagram (index);
				break;
			case "copy":
				if (parts.length == 3) {
					get_clipboard ().set_text (parts[2]);
					toast (_("SVG copied to the clipboard"));
				}
				break;
			case "save":
				if (parts.length == 3) save_svg (parts[2], index);
				break;
		}
	}

	/*
	 * Editable drawings (draw.io / Excalidraw). A Mermaid block opened in the
	 * editor becomes, on its first save, an image of the drawing followed by the
	 * original code kept as a reference (```mermaid-original drawio=<link>),
	 * which is no longer drawn. Opening the drawing again offers to reimport it.
	 */

	// "Edit" on a preview item: converts a Mermaid block or opens a drawing.
	public DiagramEditorWindow? edit_diagram (int index) {
		if (refuse_if_link_locked ()) return null;
		var codes = scan_mermaid_blocks ();
		if (index < 0 || index >= codes.length) return null;
		if (item_images[index] != "") return edit_drawing (item_images[index]);

		var dir = current_note_directory ();
		if (dir == null) return null;
		var window = (Gtk.Window) get_ancestor (typeof (Gtk.Window));
		var target = new_drawing_file (dir, DiagramKind.DRAWIO);
		var editor = new DiagramEditorWindow (window, DiagramKind.DRAWIO, target, null, codes[index]);

		var buffer = markdown_view.buffer;
		Gtk.TextIter at;
		buffer.get_iter_at_line (out at, block_starts[index]);
		var mark = buffer.create_mark (null, at, true);
		ulong handler = 0;
		handler = editor.saved.connect ((file) => {
			editor.disconnect (handler);
			replace_mermaid_with_drawing (buffer, mark, file);
		});
		editor.saved.connect (() => schedule_preview_update (0));
		editor.present ();
		return editor;
	}

	// Opens a drawing linked from the note.
	public DiagramEditorWindow? edit_drawing (string link) {
		if (refuse_if_link_locked ()) return null;
		var file = drawing_file (link);
		if (file == null || !file.query_exists ()) {
			toast (_("File not found: %s").printf (link));
			return null;
		}
		try {
			var window = (Gtk.Window) get_ancestor (typeof (Gtk.Window));
			var editor = DiagramEditorWindow.open_file (window, file);
			editor.mermaid_source = mermaid_original_for (link);
			editor.saved.connect (() => schedule_preview_update (0));
			editor.present ();
			return editor;
		} catch (Error e) {
			toast (e.message);
			return null;
		}
	}

	// Toolbar: new draw.io diagram / drawing, linked at the cursor once saved.
	public DiagramEditorWindow? new_drawing_in_note (DiagramKind kind) {
		if (refuse_if_link_locked ()) return null;
		var dir = current_note_directory ();
		if (dir == null) {
			toast (_("Open a note first"));
			return null;
		}
		var window = (Gtk.Window) get_ancestor (typeof (Gtk.Window));
		var target = new_drawing_file (dir, kind);
		var editor = new DiagramEditorWindow (window, kind, target, null, null);

		var buffer = markdown_view.buffer;
		Gtk.TextIter at;
		buffer.get_iter_at_mark (out at, buffer.get_insert ());
		var mark = buffer.create_mark (null, at, false);
		ulong handler = 0;
		handler = editor.saved.connect ((file) => {
			editor.disconnect (handler);
			insert_drawing_link (buffer, mark, file, kind);
		});
		editor.saved.connect (() => schedule_preview_update (0));
		editor.present ();
		return editor;
	}

	private void insert_drawing_link (Gtk.TextBuffer buffer, Gtk.TextMark mark, File file, DiagramKind kind) {
		var link = "![%s](%s)".printf (kind == DiagramKind.DRAWIO ? "Diagrama" : "Desenho", drawing_link (file));
		if (buffer != markdown_view.buffer || mark.get_deleted ()) {
			link_lost (link);
			return;
		}
		Gtk.TextIter iter;
		buffer.get_iter_at_mark (out iter, mark);
		buffer.delete_mark (mark);
		buffer.begin_user_action ();
		move_to_new_line (ref iter);
		buffer.insert (ref iter, link + "\n", -1);
		buffer.end_user_action ();
		settings.set_boolean ("mermaid-preview", true);
	}

	// First save of a converted Mermaid block: the image goes in, the code
	// stays as a reference that is no longer drawn.
	private void replace_mermaid_with_drawing (Gtk.TextBuffer buffer, Gtk.TextMark mark, File file) {
		var link = drawing_link (file);
		var image = "![Diagrama](%s)".printf (link);
		if (buffer != markdown_view.buffer || mark.get_deleted ()) {
			link_lost (image);
			return;
		}
		Gtk.TextIter start, end;
		buffer.get_iter_at_mark (out start, mark);
		buffer.delete_mark (mark);
		start.set_line_offset (0);
		end = start;
		if (!end.ends_line ()) end.forward_to_line_end ();
		var line = buffer.get_text (start, end, true);
		var trimmed = line.strip ();
		string fence;
		buffer.begin_user_action ();
		if (opens_mermaid (trimmed, out fence)) {
			var indent = line.substring (0, line.index_of (fence));
			buffer.delete (ref start, ref end);
			buffer.insert (ref start, "%s%s\n\n%s%smermaid-original drawio=%s".printf (
				indent, image, indent, fence, link), -1);
		} else {
			// The block moved or changed: just add the image above it.
			buffer.insert (ref start, image + "\n\n", -1);
		}
		buffer.end_user_action ();
	}

	private void link_lost (string link) {
		get_clipboard ().set_text (link);
		toast (_("Saved. The note was closed, so the link was copied to the clipboard"));
	}

	// The ```mermaid-original block kept for a drawing, if any.
	private string? mermaid_original_for (string link) {
		var buffer = markdown_view.buffer;
		Gtk.TextIter a, b;
		buffer.get_bounds (out a, out b);
		var lines = buffer.get_text (a, b, true).split ("\n");
		for (int i = 0; i < lines.length; i++) {
			var line = lines[i].strip ();
			if (!(line.has_prefix ("```") || line.has_prefix ("~~~"))) continue;
			var c = line[0];
			int n = 0;
			while (n < line.length && line[n] == c) n++;
			var fence = line.substring (0, n);
			var info = line.substring (n).strip ();
			var found = info.has_prefix ("mermaid-original") && info.contains ("drawio=" + link);
			var code = new StringBuilder ();
			i++;
			while (i < lines.length) {
				var l = lines[i].strip ();
				if (l.has_prefix (fence) && l.replace (fence.substring (0, 1), "").strip () == "") break;
				if (code.len > 0) code.append_c ('\n');
				code.append (lines[i]);
				i++;
			}
			if (found) return code.str;
		}
		return null;
	}

	// assets/<note>-diagrama-N.drawio.svg (or -desenho-N.excalidraw.svg).
	private File new_drawing_file (string note_dir, DiagramKind kind) {
		var assets = File.new_for_path (Path.build_filename (note_dir, "assets"));
		var stem = slug (current_note_stem () ?? "nota");
		stem += kind == DiagramKind.DRAWIO ? "-diagrama" : "-desenho";
		for (int n = 1; ; n++) {
			var candidate = assets.get_child ("%s-%d%s".printf (stem, n, kind.extension ()));
			if (!candidate.query_exists ()) return candidate;
		}
	}

	private static string slug (string name) {
		var b = new StringBuilder ();
		unichar c;
		int i = 0;
		var lower = name.down ();
		while (lower.get_next_char (ref i, out c)) {
			if (c.isalnum ()) b.append_unichar (c);
			else if (b.len > 0 && !b.str.has_suffix ("-")) b.append_c ('-');
		}
		var s = b.str;
		while (s.has_suffix ("-")) s = s.substring (0, s.length - 1);
		return s == "" ? "nota" : s;
	}

	// Link relative to the note (the drawing lives in its assets/ folder).
	private string drawing_link (File file) {
		var dir = current_note_directory ();
		if (dir != null) {
			var rel = File.new_for_path (dir).get_relative_path (file);
			if (rel != null) return Uri.escape_string (rel, "/", true);
		}
		return file.get_uri ();
	}

	private File? drawing_file (string link) {
		if (link.has_prefix ("file://")) return File.new_for_uri (link);
		var path = Uri.unescape_string (link) ?? link;
		if (Path.is_absolute (path)) return File.new_for_path (path);
		var dir = current_note_directory ();
		if (dir == null) return null;
		return File.new_for_path (Path.build_filename (dir, path));
	}

	// The drawing as a data: URI for the preview (cached by modification time).
	private void drawing_data (File? file, out string key, out string data) {
		key = "";
		data = "";
		if (file == null) return;
		var path = file.get_path () ?? "";
		try {
			var info = file.query_info (FileAttribute.TIME_MODIFIED + "," + FileAttribute.STANDARD_SIZE,
				FileQueryInfoFlags.NONE);
			var stamp = "%s:%lld:%lld".printf (path, info.get_modification_date_time ().to_unix (),
				info.get_size ());
			var cached = image_cache.get (path);
			if (cached != null && cached.has_prefix (stamp + "|")) {
				key = stamp;
				data = cached.substring (stamp.length + 1);
				return;
			}
			uint8[] bytes;
			file.load_contents (null, out bytes, null);
			key = stamp;
			data = "data:image/svg+xml;base64," + Base64.encode (bytes);
			image_cache.set (path, stamp + "|" + data);
		} catch (Error e) {
			// Missing file: empty data, the preview shows a message.
		}
	}

	private string? current_note_stem () {
		var window = get_ancestor (typeof (Folio.Window)) as Folio.Window;
		if (window == null) return null;
		var app = window.get_application () as Folio.Application;
		if (app == null || app.window_model == null || app.window_model.note == null) return null;
		return app.window_model.note.name;
	}

	private void jump_to_block (int index) {
		if (index < 0 || index >= block_starts.length) return;
		var buffer = markdown_view.buffer;
		Gtk.TextIter iter;
		buffer.get_iter_at_line (out iter, int.min (block_starts[index] + 1, block_ends[index]));
		buffer.place_cursor (iter);
		markdown_view.scroll_to_iter (iter, 0.1, true, 0, 0.3);
		markdown_view.grab_focus ();
	}

	private void save_svg (string svg, int index) {
		var window = (Gtk.Window) get_ancestor (typeof (Gtk.Window));
		var dialog = new Gtk.FileDialog () {
			title = _("Save Diagram"),
			modal = true,
			initial_name = "diagram-%d.svg".printf (index + 1),
		};
		var dir = current_note_directory ();
		if (dir != null) dialog.initial_folder = File.new_for_path (dir);
		dialog.save.begin (window, null, (obj, res) => {
			try {
				var file = dialog.save.end (res);
				if (file == null) return;
				file.replace_contents (svg.data, null, false, FileCreateFlags.REPLACE_DESTINATION, null);
				toast (_("Diagram saved to “%s”").printf (file.get_path ()));
			} catch (Error e) {
				// Dialog dismissed or write error.
				if (!(e is Gtk.DialogError)) toast (e.message);
			}
		});
	}

	// Encodes `s` as a JavaScript string literal.
	private static string js_string (string s) {
		var b = new StringBuilder ("\"");
		unichar c;
		int i = 0;
		while (s.get_next_char (ref i, out c)) {
			switch (c) {
				case '"': b.append ("\\\""); break;
				case '\\': b.append ("\\\\"); break;
				case '\n': b.append ("\\n"); break;
				case '\r': b.append ("\\r"); break;
				case '\t': b.append ("\\t"); break;
				case 0x2028: b.append ("\\u2028"); break;
				case 0x2029: b.append ("\\u2029"); break;
				default:
					if (c < 0x20) b.append ("\\u%04x".printf ((uint) c));
					else b.append_unichar (c);
					break;
			}
		}
		b.append_c ('"');
		return b.str;
	}

	public void insert_image () {
		var window = (Gtk.Window) get_ancestor (typeof (Gtk.Window));
		var dialog = new Gtk.FileDialog () {
			title = _("Insert Image"),
			modal = true,
		};
		var filter = new Gtk.FileFilter ();
		filter.name = _("Images");
		filter.add_mime_type ("image/*");
		var filters = new ListStore (typeof (Gtk.FileFilter));
		filters.append (filter);
		dialog.filters = filters;
		dialog.default_filter = filter;

		dialog.open.begin (window, null, (obj, res) => {
			try {
				var file = dialog.open.end (res);
				if (file != null) insert_image_file (file);
			} catch (Error e) {
				// Dialog dismissed.
			}
		});
	}

	// Copies the image next to the note (assets/ folder) and links it with a
	// relative path, so the note also renders in other markdown tools.
	private void insert_image_file (File file) {
		var basename = file.get_basename () ?? "image";
		var alt = basename;
		var dot = alt.last_index_of (".");
		if (dot > 0) alt = alt.substring (0, dot);

		string link = file.get_uri ();
		var note_dir = current_note_directory ();
		if (note_dir != null) {
			try {
				var assets = File.new_for_path (Path.build_filename (note_dir, "assets"));
				if (!assets.query_exists ()) assets.make_directory_with_parents ();
				var target = unique_child (assets, basename);
				if (!file.equal (target))
					file.copy (target, FileCopyFlags.NONE);
				link = "assets/" + Uri.escape_string (target.get_basename (), "/", true);
			} catch (Error e) {
				toast (_("Couldn't copy the image: %s").printf (e.message));
			}
		}

		var buffer = markdown_view.buffer;
		buffer.begin_user_action ();
		buffer.insert_at_cursor (@"![$alt]($link)", -1);
		buffer.end_user_action ();
		markdown_view.grab_focus ();
	}

	private static File unique_child (File dir, string name) {
		var candidate = dir.get_child (name);
		if (!candidate.query_exists ()) return candidate;
		var dot = name.last_index_of (".");
		var stem = dot > 0 ? name.substring (0, dot) : name;
		var ext = dot > 0 ? name.substring (dot) : "";
		for (int i = 1; ; i++) {
			candidate = dir.get_child (@"$stem-$i$ext");
			if (!candidate.query_exists ()) return candidate;
		}
	}

	private string? current_note_directory () {
		var window = get_ancestor (typeof (Folio.Window)) as Folio.Window;
		if (window == null) return null;
		var app = window.get_application () as Folio.Application;
		if (app == null || app.window_model == null || app.window_model.note == null) return null;
		return Path.get_dirname (app.window_model.note.path);
	}

	public void set_font_scale () {
		font_scale_provider.load_from_string (@"textview{font-size:$(scale / 100f)em;}");
		markdown_view.get_style_context ().add_provider (font_scale_provider, -1);
		markdown_view.scale = scale;
	}

	private void set_note_font (string font, string line_spacing) {
		var font_desc = Pango.FontDescription.from_string (font);
		var font_family = font_desc.get_family ();
		var font_weight = (int)font_desc.get_weight ();
		var font_size = font_desc.get_size ();
		var font_units = "pt";
		if (!font_desc.get_size_is_absolute ()) {
			font_size = font_size / Pango.SCALE;
		}
		if (font_size < 4) { font_size = 10; }
		if (line_spacing == "") { line_spacing = "1.0"; }
		reader_font = font_family;
		reader_size = @"$font_size$font_units";
		if (reading) render_reader ();
		note_font_provider.load_from_string (@"textview{font-family:'$font_family';font-weight:$font_weight;font-size:$font_size$font_units; line-height: $line_spacing;}");
		markdown_view.get_style_context ().add_provider (note_font_provider, -1);
	}

	private void set_max_width (int w) {
		markdown_view.width_request = w;
		markdown_view.halign = w == -1 ? Gtk.Align.FILL : Gtk.Align.CENTER;
	}

	private void update_toolbar_visibility () {
		toolbar.visible = is_editable && toolbar_enabled && !markdown_view.text_mode && !link_locked && !reading;
		resize_toolbar ();
	}

	private void set_side_margin (int m) {
		markdown_view.margin_start = m;
		markdown_view.margin_end = m;
	}

	/*
	 * Toolbar placement: floating over the note (in the overlay) or docked.
	 */

	private void setup_toolbar () {
		float_x = settings.get_int ("toolbar-float-x");
		float_y = settings.get_int ("toolbar-float-y");

		overlay.get_child_position.connect (on_overlay_get_child_position);

		settings.changed["toolbar-position"].connect (() => {
			place_toolbar (settings.get_string ("toolbar-position"));
		});
		settings.changed["toolbar-opacity"].connect (update_toolbar_opacity);

		toolbar.reset_position_requested.connect (() => {
			float_x = -1;
			float_y = -1;
			overlay.queue_allocate ();
		});

		// Dragging: the gesture lives on the (non moving) overlay and is only
		// claimed when the press starts on the toolbar's drag handle.
		toolbar_drag = new Gtk.GestureDrag () {
			button = Gdk.BUTTON_PRIMARY,
			propagation_phase = Gtk.PropagationPhase.CAPTURE,
		};
		toolbar_drag.drag_begin.connect (on_toolbar_drag_begin);
		toolbar_drag.drag_update.connect (on_toolbar_drag_update);
		toolbar_drag.drag_end.connect (on_toolbar_drag_end);
		overlay.add_controller (toolbar_drag);
		toolbar.drag_handle.cursor = new Gdk.Cursor.from_name ("grab", null);

		// Translucent while not hovered (floating mode only).
		var motion = new Gtk.EventControllerMotion ();
		motion.enter.connect (() => { toolbar_hovered = true; update_toolbar_opacity (); });
		motion.leave.connect (() => { toolbar_hovered = false; update_toolbar_opacity (); });
		toolbar.add_controller (motion);
		toolbar.notify["popover-open"].connect (update_toolbar_opacity);

		place_toolbar (settings.get_string ("toolbar-position"));
	}

	private void place_toolbar (string position) {
		var parent = toolbar.get_parent ();
		if (parent != null) {
			if (parent == overlay)
				overlay.remove_overlay (toolbar);
			else
				((Gtk.Box) parent).remove (toolbar);
		}

		toolbar.apply_placement (position);
		toolbar.margin_top = 0;
		toolbar.hexpand = false;
		toolbar.vexpand = false;
		toolbar.halign = Gtk.Align.FILL;
		toolbar.valign = Gtk.Align.FILL;

		switch (toolbar.placement) {
			case Toolbar.POSITION_TOP:
				// Below the overlaid header bar.
				toolbar.margin_top = HEADER_HEIGHT;
				toolbar.hexpand = true;
				dock_top.append (toolbar);
				break;
			case Toolbar.POSITION_BOTTOM:
				toolbar.hexpand = true;
				dock_bottom.append (toolbar);
				break;
			case Toolbar.POSITION_LEFT:
				toolbar.margin_top = HEADER_HEIGHT;
				toolbar.vexpand = true;
				dock_left.append (toolbar);
				break;
			case Toolbar.POSITION_RIGHT:
				toolbar.margin_top = HEADER_HEIGHT;
				toolbar.vexpand = true;
				dock_right.append (toolbar);
				break;
			default:
				toolbar.halign = Gtk.Align.START;
				toolbar.valign = Gtk.Align.START;
				overlay.add_overlay (toolbar);
				break;
		}

		update_toolbar_opacity ();
	}

	private bool on_overlay_get_child_position (Gtk.Widget widget, out Gdk.Rectangle allocation) {
		allocation = Gdk.Rectangle ();
		if (widget != toolbar || !toolbar.floating) return false;

		int W = overlay.get_width ();
		int H = overlay.get_height ();
		if (W <= 0 || H <= 0) return false;

		int min_w, nat_w, min_h, nat_h;
		toolbar.measure (Gtk.Orientation.HORIZONTAL, -1, out min_w, out nat_w, null, null);
		int w = int.max (min_w, int.min (nat_w, W - 2 * FLOAT_EDGE));
		toolbar.measure (Gtk.Orientation.VERTICAL, w, out min_h, out nat_h, null, null);
		int h = nat_h;

		int x = float_x < 0 ? (W - w) / 2 : float_x;
		int y = float_y < 0 ? H - h - 3 * FLOAT_EDGE : float_y;

		x = int.max (FLOAT_EDGE, int.min (x, W - w - FLOAT_EDGE));
		y = int.max (HEADER_HEIGHT + FLOAT_EDGE, int.min (y, H - h - FLOAT_EDGE));

		float_alloc_x = x;
		float_alloc_y = y;

		allocation.x = x;
		allocation.y = y;
		allocation.width = w;
		allocation.height = h;
		return true;
	}

	private void on_toolbar_drag_begin (double start_x, double start_y) {
		Graphene.Point point = { (float) start_x, (float) start_y };
		bool on_handle = false;
		if (toolbar.floating && toolbar.visible) {
			Graphene.Rect bounds;
			if (toolbar.drag_handle.compute_bounds (overlay, out bounds))
				on_handle = bounds.contains_point (point);
		}
		if (!on_handle) {
			toolbar_drag.set_state (Gtk.EventSequenceState.DENIED);
			return;
		}
		toolbar_drag.set_state (Gtk.EventSequenceState.CLAIMED);
		toolbar_dragging = true;
		drag_start_x = float_alloc_x;
		drag_start_y = float_alloc_y;
		toolbar.drag_handle.cursor = new Gdk.Cursor.from_name ("grabbing", null);
		update_toolbar_opacity ();
	}

	private void on_toolbar_drag_update (double offset_x, double offset_y) {
		if (!toolbar_dragging) return;
		float_x = drag_start_x + (int) offset_x;
		float_y = drag_start_y + (int) offset_y;
		overlay.queue_allocate ();
	}

	private void on_toolbar_drag_end (double offset_x, double offset_y) {
		if (!toolbar_dragging) return;
		toolbar_dragging = false;
		toolbar.drag_handle.cursor = new Gdk.Cursor.from_name ("grab", null);
		// Store the clamped position, so it is restored on the next start.
		float_x = float_alloc_x;
		float_y = float_alloc_y;
		settings.set_int ("toolbar-float-x", float_x);
		settings.set_int ("toolbar-float-y", float_y);
		update_toolbar_opacity ();
	}

	private void update_toolbar_opacity () {
		double target = 1.0;
		if (toolbar.floating && !toolbar_hovered && !toolbar_dragging && !toolbar.popover_open)
			target = settings.get_double ("toolbar-opacity");

		if (opacity_animation != null)
			opacity_animation.pause ();
		opacity_animation = new Adw.TimedAnimation (
			toolbar, toolbar.opacity, target, 180,
			new Adw.PropertyAnimationTarget (toolbar, "opacity")
		);
		opacity_animation.play ();
	}

	private void find_word_selection (ref Gtk.TextIter selection_start, ref Gtk.TextIter selection_end) {
		var current_char = selection_start.get_char ();
		// If we're at the end of line, move back one.
		if( current_char == '\n') {
			selection_start.backward_char ();
			current_char = selection_start.get_char ();
		}
		// If the cursor is in a blank spot (1 or more spaces/tabs) then go backwards until
		// we find a word/start of line/start of buffer.
		while ((current_char == ' ' || current_char == '\t') && current_char != '\n' && !selection_start.is_start()) {
			selection_start.backward_char ();
			current_char = selection_start.get_char ();
		}
		// Now continue going backwards until we find the start of the word of end condition.
		while (current_char != '\n' && current_char != ' ' && current_char != '\t' && !selection_start.is_start()){
			selection_start.backward_char ();
			current_char = selection_start.get_char ();
		}
		// Since we are now on the end condition, move forward one character as long as
		// we're not at the very begining of the buffer.
		if (!selection_start.is_start()) {
			selection_start.forward_char();
		}
		current_char = selection_end.get_char ();
		// If we're at the end of line, we're done.
		if( current_char != '\n') {
			while (current_char != '\n' && current_char != ' ' && current_char != '\t' && !selection_end.is_end ()) {
				selection_end.forward_char();
				current_char = selection_end.get_char ();
			}
		}
	}

	public void reset_scroll_position () {
		Gtk.TextIter start;
		markdown_view.buffer.get_start_iter (out start);
		markdown_view.buffer.place_cursor (start);
		markdown_view.grab_focus ();
	}
}

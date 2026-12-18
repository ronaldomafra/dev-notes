/* window.vala
 *
 * Copyright 2022 Zagura
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

[GtkTemplate (ui = "/io/github/ronaldomafra/DevNotes/window.ui")]
public class Folio.Window : Adw.ApplicationWindow {

	public bool cheatsheet_enabled { get; set; }
	public bool show_line_numbers { get; set; }
	public bool show_all_notes { get; set; }
	public int note_sort_order { get; set; }
	public int notebook_sort_order { get; set; }

	public WindowModel window_model = new WindowModel ();

	[GtkChild] unowned Adw.Breakpoint breakpoint;
	[GtkChild] unowned Adw.NavigationSplitView leaflet;
	[GtkChild] unowned Adw.NavigationPage edit_view_page;
	[GtkChild] unowned NotebooksBar notebooks_bar;

	[GtkChild] unowned Gtk.Revealer sidebar_revealer;
	[GtkChild] unowned Adw.WindowTitle notebook_title;
	[GtkChild] unowned Gtk.ListView notebook_notes_list;
	[GtkChild] unowned Gtk.ScrolledWindow notebook_notes_list_scroller;
	[GtkChild] unowned Gtk.Box sidebar_content;
	[GtkChild] unowned Gtk.SearchBar notes_search_bar;
	[GtkChild] unowned Gtk.SearchEntry notes_search_entry;
	[GtkChild] unowned Adw.HeaderBar headerbar_sidebar;

	[GtkChild] unowned Gtk.Button button_create_note;
	[GtkChild] unowned Gtk.Button button_create_folder;
	[GtkChild] unowned Gtk.Button button_empty_trash;
	[GtkChild] unowned Gtk.MenuButton button_more_menu;
	[GtkChild] unowned Gtk.Button button_open_in_notebook;
	[GtkChild] unowned Gtk.Button button_md_cheatsheet_headerbar;

	[GtkChild] unowned Gtk.Label note_title;
	[GtkChild] unowned Gtk.Label note_subtitle;
	[GtkChild] unowned Gtk.Label save_indicator;

	[GtkChild] unowned Adw.HeaderBar headerbar_edit_view;
	[GtkChild] unowned Gtk.Revealer headerbar_edit_view_revealer;

	[GtkChild] unowned EditView edit_view;
	public EditView editor { get { return edit_view; } }
	[GtkChild] unowned Gtk.ToggleButton toggle_sidebar;
	[GtkChild] unowned Gtk.Box text_view_empty_notebook;
	[GtkChild] unowned Gtk.Box external_file_type_notebook;
	[GtkChild] unowned Gtk.Box text_view_empty_trash;
	[GtkChild] unowned Gtk.Box text_view_no_notebook;
	[GtkChild] unowned Gtk.Box overview_container;
	[GtkChild] unowned Gtk.Button button_overview;
	[GtkChild] unowned Gtk.ToggleButton button_edit_mode;

	public NotebookOverview? overview = null;
	private Settings overview_settings;
	[GtkChild] unowned Gtk.PopoverMenu more_popover;

	[GtkChild] unowned Adw.ToastOverlay toast_overlay;

	private Gtk.CssProvider? last_css_provider = null;
	private bool is_breakpoint = false;
	private Settings window_state;
	private Application app;
	private double motion_x;
	private double motion_y;
	private Notebook current_notebook;
	private Note current_note;
	private bool current_note_in_trash;

	// Breakpoint conditions with and without 3-pane mode.
	private Adw.BreakpointCondition[] breakpoint_conditions = {
		Adw.BreakpointCondition.parse ("max-width: 600sp"),
		Adw.BreakpointCondition.parse ("max-width: 720sp")
	};

	private ActionEntry[] ACTIONS = {
		{ "format-bold", on_format_bold },
		{ "format-italic", on_format_italic },
		{ "format-strikethrough", on_format_strikethrough },
		{ "format-highlight", on_format_highlight },

		{ "insert-link", on_insert_link },
		{ "insert-code-span", on_insert_code_span },
		{ "insert-horizontal-rule", on_insert_horizontal_rule },
		{ "format-bullet-list", on_format_bullet_list },
		{ "format-numbered-list", on_format_numbered_list },
		{ "format-checklist", on_format_checklist },
		{ "format-quote", on_format_quote },
		{ "insert-code-block", on_insert_code_block },
		{ "insert-table", on_insert_table },
		{ "insert-image", on_insert_image },
		{ "insert-mermaid", on_insert_mermaid },
		{ "insert-drawio", on_insert_drawio },
		{ "insert-drawing", on_insert_drawing },

		{ "toggle-sidebar", toggle_sidebar_visibility_action },
		{ "search-notes", toggle_search },
		{ "save-note", save_current_note },
		{ "rename-selected", rename_selected },
		{ "toggle-reading", toggle_reading },
		{ "toggle-fullscreen", toggle_fullscreen },
		{ "zoom-in", zoom_in },
		{ "zoom-out", zoom_out },
	};

	construct {
		window_model.set_window (this);
		window_model.note_changed.connect (on_update_note);
		window_model.buffer_replaced.connect (on_buffer_replaced);
		window_model.state_changed.connect (on_update_state);
		window_model.present_dialog.connect (on_present_dialog);
		window_model.navigate_to_notes.connect (navigate_to_notes);
		window_model.notify["notes-model"].connect (on_window_model_notes_model_change);
		window_model.notify["current-folder"].connect (update_notebook_subtitle);
		window_model.set_notebook (null);

		add_action_entries (ACTIONS, this);
		edit_view.link_edit_requested.connect ((link) => request_link_edit (link));
		edit_view.reading_changed.connect (update_edit_mode_button);
		edit_view.open_link_requested.connect (open_link);

		window_state = new Settings (@"$(Config.APP_ID).WindowState");
		set_default_size (window_state.get_int ("width"), window_state.get_int ("height"));
		maximized = window_state.get_boolean ("maximized");

		close_request.connect (on_close_request);

		Gtk.IconTheme.get_for_display (display).add_resource_path ("/io/github/ronaldomafra/DevNotes/graphics/");

		set_text_view_state (TextViewState.NO_NOTEBOOK);

		window_model.search_sorter.changed.connect (on_window_model_search_sorter_changed);
		notes_search_entry.search_changed.connect (on_notes_search_entry_search_changed);
		var font_scale = new FontScale (edit_view);
		more_popover.add_child (font_scale, "font-scale");

		window_model.notify["is-unsaved"].connect (on_window_model_change);

		breakpoint.apply.connect (on_breakpoint_apply);
		breakpoint.unapply.connect (on_breakpoint_unapply);

		leaflet.notify["collapsed"].connect (toggle_sidebar_visibility);
		toggle_sidebar.clicked.connect (toggle_sidebar_visibility_action);
	}

	public Window (Application app) {
		Object (
			application: app,
			title: Strings.APP_NAME,
			icon_name: Config.APP_ID
		);

		this.app = app;

		overview = new NotebookOverview (this);
		overview_container.append (overview);
		overview_settings = new Settings (Config.APP_ID);
		overview_settings.changed["notebook-overview"].connect (update_empty_view);
		window_model.notify["current-folder"].connect (() => {
			if (overview_container.visible) overview.queue_refresh ();
		});

		app.style_manager.notify["dark"].connect (on_style_manager_dark_applied);
		edit_view.on_dark_changed (app.style_manager.dark);

		leaflet.notify["collapsed"].connect (on_leaflet_change);
		sidebar_revealer.notify["reveal-child"].connect (update_title_buttons);
		update_title_buttons ();

		edit_view.scrolled_window.vadjustment.notify["value"].connect (on_edit_view_scrolled_window_vadjustment);

		button_open_in_notebook.clicked.connect (on_button_open_in_notebook_clicked);

		notebook_notes_list_scroller.vadjustment.notify["value"].connect (update_sidebar_scroll);
		notes_search_bar.notify["search-mode-enabled"].connect (on_searchbar_mode_changed);

		var motion_controller = new Gtk.EventControllerMotion ();
		motion_x = 0;
		motion_y = 0;
		motion_controller.enter.connect (on_motion_controller_enter);
		motion_controller.motion.connect (on_montion_controller_motion);
		edit_view_page.child.add_controller (motion_controller);

		var settings = new Settings (Config.APP_ID);
		settings.bind ("cheatsheet-enabled", this, "cheatsheet-enabled", SettingsBindFlags.DEFAULT);
		settings.bind ("show-line-numbers", this, "show-line-numbers", SettingsBindFlags.DEFAULT);
		settings.bind ("show-all-notes", this, "show-all-notes", SettingsBindFlags.DEFAULT);
		settings.bind ("note-sort-order", this, "note-sort-order", SettingsBindFlags.DEFAULT);
		settings.bind ("notebook-sort-order", this, "notebook-sort-order", SettingsBindFlags.DEFAULT);

		notify["cheatsheet-enabled"].connect (update_cheatsheet_visibility);
		edit_view.toolbar.notify["compacted"].connect (update_cheatsheet_visibility);
		update_cheatsheet_visibility ();
		notebooks_bar.init (this);
		setup_notes_list_background ();

		notify["show-line-numbers"].connect (update_show_line_numbers);
		notify["show-all-notes"].connect (update_show_all_notes);
		notify["note-sort-order"].connect (update_note_sort_order);
		notify["notebook-sort-order"].connect (update_notebook_sort_order);

		setup_autosave ();
		setup_root_drop ();
		setup_sidebar_resize ();

		this.on_3_pane_change (settings.get_boolean ("enable-3-pane"));

		leaflet.show_content = false; // Don't start in note view.
	}

	// Autosave runs in the model (a short while after each change); these
	// only follow the preference switch.
	public void disable_autosave () {
		if (window_model.is_unsaved) window_model.save_note (this);
	}

	public void enable_autosave () {
		if (window_model.is_unsaved) window_model.schedule_autosave ();
	}

	private void setup_autosave () {
		// Leaving the window (another app, a dialog) saves right away.
		notify["is-active"].connect (() => {
			if (!is_active && window_model.is_unsaved) window_model.save_note (this);
		});
	}

	private void on_window_model_notes_model_change () {
		// Rebuilding the list in place (notes/folders changed) keeps the
		// scroll position; switching notebooks starts at the top.
		var keep = window_model.keep_scroll;
		var scroll = notebook_notes_list_scroller.vadjustment.value;
		notebook_notes_list.model = window_model.notes_model;
		if (keep) {
			Idle.add (() => {
				notebook_notes_list_scroller.vadjustment.value = scroll;
				return Source.REMOVE;
			});
		}
		if (window_model.state == WindowModel.State.TRASH) {
			window_model.notes_model.items_changed.connect (on_window_model_notes_model_items_changed);
		}
		// Notes or folders changed: the overview (or the empty page) follows.
		update_empty_view ();
	}

	// With no note open, shows the overview or the empty page again.
	private void update_empty_view () {
		if (window_model.note != null || window_model.state != WindowModel.State.NOTEBOOK) return;
		set_text_view_state (TextViewState.EMPTY_NOTEBOOK);
	}

	private bool should_show_overview () {
		if (overview == null || window_model.state != WindowModel.State.NOTEBOOK) return false;
		if (!overview_settings.get_boolean ("notebook-overview")) return false;
		var nb = window_model.notebook;
		if (nb == null) return false;
		nb.load ();
		return nb.folders.size > 0 || (nb.loaded_notes != null && nb.loaded_notes.size > 0);
	}

	// Closes the open note and shows the overview of its folder.
	public void show_overview () {
		if (window_model.state != WindowModel.State.NOTEBOOK || window_model.notebook == null) return;
		if (window_model.note != null) {
			save_current_note ();
			window_model.select_note (null);
		} else {
			update_empty_view ();
		}
		navigate_to_edit_view ();
	}

	public void request_rename_note (Note note) {
		ask_name (_("Rename Note"), null, note.file_name, Strings.RENAME, (name) => {
			try_rename_note (note, name);
		});
	}

	private void on_window_model_notes_model_items_changed  () {
		notebook_title.subtitle = Strings.X_NOTES.printf (window_model.note_container.get_n_items ());
	}

	private bool on_close_request () {
		save_current_note ();
		window_state.set_int ("width", default_width);
		window_state.set_int ("height", default_height);
		window_state.set_boolean ("maximized", maximized);
		return false;
	}

	private void on_window_model_search_sorter_changed () {
		notebook_notes_list_scroller.vadjustment.@value = 0;
	}

	private void on_notes_search_entry_search_changed () {
		window_model.search (notes_search_entry.text);
	}

	private void on_window_model_change () {
		save_indicator.visible = window_model.is_unsaved;
	}

	private void on_breakpoint_apply () {
		is_breakpoint = true;
	}

	private void on_breakpoint_unapply () {
		is_breakpoint = false;
	}

	private void on_style_manager_dark_applied () {
		edit_view.on_dark_changed (app.style_manager.dark);
	}

	private void on_leaflet_change () {
		update_title_buttons ();
		if (leaflet.collapsed) {
			update_editability ();
		} else {
			update_editability ();
			window_model.select_note (window_model.note);
		}
	}

	private void on_edit_view_scrolled_window_vadjustment () {
		var v = edit_view.scrolled_window.vadjustment.value;
		if (v == 0) headerbar_edit_view.remove_css_class ("overlaid");
		else headerbar_edit_view.add_css_class ("overlaid");
	}

	private void on_button_open_in_notebook_clicked () {
		window_model.open_note_in_notebook (window_model.note);
	}

	private void on_motion_controller_enter (double _x, double _y) {
		motion_x = _x;
		motion_y = _y;
	}

	private void on_montion_controller_motion (double _x, double _y){
		// Only hide in desktop no sidebar mode
		if (!sidebar_revealer.reveal_child) {
			var dx = _x - motion_x, dy = _y - motion_y;
			if (dx != 0 || dy != 0)
				headerbar_edit_view_revealer.reveal_child = true;
		}
		motion_x = _x;
		motion_y = _y;
	}

	private void toggle_fullscreen () {
		fullscreened = !fullscreened;
	}

	private void zoom_in () {
		edit_view.zoom_in ();
	}

	private void zoom_out () {
		edit_view.zoom_out ();
	}

	public void on_3_pane_change (bool state) {
		if (state) {
			notebooks_bar.width_request = 160;
			breakpoint.set_condition (breakpoint_conditions[1]);
			this.width_request = 385;
		} else {
			notebooks_bar.width_request = 50;
			breakpoint.set_condition (breakpoint_conditions[0]);
			this.width_request = 360;
		}
	}

	// The note changed on disk and was loaded again: show it, keeping the
	// cursor and the scroll near where they were.
	private void on_buffer_replaced () {
		var buffer = window_model.current_buffer;
		if (buffer == null) return;
		var scroll = edit_view.scrolled_window.vadjustment.value;
		var old = edit_view.buffer;
		var offset = old != null ? old.cursor_position : 0;
		edit_view.buffer = buffer;
		buffer.begin_user_action.connect (on_window_model_current_buffer_being_user_action);
		Gtk.TextIter at;
		buffer.get_iter_at_offset (out at, int.min (offset, buffer.get_char_count ()));
		buffer.place_cursor (at);
		Idle.add (() => {
			edit_view.scrolled_window.vadjustment.value = scroll;
			return Source.REMOVE;
		});
	}

	private Note? last_shown_note = null;

	public void on_update_note (Note? note) {
		if (note != null) {
			var previous = last_shown_note;
			last_shown_note = note;
			on_update_note_shown (note, previous);
			return;
		}
		on_update_note_shown (null, last_shown_note);
	}

	private void on_update_note_shown (Note? note, Note? last_shown_note) {
		if (leaflet.collapsed) {
			if (note == null) navigate_to_notes ();

		}
		update_note_title ();
		update_editability ();
		edit_view.buffer = window_model.current_buffer;
		edit_view.reset_scroll_position ();
		if (note != null) {
			var is_markdown = note.is_markdown;
			var is_text = note.is_text;

			edit_view.text_mode = !is_markdown;
			if (is_text) {
				var b = edit_view.buffer;
				if (b is GtkSource.Buffer) {
					var buf = b as GtkSource.Buffer;
					if (buf != null) {
						buf.language =
							GtkSource.LanguageManager.get_default ().guess_language (note.file_name, null);
					}
				}
			}

			note_title.label = (note.is_markdown) ? note.name : note.file_name;
			// Markdown notes open formatted; new or empty ones open for writing.
			// The same note shown again (the list re-selected it) keeps the
			// mode the user is in.
			if (note != last_shown_note) {
				var settings = new Settings (Config.APP_ID);
				var empty = window_model.current_buffer.get_char_count () == 0;
				edit_view.reading = is_markdown && !opening_new_note && !empty && settings.get_boolean ("open-in-reading-mode");
			}
			opening_new_note = false;
			update_edit_mode_button ();
			if (is_markdown || is_text) {
				set_text_view_state (TextViewState.TEXT_VIEW);
			} else {
				set_text_view_state (TextViewState.EXTERNAL_FILE);
			}
			// Zen mode
			// Autohide headerbar_edit_view when typing in desktop no sidebar mode
			window_model.current_buffer.begin_user_action.connect (on_window_model_current_buffer_being_user_action);
		} else {
			edit_view.reading = false;
			update_edit_mode_button ();
			note_title.label = null;
			set_text_view_state (window_model.state == WindowModel.State.TRASH ? TextViewState.EMPTY_TRASH : TextViewState.EMPTY_NOTEBOOK);
			window_model.select_note_at (-1);
		}
	}

	private void on_window_model_current_buffer_being_user_action () {
		// Only hide in desktop no sidebar mode
		if (!sidebar_revealer.reveal_child)
			headerbar_edit_view_revealer.reveal_child = false;
	}

	public void toast (string text) {
		var toast = new Adw.Toast (text);
		toast_overlay.add_toast (toast);
	}

	public void on_present_dialog (Adw.Dialog dialog) {
		dialog.present (this);
	}

	public void toggle_sidebar_visibility () {
		if (!is_breakpoint) leaflet.show_content = true;
	}

	public void toggle_sidebar_visibility_action () {
		if (!is_breakpoint) leaflet.show_content = true;
		leaflet.collapsed = !leaflet.collapsed;
	}

	public void toggle_search () {
		notes_search_bar.search_mode_enabled = !notes_search_bar.search_mode_enabled;
	}

	public void search_notes (string query) {
		notes_search_bar.search_mode_enabled = true;
		notes_search_entry.text = query;
	}

	// F2: in the notes list, the selected folder or note; elsewhere, the open
	// note.
	public void rename_selected () {
		Object? item = null;
		var focus = get_focus ();
		if (focus != null && focus.is_ancestor (notebook_notes_list) || focus == notebook_notes_list) {
			var model = window_model.notes_model;
			if (model != null && model.selected != Gtk.INVALID_LIST_POSITION)
				item = window_model.item_at (model.selected);
		}
		var folder = item as NoteFolder;
		if (folder != null) {
			if (folder.link != null && !folder.is_link_root) {
				toast (_("Folders inside a linked folder keep their names"));
				return;
			}
			request_rename_folder (folder);
			return;
		}
		var note = (item as Note) ?? window_model.note;
		if (note == null) {
			toast (Strings.SELECT_NOTE_TO_EDIT);
			return;
		}
		request_edit_note (note);
	}

	public void save_current_note () {
		message ("saving");
		window_model.save_note (this);
	}

	public void navigate_to_notes () {
		leaflet.show_content = false;
		if (leaflet.collapsed) {
			window_model.select_note (null);
		}
	}

	public void navigate_to_edit_view () { leaflet.show_content = true; }

	public void update_cheatsheet_visibility () {
		button_md_cheatsheet_headerbar.visible = cheatsheet_enabled && edit_view.toolbar.compacted;
	}

	public void update_show_line_numbers () {
		edit_view.set_line_numbers ();
	}

	public void update_show_all_notes () {
		var settings = new Settings (Config.APP_ID);
		notebooks_bar.all_button_enabled = settings.get_boolean ("show-all-notes");
	}

	public void update_note_sort_order () {
		var settings = new Settings (Config.APP_ID);
		var notebook = window_model.notebook;
		if (notebook != null) {
			notebook.sort_notes (settings.get_int ("note-sort-order"));
			window_model.refresh_notes_view ();
		}
	}

	// After a save only time-based sort orders change.
	public void on_note_saved () {
		var settings = new Settings (Config.APP_ID);
		var order = settings.get_int ("note-sort-order");
		if (order == 0 || order == 1) update_note_sort_order ();
	}

	public void update_notebook_sort_order () {
		var notebook_provider = window_model.notebook_provider;
		if (notebook_provider != null) {
			var current_note = window_model.note;
			notebook_provider.unload ();
			notebook_provider.load ();
			window_model.open_note_in_notebook (current_note);
		}
	}

	private void on_format_bold () { edit_view.format_selection_bold (); }
	private void on_format_italic () { edit_view.format_selection_italic (); }
	private void on_format_strikethrough () { edit_view.format_selection_strikethrough (); }
	private void on_format_highlight () { edit_view.format_selection_highlight (); }
	private void on_insert_link () { edit_view.insert_link (); }
	private void on_insert_code_span () { edit_view.insert_code_span (); }
	private void on_insert_horizontal_rule () { edit_view.insert_horizontal_rule (); }
	private void on_format_bullet_list () { edit_view.format_bullet_list (); }
	private void on_format_numbered_list () { edit_view.format_numbered_list (); }
	private void on_format_checklist () { edit_view.format_checklist (); }
	private void on_format_quote () { edit_view.format_quote (); }
	private void on_insert_code_block () { edit_view.insert_code_block (); }
	private void on_insert_table () { edit_view.insert_table (); }
	private void on_insert_image () { edit_view.insert_image (); }
	private void on_insert_mermaid () { edit_view.insert_mermaid (); }
	private void on_insert_drawio () { edit_view.new_drawing_in_note (DiagramKind.DRAWIO); }
	private void on_insert_drawing () { edit_view.new_drawing_in_note (DiagramKind.EXCALIDRAW); }

	private void update_sidebar_scroll () {
		var v = notebook_notes_list_scroller.vadjustment.value;
		if (v == 0 || notes_search_bar.search_mode_enabled) headerbar_sidebar.remove_css_class ("overlaid");
		else headerbar_sidebar.add_css_class ("overlaid");
		if (v == 0) notes_search_bar.remove_css_class ("overlaid");
		else notes_search_bar.add_css_class ("overlaid");
	}

	private void on_searchbar_mode_changed () {
		var enabled = notes_search_bar.search_mode_enabled;
		update_sidebar_scroll ();
		notebooks_bar.all_button_enabled = enabled;
		if (!enabled && window_model.state == WindowModel.State.ALL) {
			if (window_model.notebooks_model.get_n_items () != 0) {
				window_model.select_notebook_at (0);
			} else {
				window_model.set_notebook (null);
			}
		}
	}

	/*
	 * Reading mode (the note formatted) and editing.
	 */

	// Set while creating a note, so it opens for writing.
	private bool opening_new_note = false;

	public void toggle_reading () {
		var note = window_model.note;
		if (note == null || !note.is_markdown) return;
		edit_view.reading = !edit_view.reading;
	}

	private void update_edit_mode_button () {
		var note = window_model.note;
		button_edit_mode.visible = note != null && note.is_markdown && window_model.state == WindowModel.State.NOTEBOOK;
		button_edit_mode.active = !edit_view.reading;
		button_edit_mode.tooltip_text = edit_view.reading ? _("Edit Note (Ctrl+R)") : _("Show Formatted (Ctrl+R)");
	}

	// A link clicked in reading mode: notes open here, web links in the browser.
	private void open_link (string uri) {
		if (uri.has_prefix ("file://")) {
			var path = File.new_for_uri (uri.split ("#")[0].split ("?")[0]).get_path ();
			if (path == null) return;
			var nb = window_model.notebook;
			if (nb != null) {
				foreach (var n in nb.loaded_notes) {
					if (n.path == path) {
						window_model.select_note (n);
						return;
					}
				}
			}
			if (GLib.FileUtils.test (path, FileTest.IS_DIR)) {
				// A folder of the notebook: its README, if any.
				foreach (var readme in new string[] { "README.md", "readme.md", "index.md" }) {
					var p = Path.build_filename (path, readme);
					if (nb != null) foreach (var n in nb.loaded_notes) {
						if (n.path == p) {
							window_model.select_note (n);
							return;
						}
					}
				}
				open_folder (path);
				return;
			}
			if (!GLib.FileUtils.test (path, FileTest.EXISTS)) {
				toast (_("File not found: %s").printf (path));
				return;
			}
		}
		try {
			AppInfo.launch_default_for_uri (uri, null);
		} catch (Error e) {
			toast (Strings.COULDNT_FIND_APP_TO_HANDLE_URIS);
		}
	}

	private void update_editability () {
		edit_view.is_editable = window_model.note != null && window_model.state == WindowModel.State.NOTEBOOK;
		var link = window_model.note != null ? window_model.note.link : null;
		edit_view.set_link (link);
		// Formatting and inserting change the text: off while it's read-only.
		var locked = edit_view.link_locked;
		foreach (var entry in ACTIONS) {
			var name = entry.name;
			if (name.has_prefix ("format-") || name.has_prefix ("insert-")) {
				var action = lookup_action (name) as SimpleAction;
				if (action != null) action.set_enabled (!locked);
			}
		}
	}

	/*
	 * Linked folders (a folder of the user's, shown inside a notebook without
	 * copying). Read-only until the user allows editing, until the app closes.
	 */

	public delegate void LinkAction ();

	// Runs `then` right away if `link` can be changed; otherwise asks first.
	public void with_link_edit (LinkedFolder? link, owned LinkAction then) {
		if (link == null || link.editable) {
			then ();
			return;
		}
		request_link_edit (link, (owned) then);
	}

	public void request_link_edit (LinkedFolder link, owned LinkAction? then = null) {
		var dialog = new Adw.AlertDialog (_("Allow Editing?"),
			_("“%s” is a linked folder: its files are in %s, outside Dev Notes.\n\nAllow Dev Notes to change them until the app closes?").printf (link.name, link.source));
		dialog.add_response ("cancel", Strings.CANCEL);
		dialog.add_response ("allow", _("Allow Editing"));
		dialog.set_response_appearance ("allow", Adw.ResponseAppearance.SUGGESTED);
		dialog.close_response = "cancel";
		dialog.response.connect ((response) => {
			if (response != "allow") return;
			LinkedFolders.allow_edit (link.source);
			update_editability ();
			if (then != null) then ();
		});
		dialog.present (this);
	}

	public void request_link_folder (Notebook notebook) {
		var lnb = notebook as LocalNotebook;
		if (lnb == null) return;
		var chooser = new Gtk.FileDialog () {
			title = _("Link a Folder to “%s”").printf (notebook.name),
			accept_label = _("Link"),
		};
		chooser.select_folder.begin (this, null, (obj, res) => {
			try {
				var folder = chooser.select_folder.end (res);
				if (folder == null || folder.get_path () == null) return;
				link_folder_from_ui (lnb, folder.get_path ());
			} catch (Error e) {
				if (e is Gtk.DialogError.DISMISSED || e is Gtk.DialogError.CANCELLED) return;
				toast (e.message);
			}
		});
	}

	// After the folder was chosen: asks the name it gets in the notebook.
	public void link_folder_from_ui (LocalNotebook lnb, string source) {
		lnb.load ();
		// The folder's own name, unless the user gives it a nickname.
		var suggested = LinkedFolders.unique_name (lnb, Path.get_basename (source));
		ask_name (_("Link Folder"), _("Name in “%s” (the folder itself keeps its name):\n%s").printf (lnb.name, source),
				suggested, _("Link"), (name) => {
			if (!check_folder_name (name)) return;
			try {
				var link = LinkedFolders.add (lnb, source, name.strip ());
				if (window_model.notebook != lnb) window_model.select_notebook (lnb);
				window_model.reload_current_notebook ();
				toast (_("Linked “%s” (read-only until you allow editing)").printf (link.name));
			} catch (Error e) {
				toast (e.message);
			}
		});
	}

	public void request_unlink_folder (NoteFolder folder) {
		var link = folder.link;
		if (link == null) return;
		var dialog = new Adw.AlertDialog (_("Unlink Folder?"),
			_("“%s” stops showing in “%s”. Its files stay where they are: %s").printf (link.name, link.notebook, link.source));
		dialog.add_response ("cancel", Strings.CANCEL);
		dialog.add_response ("unlink", _("Unlink"));
		dialog.set_response_appearance ("unlink", Adw.ResponseAppearance.DESTRUCTIVE);
		dialog.close_response = "cancel";
		dialog.response.connect ((response) => {
			if (response != "unlink") return;
			try {
				if (window_model.note != null && window_model.note.link == link) window_model.update_note (null, this);
				LinkedFolders.remove (link.notebook, link.name);
				if (window_model.current_folder == link.name || window_model.current_folder.has_prefix (link.name + "/"))
					window_model.current_folder = "";
				window_model.reload_current_notebook ();
			} catch (Error e) {
				toast (e.message);
			}
		});
		dialog.present (this);
	}

	// Renames only the link (its name in the notebook), never the folder.
	public void request_rename_link (NoteFolder folder) {
		var link = folder.link;
		var lnb = folder.notebook as LocalNotebook;
		if (link == null || lnb == null) return;
		ask_name (_("Rename Linked Folder"), _("Only the name in the notebook changes. The folder stays as it is:\n%s").printf (link.source),
				link.name, Strings.RENAME, (name) => {
			if (!check_folder_name (name)) return;
			try {
				var old_name = link.name;
				// The open note's path changes with the name: close it first.
				if (window_model.note != null && window_model.note.link == link) {
					save_current_note ();
					window_model.update_note (null, this);
				}
				var renamed = LinkedFolders.rename (lnb, old_name, name);
				var cf = window_model.current_folder;
				if (cf == old_name || cf.has_prefix (old_name + "/"))
					window_model.current_folder = renamed.name + cf.substring (old_name.length);
				window_model.reload_current_notebook ();
			} catch (ProviderError e) {
				toast (e.message);
			}
		});
	}

	private LinkedFolder? link_of_folder (string folder) {
		var lnb = window_model.notebook as LocalNotebook;
		return lnb != null ? lnb.link_for (folder) : null;
	}

	private bool is_sidebar_hidden() {
		return leaflet.collapsed || !sidebar_revealer.reveal_child;

	}

	private void update_title_buttons () {
		headerbar_edit_view.show_start_title_buttons = is_sidebar_hidden ();
		update_note_title ();
	}

	private void update_note_title () {
		var note = window_model.note;
		var show = is_sidebar_hidden () && note != null;
		note_subtitle.label = show ? note.notebook.name : null;
		note_subtitle.visible = show;
	}

	private void update_notebook_subtitle () {
		if (window_model.state != WindowModel.State.NOTEBOOK) return;
		var folder = window_model.current_folder;
		notebook_title.subtitle = folder == "" ? null : folder;
	}

	private void on_update_state (WindowModel.State state, NoteContainer? container, bool is_note_clicked = false) {
		button_create_note.visible = state == WindowModel.State.NOTEBOOK;
		button_create_folder.visible = state == WindowModel.State.NOTEBOOK && container is LocalNotebook;
		button_empty_trash.visible = state == WindowModel.State.TRASH;

		var notebook = (container is Notebook) ? container as Notebook : null;
		update_editability ();
		recolor (notebook);

		if (container != null) {
			set_text_view_state (state == WindowModel.State.TRASH ? TextViewState.EMPTY_TRASH : TextViewState.EMPTY_NOTEBOOK);
			notebook_title.title = container.name;
			notebook_title.subtitle = state == WindowModel.State.TRASH ? Strings.X_NOTES.printf (container.get_n_items ()) : null;
			notebook_title.update_property (Gtk.AccessibleProperty.LABEL, container.name, -1);

			var factory = new Gtk.SignalListItemFactory ();
			factory.setup.connect (on_notebook_notes_list_factory_setup);
			factory.bind.connect (on_notebook_notes_list_factory_bind);
			notebook_notes_list.factory = factory;

			update_notebook_subtitle ();
			navigate_to_notes ();

			var lnb = container as LocalNotebook;
			if (lnb != null && lnb.is_external && !lnb.available) {
				toast (_("Folder “%s” not found. Edit the notebook to choose another location.").printf (lnb.path));
			}
		} else {
			notebook_notes_list.factory = null;
			notebook_title.title = null;
			notebook_title.subtitle = null;
			set_text_view_state (TextViewState.NO_NOTEBOOK);
		}
	}

	private void on_notebook_notes_list_factory_setup (Object obj) {
		var li = obj as Gtk.ListItem;
		if (li != null ) {
			li.child = new SidebarItem (this);
		}
	}

	private void on_notebook_notes_list_factory_bind (Object obj) {
		var list_item = obj as Gtk.ListItem;
		var widget = list_item.child as SidebarItem;
		widget.bind (list_item.item);
	}

	private enum TextViewState {
		TEXT_VIEW,
		EMPTY_NOTEBOOK,
		EMPTY_TRASH,
		NO_NOTEBOOK,
		EXTERNAL_FILE,
		OVERVIEW
	}

	private void set_text_view_state (TextViewState state) {
		if (state == TextViewState.EMPTY_NOTEBOOK && should_show_overview ()) state = TextViewState.OVERVIEW;
		if (overview != null) {
			var was_visible = overview_container.visible;
			overview_container.visible = state == TextViewState.OVERVIEW;
			if (state == TextViewState.OVERVIEW) {
				note_title.label = _("%s · Overview").printf (window_model.notebook.name);
				if (!was_visible) overview.refresh ();
				else overview.queue_refresh ();
			} else if (was_visible) {
				overview.hide_preview ();
				if (state != TextViewState.TEXT_VIEW) note_title.label = null;
			}
			button_overview.visible = state == TextViewState.TEXT_VIEW
				&& window_model.state == WindowModel.State.NOTEBOOK
				&& overview_settings.get_boolean ("notebook-overview");
		}
		text_view_empty_notebook.visible = state == TextViewState.EMPTY_NOTEBOOK;
		text_view_empty_trash.visible = state == TextViewState.EMPTY_TRASH;
		text_view_no_notebook.visible = state == TextViewState.NO_NOTEBOOK;
		edit_view.visible = state == TextViewState.TEXT_VIEW;
		button_more_menu.visible = state == TextViewState.TEXT_VIEW && edit_view.is_editable;
		button_open_in_notebook.visible = state == TextViewState.TEXT_VIEW && window_model.state == WindowModel.State.ALL;
		external_file_type_notebook.visible = state == TextViewState.EXTERNAL_FILE;
	}

	private void recolor (Notebook? notebook) {
		var rgba = Gdk.RGBA ();
		var light_rgba = Gdk.RGBA ();
		var rgb = (notebook == null) ? Color.RGB () : Color.RGBA_to_rgb (notebook.color);
		var hsl = Color.rgb_to_hsl (rgb);
		{
			hsl.l = 0.5f;
			Color.hsl_to_rgb (hsl, out rgb);
			Color.rgb_to_RGBA (rgb, out rgba);
			hsl.l = 0.7f;
			Color.hsl_to_rgb (hsl, out rgb);
			Color.rgb_to_RGBA (rgb, out light_rgba);
		}
		if (last_css_provider != null)
			Gtk.StyleContext.remove_provider_for_display (display, last_css_provider);
		var css = new Gtk.CssProvider ();
		css.load_from_string (@"@define-color theme_color $rgba;@define-color notebook_light_color $light_rgba;");
		Gtk.StyleContext.add_provider_for_display (display, css, -1);
		last_css_provider = css;
		edit_view.theme_color = rgba;
	}

	public void request_edit_note (Note note) {
		var popup = new NoteCreatePopup (this, note);
		popup.title = Strings.RENAME_NOTE;
		popup.present (this);
	}

	public void request_move_note (Note note) {
		if (note.link != null) {
			toast (_("Notes in a linked folder stay in their folder"));
			return;
		}
		current_note = note;
		var popup = new NotebookSelectionPopup (
			window_model.notebook_provider,
			Strings.MOVE_TO_NOTEBOOK,
			Strings.MOVE,
			on_notebook_selection_popup
		);
		popup.present (this);
	}

	private void on_notebook_selection_popup (Notebook dest_notebook) {
		if (!window_model.move_note (current_note, dest_notebook))
			toast (Strings.NOTE_X_ALREADY_EXISTS_IN_X.printf (current_note.name, dest_notebook.name));
	}

	public void request_delete_note (Note note, bool is_trash = false) {
		current_note = note;
		current_note_in_trash = is_trash;

		show_confirmation_popup (
			Strings.DELETE_NOTE,
			Strings.DELETE_NOTE_CONFIRMATION.printf (note.name),
			on_request_delete_note
		);
	}

	private void on_request_delete_note () {
		try_delete_note (current_note, current_note_in_trash);
	}

	public void request_empty_trash () {
		show_confirmation_popup (
			Strings.EMPTY_TRASH,
			Strings.EMPTY_TRASH_CONFIRMATION,
			on_request_empty_trash
		);
	}

	private void on_request_empty_trash () {
		window_model.update_note (null, this);
		window_model.empty_trash ();
	}

	public void request_new_notebook () {
		var popup = new NotebookCreatePopup (this);
		popup.title = Strings.NEW_NOTEBOOK;
		popup.present (this);
	}

	public void request_edit_notebook (Notebook notebook) {
		var popup = new NotebookCreatePopup (this, notebook);
		popup.title = Strings.EDIT_NOTEBOOK;
		popup.present (this);
	}

	public void request_delete_notebook (Notebook notebook) {
		current_notebook = notebook;

		if (notebook.is_external) {
			var dialog = new Adw.AlertDialog (
				_("Remove Notebook"),
				_("Remove “%s” from Dev Notes?\n\nThe folder %s and its files will not be deleted.").printf (notebook.name, notebook.path)
			);
			dialog.add_response ("cancel", Strings.CANCEL);
			dialog.add_response ("do", _("Remove"));
			dialog.set_response_appearance ("do", Adw.ResponseAppearance.DESTRUCTIVE);
			dialog.close_response = "cancel";
			dialog.response.connect ((response) => {
				if (response == "do") on_request_delete_notebook ();
			});
			dialog.present (this);
			return;
		}

		show_confirmation_popup (
			Strings.DELETE_NOTEBOOK,
			Strings.DELETE_NOTEBOOK_CONFIRMATION.printf (notebook.name),
			on_request_delete_notebook
		);
	}

	private void on_request_delete_notebook () {
		try_delete_notebook (current_notebook);
	}

	public void try_create_note (string name) {
		if (name.contains ("/")) {
			toast (Strings.NOTE_NAME_SHOULDNT_CONTAIN_RESERVED_CHAR);
			return;
		}
		if (name.replace(" ", "").length == 0) {
			toast (Strings.NOTE_NAME_SHOULDNT_BE_BLANK);
			return;
		}
		var link = link_of_folder (window_model.current_folder);
		if (link != null && !link.editable) {
			request_link_edit (link, () => try_create_note (name));
			return;
		}
		try {
			opening_new_note = true;
			window_model.create_note (name);
		} catch (ProviderError e) {
			opening_new_note = false;
			if (e is ProviderError.ALREADY_EXISTS)
				toast (Strings.NOTE_X_ALREADY_EXISTS.printf (name));
			else if (e is ProviderError.COULDNT_CREATE_FILE)
				toast (Strings.COULDNT_CREATE_NOTE);
			else
				toast (Strings.UNKNOWN_ERROR);
		}
	}

	public bool try_rename_note (Note note, string file_name) {
		if (note.link != null && !note.link.editable) {
			request_link_edit (note.link, () => try_rename_note (note, file_name));
			return false;
		}
		var dot_i = file_name.last_index_of_char ('.');
		var extension = (dot_i == -1) ? "md" : file_name.substring (dot_i + 1);
		var name = (dot_i == -1) ? file_name : file_name.substring (0, dot_i);

		if (name.contains ("/")) {
			toast (Strings.NOTE_NAME_SHOULDNT_CONTAIN_RESERVED_CHAR);
			return false;
		}
		if (name.replace(" ", "").length == 0) {
			toast (Strings.NOTE_NAME_SHOULDNT_BE_BLANK);
			return false;
		}
		try {
			// Check to see if the note we're renaming is the current note displayed, if so, save
			// the current note before rename, then update the note title and note display,
			// otherwise just update the note on disk.
			if (window_model.note == note) {
				save_current_note();
				window_model.change_note (note, name, extension, true);
				note_title.label = (note.is_markdown) ? note.name : note.file_name;
			} else {
				window_model.change_note (note, name, extension, false);
			}

			// Rebuild the list so the new name shows (and sorts) correctly.
			window_model.refresh_notes_view ();

			return true;
		} catch (ProviderError e) {
			if (e is ProviderError.ALREADY_EXISTS)
				toast (Strings.NOTE_X_ALREADY_EXISTS.printf (name));
			else if (e is ProviderError.COULDNT_CREATE_FILE)
				toast (Strings.COULDNT_CHANGE_NOTE);
			else
				toast (Strings.UNKNOWN_ERROR);
			return false;
		}
	}

	public void try_delete_note (Note note, bool is_trash = false) {
		if (!is_trash && note.link != null && !note.link.editable) {
			request_link_edit (note.link, () => try_delete_note (note, is_trash));
			return;
		}
		try {
			var pos = window_model.find_position (note);
			window_model.update_note (null, this);

			note.notebook.delete_note (note);
			window_model.refresh_notes_view ();

			// Select the next note DOWN the list (or the previous one).
			var next = window_model.note_near (pos);
			if (next != null) {
				var i = window_model.find_position (next);
				if (i >= 0) window_model.select_note_at (i);
				window_model.update_note (next, this);
			}

			if (!is_trash) toast (Strings.NOTE_TRASHED.printf (note.name));
		} catch (ProviderError e) {
			if (e is ProviderError.COULDNT_DELETE)
				toast (Strings.COULDNT_DELETE_NOTE);
			else
				toast (Strings.UNKNOWN_ERROR);
		}
	}

	/*
	 * Folders
	 */

	public delegate void NameCallback (string name);

	// Clicks on the empty part of the notes list: left click makes the
	// notebook root the target for new items, right click offers to create
	// a note or folder there.
	private void setup_notes_list_background () {
		var click = new Gtk.GestureClick () { button = 0 };
		click.released.connect ((n, x, y) => {
			if (is_on_list_row (x, y)) return;
			if (window_model.state != WindowModel.State.NOTEBOOK) return;
			window_model.select_root ();
			if (click.get_current_button () == Gdk.BUTTON_SECONDARY) show_root_menu (x, y);
		});
		notebook_notes_list.add_controller (click);
	}

	private bool is_on_list_row (double x, double y) {
		var w = notebook_notes_list.pick (x, y, Gtk.PickFlags.DEFAULT);
		while (w != null && w != notebook_notes_list) {
			if (w is SidebarItem) return true;
			w = w.get_parent ();
		}
		return false;
	}

	private void show_root_menu (double x, double y) {
		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
		var new_note = new Gtk.Button () { child = new Gtk.Label (Strings.NEW_NOTE) { halign = Gtk.Align.START } };
		var new_folder = new Gtk.Button () { child = new Gtk.Label (_("New Folder…")) { halign = Gtk.Align.START } };
		foreach (var b in new Gtk.Button[] { new_note, new_folder }) {
			b.add_css_class ("flat");
			b.add_css_class ("modelbutton");
			box.append (b);
		}
		var popover = new Gtk.Popover () { child = box, has_arrow = true, autohide = true };
		popover.add_css_class ("custom-popover-menu");
		popover.set_parent (notebook_notes_list);
		popover.pointing_to = Gdk.Rectangle () { x = (int) x, y = (int) y, width = 1, height = 1 };
		popover.closed.connect (() => popover.unparent ());
		new_note.clicked.connect (() => { popover.popdown (); create_note_in_folder (""); });
		new_folder.clicked.connect (() => { popover.popdown (); request_new_folder (""); });
		popover.popup ();
	}

	// Asks for a name in a small dialog.
	private void ask_name (string heading, string? body, string initial, string accept, owned NameCallback callback) {
		var dialog = new Adw.AlertDialog (heading, body);
		var entry = new Gtk.Entry () {
			text = initial,
			activates_default = true,
		};
		dialog.extra_child = entry;
		dialog.add_response ("cancel", Strings.CANCEL);
		dialog.add_response ("ok", accept);
		dialog.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
		dialog.default_response = "ok";
		dialog.close_response = "cancel";
		dialog.response.connect ((response) => {
			if (response == "ok") callback (entry.text);
		});
		dialog.present (this);
		entry.grab_focus ();
	}

	private bool check_folder_name (string name) {
		if (name.contains ("/")) {
			toast (_("Folder names cannot contain a “/”"));
			return false;
		}
		if (!LocalNotebook.is_valid_folder_name (name)) {
			toast (_("Invalid folder name"));
			return false;
		}
		return true;
	}

	// Asks for the name and location of a new folder. `parent` is the
	// preselected location ("" = notebook root).
	public void request_new_folder (string parent = "") {
		var nb = window_model.notebook as LocalNotebook;
		if (nb == null) {
			toast (Strings.CREATE_NOTEBOOK_BEFORE_CREATING_NOTE);
			return;
		}
		var locations = new Gee.ArrayList<string> ();
		locations.add ("");
		locations.add_all (nb.folders);
		var labels = new Gtk.StringList (null);
		uint selected = 0;
		for (int i = 0; i < locations.size; i++) {
			labels.append (locations[i] == "" ? _("(Notebook root)") : locations[i]);
			if (locations[i] == parent) selected = i;
		}

		var entry = new Gtk.Entry () {
			activates_default = true,
			placeholder_text = _("Folder Name"),
		};
		var location = new Gtk.DropDown (labels, null) { selected = selected };
		var location_label = new Gtk.Label (_("Location")) { xalign = 0 };
		location_label.add_css_class ("caption-heading");
		location_label.add_css_class ("dim-label");
		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
		box.append (entry);
		box.append (location_label);
		box.append (location);

		var dialog = new Adw.AlertDialog (_("New Folder"), null);
		dialog.extra_child = box;
		dialog.add_response ("cancel", Strings.CANCEL);
		dialog.add_response ("ok", _("Create"));
		dialog.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
		dialog.default_response = "ok";
		dialog.close_response = "cancel";
		dialog.response.connect ((response) => {
			if (response != "ok") return;
			var i = (int) location.selected;
			create_folder_from_ui (i >= 0 && i < locations.size ? locations[i] : "", entry.text);
		});
		dialog.present (this);
		entry.grab_focus ();
	}

	public bool create_folder_from_ui (string parent, string name) {
		if (!check_folder_name (name)) return false;
		var link = link_of_folder (parent);
		if (link != null && !link.editable) {
			request_link_edit (link, () => create_folder_from_ui (parent, name));
			return false;
		}
		try {
			window_model.create_folder (parent, name);
			return true;
		} catch (ProviderError e) {
			if (e is ProviderError.ALREADY_EXISTS)
				toast (_("Folder “%s” already exists").printf (name.strip ()));
			else
				toast (_("Could not create folder"));
			return false;
		}
	}

	public void request_rename_folder (NoteFolder folder) {
		if (folder.is_link_root) {
			request_rename_link (folder);
			return;
		}
		ask_name (_("Rename Folder"), null, folder.name, Strings.RENAME, (name) => {
			if (!check_folder_name (name)) return;
			try {
				save_current_note ();
				window_model.rename_folder (folder.rel_path, name);
			} catch (ProviderError e) {
				if (e is ProviderError.ALREADY_EXISTS)
					toast (_("Folder “%s” already exists").printf (name.strip ()));
				else
					toast (_("Could not rename folder"));
			}
		});
	}

	public void request_delete_folder (NoteFolder folder) {
		var lnb = folder.notebook as LocalNotebook;
		var count = lnb != null ? lnb.count_notes_in (folder.rel_path) : 0;
		var description = count == 0
			? _("Move the folder “%s” to the trash?").printf (folder.rel_path)
			: ngettext ("Move the folder “%s” and its %u note to the trash?",
				"Move the folder “%s” and its %u notes to the trash?", count).printf (folder.rel_path, count);
		var dialog = new Adw.AlertDialog (_("Delete Folder"), description);
		dialog.add_response ("cancel", Strings.CANCEL);
		dialog.add_response ("do", _("Move to Trash"));
		dialog.set_response_appearance ("do", Adw.ResponseAppearance.DESTRUCTIVE);
		dialog.close_response = "cancel";
		dialog.response.connect ((response) => {
			if (response != "do") return;
			try {
				window_model.delete_folder (folder.rel_path);
				toast (Strings.NOTE_TRASHED.printf (folder.name));
			} catch (ProviderError e) {
				toast (_("Could not delete folder"));
			}
		});
		dialog.present (this);
	}

	public void create_note_in_folder (string folder) {
		window_model.current_folder = folder;
		var app = get_application ();
		if (app != null) app.activate_action ("new-note", null);
	}

	public void request_move_note_to_folder (Note note) {
		var nb = note.notebook;
		var root_label = _("(Notebook root)");
		var paths = new Gee.ArrayList<string> ();
		paths.add ("");
		paths.add_all (nb.folders);
		var labels = new Gtk.StringList (null);
		uint selected = 0;
		for (int i = 0; i < paths.size; i++) {
			labels.append (paths[i] == "" ? root_label : paths[i]);
			if (paths[i] == note.folder) selected = i;
		}
		var dropdown = new Gtk.DropDown (labels, null) { selected = selected };
		var dialog = new Adw.AlertDialog (_("Move to Folder"), note.name);
		dialog.extra_child = dropdown;
		dialog.add_response ("cancel", Strings.CANCEL);
		dialog.add_response ("move", Strings.MOVE);
		dialog.set_response_appearance ("move", Adw.ResponseAppearance.SUGGESTED);
		dialog.default_response = "move";
		dialog.close_response = "cancel";
		dialog.response.connect ((response) => {
			if (response != "move") return;
			var i = (int) dropdown.selected;
			if (i < 0 || i >= paths.size) return;
			try_move_note_to_folder (note, paths[i]);
		});
		dialog.present (this);
	}

	// Drag and drop in the notes list: a note or a folder dropped into
	// `folder` ("" = the notebook root).
	public bool drop_into (Value value, string folder) {
		var obj = value.get_object ();
		var note = obj as Note;
		if (note != null) {
			try_move_note_to_folder (note, folder);
			return true;
		}
		var moved = obj as NoteFolder;
		if (moved != null) {
			try_move_folder (moved, folder);
			return true;
		}
		return false;
	}

	public void try_move_folder (NoteFolder folder, string parent) {
		if (folder.parent_path == parent || folder.rel_path == parent) return;
		if (parent.has_prefix (folder.rel_path + "/")) {
			toast (_("A folder can't go inside itself"));
			return;
		}
		if (folder.link != null || link_of_folder (parent) != null) {
			toast (_("Folders can't be moved into or out of a linked folder"));
			return;
		}
		try {
			save_current_note ();
			window_model.move_folder (folder.rel_path, parent);
		} catch (ProviderError e) {
			if (e is ProviderError.ALREADY_EXISTS)
				toast (_("Folder “%s” already exists there").printf (folder.name));
			else
				toast (_("Could not move folder"));
		}
	}

	// The notes list can be made wider (or narrower) by dragging its right
	// edge; the width is remembered.
	private const int SIDEBAR_MIN = 264;
	private const int CONTENT_MIN = 360;

	private void setup_sidebar_resize () {
		var handle = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
			width_request = 6,
			vexpand = true,
			tooltip_text = _("Drag to resize the list; double-click to reset"),
		};
		handle.add_css_class ("sidebar-resize-handle");
		handle.set_cursor_from_name ("col-resize");
		sidebar_content.append (handle);

		int start = 0;
		var drag = new Gtk.GestureDrag ();
		drag.drag_begin.connect (() => start = leaflet.sidebar.get_width ());
		drag.drag_update.connect ((dx, dy) => set_sidebar_width (start + (int) dx));
		drag.drag_end.connect (() => window_state.set_int ("sidebar-width", (int) leaflet.max_sidebar_width));
		handle.add_controller (drag);

		var reset = new Gtk.GestureClick ();
		reset.pressed.connect ((n) => {
			if (n != 2) return;
			window_state.set_int ("sidebar-width", 0);
			apply_sidebar_width ();
		});
		handle.add_controller (reset);

		apply_sidebar_width ();
		notify["default-width"].connect (apply_sidebar_width);
	}

	private void apply_sidebar_width () {
		var saved = window_state.get_int ("sidebar-width");
		if (saved <= 0) {
			leaflet.min_sidebar_width = SIDEBAR_MIN;
			leaflet.max_sidebar_width = 280;
			leaflet.sidebar_width_fraction = 0.25;
			return;
		}
		set_sidebar_width (saved);
	}

	public int leaflet_sidebar_width () {
		return leaflet.sidebar.get_width ();
	}

	public void set_sidebar_width (int width) {
		var total = get_width () > 0 ? get_width () : default_width;
		var limit = int.max (SIDEBAR_MIN, total - CONTENT_MIN);
		var w = width.clamp (SIDEBAR_MIN, limit);
		leaflet.sidebar_width_fraction = 1.0;
		leaflet.min_sidebar_width = w;
		leaflet.max_sidebar_width = w;
	}

	// Drops on the empty part of the notes list go to the notebook root.
	private void setup_root_drop () {
		var target = new Gtk.DropTarget (Type.INVALID, Gdk.DragAction.MOVE);
		target.set_gtypes ({ typeof (Note), typeof (NoteFolder) });
		target.drop.connect ((value, x, y) => {
			if (window_model.state != WindowModel.State.NOTEBOOK) return false;
			return drop_into (value, "");
		});
		notebook_notes_list_scroller.add_controller (target);
	}

	public void try_move_note_to_folder (Note note, string folder) {
		if (note.folder == folder) return;
		if (!(note.notebook is LocalNotebook)) return;
		if (note.link != link_of_folder (folder)) {
			toast (_("Notes can't be moved into or out of a linked folder"));
			return;
		}
		if (note.link != null && !note.link.editable) {
			request_link_edit (note.link, () => try_move_note_to_folder (note, folder));
			return;
		}
		try {
			if (window_model.note == note) save_current_note ();
			window_model.move_note_to_folder (note, folder);
		} catch (ProviderError e) {
			if (e is ProviderError.ALREADY_EXISTS)
				toast (Strings.NOTE_X_ALREADY_EXISTS.printf (note.name));
			else
				toast (Strings.COULDNT_CHANGE_NOTE);
		}
	}

	public void open_folder (string path) {
		var uri = File.new_for_path (path).get_uri ();
		try {
			AppInfo.launch_default_for_uri (uri, null);
		} catch (Error e) {
			toast (Strings.COULDNT_FIND_APP_TO_HANDLE_URIS);
		}
	}

	public void try_export_note (Note note, File file) {
		FileUtils.save_to (file, window_model.current_buffer.get_all_text ());
		toast (Strings.SAVED_X_TO_X.printf (note.name, file.get_path ()));
	}

	public void try_restore_note (Note note) {
		try {
			window_model.restore_note (note);
			{
				var n = window_model.notebook_provider.notebooks;
				var i = 0;
				while (i < n.size) {
					if (n[i].name == note.notebook.name)
						break;
					i++;
				}
				if (i == n.size) {
					window_model.notebook_provider.unload ();
					window_model.notebook_provider.load ();
					window_model.update_notebooks ();
				}
			}

			toast (Strings.NOTE_RESTORED.printf (note.name));
			window_model.select_notebook (note.notebook);
		} catch (ProviderError e) {
			if (e is ProviderError.COULDNT_MOVE) {
				toast (Strings.COULDNT_RESTORE_NOTE);
			} else if (e is ProviderError.ALREADY_EXISTS) {
				toast (Strings.NOTE_X_ALREADY_EXISTS_IN_X.printf (note.name, note.notebook.name));
			} else {
				toast (Strings.UNKNOWN_ERROR);
			}
		}
	}

	public void try_create_notebook (NotebookInfo info) {
		if (info.name.contains ("/")) {
			toast (Strings.NOTEBOOK_NAME_SHOULDNT_CONTAIN_RESERVED_CHAR);
			return;
		}
		if (info.name.replace(" ", "").length == 0) {
			toast (Strings.NOTEBOOK_NAME_SHOULDNT_BE_BLANK);
			return;
		}
		try {
			window_model.create_notebook (info);
		} catch (ProviderError e) {
			if (e is ProviderError.ALREADY_EXISTS)
				toast (Strings.NOTEBOOK_X_ALREADY_EXISTS.printf (info.name));
			else if (e is ProviderError.COULDNT_CREATE_FILE)
				toast (Strings.COULDNT_CREATE_NOTEBOOK);
			else
				toast (Strings.UNKNOWN_ERROR);
		}
	}

	public void try_change_notebook (Notebook notebook, NotebookInfo info) {
		if (info.name.contains ("/")) {
			toast (Strings.NOTEBOOK_NAME_SHOULDNT_CONTAIN_RESERVED_CHAR);
			return;
		}
		if (info.name.replace(" ", "").length == 0) {
			toast (Strings.NOTEBOOK_NAME_SHOULDNT_BE_BLANK);
			return;
		}
		try {
			window_model.change_notebook (notebook, info);
		} catch (ProviderError e) {
			if (e is ProviderError.ALREADY_EXISTS)
				toast (Strings.NOTEBOOK_X_ALREADY_EXISTS.printf (info.name));
			else if (e is ProviderError.COULDNT_CREATE_FILE)
				toast (Strings.COULDNT_CHANGE_NOTEBOOK);
			else
				toast (Strings.UNKNOWN_ERROR);
		}
	}

	public void try_delete_notebook (Notebook notebook) {
		try {
			window_model.delete_notebook (notebook);
		} catch (ProviderError e) {
			if (e is ProviderError.COULDNT_DELETE) {
				toast (Strings.COULDNT_DELETE_NOTEBOOK);
				message (e.message);
			}
			else
				toast (Strings.UNKNOWN_ERROR);
		}
	}

	public void show_confirmation_popup (
		string action_title,
		string action_description,
		owned Runnable callback
	) {
		var dialog = new Adw.AlertDialog (
			action_title,
			action_description
		);

		dialog.close_response = "cancel";
		dialog.add_response ("cancel", Strings.CANCEL);

		dialog.add_response ("do", action_title);
		dialog.set_response_appearance ("do", Adw.ResponseAppearance.DESTRUCTIVE);

		// Leave this lambda in place as we can't copy a delegate function (aka the callback) to use in another function.
		dialog.response.connect ((response_id) => {
			if (response_id == "do") {
				callback ();
			}
			dialog.close ();
		});
		dialog.present (this);
	}

	public void resize_toolbar () {
		edit_view.resize_toolbar ();
	}
}

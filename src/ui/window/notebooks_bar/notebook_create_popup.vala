
[GtkTemplate (ui = "/io/github/ronaldomafra/DevNotes/notebooks_bar/create_popup.ui")]
public class Folio.NotebookCreatePopup : Adw.Dialog {

	[GtkChild]
	unowned Gtk.Entry entry;

	[GtkChild]
	unowned Gtk.DropDown icon_type_dropdown;

	[GtkChild]
	unowned Gtk.Entry custom_icon_label;

	[GtkChild]
	unowned Gtk.ColorDialogButton button_color;

	[GtkChild]
	unowned Gtk.MenuButton button_icon;

	[GtkChild]
	unowned Gtk.GridView icon_grid;

	[GtkChild]
	unowned Gtk.Button button_create;

	[GtkChild]
	unowned NotebookPreview preview;

	[GtkChild]
	unowned Gtk.Label notebook_name_warning;

	[GtkChild]
	unowned Gtk.Entry location_entry;

	[GtkChild]
	unowned Gtk.Button location_pick_button;

	[GtkChild]
	unowned Gtk.Button location_clear_button;

	[GtkChild]
	unowned Gtk.Label location_hint;

	private Window window;
	private Gtk.SingleSelection model;
	private Notebook? notebook;
	private string notes_dir;
	private string original_notebook_name;

	private void on_factory_setup (Object obj) {
		var li = obj as Gtk.ListItem;
		if (li != null) {
			li.child = new Gtk.Image ();
		}
	}

	private void on_factory_bind (Object obj) {
		var list_item = obj as Gtk.ListItem;
		if (list_item != null) {
			var so = list_item.item as Gtk.StringObject;
			if (so != null) {
				var icon_name = so.string;
				var img = list_item.child as Gtk.Image;
				if (img != null) {
					img.icon_name = icon_name;
				}
			}
		}
	}

	// The folder chosen for the notebook, or null for the default one.
	private string? chosen_location () {
		var text = location_entry.text.strip ();
		return text == "" ? null : Provider.normalize_path (text);
	}

	private bool is_external_location {
		get { return (notebook == null || notebook.is_external) && chosen_location () != null; }
	}

	private void update_location_hint () {
		if (notebook != null && !notebook.is_external) {
			location_hint.label = _("Stored in the default notes folder.");
			return;
		}
		if (chosen_location () == null) {
			location_hint.label = _("The notebook will be a folder inside the default notes folder.");
		} else {
			location_hint.label = _("Notes are read and saved directly in this folder, so other apps can open them. Removing the notebook never deletes the folder.");
		}
	}

	private void on_location_changed () {
		update_location_hint ();
		on_entry_changed ();
	}

	private void on_location_pick_clicked () {
		var dialog = new Gtk.FileDialog () {
			title = _("Choose Notebook Folder"),
			modal = true,
		};
		var current = chosen_location ();
		if (current != null && File.new_for_path (current).query_exists ()) {
			dialog.initial_folder = File.new_for_path (current);
		}
		dialog.select_folder.begin (window, null, (obj, res) => {
			try {
				var folder = dialog.select_folder.end (res);
				if (folder == null || folder.get_path () == null) return;
				location_entry.text = folder.get_path ();
				if (entry.text.strip () == "") entry.text = folder.get_basename ();
			} catch (Error e) {
				// Dialog dismissed.
			}
		});
	}

	private void on_location_clear_clicked () {
		location_entry.text = "";
	}

	private void on_entry_changed () {
		preview.notebook_name = entry.text;
		var provider = window.window_model.notebook_provider;
		var name = entry.text;
		bool taken;
		if (is_external_location) {
			taken = provider.notebook_name_taken (name, notebook);
		} else {
			taken = name != original_notebook_name
				&& (File.new_for_path (notes_dir + "/" + name).query_exists () || provider.find_notebook (name) != null);
		}
		if (entry.text != "") {
			// If we're editing a notebook name, we can allow for that name to already exist.
			if (entry.text != original_notebook_name && taken) {
				notebook_name_warning.show ();
				button_create.set_sensitive (false);
			} else {
				notebook_name_warning.hide ();
				button_create.set_sensitive (true);
			}
		} else {
			notebook_name_warning.hide ();
			button_create.set_sensitive (false);
		}
	}

	private void on_icon_type_dropdown_item_selected () {
		preview.icon_type = NotebookIconType.from_int ((int)icon_type_dropdown.get_selected ());
		button_icon.visible = icon_type_dropdown.get_selected () == NotebookIconType.PREDEFINED_ICON;
		custom_icon_label.visible = icon_type_dropdown.get_selected () == NotebookIconType.CUSTOM_ICON;
	}

	private void on_button_color_changed () {
		preview.color = button_color.get_rgba ();
		recolor (button_color.get_rgba  ());
	}

	private void on_custom_icon_label_changed () {
		preview.notebook_info.custom_icon_label = custom_icon_label.get_text ();
	}

	public NotebookCreatePopup (Window window, Notebook? notebook = null) {
		Object ();

		this.window = window;
		this.notebook = notebook;

		model = new Gtk.SingleSelection (new Gtk.StringList ({
			"dialog-information-symbolic",
			"icon-food-symbolic",
			"icon-gaming-symbolic",
			"icon-music-symbolic",
			"icon-like-symbolic",
			"icon-heart-symbolic",
			"icon-star-symbolic",
			"icon-car-symbolic",
			"icon-travel-symbolic",
			"icon-home-symbolic",
			"icon-plus-symbolic",
			"icon-code-symbolic",
			"icon-settings-symbolic",
			"icon-science-symbolic",
			"icon-nature-symbolic",
			"icon-plant-symbolic",
			"icon-patch-symbolic",
			"icon-pin-symbolic",
			"icon-skull-symbolic",
			"icon-sport-symbolic",
			"icon-school-symbolic",
			"icon-work-symbolic",
			"icon-toki-symbolic",
			"icon-toki-pona-symbolic"
		}));

		model.selection_changed.connect (on_model_selection_changed);

		var factory = new Gtk.SignalListItemFactory ();

		factory.setup.connect (on_factory_setup);
		factory.bind.connect (on_factory_bind);

		icon_grid.model = model;
		icon_grid.factory = factory;

		// Setup a variable to use if we're editing a notebook name.
		original_notebook_name = "";

		if (notebook != null) {
			original_notebook_name = notebook.name;
			button_create.label = Strings.APPLY;
			preview.notebook_info = new NotebookInfo (
				notebook.name,
				notebook.color,
				notebook.icon_type,
				notebook.info.icon_name,
				notebook.info.time_modified,
				notebook.info.custom_icon_label
			);
			button_color.rgba = notebook.color;
			entry.text = notebook.name;
			icon_type_dropdown.set_selected (notebook.icon_type);
			if (notebook.icon_type == NotebookIconType.PREDEFINED_ICON) { button_icon.visible = true; }
			for (uint i = 0; i < model.get_n_items (); i++) {
				var v = model.get_item (i);
				var so = v as Gtk.StringObject;
				if (so != null) {
					if (so.string == notebook.info.icon_name) {
						model.set_selected (i);
						break;
					}
				}
			}
			if (notebook.icon_type == NotebookIconType.CUSTOM_ICON) { custom_icon_label.visible = true; }
			custom_icon_label.set_text (notebook.info.custom_icon_label);
			if (notebook.is_external) {
				location_entry.text = notebook.path;
			} else {
				// Converting a notebook in place isn't supported: show where
				// it is, read-only.
				location_entry.text = notebook.path;
				location_entry.editable = false;
				location_entry.can_focus = false;
				location_pick_button.visible = false;
				location_clear_button.visible = false;
			}
			entry.activate.connect (change);
			button_create.clicked.connect (change);
		} else {
			icon_type_dropdown.set_selected (0);
			entry.activate.connect (create);
			button_create.clicked.connect (create);
			button_create.set_sensitive (false);
		}

		var settings = new Settings (Config.APP_ID);
		var path = settings.get_string ("notes-dir");

		notes_dir = path.has_prefix ("~/") ? Environment.get_home_dir () + path[1:] : path;

		entry.changed.connect (on_entry_changed);
		location_entry.changed.connect (on_location_changed);
		location_pick_button.clicked.connect (on_location_pick_clicked);
		location_clear_button.clicked.connect (on_location_clear_clicked);
		update_location_hint ();
		icon_type_dropdown.notify["selected-item"].connect (on_icon_type_dropdown_item_selected);
		button_color.notify["rgba"].connect (on_button_color_changed);
		custom_icon_label.changed.connect (on_custom_icon_label_changed);
		entry.changed ();
		//icon_type_dropdown.changed ();
		//button_color.color_set ();
		preview.color = button_color.get_rgba ();
		recolor (button_color.get_rgba  ());

		model.selection_changed (0, 1);
	}

	private void on_model_selection_changed () {
		var so = model.selected_item as Gtk.StringObject;
		if (so != null) {
			var icon_name = so.string;
			button_icon.icon_name = icon_name;
			preview.icon_name = icon_name;
		}
	}

	private void create () {
		var info = preview.notebook_info.copy ();
		info.custom_path = chosen_location ();
		close ();
		window.try_create_notebook (info);
	}

	private void change () {
		var info = preview.notebook_info.copy ();
		if (notebook.is_external) {
			info.custom_path = chosen_location () ?? notebook.path;
		} else {
			info.custom_path = null;
		}
		close ();
		window.try_change_notebook (notebook, info);
	}

	private Gtk.CssProvider? last_css_provider = null;
	private void recolor (Gdk.RGBA color) {
		var rgba = Gdk.RGBA ();
		var light_rgba = Gdk.RGBA ();
		var rgb = Color.RGBA_to_rgb (color);
		var hsl = Color.rgb_to_hsl (rgb);
		{
			hsl.l = 0.5f;
			Color.hsl_to_rgb (hsl, out rgb);
			Color.rgb_to_RGBA (rgb, out rgba);
			hsl.l = 0.7f;
			Color.hsl_to_rgb (hsl, out rgb);
			Color.rgb_to_RGBA (rgb, out light_rgba);
		}
		if (last_css_provider != null) {
			entry.get_style_context ().remove_provider (last_css_provider);
			button_create.get_style_context ().remove_provider (last_css_provider);
		}
		var css = new Gtk.CssProvider ();
		css.load_from_string (@"@define-color theme_color $rgba;@define-color notebook_light_color $light_rgba;");
		entry.get_style_context ().add_provider (css, -1);
		button_create.get_style_context ().add_provider (css, -1);
		last_css_provider = css;
	}
}

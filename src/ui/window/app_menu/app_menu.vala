
[GtkTemplate (ui = "/io/github/ronaldomafra/DevNotes/app_menu.ui")]
public class Folio.AppMenu : Adw.Bin {

	[GtkChild] unowned Gtk.PopoverMenu popover;

	construct {
		popover.add_child (new ThemeSelector (), "theme");
	}
}

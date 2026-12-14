/* main.vala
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

int main (string[] args) {
	// Self-test and README screenshots: keep config, data and cache in the
	// test folder. Flatpak always sets XDG_CONFIG_HOME & co. (so --env can't),
	// hence this, before anything asks GLib for those folders.
	var test_dir = Environment.get_variable ("DEVNOTES_SELFTEST");
	if (test_dir != null && test_dir != "") {
		Environment.set_variable ("XDG_CONFIG_HOME", test_dir + "/config", true);
		Environment.set_variable ("XDG_DATA_HOME", test_dir + "/xdg-data", true);
		Environment.set_variable ("XDG_CACHE_HOME", test_dir + "/cache", true);
	}
	Environment.set_prgname (Config.APP_ID);
	Intl.bindtextdomain (Config.APP_ID, Config.GNOMELOCALEDIR);
	Intl.bind_textdomain_codeset (Config.APP_ID, "UTF-8");
	Intl.textdomain (Config.APP_ID);
	Environment.set_application_name (Folio.Strings.APP_NAME);
	Gtk.init();
	GtkSource.init ();
	var app = new Folio.Application ();
	return app.run (args);
}

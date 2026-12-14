/* notes.vala
 *
 * Acesso às notas pelas mesmas classes do app (lib/): pasta de notas das
 * Preferências, notebooks externos, pastas. Relido a cada chamada, porque o
 * app (ou o usuário) pode ter mudado tudo entre uma chamada e outra.
 */

namespace DevNotesMcp {

	public class Notes : Object {

		public Folio.Provider provider { get; private set; default = new Folio.Provider (); }
		private Settings settings = new Settings (Config.APP_ID);
		private string? current_dir = null;

		public string notes_dir { get { return current_dir ?? ""; } }

		public Gee.List<Folio.Notebook> refresh () throws ToolError {
			// DEVNOTES_NOTES_DIR: used by the tests (tools/mcp-test.sh).
			var path = Environment.get_variable ("DEVNOTES_NOTES_DIR") ?? settings.get_string ("notes-dir");
			var dir = expand_home (path);
			try {
				if (dir != current_dir) {
					// Tests keep the trash next to their notes, never in the user's.
					if (Environment.get_variable ("DEVNOTES_NOTES_DIR") != null) provider.trash_dir = dir;
					else provider.trash_dir = expand_home (provider.trash_dir);
					provider.set_directory (dir);
					current_dir = dir;
				}
				provider.load ();
			} catch (Error e) {
				throw new ToolError.FAILED ("Couldn't read the notes folder %s: %s", dir, e.message);
			}
			return provider.notebooks;
		}

		public Folio.Notebook find_notebook (string name) throws ToolError {
			foreach (var nb in refresh ()) {
				if (nb.name == name) return nb;
			}
			var names = new StringBuilder ();
			foreach (var nb in provider.notebooks) {
				if (names.len > 0) names.append (", ");
				names.append (@"\"$(nb.name)\"");
			}
			throw new ToolError.NOT_FOUND ("No notebook called \"%s\". Notebooks: %s", name,
				names.len > 0 ? names.str : "(none)");
		}

		// `path` is relative to the notebook, with or without the extension:
		// "Backend/Auth flow.md" or "Backend/Auth flow".
		public Folio.Note find_note (Folio.Notebook notebook, string path) throws ToolError {
			var rel = check_relative_path (path);
			notebook.load ();
			foreach (var note in notebook.loaded_notes) {
				if (note.rel_path == rel) return note;
			}
			foreach (var note in notebook.loaded_notes) {
				if (note.rel_id == rel) return note;
			}
			throw new ToolError.NOT_FOUND ("No note \"%s\" in notebook \"%s\"", path, notebook.name);
		}

		private static string expand_home (string path) {
			return path.has_prefix ("~/") ? Environment.get_home_dir () + path[1:] : path;
		}

		// Paths given by the agent must stay inside the notebook.
		public static string check_relative_path (string path) throws ToolError {
			var p = path.strip ();
			while (p.has_prefix ("./")) p = p.substring (2);
			if (p == "" || p.has_prefix ("/") || p.has_prefix ("~"))
				throw new ToolError.INVALID_ARGUMENT ("Use a path relative to the notebook, like \"Folder/Note.md\" (got \"%s\")", path);
			foreach (var part in p.split ("/")) {
				if (part == ".." || part == "")
					throw new ToolError.INVALID_ARGUMENT ("Invalid path \"%s\"", path);
			}
			return p;
		}

		public static string read_file (string path, size_t max_bytes = 4 * 1024 * 1024) throws ToolError {
			try {
				var file = File.new_for_path (path);
				var info = file.query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
				if (info.get_size () > max_bytes)
					throw new ToolError.FAILED ("%s is too big (%s)", path, format_size (info.get_size ()));
				string text;
				GLib.FileUtils.get_contents (path, out text);
				if (!text.validate ())
					throw new ToolError.FAILED ("%s is not UTF-8 text", path);
				return text;
			} catch (ToolError e) {
				throw e;
			} catch (Error e) {
				throw new ToolError.FAILED ("Couldn't read %s: %s", path, e.message);
			}
		}

		// Linked folders of a notebook: a folder of the user's shown inside it.
		public static Json.Array links_json (Folio.LocalNotebook nb) {
			var arr = new Json.Array ();
			foreach (var link in nb.links) {
				var o = new Json.Object ();
				o.set_string_member ("folder", link.name);
				o.set_string_member ("source", link.source);
				o.set_boolean_member ("available", link.available);
				o.set_boolean_member ("writable", link.editable);
				var exts = new Json.Array ();
				foreach (var e in link.extensions) exts.add_string_element ("." + e);
				o.set_array_member ("extensions", exts);
				arr.add_object_element (o);
			}
			return arr;
		}

		public static string color_hex (Gdk.RGBA c) {
			return "#%02x%02x%02x".printf ((uint) (c.red * 255 + 0.5), (uint) (c.green * 255 + 0.5), (uint) (c.blue * 255 + 0.5));
		}

		public static string iso_time (DateTime? t) {
			return t != null ? t.format_iso8601 () : "";
		}

		// Same rule as the app's diagram panel: images whose file name ends in
		// .drawio.svg or .excalidraw.svg are drawings.
		public static Gee.List<string> drawing_links (string text) {
			var links = new Gee.ArrayList<string> ();
			try {
				var re = new Regex ("!\\[[^\\]]*\\]\\(\\s*<?([^)>\\s]+\\.(?:drawio|excalidraw)\\.svg)>?\\s*\\)");
				MatchInfo info;
				if (re.match (text, 0, out info)) {
					do {
						var link = Uri.unescape_string (info.fetch (1)) ?? info.fetch (1);
						if (!links.contains (link)) links.add (link);
					} while (info.next ());
				}
			} catch (Error e) {}
			return links;
		}

		public static int count_mermaid_blocks (string text) {
			int n = 0;
			foreach (var line in text.split ("\n")) {
				var l = line.strip ();
				if (l.has_prefix ("```mermaid") && !l.has_prefix ("```mermaid-")) n++;
			}
			return n;
		}
	}
}

/* notebook_tools.vala — ferramentas de leitura de notebooks e notas. */

namespace DevNotesMcp {

	public class ListNotebooksTool : Tool {
		public override string name { get { return "list_notebooks"; } }
		public override string title { get { return "List notebooks"; } }
		public override string description { get {
			return "List the user's Dev Notes notebooks with their folders and number of notes. "
				+ "External notebooks point to a folder of the user's own (e.g. a project's docs) and are read-only unless the user allows writing.";
		} }
		public override bool read_only { get { return true; } }
		public override string input_schema { get {
			return """{"type": "object", "properties": {}, "additionalProperties": false}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var list = new Json.Array ();
			foreach (var nb in server.notes.refresh ()) {
				var o = new Json.Object ();
				o.set_string_member ("name", nb.name);
				o.set_string_member ("kind", nb.is_external ? "external" : "notebook");
				o.set_boolean_member ("writable", !nb.is_external);
				o.set_string_member ("path", nb.path);
				o.set_string_member ("color", Notes.color_hex (nb.color));
				var local = nb as Folio.LocalNotebook;
				var available = local == null || local.available;
				o.set_boolean_member ("available", available);
				if (available) {
					nb.load ();
					o.set_int_member ("notes", nb.loaded_notes.size);
					var folders = new Json.Array ();
					foreach (var f in nb.folders) folders.add_string_element (f);
					o.set_array_member ("folders", folders);
					if (local != null && local.links.size > 0)
						o.set_array_member ("linked_folders", Notes.links_json (local));
				}
				list.add_object_element (o);
			}
			var result = new Json.Object ();
			result.set_array_member ("notebooks", list);
			result.set_string_member ("notes_dir", server.notes.notes_dir);
			return result;
		}
	}

	public class ReadNoteTool : Tool {
		public override string name { get { return "read_note"; } }
		public override string title { get { return "Read a note"; } }
		public override string description { get {
			return "Read the Markdown text of a note. `path` is relative to the notebook, with or without extension "
				+ "(\"Backend/Auth flow.md\" or \"Backend/Auth flow\"). Also returns the drawings the note links to "
				+ "and a `revision` to pass back when updating the note.";
		} }
		public override bool read_only { get { return true; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string", "description": "Notebook name, as in list_notebooks"},
					"path": {"type": "string", "description": "Note path relative to the notebook"}
				},
				"required": ["notebook", "path"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			var text = Notes.read_file (note.path);

			var result = new Json.Object ();
			result.set_string_member ("notebook", nb.name);
			result.set_string_member ("path", note.rel_path);
			result.set_string_member ("modified", Notes.iso_time (note.time_modified));
			result.set_string_member ("revision", Checksum.compute_for_string (ChecksumType.SHA256, text));
			result.set_string_member ("content", text);
			var drawings = new Json.Array ();
			foreach (var link in Notes.drawing_links (text)) drawings.add_string_element (link);
			result.set_array_member ("drawings", drawings);
			result.set_int_member ("mermaid_blocks", Notes.count_mermaid_blocks (text));
			return result;
		}
	}
}

namespace DevNotesMcp {

	public class ListNotesTool : Tool {
		public override string name { get { return "list_notes"; } }
		public override string title { get { return "List notes"; } }
		public override string description { get {
			return "List the folders and notes of a notebook (or of one folder in it). Paths are relative to the notebook.";
		} }
		public override bool read_only { get { return true; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string", "description": "Notebook name"},
					"folder": {"type": "string", "description": "Only this folder (relative path). Default: the whole notebook"},
					"recursive": {"type": "boolean", "description": "Include subfolders (default true)"}
				},
				"required": ["notebook"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var folder_arg = optional_string (args, "folder");
			var folder = folder_arg != null && folder_arg.strip () != "" ? Notes.check_relative_path (folder_arg) : "";
			var recursive = optional_bool (args, "recursive", true);
			nb.load ();

			if (folder != "" && !nb.folders.contains (folder))
				throw new ToolError.NOT_FOUND ("No folder \"%s\" in notebook \"%s\"", folder, nb.name);

			var folders = new Json.Array ();
			foreach (var f in nb.folders) {
				if (in_scope (f, folder, recursive, true)) folders.add_string_element (f);
			}
			var notes = new Json.Array ();
			foreach (var note in nb.loaded_notes) {
				if (!in_scope (note.folder, folder, recursive, false)) continue;
				var o = new Json.Object ();
				o.set_string_member ("path", note.rel_path);
				o.set_string_member ("folder", note.folder);
				o.set_string_member ("modified", Notes.iso_time (note.time_modified));
				if (note.link != null) {
					o.set_string_member ("linked_folder", note.link.name);
					o.set_boolean_member ("writable", note.link.editable);
				}
				notes.add_object_element (o);
			}
			var result = new Json.Object ();
			result.set_string_member ("notebook", nb.name);
			result.set_boolean_member ("writable", !nb.is_external);
			result.set_array_member ("folders", folders);
			result.set_array_member ("notes", notes);
			var lnb = nb as Folio.LocalNotebook;
			if (lnb != null && lnb.links.size > 0)
				result.set_array_member ("linked_folders", Notes.links_json (lnb));
			return result;
		}

		// Is `item` (a folder path) under `scope`? For folders, `scope` itself
		// is excluded; for notes, notes directly in `scope` count.
		private static bool in_scope (string item, string scope, bool recursive, bool is_folder) {
			if (scope == "") {
				if (recursive) return true;
				return is_folder ? !item.contains ("/") : item == "";
			}
			if (!is_folder && item == scope) return true;
			if (!item.has_prefix (scope + "/")) return false;
			if (recursive) return true;
			var rest = item.substring (scope.length + 1);
			return is_folder && !rest.contains ("/");
		}
	}

	public class SearchNotesTool : Tool {
		public override string name { get { return "search_notes"; } }
		public override string title { get { return "Search notes"; } }
		public override string description { get {
			return "Find notes whose name or text contains the query (case-insensitive). Returns the path and a snippet around the first match.";
		} }
		public override bool read_only { get { return true; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"query": {"type": "string", "description": "Text to look for"},
					"notebook": {"type": "string", "description": "Only this notebook. Default: all notebooks"},
					"max_results": {"type": "integer", "minimum": 1, "maximum": 100, "description": "Default 20"}
				},
				"required": ["query"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var query = require_string (args, "query").strip ().casefold ();
			var only = optional_string (args, "notebook");
			var max = optional_int (args, "max_results", 20, 1, 100);
			var notebooks = new Gee.ArrayList<Folio.Notebook> ();
			if (only != null) notebooks.add (server.notes.find_notebook (only));
			else notebooks.add_all (server.notes.refresh ());

			var results = new Json.Array ();
			var more = false;
			foreach (var nb in notebooks) {
				var local = nb as Folio.LocalNotebook;
				if (local != null && !local.available) continue;
				nb.load ();
				foreach (var note in nb.loaded_notes) {
					string text;
					try {
						text = Notes.read_file (note.path, 2 * 1024 * 1024);
					} catch (ToolError e) {
						continue;
					}
					var in_name = note.rel_id.casefold ().contains (query);
					var at = text.casefold ().index_of (query);
					if (!in_name && at < 0) continue;
					if (results.get_length () >= max) { more = true; break; }
					var o = new Json.Object ();
					o.set_string_member ("notebook", nb.name);
					o.set_string_member ("path", note.rel_path);
					o.set_string_member ("snippet", at >= 0 ? snippet (text, query) : first_line (text));
					results.add_object_element (o);
				}
				if (more) break;
			}
			var result = new Json.Object ();
			result.set_array_member ("results", results);
			result.set_boolean_member ("truncated", more);
			return result;
		}

		// ~160 characters around the first match (on the original text).
		private static string snippet (string text, string folded_query) {
			var lines = text.split ("\n");
			foreach (var line in lines) {
				if (line.casefold ().contains (folded_query)) {
					var l = line.strip ();
					return l.char_count () > 160 ? l.substring (0, l.index_of_nth_char (160)) + "…" : l;
				}
			}
			return first_line (text);
		}

		private static string first_line (string text) {
			foreach (var line in text.split ("\n")) {
				if (line.strip () != "") return line.strip ();
			}
			return "";
		}
	}
}

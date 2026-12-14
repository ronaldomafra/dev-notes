/* folder_tools.vala — pastas do usuário: listar, ler, vincular a um notebook.
 *
 * A pasta de origem só é lida. Vincular registra o vínculo na configuração do
 * app (linked-folders.ini); nada é criado nem alterado na pasta.
 */

namespace DevNotesMcp {

	internal class FolderPaths {

		// Absolute path from what the agent gave (absolute or "~/…").
		public static string resolve (string path) throws ToolError {
			var p = path.strip ();
			if (p == "~") p = Environment.get_home_dir ();
			else if (p.has_prefix ("~/")) p = Environment.get_home_dir () + p.substring (1);
			if (!Path.is_absolute (p))
				throw new ToolError.INVALID_ARGUMENT ("Use an absolute path or one starting with ~/ (got \"%s\")", path);
			return Folio.Provider.normalize_path (p);
		}

		public static string[] string_list (Json.Object args, string key, string[] fallback) throws ToolError {
			if (!args.has_member (key) || args.get_null_member (key)) return fallback;
			var node = args.get_member (key);
			if (node.get_node_type () != Json.NodeType.ARRAY)
				throw new ToolError.INVALID_ARGUMENT ("Argument \"%s\" must be a list of strings", key);
			string[] list = {};
			foreach (var el in node.get_array ().get_elements ()) {
				if (el.get_value_type () != typeof (string))
					throw new ToolError.INVALID_ARGUMENT ("Argument \"%s\" must be a list of strings", key);
				list += el.get_string ();
			}
			return list;
		}

		public static string[] clean_extensions (string[] list) {
			string[] result = {};
			foreach (var e in list) {
				var x = e.strip ().down ();
				while (x.has_prefix (".")) x = x.substring (1);
				if (x == "*") return { "*" };
				if (x != "" && !(x in result)) result += x;
			}
			return result;
		}
	}

	public class ScanFolderTool : Tool {
		public override string name { get { return "scan_folder"; } }
		public override string title { get { return "Scan a folder"; } }
		public override string description { get {
			return "List the subfolders and text files of a folder on the user's computer (read-only), "
				+ "filtered by extension (default .md and .txt). Skips hidden files and folders like .git and node_modules. "
				+ "Use it to show the user what link_folder would bring into a notebook.";
		} }
		public override bool read_only { get { return true; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"path": {"type": "string", "description": "Absolute path or ~/…"},
					"extensions": {"type": "array", "items": {"type": "string"}, "description": "Like [\".md\", \".txt\"] (default). [\"*\"] = all files"},
					"exclude": {"type": "array", "items": {"type": "string"}, "description": "Folder names to skip (default: .git, node_modules, build, dist, target…)"},
					"max_depth": {"type": "integer", "minimum": 0, "maximum": 20, "description": "Default 10"},
					"max_files": {"type": "integer", "minimum": 1, "maximum": 5000, "description": "Default 1000"}
				},
				"required": ["path"],
				"additionalProperties": false
			}""";
		} }

		private string[] extensions;
		private string[] excludes;
		private int max_depth;
		private int max_files;
		private Json.Array files;
		private Gee.HashMap<string, int> per_folder;
		private int skipped_dirs;
		private bool truncated;

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var root = FolderPaths.resolve (require_string (args, "path"));
			if (!GLib.FileUtils.test (root, FileTest.IS_DIR))
				throw new ToolError.NOT_FOUND ("%s is not a folder (or Dev Notes can't see it: only folders in your home are reachable)", root);
			extensions = FolderPaths.clean_extensions (FolderPaths.string_list (args, "extensions", Folio.LinkedFolders.DEFAULT_EXTENSIONS));
			excludes = FolderPaths.string_list (args, "exclude", Folio.LinkedFolders.DEFAULT_EXCLUDES);
			max_depth = optional_int (args, "max_depth", 10, 0, 20);
			max_files = optional_int (args, "max_files", 1000, 1, 5000);
			files = new Json.Array ();
			per_folder = new Gee.HashMap<string, int> ();
			skipped_dirs = 0;
			truncated = false;

			scan (File.new_for_path (root), "", 0);

			var folders = new Json.Array ();
			var names = new Gee.ArrayList<string> ();
			names.add_all (per_folder.keys);
			names.sort ();
			foreach (var f in names) {
				var o = new Json.Object ();
				o.set_string_member ("path", f);
				o.set_int_member ("files", per_folder[f]);
				folders.add_object_element (o);
			}
			var result = new Json.Object ();
			result.set_string_member ("root", root);
			var ext = new Json.Array ();
			foreach (var e in extensions) ext.add_string_element (e == "*" ? "*" : "." + e);
			result.set_array_member ("extensions", ext);
			result.set_int_member ("total_files", files.get_length ());
			result.set_array_member ("folders", folders);
			result.set_array_member ("files", files);
			result.set_int_member ("skipped_folders", skipped_dirs);
			result.set_boolean_member ("truncated", truncated);
			return result;
		}

		private bool accepts (string file_name) {
			if (extensions.length == 1 && extensions[0] == "*") return true;
			var dot = file_name.last_index_of_char ('.');
			if (dot <= 0) return false;
			return file_name.substring (dot + 1).down () in extensions;
		}

		// Returns the number of matching files under `dir`.
		private int scan (File dir, string rel, int depth) {
			int count = 0;
			try {
				var en = dir.enumerate_children (
					FileAttribute.STANDARD_NAME + "," + FileAttribute.STANDARD_TYPE + "," +
					FileAttribute.STANDARD_SIZE + "," + FileAttribute.TIME_MODIFIED,
					FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
				var entries = new Gee.ArrayList<FileInfo> ();
				FileInfo fi;
				while ((fi = en.next_file ()) != null) entries.add (fi);
				entries.sort ((a, b) => strcmp (a.get_name (), b.get_name ()));
				foreach (var info in entries) {
					var name = info.get_name ();
					if (name[0] == '.') {
						if (info.get_file_type () == FileType.DIRECTORY) skipped_dirs++;
						continue;
					}
					var child_rel = rel == "" ? name : rel + "/" + name;
					if (info.get_file_type () == FileType.DIRECTORY) {
						if (name in excludes || depth >= max_depth) { skipped_dirs++; continue; }
						count += scan (dir.get_child (name), child_rel, depth + 1);
						continue;
					}
					if (info.get_file_type () != FileType.REGULAR || !accepts (name)) continue;
					count++;
					if (files.get_length () >= max_files) { truncated = true; continue; }
					var o = new Json.Object ();
					o.set_string_member ("path", child_rel);
					o.set_int_member ("size", info.get_size ());
					var mod = info.get_modification_date_time ();
					o.set_string_member ("modified", mod != null ? mod.format_iso8601 () : "");
					files.add_object_element (o);
				}
			} catch (Error e) {
				debug ("scan %s: %s", dir.get_path (), e.message);
			}
			if (rel != "" && count > 0) per_folder[rel] = count;
			return count;
		}
	}

	public class ReadFileTool : Tool {
		public override string name { get { return "read_file"; } }
		public override string title { get { return "Read a file"; } }
		public override string description { get {
			return "Read a text file from a folder on the user's computer (read-only). For notes in Dev Notes, use read_note.";
		} }
		public override bool read_only { get { return true; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"path": {"type": "string", "description": "Absolute path or ~/…"},
					"max_bytes": {"type": "integer", "minimum": 1, "maximum": 4194304, "description": "Default 1 MB"}
				},
				"required": ["path"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var path = FolderPaths.resolve (require_string (args, "path"));
			if (!GLib.FileUtils.test (path, FileTest.IS_REGULAR))
				throw new ToolError.NOT_FOUND ("%s is not a file", path);
			var max = optional_int (args, "max_bytes", 1024 * 1024, 1, 4 * 1024 * 1024);
			var text = Notes.read_file (path, max);
			// A NUL inside the data cuts the string short.
			int64 size = 0;
			try {
				size = File.new_for_path (path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size ();
			} catch (Error e) {}
			if (text.length < size)
				throw new ToolError.FAILED ("%s looks like a binary file", path);
			var o = new Json.Object ();
			o.set_string_member ("path", path);
			o.set_string_member ("content", text);
			return o;
		}
	}

	public class LinkFolderTool : Tool {
		public override string name { get { return "link_folder"; } }
		public override string title { get { return "Link a folder to a notebook"; } }
		public override string description { get {
			return "Show a folder of the user's (e.g. a project's docs) inside a notebook as a linked folder, live and without copying. "
				+ "Only files with the chosen extensions appear (default .md and .txt). The folder is not changed; it is read-only "
				+ "in Dev Notes until the user allows editing. Creates the notebook if it doesn't exist. Call scan_folder first to show the user what will appear.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string", "description": "Notebook to show the folder in (created if missing)"},
					"source": {"type": "string", "description": "Folder to link: absolute path or ~/…"},
					"name": {"type": "string", "description": "Name of the linked folder inside the notebook (default: the folder's name)"},
					"extensions": {"type": "array", "items": {"type": "string"}, "description": "Default [\".md\", \".txt\"]"},
					"exclude": {"type": "array", "items": {"type": "string"}, "description": "Folder names to skip (default: .git, node_modules, build, dist…)"}
				},
				"required": ["notebook", "source"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb_name = require_string (args, "notebook").strip ();
			var source = FolderPaths.resolve (require_string (args, "source"));
			if (!GLib.FileUtils.test (source, FileTest.IS_DIR))
				throw new ToolError.NOT_FOUND ("%s is not a folder (or Dev Notes can't see it: only folders in your home are reachable)", source);
			var exts = FolderPaths.clean_extensions (FolderPaths.string_list (args, "extensions", Folio.LinkedFolders.DEFAULT_EXTENSIONS));
			if ("*" in exts)
				throw new ToolError.INVALID_ARGUMENT ("Choose the extensions to show (like [\".md\", \".txt\"])");
			var excludes = FolderPaths.string_list (args, "exclude", Folio.LinkedFolders.DEFAULT_EXCLUDES);
			var link_name = optional_string (args, "name");
			if (link_name != null) {
				link_name = link_name.strip ();
				if (!Folio.LocalNotebook.is_valid_folder_name (link_name) || link_name.contains ("/"))
					throw new ToolError.INVALID_ARGUMENT ("Invalid folder name \"%s\"", link_name);
			}

			Folio.Notebook? nb = null;
			var created = false;
			foreach (var n in server.notes.refresh ()) {
				if (n.name == nb_name) nb = n;
			}
			if (nb == null) {
				if (nb_name.contains ("/") || nb_name[0] == '.' || nb_name == "Trash")
					throw new ToolError.INVALID_ARGUMENT ("Invalid notebook name \"%s\"", nb_name);
				var color = Gdk.RGBA ();
				color.parse ("#3584e4");
				try {
					nb = server.notes.provider.new_notebook (new Folio.NotebookInfo (nb_name, color));
					created = true;
				} catch (Folio.ProviderError e) {
					throw new ToolError.FAILED ("%s", e.message);
				}
			}
			var local = nb as Folio.LocalNotebook;
			if (local == null)
				throw new ToolError.INVALID_ARGUMENT ("Folders can't be linked into \"%s\"", nb.name);
			local.load ();
			try {
				var link = Folio.LinkedFolders.add (local, source, link_name, exts, excludes);
				nb = server.notes.find_notebook (nb.name);
				nb.load ();
				int count = 0;
				foreach (var n in nb.loaded_notes) if (n.link != null && n.link.name == link.name) count++;
				var o = new Json.Object ();
				o.set_string_member ("notebook", nb.name);
				o.set_boolean_member ("notebook_created", created);
				o.set_string_member ("folder", link.name);
				o.set_string_member ("source", link.source);
				o.set_int_member ("notes", count);
				o.set_string_member ("note", "Read-only in Dev Notes until the user allows editing; changes made through this server ask the user first.");
				return o;
			} catch (Folio.ProviderError e) {
				throw new ToolError.FAILED ("%s", e.message);
			}
		}
	}

	public class UnlinkFolderTool : Tool {
		public override string name { get { return "unlink_folder"; } }
		public override string title { get { return "Unlink a folder"; } }
		public override string description { get {
			return "Stop showing a linked folder in its notebook. Only the link is removed; the folder's files stay where they are.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"folder": {"type": "string", "description": "Name of the linked folder in the notebook"}
				},
				"required": ["notebook", "folder"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var folder = require_string (args, "folder").strip ();
			try {
				if (!Folio.LinkedFolders.remove (nb.name, folder))
					throw new ToolError.NOT_FOUND ("\"%s\" is not a linked folder of \"%s\"", folder, nb.name);
			} catch (Folio.ProviderError e) {
				throw new ToolError.FAILED ("%s", e.message);
			}
			var o = new Json.Object ();
			o.set_string_member ("notebook", nb.name);
			o.set_string_member ("folder", folder);
			o.set_boolean_member ("unlinked", true);
			return o;
		}
	}
}

namespace DevNotesMcp {

	public class RenameLinkedFolderTool : Tool {
		public override string name { get { return "rename_linked_folder"; } }
		public override string title { get { return "Rename a linked folder"; } }
		public override string description { get {
			return "Change the name (nickname) a linked folder shows in its notebook. The folder on disk keeps its name; "
				+ "only the paths of its notes in the notebook change.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"folder": {"type": "string", "description": "Current name of the linked folder in the notebook"},
					"new_name": {"type": "string"}
				},
				"required": ["notebook", "folder", "new_name"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var local = nb as Folio.LocalNotebook;
			if (local == null) throw new ToolError.NOT_FOUND ("\"%s\" has no linked folders", nb.name);
			local.load ();
			var folder = require_string (args, "folder").strip ();
			try {
				var link = Folio.LinkedFolders.rename (local, folder, require_string (args, "new_name"));
				var o = new Json.Object ();
				o.set_string_member ("notebook", nb.name);
				o.set_string_member ("folder", link.name);
				o.set_string_member ("source", link.source);
				return o;
			} catch (Folio.ProviderError e) {
				if (e is Folio.ProviderError.ALREADY_EXISTS) throw new ToolError.ALREADY_EXISTS ("%s", e.message);
				throw new ToolError.INVALID_ARGUMENT ("%s", e.message);
			}
		}
	}
}

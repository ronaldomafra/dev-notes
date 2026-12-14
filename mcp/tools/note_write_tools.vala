/* note_write_tools.vala — criar e alterar notebooks, pastas e notas.
 *
 * Tudo grava só no armazenamento do Dev Notes. Em notebooks externos (pastas
 * do usuário) cada alteração pede permissão (Tool.ensure_writable).
 * Nada sobrescreve sem pedido; apagar manda para a lixeira do app.
 */

namespace DevNotesMcp {

	// Shared by the tools that write a note's text.
	internal class NoteWriter {

		public static string revision (string text) {
			return Checksum.compute_for_string (ChecksumType.SHA256, text);
		}

		public static void write (string path, string text) throws ToolError {
			try {
				GLib.FileUtils.set_contents (path, text);
			} catch (Error e) {
				throw new ToolError.FAILED ("Couldn't write %s: %s", path, e.message);
			}
		}

		public static void check_revision (string current, string? expected) throws ToolError {
			if (expected != null && expected != "" && revision (current) != expected)
				throw new ToolError.FAILED ("The note changed since you read it (revision mismatch). Read it again and retry.");
		}

		public static Json.Object result (Folio.Notebook nb, string rel_path, string text) {
			var o = new Json.Object ();
			o.set_string_member ("notebook", nb.name);
			o.set_string_member ("path", rel_path);
			o.set_string_member ("revision", revision (text));
			return o;
		}

		// "Folder/Sub/Name.md" → folder "Folder/Sub", name "Name", extension "md".
		public static void split_note_path (string path, out string folder, out string name, out string extension) throws ToolError {
			var rel = Notes.check_relative_path (path);
			var slash = rel.last_index_of ("/");
			folder = slash >= 0 ? rel.substring (0, slash) : "";
			var file = slash >= 0 ? rel.substring (slash + 1) : rel;
			extension = "md";
			var dot = file.last_index_of (".");
			if (dot > 0) {
				var ext = file.substring (dot + 1).down ();
				if (ext == "md" || ext == "markdown" || ext == "txt") {
					extension = ext;
					file = file.substring (0, dot);
				}
			}
			if (file.strip () == "" || file[0] == '.')
				throw new ToolError.INVALID_ARGUMENT ("Invalid note name in \"%s\"", path);
			foreach (var part in folder.split ("/")) {
				if (folder != "" && !Folio.LocalNotebook.is_valid_folder_name (part))
					throw new ToolError.INVALID_ARGUMENT ("Invalid folder name \"%s\"", part);
			}
			name = file;
		}
	}

	public class CreateNotebookTool : Tool {
		public override string name { get { return "create_notebook"; } }
		public override string title { get { return "Create a notebook"; } }
		public override string description { get {
			return "Create a new notebook in Dev Notes' own storage.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"name": {"type": "string", "description": "Notebook name"},
					"color": {"type": "string", "description": "Color like \"#3584e4\" (optional)"}
				},
				"required": ["name"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb_name = require_string (args, "name").strip ();
			if (nb_name.contains ("/") || nb_name[0] == '.' || nb_name == "Trash" || nb_name == Config.APP_ID)
				throw new ToolError.INVALID_ARGUMENT ("Invalid notebook name \"%s\"", nb_name);
			var color = Gdk.RGBA ();
			var color_arg = optional_string (args, "color");
			if (color_arg == null || !color.parse (color_arg)) color.parse ("#2ec27e");

			server.notes.refresh ();
			var provider = server.notes.provider;
			if (provider.notebook_name_taken (nb_name))
				throw new ToolError.ALREADY_EXISTS ("A notebook called \"%s\" already exists", nb_name);
			try {
				var nb = provider.new_notebook (new Folio.NotebookInfo (nb_name, color));
				var o = new Json.Object ();
				o.set_string_member ("notebook", nb.name);
				o.set_string_member ("path", nb.path);
				return o;
			} catch (Folio.ProviderError e) {
				throw new ToolError.FAILED ("%s", e.message);
			}
		}
	}

	public class CreateFolderTool : Tool {
		public override string name { get { return "create_folder"; } }
		public override string title { get { return "Create a folder"; } }
		public override string description { get {
			return "Create a folder (and any missing parent folders) in a notebook. `path` is relative to the notebook, like \"Backend/API\".";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Folder path relative to the notebook"}
				},
				"required": ["notebook", "path"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var path = Notes.check_relative_path (require_string (args, "path"));
			foreach (var part in path.split ("/")) {
				if (!Folio.LocalNotebook.is_valid_folder_name (part))
					throw new ToolError.INVALID_ARGUMENT ("Invalid folder name \"%s\"", part);
			}
			nb.load ();
			if (nb.folders.contains (path))
				throw new ToolError.ALREADY_EXISTS ("Folder \"%s\" already exists in \"%s\"", path, nb.name);
			var parent_folder = path.contains ("/") ? path.substring (0, path.last_index_of ("/")) : "";
			yield ensure_writable (server, nb, parent_folder, "create the folder \"%s\"".printf (path));

			var local = nb as Folio.LocalNotebook;
			var parent = "";
			try {
				foreach (var part in path.split ("/")) {
					var current = parent == "" ? part : @"$parent/$part";
					if (!nb.folders.contains (current)) local.new_folder (parent, part);
					parent = current;
				}
			} catch (Folio.ProviderError e) {
				throw new ToolError.FAILED ("%s", e.message);
			}
			var o = new Json.Object ();
			o.set_string_member ("notebook", nb.name);
			o.set_string_member ("folder", path);
			return o;
		}
	}

	public class CreateNoteTool : Tool {
		public override string name { get { return "create_note"; } }
		public override string title { get { return "Create a note"; } }
		public override string description { get {
			return "Create a new note with Markdown content. `path` is relative to the notebook, like \"Backend/Login flow.md\" "
				+ "(.md is added when there is no extension; .txt and .markdown are kept). Missing folders are created. "
				+ "Fails if the note already exists — use update_note to change it.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"},
					"content": {"type": "string", "description": "Markdown text of the note"}
				},
				"required": ["notebook", "path", "content"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			string folder, note_name, extension;
			NoteWriter.split_note_path (require_string (args, "path"), out folder, out note_name, out extension);
			var content = optional_string (args, "content") ?? "";
			var rel = (folder == "" ? "" : folder + "/") + note_name + "." + extension;
			nb.load ();
			foreach (var n in nb.loaded_notes) {
				if (n.rel_id.casefold () == (folder == "" ? note_name : folder + "/" + note_name).casefold ())
					throw new ToolError.ALREADY_EXISTS ("Note \"%s\" already exists in \"%s\" — use update_note", n.rel_path, nb.name);
			}
			yield ensure_writable (server, nb, folder, "create the note \"%s\"".printf (rel));
			try {
				var note = nb.new_note (note_name, extension, folder);
				NoteWriter.write (note.path, content);
				return NoteWriter.result (nb, note.rel_path, content);
			} catch (Folio.ProviderError e) {
				throw new ToolError.FAILED ("%s", e.message);
			}
		}
	}

	public class UpdateNoteTool : Tool {
		public override string name { get { return "update_note"; } }
		public override string title { get { return "Update a note"; } }
		public override string description { get {
			return "Change the text of an existing note: replace it, or append/prepend text. "
				+ "Pass the `revision` from read_note so the change is refused if the note changed in the meantime "
				+ "(for example while the user edits it in the app).";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"},
					"content": {"type": "string", "description": "New text (replace) or text to add (append/prepend)"},
					"mode": {"type": "string", "enum": ["replace", "append", "prepend"], "description": "Default: replace"},
					"revision": {"type": "string", "description": "Revision from read_note (recommended)"}
				},
				"required": ["notebook", "path", "content"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			var content = optional_string (args, "content") ?? "";
			var mode = optional_string (args, "mode") ?? "replace";
			if (mode != "replace" && mode != "append" && mode != "prepend")
				throw new ToolError.INVALID_ARGUMENT ("mode must be replace, append or prepend");
			var current = Notes.read_file (note.path);
			NoteWriter.check_revision (current, optional_string (args, "revision"));

			string text;
			if (mode == "replace") {
				text = content;
			} else if (mode == "append") {
				var head = current.chomp ();
				text = head == "" ? content : head + "\n\n" + content;
				if (!text.has_suffix ("\n")) text += "\n";
			} else {
				var tail = current;
				text = tail.strip () == "" ? content : content.chomp () + "\n\n" + tail;
			}
			yield ensure_writable (server, nb, note.folder, "change the note \"%s\"".printf (note.rel_path));
			// The note may have changed while the user was being asked.
			NoteWriter.check_revision (Notes.read_file (note.path), NoteWriter.revision (current));
			NoteWriter.write (note.path, text);
			return NoteWriter.result (nb, note.rel_path, text);
		}
	}

	public class AddMermaidTool : Tool {
		public override string name { get { return "add_mermaid"; } }
		public override string title { get { return "Add a Mermaid diagram"; } }
		public override string description { get {
			return "Insert a ```mermaid block in a note; Dev Notes draws it in the note's diagram panel. "
				+ "With `after_heading`, the block goes at the end of that heading's section; otherwise at the end of the note.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"},
					"code": {"type": "string", "description": "Mermaid code, without the ``` fence"},
					"after_heading": {"type": "string", "description": "Heading text (without #) whose section gets the diagram"},
					"revision": {"type": "string", "description": "Revision from read_note (recommended)"}
				},
				"required": ["notebook", "path", "code"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			var code = require_string (args, "code").strip ();
			if (code.has_prefix ("```")) {
				// Tolerate a fenced block: keep only its body.
				var lines = code.split ("\n");
				var body = new StringBuilder ();
				for (int i = 1; i < lines.length; i++) {
					if (lines[i].strip ().has_prefix ("```")) break;
					body.append (lines[i]).append ("\n");
				}
				code = body.str.strip ();
			}
			var current = Notes.read_file (note.path);
			NoteWriter.check_revision (current, optional_string (args, "revision"));
			var block = "```mermaid\n" + code + "\n```";
			var text = insert_block (current, block, optional_string (args, "after_heading"));
			yield ensure_writable (server, nb, note.folder, "add a diagram to the note \"%s\"".printf (note.rel_path));
			NoteWriter.check_revision (Notes.read_file (note.path), NoteWriter.revision (current));
			NoteWriter.write (note.path, text);
			var result = NoteWriter.result (nb, note.rel_path, text);
			result.set_int_member ("mermaid_blocks", Notes.count_mermaid_blocks (text));
			return result;
		}

		public static string insert_block (string text, string block, string? heading) throws ToolError {
			var lines = new Gee.ArrayList<string> ();
			lines.add_all_array (text.split ("\n"));
			int at = lines.size;
			if (heading != null && heading.strip () != "") {
				var wanted = heading.strip ().casefold ();
				int found = -1, level = 0;
				bool fence = false;
				for (int i = 0; i < lines.size; i++) {
					var l = lines[i].strip ();
					if (l.has_prefix ("```") || l.has_prefix ("~~~")) { fence = !fence; continue; }
					if (fence) continue;
					var lv = heading_level (l);
					if (lv == 0) continue;
					if (found < 0) {
						if (l.substring (lv).strip ().casefold () == wanted) { found = i; level = lv; }
					} else if (lv <= level) {
						at = i;
						break;
					}
				}
				if (found < 0) throw new ToolError.NOT_FOUND ("No heading \"%s\" in the note", heading);
			}
			// Trim blank lines before the insertion point, then add the block
			// with one blank line around it.
			int end = at;
			while (end > 0 && lines[end - 1].strip () == "") end--;
			var before = new StringBuilder ();
			for (int i = 0; i < end; i++) before.append (lines[i]).append ("\n");
			var after = new StringBuilder ();
			for (int i = at; i < lines.size; i++) {
				after.append (lines[i]);
				if (i < lines.size - 1) after.append ("\n");
			}
			var result = before.str + (end > 0 ? "\n" : "") + block + "\n";
			var rest = after.str;
			if (rest.strip () != "") result += "\n" + rest;
			if (!result.has_suffix ("\n")) result += "\n";
			return result;
		}

		private static int heading_level (string line) {
			int n = 0;
			while (n < line.length && line[n] == '#') n++;
			if (n == 0 || n > 6) return 0;
			if (n < line.length && line[n] != ' ') return 0;
			return n;
		}
	}

	public class DeleteNoteTool : Tool {
		public override string name { get { return "delete_note"; } }
		public override string title { get { return "Delete a note"; } }
		public override string description { get {
			return "Move a note to Dev Notes' trash (the user can restore it from the app).";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"}
				},
				"required": ["notebook", "path"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			var rel = note.rel_path;
			yield ensure_writable (server, nb, note.folder, (note.link != null ? "move the note \"%s\" to the system trash" : "move the note \"%s\" to the trash").printf (rel));
			try {
				nb.delete_note (note);
			} catch (Folio.ProviderError e) {
				throw new ToolError.FAILED ("%s", e.message);
			}
			var o = new Json.Object ();
			o.set_string_member ("notebook", nb.name);
			o.set_string_member ("path", rel);
			o.set_boolean_member ("trashed", true);
			return o;
		}
	}
}

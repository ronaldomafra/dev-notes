/* diagram_tools.vala — desenhos draw.io editáveis ligados às notas.
 *
 * Mesmo formato do app: assets/<nota>-diagrama-N.drawio.svg ao lado da nota
 * (imagem SVG com o diagrama editável, sem compressão, no atributo content),
 * ligado na nota por ![Diagrama](assets/…). Um bloco Mermaid convertido vira
 * a imagem seguida do código original em ```mermaid-original drawio=<link>.
 */

namespace DevNotesMcp {

	internal class MermaidBlock {
		public int start;          // line of the opening fence
		public int end;            // line of the closing fence (or last line)
		public string indent;
		public string fence;
		public string code;
	}

	internal class Drawings {

		public static string note_dir (Folio.Note note) {
			return Path.get_dirname (note.path);
		}

		// Same as the app: lower case, letters and digits, "-" between words.
		public static string slug (string name) {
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

		public static File new_file (Folio.Note note) {
			var assets = File.new_for_path (Path.build_filename (note_dir (note), "assets"));
			var stem = slug (note.name) + "-diagrama";
			for (int n = 1; ; n++) {
				var candidate = assets.get_child ("%s-%d.drawio.svg".printf (stem, n));
				if (!candidate.query_exists ()) return candidate;
			}
		}

		public static string link_for (Folio.Note note, File file) {
			var rel = File.new_for_path (note_dir (note)).get_relative_path (file);
			return rel != null ? Uri.escape_string (rel, "/", true) : file.get_uri ();
		}

		// The file of a drawing linked from `note`. Only .drawio.svg /
		// .excalidraw.svg files inside the note's notebook (or linked folder).
		public static File resolve (Folio.Notebook nb, Folio.Note note, string link) throws ToolError {
			var l = link.strip ();
			if (l.has_prefix ("<") && l.has_suffix (">")) l = l.substring (1, l.length - 2);
			string path;
			if (l.has_prefix ("file://")) {
				path = File.new_for_uri (l).get_path () ?? "";
			} else {
				var p = Uri.unescape_string (l) ?? l;
				path = Path.is_absolute (p) ? p : Path.build_filename (note_dir (note), p);
			}
			path = Folio.Provider.normalize_path (path);
			if (!(path.has_suffix (".drawio.svg") || path.has_suffix (".excalidraw.svg")))
				throw new ToolError.INVALID_ARGUMENT ("\"%s\" is not a drawing (.drawio.svg or .excalidraw.svg)", link);
			var root = note.link != null ? note.link.source : Folio.Provider.normalize_path (nb.path);
			if (!path.has_prefix (root + "/"))
				throw new ToolError.INVALID_ARGUMENT ("The drawing \"%s\" is outside the notebook", link);
			return File.new_for_path (path);
		}

		// The link written in the note that points to `file`, if any.
		public static string? find_link (Folio.Notebook nb, Folio.Note note, string text, File file) {
			foreach (var link in raw_links (text)) {
				try {
					if (resolve (nb, note, link).equal (file)) return link;
				} catch (ToolError e) {}
			}
			return null;
		}

		// Links as written (not unescaped).
		public static Gee.List<string> raw_links (string text) {
			var links = new Gee.ArrayList<string> ();
			try {
				var re = new Regex ("!\\[[^\\]]*\\]\\(\\s*<?([^)>\\s]+\\.(?:drawio|excalidraw)\\.svg)>?\\s*\\)");
				MatchInfo info;
				if (re.match (text, 0, out info)) {
					do {
						var link = info.fetch (1);
						if (!links.contains (link)) links.add (link);
					} while (info.next ());
				}
			} catch (Error e) {}
			return links;
		}

		// The draw.io model kept in the SVG's content attribute.
		public static string? xml_from_svg (string svg) {
			try {
				var re = new Regex ("<svg\\b[^>]*?\\scontent=\"([^\"]*)\"", RegexCompileFlags.DOTALL);
				MatchInfo info;
				if (!re.match (svg, 0, out info)) return null;
				return unescape_xml (info.fetch (1));
			} catch (Error e) {
				return null;
			}
		}

		public static string unescape_xml (string s) {
			var b = new StringBuilder ();
			int i = 0;
			while (i < s.length) {
				if (s[i] != '&') {
					b.append_c (s[i]);
					i++;
					continue;
				}
				var semi = s.index_of_char (';', i);
				if (semi < 0 || semi - i > 10) {
					b.append_c ('&');
					i++;
					continue;
				}
				var ent = s.substring (i + 1, semi - i - 1);
				unichar c = 0;
				switch (ent) {
					case "lt": c = '<'; break;
					case "gt": c = '>'; break;
					case "amp": c = '&'; break;
					case "quot": c = '"'; break;
					case "apos": c = '\''; break;
					default:
						if (ent.has_prefix ("#x")) c = (unichar) ulong.parse (ent.substring (2), 16);
						else if (ent.has_prefix ("#")) c = (unichar) ulong.parse (ent.substring (1));
						break;
				}
				if (c == 0) {
					b.append_c ('&');
					i++;
					continue;
				}
				b.append_unichar (c);
				i = semi + 1;
			}
			return b.str;
		}

		// Text of the shapes and of the arrows, to describe the diagram
		// without reading its XML.
		public static void labels (string xml, out Json.Array shapes, out Json.Array arrows) {
			shapes = new Json.Array ();
			arrows = new Json.Array ();
			try {
				// A shape is <mxCell value="…">, or <UserObject label="…"> (or
				// <object>) around its <mxCell> when it has extra data.
				var cell = new Regex ("<(?:UserObject|object)\\b([^>]*?)>\\s*<mxCell\\b([^>]*)>|<mxCell\\b([^>]*)>");
				var value = new Regex ("\\s(?:value|label)=\"([^\"]*)\"");
				var tags = new Regex ("<[^>]+>");
				MatchInfo info;
				if (!cell.match (xml, 0, out info)) return;
				do {
					var wrapper = info.fetch (1) ?? "";
					var attrs = wrapper != "" ? info.fetch (2) : info.fetch (3);
					MatchInfo v;
					if (!value.match (wrapper != "" ? wrapper : attrs, 0, out v)) continue;
					var text = unescape_xml (v.fetch (1));
					// Labels may be HTML.
					text = unescape_xml (tags.replace (text.replace ("<br>", " "), -1, 0, " ")).strip ();
					while (text.contains ("  ")) text = text.replace ("  ", " ");
					if (text == "") continue;
					if (attrs.contains ("edge=\"1\"")) arrows.add_string_element (text);
					else if (attrs.contains ("vertex=\"1\"")) shapes.add_string_element (text);
				} while (info.next ());
			} catch (Error e) {}
		}

		public static Gee.List<MermaidBlock> mermaid_blocks (string text, bool originals = false) {
			var blocks = new Gee.ArrayList<MermaidBlock> ();
			var lines = text.split ("\n");
			for (int i = 0; i < lines.length; i++) {
				var line = lines[i];
				var t = line.strip ();
				if (!(t.has_prefix ("```") || t.has_prefix ("~~~"))) continue;
				var c = t[0];
				int n = 0;
				while (n < t.length && t[n] == c) n++;
				var fence = t.substring (0, n);
				var info = t.substring (n).strip ();
				var is_mermaid = info == "mermaid" || info.has_prefix ("mermaid ");
				var is_original = info.has_prefix ("mermaid-original");
				var block = new MermaidBlock () {
					start = i,
					indent = line.substring (0, line.index_of (fence)),
					fence = fence,
				};
				var code = new StringBuilder ();
				i++;
				while (i < lines.length) {
					var l = lines[i].strip ();
					if (l.has_prefix (fence) && l.replace (fence.substring (0, 1), "").strip () == "") break;
					if (code.len > 0) code.append_c ('\n');
					code.append (lines[i]);
					i++;
				}
				block.end = int.min (i, lines.length - 1);
				block.code = code.str;
				if ((originals && is_original) || (!originals && is_mermaid)) {
					if (originals) block.fence = info;   // keep the info string to match drawio=
					blocks.add (block);
				}
			}
			return blocks;
		}

		// The ```mermaid-original block kept for a drawing, if any.
		public static MermaidBlock? original_for (string text, string link) {
			foreach (var b in mermaid_blocks (text, true)) {
				if (b.fence.contains ("drawio=" + link)) return b;
			}
			return null;
		}

		public static string replace_lines (string text, int from, int to, string replacement) {
			var lines = text.split ("\n");
			var b = new StringBuilder ();
			for (int i = 0; i < from; i++) b.append (lines[i]).append_c ('\n');
			b.append (replacement);
			for (int i = to + 1; i < lines.length; i++) b.append_c ('\n').append (lines[i]);
			return b.str;
		}

		public static string clean_mermaid (string code) {
			var c = code.strip ();
			if (!c.has_prefix ("```")) return c;
			var lines = c.split ("\n");
			var body = new StringBuilder ();
			for (int i = 1; i < lines.length; i++) {
				if (lines[i].strip ().has_prefix ("```")) break;
				body.append (lines[i]).append ("\n");
			}
			return body.str.strip ();
		}

		public static void check_xml (string xml) throws ToolError {
			if (!(xml.contains ("<mxGraphModel") || xml.contains ("<mxfile")))
				throw new ToolError.INVALID_ARGUMENT ("drawio_xml must be a draw.io <mxfile> or <mxGraphModel>");
		}

		// Source of a diagram from the arguments: exactly one of the two.
		public static void source (Json.Object args, out string? mermaid, out string? xml) throws ToolError {
			mermaid = Tool.optional_string (args, "mermaid");
			xml = Tool.optional_string (args, "drawio_xml");
			if ((mermaid == null) == (xml == null))
				throw new ToolError.INVALID_ARGUMENT ("Give either \"mermaid\" or \"drawio_xml\"");
			if (mermaid != null) {
				mermaid = clean_mermaid (mermaid);
				if (mermaid == "") throw new ToolError.INVALID_ARGUMENT ("\"mermaid\" is empty");
			} else {
				check_xml (xml);
			}
		}

		public static void save (File file, string svg) throws ToolError {
			try {
				var parent = file.get_parent ();
				if (parent != null && !parent.query_exists ()) parent.make_directory_with_parents ();
			} catch (Error e) {
				throw new ToolError.FAILED ("Couldn't create %s: %s", file.get_parent ().get_path (), e.message);
			}
			NoteWriter.write (file.get_path (), svg);
		}

		public static Json.Object describe (Folio.Notebook nb, Folio.Note note, string text, string link) {
			var o = new Json.Object ();
			o.set_string_member ("link", link);
			File? file = null;
			try {
				file = resolve (nb, note, link);
			} catch (ToolError e) {
				o.set_string_member ("error", e.message);
				return o;
			}
			var rel = File.new_for_path (nb.path).get_relative_path (file);
			o.set_string_member ("file", rel ?? file.get_path ());
			var name = file.get_basename ();
			o.set_string_member ("kind", name.has_suffix (".excalidraw.svg") ? "excalidraw" : "drawio");
			o.set_boolean_member ("exists", file.query_exists ());
			if (file.query_exists () && name.has_suffix (".drawio.svg")) {
				try {
					var svg = Notes.read_file (file.get_path ());
					var xml = xml_from_svg (svg);
					if (xml != null) {
						o.set_string_member ("drawio_xml", xml);
						o.set_string_member ("revision", NoteWriter.revision (svg));
						Json.Array shapes, arrows;
						labels (xml, out shapes, out arrows);
						o.set_array_member ("shapes", shapes);
						o.set_array_member ("arrows", arrows);
					}
				} catch (ToolError e) {
					o.set_string_member ("error", e.message);
				}
			}
			var original = original_for (text, link);
			if (original != null) o.set_string_member ("mermaid_original", original.code);
			return o;
		}
	}

	public class CreateDiagramTool : Tool {
		public override string name { get { return "create_diagram"; } }
		public override string title { get { return "Create a draw.io diagram"; } }
		public override string description { get {
			return "Make an editable draw.io diagram from Mermaid code or draw.io XML, save it next to the note "
				+ "(assets/<note>-diagrama-N.drawio.svg) and link it in the note as an image. The user can open it in Dev Notes and "
				+ "edit it by hand. Mermaid code is kept in the note below the image (```mermaid-original), so it can be reimported. "
				+ "For a diagram that stays as Mermaid code, use add_mermaid instead.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"},
					"mermaid": {"type": "string", "description": "Mermaid code (flowchart, sequence, class, ER…)"},
					"drawio_xml": {"type": "string", "description": "draw.io <mxfile> or <mxGraphModel>"},
					"caption": {"type": "string", "description": "Image alt text (default \"Diagrama\")"},
					"after_heading": {"type": "string", "description": "Heading text (without #) whose section gets the diagram; default: end of the note"},
					"revision": {"type": "string", "description": "Revision from read_note (recommended)"}
				},
				"required": ["notebook", "path"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			string? mermaid, xml;
			Drawings.source (args, out mermaid, out xml);
			var caption = (optional_string (args, "caption") ?? "Diagrama").replace ("]", "").replace ("\n", " ").strip ();
			if (caption == "") caption = "Diagrama";
			var current = Notes.read_file (note.path);
			NoteWriter.check_revision (current, optional_string (args, "revision"));
			var heading = optional_string (args, "after_heading");
			// Fail on a wrong heading before asking anything.
			AddMermaidTool.insert_block (current, "", heading);

			yield ensure_writable (server, nb, note.folder, "add a draw.io diagram to the note \"%s\"".printf (note.rel_path));
			var svg = yield server.drawio.render (mermaid, xml);
			NoteWriter.check_revision (Notes.read_file (note.path), NoteWriter.revision (current));

			var file = Drawings.new_file (note);
			Drawings.save (file, svg);
			var link = Drawings.link_for (note, file);
			var block = "![%s](%s)".printf (caption, link);
			if (mermaid != null) block += "\n\n```mermaid-original drawio=%s\n%s\n```".printf (link, mermaid);
			var text = AddMermaidTool.insert_block (current, block, heading);
			NoteWriter.write (note.path, text);

			var result = NoteWriter.result (nb, note.rel_path, text);
			result.set_string_member ("diagram", link);
			result.set_string_member ("file", File.new_for_path (nb.path).get_relative_path (file) ?? file.get_path ());
			Json.Array shapes, arrows;
			Drawings.labels (Drawings.xml_from_svg (svg) ?? "", out shapes, out arrows);
			result.set_array_member ("shapes", shapes);
			result.set_array_member ("arrows", arrows);
			return result;
		}
	}

	public class ConvertMermaidTool : Tool {
		public override string name { get { return "convert_mermaid_block"; } }
		public override string title { get { return "Turn a Mermaid block into a draw.io diagram"; } }
		public override string description { get {
			return "Convert a ```mermaid block of a note into an editable draw.io diagram, like \"Edit\" in Dev Notes: the block becomes "
				+ "the diagram's image, and the code stays below it as ```mermaid-original (no longer drawn).";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"},
					"index": {"type": "integer", "minimum": 0, "description": "Which ```mermaid block, 0 = first (default)"},
					"revision": {"type": "string", "description": "Revision from read_note (recommended)"}
				},
				"required": ["notebook", "path"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			var current = Notes.read_file (note.path);
			NoteWriter.check_revision (current, optional_string (args, "revision"));
			var blocks = Drawings.mermaid_blocks (current);
			var index = optional_int (args, "index", 0, 0, 1000);
			if (blocks.size == 0) throw new ToolError.NOT_FOUND ("The note has no ```mermaid block");
			if (index >= blocks.size)
				throw new ToolError.NOT_FOUND ("The note has %d ```mermaid block(s); index %d doesn't exist", blocks.size, index);
			var block = blocks[index];
			if (block.code.strip () == "") throw new ToolError.INVALID_ARGUMENT ("That ```mermaid block is empty");

			yield ensure_writable (server, nb, note.folder, "turn a Mermaid block of \"%s\" into a draw.io diagram".printf (note.rel_path));
			var svg = yield server.drawio.render (block.code, null);
			NoteWriter.check_revision (Notes.read_file (note.path), NoteWriter.revision (current));

			var file = Drawings.new_file (note);
			Drawings.save (file, svg);
			var link = Drawings.link_for (note, file);
			var opening = "%s![Diagrama](%s)\n\n%s%smermaid-original drawio=%s".printf (
				block.indent, link, block.indent, block.fence, link);
			var text = Drawings.replace_lines (current, block.start, block.start, opening);
			NoteWriter.write (note.path, text);

			var result = NoteWriter.result (nb, note.rel_path, text);
			result.set_string_member ("diagram", link);
			result.set_int_member ("mermaid_blocks", Notes.count_mermaid_blocks (text));
			return result;
		}
	}

	public class ReadDiagramTool : Tool {
		public override string name { get { return "read_diagram"; } }
		public override string title { get { return "Read the diagrams of a note"; } }
		public override string description { get {
			return "Read the drawings linked in a note: for draw.io, the diagram's XML, the text of its shapes and arrows, "
				+ "and the Mermaid code it came from (if kept). Without `diagram`, describes every drawing of the note.";
		} }
		public override bool read_only { get { return true; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"},
					"diagram": {"type": "string", "description": "The drawing's link as written in the note (from read_note → drawings)"}
				},
				"required": ["notebook", "path"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			var text = Notes.read_file (note.path);
			var wanted = optional_string (args, "diagram");
			var list = new Json.Array ();
			if (wanted != null) {
				var file = Drawings.resolve (nb, note, wanted);
				var link = Drawings.find_link (nb, note, text, file) ?? wanted;
				var d = Drawings.describe (nb, note, text, link);
				if (!d.get_boolean_member ("exists"))
					throw new ToolError.NOT_FOUND ("The drawing \"%s\" doesn't exist", wanted);
				list.add_object_element (d);
			} else {
				foreach (var link in Drawings.raw_links (text))
					list.add_object_element (Drawings.describe (nb, note, text, link));
			}
			var result = new Json.Object ();
			result.set_string_member ("notebook", nb.name);
			result.set_string_member ("path", note.rel_path);
			result.set_array_member ("diagrams", list);
			return result;
		}
	}

	public class UpdateDiagramTool : Tool {
		public override string name { get { return "update_diagram"; } }
		public override string title { get { return "Change a draw.io diagram"; } }
		public override string description { get {
			return "Replace a draw.io diagram linked in a note with new Mermaid code or draw.io XML (read it first with read_diagram; "
				+ "to keep the user's hand edits, change its drawio_xml). With Mermaid, the ```mermaid-original code kept in the note is updated too.";
		} }
		public override bool read_only { get { return false; } }
		public override string input_schema { get {
			return """{
				"type": "object",
				"properties": {
					"notebook": {"type": "string"},
					"path": {"type": "string", "description": "Note path relative to the notebook"},
					"diagram": {"type": "string", "description": "The drawing's link as written in the note"},
					"mermaid": {"type": "string"},
					"drawio_xml": {"type": "string"},
					"revision": {"type": "string", "description": "Revision of the drawing from read_diagram (recommended)"}
				},
				"required": ["notebook", "path", "diagram"],
				"additionalProperties": false
			}""";
		} }

		public override async Json.Object call (Json.Object args, Server server) throws ToolError {
			var nb = server.notes.find_notebook (require_string (args, "notebook"));
			var note = server.notes.find_note (nb, require_string (args, "path"));
			var wanted = require_string (args, "diagram");
			var file = Drawings.resolve (nb, note, wanted);
			if (!file.get_basename ().has_suffix (".drawio.svg"))
				throw new ToolError.INVALID_ARGUMENT ("Only draw.io diagrams (.drawio.svg) can be changed here");
			if (!file.query_exists ()) throw new ToolError.NOT_FOUND ("The drawing \"%s\" doesn't exist", wanted);
			string? mermaid, xml;
			Drawings.source (args, out mermaid, out xml);
			var old_svg = Notes.read_file (file.get_path ());
			NoteWriter.check_revision (old_svg, optional_string (args, "revision"));
			var text = Notes.read_file (note.path);
			var link = Drawings.find_link (nb, note, text, file);
			if (link == null) throw new ToolError.NOT_FOUND ("The note doesn't link \"%s\"", wanted);

			yield ensure_writable (server, nb, note.folder, "change the diagram \"%s\" of \"%s\"".printf (link, note.rel_path));
			var svg = yield server.drawio.render (mermaid, xml);
			NoteWriter.check_revision (Notes.read_file (file.get_path ()), NoteWriter.revision (old_svg));
			Drawings.save (file, svg);

			var note_changed = false;
			if (mermaid != null) {
				var current = Notes.read_file (note.path);
				var original = Drawings.original_for (current, link);
				if (original != null) {
					var body = new StringBuilder ();
					foreach (var l in mermaid.split ("\n")) body.append (original.indent).append (l).append_c ('\n');
					var lines = current.split ("\n");
					var closing = original.end < lines.length ? lines[original.end] : original.indent + "```";
					var replacement = lines[original.start] + "\n" + body.str + closing;
					current = Drawings.replace_lines (current, original.start, original.end, replacement);
					NoteWriter.write (note.path, current);
					note_changed = true;
				}
			}
			var result = Drawings.describe (nb, note, Notes.read_file (note.path), link);
			result.remove_member ("drawio_xml");
			result.set_boolean_member ("note_changed", note_changed);
			return result;
		}
	}
}

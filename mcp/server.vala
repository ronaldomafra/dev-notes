/* server.vala
 *
 * O servidor MCP: negocia a versão do protocolo, lista e executa as
 * ferramentas. Guarda o que o cliente declarou no `initialize` (nome e se
 * sabe fazer perguntas ao usuário — elicitation — para pedir permissão).
 */

namespace DevNotesMcp {

	public class Server : Object {

		// Newest first; the client's version is used when we know it.
		private const string[] PROTOCOL_VERSIONS = { "2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05" };

		private const string INSTRUCTIONS = """Dev Notes is the user's Markdown notes app (GNOME). Notes live in notebooks; a notebook can have folders. Paths of notes are relative to their notebook, like "Backend/Auth flow.md".
Start with list_notebooks, then read what you need. Notes may link drawings (.drawio.svg / .excalidraw.svg) kept in an assets/ folder next to the note.
External notebooks point to the user's project folders: they are read-only for you unless the user grants permission when asked.
Linked folders (list_notebooks → linked_folders) show a folder of the user's inside a notebook without copying; changing their files also asks the user. To bring a project's docs in: scan_folder to preview, then link_folder.
Diagrams: add_mermaid puts Mermaid code in a note (drawn by the app). create_diagram / convert_mermaid_block make an editable draw.io drawing (assets/*.drawio.svg) linked in the note; the user can then edit it by hand in Dev Notes. read_diagram / update_diagram work on those drawings.""";

		public Transport transport { get; private set; }
		public Notes notes { get; private set; }
		public Permission permission { get; private set; }
		public bool read_only { get; private set; }

		// draw.io off screen, started on first use (about 2 s).
		private DrawioRenderer? _drawio = null;
		public DrawioRenderer drawio {
			get {
				if (_drawio == null) _drawio = new DrawioRenderer ();
				return _drawio;
			}
		}

		public string client_name { get; private set; default = "MCP client"; }
		public bool client_supports_elicitation { get; private set; default = false; }

		private Gee.ArrayList<Tool> tools = new Gee.ArrayList<Tool> ();

		public signal void finished ();

		public Server (Transport transport, bool read_only) {
			this.transport = transport;
			this.read_only = read_only;
			this.notes = new Notes ();
			this.permission = new Permission (this);

			register (new ListNotebooksTool ());
			register (new ReadNoteTool ());
			register (new ListNotesTool ());
			register (new SearchNotesTool ());
			register (new CreateNotebookTool ());
			register (new CreateFolderTool ());
			register (new CreateNoteTool ());
			register (new UpdateNoteTool ());
			register (new AddMermaidTool ());
			register (new DeleteNoteTool ());
			register (new ScanFolderTool ());
			register (new ReadFileTool ());
			register (new LinkFolderTool ());
			register (new UnlinkFolderTool ());
			register (new RenameLinkedFolderTool ());
			register (new CreateDiagramTool ());
			register (new ConvertMermaidTool ());
			register (new ReadDiagramTool ());
			register (new UpdateDiagramTool ());

			transport.request.connect ((id, method, parameters) => handle.begin (id, method, parameters));
			transport.notification.connect (on_notification);
			transport.closed.connect (() => finished ());
		}

		private void register (Tool tool) {
			if (read_only && !tool.read_only) return;
			tools.add (tool);
		}

		private void on_notification (string method, Json.Object parameters) {
			// notifications/initialized, notifications/cancelled…: nothing to do.
			debug ("notification %s", method);
		}

		private async void handle (Json.Node id, string method, Json.Object parameters) {
			try {
				switch (method) {
					case "initialize":
						transport.send_result (id, object_node (initialize (parameters)));
						break;
					case "ping":
						transport.send_result (id, object_node (new Json.Object ()));
						break;
					case "tools/list":
						transport.send_result (id, object_node (list_tools ()));
						break;
					case "tools/call":
						var result = yield call_tool (parameters);
						transport.send_result (id, object_node (result));
						break;
					default:
						transport.send_error (id, -32601, "Method not found: " + method);
						break;
				}
			} catch (ToolError e) {
				transport.send_error (id, -32602, e.message);
			} catch (Error e) {
				transport.send_error (id, -32603, e.message);
			}
		}

		private Json.Object initialize (Json.Object parameters) {
			string version = PROTOCOL_VERSIONS[0];
			if (parameters.has_member ("protocolVersion")) {
				var asked = parameters.get_string_member ("protocolVersion");
				foreach (var v in PROTOCOL_VERSIONS) {
					if (v == asked) { version = asked; break; }
				}
			}
			if (parameters.has_member ("clientInfo")) {
				var info = parameters.get_object_member ("clientInfo");
				if (info.has_member ("title")) client_name = info.get_string_member ("title");
				else if (info.has_member ("name")) client_name = info.get_string_member ("name");
			}
			if (parameters.has_member ("capabilities")) {
				var caps = parameters.get_object_member ("capabilities");
				client_supports_elicitation = caps.has_member ("elicitation");
			}
			var line = "client \"%s\", protocol %s, elicitation: %s".printf (client_name, version,
				client_supports_elicitation ? "yes" : "no");
			message ("%s", line);
			session_log (line);

			var result = new Json.Object ();
			result.set_string_member ("protocolVersion", version);
			var caps = new Json.Object ();
			var tools_cap = new Json.Object ();
			tools_cap.set_boolean_member ("listChanged", false);
			caps.set_object_member ("tools", tools_cap);
			result.set_object_member ("capabilities", caps);
			var info = new Json.Object ();
			info.set_string_member ("name", "dev-notes");
			info.set_string_member ("title", "Dev Notes");
			info.set_string_member ("version", Config.VERSION);
			result.set_object_member ("serverInfo", info);
			result.set_string_member ("instructions", INSTRUCTIONS);
			return result;
		}

		private Json.Object list_tools () throws Error {
			var list = new Json.Array ();
			foreach (var tool in tools) list.add_object_element (tool.describe ());
			var result = new Json.Object ();
			result.set_array_member ("tools", list);
			return result;
		}

		private async Json.Object call_tool (Json.Object parameters) throws ToolError {
			if (!parameters.has_member ("name"))
				throw new ToolError.INVALID_ARGUMENT ("Missing tool name");
			var name = parameters.get_string_member ("name");
			Tool? tool = null;
			foreach (var t in tools) {
				if (t.name == name) { tool = t; break; }
			}
			if (tool == null) throw new ToolError.INVALID_ARGUMENT ("Unknown tool: %s", name);
			var args = parameters.has_member ("arguments") && parameters.get_member ("arguments").get_node_type () == Json.NodeType.OBJECT
				? parameters.get_object_member ("arguments") : new Json.Object ();

			var result = new Json.Object ();
			var content = new Json.Array ();
			var text = new Json.Object ();
			text.set_string_member ("type", "text");
			try {
				var data = yield tool.call (args, this);
				text.set_string_member ("text", Json.to_string (object_node (data), true));
				result.set_object_member ("structuredContent", data);
			} catch (ToolError e) {
				// Tool errors go back to the agent as a result, so it can react.
				text.set_string_member ("text", e.message);
				result.set_boolean_member ("isError", true);
			}
			content.add_object_element (text);
			result.set_array_member ("content", content);
			return result;
		}

		// One line per session in ~/.var/app/<app>/cache/dev-notes/mcp.log: which
		// agents connected and whether they can ask the user (elicitation).
		private static void session_log (string line) {
			var dir = Path.build_filename (Environment.get_user_cache_dir (), "dev-notes");
			var path = Path.build_filename (dir, "mcp.log");
			try {
				DirUtils.create_with_parents (dir, 0700);
				string old_text = "";
				if (GLib.FileUtils.test (path, FileTest.EXISTS)) GLib.FileUtils.get_contents (path, out old_text);
				var lines = old_text.strip ().split ("\n");
				var keep = new StringBuilder ();
				// Keep the last 200 lines.
				for (int i = int.max (0, lines.length - 199); i < lines.length; i++) {
					if (lines[i] != "") keep.append (lines[i]).append ("\n");
				}
				keep.append ("%s %s\n".printf (new DateTime.now_local ().format ("%Y-%m-%d %H:%M:%S"), line));
				GLib.FileUtils.set_contents (path, keep.str);
			} catch (Error e) {
				debug ("mcp.log: %s", e.message);
			}
		}

		public static Json.Node object_node (Json.Object o) {
			var node = new Json.Node (Json.NodeType.OBJECT);
			node.set_object (o);
			return node;
		}
	}
}

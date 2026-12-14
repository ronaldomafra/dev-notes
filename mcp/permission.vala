/* permission.vala
 *
 * Pergunta ao usuário antes de mexer em pastas que não são do Dev Notes
 * (notebooks externos e pastas vinculadas). A resposta vem sempre do usuário:
 *   1. pelo próprio agente (MCP elicitation), quando o cliente sabe perguntar;
 *   2. senão, por um diálogo do Dev Notes na área de trabalho.
 * "Nesta sessão" vale enquanto este processo estiver rodando, só para a pasta.
 */

namespace DevNotesMcp {

	public enum Answer {
		ONCE,
		SESSION,
		DENY
	}

	public class Permission : Object {

		private weak Server server;
		private Gee.HashSet<string> session_grants = new Gee.HashSet<string> ();

		public Permission (Server server) {
			this.server = server;
		}

		// `folder` identifies what is being granted (an absolute folder path);
		// `what` describes the change, e.g. "change Decisões.md in App X".
		public async void require (string folder, string what) throws ToolError {
			if (folder in session_grants) return;
			var answer = yield ask (folder, what);
			switch (answer) {
				case Answer.SESSION:
					session_grants.add (folder);
					return;
				case Answer.ONCE:
					return;
				default:
					throw new ToolError.DENIED ("The user did not allow this change (%s). Don't retry it unless the user asks.", what);
			}
		}

		public async Answer ask (string folder, string what) {
			var text = "%s wants to %s.\nFolder: %s".printf (server.client_name, what, folder);
			if (server.client_supports_elicitation) {
				try {
					return yield ask_client (text);
				} catch (Error e) {
					warning ("elicitation failed, falling back to the dialog: %s", e.message);
				}
			}
			return yield ask_dialog (server.client_name, what, folder);
		}

		private async Answer ask_client (string text) throws Error {
			var parameters = (Json.Object) Json.from_string ("""{
				"requestedSchema": {
					"type": "object",
					"properties": {
						"decision": {
							"type": "string",
							"title": "Allow this change?",
							"enum": ["once", "session", "deny"],
							"enumNames": ["Allow once", "Allow for this session (this folder)", "Deny"]
						}
					},
					"required": ["decision"]
				}
			}""").get_object ();
			parameters.set_string_member ("message", "Dev Notes: " + text);
			var result = yield server.transport.call ("elicitation/create", parameters);
			if (result == null || result.get_node_type () != Json.NodeType.OBJECT) return Answer.DENY;
			var o = result.get_object ();
			if (!o.has_member ("action") || o.get_string_member ("action") != "accept") return Answer.DENY;
			if (!o.has_member ("content")) return Answer.DENY;
			var content = o.get_object_member ("content");
			var decision = content.has_member ("decision") ? content.get_string_member ("decision") : "deny";
			if (decision == "once") return Answer.ONCE;
			if (decision == "session") return Answer.SESSION;
			return Answer.DENY;
		}

		// Set by the probe/test mode: called with the dialog on screen.
		// (Static fields of a class are only set up once an instance exists; the
		// dialog is used without one, so this list is created on first use.)
		private static Gee.List<Adw.MessageDialog>? _open_dialogs = null;
		public static Gee.List<Adw.MessageDialog> open_dialogs {
			get {
				if (_open_dialogs == null) _open_dialogs = new Gee.ArrayList<Adw.MessageDialog> ();
				return _open_dialogs;
			}
		}

		public static async Answer ask_dialog (string client, string what, string folder) {
			debug ("asking with a dialog");
			if (!Display.ensure ()) {
				warning ("no display to ask for permission: denied");
				return Answer.DENY;
			}
			// A window of its own (this process has no other window), so the
			// message dialog — not Adw.AlertDialog, which needs a parent.
			var dialog = new Adw.MessageDialog (null,
				"Allow %s?".printf (client),
				"%s wants to %s.\n\nFolder: %s\n\nThis folder is not managed by Dev Notes.".printf (client, what, folder));
			dialog.add_response ("deny", "_Deny");
			dialog.add_response ("once", "Allow _Once");
			dialog.add_response ("session", "Allow for This _Session");
			dialog.set_response_appearance ("deny", Adw.ResponseAppearance.DESTRUCTIVE);
			dialog.set_response_appearance ("once", Adw.ResponseAppearance.SUGGESTED);
			dialog.default_response = "deny";
			dialog.close_response = "deny";

			dialog.title = "Dev Notes";
			dialog.default_width = 440;
			open_dialogs.add (dialog);
			dialog.present ();
			debug ("dialog presented");
			var response = yield dialog.choose (null);
			open_dialogs.remove (dialog);
			dialog.destroy ();

			if (response == "once") return Answer.ONCE;
			if (response == "session") return Answer.SESSION;
			return Answer.DENY;
		}
	}

	// GTK starts only when needed (dialog, draw.io): the server itself works
	// without a display.
	public class Display : Object {
		private static bool tried = false;
		private static bool ok = false;

		public static bool ensure () {
			if (!tried) {
				tried = true;
				ok = Gtk.init_check ();
				if (ok) Adw.init ();
			}
			return ok;
		}
	}
}

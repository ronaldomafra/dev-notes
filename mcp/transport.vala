/* transport.vala
 *
 * JSON-RPC 2.0 sobre stdio, uma mensagem por linha (transporte stdio do MCP).
 * Só as mensagens do protocolo vão para a saída padrão; todo o resto (avisos,
 * logs) vai para stderr — ver main.vala.
 */

namespace DevNotesMcp {

	public errordomain RpcError {
		FAILED,
		CLOSED
	}

	// A request we sent to the client, waiting for its response.
	private class Pending {
		public SourceFunc callback;
		public Json.Node? result = null;
		public string? error = null;
	}

	public class Transport : Object {

		public signal void request (Json.Node id, string method, Json.Object parameters);
		public signal void notification (string method, Json.Object parameters);
		public signal void closed ();

		private DataInputStream input;
		private OutputStream output;
		private int64 next_id = 1;
		private HashTable<string, Pending> pending = new HashTable<string, Pending> (str_hash, str_equal);

		public Transport (InputStream input, OutputStream output) {
			this.input = new DataInputStream (input);
			this.input.newline_type = DataStreamNewlineType.ANY;
			this.output = output;
		}

		public void start () {
			read_loop.begin ();
		}

		private async void read_loop () {
			while (true) {
				string? line = null;
				try {
					line = yield input.read_line_utf8_async (Priority.DEFAULT, null);
				} catch (Error e) {
					warning ("stdin: %s", e.message);
				}
				if (line == null) break;
				debug ("<- %s", line);
				line = line.strip ();
				if (line == "") continue;
				dispatch (line);
			}
			closed ();
		}

		private void dispatch (string line) {
			var parser = new Json.Parser ();
			try {
				parser.load_from_data (line);
			} catch (Error e) {
				send_error (null, -32700, "Parse error: " + e.message);
				return;
			}
			var root = parser.get_root ();
			if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
				send_error (null, -32600, "Invalid request");
				return;
			}
			var msg = root.get_object ();
			Json.Node? id = msg.has_member ("id") ? msg.get_member ("id") : null;

			if (msg.has_member ("method")) {
				var method = msg.get_string_member ("method");
				var parameters = msg.has_member ("params") && msg.get_member ("params").get_node_type () == Json.NodeType.OBJECT
					? msg.get_object_member ("params") : new Json.Object ();
				if (id != null) request (id, method, parameters);
				else notification (method, parameters);
				return;
			}

			// A response to one of our requests.
			if (id == null) return;
			var key = id_key (id);
			var p = pending.get (key);
			if (p == null) return;
			pending.remove (key);
			if (msg.has_member ("error")) {
				var err = msg.get_object_member ("error");
				p.error = err.has_member ("message") ? err.get_string_member ("message") : "error";
			} else if (msg.has_member ("result")) {
				p.result = msg.get_member ("result").copy ();
			}
			Idle.add ((owned) p.callback);
		}

		private static string id_key (Json.Node id) {
			return Json.to_string (id, false);
		}

		// Sends a request to the client and waits for its result.
		public async Json.Node? call (string method, Json.Object parameters) throws RpcError {
			var id = next_id++;
			var p = new Pending ();
			p.callback = call.callback;
			var id_node = new Json.Node (Json.NodeType.VALUE);
			id_node.set_int (id);
			pending.insert (id_key (id_node), p);

			var msg = new Json.Object ();
			msg.set_string_member ("jsonrpc", "2.0");
			msg.set_int_member ("id", id);
			msg.set_string_member ("method", method);
			msg.set_object_member ("params", parameters);
			write (msg);
			yield;
			if (p.error != null) throw new RpcError.FAILED (p.error);
			return p.result;
		}

		public void send_result (Json.Node id, Json.Node result) {
			var msg = new Json.Object ();
			msg.set_string_member ("jsonrpc", "2.0");
			msg.set_member ("id", id.copy ());
			msg.set_member ("result", result);
			write (msg);
		}

		public void send_error (Json.Node? id, int code, string message) {
			var msg = new Json.Object ();
			msg.set_string_member ("jsonrpc", "2.0");
			if (id != null) msg.set_member ("id", id.copy ());
			else msg.set_null_member ("id");
			var err = new Json.Object ();
			err.set_int_member ("code", code);
			err.set_string_member ("message", message);
			msg.set_object_member ("error", err);
			write (msg);
		}

		public void send_notification (string method, Json.Object parameters) {
			var msg = new Json.Object ();
			msg.set_string_member ("jsonrpc", "2.0");
			msg.set_string_member ("method", method);
			msg.set_object_member ("params", parameters);
			write (msg);
		}

		private void write (Json.Object msg) {
			var node = new Json.Node (Json.NodeType.OBJECT);
			node.set_object (msg);
			var text = Json.to_string (node, false) + "\n";
			debug ("-> %s", text.strip ());
			try {
				size_t written;
				output.write_all (text.data, out written);
				output.flush ();
			} catch (Error e) {
				warning ("stdout: %s", e.message);
			}
		}
	}
}

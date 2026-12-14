/* tool.vala
 *
 * Base das ferramentas MCP. Cada ferramenta declara nome, descrição, esquema
 * dos parâmetros (JSON Schema) e se só lê; `call` devolve um objeto JSON que
 * vai ao agente como `structuredContent` e também como texto.
 */

namespace DevNotesMcp {

	public errordomain ToolError {
		INVALID_ARGUMENT,
		NOT_FOUND,
		ALREADY_EXISTS,
		DENIED,
		FAILED
	}

	public abstract class Tool : Object {

		public abstract string name { get; }
		public abstract string title { get; }
		public abstract string description { get; }
		// Only reads: listed in --read-only mode too.
		public abstract bool read_only { get; }
		// JSON Schema of the arguments, as JSON text.
		public abstract string input_schema { get; }

		public abstract async Json.Object call (Json.Object args, Server server) throws ToolError;

		public Json.Object describe () throws Error {
			var o = new Json.Object ();
			o.set_string_member ("name", name);
			o.set_string_member ("title", title);
			o.set_string_member ("description", description);
			o.set_member ("inputSchema", Json.from_string (input_schema));
			var annotations = new Json.Object ();
			annotations.set_string_member ("title", title);
			annotations.set_boolean_member ("readOnlyHint", read_only);
			annotations.set_boolean_member ("openWorldHint", false);
			o.set_object_member ("annotations", annotations);
			return o;
		}

		// Writing outside the app's own storage (external notebooks; later also
		// linked folders) needs the user's permission.
		// `folder` is where the change happens, relative to the notebook ("" =
		// root): inside a linked folder, the linked folder needs permission.
		protected static async void ensure_writable (Server server, Folio.Notebook notebook, string folder, string what) throws ToolError {
			// Inside a linked folder (of any notebook), the linked folder is
			// what changes.
			var local = notebook as Folio.LocalNotebook;
			var link = local != null ? local.link_for (folder) : null;
			if (link != null) {
				if (link.editable) return;
				yield server.permission.require (link.source, "%s in the linked folder \"%s\" of notebook \"%s\"".printf (what, link.name, notebook.name));
				return;
			}
			if (notebook.is_external)
				yield server.permission.require (notebook.path, "%s in the external notebook \"%s\"".printf (what, notebook.name));
		}

		protected static int optional_int (Json.Object args, string key, int fallback, int min, int max) throws ToolError {
			if (!args.has_member (key) || args.get_null_member (key)) return fallback;
			var node = args.get_member (key);
			if (node.get_value_type () != typeof (int64))
				throw new ToolError.INVALID_ARGUMENT ("Argument \"%s\" must be a whole number", key);
			return (int) node.get_int ().clamp (min, max);
		}

		/*
		 * Argument helpers
		 */

		protected static string require_string (Json.Object args, string key) throws ToolError {
			var v = optional_string (args, key);
			if (v == null || v.strip () == "")
				throw new ToolError.INVALID_ARGUMENT ("Missing argument \"%s\"", key);
			return v;
		}

		public static string? optional_string (Json.Object args, string key) throws ToolError {
			if (!args.has_member (key) || args.get_null_member (key)) return null;
			var node = args.get_member (key);
			if (node.get_value_type () != typeof (string))
				throw new ToolError.INVALID_ARGUMENT ("Argument \"%s\" must be a string", key);
			return node.get_string ();
		}

		protected static bool optional_bool (Json.Object args, string key, bool fallback) throws ToolError {
			if (!args.has_member (key) || args.get_null_member (key)) return fallback;
			var node = args.get_member (key);
			if (node.get_value_type () != typeof (bool))
				throw new ToolError.INVALID_ARGUMENT ("Argument \"%s\" must be true or false", key);
			return node.get_boolean ();
		}
	}
}

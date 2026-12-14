/* editor_scheme.vala
 *
 * Esquema devnotes:// que entrega os editores embutidos ao WebKit, sem internet.
 * Usado pela janela dos editores e pelo servidor MCP (devnotes-mcp).
 */

namespace Folio {

	// Serves the embedded editors to WebKit: devnotes://drawio/… and
	// devnotes://excalidraw/… map to <web dir>/drawio and <web dir>/excalidraw.
	public class EditorScheme : Object {

		private static bool registered = false;

		// Paths that were requested but are not in the app (self-test checks
		// this to make sure the trimmed draw.io still has everything it uses).
		public static Gee.ArrayList<string> missing;

		public static string web_dir () {
			var dir = Environment.get_variable ("DEVNOTES_WEB_DIR");
			if (dir != null && dir != "") return dir;
			return Path.build_filename (Config.PKGDATADIR, "web");
		}

		public static void ensure_registered () {
			if (registered) return;
			registered = true;
			missing = new Gee.ArrayList<string> ();
			var context = WebKit.WebContext.get_default ();
			context.register_uri_scheme ("devnotes", handle);
			var security = context.get_security_manager ();
			security.register_uri_scheme_as_secure ("devnotes");
			security.register_uri_scheme_as_cors_enabled ("devnotes");
		}

		private static void handle (WebKit.URISchemeRequest request) {
			string host = request.get_uri ();
			string path = "/";
			try {
				var uri = Uri.parse (request.get_uri (), UriFlags.NONE);
				host = uri.get_host () ?? "";
				path = Uri.unescape_string (uri.get_path ()) ?? "/";
			} catch (Error e) {
				fail (request, request.get_uri ());
				return;
			}
			if (path == "" || path == "/") path = "/index.html";

			if (host == "drawio" && path == "/devnotes-host.html") {
				try {
					var bytes = resources_lookup_data ("/io/github/ronaldomafra/DevNotes/mermaid/drawio-host.html",
						ResourceLookupFlags.NONE);
					finish (request, new MemoryInputStream.from_bytes (bytes), bytes.get_size (), "text/html");
				} catch (Error e) {
					fail (request, path);
				}
				return;
			}

			if ((host != "drawio" && host != "excalidraw") || ".." in path.split ("/")) {
				fail (request, host + path);
				return;
			}

			var file = File.new_for_path (Path.build_filename (web_dir (), host, path));
			try {
				var info = file.query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
				finish (request, file.read (), info.get_size (), content_type (path));
			} catch (Error e) {
				fail (request, host + path);
			}
		}

		private static void finish (WebKit.URISchemeRequest request, InputStream stream, int64 size, string type) {
			var response = new WebKit.URISchemeResponse (stream, size);
			response.set_content_type (type);
			request.finish_with_response (response);
		}

		private static void fail (WebKit.URISchemeRequest request, string what) {
			if (missing != null && !missing.contains (what)) missing.add (what);
			debug ("devnotes:// not found: %s", what);
			request.finish_error (new IOError.NOT_FOUND ("Not found: %s", what));
		}

		private static string content_type (string path) {
			var dot = path.last_index_of (".");
			var ext = dot >= 0 ? path.substring (dot + 1).down () : "";
			switch (ext) {
				case "html": return "text/html";
				case "js": case "mjs": return "text/javascript";
				case "css": return "text/css";
				case "svg": return "image/svg+xml";
				case "png": return "image/png";
				case "gif": return "image/gif";
				case "jpg": case "jpeg": return "image/jpeg";
				case "ico": return "image/x-icon";
				case "woff2": return "font/woff2";
				case "woff": return "font/woff";
				case "ttf": return "font/ttf";
				case "json": return "application/json";
				case "xml": return "application/xml";
				case "wasm": return "application/wasm";
				case "txt": return "text/plain";
				default: return "application/octet-stream";
			}
		}
	}
}

/* diagram_editor_window.vala
 *
 * Janela própria dos editores embutidos: draw.io (diagramas) e Excalidraw
 * (desenho livre). Os arquivos dos editores vêm de dentro do app
 * (PKGDATADIR/web) por um esquema próprio, devnotes://, sem internet.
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

	public enum DiagramKind {
		DRAWIO,
		EXCALIDRAW;

		public string extension () {
			return this == DRAWIO ? ".drawio.svg" : ".excalidraw.svg";
		}
	}

	public class DiagramEditorWindow : Adw.Window {

		public DiagramKind kind { get; construct; }
		public File? target { get; set; }
		public string? suggested_folder { get; set; }
		public string? suggested_name { get; set; }

		// Initial content: an existing editable SVG, or Mermaid code to convert.
		private string? initial_svg;
		private string? initial_mermaid;
		private string? initial_xml;  // draw.io model kept across an appearance change
		private bool keep_dirty = false;
		private Settings settings;

		public bool page_ready { get; private set; default = false; }
		public bool loaded { get; private set; default = false; }
		public bool dirty { get; private set; default = false; }
		public string? last_error { get; private set; default = null; }

		// Code of the Mermaid block this diagram came from (kept in the note as
		// a reference): enables "Reimport from Mermaid".
		public string? mermaid_source { get; set; default = null; }
		private bool reimporting = false;

		public signal void saved (File file);

		private WebKit.WebView web;
		private Adw.WindowTitle title_widget;
		private Adw.ToastOverlay toasts;
		private bool close_after_save = false;
		private bool closing = false;

		public DiagramEditorWindow (Gtk.Window? parent, DiagramKind kind, File? target,
				string? initial_svg, string? initial_mermaid) {
			Object (kind: kind, transient_for: parent, modal: false,
				default_width: 1200, default_height: 820);
			this.target = target;
			this.initial_svg = initial_svg;
			this.initial_mermaid = initial_mermaid;
			build ();
		}

		// Opens an existing .drawio.svg / .excalidraw.svg.
		public static DiagramEditorWindow? open_file (Gtk.Window? parent, File file) throws Error {
			var name = file.get_basename () ?? "";
			var kind = name.has_suffix (".excalidraw.svg") ? DiagramKind.EXCALIDRAW : DiagramKind.DRAWIO;
			uint8[] data;
			file.load_contents (null, out data, null);
			return new DiagramEditorWindow (parent, kind, file, (string) data, null);
		}

		private void build () {
			EditorScheme.ensure_registered ();

			title_widget = new Adw.WindowTitle (
				kind == DiagramKind.DRAWIO ? _("Diagram Editor") : _("Drawing Editor"), "");
			update_subtitle ();

			var header = new Adw.HeaderBar ();
			header.title_widget = title_widget;
			settings = new Settings (Config.APP_ID);
			if (kind == DiagramKind.DRAWIO) {
				var ui_action = new SimpleAction.stateful ("ui", VariantType.STRING,
					new Variant.string (settings.get_string ("diagram-editor-ui")));
				ui_action.activate.connect ((a, v) => {
					if (v == null || v.get_string () == a.get_state ().get_string ()) return;
					a.set_state (v);
					settings.set_string ("diagram-editor-ui", v.get_string ());
					reload_with_ui.begin ();
				});
				var group = new SimpleActionGroup ();
				group.add_action (ui_action);
				insert_action_group ("editor", group);

				var menu = new Menu ();
				menu.append (_("Whiteboard (pencil, text, notes)"), "editor.ui::simple");
				menu.append (_("Classic (shape library)"), "editor.ui::kennedy");
				menu.append (_("Hand-drawn sketch"), "editor.ui::sketch");
				var ui_button = new Gtk.MenuButton () {
					icon_name = "view-paged-symbolic",
					tooltip_text = _("Editor Appearance"),
					menu_model = menu,
				};
				header.pack_end (ui_button);
			}

			if (kind == DiagramKind.DRAWIO) {
				var reimport_button = new Gtk.Button.with_label (_("Reimport from Mermaid"));
				reimport_button.tooltip_text = _("Replace the diagram with the Mermaid code kept in the note");
				reimport_button.visible = false;
				reimport_button.clicked.connect (confirm_reimport);
				notify["mermaid-source"].connect (() => reimport_button.visible = mermaid_source != null);
				header.pack_start (reimport_button);
			}

			var save_button = new Gtk.Button.with_label (_("Save"));
			save_button.add_css_class ("suggested-action");
			save_button.tooltip_text = _("Save (Ctrl+S)");
			save_button.clicked.connect (() => request_save ());
			header.pack_end (save_button);

			web = (WebKit.WebView) Object.@new (typeof (WebKit.WebView),
				"network-session", new WebKit.NetworkSession.ephemeral ());
			web.hexpand = true;
			web.vexpand = true;
			var settings = web.get_settings ();
			settings.enable_back_forward_navigation_gestures = false;
			settings.javascript_can_access_clipboard = true;
			if (Environment.get_variable ("DEVNOTES_SELFTEST") != null)
				settings.enable_write_console_messages_to_stdout = true;

			// Nothing leaves the editor: only devnotes:// and data:/blob: URIs.
			web.decide_policy.connect ((decision, type) => {
				if (type == WebKit.PolicyDecisionType.NAVIGATION_ACTION
						|| type == WebKit.PolicyDecisionType.NEW_WINDOW_ACTION) {
					var nav = ((WebKit.NavigationPolicyDecision) decision).navigation_action;
					var uri = nav.get_request ().get_uri ();
					if (!(uri.has_prefix ("devnotes:") || uri.has_prefix ("about:")
							|| uri.has_prefix ("data:") || uri.has_prefix ("blob:"))) {
						decision.ignore ();
						return true;
					}
				}
				return false;
			});

			// draw.io asks "leave this page?" when the diagram has changes; the
			// app keeps the diagram itself (appearance change), so just leave.
			web.script_dialog.connect ((dialog) => {
				if (dialog.get_dialog_type () == WebKit.ScriptDialogType.BEFORE_UNLOAD_CONFIRM) {
					dialog.confirm_set_confirmed (true);
					return true;
				}
				return false;
			});

			var manager = web.get_user_content_manager ();
			manager.register_script_message_handler ("devnotes", null);
			manager.script_message_received["devnotes"].connect (on_message);

			toasts = new Adw.ToastOverlay ();
			toasts.child = web;

			var view = new Adw.ToolbarView ();
			view.add_top_bar (header);
			view.content = toasts;
			content = view;

			var keys = new Gtk.ShortcutController ();
			keys.scope = Gtk.ShortcutScope.MANAGED;
			keys.add_shortcut (new Gtk.Shortcut (
				Gtk.ShortcutTrigger.parse_string ("<primary>s"),
				new Gtk.CallbackAction (() => { request_save (); return true; })));
			((Gtk.Widget) this).add_controller (keys);

			close_request.connect (on_close_request);

			var dark = Adw.StyleManager.get_default ().dark;
			if (kind == DiagramKind.DRAWIO)
				web.load_uri (drawio_uri ());
			else
				web.load_uri ("devnotes://excalidraw/index.html");
		}

		private string drawio_uri () {
			var dark = Adw.StyleManager.get_default ().dark;
			return "devnotes://drawio/devnotes-host.html?lang=pt-br&dark=%s&ui=%s".printf (
				dark ? "1" : "0", settings.get_string ("diagram-editor-ui"));
		}

		// Reloads draw.io with another appearance, keeping the current diagram.
		private async void reload_with_ui () {
			var was_loaded = page_ready && loaded;
			page_ready = false;
			loaded = false;
			if (was_loaded) {
				var xml = yield eval ("DevNotes.currentXml()");
				if (xml != null && xml.has_prefix ("<")) {
					initial_xml = xml;
					keep_dirty = dirty;
				}
			}
			web.load_uri (drawio_uri ());
		}

		private void update_subtitle () {
			var name = target != null ? target.get_basename () : _("Not saved yet");
			title_widget.subtitle = (dirty ? "• " : "") + name;
		}

		private void on_message (JSC.Value value) {
			var text = value.to_string ();
			Json.Object msg;
			try {
				var parser = new Json.Parser ();
				parser.load_from_data (text);
				msg = parser.get_root ().get_object ();
			} catch (Error e) {
				return;
			}
			switch (msg.get_string_member_with_default ("event", "")) {
				case "ready":
					page_ready = true;
					send_load ();
					break;
				case "loaded":
					loaded = true;
					if (reimporting) {
						reimporting = false;
						dirty = true;
						update_subtitle ();
					}
					if (keep_dirty) {
						keep_dirty = false;
						dirty = true;
						update_subtitle ();
					}
					break;
				case "changed":
					if (loaded && !dirty) {
						dirty = true;
						update_subtitle ();
					}
					break;
				case "save":
					write_svg (msg.get_string_member_with_default ("svg", ""));
					break;
				case "error":
					last_error = msg.get_string_member_with_default ("message", "");
					toast (last_error);
					break;
			}
		}

		private void send_load () {
			var js = new StringBuilder ("DevNotes.load({");
			if (initial_xml != null) {
				js.append ("\"xml\":");
				js.append (js_string (initial_xml));
			} else if (initial_mermaid != null) {
				js.append ("\"mermaid\":");
				js.append (js_string (initial_mermaid));
			} else if (initial_svg != null) {
				js.append ("\"svg\":");
				js.append (js_string (initial_svg));
			}
			if (kind == DiagramKind.EXCALIDRAW) {
				js.append (initial_xml != null || initial_mermaid != null || initial_svg != null ? "," : "");
				js.append ("\"theme\":\"");
				js.append (Adw.StyleManager.get_default ().dark ? "dark" : "light");
				js.append ("\",\"lang\":\"pt-BR\"");
			}
			js.append ("});");
			run_js (js.str);
		}

		private void confirm_reimport () {
			var dialog = new Adw.AlertDialog (_("Reimport from Mermaid?"),
				_("The diagram will be replaced by what the Mermaid code kept in the note draws. Changes and annotations made here will be lost."));
			dialog.add_response ("cancel", _("_Cancel"));
			dialog.add_response ("reimport", _("_Reimport"));
			dialog.set_response_appearance ("reimport", Adw.ResponseAppearance.DESTRUCTIVE);
			dialog.default_response = "cancel";
			dialog.close_response = "cancel";
			dialog.response.connect ((r) => {
				if (r == "reimport") reimport_now ();
			});
			dialog.present (this);
		}

		// Also used by the self-test (no confirmation).
		public void reimport_now () {
			if (mermaid_source == null || !page_ready) return;
			reimporting = true;
			loaded = false;
			run_js ("DevNotes.load({\"mermaid\":" + js_string (mermaid_source) + "});");
		}

		public void request_save () {
			if (!page_ready) return;
			run_js ("DevNotes.save();");
		}

		private void write_svg (string svg) {
			if (svg == "" || !svg.contains ("<svg")) {
				toast (_("The editor returned an empty drawing"));
				close_after_save = false;
				return;
			}
			if (target != null) {
				write_to (target, svg);
				return;
			}
			var dialog = new Gtk.FileDialog () {
				title = kind == DiagramKind.DRAWIO ? _("Save Diagram") : _("Save Drawing"),
				modal = true,
				initial_name = (suggested_name ?? (kind == DiagramKind.DRAWIO ? "diagrama" : "desenho"))
					+ kind.extension (),
			};
			if (suggested_folder != null) {
				DirUtils.create_with_parents (suggested_folder, 0755);
				dialog.initial_folder = File.new_for_path (suggested_folder);
			}
			dialog.save.begin (this, null, (obj, res) => {
				try {
					var file = dialog.save.end (res);
					if (file != null) {
						target = file;
						write_to (file, svg);
					}
				} catch (Error e) {
					close_after_save = false;
					if (!(e is Gtk.DialogError)) toast (e.message);
				}
			});
		}

		// Also used by the self-test (no file dialog).
		public void write_to (File file, string svg) {
			try {
				var parent = file.get_parent ();
				if (parent != null && !parent.query_exists ())
					parent.make_directory_with_parents ();
				file.replace_contents (svg.data, null, false, FileCreateFlags.REPLACE_DESTINATION, null);
				target = file;
				dirty = false;
				update_subtitle ();
				saved (file);
				if (close_after_save) {
					closing = true;
					close ();
				} else {
					toast (_("Saved"));
				}
			} catch (Error e) {
				close_after_save = false;
				toast (e.message);
			}
		}

		private bool on_close_request () {
			if (!dirty || closing) return false;
			var dialog = new Adw.AlertDialog (_("Save changes?"),
				_("The drawing has changes that were not saved."));
			dialog.add_response ("cancel", _("_Cancel"));
			dialog.add_response ("discard", _("_Discard"));
			dialog.add_response ("save", _("_Save"));
			dialog.set_response_appearance ("discard", Adw.ResponseAppearance.DESTRUCTIVE);
			dialog.set_response_appearance ("save", Adw.ResponseAppearance.SUGGESTED);
			dialog.default_response = "save";
			dialog.close_response = "cancel";
			dialog.response.connect ((r) => {
				if (r == "discard") {
					closing = true;
					close ();
				} else if (r == "save") {
					close_after_save = true;
					request_save ();
				}
			});
			dialog.present (this);
			return true;
		}

		private void toast (string text) {
			toasts.add_toast (new Adw.Toast (text));
		}

		private void run_js (string script) {
			// "; true": the result (often a Promise) is not needed.
			web.evaluate_javascript.begin (script + "\n;true", -1, null, null, null, (obj, res) => {
				try {
					web.evaluate_javascript.end (res);
				} catch (Error e) {
					warning ("Diagram editor: %s", e.message);
				}
			});
		}

		// For the self-test.
		public async string? eval (string script) {
			try {
				var v = yield web.evaluate_javascript (script, -1, null, null, null);
				return v.to_string ();
			} catch (Error e) {
				return "error: " + e.message;
			}
		}

		public Gtk.Widget web_view { get { return web; } }

		public async Gdk.Texture? snapshot_page () {
			try {
				return yield web.get_snapshot (WebKit.SnapshotRegion.VISIBLE, WebKit.SnapshotOptions.NONE, null);
			} catch (Error e) {
				return null;
			}
		}

		public static string js_string (string s) {
			var b = new StringBuilder ("\"");
			unichar c;
			int i = 0;
			while (s.get_next_char (ref i, out c)) {
				switch (c) {
					case '"': b.append ("\\\""); break;
					case '\\': b.append ("\\\\"); break;
					case '\n': b.append ("\\n"); break;
					case '\r': b.append ("\\r"); break;
					case '\t': b.append ("\\t"); break;
					case 0x2028: b.append ("\\u2028"); break;
					case 0x2029: b.append ("\\u2029"); break;
					default:
						if (c < 0x20) b.append ("\\u%04x".printf ((uint) c));
						else b.append_unichar (c);
						break;
				}
			}
			b.append_c ('"');
			return b.str;
		}
	}
}

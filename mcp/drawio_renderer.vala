/* drawio_renderer.vala
 *
 * Gera um .drawio.svg com o draw.io embutido rodando num WebKit fora da tela,
 * pelo mesmo caminho do editor (devnotes-host.html: load → export xmlsvg).
 * O arquivo sai igual ao que o editor grava: abre e edita no app.
 */

namespace DevNotesMcp {

	public class DrawioRenderer : Object {

		private WebKit.WebView? web = null;
		private bool ready = false;
		private SourceFunc? waiting = null;
		private string? waiting_for = null;
		private string? saved_svg = null;
		private string? failure = null;

		private const uint TIMEOUT_SECONDS = 60;

		// Exactly one of `mermaid` and `xml` (a draw.io <mxfile> or <mxGraphModel>).
		public async string render (string? mermaid, string? xml) throws ToolError {
			if (!Display.ensure ())
				throw new ToolError.FAILED ("Can't start the diagram engine: no display available");
			yield start ();

			saved_svg = null;
			failure = null;
			var payload = new Json.Object ();
			if (mermaid != null) payload.set_string_member ("mermaid", mermaid);
			else payload.set_string_member ("xml", xml ?? "");
			var json = Json.to_string (Server.object_node (payload), false);

			yield run_and_wait ("DevNotes.load(%s)".printf (json), "loaded");
			// Off screen the page is 0×0, so draw.io zooms the diagram to fit
			// nothing (scale 0.01) and arrows with bends vanish from the export.
			try {
				yield web.evaluate_javascript ("DevNotes.ui().editor.graph.view.scaleAndTranslate(1, 0, 0);true",
					-1, null, null, null);
			} catch (Error e) {
				warning ("draw.io: couldn't reset the zoom: %s", e.message);
			}
			yield run_and_wait ("DevNotes.save()", "save");
			if (saved_svg == null || saved_svg == "")
				throw new ToolError.FAILED ("draw.io did not produce the diagram");
			return saved_svg;
		}

		private async void start () throws ToolError {
			if (ready) return;
			if (web == null) {
				Folio.EditorScheme.ensure_registered ();
				web = (WebKit.WebView) Object.@new (typeof (WebKit.WebView),
					"network-session", new WebKit.NetworkSession.ephemeral ());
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
				web.script_dialog.connect ((dialog) => {
					if (dialog.get_dialog_type () == WebKit.ScriptDialogType.BEFORE_UNLOAD_CONFIRM)
						dialog.confirm_set_confirmed (true);
					return true;
				});
				var manager = web.get_user_content_manager ();
				manager.register_script_message_handler ("devnotes", (string?) null);
				manager.script_message_received["devnotes"].connect (on_message);
			}
			web.load_uri ("devnotes://drawio/devnotes-host.html?lang=en&dark=0&ui=kennedy");
			yield wait_for ("ready");
			ready = true;
		}

		private void on_message (JSC.Value value) {
			var text = value.to_string ();
			string evt = "";
			try {
				var o = Json.from_string (text).get_object ();
				evt = o.get_string_member ("event");
				if (evt == "save") saved_svg = o.get_string_member ("svg");
			} catch (Error e) {
				return;
			}
			debug ("draw.io: %s", evt);
			if (waiting != null && evt == waiting_for) {
				var cb = (owned) waiting;
				waiting = null;
				Idle.add ((owned) cb);
			}
		}

		private async void run_and_wait (string script, string evt) throws ToolError {
			web.evaluate_javascript.begin (script + "\n;true", -1, null, null, null, (obj, res) => {
				try {
					web.evaluate_javascript.end (res);
				} catch (Error e) {
					failure = e.message;
				}
			});
			yield wait_for (evt);
		}

		private async void wait_for (string evt) throws ToolError {
			waiting_for = evt;
			waiting = wait_for.callback;
			bool timed_out = false;
			var timer = Timeout.add_seconds (TIMEOUT_SECONDS, () => {
				timed_out = true;
				if (waiting != null) {
					var cb = (owned) waiting;
					waiting = null;
					cb ();
				}
				return Source.REMOVE;
			});
			yield;
			if (!timed_out) Source.remove (timer);
			if (timed_out) {
				ready = false;
				throw new ToolError.FAILED ("draw.io did not answer (%s)%s", evt,
					failure != null ? ": " + failure : "");
			}
		}
	}
}

/* main.vala — devnotes-mcp
 *
 * Servidor MCP do Dev Notes por stdio. Uso (dentro do Flatpak):
 *   flatpak run --command=devnotes-mcp io.github.ronaldomafra.DevNotes [--read-only]
 *
 * Opções de teste (fase 0, sem cliente MCP):
 *   --probe-drawio=ARQ.svg   gera um diagrama draw.io de exemplo fora da tela
 *   --probe-dialog=ARQ.png   abre o diálogo de permissão, fotografa e nega
 */

namespace DevNotesMcp {

	private static bool opt_read_only = false;
	private static bool opt_version = false;
	private static string? opt_probe_drawio = null;
	private static string? opt_probe_dialog = null;
	// Lives as long as the process.
	private static Server? server = null;

	private const OptionEntry[] OPTIONS = {
		{ "read-only", 0, 0, OptionArg.NONE, ref opt_read_only, "Only offer tools that read", null },
		{ "version", 0, 0, OptionArg.NONE, ref opt_version, "Show the version", null },
		{ "probe-drawio", 0, OptionFlags.HIDDEN, OptionArg.FILENAME, ref opt_probe_drawio, "Test: render a sample draw.io diagram", "FILE" },
		{ "probe-dialog", 0, OptionFlags.HIDDEN, OptionArg.FILENAME, ref opt_probe_dialog, "Test: show the permission dialog", "FILE" },
		{ null }
	};

	private const string SAMPLE_MERMAID = """flowchart LR
    A[Agent] -->|MCP| B(devnotes-mcp)
    B --> C{Writable?}
    C -->|yes| D[Write note]
    C -->|no| E[Ask the user]""";

	public static int main (string[] args) {
		// stdout belongs to the protocol: keep a private copy of it and send
		// everything else printed to fd 1 (by us or by libraries) to stderr.
		var protocol_fd = Posix.dup (1);
		Posix.dup2 (2, 1);
		Log.writer_default_set_use_stderr (true);

		// Tests: Flatpak always sets XDG_CONFIG_HOME/XDG_CACHE_HOME, so these
		// point the config (external notebooks) and cache (mcp.log) elsewhere.
		// Must happen before anything asks GLib for those folders.
		var test_config = Environment.get_variable ("DEVNOTES_CONFIG_HOME");
		if (test_config != null) Environment.set_variable ("XDG_CONFIG_HOME", test_config, true);
		var test_cache = Environment.get_variable ("DEVNOTES_CACHE_HOME");
		if (test_cache != null) Environment.set_variable ("XDG_CACHE_HOME", test_cache, true);

		try {
			var context = new OptionContext ("— Dev Notes MCP server (stdio)");
			context.add_main_entries (OPTIONS, null);
			context.parse (ref args);
		} catch (OptionError e) {
			printerr ("%s\n", e.message);
			return 2;
		}
		if (opt_version) {
			printerr ("devnotes-mcp %s\n", Config.VERSION);
			return 0;
		}

		var loop = new MainLoop ();
		int status = 0;

		if (opt_probe_drawio != null) {
			probe_drawio.begin (opt_probe_drawio, (obj, res) => {
				status = probe_drawio.end (res);
				loop.quit ();
			});
		} else if (opt_probe_dialog != null) {
			probe_dialog.begin (opt_probe_dialog, (obj, res) => {
				status = probe_dialog.end (res);
				loop.quit ();
			});
		} else {
			var transport = new Transport (
				new UnixInputStream (0, false),
				new UnixOutputStream (protocol_fd, true));
			server = new Server (transport, opt_read_only);
			server.finished.connect (() => loop.quit ());
			transport.start ();
			message ("devnotes-mcp %s ready%s", Config.VERSION, opt_read_only ? " (read-only)" : "");
		}

		loop.run ();
		return status;
	}

	private async int probe_drawio (string out_path) {
		var renderer = new DrawioRenderer ();
		var timer = new Timer ();
		try {
			var svg = yield renderer.render (SAMPLE_MERMAID, null);
			GLib.FileUtils.set_contents (out_path, svg);
			printerr ("PROBE drawio: OK %s (%s, %.1fs)\n", out_path, format_size (svg.length), timer.elapsed ());
			// A second diagram reuses the loaded engine.
			timer.reset ();
			yield renderer.render ("flowchart TD\n  X --> Y", null);
			printerr ("PROBE drawio: second diagram %.1fs\n", timer.elapsed ());
			return 0;
		} catch (Error e) {
			printerr ("PROBE drawio: FAIL %s\n", e.message);
			return 1;
		}
	}

	private async int probe_dialog (string png_path) {
		Timeout.add (3000, () => {
			foreach (var dialog in Permission.open_dialogs.to_array ()) {
				Gtk.Window window = dialog;
				{
					var paintable = new Gtk.WidgetPaintable (window);
					var snapshot = new Gtk.Snapshot ();
					paintable.snapshot (snapshot, window.get_width (), window.get_height ());
					var node = snapshot.to_node ();
					if (node == null) {
						printerr ("PROBE dialog: nothing drawn (mapped %s, %dx%d)\n", window.get_mapped ().to_string (),
							window.get_width (), window.get_height ());
					} else {
						window.get_renderer ().render_texture (node, null).save_to_png (png_path);
						printerr ("PROBE dialog: screenshot %s\n", png_path);
					}
				}
				dialog.close ();
			}
			return Source.REMOVE;
		});
		var answer = yield Permission.ask_dialog ("Claude Code", "change \"Decisões.md\" in notebook \"App X\"",
			Environment.get_home_dir () + "/projetos/app-x/docs");
		printerr ("PROBE dialog: answer %s\n", answer.to_string ());
		return answer == Answer.DENY ? 0 : 1;
	}
}

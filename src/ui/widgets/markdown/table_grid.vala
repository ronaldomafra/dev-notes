/* table_grid.vala
 *
 * Tabelas Markdown desenhadas como grade dentro do editor. O texto da tabela
 * não muda: as linhas ficam escondidas (a primeira só transparente, com o
 * espaço da grade embaixo) e a grade é posta por cima, no mesmo lugar. Com o
 * cursor dentro da tabela, ela volta a ser texto com | para editar.
 */

// One table shown as a grid.
private class GtkMarkdown.ShownTable : Object {
	public Gtk.TextMark start;      // start of the first line
	public int lines;               // number of lines of the table
	public string source;           // the table's text when it was drawn
	public Gtk.Widget widget;
	public Gtk.TextTag space;       // last line: room for the grid above it
	public int height;
	public int x = -1;
	public int y = -1;
}

public class GtkMarkdown.TableGrids : Object {

	private weak View view;
	private Gtk.TextBuffer? buffer = null;
	private Gee.ArrayList<ShownTable> shown = new Gee.ArrayList<ShownTable> ();
	private Gtk.TextTag hidden;
	private uint update_source = 0;
	private uint place_source = 0;
	private int tag_seq = 0;
	private int last_width = -1;
	private static Regex? separator = null;
	private static Gtk.CssProvider? css = null;

	public bool enabled { get; set; default = true; }

	// Tables shown as grids right now.
	public int count { get { return shown.size; } }

	// Overlays can't be taken out of a GtkSourceView cleanly, so a grid's
	// holder is kept (hidden) and used again for the next table.
	private Gee.ArrayList<Gtk.Box> free_holders = new Gee.ArrayList<Gtk.Box> ();

	public TableGrids (View view) {
		this.view = view;
		ensure_css ();
	}

	public void attach (Gtk.TextBuffer new_buffer) {
		if (buffer == new_buffer) return;
		if (buffer != null) {
			buffer.changed.disconnect (schedule);
			buffer.notify["cursor-position"].disconnect (schedule);
			buffer.mark_set.disconnect (on_mark_set);
			clear ();
		}
		buffer = new_buffer;
		hidden = buffer.tag_table.lookup ("markdown-table-grid-hidden");
		if (hidden == null) hidden = buffer.create_tag ("markdown-table-grid-hidden", "invisible", true);
		buffer.changed.connect (schedule);
		buffer.notify["cursor-position"].connect (schedule);
		buffer.mark_set.connect (on_mark_set);
		schedule ();
	}

	private void on_mark_set (Gtk.TextIter loc, Gtk.TextMark mark) {
		if (mark == buffer.get_selection_bound ()) schedule ();
	}

	public void schedule () {
		if (update_source != 0) Source.remove (update_source);
		update_source = Timeout.add (120, () => {
			update_source = 0;
			update ();
			return Source.REMOVE;
		});
	}

	// The view's width changed: the grids follow it.
	public void on_resized (int width) {
		if (width == last_width) return;
		last_width = width;
		if (shown.size == 0) return;
		clear ();
		schedule ();
	}

	public void clear () {
		foreach (var t in shown.to_array ()) hide_grid (t);
	}

	private static void ensure_css () {
		if (css != null) return;
		css = new Gtk.CssProvider ();
		css.load_from_string ("""
			.md-table-grid { border: 1px solid alpha(currentColor, .22); border-radius: 6px; }
			.md-table-grid .cell { padding: 5px 12px; border-right: 1px solid alpha(currentColor, .15); border-bottom: 1px solid alpha(currentColor, .15); }
			.md-table-grid .cell.last-col { border-right: none; }
			.md-table-grid .cell.last-row { border-bottom: none; }
			.md-table-grid .cell.head { font-weight: bold; background: alpha(currentColor, .06); }
			.md-table-grid .cell.even { background: alpha(currentColor, .03); }
		""");
		Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css,
			Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
	}

	/*
	 * Finding the tables
	 */

	private class Found {
		public int first;
		public int lines;
		public string text;
	}

	private static bool is_row (string line) {
		return line.strip ().has_prefix ("|");
	}

	private static bool is_separator (string line) {
		try {
			if (separator == null)
				separator = new Regex ("^\\s*\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$");
		} catch (Error e) {
			return false;
		}
		return line.contains ("-") && separator.match (line);
	}

	private Gee.List<Found> find_tables () {
		var result = new Gee.ArrayList<Found> ();
		Gtk.TextIter a, b;
		buffer.get_bounds (out a, out b);
		var lines = buffer.get_text (a, b, true).split ("\n");
		bool fence = false;
		string fence_mark = "";
		for (int i = 0; i < lines.length; i++) {
			var t = lines[i].strip ();
			if (t.has_prefix ("```") || t.has_prefix ("~~~")) {
				var m = t.substring (0, 3);
				if (!fence) { fence = true; fence_mark = m; }
				else if (m == fence_mark) fence = false;
				continue;
			}
			if (fence) continue;
			if (!is_row (lines[i]) || i + 1 >= lines.length || !is_separator (lines[i + 1])) continue;
			int end = i + 2;
			while (end < lines.length && is_row (lines[end])) end++;
			var f = new Found () { first = i, lines = end - i };
			var sb = new StringBuilder ();
			for (int k = i; k < end; k++) sb.append (lines[k]).append_c ('\n');
			f.text = sb.str;
			result.add (f);
			i = end - 1;
		}
		return result;
	}

	/*
	 * Showing and hiding
	 */

	private void update () {
		if (view == null || buffer == null) return;
		var tables = (!enabled || view.text_mode) ? new Gee.ArrayList<Found> () : find_tables ();

		// Lines the cursor or the selection touch stay as text.
		Gtk.TextIter ins, sel;
		buffer.get_iter_at_mark (out ins, buffer.get_insert ());
		buffer.get_iter_at_mark (out sel, buffer.get_selection_bound ());
		int c1 = int.min (ins.get_line (), sel.get_line ());
		int c2 = int.max (ins.get_line (), sel.get_line ());

		var wanted = new Gee.ArrayList<Found> ();
		foreach (var f in tables) {
			var last = f.first + f.lines - 1;
			if (c2 >= f.first && c1 <= last) continue;
			wanted.add (f);
		}

		// Keep grids that are still right, drop the others.
		foreach (var t in shown.to_array ()) {
			Gtk.TextIter at;
			buffer.get_iter_at_mark (out at, t.start);
			Found? same = null;
			foreach (var f in wanted) {
				if (f.first == at.get_line () && f.text == t.source && at.starts_line ()) { same = f; break; }
			}
			if (same != null) wanted.remove (same);
			else hide_grid (t);
		}
		foreach (var f in wanted) show_grid (f);
		schedule_place ();
	}

	private void show_grid (Found f) {
		Gtk.TextIter start, last, end;
		buffer.get_iter_at_line (out start, f.first);
		buffer.get_iter_at_line (out last, f.first + f.lines - 1);
		end = last;
		if (!end.ends_line ()) end.forward_to_line_end ();

		var width = available_width ();
		var widget = holder ();
		widget.append (build_grid (f.text, width));
		widget.visible = true;
		var t = new ShownTable () {
			start = buffer.create_mark (null, start, true),
			lines = f.lines,
			source = f.text,
			widget = widget,
		};
		// All the table's text is hidden; only the newline of its last line
		// stays, an empty line with the grid's height of room above it.
		buffer.apply_tag (hidden, start, end);
		t.space = buffer.create_tag ("markdown-table-grid-%d".printf (++tag_seq));
		buffer.apply_tag (t.space, last, end);

		int min_h, nat_h, b1, b2;
		widget.measure (Gtk.Orientation.VERTICAL, width, out min_h, out nat_h, out b1, out b2);
		t.height = nat_h;
		t.space.pixels_above_lines = nat_h + 6;
		widget.set_data<ShownTable> ("table", t);

		shown.add (t);
	}

	private void hide_grid (ShownTable t) {
		shown.remove (t);
		var box = (Gtk.Box) t.widget;
		box.visible = false;
		var grid = box.get_first_child ();
		if (grid != null) box.remove (grid);
		box.steal_data<ShownTable> ("table");
		free_holders.add (box);
		Gtk.TextIter start, end;
		buffer.get_iter_at_mark (out start, t.start);
		buffer.get_iter_at_line (out end, start.get_line () + t.lines - 1);
		if (!end.ends_line ()) end.forward_to_line_end ();
		buffer.remove_tag (hidden, start, end);
		Gtk.TextIter a, b;
		buffer.get_bounds (out a, out b);
		buffer.remove_tag (t.space, a, b);
		buffer.tag_table.remove (t.space);
		if (!t.start.get_deleted ()) buffer.delete_mark (t.start);
	}

	private Gtk.Box holder () {
		if (free_holders.size > 0) return free_holders.remove_at (free_holders.size - 1);
		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
		box.tooltip_text = _("Click to edit the table");
		box.set_cursor_from_name ("text");
		var click = new Gtk.GestureClick ();
		click.pressed.connect (() => {
			var t = box.get_data<ShownTable> ("table");
			if (t != null) edit_table (t);
		});
		box.add_controller (click);
		view.add_overlay (box, 0, 0);
		return box;
	}

	// Click on a grid: the table becomes text, cursor at its first cell.
	private void edit_table (ShownTable t) {
		Gtk.TextIter at;
		buffer.get_iter_at_mark (out at, t.start);
		var line = at.get_line ();
		hide_grid (t);
		buffer.get_iter_at_line (out at, line);
		while (!at.ends_line () && (at.get_char () == ' ' || at.get_char () == '|')) at.forward_char ();
		buffer.place_cursor (at);
		view.grab_focus ();
	}

	public void schedule_place () {
		if (place_source != 0) return;
		place_source = Idle.add (() => {
			place_source = 0;
			place ();
			return Source.REMOVE;
		});
	}

	// Overlays are in buffer coordinates: put each grid where its table
	// starts (lines above may have changed height).
	public void place () {
		foreach (var t in shown) {
			if (t.start.get_deleted ()) continue;
			Gtk.TextIter at;
			buffer.get_iter_at_mark (out at, t.start);
			Gdk.Rectangle r;
			view.get_iter_location (at, out r);
			Gtk.TextIter last;
			buffer.get_iter_at_line (out last, at.get_line () + t.lines - 1);
			int y, h;
			view.get_line_yrange (last, out y, out h);
			// Sizes are right only once the grid is styled (bold header,
			// padding): measure again and fix the room left for it.
			int min_w, nat_w, min_h, nat_h, b1, b2;
			var grid = t.widget.get_first_child ();
			grid.measure (Gtk.Orientation.HORIZONTAL, -1, out min_w, out nat_w, out b1, out b2);
			var width = int.min (nat_w, available_width ());
			if (t.widget.width_request != width) t.widget.width_request = width;
			t.widget.measure (Gtk.Orientation.VERTICAL, width, out min_h, out nat_h, out b1, out b2);
			if (nat_h + 6 != t.space.pixels_above_lines) {
				t.space.pixels_above_lines = nat_h + 6;
				view.get_line_yrange (last, out y, out h);
			}
			if (r.x == t.x && y == t.y) continue;
			t.x = r.x;
			t.y = y;
			view.move_overlay (t.widget, r.x, y);
		}
	}

	private int available_width () {
		var w = view.get_width ();
		if (w <= 0) w = view.width_request > 0 ? view.width_request : 600;
		w -= view.left_margin + view.right_margin;
		if (view.show_line_numbers) w -= 60;
		return int.max (200, w - 8);
	}

	/*
	 * The grid
	 */

	private static string[] cells_of (string row) {
		var r = row.strip ();
		if (r.has_prefix ("|")) r = r.substring (1);
		if (r.has_suffix ("|") && !r.has_suffix ("\\|")) r = r.substring (0, r.length - 1);
		// Split on | that are not escaped and not inside `code`.
		string[] cells = {};
		var cur = new StringBuilder ();
		bool code = false;
		for (int i = 0; i < r.length; i++) {
			var c = r[i];
			if (c == '\\' && i + 1 < r.length && r[i + 1] == '|') { cur.append_c ('|'); i++; continue; }
			if (c == '`') code = !code;
			if (c == '|' && !code) { cells += cur.str.strip (); cur.truncate (); continue; }
			cur.append_c (c);
		}
		cells += cur.str.strip ();
		return cells;
	}

	private static float[] alignments (string sep, int columns) {
		var cols = cells_of (sep);
		var result = new float[columns];
		for (int i = 0; i < columns; i++) {
			var c = i < cols.length ? cols[i] : "";
			var left = c.has_prefix (":"), right = c.has_suffix (":");
			result[i] = (left && right) ? 0.5f : right ? 1f : 0f;
		}
		return result;
	}

	// Inline Markdown of a cell as Pango markup: code, bold, italic,
	// strikethrough and links.
	public static string cell_markup (string text) {
		var sb = new StringBuilder ();
		int i = 0;
		while (i < text.length) {
			var c = text[i];
			if (c == '`') {
				var close = text.index_of_char ('`', i + 1);
				if (close > i) {
					sb.append ("<tt>").append (Markup.escape_text (text.substring (i + 1, close - i - 1))).append ("</tt>");
					i = close + 1;
					continue;
				}
			}
			if (c == '[') {
				var mid = text.index_of ("](", i);
				var close = mid > 0 ? text.index_of_char (')', mid) : -1;
				if (mid > i && close > mid) {
					sb.append ("<span underline=\"single\">")
						.append (cell_markup (text.substring (i + 1, mid - i - 1))).append ("</span>");
					i = close + 1;
					continue;
				}
			}
			string? tag = null, mark = null;
			if (text.substring (i).has_prefix ("**") || text.substring (i).has_prefix ("__")) { tag = "b"; mark = text.substring (i, 2); }
			else if (text.substring (i).has_prefix ("~~")) { tag = "s"; mark = "~~"; }
			else if (c == '*' || c == '_') { tag = "i"; mark = text.substring (i, 1); }
			if (tag != null) {
				var close = text.index_of (mark, i + mark.length);
				if (close > i + mark.length) {
					sb.append (@"<$tag>").append (cell_markup (text.substring (i + mark.length, close - i - mark.length)))
						.append (@"</$tag>");
					i = close + mark.length;
					continue;
				}
			}
			if (c == '\\' && i + 1 < text.length) { i++; c = text[i]; }
			// Whole UTF-8 characters.
			unichar u;
			int next = i;
			text.get_next_char (ref next, out u);
			sb.append (Markup.escape_text (text.substring (i, next - i)));
			i = next;
		}
		return sb.str;
	}

	private Gtk.Grid build_grid (string source, int width) {
		var rows = new Gee.ArrayList<string> ();
		foreach (var l in source.split ("\n")) if (l.strip () != "") rows.add (l);
		var header = cells_of (rows[0]);
		int columns = header.length;
		var align = alignments (rows[1], columns);

		var grid = new Gtk.Grid () { column_homogeneous = false };
		grid.add_css_class ("md-table-grid");
		int r = 0;
		for (int k = 0; k < rows.size; k++) {
			if (k == 1) continue;   // the separator
			var cells = cells_of (rows[k]);
			for (int col = 0; col < columns; col++) {
				var text = col < cells.length ? cells[col] : "";
				var label = new Gtk.Label (null) {
					use_markup = true,
					wrap = true,
					wrap_mode = Pango.WrapMode.WORD_CHAR,
					xalign = align[col],
					yalign = 0,
					hexpand = true,
					// Long cells wrap; short ones keep one line.
					max_width_chars = int.max (12, width / int.max (1, columns) / 7),
				};
				label.set_markup (cell_markup (text));
				label.add_css_class ("cell");
				if (r == 0) label.add_css_class ("head");
				else if (r % 2 == 0) label.add_css_class ("even");
				if (col == columns - 1) label.add_css_class ("last-col");
				if (k == rows.size - 1) label.add_css_class ("last-row");
				grid.attach (label, col, r, 1, 1);
			}
			r++;
		}
		return grid;
	}
}

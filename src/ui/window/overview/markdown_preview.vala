// A small, read-only rendering of the start of a Markdown note (headings,
// paragraphs, lists, check lists, quotes and code).
namespace Folio.MarkdownPreview {

	public Gtk.Box render (string text, string title, int max_blocks) {
		var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
		var lines = text.split ("\n");
		int blocks = 0;
		bool in_code = false;
		bool in_front_matter = false;
		var code = new StringBuilder ();
		string code_lang = "";
		var para = new StringBuilder ();
		bool first_heading_skipped = false;

		for (int i = 0; i < lines.length && blocks < max_blocks; i++) {
			var line = lines[i].chomp ();
			var t = line.strip ();

			if (i == 0 && t == "---") { in_front_matter = true; continue; }
			if (in_front_matter) {
				if (t == "---" || t == "...") in_front_matter = false;
				continue;
			}

			if (t.has_prefix ("```") || t.has_prefix ("~~~")) {
				if (!in_code) {
					flush_para (box, para, ref blocks);
					in_code = true;
					code_lang = t.substring (3).strip ().down ();
					code.truncate ();
				} else {
					in_code = false;
					add_code (box, code.str, code_lang);
					blocks++;
				}
				continue;
			}
			if (in_code) {
				if (code.len < 600) code.append (line).append_c ('\n');
				continue;
			}

			if (t == "") {
				flush_para (box, para, ref blocks);
				continue;
			}

			// A first heading equal to the title is already in the header.
			if (!first_heading_skipped && t.has_prefix ("# ")) {
				first_heading_skipped = true;
				if (t.substring (2).strip () == title) continue;
			}

			int level = 0;
			while (level < t.length && t[level] == '#') level++;
			if (level > 0 && level <= 6 && level < t.length && t[level] == ' ') {
				flush_para (box, para, ref blocks);
				var h = new Gtk.Label (null) { xalign = 0, max_width_chars = 52, wrap = true };
				h.set_markup (inline_markup (t.substring (level + 1).strip ()));
				h.add_css_class (level <= 1 ? "title-3" : (level == 2 ? "title-4" : "heading"));
				h.margin_top = 4;
				box.append (h);
				blocks++;
				continue;
			}

			var lower = t.down ();
			if (lower.has_prefix ("- [ ] ") || lower.has_prefix ("- [x] ")
			||  lower.has_prefix ("* [ ] ") || lower.has_prefix ("* [x] ")) {
				flush_para (box, para, ref blocks);
				var done = lower[3] == 'x';
				var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
				var check = new Gtk.CheckButton () { active = done, can_target = false, can_focus = false, valign = Gtk.Align.START };
				var l = new Gtk.Label (null) { xalign = 0, max_width_chars = 52, wrap = true, hexpand = true };
				l.set_markup (inline_markup (t.substring (6)));
				if (done) l.add_css_class ("dim-label");
				row.append (check);
				row.append (l);
				box.append (row);
				blocks++;
				continue;
			}

			if (t.has_prefix ("- ") || t.has_prefix ("* ") || t.has_prefix ("+ ")) {
				flush_para (box, para, ref blocks);
				var indent = line.length - line.chug ().length;
				var l = new Gtk.Label (null) { xalign = 0, max_width_chars = 52, wrap = true };
				l.set_markup ("•  " + inline_markup (t.substring (2)));
				l.margin_start = 4 + int.min (indent, 8) * 6;
				box.append (l);
				blocks++;
				continue;
			}

			if (is_numbered (t)) {
				flush_para (box, para, ref blocks);
				var l = new Gtk.Label (null) { xalign = 0, max_width_chars = 52, wrap = true };
				l.set_markup (inline_markup (t));
				l.margin_start = 4;
				box.append (l);
				blocks++;
				continue;
			}

			if (t.has_prefix (">")) {
				flush_para (box, para, ref blocks);
				var l = new Gtk.Label (null) { xalign = 0, max_width_chars = 52, wrap = true };
				l.set_markup ("<i>" + inline_markup (t.substring (1).strip ()) + "</i>");
				l.add_css_class ("dim-label");
				l.add_css_class ("overview-quote");
				box.append (l);
				blocks++;
				continue;
			}

			if (t.has_prefix ("|") || t == "---" || t == "***" || t.has_prefix ("<")) {
				flush_para (box, para, ref blocks);
				continue;
			}

			if (para.len > 0) para.append_c (' ');
			para.append (t);
		}
		if (in_code && code.len > 0) {
			add_code (box, code.str, code_lang);
			blocks++;
		}
		flush_para (box, para, ref blocks);

		if (blocks == 0) {
			var empty = new Gtk.Label (_("Empty note")) { xalign = 0 };
			empty.add_css_class ("dim-label");
			box.append (empty);
		}
		return box;
	}

	private bool is_numbered (string t) {
		int i = 0;
		while (i < t.length && t[i].isdigit ()) i++;
		return i > 0 && i + 1 < t.length && (t[i] == '.' || t[i] == ')') && t[i + 1] == ' ';
	}

	private void flush_para (Gtk.Box box, StringBuilder para, ref int blocks) {
		if (para.len == 0) return;
		var l = new Gtk.Label (null) { xalign = 0, max_width_chars = 52, wrap = true, wrap_mode = Pango.WrapMode.WORD_CHAR };
		var text = para.str;
		if (text.length > 400) text = text.substring (0, text.index_of_nth_char (400)) + "…";
		l.set_markup (inline_markup (text));
		box.append (l);
		para.truncate ();
		blocks++;
	}

	private void add_code (Gtk.Box box, string code, string lang) {
		if (lang == "mermaid") {
			var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
			row.append (new Gtk.Image.from_icon_name ("diagram-preview-symbolic"));
			row.append (new Gtk.Label (_("Mermaid diagram")) { xalign = 0 });
			row.add_css_class ("dim-label");
			box.append (row);
			return;
		}
		var lines = code.strip ().split ("\n");
		var shown = string.joinv ("\n", lines.length > 6 ? lines[0:6] : lines);
		if (lines.length > 6) shown += "\n…";
		var l = new Gtk.Label (shown) { xalign = 0, wrap = false, max_width_chars = 44, ellipsize = Pango.EllipsizeMode.END };
		l.add_css_class ("monospace");
		l.add_css_class ("overview-code");
		box.append (l);
	}

	// Markdown inline syntax → Pango markup (bold, italic, code, strike,
	// links as their text). Falls back to plain text if the result is
	// not valid markup.
	public string inline_markup (string src) {
		var s = Markup.escape_text (src);
		try {
			s = new Regex ("\\[([^\\]]+)\\]\\([^)]*\\)").replace (s, -1, 0, "\\1");
			s = new Regex ("`([^`]+)`").replace (s, -1, 0, "<tt>\\1</tt>");
			s = new Regex ("\\*\\*(.+?)\\*\\*").replace (s, -1, 0, "<b>\\1</b>");
			s = new Regex ("__(.+?)__").replace (s, -1, 0, "<b>\\1</b>");
			s = new Regex ("~~(.+?)~~").replace (s, -1, 0, "<s>\\1</s>");
			s = new Regex ("==(.+?)==").replace (s, -1, 0, "<u>\\1</u>");
			s = new Regex ("(?<![\\w*])\\*([^*\\s][^*]*?)\\*(?![\\w*])").replace (s, -1, 0, "<i>\\1</i>");
			s = new Regex ("(?<![\\w_])_([^_\\s][^_]*?)_(?![\\w_])").replace (s, -1, 0, "<i>\\1</i>");
			Pango.AttrList attrs;
			string plain;
			unichar accel;
			Pango.parse_markup (s, -1, 0, out attrs, out plain, out accel);
			return s;
		} catch (Error e) {
			return Markup.escape_text (src);
		}
	}

	// Plain text of the start of a note, for the card excerpt.
	public string excerpt (string text, string title, int max_chars) {
		var sb = new StringBuilder ();
		bool in_code = false;
		bool in_front_matter = false;
		var lines = text.split ("\n");
		for (int i = 0; i < lines.length && sb.len < max_chars * 2; i++) {
			var t = lines[i].strip ();
			if (i == 0 && t == "---") { in_front_matter = true; continue; }
			if (in_front_matter) {
				if (t == "---" || t == "...") in_front_matter = false;
				continue;
			}
			if (t.has_prefix ("```") || t.has_prefix ("~~~")) { in_code = !in_code; continue; }
			if (in_code || t == "" || t.has_prefix ("#") || t.has_prefix ("|")
			||  t == "---" || t == "***" || t.has_prefix ("<")) continue;
			bool item = false;
			foreach (var p in new string[] { "- [ ] ", "- [x] ", "- [X] ", "* [ ] ", "* [x] ", "- ", "* ", "+ ", "> ", ">" }) {
				if (t.has_prefix (p)) {
					t = t.substring (p.length).strip ();
					item = !p.has_prefix (">");
					break;
				}
			}
			// List items are kept apart; other lines run together.
			if (sb.len > 0) sb.append (item ? " · " : " ");
			sb.append (t);
		}
		var s = sb.str;
		try {
			s = new Regex ("\\[([^\\]]+)\\]\\([^)]*\\)").replace (s, -1, 0, "\\1");
			s = new Regex ("(\\*\\*|__|~~|==|`)").replace (s, -1, 0, "");
		} catch (Error e) {}
		if (s.char_count () > max_chars) s = s.substring (0, s.index_of_nth_char (max_chars)).strip () + "…";
		return s;
	}

	public int count_words (string text) {
		int words = 0;
		bool in_word = false;
		unichar c;
		int i = 0;
		while (text.get_next_char (ref i, out c)) {
			if (c.isspace ()) in_word = false;
			else if (!in_word) { in_word = true; words++; }
		}
		return words;
	}
}

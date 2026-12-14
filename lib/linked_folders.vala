/* linked_folders.vala
 *
 * Pastas vinculadas: uma pasta qualquer do disco (ex.: o docs/ de um projeto)
 * aparece dentro de um notebook como uma subpasta, ao vivo e sem cópia.
 * Nada é gravado na pasta de origem para registrar o vínculo: o registro fica
 * em <config>/dev-notes/linked-folders.ini. A pasta é somente leitura até o
 * usuário permitir a edição (vale até o app fechar).
 */

using Gee;

public class Folio.LinkedFolder : Object {

	// Notebook that shows the folder, and the folder's name inside it.
	public string notebook { get; set; }
	public string name { get; set; }
	// Absolute path of the linked folder on disk.
	public string source { get; set; }
	// File extensions shown, without the dot ("md", "txt").
	public string[] extensions { get; set; }
	// Folder names never shown (".git", "node_modules"…).
	public string[] excludes { get; set; }

	public bool editable {
		get { return LinkedFolders.edit_allowed (source); }
	}

	public bool available {
		get { return GLib.FileUtils.test (source, FileTest.IS_DIR); }
	}

	// Is `folder` (relative to the notebook) this link or inside it?
	public bool contains (string folder) {
		return folder == name || folder.has_prefix (name + "/");
	}

	// Path on disk of `folder` (relative to the notebook, inside this link).
	public string path_for (string folder) {
		if (folder == name) return source;
		return Path.build_filename (source, folder.substring (name.length + 1));
	}

	public bool accepts_file (string file_name) {
		var dot = file_name.last_index_of_char ('.');
		if (dot <= 0) return false;
		var ext = file_name.substring (dot + 1).down ();
		foreach (var e in extensions) {
			if (e.down () == ext) return true;
		}
		return false;
	}

	public bool excludes_dir (string dir_name) {
		if (dir_name[0] == '.') return true;
		foreach (var e in excludes) {
			if (e == dir_name) return true;
		}
		return false;
	}
}

namespace Folio.LinkedFolders {

	public const string[] DEFAULT_EXTENSIONS = { "md", "txt" };
	public const string[] DEFAULT_EXCLUDES = {
		".git", "node_modules", "build", "dist", "target", ".gradle", ".idea",
		".venv", "venv", "__pycache__", "flatpak", ".flatpak-builder"
	};

	// Folders the user allowed to edit, until the app (or MCP server) exits.
	private HashSet<string>? _edit_grants = null;

	private HashSet<string> edit_grants () {
		if (_edit_grants == null) _edit_grants = new HashSet<string> ();
		return _edit_grants;
	}

	public bool edit_allowed (string source) {
		return source in edit_grants ();
	}

	public void allow_edit (string source) {
		edit_grants ().add (source);
	}

	public string registry_path () {
		return Path.build_filename (Environment.get_user_config_dir (), "dev-notes", "linked-folders.ini");
	}

	// All links, read from the registry each time (it's small, and the app and
	// the MCP server may both change it).
	public Gee.List<LinkedFolder> all () {
		var list = new ArrayList<LinkedFolder> ();
		var kf = new KeyFile ();
		try {
			kf.load_from_file (registry_path (), KeyFileFlags.NONE);
		} catch (Error e) {
			return list;
		}
		foreach (var group in kf.get_groups ()) {
			try {
				var link = new LinkedFolder () {
					notebook = kf.get_string (group, "notebook"),
					name = kf.get_string (group, "name"),
					source = kf.get_string (group, "source"),
					extensions = kf.has_key (group, "extensions") ? kf.get_string_list (group, "extensions") : DEFAULT_EXTENSIONS,
					excludes = kf.has_key (group, "exclude") ? kf.get_string_list (group, "exclude") : DEFAULT_EXCLUDES,
				};
				if (link.name == "" || link.name.contains ("/") || link.source == "") continue;
				list.add (link);
			} catch (Error e) {
				warning ("Invalid linked folder %s: %s", group, e.message);
			}
		}
		return list;
	}

	public Gee.List<LinkedFolder> for_notebook (string notebook) {
		var list = new ArrayList<LinkedFolder> ();
		foreach (var link in all ()) {
			if (link.notebook == notebook) list.add (link);
		}
		return list;
	}

	private void save (Gee.List<LinkedFolder> links) throws ProviderError {
		var kf = new KeyFile ();
		var i = 0;
		foreach (var link in links) {
			var group = @"link-$i";
			i++;
			kf.set_string (group, "notebook", link.notebook);
			kf.set_string (group, "name", link.name);
			kf.set_string (group, "source", link.source);
			kf.set_string_list (group, "extensions", link.extensions);
			kf.set_string_list (group, "exclude", link.excludes);
		}
		try {
			var file = File.new_for_path (registry_path ());
			var dir = file.get_parent ();
			if (!dir.query_exists ()) dir.make_directory_with_parents ();
			kf.save_to_file (file.get_path ());
		} catch (Error e) {
			throw new ProviderError.COULDNT_CREATE_FILE (@"Couldn't save the linked folders: $(e.message)");
		}
	}

	// A name for a new link inside `notebook` that isn't taken by a folder
	// or another link ("docs", "docs 2"…).
	public string unique_name (LocalNotebook notebook, string wanted) {
		var base_name = wanted.strip ().replace ("/", "-");
		if (base_name == "" || base_name[0] == '.') base_name = "Linked";
		var taken = new HashSet<string> ();
		foreach (var f in notebook.folders) {
			if (!f.contains ("/")) taken.add (f.casefold ());
		}
		foreach (var l in for_notebook (notebook.name)) taken.add (l.name.casefold ());
		var name = base_name;
		for (int n = 2; name.casefold () in taken || File.new_for_path (Path.build_filename (notebook.path, name)).query_exists (); n++) {
			name = @"$base_name $n";
		}
		return name;
	}

	public LinkedFolder add (LocalNotebook notebook, string source, string? name = null,
			string[]? extensions = null, string[]? excludes = null) throws ProviderError {
		var path = Provider.normalize_path (source);
		if (!GLib.FileUtils.test (path, FileTest.IS_DIR))
			throw new ProviderError.COULDNT_CREATE_FILE (@"$path is not a folder");
		// The notebook's own folder (or one inside it) is already in it. A
		// folder that holds the notebook is fine: the scan skips the notebook.
		var nb_path = Provider.normalize_path (notebook.path);
		if (nb_path == path || path.has_prefix (nb_path + "/"))
			throw new ProviderError.COULDNT_CREATE_FILE (@"$path is already part of the notebook \"$(notebook.name)\"");
		var links = all ();
		foreach (var l in links) {
			if (l.notebook == notebook.name && l.source == path)
				throw new ProviderError.ALREADY_EXISTS (@"$path is already linked in $(notebook.name) as \"$(l.name)\"");
		}
		var wanted = name ?? Path.get_basename (path);
		var link = new LinkedFolder () {
			notebook = notebook.name,
			name = unique_name (notebook, wanted),
			source = path,
			extensions = extensions != null && extensions.length > 0 ? clean_extensions (extensions) : DEFAULT_EXTENSIONS,
			excludes = excludes != null ? excludes : DEFAULT_EXCLUDES,
		};
		links.add (link);
		save (links);
		return link;
	}

	private string[] clean_extensions (string[] list) {
		string[] result = {};
		foreach (var e in list) {
			var x = e.strip ().down ();
			while (x.has_prefix (".")) x = x.substring (1);
			if (x != "" && !(x in result)) result += x;
		}
		return result;
	}

	public bool remove (string notebook, string name) throws ProviderError {
		var links = all ();
		var kept = new ArrayList<LinkedFolder> ();
		var found = false;
		foreach (var l in links) {
			if (l.notebook == notebook && l.name == name) found = true;
			else kept.add (l);
		}
		if (found) save (kept);
		return found;
	}

	// Changes the name a link shows in its notebook (its "nickname"); the
	// folder it points to is not touched.
	public LinkedFolder rename (LocalNotebook notebook, string name, string new_name) throws ProviderError {
		var wanted = new_name.strip ();
		if (wanted == "" || wanted.contains ("/") || !LocalNotebook.is_valid_folder_name (wanted))
			throw new ProviderError.COULDNT_CREATE_FILE (@"Invalid name \"$wanted\"");
		var links = all ();
		LinkedFolder? link = null;
		foreach (var l in links) {
			if (l.notebook == notebook.name && l.name == name) link = l;
		}
		if (link == null) throw new ProviderError.COULDNT_CREATE_FILE (@"\"$name\" is not a linked folder");
		if (wanted == name) return link;
		// Taken by another folder or link (a change of case alone is fine).
		if (wanted.casefold () != name.casefold () && unique_name (notebook, wanted) != wanted)
			throw new ProviderError.ALREADY_EXISTS (@"\"$wanted\" already exists in $(notebook.name)");
		link.name = wanted;
		save (links);
		return link;
	}

	// Keeps the links of a notebook that was renamed or removed.
	public void notebook_renamed (string old_name, string new_name) {
		var links = all ();
		var changed = false;
		foreach (var l in links) {
			if (l.notebook == old_name) { l.notebook = new_name; changed = true; }
		}
		try {
			if (changed) save (links);
		} catch (Error e) {
			warning ("%s", e.message);
		}
	}

	public void notebook_removed (string name) {
		var links = all ();
		var kept = new ArrayList<LinkedFolder> ();
		foreach (var l in links) {
			if (l.notebook != name) kept.add (l);
		}
		try {
			if (kept.size != links.size) save (kept);
		} catch (Error e) {
			warning ("%s", e.message);
		}
	}
}

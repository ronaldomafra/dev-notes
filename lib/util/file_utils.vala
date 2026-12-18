
namespace FileUtils {
	public void save_to (File file, string text) {
		try {
			if (file.query_exists ()) {
				// If the file already exists check to see if anything has changed, if not, bail.
				string etag_out;
				uint8[] text_data = {};
				file.load_contents (null, out text_data, out etag_out);
				if (text == (string) text_data) {
					return;
				}
			} else {
				// Let's make sure the directory exists we're trying to save to.
				// If it doesn't, create it.
				var path = file.get_parent ().get_parse_name ();
				var dir = File.new_for_path (path);
				if (!dir.query_exists ()) {
					dir.make_directory_with_parents ();
				}
			}

			// Write the text out to the file (a new file renamed over the
			// old one: a crash mid-write doesn't leave the note half written).
			file.replace_contents (text.data, null, false, FileCreateFlags.NONE, null);
		} catch (Error e) {
			// Not fatal: the text stays in the editor and is saved on the
			// next try.
			warning ("Couldn't save %s: %s", file.get_path (), e.message);
		}
	}

	// Recursively delete a directory and all of it's contents.
	public void recursive_delete (File path) {
		// Enumerate the children of the path we're deleting.
		GLib.FileEnumerator enumerator;
		try {
			enumerator = path.enumerate_children (FileAttribute.STANDARD_NAME + "," + FileAttribute.STANDARD_DISPLAY_NAME, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
		} catch (Error e) {
			error (e.message);
		}

		FileInfo file_info;

		try {
			file_info = enumerator.next_file ();
		} catch (Error e) {
			file_info = null;
		}

		// Loop through the children.
		while (file_info != null) {
			// Get a handle to the child.
			var child = enumerator.get_child (file_info);

			// If the child is a directory, descend into it.
			// Otherwise just delete it.
			if (file_info.get_file_type() == FileType.DIRECTORY) {
				recursive_delete (child);
			} else {
				try {
					child.@delete ();
				} catch (Error e) {}
			}

			try {
				file_info = enumerator.next_file ();
			} catch (Error e) {
				file_info = null;
			}
		}

		// Once we're done, delete the root.
		try {
			path.@delete ();
		} catch (Error e) {}
	}

	// Moves `src` (file or directory) to `dest`, merging into existing
	// directories and overwriting existing files.
	public void move_tree (File src, File dest) throws Error {
		var parent = dest.get_parent ();
		if (parent != null && !parent.query_exists ()) parent.make_directory_with_parents ();

		if (src.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS) != FileType.DIRECTORY) {
			src.move (dest, FileCopyFlags.OVERWRITE | FileCopyFlags.NOFOLLOW_SYMLINKS);
			return;
		}

		if (!dest.query_exists ()) {
			try {
				// Same filesystem: a plain rename.
				src.move (dest, FileCopyFlags.NOFOLLOW_SYMLINKS);
				return;
			} catch (Error e) {
				dest.make_directory_with_parents ();
			}
		}

		var enumerator = src.enumerate_children (FileAttribute.STANDARD_NAME, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
		FileInfo info;
		while ((info = enumerator.next_file ()) != null) {
			move_tree (enumerator.get_child (info), dest.get_child (info.get_name ()));
		}
		enumerator.close ();
		src.@delete ();
	}

	// Expand the ~ operator in file names/paths.
	public string expand_home_directory (string path) {
		if (path[0] == '~') {
			var user_home = GLib.Environment.get_home_dir ();

			if (path[1] != '/' || path[1] != '/') {
				return user_home + "/" + path.substring (1, -1);
			} else {
				return user_home + path.substring (1, -1);
			}
		}

		return path;
	}
}

extends RefCounted
## Guard: every script of the game compiles, also those only a lesson, a tool
## or a late screen loads (24 Dec: a name declared twice broke the hazards
## lesson, and no other test noticed). Usage: --headless -- --load-all-test


static func run(tree: SceneTree) -> void:
	var bad := _dir("res://scripts") + _dir("res://assets/scripts")
	print("LOAD ALL TEST %s" % ("PASS" if bad.is_empty() else "FAIL: %s" % ", ".join(bad)))
	tree.quit(0 if bad.is_empty() else 1)


static func _dir(path: String) -> Array:
	var bad := []
	if not DirAccess.dir_exists_absolute(path):
		return bad
	for f in DirAccess.get_files_at(path):
		if f.ends_with(".gd"):
			var s: Script = load(path.path_join(f))
			# Tool scripts of the engine's own kinds need the editor or a plain -s run.
			if s == null or s.get_instance_base_type() == &"":
				bad.append(path.path_join(f))
	for d in DirAccess.get_directories_at(path):
		bad += _dir(path.path_join(d))
	return bad

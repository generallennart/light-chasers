extends SceneTree
## Cuts the edges of every part model beforehand (PartBevel) and saves them in
## assets/models/parts_sloped/. Run it after a part model or the cut changes:
##   godot --headless --path . -s tools/bake_slopes.gd
## With "-- --check" it only says whether what is saved still fits.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var skin: GDScript = load("res://assets/scripts/hull_skin.gd")
	var bevel: GDScript = load("res://assets/scripts/part_bevel.gd")
	var art: GDScript = load("res://assets/scripts/art.gd")
	var defs: GDScript = load("res://scripts/combat/defs.gd")
	var check := "--check" in OS.get_cmdline_user_args()
	skin.sloped = false      # the models as they came
	var cut_with := FileAccess.get_md5("res://assets/scripts/part_bevel.gd") + str(skin.BEVEL) + "coarse"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(bevel.BAKED))
	var stale: Array = []
	var made := 0
	var types: Array = defs.MODULES.keys()
	types.append("thruster_s_r")
	for type: String in types:
		var path: String = art.model_path(type)
		if path == "" or path.get_file().get_basename() in bevel.WHOLE or type in art.OPEN:
			continue
		var from := FileAccess.get_md5(path) + cut_with + str(defs.MODULES.get(type.trim_suffix("_r"), {}).get("size", ""))
		var file: String = bevel.BAKED + type + ".res"
		if ResourceLoader.exists(file) and load(file).get_meta("from", "") == from:
			continue
		stale.append(type)
		if check:
			continue
		var res := Resource.new()
		res.set_meta("ms", bevel.made(type, path.get_file().get_basename(), art.meshes(type)).map(_with_coarse))
		res.set_meta("from", from)
		if ResourceSaver.save(res, file, ResourceSaver.FLAG_COMPRESS) == OK:
			made += 1
	if check:
		print("SLOPES CHECK ", "PASS" if stale.is_empty() else "FAIL: run tools/bake_slopes.gd (%s)" % ", ".join(stale))
	else:
		print("SLOPES BAKED ", made)
	quit(1 if check and not stale.is_empty() else 0)


## Coarser stages for afar, as the importer gives the uncut models: without them
## a sloped ship cost a tenth more to draw (28 Dec 2026).
func _with_coarse(m: Mesh) -> Mesh:
	if m == null or m.get_surface_count() == 0:
		return m
	var im := ImporterMesh.from_mesh(m)
	im.generate_lods(60.0, 25.0, [])
	return im.get_mesh()

extends SceneTree
## A boson cloud's field never starts outside what is drawn of it, on every
## graphics level (vision, 24 Dec: Low once left out the smaller billows). Reads
## the billows the material really draws, after the level is set in a match too.
## godot --headless --path . -s tools/edge_check.gd [-- FROM COUNT]
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Shape := preload("res://scripts/galaxy/cloud_shape.gd")
func _init() -> void:
	# Loaded only now: they lean on the game's own nodes, which exist from here on.
	var art: GDScript = load("res://scripts/galaxy/phenomena_art.gd")
	var quality: GDScript = load("res://scripts/ui/quality.gd")
	var args := OS.get_cmdline_user_args()
	var from := int(args[0]) if args.size() > 0 else 1
	var count := int(args[1]) if args.size() > 1 else 6
	var fails := 0
	var clouds := 0
	for seed in range(from, from + count):
		var g := Gen.generate(seed, {"systems": 3, "teams": 2, "system_types": ["common", "boson", "common"]}, 6)
		for s in g.systems:
			for f in s.features:
				if str(f.kind) != "boson_cloud":
					continue
				clouds += 1
				quality.level = 2
				var node: Node3D = art.feature(f, int(s.id))
				var mi: MeshInstance3D = node.find_children("CloudVolume", "MeshInstance3D", true, false)[0]
				for level in [2, 1, 0, 2]:
					quality.level = level
					if mi.has_meta("grade"):
						(mi.get_meta("grade") as Callable).call()
					var out := _outside(f, mi)
					if out > 0:
						fails += 1
						print("EDGE FAIL seed %d, level %d: %d points of the field lie outside the drawn cloud" % [seed, level, out])
				node.free()
	if clouds == 0:
		fails += 1
	print("EDGE CHECK %s: %d boson clouds on every graphics level" % ["PASS" if fails == 0 else "FAIL (%d)" % fails, clouds])
	quit(0 if fails == 0 else 1)


## Points on the field's rim that no drawn billow reaches.
func _outside(f: Dictionary, mi: MeshInstance3D) -> int:
	var m := mi.material_override as ShaderMaterial
	var n: int = m.get_shader_parameter("lobe_n")
	var lc: PackedVector3Array = m.get_shader_parameter("lc")
	var ix: PackedVector3Array = m.get_shader_parameter("ix")
	var iy: PackedVector3Array = m.get_shader_parameter("iy")
	var iz: PackedVector3Array = m.get_shader_parameter("iz")
	var out := 0
	for l in Shape.lobes(f):
		for i in 200:
			var y := 1.0 - 2.0 * (i + 0.5) / 200.0
			var a := i * 2.399963
			var p: Vector3 = l.c + (l.b as Basis) * (Vector3(cos(a) * sqrt(1.0 - y * y), y, sin(a) * sqrt(1.0 - y * y)) * Shape.SOFT * 0.999)
			var c := p / mi.scale.x
			var hit := false
			for k in n:
				var v := c - lc[k]
				if (ix[k] * v.x + iy[k] * v.y + iz[k] * v.z).length() <= Shape.SOFT:
					hit = true
					break
			out += int(not hit)
	return out

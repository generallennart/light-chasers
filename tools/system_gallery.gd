extends SceneTree
## Art gallery for system centrepieces and skies (no HUD, no match):
## builds each system type's sky, centre, worlds and features the way the
## galaxy does, and saves stills from a few distances.
## xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . --resolution 1600x900 -s tools/system_gallery.gd -- --types=blackhole,pulsar --out=/tmp/gal [--dist=2.5,0.9] [--seed=3] [--wait=1.5]
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")

var types: Array = []
var out := "/tmp/gal"
var dists: Array = [2.4, 0.9]
var seed_v := 3
var wait := 1.2
var only_centre := false
var look := ""   # feature kind to frame instead of the centre
var sroot: Node3D
var cam: Camera3D
var queue: Array = []   # [type, dist]
var t := 0.0
var cur := -1


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--types="):
			types = Array(a.trim_prefix("--types=").split(","))
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--dist="):
			dists = Array(a.trim_prefix("--dist=").split(",")).map(func(x): return float(x))
		elif a.begins_with("--seed="):
			seed_v = int(a.trim_prefix("--seed="))
		elif a.begins_with("--look="):
			look = a.trim_prefix("--look=")
		elif a == "--only-centre":
			only_centre = true
		elif a.begins_with("--wait="):
			wait = float(a.trim_prefix("--wait="))
	if types.is_empty() or types[0] == "all":
		types = ST.T.keys()
	for ty in types:
		for d in dists:
			queue.append([ty, d])


func _system(ty: String) -> Dictionary:
	var g := Gen.generate(seed_v, {"teams": 2, "systems": 5, "system_types": [ty, ty, ty, ty, ty]}, 6)
	for s in g.systems:
		if s.type == ty and s.homes.is_empty():
			return s
	for s in g.systems:
		if s.type == ty:
			return s
	return g.systems[0]


func _build(ty: String, d: float) -> void:
	if sroot:
		sroot.queue_free()
	sroot = Node3D.new()
	get_root().add_child(sroot)
	var s := _system(ty)
	var t0: Dictionary = ST.T[ty]
	WorldArt.set_mood(sroot, str(t0.get("mood", ty)), seed_v * 31 + int(s.id), Vector3.ZERO, ty)
	var cn := PhenomenaArt.centre(s)
	sroot.add_child(cn)
	for k in 2:
		var jet = cn.get_node_or_null("Jet%d" % k)
		if jet:
			var dir := Vector3(0.15, 1, 0.1).normalized() * (1.0 if k == 0 else -1.0)
			var R: float = Gen.radius_of(s) * 0.35
			jet.basis = Basis(Quaternion(Vector3.UP, dir)).scaled(Vector3(90.0, R, 90.0))
			jet.position = dir * R * 0.5
	if ty == "pulsar":
		var pb := PhenomenaArt.pulsar_beams(Gen.radius_of(s), TAU * 5.0 / 40.0)
		pb.rotation.y = 0.6
		sroot.add_child(pb)
	for p in ([] if only_centre else s.planets):
		var to_star: Vector3 = -(p[0] as Vector3).normalized() if (p[0] as Vector3).length() > 1.0 else Vector3.UP
		var pl := WorldArt.planet(p[1], p[2], to_star, ST.PLANETS[p[3]].art)
		pl.position = p[0]
		sroot.add_child(pl)
	for f in ([] if only_centre else s.features):
		if f.kind in ["rings", "gas_flash"]:
			continue
		sroot.add_child(PhenomenaArt.feature(f, s.id))
	var reach: float = maxf(Gen.star_reach(s), 600.0)
	cam = Camera3D.new()
	cam.far = 400000.0
	cam.near = 1.0
	cam.fov = 70.0
	sroot.add_child(cam)
	var target := Vector3.ZERO
	if look != "":
		for f in s.features:
			if f.kind == look:
				target = Gen.feature_pos(f, 0.0)
				reach = float(f.get("radius", 500.0))
				break
	var eye := target + Vector3(0.62, 0.22, 0.75).normalized() * reach * absf(d)
	cam.position = eye
	cam.look_at(target, Vector3.UP)
	if d < 0.0:
		cam.rotate_y(PI * 0.8)   # sky view: look out, away from the centre
	cam.make_current()
	print("[gallery] %s dist %.1f reach %.0f star %s" % [ty, d, reach, Gen.star_of(s)])


func _process(delta: float) -> bool:
	t += delta
	if cur < 0 or t >= wait:
		if cur >= 0:
			var q: Array = queue[cur]
			get_root().get_texture().get_image().save_png("%s-%s-%s.png" % [out, q[0], str(q[1])])
		cur += 1
		t = 0.0
		if cur >= queue.size():
			return true
		_build(queue[cur][0], queue[cur][1])
	return false

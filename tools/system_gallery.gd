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
var no_labels := false
var orbit := 0.0   # > 0: one type, camera circles for this many seconds (use with --write-movie)
var orbit_t := 0.0
var orbit_r := 0.0
var orbit_h := 0.0
var orbit_target := Vector3.ZERO
var jet_clock := 30.0
var comp_clock := 1200.0   # how far into its fall a doomed companion is
var jet_cn: Node3D
var jet_s: Dictionary
var eye_dir := Vector3(0.62, 0.22, 0.75).normalized()
var lineup: Array = []     # --lineup=dust,nebula_ion,...: clouds side by side above the plane (R 12 km)
var lineup_seed := 0      # --lineup-seed=N: other cloud shapes (moves the lineup N km)
var lineup_focus := -1     # --lineup-focus=i: frame that one cloud (dist in its radii)
var bench := 0   # --bench=N: print the mean frame time of N frames per view (vsync off)
var rims := false   # --rims: lineup clouds show their effect boundary
var _bt := 0
var _bn := 0
var _bsum := 0.0
var with_belt := false   # --belt: draw a test system belt (PhenomenaArt.belt)
var look := ""   # feature kind to frame instead of the centre
var curve := ""  # --curve=hyperbolic|spherical: Tangled-space hollow look (rho 0.75)
var sroot: Node3D
var cam: Camera3D
var queue: Array = []   # [type, dist]
var t := 0.0
var cur := -1
var worm_p := -1.0   # --worm-fx=P: wormhole transit pass at progress P over the view


func _init() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--types="):
			types = Array(a.trim_prefix("--types=").split(","))
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--dist="):
			dists = Array(a.trim_prefix("--dist=").split(",")).map(func(x): return float(x))
		elif a.begins_with("--seed="):
			seed_v = int(a.trim_prefix("--seed="))
		elif a.begins_with("--curve="):
			curve = a.substr(8)
		elif a.begins_with("--look="):
			look = a.trim_prefix("--look=")
		elif a.begins_with("--orbit="):
			orbit = float(a.trim_prefix("--orbit="))
		elif a.begins_with("--eye="):
			var e := a.trim_prefix("--eye=").split(",")
			eye_dir = Vector3(float(e[0]), float(e[1]), float(e[2])).normalized()
		elif a.begins_with("--worm-fx="):
			worm_p = float(a.trim_prefix("--worm-fx="))
		elif a.begins_with("--lineup="):
			lineup = Array(a.trim_prefix("--lineup=").split(","))
		elif a.begins_with("--lineup-seed="):
			lineup_seed = int(a.trim_prefix("--lineup-seed="))
		elif a.begins_with("--lineup-focus="):
			lineup_focus = int(a.trim_prefix("--lineup-focus="))
		elif a.begins_with("--bench="):
			bench = int(a.trim_prefix("--bench="))
		elif a == "--medium":
			Quality.level = Quality.MEDIUM
		elif a == "--low":
			Quality.level = Quality.LOW
		elif a == "--shells":
			PhenomenaArt.force_shells = true
		elif a == "--rims":
			rims = true
		elif a == "--belt":
			with_belt = true
		elif a == "--no-labels":
			no_labels = true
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
	if ty == "anomaly":
		_anomaly(d)
		return
	var s := _system(ty)
	var t0: Dictionary = ST.T[ty]
	WorldArt.set_mood(sroot, str(t0.get("mood", ty)), seed_v * 31 + int(s.id), Vector3.ZERO, ty)
	var cn := PhenomenaArt.centre(s)
	sroot.add_child(cn)
	if cn.get_node_or_null("Jet0"):
		PhenomenaArt.set_jets(cn, s, jet_clock, Gen.radius_of(s))
		jet_cn = cn
		jet_s = s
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
		if f.kind == "rings" and int(f.get("planet", -1)) >= 0:
			var pp: Array = s.planets[int(f.planet)]
			var ts: Vector3 = -(pp[0] as Vector3).normalized()
			var band := PhenomenaArt.planet_rings(f, float(pp[1]), ts, int(pp[2]))
			band.position = pp[0]
			sroot.add_child(band)
			continue
		if f.kind in ["rings", "gas_flash"]:
			continue
		var fn := PhenomenaArt.feature(f, s.id)
		sroot.add_child(fn)
		if f.kind == "companion":
			fn.position = Gen.feature_pos(f, comp_clock)
			PhenomenaArt.update_companion(fn, f, fn.position, comp_clock, float(Gen.star_of(s).heat), cn)
	# Meteor fields, lobed like the galaxy draws them (Galaxy.storm_shape).
	for f in ([] if only_centre else s.get("storms", [])):
		var mf := WorldArt.meteor_field(float(f.radius), hash([s.id, int(f.radius)]), 320, CloudShape.lobes(StormShape.shape(f)))
		mf.position = f.pos
		sroot.add_child(mf)
	if with_belt:
		var br := Gen.radius_of(s)
		var bf := {"inner": br * 0.42, "radius": br * 0.6}
		for f0 in s.features:
			if f0.kind == "belt":
				bf = f0   # the system's real belt (arcs + shards on a shattered one)
		var bn := PhenomenaArt.belt(bf, int(s.id) + 7)
		sroot.add_child(bn)
	var reach: float = maxf(Gen.star_reach(s), 600.0)
	if look == "belt":
		reach = Gen.radius_of(s)
	var lineup_at := Vector3(0, 90000, lineup_seed * 1000.0)
	for i in lineup.size():
		var lf := {"kind": str(lineup[i]), "pos": lineup_at + Vector3((i - (lineup.size() - 1) * 0.5) * 12000.0 * 3.0, 0, 0), "radius": 12000.0}
		var ln := PhenomenaArt.feature(lf, 1000 + i * 17)
		sroot.add_child(ln)
		if rims and CloudShape.is_cloud(lf):
			var rn := PhenomenaArt.debug_effect_rims(lf)
			rn.position = lf.pos
			sroot.add_child(rn)
	cam = Camera3D.new()
	cam.far = 400000.0
	cam.near = 1.0
	cam.fov = 70.0
	sroot.add_child(cam)
	var target := Vector3.ZERO
	if look == "pair":
		# Frame the centre and its companion star together.
		for f in s.features:
			if f.kind == "companion":
				var cp := Gen.feature_pos(f, comp_clock)
				target = cp * 0.4
				reach = cp.length()
	elif look == "plate":
		for f in s.features:
			if f.kind == "dyson_plates":
				target = f.plates[0].pos
				reach = float(f.plates[0].size)
	elif look == "storm" and not s.get("storms", []).is_empty():
		target = s.storms[0].pos
		reach = float(s.storms[0].radius)
	elif look != "":
		for f in s.features:
			if f.kind == look:
				target = Gen.feature_pos(f, 0.0)
				reach = float(f.get("radius", 500.0))
				break
	if not lineup.is_empty():
		reach = 12000.0
		target = lineup_at
		if lineup_focus >= 0:
			target = lineup_at + Vector3((lineup_focus - (lineup.size() - 1) * 0.5) * 36000.0, 0, 0)
	var eye := target + eye_dir * reach * absf(d)
	cam.position = eye
	cam.look_at(target, Vector3.UP)
	orbit_target = target
	if worm_p >= 0.0:
		var fx := WormTransitFx.play(sroot, 4.0)
		fx.hold = worm_p
	orbit_r = Vector2(eye.x - target.x, eye.z - target.z).length()
	orbit_h = eye.y - target.y
	if d < 0.0:
		# Sky view: look at the painted nebula's heart.
		for e in sroot.get_children():
			if e is WorldEnvironment:
				var nd: Vector3 = (e.environment.sky.sky_material as ShaderMaterial).get_shader_parameter("neb_dir")
				cam.look_at(cam.position + nd, Vector3.UP)
	cam.make_current()
	if no_labels:
		for l in sroot.find_children("*", "Label3D", true, false):
			l.visible = false
	print("[gallery] %s dist %.1f reach %.0f star %s" % [ty, d, reach, Gen.star_of(s)])


var sim_t := 600.0   # the loops' clock: movie time, not wall time (--write-movie runs slower than real time)
func _process(delta: float) -> bool:
	sim_t += delta
	if not StarActivity.clock_fn.is_valid():
		StarActivity.clock_fn = func() -> float: return sim_t
	if curve != "":
		PhenomenaArt.tangle_lens(root, curve, 0.75)
	if jet_cn and is_instance_valid(jet_cn):
		jet_clock += delta
		PhenomenaArt.set_jets(jet_cn, jet_s, jet_clock, Gen.radius_of(jet_s))
	if orbit > 0.0:
		if cur < 0:
			cur = 0
			_build(queue[0][0], queue[0][1])
		orbit_t += delta
		var a := 0.88 + orbit_t * 0.35 / maxf(orbit, 1.0) * TAU * 0.25
		var r := orbit_r * (1.0 - 0.25 * orbit_t / orbit)
		cam.position = orbit_target + Vector3(sin(a) * r, orbit_h * (1.0 - 0.4 * orbit_t / orbit), cos(a) * r)
		cam.look_at(orbit_target, Vector3.UP)
		return orbit_t >= orbit
	t += delta
	if bench > 0 and cur >= 0 and t >= wait * 0.5 and _bn < bench:
		var now := Time.get_ticks_usec()
		if _bt > 0:
			_bsum += float(now - _bt) / 1000.0
			_bn += 1
		_bt = now
		if _bn >= bench:
			print("BENCH %s %s: %.2f ms/frame over %d frames" % [queue[cur][0], str(queue[cur][1]), _bsum / _bn, _bn])
		t = minf(t, wait * 0.9)
		return false
	if cur < 0 or t >= wait:
		_bt = 0
		_bn = 0
		_bsum = 0.0
		if cur >= 0:
			var q: Array = queue[cur]
			get_root().get_texture().get_image().save_png("%s-%s-%s.png" % [out, q[0], str(q[1])])
		cur += 1
		t = 0.0
		if cur >= queue.size():
			return true
		_build(queue[cur][0], queue[cur][1])
	return false


## Preview of the anomaly's pieces: inside one pocket, a portal and the
## beacon in view (d scales the camera's distance from the portal).
func _anomaly(d: float) -> void:
	WorldArt.set_mood(sroot, "nebula", 11, Vector3.ZERO, "tangle")
	PhenomenaArt.anomaly_fog(sroot, Color(0.3, 0.42, 0.38))
	var R := 3000.0
	sroot.add_child(PhenomenaArt.anomaly_pocket(R, 5, Color(0.3, 0.42, 0.38)))
	var portal := PhenomenaArt.anomaly_portal(260.0, 3)
	portal.position = Vector3(900, 150, -1800)
	sroot.add_child(portal)
	var bea := PhenomenaArt.anomaly_beacon()
	bea.position = Vector3(-1400, 300, -2000)
	sroot.add_child(bea)
	cam = Camera3D.new()
	cam.far = 400000.0
	cam.fov = 70.0
	sroot.add_child(cam)
	cam.position = Vector3(300, 100, 1200 * absf(d))
	cam.look_at(Vector3(0, 0, -1600), Vector3.UP)
	cam.make_current()

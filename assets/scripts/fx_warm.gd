class_name FxWarm
extends Node3D
## Shader warm-up for the loading screen (v0.15 plan: "one loading screen
## that also warms shaders"). GL Compatibility has no pipeline cache, so a
## shader compiles the first time something using it is DRAWN, which shows
## as a hitch the first time each effect appears in a match. This node draws
## one of everything art makes at runtime, small and close in front of the
## camera that renders the match, a few pieces a frame, then frees itself. The
## loading screen covers the view meanwhile, so nobody sees it.
##
## Use: var w := ArtFx.warm(world_root, camera); await w.done
## `frames`: how many frames the short-lived effects stay on screen (4 covers
## late-spawned particle meshes).

signal done

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const SHADER_DIRS := ["res://assets/shaders", "res://scripts", "res://assets/scripts"]
var cam: Camera3D
var frames := 4
var _slots := 0


static func run(parent: Node, camera: Camera3D = null, keep_frames := 6) -> FxWarm:
	var w := FxWarm.new()
	w.name = "FxWarm"
	w.cam = camera
	w.frames = keep_frames
	parent.add_child(w)
	return w


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		_finish.call_deferred()
		return
	if cam == null:
		var mv := PhenomenaArt.main_view(self)
		cam = mv.cam if not mv.is_empty() else get_viewport().get_camera_3d()
	if cam:
		# 6 m in front of the lens, facing it: inside every view's near/far.
		global_transform = Transform3D(cam.global_basis, cam.global_position - cam.global_basis.z * 6.0)
	_brief_left = maxi(frames, 4)
	_build()
	for n in get_children():
		if n is Node3D and n.visible and not n in _brief:
			n.visible = false
			_todo.append(n)
	for n in _todo:
		_whole += 2 * _weight(n)
	_whole += _in_fog.size() * SLOW


## The next free spot in a small grid across the view (local space).
func _slot() -> Vector3:
	var i := _slots
	_slots += 1
	return Vector3(float(i % 9) - 4.0, float((i / 9) % 7) - 3.0, -float(i / 63) * 0.3) * 0.45


func _build() -> void:
	# 1. Every .gdshader in the project on a small quad (spatial ones; sky and
	#    canvas shaders compile with the sky bake and the HUD).
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.4)
	for path in _shader_paths():
		var sh := load(path) as Shader
		if sh == null or sh.get_mode() != Shader.MODE_SPATIAL:
			continue
		var m := ShaderMaterial.new()
		m.shader = sh
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = m
		mi.position = _slot()
		mi.extra_cull_margin = 16384.0
		add_child(mi)
	_slow = get_children()
	var before := get_child_count()
	# 2. The effects themselves: they build their own materials (Standard
	#    variants: additive, alpha, unshaded, billboards, particle meshes).
	var at := func() -> Vector3: return to_global(_slot())
	var red := Color("ff5a3c")
	for w in ["laser", "cannon", "missile", "laser_l", "cannon_l"]:
		ArtFx.hull_hit(self, at.call(), -global_basis.z, w, 120.0, red, 0.2, true)
	ArtFx.impact_flash(self, at.call(), red, 0.3, 0.3, 1.0)
	ArtFx.explosion(self, at.call(), 0.3)
	ArtFx.flip(self, at.call(), 0.3, 0.5)
	ArtFx.fireball(self, at.call(), 0.3, 0.5)
	ArtFx.sparks(self, at.call(), 4, 0.5, 0.5)
	ArtFx.chunks(self, at.call(), 3, 0.5, 0.2, 0.5, ArtFx._shards())
	ArtFx.shot_pop(self, at.call(), 0.2)
	ArtFx.energy_wave(self, at.call(), global_basis.z, 0.4, 0.5)
	ArtFx.shockwave(self, at.call(), 0.4, 0.5, global_basis.z)
	ArtFx.muzzle(self, at.call(), -global_basis.z, 0.2)
	ArtFx.beam_in(self, at.call(), 0.4, 0.5)
	ArtFx.blast_wave(self, at.call(), 0.4, 0.5, 0.0, 0.0)
	ArtFx.light_pulse(self, at.call(), 3.0, 1.0, 0.5)
	for w in ["laser", "cannon", "missile", "rocket", "ion", "beam", "pd"]:
		var proj := Node3D.new()
		proj.position = _slot()
		add_child(proj)
		ArtFx.weapon_fired(self, proj, w, proj.global_position, -global_basis.z, 0.3)
	_brief = get_children().slice(before)
	for maker in [ArtFx.room_fire, ArtFx.room_smoke, ArtFx.air_streaks]:
		var n: Node3D = maker.call(0.4)
		n.position = _slot()
		add_child(n)
	var tb := ArtFx.tractor_beam(0.1)
	add_child(tb)
	ArtFx.tractor_set(tb, at.call(), at.call())
	var pl := ArtFx.plume(0, 0.5)
	pl.position = _slot()
	pl.scale = Vector3.ONE * 0.3
	add_child(pl)
	# 3. Projectile looks for every weapon, all three relation colours.
	for t in Defs.WEAPONS:
		for col in [Color("fffbe8"), Clarity.glow(0), Clarity.hull(1)]:
			var shot: Node3D = ShotLook.make(str(t), col, 1.0)
			if shot:
				shot.position = _slot()
				shot.scale = Vector3.ONE * 0.05
				add_child(shot)
	# 4. Hull damage overlay steps (one cached material per quantised step).
	var probe := MeshInstance3D.new()
	probe.mesh = quad
	probe.position = _slot()
	add_child(probe)
	var hd := HullDamage.of(self)
	if hd:
		for k in 15:
			var c := MeshInstance3D.new()
			c.mesh = quad
			c.position = _slot()
			c.material_override = StandardMaterial3D.new()
			c.material_overlay = hd.material(0.12 + 0.05 * k, 0.0 if k % 2 == 0 else 1.0)
			add_child(c)
	var torn := HoleEdge.sample()
	torn.position = _slot()
	add_child(torn)
	# 5. Crew avatar (outline next_pass, visor glass) and a few part models.
	var av: Dictionary = Art.avatar(0)
	if av.has("root"):
		var r: Node3D = av.root
		r.position = _slot()
		r.scale = Vector3.ONE * 0.2
		add_child(r)
	# Every part type in both team paints (perf: the largest share of hitches).
	for team in [0, 1]:
		var body := Art.body_material(Clarity.hull(team))
		for t in Defs.MODULES:
			var part: Dictionary = Art.make_part(str(t), team, body)
			if part.has("root"):
				var pr: Node3D = part.root
				pr.position = _slot()
				pr.scale = Vector3.ONE * 0.12
				add_child(pr)
	# 6. Shaders made in code (not .gdshader files, so step 1 misses them):
	#    nebula fog shells (first nebula you fly into), shield hit ripple
	#    (first shield hit), a giant's zone seen from inside. Perf: each was a multi-second first draw on the
	#    software renderer.
	var inline: Array = [NebulaFog.shell_shader(), ZoneEdge.inside_shader()]
	var cfx: Script = load("res://scripts/clarity/clarity_fx.gd")
	if cfx and cfx.get_script_constant_map().has("RIPPLE_SHADER"):
		var rs: Shader = cfx.get("_ripple_shader")
		if rs == null:
			rs = Shader.new()
			rs.code = cfx.get_script_constant_map()["RIPPLE_SHADER"]
			cfx.set("_ripple_shader", rs)   # the same Shader object the game then uses
		inline.append(rs)
	inline.append_array(preload("res://scripts/clarity/wind_line.gd").all_shaders())   # a Halberd's first wind-up
	inline.append_array(preload("res://assets/scripts/hulk_look.gd").fogged())   # the light at a derelict's open doors
	for sh in inline:
		var im := ShaderMaterial.new()
		im.shader = sh
		var imi := MeshInstance3D.new()
		imi.mesh = quad
		imi.material_override = im
		imi.position = _slot()
		imi.extra_cull_margin = 16384.0
		add_child(imi)
	# The light round a probe launcher or mine rack (paint made in code).
	var halo := Art._part_light(0, 1.0, Vector3.ZERO)
	halo.position = _slot()
	add_child(halo)
	_systems()
	# A wreck: scorched parts, charred stubs, torn plates. The first one in sight was a
	# second still.
	var ec = get_parent().get("economy")
	var view = ec.get("view") if ec else null
	if view != null and view.is_inside_tree():
		view.wreck_added(-1, Vector3.ZERO, 6.0, range(24).map(func(k): return Vector3i(k % 5, k / 5, 0)), Basis.IDENTITY)
		var wreck: Node3D = view._wreck_nodes.get(-1)
		if wreck != null:
			view._wreck_nodes.erase(-1)
			wreck.get_parent().remove_child(wreck)
			add_child(wreck)
			_in_fog.append(wreck)
			wreck.transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.02), _slot())
	# One whole ship per team: hull skin, paint, ink outline, plumes, damage.
	for team in [0, 1]:
		var sh := CombatShip.new()
		sh.setup({"id": -100 - team, "team": team, "design": "Ranger", "pos": Vector3.ZERO})
		add_child(sh)
		_in_fog.append(sh)
		sh.position = _slot()
		sh.scale = Vector3.ONE * 0.02
		sh.set_process(false)
		sh.set_physics_process(false)
		sh.set_view_team(0)


## 7. One piece of every look that stands in a system you are not in: the first jump
## there stood still while the driver built them (2.3 s for one picture on the cloud
## machine). A plain quad with the shader is not enough: a field of stones, other
## vertices, other switches of a material are each built anew.
func _systems() -> void:
	var g = get_parent().get("galaxy")
	if g == null or g.get("_roots") == null:
		return
	var had := {}
	for root: Node in g._roots + g._rock_roots:
		for n: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
			var look := _look(n)
			if look == "" or had.has(look):
				continue
			had[look] = true
			var c := n.duplicate(0) as GeometryInstance3D
			for ch in c.get_children():
				ch.free()
			c.visible = true
			c.layers = 1
			c.visibility_range_begin = 0.0
			c.visibility_range_end = 0.0
			c.extra_cull_margin = 16384.0
			add_child(c)
			_in_fog.append(c)
			c.transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.3 / maxf(n.get_aabb().get_longest_axis_size(), 0.001)), _slot())


## What makes the driver build a shader again: two pieces with the same answer share one.
static func _look(n: GeometryInstance3D) -> String:
	var out := [n.get_class(), _paint(n.material_override), _paint(n.material_overlay)]
	var mesh: Mesh = null
	if n is MeshInstance3D:
		mesh = n.mesh
	elif n is MultiMeshInstance3D and n.multimesh != null and n.multimesh.instance_count > 0:
		mesh = n.multimesh.mesh
		out.append([n.multimesh.use_colors, n.multimesh.use_custom_data])
	elif n is Label3D:
		return str(out + [n.font_size, n.outline_size, n.billboard, n.no_depth_test, n.fixed_size, n.shaded, n.double_sided, n.alpha_cut])
	if mesh == null:
		return ""
	for k in mesh.get_surface_count():
		out.append(mesh.surface_get_format(k) if mesh is ArrayMesh else mesh.get_class())
		var own: Material = n.get_surface_override_material(k) if n is MeshInstance3D else null
		out.append(_paint(own if own != null else mesh.surface_get_material(k)))
	return str(out)


static func _paint(m: Material) -> String:
	if m == null:
		return ""
	var out := [m.get_class()]
	if m is ShaderMaterial:
		out.append(m.shader.get_instance_id() if m.shader else 0)
	else:
		for q in m.get_property_list():
			if q.usage & PROPERTY_USAGE_STORAGE and q.type in [TYPE_BOOL, TYPE_INT] and q.name != "render_priority":
				out.append(int(m.get(q.name)))
			elif q.type == TYPE_OBJECT and q.name.ends_with("texture"):
				out.append(m.get(q.name) != null)
	return str(out) + _paint(m.next_pass)


func _process(_d: float) -> void:
	if cam and is_instance_valid(cam):
		global_transform = Transform3D(cam.global_basis, cam.global_position - cam.global_basis.z * 6.0)
	# What a picture costs here without anything new in it: only the time above that
	# tells how long the pieces took to build.
	var now := Time.get_ticks_msec()
	var took := now - _last
	if _last > 0:
		_usual = mini(_usual, took)
	_last = now
	# The short-lived effects first, all of them, before they burn out.
	if _brief_left > 0:
		_brief_left -= 1
		return
	# The rest in small lots, a few in every picture: in one lot the first start on a
	# computer stood in a single picture for a minute, with a bar that did not move.
	var built := took - _usual
	_lot = clampi(_lot * 2 if built < maxi(250, _usual / 2) else _lot / 2 if built > maxi(1000, _usual) else _lot, 1, 64)
	for n in _shown:
		if is_instance_valid(n):
			n.visible = false
	_shown.clear()
	if _next >= _todo.size() and not _next_way():
		_finish()
		return
	while _next < _todo.size() and _shown.size() < _lot:
		if is_instance_valid(_todo[_next]):
			_todo[_next].visible = true
			_shown.append(_todo[_next])
			_drawn += SLOW if _way == 2 else _weight(_todo[_next])
		_next += 1


## Three ways the same things are drawn: plain; with an omni light near (fireballs and
## light pulses add them in play); and in the fog of a cloud, where every shader is
## built anew. That one only for what stands in a system and for a ship, the rest would
## make the first loading twice as long.
func _next_way() -> bool:
	_way += 1
	_next = 0
	_lot = 1   # the fog's first pieces are the dearest of all
	if _way == 1:
		var o := OmniLight3D.new()
		o.name = "WarmOmni"
		o.omni_range = 8.0
		o.light_energy = 0.5
		o.position = Vector3(0, 0, 1.0)
		add_child(o)
	elif _way == 2:
		$WarmOmni.visible = false
		_todo = _in_fog.filter(func(n): return is_instance_valid(n))
		_fog(true)
	return _way < 3 and not _todo.is_empty()


## A picture is coming that may stand for many seconds: the first ones, and the fog's
## first pieces. The loading screen says so before it.
func slow_step() -> bool:
	return _brief_left > 0 or (_way == 1 and _next >= _todo.size()) or (_way == 2 and _next < 16)


## How much is done, 0 to 1 (the loading screen's bar).
func progress() -> float:
	return clampf(float(_drawn) / _whole, 0.0, 1.0)


## A piece with a shader of its own takes about ten times as long as a ship's part: the
## bar counts it so, else it creeps and then leaps.
const SLOW := 10
var _slow := []

func _weight(n: Node) -> int:
	return SLOW if n in _slow else 1


var _way := 0
var _brief := []        # what burns out by itself: shown at once, all together
var _brief_left := 4
var _todo := []
var _next := 0
var _lot := 4           # how many in one picture: as many as go into a quarter to one second
var _last := 0
var _usual := 1 << 30
var _shown := []
var _drawn := 0
var _whole := 1
var _in_fog := []


## The camera's own copy of the world's look, with a cloud's fog in it.
func _fog(on: bool) -> void:
	if cam == null or not is_instance_valid(cam):
		return
	if not on:
		if cam.has_meta("warm_fog"):
			cam.environment = null
			cam.remove_meta("warm_fog")
		return
	var world := cam.get_world_3d().environment
	if world == null or cam.environment != null:
		return
	var e := world.duplicate() as Environment
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_density = 0.5
	cam.environment = e
	cam.set_meta("warm_fog", true)


func _finish() -> void:
	set_process(false)
	_fog(false)
	done.emit()
	queue_free()


static func _shader_paths() -> Array:
	var out := []
	for d in SHADER_DIRS:
		_scan(d, out)
	return out


static func _scan(dir: String, out: Array) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for f in da.get_files():
		# Exported builds list "x.gdshader.remap"/".import" side files too.
		var name := f.trim_suffix(".remap")
		if name.ends_with(".gdshader") and not out.has(dir + "/" + name):
			out.append(dir + "/" + name)
	for sub in da.get_directories():
		_scan(dir + "/" + sub, out)

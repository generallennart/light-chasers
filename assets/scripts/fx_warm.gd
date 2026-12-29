class_name FxWarm
extends Node3D
## Shader warm-up for the loading screen (v0.15 plan: "one loading screen
## that also warms shaders"). GL Compatibility has no pipeline cache, so a
## shader compiles the first time something using it is DRAWN, which shows
## as a hitch the first time each effect appears in a match. This node draws
## one of everything art makes at runtime, small and close in front of the
## camera that renders the match, for a few frames, then frees itself. The
## loading screen covers the view meanwhile, so nobody sees it.
##
## Use: var w := ArtFx.warm(world_root, camera); await w.done
## `frames`: how many frames to keep it all on screen (2 is enough to compile;
## 4 covers late-spawned particle meshes).

signal done

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const SHADER_DIRS := ["res://assets/shaders", "res://scripts", "res://assets/scripts"]
var cam: Camera3D
var frames := 4
var _left := 0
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
	_left = frames
	_build()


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
	# One whole ship per team: hull skin, paint, ink outline, plumes, damage.
	for team in [0, 1]:
		var sh := CombatShip.new()
		sh.setup({"id": -100 - team, "team": team, "design": "Ranger", "pos": Vector3.ZERO})
		add_child(sh)
		sh.position = _slot()
		sh.scale = Vector3.ONE * 0.02
		sh.set_process(false)
		sh.set_physics_process(false)
		sh.set_view_team(0)


func _process(_d: float) -> void:
	if cam and is_instance_valid(cam):
		global_transform = Transform3D(cam.global_basis, cam.global_position - cam.global_basis.z * 6.0)
	# Second half: an omni light near everything, so lit variants compile too
	# (fireballs and light pulses add omni lights in play).
	if _left == frames / 2 and get_node_or_null("WarmOmni") == null:
		var o := OmniLight3D.new()
		o.name = "WarmOmni"
		o.omni_range = 8.0
		o.light_energy = 0.5
		o.position = Vector3(0, 0, 1.0)
		add_child(o)
	_left -= 1
	if _left <= 0:
		_finish()


func _finish() -> void:
	set_process(false)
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

class_name ArtFx
## Spectacle: explosions sized to the stakes, ship deaths, muzzle flashes,
## hull sparks, rocket exhaust and thruster plumes.
##
## Clarity rules (clarity thread, 2026-12-07): warm white to orange only, HDR
## peak about 3, impact flashes at most about 0.4 s, smoke may cover a living
## ship for at most about 1 s, heavy extras only while Clarity.damage_fx (F3)
## is on. Ship deaths may be as big as they like: a Behemoth dying must look
## as massive as what it means for the match.

const FIREBALL := preload("res://assets/shaders/fireball.gdshader")
const SHOCKWAVE := preload("res://assets/shaders/shockwave.gdshader")
const PLUME := preload("res://assets/shaders/plume.gdshader")

## Budgets for laptop GPUs (G's floor: runs LoL on low). Past these, smoke
## and small puffs are skipped first; big blasts always show.
const FLIP := preload("res://assets/shaders/flipbook.gdshader")
const EXPLOSION_SHEET := preload("res://assets/textures/fx/explosion_8x8.png")
## Visual quality: 0 low (old laptops), 1 medium (default), 2 high. Scales
## puff counts and the smoke budget.
static var quality := 1
static var _flip_quad: QuadMesh
const MAX_FIREBALLS := 140
## Effect sizes were tuned on 3 m cells; everything sized in metres by the
## arena (blasts, muzzles, hull sparks) follows the grid unit.
const U := Unit.CELL / 3.0
const MAX_LIGHTS := 4
static var _live_fireballs := 0
static var _live_lights := 0
static var _sphere: SphereMesh
static var _spark_mesh: BoxMesh
static var _spark_mat: StandardMaterial3D
static var _char_mats: Dictionary = {}


## Loading-screen shader warm-up: draws one of every runtime material in
## front of `camera` for a few frames (see FxWarm). await the returned
## node's `done` signal.
static func warm(parent: Node, camera: Camera3D = null, keep_frames := 6) -> Node:
	return FxWarm.run(parent, camera, keep_frames)


static func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


static func _ball() -> SphereMesh:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 1.0
		_sphere.height = 2.0
		_sphere.radial_segments = 18
		_sphere.rings = 9
	return _sphere


## One fireball (or smoke puff) that grows to `radius` metres and dies after
## `life` seconds. heat 1 = fire, 0 = smoke.
static func fireball(parent: Node, pos: Vector3, radius: float, life: float, heat := 1.0, delay := 0.0, drift := Vector3.ZERO, opacity := 1.0) -> void:
	if _live_fireballs >= MAX_FIREBALLS and (heat < 1.0 or radius < 6.0):
		return
	if _live_fireballs >= MAX_FIREBALLS * 2:
		return
	_live_fireballs += 1
	var m := MeshInstance3D.new()
	m.tree_exited.connect(func(): _live_fireballs -= 1)
	m.mesh = _ball()
	var mat := ShaderMaterial.new()
	mat.shader = FIREBALL
	mat.set_shader_parameter("seed", randf() * 100.0)
	mat.set_shader_parameter("heat", heat)
	mat.set_shader_parameter("age", 0.0)
	mat.set_shader_parameter("opacity", opacity)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = pos
	m.scale = Vector3.ONE * radius * 0.25
	m.rotation = Vector3(randf() * TAU, randf() * TAU, 0)
	m.visible = delay <= 0.0
	parent.add_child(m)
	var tw := parent.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_callback(func(): m.visible = true)
	tw.tween_property(m, "scale", Vector3.ONE * radius, life * 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(a: float): mat.set_shader_parameter("age", a), 0.0, 1.0, life)
	tw.parallel().tween_property(m, "position", pos + drift * life, life)
	tw.tween_callback(m.queue_free)


## A short, warm light pulse (lights up nearby hulls; big blasts only).
static func light_pulse(parent: Node, pos: Vector3, range_m: float, energy: float, life: float, delay := 0.0, rise := 0.05) -> void:
	if _live_lights >= MAX_LIGHTS:
		return
	_live_lights += 1
	var l := OmniLight3D.new()
	l.tree_exited.connect(func(): _live_lights -= 1)
	l.light_color = Color(1.0, 0.72, 0.42)
	l.omni_range = range_m
	l.light_energy = 0.0
	l.position = pos
	l.shadow_enabled = false
	parent.add_child(l)
	var tw := parent.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(l, "light_energy", energy, rise)
	tw.tween_property(l, "light_energy", 0.0, life).set_ease(Tween.EASE_OUT)
	tw.tween_callback(l.queue_free)


## Flat expanding ring (shockwave), facing `normal`.
static func shockwave(parent: Node, pos: Vector3, radius: float, life: float, normal := Vector3.UP, delay := 0.0, strength := 1.5) -> void:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	m.mesh = q
	var mat := ShaderMaterial.new()
	mat.shader = SHOCKWAVE
	mat.set_shader_parameter("strength", strength)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	m.position = pos
	var n := normal.normalized()
	var up := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	m.basis = Basis.looking_at(n, up)   # quad faces +Z; turn it to the normal
	m.scale = Vector3.ONE * radius * 0.05
	m.visible = delay <= 0.0
	var tw := parent.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_callback(func(): m.visible = true)
	tw.tween_property(m, "scale", Vector3.ONE * radius, life).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(a: float): mat.set_shader_parameter("age", a), 0.0, 1.0, life)
	tw.tween_callback(m.queue_free)


const SHOCK_DISTORT := preload("res://assets/shaders/shock_distort.gdshader")
static var _shock_sphere: SphereMesh


## Blast wave: a sphere expanding to `radius` that bends the view behind its
## rim (heat refraction) with a faint hot edge, and a reported jolt (no
## camera shake: G 2026-12-11).
static func blast_wave(parent: Node, pos: Vector3, radius: float, life: float, delay := 0.0, shake_amount := 1.0) -> void:
	if _headless() or parent == null:
		return
	if _shock_sphere == null:
		_shock_sphere = SphereMesh.new()
		_shock_sphere.radius = 1.0
		_shock_sphere.height = 2.0
		_shock_sphere.radial_segments = 48
		_shock_sphere.rings = 24
	var m := MeshInstance3D.new()
	m.mesh = _shock_sphere
	var mat := ShaderMaterial.new()
	mat.shader = SHOCK_DISTORT
	mat.render_priority = 3
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = pos
	m.scale = Vector3.ONE * radius * 0.08
	m.visible = delay <= 0.0
	parent.add_child(m)
	var tw := parent.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_callback(func():
			m.visible = true
			shake(pos, shake_amount, radius))
	else:
		shake(pos, shake_amount, radius)
	tw.tween_property(m, "scale", Vector3.ONE * radius, life).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(a: float): mat.set_shader_parameter("progress", a), 0.0, 1.0, life)
	tw.tween_callback(m.queue_free)


# --- camera shake and jolts ---------------------------------------------------
## All shake goes through CameraShake (scripts/combat/camera_shake.gd): one
## gate with a low ceiling, a pause between shakes and a player setting
## (G 2026-12-16: "some is fine", never frequent or heavy, can be turned off).
## Every blast also REPORTS a jolt (where, how hard, how far it reaches) for
## screen-edge cues and rumble, which work with the shake setting off too.
static var last_jolt := {"pos": Vector3.ZERO, "amount": 0.0, "reach": 0.0, "t": -100.0}


static func shake(pos: Vector3, amount: float, radius := 10.0, why := "blast") -> void:
	jolt(pos, amount, radius)
	CameraShake.request(pos, amount, radius, why)


static func shake_offset(cam_pos: Vector3, delta: float) -> Vector3:
	return CameraShake.offset(cam_pos, delta)


static func jolt(pos: Vector3, amount: float, radius := 10.0) -> void:
	last_jolt = {"pos": pos, "amount": clampf(amount, 0.0, 1.5), "reach": maxf(radius * 4.0, 20.0),
		"t": Time.get_ticks_msec() / 1000.0}


## A blast's strength felt at pos (0..1), fading over `fade` s: for screen-edge
## cues and rumble, never for moving a camera.
static func jolt_at(pos: Vector3, fade := 0.6) -> float:
	var age: float = Time.get_ticks_msec() / 1000.0 - float(last_jolt.t)
	if age > fade:
		return 0.0
	var fall := clampf(1.0 - pos.distance_to(last_jolt.pos) / (float(last_jolt.reach) * 3.0), 0.0, 1.0)
	return float(last_jolt.amount) * fall * (1.0 - age / fade)


## A burst of hot sparks flying out from pos.
static func sparks(parent: Node, pos: Vector3, count: int, speed: float, life: float, dir := Vector3.ZERO, spread_deg := 180.0, size := 1.0) -> void:
	if _spark_mesh == null:
		_spark_mesh = BoxMesh.new()
		_spark_mesh.size = Vector3(0.06, 0.7, 0.06)
		_spark_mat = StandardMaterial3D.new()
		_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spark_mat.vertex_color_use_as_albedo = true
		_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_spark_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		# Sparks near the lens (gun seat: your own gun breaking) read as big
		# yellow bars across the view (vision r4): gone inside 3 m, full at 14.
		_spark_mat.distance_fade_min_distance = 3.0
		_spark_mat.distance_fade_max_distance = 14.0
	var p := CPUParticles3D.new()
	p.mesh = _spark_mesh
	p.material_override = _spark_mat
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = maxi(count, 1)
	p.lifetime = life
	p.local_coords = false
	p.particle_flag_align_y = true
	p.direction = dir if dir != Vector3.ZERO else Vector3.UP
	p.spread = spread_deg
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.damping_min = speed * 0.3
	p.damping_max = speed * 0.6
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.4
	var g := Gradient.new()
	g.set_color(0, Color(3.0, 2.6, 2.0, 1.0))
	g.add_point(0.35, Color(2.6, 1.3, 0.35, 1.0))
	g.set_color(g.get_point_count() - 1, Color(0.8, 0.25, 0.05, 0.0))
	p.color_ramp = g
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.emitting = true
	parent.get_tree().create_timer(life + 0.2).timeout.connect(p.queue_free)


## Tumbling chunks thrown out of a blast (rock-like bits, charred).
static func chunks(parent: Node, pos: Vector3, count: int, speed: float, size: float, life: float, meshes := []) -> void:
	for i in count:
		var m := MeshInstance3D.new()
		if meshes.is_empty():
			m.mesh = _shards()[i % 6]
		else:
			m.mesh = meshes[i % meshes.size()]
		m.material_override = char_material()
		m.position = pos
		m.scale = Vector3.ONE * size * randf_range(0.5, 1.2)
		m.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		parent.add_child(m)
		var v := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * speed * randf_range(0.4, 1.0)
		var spin := Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
		var tw := parent.create_tween()
		tw.tween_method(func(t: float):
			if is_instance_valid(m):
				m.position = pos + v * (1.0 - exp(-t * 0.8)) / 0.8
				m.rotation = spin * t
		, 0.0, life, life)
		tw.parallel().tween_property(m, "scale", Vector3.ZERO, life * 0.3).set_delay(life * 0.7)
		tw.tween_callback(m.queue_free)


static var _shard_meshes: Array = []
static var _debris_meshes: Dictionary = {}


## Hit debris for one team: the six shards as dark weathered metal with the
## team colour only on the torn edges (vertex colours, white material), so
## a bit of a ship reads as metal, never as a flat coloured UI shape.
static func debris_shards(team: int) -> Array:
	if _debris_meshes.has(team):
		return _debris_meshes[team]
	var edge: Color = Clarity.hull(team).darkened(0.15) if team >= 0 else Color(0.35, 0.33, 0.3)
	var out := []
	for src: ArrayMesh in _shards():
		var arr := src.surface_get_arrays(0)
		var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		for i in cols.size():
			var c: Color = cols[i]
			if absf(c.r - 0.55) < 0.05:      # side walls = the torn edge
				cols[i] = edge
			elif c.r > 0.8:                   # top face: worn plating
				cols[i] = Color(0.36, 0.35, 0.33)
			else:                             # underside
				cols[i] = Color(0.16, 0.15, 0.14)
		arr[Mesh.ARRAY_COLOR] = cols
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.65
		mat.metallic = 0.45
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.45, 0.1)
		mat.emission_energy_multiplier = 0.06   # a hint of heat
		m.surface_set_material(0, mat)
		out.append(m)
	_debris_meshes[team] = out
	return out


## Six torn metal shards (bent plates with jagged outlines), cached.
static func _shards() -> Array:
	if not _shard_meshes.is_empty():
		return _shard_meshes
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	for k in 6:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var n := rng.randi_range(5, 7)
		var top: Array = []
		var bot: Array = []
		var th := rng.randf_range(0.08, 0.22)
		for i in n:
			var a := TAU * i / n + rng.randf_range(-0.3, 0.3)
			var r := rng.randf_range(0.3, 0.6)
			var p := Vector3(cos(a) * r, rng.randf_range(-0.12, 0.12), sin(a) * r * rng.randf_range(0.5, 1.0))
			top.append(p + Vector3(0, th, 0))
			bot.append(p)
		var shade := [Color(0.9, 0.9, 0.9), Color(0.55, 0.55, 0.55), Color(0.3, 0.3, 0.3)]
		for i in range(1, n - 1):
			for tri in [[top[0], top[i], top[i + 1], 0], [bot[0], bot[i + 1], bot[i], 2]]:
				st.set_color(shade[tri[3]])
				st.add_vertex(tri[0]); st.add_vertex(tri[1]); st.add_vertex(tri[2])
		for i in n:
			var j := (i + 1) % n
			st.set_color(shade[1])
			for v in [top[i], bot[i], bot[j], top[i], bot[j], top[j]]:
				st.add_vertex(v)
		st.generate_normals()
		_shard_meshes.append(st.commit())
	return _shard_meshes


## Charred metal with a faint ember glow (debris, wreck chunks).
static func char_material(team := -1) -> StandardMaterial3D:
	if not _char_mats.has(team):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.albedo_color = Color(0.17, 0.15, 0.14) if team < 0 else Clarity.hull(team).darkened(0.7)
		m.roughness = 1.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.emission_enabled = true
		m.emission = Color(1.0, 0.4, 0.1)
		m.emission_energy_multiplier = 0.05   # a hint of heat, not glowing confetti
		_char_mats[team] = m
	return _char_mats[team]


## A blast of the given radius (metres). Small ones are a pop of fire and
## sparks; big ones add smoke, chunks, a light pulse and a shockwave.
## `swell`: seconds in which the fire grows to its size (0 = it is there at once).
static func explosion(parent: Node, pos: Vector3, radius: float, delay := 0.0, drift := Vector3.ZERO, swell := 0.0, light_rise := 0.05) -> void:
	if _headless() or parent == null:
		return
	radius *= U
	var heavy := Clarity.damage_fx
	var q := float(quality + 1) / 2.0     # 0.5, 1, 1.5
	var life := clampf(0.9 + sqrt(radius) * 0.35, 1.0, 4.0)
	# Fire: a few rendered fireballs (volumetric flipbooks), one big at the
	# heart and smaller ones thrown out, each turned differently.
	flip(parent, pos, radius * 1.15, life, delay, 2.2, Vector3.ZERO, swell, 0.8)
	var n := int(clampf((1.0 + radius / 3.0) * q, 1, 9))
	for k in n:
		var dir := _jitter(1.0).normalized()
		flip(parent, pos + dir * radius * randf_range(0.25, 0.6), radius * randf_range(0.55, 0.85),
			life * randf_range(0.7, 1.0), delay + randf() * 0.15 * life, 1.8, dir * radius * 0.6 + drift, swell)
	if heavy:
		sparks_delayed(parent, pos, int(clampf(radius * 6.0 * q, 8, 90)), radius * 9.0 + 10.0, life * 0.6, delay)
		if radius > 1.5:
			chunks_delayed(parent, pos, int(clampf(radius * q, 2, 16)), radius * 3.0 + 6.0, clampf(radius * 0.12, 0.3, 2.0), life * 2.0, delay)
		# Smoke that stays: drifts, grows, and parts when a ship flies through.
		var field := SmokeField.of(parent)
		var sm := int(clampf((1.0 + radius / 2.0) * q, 1, 10))
		for k in sm:
			var dir := _jitter(1.0).normalized()
			field.add(pos + dir * radius * 0.4, radius * randf_range(1.2, 1.9), randf_range(7.0, 12.0) * (0.6 + 0.4 * q),
				dir * randf_range(1.0, 3.0) + drift * 0.3, randf_range(0.55, 0.8), randf_range(0.2, 0.6), delay + life * randf_range(0.25, 0.5))
	if radius > 3.0:
		light_pulse(parent, pos, radius * 5.0, clampf(radius * 0.4, 1.0, 6.0), life * 0.4, delay, maxf(light_rise, swell * 0.4))


## One rendered fireball: a camera-facing flipbook that plays once over
## `life` seconds; radius in metres. brightness = fire HDR (<= ~3, clarity).
static var _flip_order := 0

static func flip(parent: Node, pos: Vector3, radius: float, life: float, delay := 0.0, brightness := 2.0, vel := Vector3.ZERO, swell := 0.0, rim := 0.0) -> void:
	if _live_fireballs >= MAX_FIREBALLS * 2:
		return
	_live_fireballs += 1
	if _flip_quad == null:
		_flip_quad = QuadMesh.new()
		_flip_quad.size = Vector2(2, 2)
	var m := MeshInstance3D.new()
	m.tree_exited.connect(func(): _live_fireballs -= 1)
	m.mesh = _flip_quad
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = FLIP
	mat.set_shader_parameter("sheet", EXPLOSION_SHEET)
	mat.set_shader_parameter("spin", randf() * TAU)
	mat.set_shader_parameter("brightness", brightness)
	mat.set_shader_parameter("frame", 0.0)
	mat.set_shader_parameter("rim", rim)
	m.material_override = mat
	m.position = pos
	m.scale = Vector3.ONE * radius
	m.visible = delay <= 0.0
	parent.add_child(m)
	var tw := parent.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_callback(func(): m.visible = true)
	tw.tween_method(func(a: float): mat.set_shader_parameter("frame", a), 0.0, 1.0, life)
	if swell > 0.0:
		# One fixed order: two balls that drift past each other must not swap in one frame.
		_flip_order = (_flip_order + 1) % 12
		m.sorting_offset = float(_flip_order) * radius * 2.0
		# And it thins out at the end instead of being cut off.
		tw.parallel().tween_method(func(o: float): mat.set_shader_parameter("opacity", o), 1.0, 0.0, life * 0.35).set_delay(life * 0.65)
	tw.parallel().tween_property(m, "position", pos + vel * life * 0.5, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_method(func(a: float): m.scale = Vector3.ONE * radius * lerpf(1.0, 1.25, a) * (1.0 if swell <= 0.0 else lerpf(0.35, 1.0, minf(a * life / swell, 1.0))), 0.0, 1.0, life)
	tw.tween_callback(m.queue_free)


static func sparks_delayed(parent: Node, pos: Vector3, count: int, speed: float, life: float, delay: float) -> void:
	if delay <= 0.0:
		sparks(parent, pos, count, speed, life)
	else:
		parent.get_tree().create_timer(delay).timeout.connect(func():
			if is_instance_valid(parent):
				sparks(parent, pos, count, speed, life))


static func chunks_delayed(parent: Node, pos: Vector3, count: int, speed: float, size: float, life: float, delay: float) -> void:
	if delay <= 0.0:
		chunks(parent, pos, count, speed, size, life)
	else:
		parent.get_tree().create_timer(delay).timeout.connect(func():
			if is_instance_valid(parent):
				chunks(parent, pos, count, speed, size, life))


static func _jitter(r: float) -> Vector3:
	return Vector3(randf_range(-r, r), randf_range(-r, r), randf_range(-r, r))


## A ship dies. The size of the show follows the size of the loss: a
## shuttle pops in a second; a Behemoth cooks off part by part for seconds,
## then its heart goes up in a blast with two shockwaves, a flash that lights
## the whole field, and its real parts tumble away as burning wreckage.
## Works from a snapshot, so it keeps playing after the ship node is freed.
## Returns how long the show lasts (seconds). `own`: it is the player's ship.
## When the last ship_death's final blast goes off (seconds after the call).
static var last_chain_time := 0.0

## The ships blowing up now, for whoever keeps a view on them until the great
## blast is over: ship id -> {"since", "blast": game seconds, "at", "vel", "r"}.
## The ship itself is gone from the arena long before that.
const BLAST_KEPT := 12.0
const DRIFT_ENDS := 1.5   # 1/s, how fast a view stops drifting along after the blast
static var _blasts := {}


## The death of this ship that is on now, or {}.
static func blast_of(id: int) -> Dictionary:
	var b: Dictionary = _blasts.get(id, {})
	var now := Defs.game_time()
	return b if not b.is_empty() and now >= b.since and now < b.blast + BLAST_KEPT else {}


## From the ship's end until its great blast, in seconds: longer for a bigger ship.
static func burn_secs(b: Dictionary) -> float:
	return b.blast - b.since


## Where its middle is now: it drifts on as it burns, then the view comes to rest.
static func blast_place(b: Dictionary) -> Vector3:
	var t: float = Defs.game_time() - b.since
	var after: float = maxf(0.0, t - burn_secs(b))
	return b.at + b.vel * (minf(t, burn_secs(b)) + (1.0 - exp(-DRIFT_ENDS * after)) / DRIFT_ENDS)


static func _note_blast(ship: Node3D, chain: float, vel: Vector3) -> void:
	var now := Defs.game_time()
	for id in _blasts.keys():
		if now > _blasts[id].blast + BLAST_KEPT:
			_blasts.erase(id)
	_blasts[int(ship.get("ship_id"))] = {"since": now, "blast": now + chain, "at": ship.global_position, "vel": vel, "r": float(ship.radius)}


## A ship a strange warhead reached: no fire, no pieces. Cracks race over the
## hull from the hit (`at`, in the ship's space); behind them it is dark crystal,
## and part after part goes out, drawn towards the hit. All gone after `secs`,
## then nothing moves in the silence. Sound: Sfx.strange_take.
static func strange_death(parent: Node, ship: Node3D, at: Vector3, secs: float) -> void:
	if _headless() or parent == null or ship == null:
		return
	var cell: float = cell_of(ship)
	var snap := Node3D.new()
	parent.add_child(snap)
	snap.global_transform = ship.global_transform
	var vel: Vector3 = ship.get("velocity") if ship.get("velocity") != null else Vector3.ZERO
	var ice := ShaderMaterial.new()
	ice.shader = preload("res://assets/shaders/strange_take.gdshader")
	ice.set_shader_parameter("hit", at)
	var far := 0.1
	for i in ship.types.size():
		far = maxf(far, ship.cell_pos(i).distance_to(at) + cell)
	const LINGER := 0.24   # s a part stands as crystal before it goes out
	var run := secs - LINGER
	for i in ship.types.size():
		if ship.ghost[i]:
			continue
		var p: Vector3 = ship.cell_pos(i)
		var real: Node3D = ship._meshes[i]
		var m := real.duplicate(0) as Node3D   # as it stands, with its damage and paint
		m.top_level = false   # the hull of a ship that is not drawn stays behind (CombatShip._stay_or_ride)
		m.visible = true
		var holder := Node3D.new()             # shrinks round the part's middle
		holder.position = p
		snap.add_child(holder)
		holder.add_child(m)
		m.transform = Transform3D(real.transform.basis, real.transform.origin - p)
		for g: Node in [m] + m.find_children("*", "GeometryInstance3D", true, false):
			if g is GeometryInstance3D:
				g.material_overlay = ice
				g.visibility_range_end = 0.0   # whole at any distance: no far plating stands in for it
		var goes: float = run * _strange_when(clampf(p.distance_to(at) / far, 0.0, 1.0)) + LINGER * 0.5
		var tw := holder.create_tween()
		tw.tween_interval(goes)
		tw.tween_property(holder, "scale", Vector3.ONE * 0.001, LINGER * 0.5).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.parallel().tween_property(holder, "position", p.lerp(at, 0.12), LINGER * 0.5).set_ease(Tween.EASE_IN)
		tw.tween_callback(holder.queue_free)
	var cracks := snap.create_tween()
	cracks.tween_method(func(t: float) -> void:
		ice.set_shader_parameter("to_ship", snap.global_transform.affine_inverse())
		ice.set_shader_parameter("front", (far + 2.0) * _strange_reach(t / run)), 0.0, secs, secs)
	hide_hull(ship)
	var drift := snap.create_tween()
	drift.tween_property(snap, "global_position", snap.global_position + vel * (secs + 0.1), secs + 0.1)
	drift.tween_callback(snap.queue_free)


## How far the cracks are after share t of their time (they race, faster and
## faster), and the other way round: when they reach share u of the way.
static func _strange_reach(t: float) -> float:
	return pow(clampf(t, 0.0, 1.0), 1.5)

static func _strange_when(u: float) -> float:
	return pow(u, 1.0 / 1.5)


## The violet of strange matter, for the zone, its label and its ring on the globe.
const STRANGE_TINT := Color(0.68, 0.50, 1.0)


## What stays where the ship was: crystal dust in a thin haze, and round it a net
## of cracks exactly where the rule starts to hurt you (`r`), for as long as it
## does (`life`). It comes only after the silence (`wait`).
static func strange_haze(parent: Node, at: Vector3, r: float, life: float, wait: float) -> void:
	if _headless() or parent == null:
		return
	var root := Node3D.new()
	root.name = "StrangeHaze"
	parent.add_child(root)
	root.global_position = at
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	ball.mesh = sm
	ball.scale = Vector3.ONE * r
	var haze := ShaderMaterial.new()
	haze.shader = preload("res://assets/shaders/strange_haze.gdshader")
	ball.material_override = haze
	var edge := MeshInstance3D.new()
	var shell := SphereMesh.new()
	shell.radius = 1.0
	shell.height = 2.0
	shell.radial_segments = 96
	shell.rings = 48
	edge.mesh = shell
	edge.scale = Vector3.ONE * r
	var rim := ShaderMaterial.new()
	rim.shader = preload("res://assets/shaders/strange_edge.gdshader")
	edge.material_override = rim
	var dust := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _shards()[0]
	mm.instance_count = 500
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(at)
	for i in mm.instance_count:
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized() * r * pow(rng.randf(), 0.42)
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU), d))
		mm.set_instance_custom_data(i, Color(rng.randf(), 0, 0))
	dust.multimesh = mm
	var fleck := ShaderMaterial.new()
	fleck.shader = preload("res://assets/shaders/strange_fleck.gdshader")
	dust.material_override = fleck
	for n: GeometryInstance3D in [ball, dust, edge]:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(n)
	var show := func(a: float) -> void:
		haze.set_shader_parameter("amount", a * 0.17)
		fleck.set_shader_parameter("amount", a)
		rim.set_shader_parameter("amount", a)
	for m: ShaderMaterial in [haze, fleck, rim]:
		m.set_shader_parameter("tint", STRANGE_TINT)
	show.call(0.0)
	var tw := root.create_tween()
	tw.tween_interval(wait)
	tw.tween_method(show, 0.0, 1.0, 2.5)
	tw.tween_interval(maxf(life - wait - 2.5 - 6.0, 0.1))
	root.set_meta("tween", tw)   # StrangeZone.set_age moves it on after a stall
	tw.tween_method(show, 1.0, 0.0, 6.0)
	tw.tween_callback(root.queue_free)


## The real hull goes when its burning or freezing copy takes over, the plain
## far plating too (or an unharmed ship stands in its own fire at range).
static func hide_hull(ship: Node3D) -> void:
	var meshes_node = ship.get("_meshes")
	if meshes_node is Array:
		for node in meshes_node:
			if is_instance_valid(node):
				node.visible = false
	if ship.get("_far_hull"):   # the plain far plating too, or an unharmed ship stands in its own fire
		ship._far_hull.visible = false
	if ship.has_meta("hole_edge"):
		ship.get_meta("hole_edge").visible = false
	ship.set_meta("hull_hidden", true)   # a repaint does not bring a plate back


## How long a ship of n parts cooks off before the final blast.
static func chain_time(n: int) -> float:
	return clampf(0.25 + clampf(float(n) / 40.0, 0.05, 3.0) * 1.6, 0.25, 4.5)


## `flying`: at most so many of its parts tumble away; fewer when the ship
## itself falls into two pieces (Scrap).
static func ship_death(parent: Node, ship: Node3D, sound := true, own := false, flying := 40) -> float:
	if _headless() or parent == null or ship == null:
		return 0.0
	var cell: float = cell_of(ship)
	var xf: Transform3D = ship.global_transform
	var vel: Vector3 = ship.get("velocity") if ship.get("velocity") != null else Vector3.ZERO
	var n: int = ship.types.size()
	var stakes := clampf(float(n) / 40.0, 0.05, 3.0)   # ~0.2 shuttle, 1 frigate, 3 behemoth
	var radius: float = ship.radius
	# Snapshot of the hull: real part models, charred, drifting with the ship.
	var snap := Node3D.new()
	snap.name = "Dying" + str(ship.name)
	parent.add_child(snap)
	snap.global_transform = xf
	var parts: Array = []
	# Same colours as the living ship (team paint on hull and armour, neutral
	# machines), so the wreck doesn't flash into one flat team-coloured block.
	var hc := Clarity.hull(ship.team)
	var hull_mat := Art.body_material(Art.part_albedo(hc, hc, true))
	var mach_mat := Art.body_material(Art.part_albedo(hc, Color(0.6, 0.6, 0.6), false))
	for hm in [hull_mat, mach_mat]:
		hm.emission_enabled = true
		hm.emission = Color(1.0, 0.4, 0.1)
		hm.emission_energy_multiplier = 0.0
	var there: Array = range(n).filter(func(i: int) -> bool: return not ship.ghost[i])   # a torn ship dies torn
	for i: int in there:
		var ms := Art.meshes(ship.types[i])
		var m := MeshInstance3D.new()
		m.mesh = ms.body if ship.hp[i] > 0.0 else (ms.wreck if ms.wreck else ms.body)
		var structure := Defs.family(ship.types[i]) in ["hull", "armor"]
		m.material_override = (hull_mat if structure else mach_mat) if ship.hp[i] > 0.0 else char_material()
		m.position = ship.cell_pos(i)
		m.scale = Vector3.ONE * cell
		var holder_basis := Art.facing_basis(Art.part_facing(ship, i))
		m.basis = holder_basis.scaled(Vector3.ONE * cell)
		m.set_meta("wreck", ms.wreck)
		snap.add_child(m)
		parts.append(m)
		if ship.hp[i] > 0.0 and ms.metal:
			var mm := MeshInstance3D.new()
			mm.mesh = ms.metal
			mm.material_override = char_material()
			mm.position = Vector3.ZERO
			m.add_child(mm)
	hide_hull(ship)
	# Chain reaction: parts cook off one after another.
	var chain := chain_time(n)
	var pops := int(clampf(n * 0.3, 1, 24))
	var order: Array = there if not there.is_empty() else range(n)
	order.shuffle()
	_note_blast(ship, chain, vel)
	var pop_sounds: Array = []
	for k in pops:
		var i: int = order[k % order.size()]
		var t := chain * float(k) / maxf(pops, 1) + randf() * 0.08
		var local: Vector3 = ship.cell_pos(i)
		var where := xf * local + vel * t
		explosion(parent, where, cell * randf_range(0.6, 1.1) * (1.0 + stakes * 0.5), t)
		pop_sounds.append([t, ship.types[i], where])
	# The hull cooks: it darkens and starts to glow from inside.
	var cook := parent.create_tween()
	for hm in [hull_mat, mach_mat]:
		cook.parallel().tween_property(hm, "albedo_color", (hm.albedo_color as Color).darkened(0.85), chain)
		cook.parallel().tween_property(hm, "emission_energy_multiplier", 0.12, chain)
	# Drift the snapshot along with the ship's last velocity.
	var drift := parent.create_tween()
	drift.tween_property(snap, "global_position", xf.origin + vel * (chain + 6.0), chain + 6.0)
	# The final blast.
	var heart := xf.origin + vel * chain
	var big := radius * (0.6 + 0.3 * stakes)
	# Sound on the same clock (G pack 2: the big blast's audio was out of
	# sync): each pop with its part's break sound, the crumble, the BAM on
	# the breakup frame and the energy wave with energy_wave (Sfx.ship_death).
	if sound:
		Sfx.ship_death(pop_sounds, heart, chain, stakes)
	last_chain_time = chain
	# Next to you the fire of a big ship swells over some frames instead of being there at once.
	var swell := 0.0 if own else clampf(big * 0.055, 0.1, 1.1)
	# Your own hull fills the view: the light on it grows over a third of a second,
	# or 4 % of the screen jumps in one frame.
	var rise := 0.35 if own else maxf(0.05, swell * 0.4)
	explosion(parent, heart, big, chain, Vector3.ZERO, swell, rise)
	flip(parent, heart, big * 0.85, 0.5 + 0.2 * stakes + swell, chain + 0.02, 3.0, Vector3.ZERO, swell)   # the white-hot heart: small + short (a huge, long one showed its stepped frame edge)
	blast_wave(parent, heart, big * 3.2, 0.55 + 0.25 * stakes, chain, clampf(0.6 + stakes * 0.5, 0.6, 1.4))
	if stakes > 0.6:
		light_pulse(parent, heart, radius * 20.0, 8.0, 1.6 + stakes, chain, rise)
	# The breakup is a huge deal (G): an energy wave tears out through the
	# ship's plane, bigger and longer for bigger ships.
	energy_wave(parent, heart, xf.basis.y, maxf(radius * (3.0 + 2.0 * stakes), 25.0), 0.9 + 0.5 * stakes, chain, 1.0, not own)
	if stakes > 1.2:
		energy_wave(parent, heart, xf.basis.y.lerp(xf.basis.x, 0.35).normalized(), radius * (2.0 + stakes), 1.1 + 0.4 * stakes, chain + 0.12, 0.6, not own)
	# Break the snapshot apart: every part flies off, tumbling and burning.
	parent.get_tree().create_timer(chain).timeout.connect(func():
		if not is_instance_valid(snap):
			return
		# Budget: at most 40 pieces fly, torn and burning (wreck mesh, hot
		# char that cools); the rest vanish in the blast. Clean intact boxes
		# tumbling away read as toys, not a ship torn apart.
		parts.shuffle()
		var hot := char_material().duplicate() as StandardMaterial3D
		hot.vertex_color_use_as_albedo = false
		hot.albedo_color = Color(0.07, 0.065, 0.06)
		hot.emission = Color(1.0, 0.35, 0.08)
		hot.emission_energy_multiplier = 0.22 if own else 0.14
		parent.create_tween().tween_property(hot, "emission_energy_multiplier", 0.03, 1.6).set_ease(Tween.EASE_OUT)
		var cam := parent.get_viewport().get_camera_3d() if parent.is_inside_tree() else null
		for j in parts.size():
			var m: MeshInstance3D = parts[j]
			if j >= flying:
				m.queue_free()
				continue
			var wk = m.get_meta("wreck") if m.has_meta("wreck") else null
			if wk:
				m.mesh = wk
			m.material_override = hot
			for c in m.get_children():
				c.queue_free()
			var wp: Vector3 = snap.global_transform * m.position
			var out := (wp - snap.global_position)
			var v := out.normalized() * randf_range(4.0, 12.0 + radius * 0.6) + vel + _jitter(3.0)
			if cam:
				# Never fling a chunk into the lens: drop the part of its
				# flight that heads at the camera.
				var to_cam := (cam.global_position - wp).normalized()
				var toward := (v - vel).dot(to_cam)
				if toward > 0.0:
					v -= to_cam * toward * 1.6
			var spin := _jitter(2.5)
			var b0: Basis = snap.global_basis * m.basis
			var life := randf_range(3.5, 7.0) + stakes * 2.0
			m.reparent(parent)
			var tw := parent.create_tween()
			tw.tween_method(func(t: float):
				if is_instance_valid(m):
					m.global_position = wp + v * t
					m.global_basis = b0 * Basis.from_euler(spin * t)
			, 0.0, life, life)
			tw.parallel().tween_method(func(s: float):
				if is_instance_valid(m):
					m.global_basis = m.global_basis.orthonormalized().scaled(Vector3.ONE * cell * s)
			, 1.0, 0.0, life * 0.35).set_delay(life * 0.65)
			tw.tween_callback(m.queue_free)
		if Clarity.damage_fx:
			chunks(parent, heart, int(24 + 30 * stakes), 14.0 + radius * 0.8, cell * 0.35, 3.5, _shards())
		snap.queue_free())
	return chain + 2.0 + stakes


const BURNT := Color(0.36, 0.345, 0.33)
const PLATE := preload("res://assets/textures/materials/metal_grime.png")

## Something that broke off a ship burns (weapons' WreckChunk): a flying
## shard (salvage = false) turns to hot burnt metal that cools, sheds embers and
## trails smoke for a few seconds; a drifting salvage section keeps its own
## look, scorched darker, with a short smoke trail from the torn side.
## Cheap: shared materials per call, puffs go through the SmokeField budget.
static func burn_piece(root: Node3D, size := 2.0, salvage := false) -> void:
	if _headless() or root == null or not root.is_inside_tree():
		return
	var over: StandardMaterial3D = null
	var hot: StandardMaterial3D = null
	if salvage:
		over = StandardMaterial3D.new()
		over.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		over.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
		over.albedo_color = Color(0.62, 0.6, 0.58)
	else:
		# Burnt metal, not coal: as dark as char it was a black box beside the
		# lit hull. Its faces take the same light (vision, 29 Dec).
		hot = char_material().duplicate() as StandardMaterial3D
		hot.vertex_color_use_as_albedo = false
		hot.albedo_color = BURNT
		hot.albedo_texture = PLATE
		hot.uv1_triplanar = true
		hot.uv1_scale = Vector3.ONE * 0.5
		hot.emission = Color(1.0, 0.33, 0.07)
		hot.emission_energy_multiplier = 0.35
		root.create_tween().tween_property(hot, "emission_energy_multiplier", 0.0, 3.0).set_ease(Tween.EASE_OUT)
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		g.material_overlay = over
		if hot:
			g.material_override = hot
	if Clarity.damage_fx and not salvage:
		sparks(root.get_parent(), root.global_position, 10, 14.0 * U, 0.5, Vector3.ZERO, 180.0, 0.7)
		var em := CPUParticles3D.new()
		em.local_coords = false
		em.amount = 10
		em.lifetime = 0.7
		em.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		em.emission_sphere_radius = size * 0.35
		em.gravity = Vector3.ZERO
		em.initial_velocity_min = 0.3
		em.initial_velocity_max = 1.2
		em.direction = Vector3.UP
		em.spread = 180.0
		var q := BoxMesh.new()
		q.size = Vector3.ONE * minf(0.06 * size, 0.25)
		var emat := StandardMaterial3D.new()
		emat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		emat.albedo_color = Color(1.0, 0.55, 0.2)
		# Embers: glowing specks, never solid orange blocks in front of the
		# lens (vision r4 gun seat).
		emat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		emat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		emat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		emat.distance_fade_min_distance = 3.0
		emat.distance_fade_max_distance = 14.0
		q.material = emat
		em.mesh = q
		em.scale_amount_min = 0.5
		em.scale_amount_max = 1.0
		root.add_child(em)
		root.create_tween().tween_property(em, "emitting", false, 0.0).set_delay(2.5)
	# Smoke trail: a puff every 0.18 s, thinning out.
	var field := SmokeField.of(root.get_parent())
	if field == null:
		return
	var puffs := 8 if salvage else 14
	var tw := root.create_tween()
	for k in puffs:
		var w := 1.0 - float(k) / puffs
		tw.tween_callback(func():
			if is_instance_valid(root) and is_instance_valid(field):
				field.add(root.global_position + _jitter(size * 0.2), size * (0.5 + 0.4 * w), 2.2 + 1.5 * w, Vector3.ZERO, 0.55 * w, 0.75)
		).set_delay(0.18)


## Play a sound t seconds from now (keeps sound on the frame of the fx).
static func _sfx_at(parent: Node, t: float, name: String, pos: Vector3, db := 0.0) -> void:
	if t <= 0.0:
		Sfx.play(name, pos, db)
		return
	parent.get_tree().create_timer(t).timeout.connect(func(): Sfx.play(name, pos, db))


const ENERGY_WAVE := preload("res://assets/shaders/energy_wave.gdshader")
static var _wave_quad: QuadMesh


## A torn energy shockwave in the plane facing `normal` (ship breakups,
## reactor blasts). radius in metres.
static func energy_wave(parent: Node, pos: Vector3, normal: Vector3, radius: float, life: float, delay := 0.0, strength := 1.0, calm := true) -> void:
	if _headless() or parent == null:
		return
	if _wave_quad == null:
		_wave_quad = QuadMesh.new()
		_wave_quad.size = Vector2(2.0, 2.0)
		_wave_quad.orientation = PlaneMesh.FACE_Y
	var m := MeshInstance3D.new()
	m.mesh = _wave_quad
	var mat := ShaderMaterial.new()
	mat.shader = ENERGY_WAVE
	mat.set_shader_parameter("seed", randf() * 100.0)
	mat.set_shader_parameter("strength", strength)
	mat.set_shader_parameter("calm", 1.0 if calm else 0.0)
	mat.render_priority = 2
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var up := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	m.basis = Basis(side, up, side.cross(up)).scaled(Vector3.ONE * radius)
	m.position = pos
	m.visible = delay <= 0.0
	parent.add_child(m)
	var tw := parent.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_callback(func(): m.visible = true)
	tw.tween_method(func(a: float): mat.set_shader_parameter("progress", a), 0.0, 1.0, life)
	tw.tween_callback(m.queue_free)


## Size class and family of a weapon type name (see Sfx.weapon).
static func weapon_class(type: String) -> Array:
	var size := 1.0
	if type.ends_with("_s") or type.ends_with("_lite"):
		size = 0.6
	elif type.ends_with("_l"):
		size = 1.7
	var fam := "laser"
	if "cannon" in type or "gun" in type or "bullet" in type or "flak" in type or type in ["hook", "meteor"]:
		fam = "cannon"
	elif "missile" in type or "rocket" in type or "torpedo" in type or type in ["strange_warhead", "antimatter_warhead"]:
		fam = "missile"
	elif type in ["ion", "emp", "stunner"]:
		fam = "switch"
	elif type in ["firebomb", "breachbomb"]:
		fam = type
	elif type in ["probe", "probe2"]:
		fam = "claws"
	elif type == "ram":
		fam = "ram"
	return [fam, size]


## Everything a shot does visually when it leaves the gun: muzzle flash
## (cannons biggest, lasers a short glint) and, for missiles, exhaust on the
## projectile node.
static func weapon_fired(parent: Node, proj: Node3D, type: String, pos: Vector3, dir: Vector3, big := 1.0) -> void:
	var wc := weapon_class(type)
	var fam: String = wc[0]
	var size: float = wc[1] * U
	muzzle(parent, pos, dir, size * {"laser": 0.55, "cannon": 1.4, "missile": 0.9, "switch": 0.5, "firebomb": 0.7, "breachbomb": 0.7, "claws": 0.5, "ram": 0.5}[fam])
	if fam == "firebomb" and proj:
		_fuse_smoke(proj, big)
	if fam == "missile" and proj:
		var ign := float(Defs.WEAPONS.get(type, {}).get("ignite", 0.0))
		rocket_exhaust(proj, big * size, ign)


## The fire bomb's thin smoke, left hanging behind it.
static func _fuse_smoke(node: Node3D, scale: float) -> void:
	if _headless() or not Clarity.damage_fx:
		return
	_exhaust_parts(node, 0.55 * scale, true)
	node.get_child(node.get_child_count() - 2).queue_free()   # smoke only: no engine flame


## Muzzle flash at a gun: brief, warm, pointing along the shot.
static func muzzle(parent: Node, pos: Vector3, dir: Vector3, size := 1.0) -> void:
	if _headless() or parent == null:
		return
	# Rendered flipbook flash (a lit sphere read as a faceted blob from the
	# gun's own view): quick, a little ahead of the barrel.
	flip(parent, pos + dir.normalized() * size * 0.7, size * 0.8, 0.16, 0.0, 2.4, dir.normalized() * size * 6.0)
	if Clarity.damage_fx:
		sparks(parent, pos, 6, 25.0 * size, 0.25, dir, 18.0, 0.6)


## Hull hit: a spray of sparks bouncing off (the hit flash itself is the
## clarity thread's). Kept short so it never hides the next landing.
static func hull_sparks(parent: Node, pos: Vector3, normal := Vector3.ZERO, big := false) -> void:
	if _headless() or parent == null or not Clarity.damage_fx:
		return
	sparks(parent, pos, 18 if big else 10, (30.0 if big else 20.0) * U, 0.35, normal, 70.0, (1.2 if big else 0.8) * U)


## A rocket is gone: what its motor blew out stays and burns down by itself. It
## went out with the rocket, in one frame, which close by was a flash.
static func leave_trail(node: Node3D, to: Node) -> void:
	if _headless() or not node.is_inside_tree() or not node.is_visible_in_tree():
		return
	for p: CPUParticles3D in node.find_children("*", "CPUParticles3D", true, false):
		if p.is_visible_in_tree() and p.emitting and not p.local_coords:
			p.reparent(to)
			p.emitting = false
			p.create_tween().tween_callback(p.queue_free).set_delay(p.lifetime)


## Exhaust on a rocket's visual node. In the projectile node's space +Y points
## backwards (see CombatArena._step_projectile_visuals).
static func rocket_exhaust(node: Node3D, scale := 1.0, ignite := 0.0) -> void:
	if _headless():
		return
	if ignite > 0.0:
		# Cosmoteer flight (weapons): kicked out cold, coasts, then the motor
		# lights with a flare and the flame grows in.
		var holder := Node3D.new()
		holder.name = "Exhaust"
		holder.visible = false
		node.add_child(holder)
		node.create_tween().tween_callback(func():
			if not is_instance_valid(holder) or not holder.is_inside_tree():
				return
			holder.visible = true
			holder.scale = Vector3.ONE * 0.3
			holder.create_tween().tween_property(holder, "scale", Vector3.ONE, 0.12)
			var tail: Vector3 = holder.global_basis.y.normalized()
			flip(node.get_parent(), holder.global_position + tail * scale * 1.2, scale * 1.1, 0.18, 0.0, 2.6)
			Sfx.play("missile_ignite", holder.global_position)
			for c in holder.get_children():
				if c is CPUParticles3D:
					(c as CPUParticles3D).emitting = true
		).set_delay(ignite)
		_exhaust_parts(holder, scale, false)
		return
	_exhaust_parts(node, scale, true)


static func _exhaust_parts(node: Node3D, scale: float, lit: bool) -> void:
	var p := plume(-1, 1.0)
	p.scale = Vector3(0.5, 3.0, 0.5) * scale
	p.position = Vector3(0, 1.0 + 1.5 * scale, 0)
	p.rotation.x = PI            # cone tip pointing +Y (backwards)
	node.add_child(p)
	if Clarity.damage_fx:
		var s := CPUParticles3D.new()
		var q := SphereMesh.new()
		q.radius = 0.25
		q.height = 0.5
		q.radial_segments = 6
		q.rings = 3
		s.mesh = q
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s.material_override = mat
		s.amount = 24
		s.lifetime = 0.55
		s.local_coords = false
		s.direction = Vector3.UP
		s.spread = 10.0
		s.initial_velocity_min = 2.0
		s.initial_velocity_max = 4.0
		s.scale_amount_min = 0.8 * scale
		s.scale_amount_max = 1.6 * scale
		var g := Gradient.new()
		g.set_color(0, Color(1.6, 1.0, 0.5, 0.7))
		g.add_point(0.2, Color(0.5, 0.45, 0.4, 0.45))
		g.set_color(g.get_point_count() - 1, Color(0.3, 0.3, 0.3, 0.0))
		s.color_ramp = g
		var sc := Curve.new()
		sc.add_point(Vector2(0, 0.4))
		sc.add_point(Vector2(1, 1.6))
		s.scale_amount_curve = sc
		s.position = Vector3(0, 1.0 + 0.5 * scale, 0)
		s.emitting = lit
		node.add_child(s)


## Exhaust cone mesh (see plume.gdshader). Local +Y = nozzle, -Y = flame tip.
static func plume(team: int, throttle := 0.5) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.5
	c.bottom_radius = 0.05
	c.height = 1.0
	c.radial_segments = 10
	c.rings = 6
	c.cap_top = false
	c.cap_bottom = false
	m.mesh = c
	var mat := ShaderMaterial.new()
	mat.shader = PLUME
	var tint := Clarity.glow(team).lerp(Color.WHITE, 0.35) if team >= 0 else Color(1.0, 0.7, 0.4)
	mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	mat.set_shader_parameter("throttle", throttle)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


## A ship's cell size in metres (CombatShip.CELL), without needing its class.
static func cell_of(ship: Node) -> float:
	var sc = ship.get_script()
	if sc:
		return float(sc.get_script_constant_map().get("CELL", Unit.CELL))
	return Unit.CELL


# --- fire and smoke inside rooms (crew thread hooks these) -----------------------

## Burning fire for a room tile: a few looping flame flipbooks standing
## upright (they turn with the ship, stay upright on its deck). size = tile
## width in metres. Returns the node; free it to put the fire out.
static func room_fire(size := 3.0, intensity := 1.0) -> Node3D:
	var root := Node3D.new()
	root.name = "RoomFire"
	var tex: Texture2D = load("res://assets/textures/fx/fire_8x8.png") if ResourceLoader.exists("res://assets/textures/fx/fire_8x8.png") else EXPLOSION_SHEET
	if _flip_quad == null:
		_flip_quad = QuadMesh.new()
		_flip_quad.size = Vector2(2, 2)
	var n := 2 + quality
	for k in n:
		var m := MeshInstance3D.new()
		m.mesh = _flip_quad
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = FLIP
		mat.set_shader_parameter("sheet", tex)
		mat.set_shader_parameter("upright", true)
		mat.set_shader_parameter("loop_speed", randf_range(0.55, 0.8))
		mat.set_shader_parameter("loop_offset", randf())
		mat.set_shader_parameter("brightness", 1.25 * intensity)
		mat.set_shader_parameter("near_from", 0.3)   # fire stays readable up close
		mat.set_shader_parameter("near_to", 1.5)
		m.material_override = mat
		var h := size * randf_range(0.28, 0.42) * intensity
		m.scale = Vector3.ONE * h
		m.position = Vector3(randf_range(-0.3, 0.3) * size, h * 0.9 - size * 0.5 + 0.05, randf_range(-0.3, 0.3) * size)
		root.add_child(m)
	return root


## Smoke hanging under a room's ceiling (fire, or after a hit): a few slow
## puffs; density 0..1. Returns the node; free it when the air clears.
static func room_smoke(size := 3.0, density := 0.6) -> Node3D:
	var root := Node3D.new()
	root.name = "RoomSmoke"
	if _flip_quad == null:
		_flip_quad = QuadMesh.new()
		_flip_quad.size = Vector2(2, 2)
	for k in 2 + quality:
		var m := MeshInstance3D.new()
		m.mesh = _flip_quad
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = FLIP
		mat.set_shader_parameter("sheet", SmokeField.SHEET)
		mat.set_shader_parameter("loop_speed", randf_range(0.04, 0.07))
		mat.set_shader_parameter("loop_offset", randf())
		mat.set_shader_parameter("spin", randf() * TAU)
		mat.set_shader_parameter("opacity", 0.55 * density)
		mat.set_shader_parameter("tint", Vector3.ONE * 0.6)
		m.material_override = mat
		m.scale = Vector3.ONE * size * randf_range(0.35, 0.5)
		m.position = Vector3(randf_range(-0.3, 0.3) * size, size * 0.25, randf_range(-0.3, 0.3) * size)
		root.add_child(m)
	return root


## Air rushing out through a hull breach: thin pale streaks sliding along
## the floor into the hole (at the node's origin) and vanishing in it.
static func air_streaks(size := 3.0) -> Node3D:
	var p := CPUParticles3D.new()
	p.name = "AirStreaks"
	# Two crossed strips along Y (aligned to the particle's flight), so a
	# streak reads from above as well as from the side.
	var q := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ax in [Vector3.RIGHT, Vector3.BACK]:
		var hw: Vector3 = ax * 0.02
		for v in [-hw + Vector3(0, -0.22, 0), hw + Vector3(0, -0.22, 0), hw + Vector3(0, 0.22, 0),
				-hw + Vector3(0, -0.22, 0), hw + Vector3(0, 0.22, 0), -hw + Vector3(0, 0.22, 0)]:
			st.set_color(Color.WHITE)
			st.add_vertex(v)
	st.commit(q)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(0.75, 0.85, 1.0, 0.35)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	q.surface_set_material(0, m)
	p.mesh = q
	p.local_coords = true   # rides along with the ship
	p.amount = 14 + 8 * quality
	p.lifetime = 0.7
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = size * 0.45
	p.emission_ring_inner_radius = size * 0.25
	p.emission_ring_height = 0.1
	p.gravity = Vector3.ZERO
	p.radial_accel_min = -9.0
	p.radial_accel_max = -6.0
	p.particle_flag_align_y = true
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	p.position.y = 0.25
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))   # before the point between them
	fade.add_point(0.3, Color(1, 1, 1, 1))
	p.color_ramp = fade
	return p


# --- shot meets shot, beam-in --------------------------------------------------
## Two shots met in flight, or a spent missile popped: a small warm burst, a
## short starburst of sparks and a tiny light. size 1 = a medium shot.
static func shot_pop(parent: Node, pos: Vector3, size := 1.0) -> void:
	if _headless() or parent == null:
		return
	fireball(parent, pos, 1.6 * size, 0.22, 1.2)
	sparks(parent, pos, 14, 28.0 * size, 0.3, Vector3.ZERO, 180.0, 0.7 * size)
	light_pulse(parent, pos, 25.0 * size, 1.2, 0.25)


## A shot landing on a hull, so the weapon family reads at a glance at
## 200 m (weapons thread / G "combat ok-ish"):
##   laser   = hot scorch: a sharp flash in the shooter's colour, a fan of
##             fast sparks and a molten glint that cools on the plate;
##   cannon  = a punch: short white flash, chips of plating thrown out of
##             the hole along the normal, a puff of dust;
##   missile = a blast: a fireball (rendered flipbook), sparks all round,
##             a light pulse and lingering smoke.
## Bigger for heavier hits; `big` for your own shots. Hull soot/dents are
## HullDamage (the arena adds them).
static func _far_size(at: Node, pos: Vector3) -> float:
	if not at.is_inside_tree():
		return 1.0
	var cam: Camera3D = PhenomenaArt.main_view(at).get("cam")   # the match's view, not the window's own camera behind it
	if cam == null:
		cam = at.get_viewport().get_camera_3d()
	return clampf(cam.global_position.distance_to(pos) * cam.fov / 4200.0, 1.0, 3.0) if cam else 1.0


static func hull_hit(parent: Node, pos: Vector3, normal: Vector3, weapon: String, dmg: float, col: Color, big := 1.0, broke := false) -> void:
	if _headless() or parent == null:
		return
	var wc := weapon_class(weapon) if weapon != "" else ["laser", 1.0]
	var fam: String = wc[0]
	# Sized to the weapon too (vision r4: "a volley should be the biggest
	# thing on screen for its moment"): S 0.8x, M 1x, L 1.3x.
	var k: float = clampf(0.8 + dmg / 150.0, 0.8, 2.6) * big * (1.3 if broke else 1.0) * sqrt(float(wc[1]))
	var n := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var fx := Clarity.damage_fx
	match fam:
		"cannon":
			# Punch: a short white flash, then plating thrown out of the hole
			# and a dark dust cloud that hangs a moment.
			impact_flash(parent, pos + n * 0.6, Color(1.0, 0.93, 0.82), 3.2 * k, 0.16, 0.0)
			if fx:
				chunks(parent, pos + n * 0.5, 4 + int(k * 3.0), 12.0 * k, 0.8 * k, 2.4, _shards())
				sparks(parent, pos, 16, 22.0, 0.65, n, 60.0, 1.6 * _far_size(parent, pos))
				fireball(parent, pos + n * 1.5, minf(2.0 * k, 4.0), 1.3, 0.0, 0.05, n * 3.0, 0.45)
		"missile":
			# Blast: rendered fireball, sparks all round, light, smoke after.
			impact_flash(parent, pos + n * 0.8, col.lerp(Color(1.0, 0.6, 0.25), 0.6), 4.5 * k, 0.3, 0.6)
			flip(parent, pos + n * 1.4, 3.6 * k, 0.8, 0.0, 2.2, n * 4.0)
			light_pulse(parent, pos + n * 3.0, 45.0 * k, 1.8, 0.4)
			if fx:
				sparks(parent, pos, 26, 38.0 * k, 0.5, n, 120.0, 1.4)
				fireball(parent, pos + n * 2.0, minf(2.6 * k, 5.0), 1.8, 0.1, 0.3, n * 3.0, 0.4)
		"firebomb":
			# Bursts low and wide; burning drops fly along the plates and cling.
			var side := n.cross(Vector3.FORWARD if absf(n.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
			impact_flash(parent, pos + n * 0.5, Color(1.0, 0.6, 0.2), 2.6 * big, 0.3, 0.0)
			for q in 5:
				var way := side.rotated(n, TAU * q / 5.0 + randf() * 0.6)
				flip(parent, pos + way * 1.5 * big + n * 0.4, randf_range(1.5, 2.1) * big, randf_range(0.7, 1.0), q * 0.03, 1.9, way * 3.0)
				if fx:
					fireball(parent, pos + way * randf_range(1.6, 3.2) * big + n * 0.25, 0.35 * big, randf_range(1.6, 2.4), 1.2, 0.12)
			if fx:
				sparks(parent, pos, 22, 16.0, 0.9, n, 88.0, 1.6)
		"breachbomb":
			# A hard white crack, plating thrown straight out. No fire at all.
			impact_flash(parent, pos + n * 0.6, Color(0.92, 0.96, 1.0), 4.2 * big, 0.2, 1.6)
			chunks(parent, pos + n * 0.5, 9, 20.0, 1.1 * big, 2.6, _shards())
			if fx:
				chunks(parent, pos + n * 0.4, 8, 30.0, 0.5 * big, 1.6, _shards())
		"ram":
			pass   # TouchFx.gouge draws it: sparks and bent plates, no fire
		"claws":
			# A probe bites into the plating: metal on metal, nothing explodes.
			if fx:
				sparks(parent, pos, 14, 9.0, 0.5, n, 80.0, 1.2)
				chunks(parent, pos + n * 0.3, 4, 7.0, 0.35 * big, 1.4, _shards())
		"switch":
			# Ion and EMP break nothing: a soft glint in the shooter's colour.
			# The ring that shows what went off is ring_wave.
			impact_flash(parent, pos + n * 0.5, col, 1.5 * big, 0.22, 0.0)
		_:
			# Scorch: a sharp flash in the shooter's colour with spikes, a
			# fan of fast sparks, and a molten glint that cools on the plate.
			impact_flash(parent, pos + n * 0.5, col, 3.0 * k, 0.24, 1.0)
			fireball(parent, pos + n * 0.2, 0.55 * k, 1.2, 1.6, 0.05)
			if fx:
				# (along the plate, and thick enough to see from a fighting distance)
				sparks(parent, pos, 18, 30.0, 0.6, n, 82.0, _far_size(parent, pos))


const RING_WAVE := preload("res://assets/shaders/ring_wave.gdshader")


## Rings switch things off. EMP: a cold ring grows to `radius`, the exact reach
## of the switch-off, and stands a moment. Ion (closing): a ring closes in on
## the part that was hit. `pos` is local to `parent`, the ship that was hit.
static func ring_wave(parent: Node, pos: Vector3, radius: float, life: float, closing := false, delay := 0.0) -> void:
	if _headless() or parent == null:
		return
	if _flash_quad == null:
		_flash_quad = QuadMesh.new()
		_flash_quad.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.mesh = _flash_quad
	var m := ShaderMaterial.new()
	m.shader = RING_WAVE
	m.set_shader_parameter("closing", 1.0 if closing else 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = radius
	mi.visible = false
	parent.add_child(mi)
	mi.position = pos
	mi.scale = Vector3.ONE * radius
	var tw := mi.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_callback(mi.show)
	tw.tween_method(func(v: float): m.set_shader_parameter("t", v), 0.0, 1.0, life)
	tw.tween_callback(mi.queue_free)


const WARD_DOME := preload("res://assets/shaders/ward_dome.gdshader")
static var _dome: SphereMesh


## The bomb ward stops a bomb at `pos` (world) on `ship`: a dome of short lines
## lights up over the hull there and rides along with the ship.
static func ward_dome(parent: Node, ship: Node3D, pos: Vector3, col: Color) -> void:
	if _headless() or parent == null:
		return
	if _dome == null:
		_dome = SphereMesh.new()
		_dome.radius = 1.0
		_dome.height = 1.0
		_dome.is_hemisphere = true
		_dome.radial_segments = 32
		_dome.rings = 8
	var c := cell_of(ship)
	var at := ship.to_local(pos)
	var flat := Vector3(at.x, 0.0, at.z)
	var out := (Vector3.UP * 1.2 + (flat.normalized() if flat.length() > 0.1 else Vector3.ZERO)).normalized()
	var mi := MeshInstance3D.new()
	mi.mesh = _dome
	var m := ShaderMaterial.new()
	m.shader = WARD_DOME
	var tint := col.lerp(Color.WHITE, 0.7)   # pale: a guard, not one more blast
	m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ship.add_child(mi)
	mi.basis = Basis(Quaternion(Vector3.UP, out)).scaled(Vector3.ONE * c * 2.6)
	mi.position = at - out * c * 0.6
	var tw := mi.create_tween()
	tw.tween_method(func(v: float): m.set_shader_parameter("t", v), 0.0, 1.0, 1.1)
	tw.tween_callback(mi.queue_free)
	# The bomb goes out like a match: a wink and a puff.
	impact_flash(parent, pos + (ship.global_basis * out) * c * 0.9, Color(0.9, 0.95, 1.0), 1.0, 0.18, 0.0)


const IMPACT_FLASH := preload("res://assets/shaders/impact_flash.gdshader")
static var _flash_quad: QuadMesh


## A hit's flash of light (replaces the old flat fading spheres): white-hot
## core, the shooter's colour round it, short spikes for hull hits. size =
## radius in metres; it stays a few pixels wide far away, more for a bigger hit.
static func impact_flash(parent: Node, pos: Vector3, col: Color, size: float, life := 0.3, spikes := 1.0) -> void:
	if _headless() or parent == null:
		return
	if _flash_quad == null:
		_flash_quad = QuadMesh.new()
		_flash_quad.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.mesh = _flash_quad
	var m := ShaderMaterial.new()
	m.shader = IMPACT_FLASH
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	m.set_shader_parameter("seed", randf() * 50.0)
	m.set_shader_parameter("spikes", spikes)
	m.set_shader_parameter("energy", 2.2 * clampf(col.a, 0.3, 1.0))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = size * 4.0
	parent.add_child(mi)
	mi.global_position = pos
	size *= _flash_share(mi, size)
	mi.scale = Vector3.ONE * size
	var tw := mi.create_tween()
	tw.tween_method(func(v: float):
		m.set_shader_parameter("t", v)
		var dim := _flash_dim(mi, size)
		# a screen-filling burst also swells in gently (no one-frame jump)
		dim *= lerpf(smoothstep(0.0, 0.4, v), 1.0, clampf((dim - 0.12) / 0.88, 0.0, 1.0))
		m.set_shader_parameter("near_dim", dim), 0.0, 1.0, life)
	tw.tween_callback(mi.queue_free)


## How calm the lights must be, 0 .. 1: the slower the frames, the more changes
## between two of them, so below about 30 a second flashes are smaller and near
## streaks dimmer (vision 25 Dec: under 3 % of the view at once on every
## computer). It follows slowly, so one late frame dims nothing.
static var calm := 0.0

static func pace(delta: float) -> void:
	var now := move_toward(calm, smoothstep(1.0 / 45.0, 1.0 / 28.0, delta), delta * 2.0)
	if now != calm:
		calm = now
		RenderingServer.global_shader_parameter_set("lc_calm", calm)


## A volley's flashes share the view (vision 24 Dec: five cannon hits at once on
## a near hull lit 8 % of it, the limit is 3): one alone may be large, those that
## land beside it are small. Returns the part of its radius this one gets.
const FLASH_ONE := 0.02      # the most one takes: (radius / half the view)^2
const FLASH_ROOM := 0.012    # what those after it have between them
static var _flashes: Array = []   # those alight: [node, its share]

static func _flash_share(mi: Node3D, size: float) -> float:
	var c := _cover(mi, size)
	var want := c * c
	if want < 0.0005:
		return 1.0   # far away: a few pixels, and it is what marks the hit
	_flashes = _flashes.filter(func(f): return is_instance_valid(f[0]))
	var used := 0.0
	for f in _flashes:
		used += f[1]
	var give := 1.0 - 0.6 * calm
	var got := minf(want, FLASH_ONE * give if used == 0.0 else maxf((FLASH_ROOM * give - used) * 0.5, want * 0.05 * give))
	_flashes.append([mi, got])
	return sqrt(got / want)


## 1 normally; down to 0.05 when a burst of radius `size` would cover most of
## the view of the camera that draws the match (never a white-out).
static func _flash_dim(mi: Node3D, size: float) -> float:
	return lerpf(1.0, 0.12, smoothstep(0.25, 0.9, _cover(mi, size)))


## Radius of a burst over half the height of the view that draws the match.
static func _cover(mi: Node3D, size: float) -> float:
	if not is_instance_valid(mi) or not mi.is_inside_tree():
		return 0.0
	var cam: Camera3D = PhenomenaArt.main_view(mi).get("cam")
	if cam == null:
		cam = mi.get_viewport().get_camera_3d()
	if cam == null:
		return 0.0
	var d := maxf(cam.global_position.distance_to(mi.global_position), 0.1)
	return size / (d * tan(deg_to_rad(cam.fov) * 0.5))


const BEAM_IN_SHADER := preload("res://assets/shaders/beam_in.gdshader")

## Teleport / boarding arrival (or departure): a column of pale cyan light
## that rises and thins, with sparkles, over `life` seconds. Never a combat colour.
static func beam_in(parent: Node, pos: Vector3, height := 3.0, life := 1.2) -> void:
	if _headless() or parent == null:
		return
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.55
	c.bottom_radius = 0.7
	c.height = height
	c.cap_top = false
	c.cap_bottom = false
	c.radial_segments = 16
	mi.mesh = c
	var m := ShaderMaterial.new()
	m.shader = BEAM_IN_SHADER
	m.set_shader_parameter("progress", 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos + Vector3(0, height * 0.5, 0)
	parent.add_child(mi)
	var tw := parent.create_tween()
	tw.tween_method(func(v: float): m.set_shader_parameter("progress", v), 0.0, 1.0, life)
	tw.tween_callback(mi.queue_free)
	var p := CPUParticles3D.new()
	p.mesh = _ball()
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.1
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pm.albedo_color = Color(0.7, 0.95, 1.0)
	p.material_override = pm
	p.one_shot = true
	p.amount = 40
	p.lifetime = life
	p.explosiveness = 0.3
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	p.emission_sphere_radius = 0.6
	p.direction = Vector3.UP
	p.spread = 15.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = height * 0.6
	p.initial_velocity_max = height * 1.2
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	parent.get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)
	light_pulse(parent, pos + Vector3(0, height * 0.5, 0), height * 3.0, 1.0, life)


# --- tractor / collector beams ---------------------------------------------------
const TRACTOR_SHADER := preload("res://assets/shaders/tractor.gdshader")
static var _tractor_mesh: CylinderMesh


## A pale tractor ribbon (collector pulling a pickup). Place it with
## ArtFx.tractor_set(beam, from, to) every frame; free it when done.
static func tractor_beam(width := 0.9) -> Node3D:
	if _tractor_mesh == null:
		_tractor_mesh = CylinderMesh.new()
		_tractor_mesh.top_radius = 0.5
		_tractor_mesh.bottom_radius = 0.5
		_tractor_mesh.height = 1.0
		_tractor_mesh.radial_segments = 10
		_tractor_mesh.rings = 1
		_tractor_mesh.cap_top = false
		_tractor_mesh.cap_bottom = false
	var root := Node3D.new()
	root.name = "TractorBeam"
	var mi := MeshInstance3D.new()
	mi.mesh = _tractor_mesh
	mi.rotation.x = PI / 2.0        # cylinder top (UV 0) at the origin = the ship end
	mi.position.z = -0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = TRACTOR_SHADER
	mi.material_override = m
	root.add_child(mi)
	root.set_meta("mi", mi)
	root.set_meta("mat", m)
	root.set_meta("width", width)
	return root


## Stretch a beam from `from` (the collector) to `to` (the pickup), world space.
static func tractor_set(beam: Node3D, from: Vector3, to: Vector3) -> void:
	var d := to - from
	var l := d.length()
	if l < 0.05:
		beam.visible = false
		return
	beam.visible = true
	beam.global_position = from
	var up := Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT
	beam.look_at(to, up)
	var w: float = beam.get_meta("width")
	var mi: Node3D = beam.get_meta("mi")
	mi.scale = Vector3(w, l, w)   # mesh Y = beam length (rotated)
	mi.position.z = -l * 0.5
	(beam.get_meta("mat") as ShaderMaterial).set_shader_parameter("length_m", l)

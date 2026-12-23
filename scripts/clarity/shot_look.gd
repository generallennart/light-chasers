extends RefCounted
class_name ShotLook
## Projectile visuals per weapon "look" (weapons thread: bolt, shell, missile,
## flak). Shape says the WEAPON, colour says WHO fired (arena.shot_color),
## size says how heavy (the weapon's "size" entry, L clearly bigger).
## In the projectile node's space +Y points BACKWARDS (see
## CombatArena._step_projectile_visuals), so noses sit at -Y.
## Laptop budget: unshaded, few segments, meshes and materials cached.

static var _mesh_cache := {}
static var _mat_cache := {}


static func _capsule(r: float, h: float, seg := 8) -> Mesh:
	var key := "c%.2f_%.2f_%d" % [r, h, seg]
	if not _mesh_cache.has(key):
		var m := CapsuleMesh.new()
		m.radius = r
		m.height = maxf(h, r * 2.0)
		m.radial_segments = seg
		m.rings = 2
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _cyl(top: float, bottom: float, h: float, seg := 8) -> Mesh:
	var key := "y%.2f_%.2f_%.2f_%d" % [top, bottom, h, seg]
	if not _mesh_cache.has(key):
		var m := CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = h
		m.radial_segments = seg
		m.rings = 1
		_mesh_cache[key] = m
	return _mesh_cache[key]


## A bolt shape along Y: pointed nose (at -Y), full width for most of its
## length, long soft taper to the tail; vertex alpha fades the tail.
static func _spindle(r: float, h: float, seg := 8) -> Mesh:
	var key := "s%.2f_%.2f_%d" % [r, h, seg]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	# (position along the bolt 0 = nose .. 1 = tail, radius factor, alpha)
	var prof := [[0.0, 0.0, 1.0], [0.06, 0.85, 1.0], [0.14, 1.0, 1.0], [0.6, 0.9, 0.9], [1.0, 0.0, 0.0]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in prof.size() - 1:
		var a: Array = prof[p]
		var b: Array = prof[p + 1]
		var ya: float = -h * 0.5 + h * a[0]
		var yb: float = -h * 0.5 + h * b[0]
		for i in seg:
			var t0 := TAU * i / seg
			var t1 := TAU * (i + 1) / seg
			var pts := [Vector3(cos(t0) * r * a[1], ya, sin(t0) * r * a[1]), Vector3(cos(t1) * r * a[1], ya, sin(t1) * r * a[1]),
				Vector3(cos(t1) * r * b[1], yb, sin(t1) * r * b[1]), Vector3(cos(t0) * r * b[1], yb, sin(t0) * r * b[1])]
			var ns := [Vector3(cos(t0), 0, sin(t0)), Vector3(cos(t1), 0, sin(t1)), Vector3(cos(t1), 0, sin(t1)), Vector3(cos(t0), 0, sin(t0))]
			var al := [a[2], a[2], b[2], b[2]]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_color(Color(1, 1, 1, al[idx]))
				st.set_normal(ns[idx])
				st.add_vertex(pts[idx])
	var m := st.commit()
	_mesh_cache[key] = m
	return m


static func _box(size: Vector3) -> Mesh:
	var key := "b%.2f_%.2f_%.2f" % [size.x, size.y, size.z]
	if not _mesh_cache.has(key):
		var m := BoxMesh.new()
		m.size = size
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _glow(col: Color, energy: float, alpha := 1.0) -> StandardMaterial3D:
	var key := "%s_%.1f_%.2f" % [col.to_html(), energy, alpha]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(col, alpha)
		if alpha < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = energy
		# Near-lens fade (gun POV: shots leaving your barrel never fill the screen).
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		m.distance_fade_min_distance = 1.5
		m.distance_fade_max_distance = 7.0
		_mat_cache[key] = m
	return _mat_cache[key]


static func _bolt_glow(col: Color, energy: float, falloff := 1.6, radius := 0.0, min_px := 0.0) -> ShaderMaterial:
	var key := "bolt_%s_%.1f_%.1f_%.2f_%.1f" % [col.to_html(), energy, falloff, radius, min_px]
	if not _mat_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/bolt_glow.gdshader")
		m.set_shader_parameter("color", col)
		m.set_shader_parameter("energy", energy)
		m.set_shader_parameter("falloff", falloff)
		m.set_shader_parameter("radius", radius)
		m.set_shader_parameter("min_px", min_px)
		_mat_cache[key] = m
	return _mat_cache[key]


static func _ball(r: float) -> Mesh:
	var key := "ball_%.3f" % r
	if not _mesh_cache.has(key):
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2.0
		m.radial_segments = 24
		m.rings = 12
		_mesh_cache[key] = m
	return _mesh_cache[key]


## A solid mark at least min_px across at any distance (span = its true width).
static func _far_mark(col: Color, span: float, min_px: float) -> ShaderMaterial:
	var key := "far_%s_%.2f_%.0f" % [col.to_html(), span, min_px]
	if not _mat_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/far_mark.gdshader")
		m.set_shader_parameter("color", col)
		m.set_shader_parameter("span", span)
		m.set_shader_parameter("min_px", min_px)
		_mat_cache[key] = m
	return _mat_cache[key]


## Cannonball iron: dark, lit, with a faint ember glow in the shooter's colour.
const IRON := preload("res://assets/shaders/iron_ball.gdshader")
static func _iron(col: Color) -> Material:
	var key := "iron_" + col.to_html()
	if not _mat_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = IRON
		# Heat in the shooter's colour, kept warm so it reads as hot metal.
		var c := col.lerp(Color(1.0, 0.5, 0.18), 0.55)
		m.set_shader_parameter("hot", Vector3(c.r, c.g, c.b))
		_mat_cache[key] = m
	return _mat_cache[key]


static func _body(col: Color) -> StandardMaterial3D:
	var key := "body_" + col.to_html()
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("3a3f48").lerp(col, 0.15)
		m.roughness = 0.6
		m.metallic = 0.4
		_mat_cache[key] = m
	return _mat_cache[key]


static func _part(parent: Node3D, mesh: Mesh, mat: Material, y: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = Vector3(0, y, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## The projectile node: a MeshInstance3D (callers type it so) whose own mesh
## is the main shape; extra parts are children.
static func make(weapon: String, col: Color, big: float, dense := false) -> MeshInstance3D:
	var w: Dictionary = Defs.WEAPONS.get(weapon, {})
	var look: String = w.get("look", _guess(weapon))
	var sz: Array = w.get("size", [])
	var k := big * Clarity.FX * 0.7 * sqrt(Unit.CELL / 3.0)   # thinner with smaller cells, kept readable
	var root := MeshInstance3D.new()
	root.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hot := col.lerp(Color.WHITE, 0.65)
	if dense:
		# Dense shell (fabricator): a black dart with a bright cross of fins and
		# a double wake, two long thin lines side by side. The normal shell is
		# a round ball with one short fat tail. The cross tells it apart head
		# on, the double line from the side, both without colour and at 150 m
		# (vision: two pale dots are not enough for the crew under fire).
		var dr: float = maxf((sz[0] if sz else 0.3) * k, 0.42) * 0.75
		root.mesh = _spindle(dr * 1.1, dr * 13.0, 10)
		root.material_override = _iron(col)
		_part(root, _spindle(dr * 0.8, dr * 4.0, 10), _glow(Color.WHITE, 3.0), -dr * 6.4)
		var pale := col.lerp(Color.WHITE, 0.45)
		for a in 2:
			var fin := _part(root, _box(Vector3(dr * 8.0, dr * 1.4, dr * 0.6)), _far_mark(pale, dr * 8.0, 17.0), dr * 5.0)
			fin.rotation.y = a * PI / 2.0
			for side in [-1.0, 1.0]:
				# Wakes from all four fin tips: two of them show from any side.
				var wake := _part(root, _spindle(dr * 0.4, dr * 70.0, 8), _bolt_glow(pale, 1.1, 1.0, dr * 0.4, 1.8), dr * 40.0)
				wake.position += Vector3(side * dr * 3.8, 0, 0).rotated(Vector3.UP, a * PI / 2.0)
		root.set_meta("look", "dense")
		root.set_meta("col", col)
		return root
	match look:
		"bolt":
			# Laser (Star Wars bolt): a long thin white-hot core inside a soft
			# additive glow in the shooter's colour, pointed at both ends.
			# Length follows the bolt's speed (~0.085 s of flight), so it
			# streaks even seen from behind.
			# True size (G 2026-12-10 20:46: combat "ok-ish"; ships read huge next to the world and
			# bolts "ok-ish" as planks): a slim bolt, ~15:1, soft from its
			# white core out to the shooter's colour with no hard silhouette.
			# Far away the shader keeps it a couple of pixels wide.
			var kb := big * 1.6 * sqrt(Unit.CELL / 3.0)
			var r: float = (sz[0] if sz else 0.14) * kb
			var spd: float = float(w.get("speed", 300.0))
			var h: float = maxf((sz[1] if sz else 6.0) * kb * 0.5, spd * 0.018 * big)
			var halo := Color.from_hsv(col.h, maxf(col.s, 0.55), col.v)
			# Streak shapes (pointed nose, tail fading out), never a tube:
			# seen big in the target window a capsule read as a white plank.
			root.mesh = _spindle(r * 2.4, h * 1.25, 12)
			root.material_override = _bolt_glow(halo, 0.75, 2.2, r * 2.4, 4.5)
			_part(root, _spindle(r * 1.15, h * 1.05, 12), _bolt_glow(col.lerp(Color.WHITE, 0.25), 1.1, 1.1, r * 1.15, 2.6), 0.0)
			# White-hot core near the nose, soft too.
			_part(root, _capsule(r * 0.45, h * 0.6, 10), _bolt_glow(col.lerp(Color.WHITE, 0.85), 2.2, 0.35, r * 0.45, 1.4), -h * 0.12)
		"meteor":
			# Meteor-field rock: art's sculpted stone (WorldArt.meteor_rock),
			# never a team colour. No glowing trail: up close an additive
			# streak swamped the screen (2026-12-10 screenshot).
			var r: float = 2.2 + randf() * 1.6
			root.add_child(WorldArt.meteor_rock(r, randi()))
		"shell":
			# Cannon (G 2026-12-10: "bullets should look like bullets, like huge
			# cannonballs"): a dark iron ball, heat-glowing at the front, with a
			# short smoky tracer in the shooter's colour behind it.
			var r: float = (sz[0] if sz else 0.3) * k * 1.5   # G: shots "a bit massive"
			root.mesh = _ball(r)
			root.material_override = _iron(col)
			_part(root, _spindle(r * 0.8, r * 7.0, 12), _bolt_glow(col, 0.8), r * 3.6)
		"missile":
			# Missile: a solid body (lit, so it reads as an object) with a
			# glowing nose and band in the shooter's colour; ArtFx adds exhaust.
			# Smaller than before (G 2026-12-10: rockets read too big).
			var r: float = (sz[0] if sz else 0.24) * k * 0.95
			var h: float = (sz[1] if sz else 1.8) * k * 0.95
			root.mesh = _cyl(r, r, h, 8)
			# Soft halo so a missile still reads at range (PD needs to see it).
			_part(root, _capsule(r * 2.0, h * 1.3, 6), _glow(col, 1.4, 0.22), 0.0)
			root.material_override = _body(col)
			_part(root, _cyl(0.0, r, r * 2.2, 8), _glow(hot, 3.0), -h * 0.5 - r * 1.1)
			_part(root, _cyl(r * 1.08, r * 1.08, h * 0.16, 8), _glow(col, 2.5), h * 0.18)
			# Fins: two thin crossed plates at the tail.
			for a in 2:
				var fin := _part(root, _box(Vector3(r * 4.2, h * 0.22, r * 0.25)), _body(col), h * 0.42)
				fin.rotation.y = a * PI / 2.0
		"flak":
			# Flak: a small bright pellet; the burst is the impact flash.
			var r: float = (sz[0] if sz else 0.22) * k
			root.mesh = _capsule(r, r * 2.0, 6)
			root.material_override = _glow(hot, 4.0)
			_part(root, _capsule(r * 2.0, r * 4.0, 6), _glow(col, 2.0, 0.4), 0.0)
		_:
			var r: float = (sz[0] if sz else 0.2) * k
			var h: float = (sz[1] if sz else 2.0) * k
			root.mesh = _capsule(r, h, 6)
			root.material_override = _glow(col, 4.0)
	root.set_meta("look", look)
	root.set_meta("col", col)
	return root


static func _guess(weapon: String) -> String:
	if "laser" in weapon:
		return "bolt"
	if "cannon" in weapon or "flak" in weapon:
		return "shell"
	if "rocket" in weapon or "missile" in weapon:
		return "missile"
	return "bolt"

extends RefCounted
class_name ShotLook
## Projectile visuals per weapon "look" (weapons thread: bolt, shell, missile,
## flak). Shape says the WEAPON, colour says WHO fired (arena.shot_color),
## size says how heavy (the weapon's "size" entry, L clearly bigger).
## In the projectile node's space +Y points BACKWARDS (see
## CombatArena._step_projectile_visuals), so noses sit at -Y.
## Laptop budget: unshaded, few segments, meshes and materials cached.
## Families: rings switch things off ("ion", "emp", "stun_emp"), balls
## get inside ("firebomb", "breachbomb"), claws hold on ("probe", "probe2").

const ION_PX := 9.0    # smallest width on a screen 720 pixels high
const EMP_PX := 18.0
const BOMB_PX := 16.0
const RIM_DARK := 0.75  # how dark the rim round a shot is
const SOLID := 0.8     # these shapes are full, so they need less size than a streak

static var _mesh_cache := {}
static var _mat_cache := {}


const BOLT_GLOW := preload("res://assets/shaders/bolt_glow.gdshader")
const SHOT_RIM := preload("res://assets/shaders/shot_rim.gdshader")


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


## A shape turned round the flight line, all in one mesh (shot_solid.gdshader).
## outlines: [[[radius, y], ...], glow, heat, closed, gaps], nose first.
static func _turned(key: String, outlines: Array, spokes := [], seg := 24, spikes := []) -> Mesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for o: Array in outlines:
		var pts: Array = o[0]
		var last := pts.size() if o[3] else pts.size() - 1
		var lit := Color(o[1], o[2], 0.0)
		var gaps: bool = o.size() > 4 and o[4]
		for p in last:
			var a := Vector2(pts[p][0], pts[p][1])
			var b := Vector2(pts[(p + 1) % pts.size()][0], pts[(p + 1) % pts.size()][1])
			var out := Vector2(b.y - a.y, a.x - b.x).normalized()
			for i in seg:
				# Gaps: three lit arcs on a dark hoop.
				st.set_color(Color.BLACK if gaps and i % 8 < 3 else lit)
				var r0 := Vector3(cos(TAU * i / seg), 0, sin(TAU * i / seg))
				var r1 := Vector3(cos(TAU * (i + 1) / seg), 0, sin(TAU * (i + 1) / seg))
				for c: Array in [[r0, a], [r1, b], [r0, b], [r0, a], [r1, a], [r1, b]]:
					var way: Vector3 = c[0]
					st.set_normal(way * out.x + Vector3.UP * out.y)
					st.add_vertex(way * c[1].x + Vector3.UP * c[1].y)
	# Spokes: [inner radius, outer radius, y, half width], four of each.
	st.set_color(Color(0.0, 0.0, 0.0))
	for s: Array in spokes:
		for q in 4:
			var way := Vector3(cos(TAU * q / 4), 0, sin(TAU * q / 4))
			var side := way.cross(Vector3.UP)
			for f: Vector3 in [Vector3.UP, side, Vector3.DOWN, -side]:
				var w := f.cross(way) * float(s[3])
				var mid := Vector3.UP * float(s[2]) + f * float(s[3])
				st.set_normal(f)
				for c: Array in [[s[0], -1], [s[1], 1], [s[1], -1], [s[0], -1], [s[0], 1], [s[1], 1]]:
					st.add_vertex(mid + way * float(c[0]) + w * float(c[1]))
	# Spikes: [way, foot radius, tip radius, half width].
	for s: Array in spikes:
		var way: Vector3 = s[0]
		var u := way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
		var v := way.cross(u)
		for q in 4:
			var a := (u * cos(TAU * q / 4) + v * sin(TAU * q / 4)) * float(s[3])
			var b := (u * cos(TAU * (q + 1) / 4) + v * sin(TAU * (q + 1) / 4)) * float(s[3])
			st.set_normal((a + b).normalized())
			st.set_color(Color(0.0, 0.0, 0.0))
			st.add_vertex(way * float(s[1]) + a)
			st.set_color(Color(1.0, 0.3, 0.0))
			st.add_vertex(way * float(s[2]))
			st.set_color(Color(0.0, 0.0, 0.0))
			st.add_vertex(way * float(s[1]) + b)
	var m := st.commit()
	_mesh_cache[key] = m
	return m


## A hacking probe (claws hold on): a dark body, four claws and a small lamp at
## each end. Flying it reaches forward (-Y) with its claws open; gripping, its
## claw tips lie on y = 0 and the body stands off the plating.
static func probe_mesh(u: float, heavy: bool, gripping: bool) -> Mesh:
	var key := "probe_%.2f_%s_%s" % [u, heavy, gripping]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var up := 1.55 if gripping else 0.0
	var turned := func(pts: Array) -> Array:
		return pts.map(func(p: Array) -> Array: return [p[0] * u, (p[1] + up) * u])
	var body := [turned.call([[0.42, -1.1], [0.62, -0.7], [0.62, 0.6], [0.45, 1.0]]), 0.0, 0.0, false]
	var tail := [turned.call([[0.45, 1.0], [0.36, 1.28], [0.0, 1.4]]), 1.0, 0.8, false]
	var nose := [turned.call([[0.0, -1.35], [0.3, -1.25], [0.42, -1.1]]), 1.0, 0.8, false]
	var base := _turned(key + "_body", [body, tail, nose], [], 16)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(base, 0, Transform3D.IDENTITY)
	var dark := Color(0.0, 0.0, 0.0)
	for q in 4:
		var way := Vector3(cos(TAU * (q + 0.5) / 4), 0, sin(TAU * (q + 0.5) / 4))
		var line := [[0.5, -0.3, 0.2], [1.75, 0.15, 0.22], [1.6, -1.55, 0.09]] if gripping else [[0.5, -0.5, 0.2], [1.5, -1.0, 0.22], [1.3, -2.2, 0.08]]
		for k in 2:
			var a: Array = line[k]
			var b: Array = line[k + 1]
			_bar(st, (way * a[0] + Vector3.UP * (a[1] + up)) * u, (way * b[0] + Vector3.UP * (b[1] + up)) * u, a[2] * u, b[2] * u, dark)
		if heavy:   # armour plates between the claws
			var flat := Vector3(cos(TAU * q / 4), 0, sin(TAU * q / 4)) * 0.95
			_bar(st, (flat + Vector3.UP * (-0.75 + up)) * u, (flat + Vector3.UP * (0.75 + up)) * u, 0.42 * u, 0.42 * u, dark)
	var m := st.commit()
	_mesh_cache[key] = m
	return m


## A square bar from a to b, half as wide as w0 at a and w1 at b.
static func _bar(st: SurfaceTool, a: Vector3, b: Vector3, w0: float, w1: float, col: Color) -> void:
	var way := (b - a).normalized()
	var u := way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := way.cross(u)
	st.set_color(col)
	for q in 4:
		var n0 := u * cos(TAU * q / 4) + v * sin(TAU * q / 4)
		var n1 := u * cos(TAU * (q + 1) / 4) + v * sin(TAU * (q + 1) / 4)
		st.set_normal((n0 + n1).normalized())
		for c: Vector3 in [a + n0 * w0, b + n0 * w1, b + n1 * w1, a + n0 * w0, b + n1 * w1, a + n1 * w0]:
			st.add_vertex(c)
		st.set_normal(way)
		for c: Vector3 in [b, b + n1 * w1, b + n0 * w1]:
			st.add_vertex(c)


static func _globe(r: float) -> Array:
	var pts := []
	for i in 9:
		pts.append([sin(PI * i / 8) * r, -cos(PI * i / 8) * r])
	return [pts, 0.0, 0.0, false]


## The outline of a hoop of radius r and thickness 2 * tube, at height y.
static func _hoop(r: float, tube: float, y: float, glow := 1.0, heat := 1.0) -> Array:
	var pts := []
	for i in 8:
		pts.append([r + cos(TAU * i / 8) * tube, y + sin(TAU * i / 8) * tube])
	return [pts, glow, heat, true]


static func _solid(col: Color, energy: float, reach: float, min_px: float, spin := 0.0, tumble := 0.0) -> ShaderMaterial:
	var key := "solid_%s_%.1f_%.2f_%.0f_%.2f_%.2f" % [col.to_html(), energy, reach, min_px, spin, tumble]
	if not _mat_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/shot_solid.gdshader")
		m.set_shader_parameter("color", col)
		m.set_shader_parameter("energy", energy)
		m.set_shader_parameter("reach", reach)
		m.set_shader_parameter("min_px", min_px)
		m.set_shader_parameter("spin", spin)
		m.set_shader_parameter("tumble", tumble)
		_mat_cache[key] = m
	return _mat_cache[key]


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
		m.shader = BOLT_GLOW
		m.set_shader_parameter("color", col)
		m.set_shader_parameter("energy", energy)
		m.set_shader_parameter("falloff", falloff)
		m.set_shader_parameter("radius", radius)
		m.set_shader_parameter("min_px", min_px)
		_mat_cache[key] = m
	return _mat_cache[key]


## A thin dark rim round a shot's light, from y0 to y1 on its flight line and
## `width` metres to each side: without it the shot is lost in front of a pale world.
static func _rim(root: MeshInstance3D, y0: float, y1: float, width: float, min_px: float, rim_px: float) -> void:
	var key := "rim_%.2f_%.2f_%.2f_%.1f_%.1f" % [y0, y1, width, min_px, rim_px]
	if not _mat_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = SHOT_RIM
		m.set_shader_parameter("from_y", y0)
		m.set_shader_parameter("to_y", y1)
		m.set_shader_parameter("width", width)
		m.set_shader_parameter("min_px", min_px)
		m.set_shader_parameter("rim_px", rim_px)
		m.set_shader_parameter("dark", RIM_DARK)
		_mat_cache[key] = m
	if not _mesh_cache.has("rim"):
		var q := QuadMesh.new()
		q.size = Vector2(2, 2)
		_mesh_cache["rim"] = q
	_part(root, _mesh_cache["rim"], _mat_cache[key], 0.0).extra_cull_margin = absf(y0) + absf(y1) + 20.0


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


## A stopped shot's streaks go dark: k = 1 as in flight, 0 gone. The paints are
## shared by all shots of a kind, so this one gets its own for its last moment.
static func dim(m: MeshInstance3D, k: float) -> void:
	if not m.has_meta("streaks"):
		var all: Array = []
		for g: MeshInstance3D in [m] + m.find_children("*", "MeshInstance3D", true, false):
			var sm := g.material_override as ShaderMaterial
			var what: String = {BOLT_GLOW: "energy", SHOT_RIM: "dark"}.get(sm.shader, "") if sm else ""
			if what != "":
				var own: ShaderMaterial = sm.duplicate()
				g.material_override = own
				all.append([own, float(sm.get_shader_parameter(what)), what])
		m.set_meta("streaks", all)
	for s: Array in m.get_meta("streaks"):
		s[0].set_shader_parameter(s[2], s[1] * k)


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
			root.set_meta("bolt", true)
			root.mesh = _spindle(r * 2.4, h * 1.25, 12)
			root.material_override = _bolt_glow(halo, 0.6, 2.2, r * 2.4, 4.5)
			_part(root, _spindle(r * 1.15, h * 1.05, 12), _bolt_glow(col.lerp(Color.WHITE, 0.25), 1.1, 1.1, r * 1.15, 2.6), 0.0)
			# White-hot core near the nose, soft too.
			_part(root, _capsule(r * 0.45, h * 0.6, 10), _bolt_glow(col.lerp(Color.WHITE, 0.85), 2.2, 0.35, r * 0.45, 1.4), -h * 0.12)
			_rim(root, -h * 0.55, h * 0.55, r * 0.9, 1.7, 1.3)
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
			_part(root, _spindle(r * 0.8, r * 7.0, 12), _bolt_glow(col, 0.8, 1.6, r * 0.8, 3.0), r * 3.6)
			_rim(root, -r * 0.3, r * 1.5, r * 0.9, 1.0, 1.7)   # far away a solid dark ball with its pale tail
		"missile":
			# Missile: a solid body (lit, so it reads as an object) with a
			# glowing nose and band in the shooter's colour; ArtFx adds exhaust.
			# Smaller than before (G 2026-12-10: rockets read too big).
			var r: float = (sz[0] if sz else 0.24) * k * 0.95
			var h: float = (sz[1] if sz else 1.8) * k * 0.95
			root.mesh = _cyl(r, r, h, 8)
			# Soft halo so a missile still reads at range (PD needs to see it).
			_part(root, _capsule(r * 2.0, h * 1.3, 6), _glow(col, 1.4, 0.22), 0.0)
			_rim(root, -h * 0.5 - r * 2.2, h * 1.5, r * 1.3, 0.6, 2.4)   # small far away: a dark body, a laser is a ring of light
			root.material_override = _body(col)
			_part(root, _cyl(0.0, r, r * 2.2, 8), _glow(hot, 3.0), -h * 0.5 - r * 1.1)
			_part(root, _cyl(r * 1.08, r * 1.08, h * 0.16, 8), _glow(col, 2.5), h * 0.18)
			# Fins: two thin crossed plates at the tail.
			for a in 2:
				var fin := _part(root, _box(Vector3(r * 4.2, h * 0.22, r * 0.25)), _body(col), h * 0.42)
				fin.rotation.y = a * PI / 2.0
		"warhead":
			WarheadArt.shot(root, col)
		"strange":
			_strange(root, col)
		"flak":
			# Flak: a small bright pellet; the burst is the impact flash.
			var r: float = (sz[0] if sz else 0.22) * k
			root.mesh = _capsule(r, r * 2.0, 6)
			root.material_override = _glow(hot, 4.0)
			_part(root, _capsule(r * 2.0, r * 4.0, 6), _glow(col, 2.0, 0.4), 0.0)
		"ion":
			# Ion pulse: two bare hoops, one behind the other, flat side first.
			var u: float = sz[0] * k * SOLID
			root.mesh = _turned("ion_%.2f" % u, [_hoop(u * 2.1, u * 0.3, -u * 1.3), _hoop(u * 1.5, u * 0.24, u * 1.3)])
			root.material_override = _solid(col, 1.25, u * 2.4, ION_PX)
			root.extra_cull_margin = 20.0
		"firebomb":
			# A round ball, both ends glowing, a dark belt between them, tumbling.
			# Filled from every side: never a ring, rings are the EMP family.
			var u: float = sz[0] * k * SOLID
			var ends := []
			for way in [-1.0, 1.0]:
				var cap := []
				for q in 5:
					cap.append([sin(PI * 0.065 * q) * u * 1.2, way * cos(PI * 0.065 * q) * u * 1.2])
				if way > 0.0:
					cap.reverse()
				ends.append([cap, 0.9, 0.3, false])
			root.mesh = _turned("firebomb_%.2f" % u, [_globe(u * 1.15)] + ends)
			root.material_override = _solid(col, 1.3, u * 1.3, BOMB_PX, 0.0, 0.35)
			root.extra_cull_margin = 20.0
		"breachbomb":
			# A dark ball with spikes; only their tips glow.
			var u: float = sz[0] * k * SOLID
			var points := []
			for a: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
				points.append([a, u * 0.7, u * 2.0, u * 0.36])
			for q in 8:
				points.append([Vector3(1 if q & 1 else -1, 1 if q & 2 else -1, 1 if q & 4 else -1).normalized(), u * 0.7, u * 1.7, u * 0.3])
			root.mesh = _turned("breachbomb_%.2f" % u, [_globe(u)], [], 16, points)
			root.material_override = _solid(col, 1.3, u * 2.0, BOMB_PX + 3.0, 0.4)
			root.extra_cull_margin = 20.0
		"probe", "probe2":
			# Claws hold on: a dark thing with four open claws, plainly solid.
			var u: float = sz[0] * k * SOLID * 1.6
			root.mesh = probe_mesh(u, look == "probe2", false)
			root.material_override = _solid(col, 1.3, u * 1.8, BOMB_PX + (3.0 if look == "probe2" else 0.0), 0.12)
			root.extra_cull_margin = 20.0
		"emp", "stun_emp":
			# EMP: a dark torpedo carried inside one wide hoop; the stun EMP is
			# longer and has two. No flame: it is slow and you can shoot it.
			var u: float = sz[0] * k * SOLID
			var two := look == "stun_emp"
			var h := u * (2.4 if two else 1.7)
			var body := [[[0.0, -h - u * 0.6], [u * 0.36, -h], [u * 0.6, -h + u * 0.7], [u * 0.6, h - u * 0.5], [u * 0.4, h]], 0.0, 0.0, false]
			var tail := [[[u * 0.4, h], [u * 0.3, h + u * 0.25], [0.0, h + u * 0.25]], 1.0, 0.6, false]
			var shape := [body, tail]
			var arms := []
			for y: float in ([-u * 1.35, u * 1.35] if two else [0.0]):
				var r := u * (1.35 if y < 0.0 else 1.9)
				# Three lit arcs, not a closed circle: from behind a whole ring
				# looks just like the aim mark of the HUD.
				shape.append(_hoop(r, u * 0.27, y) + [true])
				arms.append([u * 0.5, r, y, u * 0.1])
			root.mesh = _turned("%s_%.2f" % [look, u], shape, arms)
			root.material_override = _solid(col, 1.25, u * 2.1, EMP_PX, 0.3)
			root.extra_cull_margin = 20.0
		_:
			var r: float = (sz[0] if sz else 0.2) * k
			var h: float = (sz[1] if sz else 2.0) * k
			root.mesh = _capsule(r, h, 6)
			root.material_override = _glow(col, 4.0)
	root.set_meta("look", look)
	root.set_meta("col", col)
	return root


## The strange warhead under way: the very round that lay in the launcher (Art,
## ROUND_ABOARD), near-black and split by white cracks, with the same sign over it
## from afar. Who fired it shows in the band, the flame and the tips of the sign.
const STRANGE_LONG := 5.0     # m
const STRANGE_SIGN := 9.0     # m across
const STRANGE_PX := 22.0      # and never smaller than this on a screen 720 high: it erases a whole ship


static func _strange(root: MeshInstance3D, col: Color) -> void:
	root.mesh = _cyl(0.1, 0.1, STRANGE_LONG, 6)   # an axle through it: the arena reads the length off this mesh
	root.material_override = Art.round_material()
	var scale := STRANGE_LONG / 2.44
	var round := _part(root, Art.meshes("strange_round").glow, Art.round_material(), 0.0)
	# From its place in the cradle (make_parts.py ROUND_AT, ROUND_LEAN) to the flight line, nose at -Y.
	round.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0).scaled(Vector3.ONE * scale), Vector3(0, 0.1 * scale, 0)) \
		* Transform3D(Basis(Vector3.RIGHT, 0.13), Vector3(0, 0.2, 0)).affine_inverse()
	_part(root, _cyl(0.31 * scale, 0.31 * scale, 0.34 * scale, 12), _glow(col, 2.2), 0.42 * scale)
	var key := "strange_sign_" + col.to_html()
	if not _mat_cache.has(key):
		var m: ShaderMaterial = Art.round_sign().duplicate()
		m.set_shader_parameter("near", 40.0)
		m.set_shader_parameter("whole", 70.0)
		m.set_shader_parameter("least", STRANGE_PX)
		m.set_shader_parameter("tips", Vector3(col.r, col.g, col.b))
		_mat_cache[key] = m
	var card := _part(root, _card(), _mat_cache[key], 0.0)
	card.scale = Vector3.ONE * STRANGE_SIGN
	card.extra_cull_margin = 60.0
	card.visibility_range_begin = 38.0


static func _card() -> Mesh:
	if not _mesh_cache.has("card"):
		var m := QuadMesh.new()
		m.size = Vector2.ONE
		_mesh_cache["card"] = m
	return _mesh_cache["card"]


## Weapons whose look is still owed: they borrow the laser bolt until then.
## Anything else without a look of its own fails the systems test.
const LOOK_OWED := []


## A bomb that turns shows how: a short white puff out of the side away from
## the turn (vision 24 Dec). `was` and `now` are its velocities either side of
## this frame. The puff stays JET_STAYS seconds, so single nudges are seen.
const JET_STAYS := 0.15
const JET_FROM := 0.008   # radians per second: below this it flies straight


static func side_jet(m: MeshInstance3D, was: Vector3, now: Vector3, delta: float) -> void:
	var jet: MeshInstance3D = m.get_node_or_null("SideJet")
	var turn := now.normalized() - was.normalized()
	var on := delta > 0.0 and turn.length() / delta > JET_FROM
	if jet == null:
		if not on:
			return
		jet = MeshInstance3D.new()
		jet.name = "SideJet"
		jet.top_level = true   # the bomb squashes along its flight; its jet must not
		var r := m.get_aabb().size.x * 0.5
		jet.set_meta("reach", r)
		var ball: float = minf(r, 0.55 * SOLID * 1.2)   # spikes do not count
		jet.mesh = _spindle(ball * 0.42, ball * 3.0, 10)   # soft at the far end
		jet.material_override = _bolt_glow(Color(0.8, 0.9, 1.0), 1.5, 1.6, ball * 0.42, 1.2)
		jet.extra_cull_margin = 20.0
		m.add_child(jet)
	if on:
		jet.set_meta("way", -turn.normalized())
		jet.set_meta("left", JET_STAYS)
	var left: float = float(jet.get_meta("left", 0.0)) - delta
	jet.set_meta("left", left)
	jet.visible = left > 0.0
	if jet.visible:
		var way: Vector3 = jet.get_meta("way")
		var side := way.cross(now.normalized()).normalized()
		var at: Vector3 = m.get_meta("lp", m.position)
		jet.global_transform = Transform3D(Basis(side, way, side.cross(way)), at + way * (float(jet.get_meta("reach")) + jet.mesh.get_aabb().size.y * 0.4))


## True when a weapon that fires shots has no look and would pass as a laser.
static func borrowed(weapon: String) -> bool:
	var w: Dictionary = Defs.WEAPONS.get(weapon, {})
	return not w.has("kind") and not w.has("look") and _family(weapon) == ""


static func _guess(weapon: String) -> String:
	var f := _family(weapon)
	return f if f != "" else "bolt"


static func _family(weapon: String) -> String:
	if "laser" in weapon:
		return "bolt"
	if "cannon" in weapon or "flak" in weapon:
		return "shell"
	if "rocket" in weapon or "missile" in weapon:
		return "missile"
	return ""

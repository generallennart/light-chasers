extends Node
## In-world readability effects, all drawn on the real ships and shots:
## - damaged parts smoke, badly damaged parts burn, broken parts spark (F3)
## - glowing trails behind shots, pins that stay where hits landed (F4)
## - incoming volley warning: red lines from enemy shots to your ship (F5)
## - a team-coloured glow light around every ship
## - one summary line per volley you fired ("VOLLEY 3/4 HIT ...")

const TRAIL_TIME := 0.32  # tails you can follow gun to tile (vision r4), still tapered (art r11: no long planks)
const PIN_TIME := 4.0
const FRIEND := Color("38d0ff")
const ENEMY := Color("ff4a1c")

var arena: Node
var controller: Node

var _damage: Dictionary = {}     # ship_id -> {module: [state, node]}
var _lights: Dictionary = {}     # ship_id -> OmniLight3D
const VEIL := preload("res://assets/shaders/shield_veil.gdshader")
var _arcs: Dictionary = {}       # ship_id -> [[MeshInstance3D, ShaderMaterial], ...] per shield arc
var _hist: Dictionary = {}       # proj id -> PackedVector3Array of recent positions
var _hist_n: Dictionary = {}     # proj id -> total positions recorded (dash phase)
var _trail_mesh: ImmediateMesh
var _trail_inst: MeshInstance3D
var _warn_mesh: ImmediateMesh
var _warn_inst: MeshInstance3D
var _tick := 0.0
var _batch: Dictionary = {}      # my current volley: {start, last, hits, misses, notes}
var incoming: Array = []         # [[eta, name, weapon id]]
## Enemy ships with shots on the way to you right now: ship_id -> true.
var shooters: Dictionary = {}
## The enemy ship that last fired a shot heading for your ship (death view).
var last_shooter := 0


func _ready() -> void:
	_trail_mesh = ImmediateMesh.new()
	_trail_inst = _mesh_node(_trail_mesh, false)
	_trail_inst.layers = Clarity.LAYER_FAR   # main view only: card bolts streak on their own
	_warn_mesh = ImmediateMesh.new()
	_warn_inst = _mesh_node(_warn_mesh, true)
	var line := ShaderMaterial.new()
	line.shader = preload("res://assets/shaders/warn_line.gdshader")
	_warn_inst.material_override = line


func _mesh_node(mesh: ImmediateMesh, through: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = through
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0
	add_child(mi)
	return mi


func _my_ship() -> Node:
	var me: Dictionary = controller.my()
	return arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))


var _last_lock := -1


func _process(delta: float) -> void:
	# A short chime whenever your ship's target changes (anyone locks).
	var ms := _my_ship()
	if ms:
		if ms.target_id != _last_lock and _last_lock != -1 and ms.target_id != 0:
			Clarity.sound("ui_lock")
		_last_lock = ms.target_id
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.2
		_update_damage()
		_update_lights()
	_update_trails()
	_update_incoming()
	_see_fire()
	_update_arcs()


# --- Damage smoke and fire ------------------------------------------------------

var _damage_key := {}


func _update_damage() -> void:
	for id in _damage.keys():
		if not arena.ships.has(id):
			for m in _damage[id]:
				var n = _damage[id][m][1]
				if is_instance_valid(n):
					n.queue_free()
			_damage.erase(id)
			_damage_key.erase(id)
	# Walking inside a ship, its interior shows damage FTL-style (sparks, fire,
	# smoke in the rooms). The outside smoke/fire puffs at its cells would sit
	# between the close crew camera and the rooms as big soft orbs (QA r2/r3),
	# so they hide on the ship you walk in.
	var inside: Node = _my_ship() if Clarity.walking else null
	for id in arena.ships:
		var s = arena.ships[id]
		var d: Dictionary = _damage.get(id, {})
		_damage[id] = d
		# Over your own gun (gun POV) your own ship's fire and smoke blow
		# across the sight: thin them to ~30% and fade them further out from
		# the lens. Everyone else's stay full (art, vision's gun-seat review).
		var thin: bool = Clarity.gun_pov and Clarity.at_gun and s == _my_ship()
		# Nothing about it changed since the last look, five times a second.
		var key := hash([s.hp, s.ghost, s.alive, s == inside, thin, Clarity.damage_fx])
		if _damage_key.get(id, 0) == key:
			continue
		_damage_key[id] = key
		for e in d.values():
			if is_instance_valid(e[1]):
				e[1].visible = s != inside
				var qm = (e[1] as CPUParticles3D).mesh
				if qm and qm.material:
					var mt := qm.material as StandardMaterial3D
					mt.albedo_color.a = 0.3 if thin else 1.0
					mt.distance_fade_min_distance = 6.0 if thin else 2.0
					mt.distance_fade_max_distance = 24.0 if thin else 8.0
		for m in s.cells.size():
			var frac: float = s.hp[m] / s.max_hp[m]
			var state := 0
			if s.ghost[m]:
				frac = 1.0  # Ghost parts never smoke or burn.
			if Clarity.damage_fx and s.alive:
				if frac <= 0.0:
					state = 3
				elif frac < 0.3:
					state = 2
				elif frac < 0.65:
					state = 1
			var cur: int = d[m][0] if d.has(m) else 0
			if cur == state:
				continue
			if d.has(m) and is_instance_valid(d[m][1]):
				d[m][1].queue_free()
			d.erase(m)
			if state > 0:
				var p := _emitter(state)
				p.position = s.cell_pos(m)
				p.visible = s != inside
				s.add_child(p)
				d[m] = [state, p]


## 1 = grey smoke, 2 = fire and black smoke, 3 = broken: sparks and embers.
func _emitter(state: int) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (0.55 if state != 3 else 0.18) * Clarity.FX
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_dot()
	# Fade at the lens (killcam / gun POV close to a burning hull).
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 2.0
	mat.distance_fade_max_distance = 8.0
	quad.material = mat
	p.mesh = quad
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35 * Clarity.FX
	p.direction = Vector3.UP
	p.spread = 35.0
	p.gravity = Vector3.ZERO
	var ramp := Gradient.new()
	match state:
		1:
			p.amount = 10
			p.lifetime = 1.4
			p.initial_velocity_min = 0.8 * Clarity.FX
			p.initial_velocity_max = 1.6 * Clarity.FX
			p.scale_amount_min = 1.0
			p.scale_amount_max = 2.2
			ramp.set_color(0, Color(0.75, 0.75, 0.75, 0.55))
			ramp.set_color(1, Color(0.4, 0.4, 0.4, 0.0))
		2:
			p.amount = 22
			p.lifetime = 1.0
			p.initial_velocity_min = 1.2 * Clarity.FX
			p.initial_velocity_max = 2.5 * Clarity.FX
			p.scale_amount_min = 1.0
			p.scale_amount_max = 2.6
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			ramp.set_color(0, Color(1.0, 0.75, 0.2, 1.0))
			ramp.add_point(0.35, Color(1.0, 0.3, 0.05, 0.8))
			ramp.set_color(ramp.get_point_count() - 1, Color(0.1, 0.05, 0.05, 0.0))
		3:
			p.amount = 8
			p.lifetime = 0.7
			p.explosiveness = 0.3
			p.spread = 180.0
			p.initial_velocity_min = 1.5 * Clarity.FX
			p.initial_velocity_max = 4.0 * Clarity.FX
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			ramp.set_color(0, Color(1.0, 0.9, 0.5, 1.0))
			ramp.set_color(1, Color(1.0, 0.3, 0.0, 0.0))
	p.color_ramp = ramp
	return p


static var _dot: GradientTexture2D


## Round soft particle sprite, made once.
static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot = GradientTexture2D.new()
		_dot.gradient = g
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		_dot.width = 32
		_dot.height = 32
	return _dot


# --- Directional shield arcs --------------------------------------------------------

## Each shield generator guards one side: a glowing shell segment on that
## side of the ship, brighter the more it holds, flashing when hit.
func _update_arcs() -> void:
	for id in _arcs.keys():
		if not arena.ships.has(id):
			_arcs.erase(id)
	var now := Time.get_ticks_msec() / 1000.0
	for id in arena.ships:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		if s.shield_mods.is_empty():
			continue
		var list: Array = _arcs.get(id, [])
		var stale: bool = list.size() != s.shield_mods.size()
		for a in mini(list.size(), s.shield_mods.size()):
			if not is_instance_valid(list[a][0]) or list[a][0].get_meta("shape", Vector2.ZERO) != Vector2(s.shield_reach(a), deg_to_rad(s.shield_half(a))):
				stale = true
		if stale:
			for e in list:
				if is_instance_valid(e[0]):
					e[0].queue_free()
			list = []
			for a in s.shield_mods.size():
				list.append(_make_arc(s, a))
			_arcs[id] = list
		var flash := clampf(1.0 - (now - s.shield_hit_time) / 0.35, 0.0, 1.0)
		for a in list.size():
			var frac: float = s.shield_arc_hp[a] / s.arc_max(a) if a < s.shield_arc_hp.size() else 0.0
			var mi: MeshInstance3D = list[a][0]
			var mat: ShaderMaterial = list[a][1]
			mi.visible = s.alive and frac > 0.01
			# Only a faint whole-arc lift on a hit; the hit itself is a local
			# hex ripple (_shield_ripple), not a ballooning sphere.
			# Calm: a clear shell with a soft outline (many arcs together must not
			# read as one big purple balloon); strength shows on the panels and
			# on each hit.
			mat.set_shader_parameter("fill", frac)
			mat.set_shader_parameter("flash", flash)
			# Star heat on this arc: art's ShieldHeat pass owns the look (vision r2).
			ShieldHeat.update(mat, s, a, frac)   # art: star-heat sheen


func _make_arc(s: Node, a: int) -> Array:
	# Physical shield (Cosmoteer): a spherical cap of radius shield_reach
	# around the generator itself, shield_half degrees either side of its
	# facing. Drawn where it really is, never one bubble round the ship.
	var r: float = s.shield_reach(a)
	var half := deg_to_rad(s.shield_half(a))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const RINGS := 12
	const SEGS := 40   # its outline is seen: it must be round
	# Polar grid around +Z: theta from the facing out to the rim.
	var pt := func(i: int, j: int) -> Vector3:
		var th := half * float(i) / RINGS
		var ph := TAU * float(j) / SEGS
		return Vector3(sin(th) * cos(ph), sin(th) * sin(ph), cos(th)) * r
	for i in RINGS:
		for j in SEGS:
			for p in [pt.call(i, j), pt.call(i + 1, j), pt.call(i + 1, j + 1), pt.call(i, j), pt.call(i + 1, j + 1), pt.call(i, j + 1)]:
				st.set_normal(p / r)
				st.add_vertex(p)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = VEIL
	mat.set_shader_parameter("half_ang", half)
	mi.material_override = mat
	ShieldHeat.attach(mat, half, float(s.get_instance_id() % 1000) + a)   # art: star-heat sheen
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir: Vector3 = s.arc_dir(a)
	mi.basis = Basis.looking_at(-dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)  # +Z = facing
	mi.position = s.cell_pos(s.shield_mods[a])
	mi.set_meta("shape", Vector2(r, half))
	s.add_child(mi)
	return [mi, mat]


# --- Team light ---------------------------------------------------------------------

func _update_lights() -> void:
	var me: Dictionary = controller.my()
	var my_team: int = me.get("team", -1)
	for id in _lights.keys():
		if not arena.ships.has(id):
			_lights.erase(id)
	for id in arena.ships:
		var s = arena.ships[id]
		var l = _lights.get(id)   # untyped: gone with a ship the yard has changed (Refit.swap)
		if l == null or not is_instance_valid(l):
			l = OmniLight3D.new()
			l.omni_range = s.radius * 2.6
			l.light_energy = 2.2
			l.shadow_enabled = false
			l.position = Vector3(0, s.radius * 0.9, 0)
			s.add_child(l)
			_lights[id] = l
		l.light_color = Clarity.ship_glow(s)
		l.visible = s.alive


# --- Shot trails and hit pins -----------------------------------------------------------

func _update_trails() -> void:
	_trail_mesh.clear_surfaces()
	if not Clarity.trails:
		_hist.clear()
		_hist_n.clear()
		return
	var live: Dictionary = arena._proj_nodes
	_track_misses(live)
	for id in _hist.keys():
		if not live.has(id):
			_hist.erase(id)
			_hist_n.erase(id)
	var keep := int(TRAIL_TIME * 60.0)
	# Main view: a trail keeps ~2.4 px half-width however far it is.
	var cam: Camera3D = controller._range.main_cam() if controller and controller.get("_range") else get_viewport().get_camera_3d()
	var px_m := 0.0
	if cam:
		px_m = 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / maxf(get_viewport().get_visible_rect().size.y, 1.0)
	var any := false
	for id in live:
		var m: MeshInstance3D = live[id]
		if int(m.get_meta("team", 0)) < 0:
			continue   # meteors (nobody's shots): no tracer ribbon
		var h: PackedVector3Array = _hist.get(id, PackedVector3Array())
		h.append(m.position)
		_hist_n[id] = int(_hist_n.get(id, 0)) + 1
		if h.size() > keep:
			h = h.slice(h.size() - keep)
		_hist[id] = h
		if h.size() < 2:
			continue
		var col: Color = m.get_meta("col") if m.has_meta("col") else m.material_override.albedo_color
		var w: float = (0.1 if m.get_meta("weapon") == "laser" else 0.16) * Clarity.FX
		# Your own shots: dimmer (the bolt itself is bright and near).
		var amax: float = 0.6 if int(m.get_meta("rel", 0)) == 0 else 0.8
		if m.get_meta("stopped", false):   # goes dark with its shot, never in one frame
			amax *= clampf(float(m.get_meta("tip", 0.0)) / maxf(float(m.get_meta("tip0", 1.0)), 0.01), 0.0, 1.0)
		if cam:
			w = maxf(w, px_m * cam.global_position.distance_to(m.global_position) * 2.4)
		# Enemy trails are DASHED (fixed in space): a shape cue on top of
		# colour, so colour-blind players never rely on hue alone.
		var dashed: bool = int(m.get_meta("rel", 0)) == 3
		var base_n: int = int(_hist_n[id]) - h.size()
		# Two crossed ribbons, so the trail reads from any camera angle.
		for axis in [Vector3.UP, Vector3.RIGHT]:
			for k in h.size() - 1:
				var a: Vector3 = h[k]
				var b: Vector3 = h[k + 1]
				if dashed and ((base_n + k) / 2) % 2 == 1:
					continue
				var dir := (b - a)
				if dir.length() < 0.001:
					continue
				var side: Vector3 = dir.cross(axis)
				if side.length() < 0.001:
					side = dir.cross(Vector3.FORWARD)
				side = side.normalized()
				var fa := float(k) / h.size()
				var fb := float(k + 1) / h.size()
				# Soft across the width: bright centre line, clear edges.
				var ca := Color(col, fa * amax)
				var cb := Color(col, fb * amax)
				var ea := Color(col, 0.0)
				var wa := side * w * fa
				var wb := side * w * fb
				if not any:   # only with something to draw: a shot in a dash's gap, or one that stands still, has none
					_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
					any = true
				for sg in [-1.0, 1.0]:
					_tri(a, ca, a + wa * sg, ea, b + wb * sg, ea)
					_tri(a, ca, b + wb * sg, ea, b, cb)
	if any:
		_trail_mesh.surface_end()


## Misses must read as clearly as hits (G's rule 1, vision r11): for your
## ship's shots, remember the closest pass by the target; a shot that went
## past (it got farther again before it ended) leaves a MISS mark there.
var _close := {}


func _track_misses(live: Dictionary) -> void:
	for id in _close.keys():
		if live.has(id):
			continue
		var c: Array = _close[id]
		_close.erase(id)
		var ts = arena.ships.get(c[0])
		# Ended without striking anything, after coming close: a miss (lasers
		# end near their range, so "flew on past" is not required).
		# (Still closing in when it ended = shot down on the way: not a miss.)
		if ts and ts.alive and float(c[1]) < ts.radius * 3.0 and float(c[3]) > float(c[1]) + 0.5:
			Clarity.misses.append([c[0], c[2], 1.3, int(c[4])])
	var mine = arena.ships.get(controller.my().get("ship", 0)) if controller else null
	for id in live:
		var m: MeshInstance3D = live[id]
		if m.get_meta("stopped", false):
			if _close.has(id) and not m.get_meta("spent", false):
				_close.erase(id)   # it struck something: not a miss
			continue
		var ours: bool = int(m.get_meta("rel", 3)) <= 1
		var ts = arena.ships.get(int(m.get_meta("target", 0)))
		# Our shots at anyone, and enemy shots at us (vision r4: both ways).
		if ts == null or not (ours or (mine != null and ts == mine)):
			continue
		var p: Vector3 = m.get_meta("lp", m.position)
		var d: float = p.distance_to(ts.global_position)
		var c: Array = _close.get(id, [ts.ship_id, INF, Vector3.ZERO, 0.0, 0 if ours else 1])
		if d < float(c[1]):
			c[1] = d
			c[2] = ts.global_transform.affine_inverse() * p
		c[3] = d
		_close[id] = c


func _tri(a: Vector3, ca: Color, b: Vector3, cb: Color, c: Vector3, cc: Color) -> void:
	_trail_mesh.surface_set_color(ca)
	_trail_mesh.surface_add_vertex(a)
	_trail_mesh.surface_set_color(cb)
	_trail_mesh.surface_add_vertex(b)
	_trail_mesh.surface_set_color(cc)
	_trail_mesh.surface_add_vertex(c)


## Called by the arena for every impact, on every screen.
func on_impact(pos: Vector3, kind: int, rel: int, col: Color, target_ship: int, module: int, dmg: float, broke: bool, weapon := "", through := false) -> void:
	var s = arena.ships.get(target_ship)
	if rel == arena.REL_ME:
		_add_to_volley(kind, s, module, dmg, broke, weapon)
		if kind == arena.IMPACT_ROCK:
			_on_star(pos)
	if kind == arena.IMPACT_ROCK and rel in [arena.REL_ME, arena.REL_CREW]:
		_star_heard(pos)
		if through and not FabGear.THROUGH in _batch.notes:
			_batch.notes.push_front(FabGear.THROUGH)   # what the rare shell bought
	if not Clarity.trails:
		return
	if kind == arena.IMPACT_SHIELD and s:
		_shield_ripple(s, pos, broke)
	if kind == arena.IMPACT_HULL and s and module >= 0 and weapon != "ram":   # a ram marks its own place: gouge, bent plates
		_pin(s, s.cell_pos(module), col, broke)
	if broke and kind == arena.IMPACT_HULL and s:
		_debris(pos, s)


## A small glowing marker stuck on the hit tile, fading over a few seconds,
## so you can look over after the volley and still see where it landed.
func _pin(ship: Node, local: Vector3, col: Color, broke: bool) -> void:
	var root := Node3D.new()
	root.position = local
	ship.add_child(root)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.66   # thin: a mark, not a target painted on the hull (r11 look pass)
	tm.outer_radius = 0.75
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 4
	# Hits on your own ship: dimmer (the hull damage itself shows them).
	var own: bool = controller != null and ship.ship_id == controller.my().get("ship", -1)
	var full := 0.45 if own else 0.9
	mat.albedo_color = Color(col, 0.0)
	# Fade out near the lens: from the close crew camera a pin on your own
	# hull was a giant ring across the screen (QA r2). Gone under 6 m,
	# full from 18 m (pilot and gunner views sit further out).
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 6.0
	mat.distance_fade_max_distance = 18.0
	ring.material_override = mat
	ring.rotation_degrees.x = 90.0
	root.add_child(ring)
	root.scale = Vector3.ONE * (1.3 if broke else 0.9) * Clarity.FX * Unit.CELL / 3.0
	var tw := root.create_tween()
	tw.tween_property(root, "scale", root.scale * 0.6, 0.25).from(root.scale * 2.2)
	# It brightens as it draws in: four at once at full light were a flash.
	tw.parallel().tween_property(mat, "albedo_color:a", full, 0.25)
	tw.tween_interval(PIN_TIME * 0.6)
	tw.tween_property(mat, "albedo_color:a", 0.0, PIN_TIME * 0.4)
	tw.tween_callback(root.queue_free)


const RIPPLE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, fog_disabled;
// Shield hit (art): a patch of hex cells flares round the hit and the
// flare spreads cell by cell with a ragged edge, then dies. No ring front:
// any clean circle reads as G's "just circles".
uniform float t = 0.0;
uniform vec4 col : source_color = vec4(0.62, 0.55, 1.0, 1.0);
uniform float seed = 0.0;
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
// Hex cell id and distance to its edge (pointy hexes, unit cell).
vec3 hexc(vec2 p) {
	vec2 r = vec2(1.0, 1.732);
	vec2 h = r * 0.5;
	vec2 a = mod(p, r) - h;
	vec2 b = mod(p - h, r) - h;
	vec2 g = dot(a, a) < dot(b, b) ? a : b;
	vec2 id = p - g;
	vec2 q = abs(g);
	return vec3(id, 0.5 - max(dot(q, normalize(vec2(1.0, 1.732))), q.x));
}
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	vec3 hc = hexc(uv * 5.5);
	float cd = length(hc.xy) / 5.5;            // the cell's distance from the hit
	float rnd = h2(floor(hc.xy * 10.0));
	// Cells near the hit light first and brightest; each cell flares at its
	// own random moment and dies on its own, so the patch sparkles out with
	// a ragged edge and never forms a ring.
	float r = 0.35 + 0.55 * h2(floor(hc.xy * 3.0) + 3.0);
	float near = 1.0 - smoothstep(0.0, r, cd);
	float start = rnd * 0.2 + cd * 0.2;
	float life = 0.35 + 0.45 * near;
	float k = clamp((t - start) / life, 0.0, 1.0);
	float cell = near * step(start, t) * pow(1.0 - k, 1.5) * (0.5 + 0.5 * rnd);
	float edge = 1.0 - smoothstep(0.0, 0.08, hc.z);
	float face = 0.4;
	float glow = cell * (edge * 0.9 + face);
	float hot = exp(-dot(uv, uv) * 30.0) * (1.0 - smoothstep(0.0, 0.35, t)) * 1.2;
	float fade = 1.0 - smoothstep(0.75, 1.0, length(uv));
	float lit = clamp((glow * 1.6 + hot) * fade, 0.0, 1.0);
	// The cells just outside go dark for a moment, some of them, so it is no
	// clean circle. Unseen on black space; in front of a bright world the white
	// patch stands out by it (vision 28 Dec).
	float rim = smoothstep(0.34, 0.44, cd) * (1.0 - smoothstep(0.48, 0.62, cd)) * step(0.2, rnd);
	rim *= 0.5 * (1.0 - smoothstep(0.35, 0.8, t)) * (1.0 - lit) * fade;
	// Premultiplied: the light is added as before, ALPHA only takes away behind it.
	ALBEDO = mix(col.rgb * 2.2, vec3(1.0), hot * 0.6) * lit;
	ALPHA = rim;
}
"""
static var _ripple_shader: Shader


## Shield hit: a short hex ripple on the shield surface at the hit point
## (<= 0.4 s), so you see WHERE the arc took it without a big sphere.
func _shield_ripple(s: Node, pos: Vector3, broke: bool) -> void:
	if _ripple_shader == null:
		_ripple_shader = Shader.new()
		_ripple_shader.code = RIPPLE_SHADER
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	var size: float = (9.0 if broke else 6.0) * Clarity.FX
	qm.size = Vector2(size, size)
	q.mesh = qm
	var mat := ShaderMaterial.new()
	mat.shader = _ripple_shader
	if broke:
		mat.set_shader_parameter("col", Color(0.85, 0.8, 1.0))
	mat.set_shader_parameter("seed", randf() * 40.0)
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.add_child(q)
	var n: Vector3 = (pos - s.global_position)
	if n.length() < 0.01:
		n = Vector3.UP
	n = n.normalized()
	q.global_position = pos
	q.global_basis = Basis.looking_at(n, Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT)
	var tw := q.create_tween()
	tw.tween_method(func(v: float): mat.set_shader_parameter("t", v), 0.0, 1.0, 0.8 if broke else 0.5)
	tw.tween_callback(q.queue_free)


## A broken part throws chunks in the ship's colour.
func _debris(pos: Vector3, ship: Node) -> void:
	var p := CPUParticles3D.new()
	# Small torn bits of the hull (art): dark metal, team colour only on the
	# edges; they tumble, slow down and shrink away within ~2 s.
	p.mesh = ArtFx.debris_shards(ship.team if ship else -1)[randi() % 6]
	p.scale_amount_min = 0.22 * Clarity.FX
	p.scale_amount_max = 0.5 * Clarity.FX
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.6, 0.85))
	shrink.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = shrink
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 12
	p.lifetime = 2.0
	p.spread = 180.0
	p.gravity = Vector3.ZERO
	p.damping_min = 2.0 * Clarity.FX
	p.damping_max = 4.0 * Clarity.FX
	p.initial_velocity_min = 3.0 * Clarity.FX
	p.initial_velocity_max = 8.0 * Clarity.FX
	p.angular_velocity_min = -420.0
	p.angular_velocity_max = 420.0
	p.particle_flag_rotate_y = true
	p.position = pos
	arena.add_child(p)
	p.emitting = true
	get_tree().create_timer(2.4).timeout.connect(p.queue_free)


# --- Volley summary ----------------------------------------------------------------------

## How long a shot of WEAPON flies before it is reported as a miss (the arena
## reports a miss only when the bolt's life ends at full range).
static func miss_delay(weapon: String) -> float:
	var w: Dictionary = Defs.WEAPONS.get(weapon, {})
	if not w.has("range"):
		return 0.0
	return float(w.range) / maxf(Clarity.speed(w), 1.0)


## A miss belongs to the batch its volley's hits opened: the bolt left
## miss_delay ago, which is before that batch's last hit and no earlier than
## one flight before its first. (Cold run 2: two Laser S, 6 bolts, read
## "4/4 HIT" and half a second later "0/2 HIT"; the true line is "4/6 HIT".)
static func miss_joins(batch: Dictionary, now: float, weapon: String) -> bool:
	if batch.is_empty() or weapon == "":
		return false
	var fly := miss_delay(weapon)
	var fired := now - fly
	return fly > 0.0 and fired <= float(batch.last) + 0.1 and float(batch.start) - fired <= fly + 0.3


func _add_to_volley(kind: int, s: Node, module: int, dmg: float, broke: bool, weapon := "") -> void:
	var now := Defs.game_time()   # shots fly in game time (a slow frame must not split a volley)
	var late_miss: bool = kind == arena.IMPACT_MISS and miss_joins(_batch, now, weapon)
	# What a ram broke is never told as the work of the last volley.
	var ram: bool = weapon in ["ram", "crash"]
	if _batch.is_empty() or (now - _batch.last > 1.0 and not late_miss) or ram != _batch.get("ram", false):
		_batch = {"start": now, "last": now, "hits": 0, "shots": 0, "notes": []}
	_batch["ram"] = ram
	_batch.last = now
	_batch.shots += 1
	match kind:
		arena.IMPACT_HULL:
			_batch.hits += 1
			var part: String = Clarity.part_name(s.types[module]).to_upper() if s and module >= 0 else "HULL"
			# One word, one meaning (vision): a part at zero is BROKEN, one
			# blown off is LOST; DESTROYED is only for whole ships.
			var gone: bool = s != null and module >= 0 and s.part_gone(module)
			_batch.notes.append(("%s %s" % [part, "LOST" if gone else "BROKEN"]) if broke else ("-%d %s" % [roundi(dmg), part]))
		arena.IMPACT_SHIELD:
			# A probe the shield throws off has hit nothing (QA round 37: 7/7 HIT).
			_batch.hits += int(not Clarity.thrown_off(weapon))
			_batch.notes.append(Clarity.THROWN_OFF if Clarity.thrown_off(weapon) else ("SHIELD DOWN" if broke else "-%d SHIELD" % roundi(dmg)))
		arena.IMPACT_ROCK:
			_batch.notes.append("ROCK")


## Our guns on a sleeping star: a stone hit answers, however far off, a little higher and
## louder the warmer it is. A plain rock has none at that range (vision, 29 Dec).
func _star_heard(pos: Vector3) -> void:
	var g = arena.get("galaxy")
	var me := _my_ship()
	if g == null or g.phenomena == null or me == null:
		return
	var w := WakeStar.at(g, g.ship_system(me), pos)
	if not w.is_empty() and WakeStar.sleeps(w, g.phenomena.clock()):
		Sfx.star_hit(pos, float(w.hurt) / WakeStar.NEED)


const STAR_STAYS := 9.0   # s: from one volley of slow guns to the next it still stands

## A shot on a sleeping star is a hit on it, no miss on a rock (QA round 72, vision).
func _on_star(pos: Vector3) -> void:
	var g = arena.get("galaxy")
	var me := _my_ship()
	if g == null or g.phenomena == null or me == null:
		return
	var w := WakeStar.at(g, g.ship_system(me), pos)
	if w.is_empty():
		return
	_batch.notes.erase("ROCK")
	_batch.hits += 1
	_batch["star"] = [w, WakeStar.seconds(me, str(controller._my().get("seat", "")))]


## "VOLLEY 3/4 HIT   -90 REACTOR  LASER BROKEN", shown for a few seconds.
func volley_text() -> String:
	if _batch.is_empty() or Defs.game_time() - _batch.last > (STAR_STAYS if _batch.has("star") else 3.5):
		return ""
	if _batch.has("star"):
		var l := WakeStar.warms(_batch.star[0], arena.galaxy.phenomena.clock(), _batch.star[1])
		if l != "":
			return l
	return volley_line(_batch, Clarity.informed)


## The words of one volley (or ram); `informed` = Tab is held, with numbers.
static func volley_line(batch: Dictionary, informed: bool) -> String:
	# Merge repeats: damage per part summed, events counted ("ROCK x3").
	var dmg := {}
	var events := {}
	var order := []
	for n in batch.notes:
		var t: String = n
		if t.begins_with("-") and " " in t:
			var part := t.substr(t.find(" ") + 1)
			if not dmg.has(part) and not events.has(part):
				order.append(part)
			dmg[part] = dmg.get(part, 0) + int(t.substr(1, t.find(" ") - 1))
		else:
			if not events.has(t) and not dmg.has(t):
				order.append(t)
			events[t] = events.get(t, 0) + 1
	var out := []
	for k in order:
		if events.has(k):
			out.append(k if events[k] == 1 else "%s x%d" % [k, events[k]])
		elif dmg.has(k) and informed:
			# Vision r5: damage numbers only on Tab; the tiles show damage.
			out.append("-%d %s" % [dmg[k], k])
	# "1/1 HIT" twenty times over, and nothing came through: say what held.
	if not informed and dmg.keys() == ["SHIELD"] and events.is_empty():
		out.append("THEIR SHIELD HELD")
	# Big news first.
	out.sort_custom(func(a, b): return (" LOST" in a or " BROKEN" in a or "DOWN" in a) and not (" LOST" in b or " BROKEN" in b or "DOWN" in b))
	if batch.get("ram", false):
		# Whose part it was stands with it: beside YOUR RAM SPIKE BROKE a bare
		# LOST reads as your own loss (vision, 25 Dec).
		var theirs := out.slice(0, 5).map(func(o): return "their " + o.replace(" LOST", " lost").replace(" BROKEN", " broken").replace(" DOWN", " down"))
		return "YOUR RAM HIT" + ("" if theirs.is_empty() else " · " + "   ".join(theirs))
	return ("LAST VOLLEY  %d/%d HIT   %s" % [batch.hits, batch.shots, "   ".join(out.slice(0, 5))]).strip_edges()


# --- Incoming volley warning --------------------------------------------------------------

func _update_incoming() -> void:
	_warn_mesh.clear_surfaces()
	incoming.clear()
	shooters.clear()
	var mine := _my_ship()
	var waits: bool = mine == null   # dead: who fires at the ship you wait for, no more
	if waits:
		mine = controller.waits_at()
	if mine == null or not mine.alive or not Clarity.incoming:
		return
	var started := false
	for id in arena._proj_nodes:
		var m: MeshInstance3D = arena._proj_nodes[id]
		if int(m.get_meta("rel", -1)) != arena.REL_ENEMY:
			continue
		var vel: Vector3 = m.get_meta("vel")
		var rel: Vector3 = mine.global_position - m.position
		var rv: Vector3 = vel - mine.velocity
		var sp: float = rv.length()
		if sp < 1.0:
			continue
		if m.get_meta("weapon") == Warhead.WEAPON:
			continue   # it has a line and an arrow of its own (WarheadWarn)
		var t: float = rel.dot(rv) / (sp * sp)
		var strange: bool = str(m.get_meta("weapon")) == "strange_warhead"
		var homes: bool = strange and int(m.get_meta("target", 0)) == mine.ship_id
		if homes:   # it leaves slowly and still turns: count with the speed it flies at. It is heard all the way, so it is named all the way
			var closing: float = float(Defs.WEAPONS.strange_warhead.speed) - mine.velocity.dot(rel.normalized())
			t = minf(30.0, maxf(0.0, rel.length() - mine.radius) / maxf(closing, 1.0))
		# A bomb is named from the throw: slow, so its first seconds are the ones
		# that help (vision, 24 Dec). A strange warhead too: it is heard from the start.
		if t < 0.0 or t > (30.0 if strange or dodge_rank(str(m.get_meta("weapon"))) == 1 else 4.0):
			continue
		var miss: float = (m.position + rv * t - mine.global_position).length()
		if miss > mine.radius + 6.0 and m.get_meta("weapon") != "rocket" and not homes:
			continue
		incoming.append([t, ("DENSE " if m.get_meta("dense", false) else "") + Clarity.part_name(str(m.get_meta("weapon"))), str(m.get_meta("weapon"))])
		_hurts(int(m.get_meta("owner", 0)), str(m.get_meta("weapon")))
		if waits:
			continue
		last_shooter = int(m.get_meta("owner", 0))
		if int(m.get_meta("target", 0)) == mine.ship_id and rattles(str(m.get_meta("weapon"))):
			_announce(m, t)
		if not started:
			_warn_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			started = true
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 80.0)
		_warn_line(m.position, m.position + rv * t, 0.7 + 0.3 * pulse)
	if started:
		_warn_mesh.surface_end()
	for id in arena.ships:   # a Halberd winding up at us: nothing flies yet
		var o = arena.ships[id]
		if o.wind.size() > 4 and int(o.wind[4]) == mine.ship_id and o.team != mine.team and o.alive:
			incoming.append([float(o.wind[0]), Clarity.part_name("halberd"), "halberd"])
			_can_shield = Array(mine.shield_arc_hp).any(func(v): return v > Defs.SHIELD_LAYER)
			_hurts(id, "halberd")
			last_shooter = last_shooter if waits else id
		if burns(o, mine):
			_harm(id, ShipSystems.array_dps(o, o.array_mod))
			last_shooter = last_shooter if waits else id
	if waits:
		incoming.clear()
	incoming.sort()


## Whose shots are on the way to us, with the damage they carry.
func _hurts(id: int, weapon: String) -> void:
	_harm(id, float(Defs.WEAPONS.get(weapon, {}).get("damage", 1.0)))


func _harm(id: int, damage: float) -> void:
	shooters[id] = float(shooters.get(id, 0.0)) + maxf(damage, 1.0)


## A beam array sends no shots: does it burn this ship now? Its end lies on our
## hull or shield, and on nobody else's nearer (QA, 29 Dec: it fired in silence).
func burns(o: Node, mine: Node) -> bool:
	if not (o.alive and o.array_on and o.team != mine.team and Clarity.here(o)) or o.array_mod < 0 or o.array_mod >= o.types.size():
		return false
	var off: float = o.array_end.distance_to(mine.global_position) - mine.radius
	if off > BURN_NEAR:
		return false
	return not arena.ships.values().any(func(s: Node) -> bool: return s != mine and s != o and s.alive and Clarity.here(s) and o.array_end.distance_to(s.global_position) - s.radius < minf(off, 0.0))
const BURN_NEAR := 6.0   # m its end may lie off our hull's ball: the shield


## Who fires at us, one rule for every seat (vision, 29 Dec): only the ship that
## hurts us most is named, the others are counted. FIRE_HELD bridges two volleys.
const FIRE_HELD := 2.0   # s after its last shot was on the way
const WORSE := 1.4       # another must hurt so much more to take the words
const NAME_HELD := 1.5   # s a name stands before another ship may take it (QA, 29 Dec: seven names in 30 s, one gone after 0.7 s)
var firing := {}         # ship id -> [game time of its last shot on the way, damage on the way, fading]
var fires_most := 0      # ship id, 0 = nobody
var _fires_since := -99.0   # when that name came up
var _fire_t := 0.0

func _see_fire() -> void:
	var ship := _my_ship()
	if ship == null:
		ship = controller.waits_at()
	var now := Defs.game_time()
	var fade := exp(-maxf(now - _fire_t, 0.0) / 3.0)
	_fire_t = now
	for id: int in firing.keys():
		firing[id][1] *= fade
		var o: Node = arena.ships.get(id)
		if now - firing[id][0] > FIRE_HELD or now < firing[id][0] or o == null or not o.alive or ship == null or o.team == ship.team:
			firing.erase(id)
	for id: int in shooters:
		if ship != null and arena.ships.has(id) and arena.ships[id].alive and arena.ships[id].team != ship.team:
			firing[id] = [now, maxf(float(shooters[id]), firing[id][1] if firing.has(id) else 0.0)]
	if not firing.has(fires_most):
		fires_most = 0
	if fires_most != 0 and now - _fires_since < NAME_HELD and now >= _fires_since:
		return
	var most := fires_most
	for id: int in firing:
		if most == 0 or firing[id][1] > firing[most][1] * WORSE:
			most = id
	if most != fires_most:
		fires_most = most
		_fires_since = now


## " · 1 MORE" when others than the `named` ones fire too.
func fire_more(named := 1) -> String:
	var n := firing.size() - named
	return " · %d MORE" % n if n > 0 else ""


## One warning line from the shot to where it strikes, fading out on the way
## (warn_line.gdshader gives it its width and its dark sides).
func _warn_line(a: Vector3, b: Vector3, strength: float) -> void:
	var way := (b - a).normalized()
	for c: Array in [[a, -1.0], [a, 1.0], [b, 1.0], [a, -1.0], [b, 1.0], [b, -1.0]]:
		_warn_mesh.surface_set_color(Color(1.0, 0.25, 0.18, strength if c[0] == a else 0.05))
		_warn_mesh.surface_set_uv(Vector2(way.x, way.y))
		_warn_mesh.surface_set_uv2(Vector2(way.z, c[1]))
		_warn_mesh.surface_add_vertex(c[0])


## Rockets on their way to your ship: one dry rattle with the words, at a seat
## (on foot you can do nothing about them). Every volley is told once (vision):
## rockets of one ship within VOLLEY s of each other are one. After a rattle it
## is quiet for RATTLE_EVERY s; a volley fired in that time is told right after,
## and all that are in the air then are told with it.
const RATTLE_EVERY := 4.0
const VOLLEY := 1.5
var _rattle_t := -99.0
var _volleys := {}   # ship that fired -> [when its last rocket at you was first seen, its volley's number]
var _volley_n := 0
var _told := 0       # volleys up to this number have been told

func _announce(m: Node, left: float) -> void:
	var now := Defs.game_time()
	if not m.has_meta("volley"):
		var by := int(m.get_meta("owner", 0))
		var last: Array = _volleys.get(by, [-99.0, 0])
		if now - float(last[0]) > VOLLEY:
			_volley_n += 1
			last = [now, _volley_n]
		_volleys[by] = [now, last[1]]
		m.set_meta("volley", last[1])
	if int(m.get_meta("volley")) <= _told or now - _rattle_t < RATTLE_EVERY or left < 0.3:
		return
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	if str(me.get("seat", "")) == "" or int(me.get("walk", 0)) != 0:
		return
	_told = _volley_n
	_rattle_t = now
	Sfx.ui("rocket_rattle", -3.0)


## A probe is no rocket, and the two warheads that end a ship bring their own sounds.
static func rattles(weapon: String) -> bool:
	return dodge_rank(weapon) == 2 and not weapon.contains("probe") and not weapon.ends_with("_warhead")


var _can_shield := false   # one of our shields still stands: the answer to a Halberd

## What you can still do most about comes first: 0 a ram (the controller puts it
## there), 1 bombs, 2 rockets and other slow things, 3 the Halberd, 4 the rest.
static func dodge_rank(weapon: String) -> int:
	if weapon.ends_with("bomb"):
		return 1
	if weapon == "halberd":
		return 3
	return 2 if int(Defs.WEAPONS.get(weapon, {}).get("type", -1)) == Defs.Dmg.ROCKET or weapon.contains("probe") else 4


const SOONEST := 0.5   # s: under it no time stands, and no laser starts the plate

## A weapon's own name inside a line: lower case, one or many, its size letter
## as it is ("1 rocket S", "2 lasers S", "3 heavy cannons").
static func shot_word(part: String, n: int) -> String:
	var words := part.split(" ", false)
	var noun := words.size() - 1
	if noun > 0 and words[noun] in ["S", "M", "L", "XL"]:
		noun -= 1
	if noun > 0 and words[noun].to_lower() in ["rack", "racks", "launcher"] and words[noun - 1].to_lower() == "missile":
		words.remove_at(noun)   # what flies is a missile: "7 missiles M"
		noun -= 1
	for k in words.size():
		if words[k].length() > 2 and words[k] != words[k].to_upper() or k == noun and words[k] != words[k].to_upper():
			words[k] = words[k].to_lower()
	if n == 1:
		words[noun] = words[noun].trim_suffix("s")
	elif not words[noun].ends_with("s"):
		words[noun] += "s"
	return " ".join(words)


## "INCOMING  1 breach bomb   3.2 s" and, on a second line, every other kind with
## its own time: "3 lasers S   2 fire bombs 2.4 s" (no time under half a second: a
## laser's 0.1 s hid the bomb's, QA round 33). "" with nothing on its way.
## `list`: [[seconds, name, weapon id]], soonest first.
static func incoming_words(list: Array, can_shield: bool, dodge := "") -> String:
	if list.is_empty():
		return ""
	var kinds := {}   # name -> [rank, soonest, count, name]
	for e in list:
		if not kinds.has(e[1]):
			kinds[e[1]] = [dodge_rank(e[2]), e[0], 0, str(e[1])]
			if kinds[e[1]][0] == 4 and e[0] < SOONEST:
				kinds[e[1]][0] = 5   # nobody can act on it: it never leads
		kinds[e[1]][2] += 1
	var order: Array = kinds.values()
	order.sort()   # by rank, then by time
	if order[0][0] == 5:
		return ""
	var named := func(k: Array) -> String:
		return "%d %s" % [k[2], shot_word(k[3], k[2])]
	var head := "INCOMING  %s   %.1f s" % [named.call(order[0]), order[0][1]]
	if order[0][0] == 3 and can_shield:
		return head + "\nturn a shield to it"   # one instruction beats the list
	if order[0][0] == 1 and dodge != "":
		return head + "\n" + dodge
	var rest: Array = order.slice(1)
	var low: Array = rest.slice(0, 3).map(func(k): return named.call(k) + ("" if k[1] < 0.5 else " %.1f s" % k[1]))
	if rest.size() > 3:
		low.append("+%d more" % (rest.size() - 3))
	return head if low.is_empty() else head + "\n" + "   ".join(low)


func incoming_text(dodge := "") -> String:
	return incoming_words(incoming, _can_shield and not NearEnd.ordering, dodge)

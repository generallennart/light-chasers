class_name CutBeams
## Lines cut: the Halberd's blade and the beam array's column (see
## specs/weapons-wave2-look-plan.md). Colour = who fired.

const BEAM := preload("res://assets/shaders/beam.gdshader")
const SHEET := preload("res://assets/shaders/beam_sheet.gdshader")
const TETHER := preload("res://assets/shaders/tether.gdshader")
const BLADE_WIDTH := 0.5     # m
const TRAIL := 1.0          # share of the sweep the flat of the blade spans
const FAR := AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)

static var _strip: ArrayMesh
static var _fan: ArrayMesh


## A ribbon to place with `aim`.
static func ribbon(col: Color, width: float, steady: bool, min_px := 3.0) -> MeshInstance3D:
	if _strip == null:
		_strip = _grid(3)
	var mi := _node(_strip, BEAM, col)
	mi.material_override.set_shader_parameter("width", width)
	mi.material_override.set_shader_parameter("steady", 1.0 if steady else 0.0)
	mi.material_override.set_shader_parameter("min_px", min_px)
	return mi


## The tractor's line of arrowheads (tether.gdshader), placed with `aim`.
static func tether(col: Color) -> MeshInstance3D:
	if _strip == null:
		_strip = _grid(3)
	return _node(_strip, TETHER, col)


## Metres from head to head: about two and a half widths as THIS eye sees them,
## at any distance and also when it looks along the line. In steps of two, so
## that they do not creep while you fly.
static func tether_cell(cam: Camera3D, from: Vector3, to: Vector3) -> float:
	if cam == null:
		return 4.0
	var mid := (from + to) * 0.5
	var off := mid - cam.global_position
	var px := off.length() / 360.0 * tan(deg_to_rad(cam.fov) * 0.5)
	var wide := clampf(0.7, 12.0 * px, 16.0 * px)
	var side := sqrt(maxf(1.0 - pow(off.normalized().dot((to - from).normalized()), 2.0), 0.01))
	return 2.5 * pow(2.0, roundf(log(maxf(wide / side, 0.1)) / log(2.0)))


## The shaders place their corners in the world by themselves. The node goes along
## all the same: its box (FAR) decides whether it is drawn at all, and with the
## node left at the galaxy's middle no beam was seen in any other system.
static func aim(mi: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	mi.global_position = from
	mi.material_override.set_shader_parameter("from", from)
	mi.material_override.set_shader_parameter("to", to)


static func tint(mi: MeshInstance3D, col: Color) -> void:
	mi.material_override.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))


## The Halberd's sweep. `hull` = where the blade met the plating, step by step,
## `skin` = where it met the shield (both in the target's space, INF = nothing
## there), `parts` = the part behind each hull point.
static func halberd(arena: Node, s: Node, i: int, a: Vector3, b: Vector3, time: float, target: Node,
		hull: PackedVector3Array, skin: PackedVector3Array, parts: PackedInt32Array, col: Color) -> void:
	var edge := ribbon(col, BLADE_WIDTH, false)
	var flat := _node(_sheet_mesh(), SHEET, col)
	arena._fx_root.add_child(edge)
	arena._fx_root.add_child(flat)
	var slot: MeshInstance3D = null
	if not skin.is_empty():
		slot = ribbon(col.lerp(Color.WHITE, 0.5), 0.35, false, 2.0)
		arena._fx_root.add_child(slot)
	var marked := [0]
	var where := func(t: float, pts: PackedVector3Array) -> Vector3:
		if pts.is_empty() or not is_instance_valid(target):
			return Vector3.INF
		var p: Vector3 = pts[clampi(roundi(t * (pts.size() - 1)), 0, pts.size() - 1)]
		return target.global_transform * p if p.is_finite() else Vector3.INF
	var tw := arena.create_tween()
	tw.tween_method(func(t: float) -> void:
		if not is_instance_valid(s) or not is_instance_valid(edge):
			return
		var from: Vector3 = s.global_transform * s.cell_pos(i)
		var to := a.lerp(b, t)
		var past := a.lerp(b, maxf(0.0, t - TRAIL))
		var on_hull: Vector3 = where.call(t, hull)
		var on_skin: Vector3 = where.call(t, skin)
		if on_hull.is_finite():
			to = on_hull
		elif on_skin.is_finite():
			to = on_skin   # two layers or more in this step's way: it stops there
		else:
			to += (to - from).normalized() * 40.0   # past the ship
		past = from + (past - from).normalized() * from.distance_to(to)
		aim(edge, from, to)
		var split := 1.0
		if on_skin.is_finite() and on_hull.is_finite():
			split = clampf(from.distance_to(on_skin) / maxf(from.distance_to(to), 0.1), 0.0, 1.0)
		edge.material_override.set_shader_parameter("split", split)
		flat.global_position = from
		flat.material_override.set_shader_parameter("from", from)
		flat.material_override.set_shader_parameter("edge", to)
		flat.material_override.set_shader_parameter("behind", past)
		if slot and is_instance_valid(target):
			var first := Vector3.INF
			for p in skin:
				if p.is_finite():
					first = target.global_transform * p
					break
			if first.is_finite() and on_skin.is_finite():
				aim(slot, first, on_skin)
		# The cut appears under the blade as it passes.
		while is_instance_valid(target) and marked[0] < hull.size() and float(marked[0]) / (hull.size() - 1) <= t:
			var k: int = marked[0]
			marked[0] += 1
			if k > 0 and hull[k].is_finite() and hull[k - 1].is_finite() and parts[k] >= 0 and not target.ghost[parts[k]]:
				# A step in the hull breaks the line: no cut hangs in the air.
				if hull[k].distance_to(hull[k - 1]) < 1.8:
					var d: Vector3 = target.global_transform.basis.inverse() * (to - from)
					HullMarks.of(target).cut(parts[k], hull[k - 1], hull[k], HullMarks.face(hull[k], d))
		, 0.0, 1.0, time)
	for m in [edge, flat, slot]:
		if m:
			var off := arena.create_tween()
			off.tween_interval(time)
			off.tween_method(func(v: float) -> void:
				if is_instance_valid(m):
					m.material_override.set_shader_parameter("strength", v), 1.0, 0.0, 0.5 if m == slot else 0.15)
			off.tween_callback(m.queue_free)


static func _node(mesh: Mesh, shader: Shader, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.custom_aabb = FAR
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = shader
	mi.material_override = m
	tint(mi, col)
	return mi


## Quads in a row: UV.x = 0..n along, UV.y = -1 / 1 across.
static func _grid(n: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in n:
		for q in [[k, -1], [k, 1], [k + 1, 1], [k, -1], [k + 1, 1], [k + 1, -1]]:
			st.set_uv(Vector2(q[0], q[1]))
			st.add_vertex(Vector3(q[0], q[1], 0))
	return st.commit()


static func _sheet_mesh() -> ArrayMesh:
	if _fan == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in 8:
			for q in [[k, 0], [k, 1], [k + 1, 1], [k, 0], [k + 1, 1], [k + 1, 0]]:
				st.set_uv(Vector2(q[0] / 8.0, q[1]))
				st.add_vertex(Vector3(q[0], q[1], 0))
		_fan = st.commit()
	return _fan


# --- Lamps, the array's column, its heat ------------------------------------------------

const LAMPS := preload("res://assets/shaders/part_lights.gdshader")
const RUN := 0.2             # s the light takes from the emitters to the aperture
const PATCH_FROM := 0.5      # m, the molten spot when the beam arrives
const PATCH_TO := 1.4        # and after a few seconds in one place

## Every frame, per ship, on every screen. Cheap when the ship has neither.
static func tend(s: Node, arena: Node) -> void:
	if not s.has_meta("cut_parts"):
		var found := {"halberd": [], "aperture": []}
		for i in s.types.size():
			if found.has(s.types[i]):
				found[s.types[i]].append(i)
		s.set_meta("cut_parts", found)
	var have: Dictionary = s.get_meta("cut_parts")
	for i: int in have.halberd:
		if i < s.charges.size() and s.is_online(i) and s.hp[i] > 0.0:
			var m := _lamps(s, i)
			if m:
				m.set_shader_parameter("fill", clampf(s.charges[i], 0.0, 1.0))
				m.set_shader_parameter("boost", 1.0 if s.charges[i] >= 1.0 else 0.4)
	if not have.aperture.is_empty():
		_tend_array(s, arena, have.aperture)


## Part i's lamps with the material that can fill up from the back.
static func _lamps(s: Node, i: int) -> ShaderMaterial:
	var g: MeshInstance3D = s._parts[i].get("glow")
	if g == null:
		return null
	if g.material_override is ShaderMaterial and g.material_override.shader == LAMPS:
		return g.material_override
	var m := ShaderMaterial.new()
	m.shader = LAMPS
	var c := Clarity.glow(s.team)
	m.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
	var ab: AABB = g.mesh.get_aabb()
	m.set_shader_parameter("back", ab.end.z)
	m.set_shader_parameter("front", ab.position.z)
	g.material_override = m
	return m


static func _tend_array(s: Node, arena: Node, apertures: Array) -> void:
	var a: ArrayFx = s.get_meta("array_fx") if s.has_meta("array_fx") else null
	if a == null:
		a = ArrayFx.new()
		s.set_meta("array_fx", a)
	var dt: float = s.get_process_delta_time()
	var i: int = s.array_mod if s.array_mod in apertures else apertures[0]
	var on: bool = s.alive and s.array_on and s.array_mod == i
	a.lit = minf(a.lit + dt, 60.0) if on else 0.0
	_heat(s, a, i, on, dt)
	if not on or a.lit < RUN * 0.7:
		if a.beam:
			a.beam.visible = false
			a.sparks.emitting = false
		a.slot = -1
		a.at = Vector3.INF
		return
	var col: Color = arena.shot_color(arena.relation(s.ship_id, s.team, s.seat_of[i]), s.team)
	if a.beam == null:
		a.beam = ribbon(col, 0.6, true, 4.0)
		s.add_child(a.beam)
		a.sparks = _sparks()
		s.add_child(a.sparks)
	var ep := ShipSystems.array_power(s, i)
	tint(a.beam, Clarity.glow(s.team))
	a.beam.visible = true
	a.beam.material_override.set_shader_parameter("width", 0.5 + 0.18 * ep.x + 0.12 * ep.y)
	var from: Vector3 = s.global_transform * s.cell_pos(i)
	var to: Vector3 = s.array_end
	aim(a.beam, from, to)
	_burn(a, arena, s, from, to, dt)


## Where the column ends on plating: a molten spot that grows while it stays, a
## glowing groove where it is dragged along, sparks thrown back out.
static func _burn(a: ArrayFx, arena: Node, s: Node, from: Vector3, to: Vector3, dt: float) -> void:
	var dir := (to - from).normalized()
	var hit: Node = null
	for id in arena.ships:
		var o = arena.ships[id]
		if o != s and o.alive and o.global_position.distance_to(to) <= o.radius + 3.0:
			var met = o.hull_entry(to - dir * 1.5, to + dir * 1.5)
			if met != null:
				hit = o
				to = met
				break
	# On a shield the light splashes sideways, in the shield's pale violet.
	var skin := false
	if hit == null:
		for id in arena.ships:
			var o = arena.ships[id]
			if o != s and o.alive and o.global_position.distance_to(to) <= o.shield_radius() + 2.0:
				skin = true
	a.sparks.emitting = hit != null or skin
	a.sparks.spread = 88.0 if skin else 55.0
	a.sparks.color = Color(0.75, 0.7, 1.0) if skin else Color.WHITE
	if hit == null:
		a.sparks.global_position = to - dir * 0.3
		a.sparks.global_basis = Basis(Quaternion(Vector3.UP, -dir))
		a.slot = -1
		a.at = Vector3.INF
		return
	a.sparks.global_position = to - dir * 0.2
	a.sparks.global_basis = Basis(Quaternion(Vector3.UP, -dir))
	var marks := HullMarks.of(hit)
	var d: Vector3 = hit.global_transform.basis.inverse() * dir
	var at: Vector3 = hit.to_local(to)
	var part: int = hit.raycast_module(to - dir * 0.1, to + dir * 0.5)
	if part < 0:
		return
	var n := HullMarks.face(at, d)
	if a.on != hit or not a.at.is_finite():
		a.on = hit
		a.at = at
		a.slot = -1
	if a.at.distance_to(at) > 0.6:
		if a.at.distance_to(at) < 2.5:
			marks.cut(part, a.at, at, n, 0.6)
		a.at = at
		a.slot = -1
		a.stay = 0.0
	a.stay += dt
	var r := lerpf(PATCH_FROM, PATCH_TO, 1.0 - exp(-a.stay * 0.6))
	if a.slot < 0 or not marks.grow(a.slot, part, a.at, n, r):
		if a.stay > 0.15 or a.slot >= 0:
			a.slot = marks.patch(part, a.at, n, r)


## The parts of the array light up in order when it starts, and glow with its
## heat for both sides to see: dull red, orange, white just before it locks.
static func _heat(s: Node, a: ArrayFx, i: int, on: bool, dt: float) -> void:
	var h: float = clampf(s.array_heat / 100.0, 0.0, 1.0) if s.alive else 0.0
	var busy := on or h > 0.0
	if not busy and not a.busy:
		return
	if a.chain.is_empty() or a.of != i:
		a.chain = ShipSystems.array_chain(s, i)
		a.of = i
	a.busy = busy
	for j: int in a.chain:
		if s.hp[j] <= 0.0 or ShipSystems.disabled(s, j) or not s.is_online(j):
			continue
		var turn: float = {"emitter": 0.0, "prism": 0.4, "aperture": 0.8}.get(s.types[j], 0.0)
		var lamp := _lamps(s, j)
		if lamp:
			lamp.set_shader_parameter("boost", 0.4 + (1.0 * smoothstep(turn, turn + 0.2, a.lit / RUN) if on else 0.0))
		_hot_shell(s, a, j)
	if a.heat:
		var c := heat_color(h)
		a.heat.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
		a.heat.set_shader_parameter("strength", 0.15 * smoothstep(0.0, 0.08, h) + 0.75 * h)
	if not busy:
		for m: MeshInstance3D in a.shells.values():
			m.queue_free()
		a.shells.clear()


## The glow over part j's plating; there only while the array is warm.
static func _hot_shell(s: Node, a: ArrayFx, j: int) -> void:
	if a.heat == null:
		a.heat = ShaderMaterial.new()
		a.heat.shader = preload("res://assets/shaders/part_heat.gdshader")
	for k in ["body", "metal"]:
		var of: MeshInstance3D = s._parts[j].get(k)
		if of == null or a.shells.has([j, k]):
			continue
		var m := MeshInstance3D.new()
		m.mesh = of.mesh
		m.material_override = a.heat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		of.add_child(m)
		a.shells[[j, k]] = m


## Dull red, orange, yellow-white, like iron.
static func heat_color(h: float) -> Color:
	# Past the dull red quickly: red panels on a hull would read as the red team.
	if h < 0.3:
		return Color(0.38, 0.05, 0.01).lerp(Color(1.0, 0.36, 0.05), h / 0.3)
	return Color(1.0, 0.36, 0.05).lerp(Color(1.0, 0.92, 0.78), smoothstep(0.45, 1.0, h))


static func _sparks() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.top_level = true
	p.emitting = false
	p.amount = 28
	p.lifetime = 0.6
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 55.0
	p.initial_velocity_min = 5.0
	p.initial_velocity_max = 16.0
	p.gravity = Vector3.ZERO
	p.damping_min = 6.0
	p.damping_max = 12.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	p.particle_flag_align_y = true
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.95, 0.8))
	fade.set_color(1, Color(0.9, 0.2, 0.03, 0.0))
	fade.add_point(0.5, Color(1.0, 0.6, 0.15))
	p.color_ramp = fade
	var bm := BoxMesh.new()
	bm.size = Vector3(0.07, 0.5, 0.07)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bm.material = mat
	p.mesh = bm
	return p


## What one ship's array is drawing now.
class ArrayFx:
	var beam: MeshInstance3D
	var sparks: CPUParticles3D
	var lit := 0.0               # s it has been burning
	var chain := []
	var of := -1
	var busy := false
	var heat: ShaderMaterial     # one for all its parts
	var shells := {}
	var on: Node = null          # the ship it burns
	var at := Vector3.INF        # where, in that ship's space
	var stay := 0.0
	var slot := -1

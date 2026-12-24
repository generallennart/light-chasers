class_name TouchFx
## Touch breaks (hidden weapons wave 2): the demolition charge and the ram
## spike. Nothing flies, so the part itself has to look dangerous, and what it
## did shows exactly how far it reached.

const BALL_GROW := 0.32      # s until the ball stands at its full reach: faster is a flash (tools/flash_check.py)
const BALL_LIFE := 1.1
const LAMPS_FROM := 75.0     # m, an armed charge's lamp is for those close by

static var _sphere: SphereMesh


## Every frame, per ship. Cheap when the ship has neither part.
static func tend(s: Node, arena: Node) -> void:
	if not s.has_meta("touch_parts"):
		var found := {"charge": [], "ram": []}
		for i in s.types.size():
			if found.has(s.types[i]):
				found[s.types[i]].append(i)
		s.set_meta("touch_parts", found)
	var have: Dictionary = s.get_meta("touch_parts")
	if not have.charge.is_empty():
		_tend_charges(s, have.charge)
	if not have.ram.is_empty():
		_tend_spikes(s, arena, have.ram)


## The pilot holds the detonate key: the stripes go dark and one lamp comes on
## in the middle of every charge, in the owner's colour, swelling until it
## covers the canisters. Not blinking. The one warning the other side gets.
static func _tend_charges(s: Node, parts: Array) -> void:
	var lamps: MultiMeshInstance3D = s.get_meta("charge_lamps") if s.has_meta("charge_lamps") else null
	var on: bool = s.arming > 0.0 and s.alive
	if lamps == null and not on:
		return
	for i: int in parts:   # dark stripes, so that nothing else there shines
		if s._parts[i].get("glow"):
			CutBeams._lamps(s, i).set_shader_parameter("fill", -0.1 if on else 1.1)
	if not on:
		lamps.visible = false
		return
	if lamps == null:
		lamps = MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var ball := SphereMesh.new()
		ball.radius = 0.36 * Unit.CELL
		ball.height = 0.72 * Unit.CELL
		ball.radial_segments = 16
		ball.rings = 8
		mm.mesh = ball
		mm.instance_count = parts.size()
		lamps.multimesh = mm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		m.distance_fade_min_distance = LAMPS_FROM * 1.3
		m.distance_fade_max_distance = LAMPS_FROM
		m.albedo_color = Clarity.glow(s.team).lerp(Color.WHITE, 0.45)
		lamps.material_override = m
		lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.add_child(lamps)
		s.set_meta("charge_lamps", lamps)
	lamps.visible = true
	lamps.layers = Clarity.LAYER_OUTSIDE if s.get("_cutaway") != null and s._cutaway != -999 else 1
	var k := 0
	for i: int in parts:
		var by: float = lerpf(0.4, 1.0, clampf(s.arming, 0.0, 1.0)) if s.hp[i] > 0.0 else 0.0
		lamps.multimesh.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3(by, by * 0.6, by)), s.cell_pos(i) + Vector3(0, 0.3, 0) * Unit.CELL))
		k += 1


## The spike's cutting edges are dark steel until a hit would hurt: then they
## glow hot, brighter the harder it would strike.
static func _tend_spikes(s: Node, arena: Node, parts: Array) -> void:
	var fast := 0.0
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or not o.alive or o.system != s.system:
			continue
		var gap: Vector3 = o.global_position - s.global_position
		if gap.length() < s.radius + o.radius + 150.0:
			fast = maxf(fast, (s.velocity - o.velocity).dot(gap.normalized()))
	var lit := clampf(remap(fast, Defs.RAM_MIN_SPEED, Defs.RAM_MIN_SPEED * 4.0, 0.35, 1.0), 0.0, 1.0) if fast >= Defs.RAM_MIN_SPEED and s.alive else 0.0
	for i: int in parts:
		var g: MeshInstance3D = s._parts[i].get("glow")
		if g == null or s.hp[i] <= 0.0:
			continue
		var m := CutBeams._lamps(s, i)
		g.visible = true
		var hot := CutBeams.heat_color(0.25 + 0.6 * lit)
		m.set_shader_parameter("tint", Vector3(hot.r, hot.g, hot.b) if lit > 0.0 else Vector3(0.5, 0.5, 0.55))
		m.set_shader_parameter("fill", 1.1 if lit > 0.0 else -0.1)
		m.set_shader_parameter("boost", lit * 0.6)


## A charge went off: `at` in the world, `reach` = the rule's radius.
static func blast(arena: Node, at: Vector3, reach: float) -> void:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 1.0
		_sphere.height = 2.0
		_sphere.radial_segments = 32
		_sphere.rings = 16
	var b := MeshInstance3D.new()
	b.mesh = _sphere
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/charge_ball.gdshader")
	m.set_shader_parameter("size", reach)
	b.material_override = m
	arena._fx_root.add_child(b)
	b.global_position = at
	b.scale = Vector3.ONE * 0.01
	var tw := b.create_tween()
	tw.tween_method(func(t: float) -> void:
		b.scale = Vector3.ONE * reach * (minf(t / BALL_GROW, 1.0) + 0.0001)   # small in its first frame: the words and the torn parts come in that one
		m.set_shader_parameter("age", t / BALL_LIFE), 0.0, BALL_LIFE, BALL_LIFE)
	tw.tween_callback(b.queue_free)
	# Once for all charges of this moment: thrown plates and the smoke after it.
	var now := Engine.get_process_frames()
	if int(arena.get_meta("charge_frame", -9)) < now - 2:
		arena.set_meta("charge_frame", now)
		ArtFx.chunks(arena._fx_root, at, 8, 18.0, 0.9, 2.6, ArtFx._shards())
		ArtFx.sparks(arena._fx_root, at, 24, 26.0, 0.8, Vector3.ZERO, 180.0, 1.4)
		ArtFx.light_pulse(arena._fx_root, at, reach * 7.0, 2.0, 0.45)
	for id in arena.ships:
		var o = arena.ships[id]
		if o.global_position.distance_to(at) < o.radius + reach:
			_scorch(o, at, reach)


## The plates round a blast are burnt, nearest first.
static func _scorch(o: Node, at: Vector3, reach: float) -> void:
	var c: Vector3 = o.to_local(at)
	var near := []
	for i in o.types.size():
		if not o.ghost[i]:
			var d: float = o.cell_pos(i).distance_to(c)
			if d > 0.5 and d <= reach + Unit.CELL * 0.5:
				near.append([d, i])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for e: Array in near.slice(0, 10):
		var i: int = e[1]
		var p: Vector3 = o.cell_pos(i)
		var full := func(v: Vector3i) -> bool:
			var j: int = o.cell_owner.get(v, -1)
			return j >= 0 and not o.ghost[j]
		var cell := Vector3i((p / Unit.CELL).round())
		for n: Vector3i in [Vector3i.UP, Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK, Vector3i.FORWARD]:
			# Open walls that the blast could see, and always the roof.
			if not full.call(cell + n) and (n == Vector3i.UP or Vector3(n).dot(c - p) > 0.5):
				HullMarks.of(o).patch(i, p + Vector3(n) * Unit.CELL * 0.5, Vector3(n), Unit.CELL * (0.75 - 0.25 * e[0] / reach))


## A spike struck: a fan of sparks along the plates, plates bent aside and a deep
## dark gouge. No fire: nothing exploded.
static func gouge(arena: Node, at: Vector3, dir: Vector3, victim: Node, part: int, speed: float) -> void:
	var k := clampf(speed / 30.0, 0.5, 1.5)
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	for q in 6:
		var way := side.rotated(dir, TAU * q / 6.0)
		ArtFx.sparks(arena._fx_root, at + way * 0.6, 9, 24.0 * k, 0.7, (way - dir * 0.35).normalized(), 16.0, 1.6)
	ArtFx.chunks(arena._fx_root, at - dir * 0.5, int(6 * k), 9.0 * k, 0.9, 3.0, ArtFx._shards())
	if victim == null or part < 0 or part >= victim.types.size() or victim.ghost[part]:
		return
	var from: Vector3 = victim.to_local(at - dir * Unit.CELL * 1.5)
	var to: Vector3 = victim.cell_pos(part)
	var met = victim.hull_entry(victim.to_global(from), victim.to_global(to))
	if met == null:
		return
	var p: Vector3 = victim.to_local(met)
	var n := HullMarks.face(p, to - from)
	var along := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized() * Unit.CELL * 0.42
	var marks := HullMarks.of(victim)
	marks.patch(part, p, n, Unit.CELL * 0.3)
	marks.cut(part, p - along, p + along, n, 0.5)
	marks.cut(part, p - along.rotated(n, 0.5) * 0.9, p + along.rotated(n, 0.5) * 0.7, n, 0.22)

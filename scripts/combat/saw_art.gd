class_name SawArt
extends Node3D
## The saw arms of one ship as you see them (Saws): a heavy fork out of the
## front of the part and a toothed disc, 8 m across, at its end. This is the
## goofy weapon (G), so it must be what the eye goes to (vision 24 Dec): the
## disc stands tilted, so a pilot behind it, a ship beside it and its victim all
## see its face; a dark painted spiral shows that it turns; a pale line inside
## the teeth says that it cuts now (vision 28 Dec: steady, and never on a saw
## that cannot); where it eats it throws a long tail of sparks off the rim. Shot
## off, the disc sails away, dark and harmless. No camera shake.

const OWN_LOWER := 8.0     # dB: your own saw under one that eats you
const THROUGH_DIP := 10.0   # dB
const R := 4.0             # m to the tips of the teeth. Saws.TOUCH follows it
const SPIN := 14.0         # rad/s, 2.2 turns a second: under 3, so nothing flashes
const WIND_UP := 0.5       # s to full speed
const TEETH := 16
const FACE := Vector3(0.42, 0.42, 0.8)   # where its face looks, +z = the pilot behind it: at least a third of it shows from every side
const SAIL := 2.6          # s a disc that was shot off sails on

var ship: Node3D
var _arms := {}            # part -> {arm, disc, speed, mat, tail, chips, spot, lamp}
var _loop: AudioStreamPlayer3D
var _playing := ""   # what _loop plays
static var _disc_mesh: ArrayMesh
static var _line_mesh: ArrayMesh
static var _streak: Mesh
static var _streak_mat: StandardMaterial3D


static func add(on: Node3D) -> void:
	var a := SawArt.new()
	a.ship = on
	a.name = "SawArt"
	on.add_child(a)


func _ready() -> void:
	var dark := Art.body_material(Color(0.24, 0.26, 0.31))
	var steel := Art.body_material(Color(0.55, 0.58, 0.64))
	var paint := Art.body_material(Clarity.hull(ship.team))
	for i in ship.types.size():
		if ship.types[i] != "saw":
			continue
		var arm := Node3D.new()
		arm.position = Saws.disc(ship, i)
		add_child(arm)
		var long: float = Saws.REACH * ship.CELL   # back to the part's middle
		var lie := Basis(Quaternion(Vector3.UP, FACE.normalized()))
		var n := lie.y
		var across := n.cross(Vector3.RIGHT).normalized()
		# The motor on the part's front, the fork, the axle.
		_box(arm, Vector3(1.9, 1.9, 1.3), Vector3(0, 0, long - ship.CELL * 0.5), dark)
		_box(arm, Vector3(2.1, 0.5, 0.7), Vector3(0, 0, long - ship.CELL * 0.5 - 0.5), paint)
		for side in [1.0, -1.0]:
			var root := Vector3(0, 0.75 * side, long - ship.CELL * 0.5 - 0.3)
			var tip: Vector3 = n * 0.6 + across * 0.45 * side   # both on the near side: nothing goes through the disc
			_rod(arm, root, tip, 0.34, paint)
			_rod(arm, root + Vector3(0.55, 0, 0), root.lerp(tip, 0.6), 0.16, steel)
			_rod(arm, root - Vector3(0.55, 0, 0), root.lerp(tip, 0.6), 0.16, steel)
		_rod(arm, n * 1.15, n * -1.15, 0.62, dark)
		var disc := MeshInstance3D.new()
		disc.mesh = _disc()
		disc.basis = lie
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://assets/shaders/saw_disc.gdshader")
		mat.set_shader_parameter("paint", Clarity.glow(ship.team))
		disc.material_override = mat
		disc.scale = Vector3(R, 1.0, R)
		arm.add_child(disc)
		# From inside the opened ship: lines instead of the machine.
		var lines := LineGhost.node(arm, _disc_lines(), LineGhost.STEEL)
		lines.basis = lie
		var fork := []
		for side in [1.0, -1.0]:
			fork.append([Vector3(0, 0.75 * side, long - ship.CELL * 0.5 - 0.3), n * 0.6 + across * 0.45 * side])
		LineGhost.node(arm, LineGhost.mesh(fork, 0.07), LineGhost.STEEL)
		_arms[i] = {"lines": lines, "arm": arm, "disc": disc, "lie": lie, "turn": 0.0, "speed": 0.0, "heat": 0.0, "mat": mat}


func _rod(on: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = a.distance_to(b)
	c.radial_segments = 8
	c.rings = 1
	var m := _mesh(on, c, mat)
	var y := (b - a).normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.UP).normalized()
	m.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)


func _mesh(on: Node3D, m: Mesh, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	on.add_child(n)
	return n


func _box(on: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var b := BoxMesh.new()
	b.size = size
	_mesh(on, b, mat).position = at


static func _rim() -> PackedVector2Array:
	var rim := PackedVector2Array()
	for t in TEETH:   # up steeply, down slowly: a hook that points where it turns
		for q in [[0.0, 0.8], [0.12, 1.0], [0.3, 0.97], [0.75, 0.8]]:
			rim.append(Vector2.from_angle(TAU * (t + q[0]) / TEETH) * float(q[1]))
	return rim


## The disc as lines: its toothed rim and three spokes, so you see it turn.
static func _disc_lines() -> ArrayMesh:
	if _line_mesh == null:
		var rim := Array(_rim()).map(func(q): return Vector3(q.x, 0, q.y) * R)
		var lines := LineGhost.closed(rim)
		for k in 3:
			lines.append([Vector3.ZERO, Vector3(R * 0.78, 0, 0).rotated(Vector3.UP, TAU * k / 3.0)])
		_line_mesh = LineGhost.mesh(lines, 0.05)
	return _line_mesh


## A plate with hooked teeth, radius 1 in xz, 0.3 m thick (y).
static func _disc() -> ArrayMesh:
	if _disc_mesh:
		return _disc_mesh
	var rim := _rim()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.15
	for k in rim.size():
		var a := rim[k]
		var b := rim[(k + 1) % rim.size()]
		for up in [1.0, -1.0]:
			st.set_normal(Vector3(0, up, 0))
			var f := [Vector3(0, h * up, 0), Vector3(a.x, h * up, a.y), Vector3(b.x, h * up, b.y)]
			if up < 0.0:
				f = [f[0], f[2], f[1]]
			for v in f:
				st.add_vertex(v)
		var out := (b - a).orthogonal().normalized() * -1.0
		st.set_normal(Vector3(out.x, 0, out.y))
		for v in [Vector3(a.x, h, a.y), Vector3(a.x, -h, a.y), Vector3(b.x, -h, b.y), Vector3(a.x, h, a.y), Vector3(b.x, -h, b.y), Vector3(b.x, h, b.y)]:
			st.add_vertex(v)
	_disc_mesh = st.commit()
	return _disc_mesh


## The parts that only a cutting saw needs, made at its first bite.
func _fire(a: Dictionary) -> void:
	if _streak == null:
		_streak = BoxMesh.new()
		(_streak as BoxMesh).size = Vector3(0.12, 1.9, 0.12)
		_streak_mat = StandardMaterial3D.new()
		_streak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_streak_mat.vertex_color_use_as_albedo = true
		_streak_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_streak_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_streak_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA   # softer near the lens: under the 3 % flash limit from 20 m too
		_streak_mat.distance_fade_min_distance = 4.0
		_streak_mat.distance_fade_max_distance = 36.0
	var low := Quality.low()
	a.tail = _emitter(90 if low else 180, 1.3, 14.0, 42.0, 15.0, 1.15)     # off the rim, one long tail
	a.spray = _emitter(40 if low else 80, 0.8, 8.0, 30.0, 60.0, 0.9)      # and all round the bite
	var ball := SphereMesh.new()
	ball.radius = 0.55
	ball.height = 1.1
	ball.radial_segments = 12
	ball.rings = 6
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = Color(1.0, 0.72, 0.4)
	a.spot = _mesh(self, ball, hot)
	a.lamp = OmniLight3D.new()
	a.lamp.light_color = Color(1.0, 0.55, 0.22)
	a.lamp.light_energy = 1.6
	a.lamp.omni_range = 16.0
	add_child(a.lamp)


func _emitter(count: int, life: float, slow: float, fast: float, spread: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _streak
	p.material_override = _streak_mat
	p.amount = count
	p.lifetime = life
	p.lifetime_randomness = 0.5
	p.local_coords = false
	p.particle_flag_align_y = true
	p.gravity = Vector3.ZERO
	p.direction = Vector3.FORWARD
	p.spread = spread
	p.initial_velocity_min = slow
	p.initial_velocity_max = fast
	p.damping_min = slow * 0.3
	p.damping_max = fast * 0.4
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.3
	var g := Gradient.new()
	g.set_color(0, Color(2.2, 1.7, 1.3, 1.0))
	g.add_point(0.3, Color(1.9, 0.68, 0.16, 1.0))
	g.set_color(g.get_point_count() - 1, Color(0.8, 0.18, 0.04, 0.0))
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = false
	add_child(p)
	return p


## The arm is shot off: its disc leaves the axle and sails away, still turning.
## It is dark at once and touches nobody (vision 28 Dec: it must look harmless).
func _sail(a: Dictionary) -> void:
	var disc: MeshInstance3D = a.disc
	if not is_visible_in_tree() or ship.get_parent() == null:
		return
	var free := MeshInstance3D.new()
	free.mesh = disc.mesh
	free.layers = disc.layers
	var mat: ShaderMaterial = a.mat.duplicate()
	mat.set_shader_parameter("heat", 0.0)
	mat.set_shader_parameter("on", 0.0)
	free.material_override = mat
	ship.get_parent().add_child(free)
	var from: Transform3D = (a.arm as Node3D).global_transform.orthonormalized()
	var way: Vector3 = ship.velocity + from.basis * Vector3(3.5, 6.0, -2.5)
	var lie: Basis = a.lie
	var turn: float = a.turn
	var spin: float = maxf(a.speed, SPIN * 0.5)
	a.speed = 0.0   # nothing turns here any more: its whirr came back after the disc had left
	var move := func(t: float) -> void:
		var small := 1.0 - smoothstep(SAIL - 0.5, SAIL, t)
		var turned := turn - spin * t * (1.0 - 0.12 * t)
		var lean := Basis(Vector3.RIGHT, 0.5 * t)
		free.global_transform = Transform3D(from.basis * lean * lie * Basis(Vector3.UP, turned) * Basis.from_scale(Vector3(R, 1.0, R) * maxf(small, 0.01)), from.origin + way * t)
	move.call(0.0)
	Sfx.play("saw_disc_off", from.origin, 0.0, 0.03, free)
	if _loop != null and ship.saws.size() <= 3:   # no other arm turns: cut off with the disc, not faded
		_loop.queue_free()
		_loop = null
		_playing = ""
	var tw := free.create_tween()
	tw.tween_method(move, 0.0, SAIL, SAIL)
	tw.tween_callback(free.queue_free)


## Where the disc bites (world), and which way its rim runs there.
func _bite(a: Dictionary, victim: Node3D, part: int) -> Array:
	var mid: Vector3 = (a.arm as Node3D).global_position
	var n: Vector3 = (ship.global_basis * (a.lie as Basis).y).normalized()
	var to: Vector3 = -ship.global_basis.z
	if victim and part >= 0 and part < victim.types.size():
		to = victim.global_transform * victim.cell_pos(part) - mid
	to = to.slide(n)
	if to.length() < 0.5:
		to = (-ship.global_basis.z).slide(n)
	to = to.normalized()
	return [mid + to * R * 0.72, to.cross(n), n]


func _process(delta: float) -> void:
	var cuts := false
	var turning := {}
	for n in range(0, ship.saws.size(), 3):
		turning[ship.saws[n]] = [ship.saws[n + 1], ship.saws[n + 2]]
	for i in _arms:
		var a: Dictionary = _arms[i]
		var whole: bool = ship.hp[i] > 0.0 and not ship.ghost[i]
		if a.arm.visible and not whole and a.has("seen"):
			_sail(a)
		a.arm.visible = whole
		a.seen = true
		a.speed = move_toward(a.speed, SPIN if turning.has(i) and whole else 0.0, SPIN * delta / WIND_UP)
		if a.speed > 0.0:
			a.turn = fposmod(a.turn - a.speed * delta, TAU)
			(a.lines as Node3D).basis = (a.lie as Basis) * Basis(Vector3.UP, a.turn)
			(a.disc as Node3D).basis = (a.lie as Basis) * Basis(Vector3.UP, a.turn) * Basis.from_scale(Vector3(R, 1.0, R))
		var eats: bool = turning.has(i) and int(turning[i][0]) != 0 and a.arm.visible
		if eats != (a.heat > 0.0) or eats:
			a.heat = move_toward(a.heat, 1.0 if eats else 0.0, delta * (3.0 if eats else 0.8))
			a.mat.set_shader_parameter("heat", a.heat)
		if a.get("on", false) != turning.has(i):
			a.on = turning.has(i)   # ship.saws holds only arms with power, crew and the key held
			a.mat.set_shader_parameter("on", 1.0 if a.on else 0.0)
		if eats and not a.has("tail"):
			_fire(a)
		if a.has("tail"):
			for p in [a.tail, a.spray]:
				p.emitting = eats
			a.spot.visible = eats
			a.lamp.visible = eats
			if eats:
				cuts = true
				var at := _bite(a, ship.get_parent().ships.get(turning[i][0]) if "ships" in ship.get_parent() else null, turning[i][1])
				var aim := Basis.looking_at(at[1], at[2])
				a.tail.global_transform = Transform3D(aim, at[0])
				a.spray.global_transform = Transform3D(Basis.looking_at((ship.global_basis.z * 0.5 + at[2]).normalized(), at[1]), at[0])
				a.spot.global_position = at[0]
				a.lamp.global_position = at[0] + (at[0] - (a.arm as Node3D).global_position) * 0.6 + at[2] * 2.0
	_sound(cuts, turning)


## A disc in a hull, and a disc turning free. Aboard the ship it eats you hear it
## through your own hull, everywhere, nearer the room louder; its own crew hears
## the same cut lower; others hear it from outside.
func _sound(cuts: bool, turning: Dictionary) -> void:
	var want := "saw_cut_loop" if cuts else ("saw_free_loop" if _arms.values().any(func(a): return a.speed > SPIN * 0.3) else "")
	if _loop == null or _playing != want:
		if _loop != null:
			Sfx._fade_out(_loop, 0.15)
			_loop = null
		_playing = want
		if want == "":
			return
		_loop = Sfx.loop(want, self)
	if _loop == null:
		return
	var arena: Node = ship.arena_node
	if arena == null:
		return
	var mine: int = arena._aboard()
	var base := Sfx.level(want)
	if cuts:   # a room is through: the teeth run light for a moment, so its break stands out of the cut
		var since := Defs.game_time() - float(ship.get_meta("saw_through", -100.0))
		base -= THROUGH_DIP * (1.0 - smoothstep(0.4, 0.8, since))
	var hull := false
	for i in turning:
		var o = arena.ships.get(turning[i][0])
		if cuts and o != null and int(turning[i][0]) == mine and int(turning[i][1]) >= 0:
			# A danger to you: over the floor at the far end of any ship (0.4, as a bolted door).
			Sfx.set_hull(_loop, base, arena._ear_in(o).distance_to(o.cell_pos(turning[i][1])) * 0.4)
			hull = true
	if not hull and ship.ship_id == mine:
		Sfx.set_hull(_loop, base - (OWN_LOWER if cuts else 0.0), 0.0)
		hull = true
	_loop.bus = Sfx.cat_bus("combat", Sfx.BUS_IN if hull else Sfx.BUS_OUT)
	if not hull:
		_loop.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		_loop.volume_db = base

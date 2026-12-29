class_name PartBurst
extends RefCounted
## A part breaks (specs/fight-to-watch-plan.md): a crack, the burst, a last breath.
## What the part WAS decides the burst, so one sees what broke. Called once per part
## on every player's machine by combat_arena.part_broke, whatever broke it.
## Everything hangs on the ship and flies along with it.

## The beats, seconds after the break; sound reads the same numbers.
const CRACK := 0.0
const BURST := 0.08
const POPS := [0.08, 0.2, 0.36, 0.55]   # shells going up in a gun or launcher
const BREATH := 0.5
const END := 1.2
const LONG := 3.0     # reactors, bridges
const GAP := 0.15     # two parts of one ship within this: the second gets the small burst

const JET := preload("res://assets/shaders/burst_jet.gdshader")
const FIRE := Color(1.0, 0.55, 0.2)
const AIR := Color(0.82, 0.9, 1.0)

static var _cone: CylinderMesh = null
static var _barrel: CylinderMesh = null
static var _hex: CylinderMesh = null
static var _crate: BoxMesh = null
static var _glass: StandardMaterial3D = null
static var _arc_mat: StandardMaterial3D = null
static var count := {}   # kind -> how many (guard)


## Which kind of burst a part gets.
static func kind(type: String) -> String:
	match Defs.family(type):
		"cannon", "rocket", "bomb", "firebomb", "breachbomb", "emp", "stunner", "probe":
			return "shells"
		"thruster", "booster":
			return "engine"
		"reactor", "battery", "jump", "hyperdrive", "teleporter", "tractor", "array", "aperture":
			return "arcs"
		"shield", "ward":
			return "cells"
		"helm", "bridge", "command", "control", "medbay", "oxygen":
			return "air"
		"armor", "hull", "spikes":
			return "plates"
	if Defs.MODULES[type].has("weapon"):
		return "shells" if Defs.WEAPONS.get(Defs.MODULES[type].weapon, {}).get("type", -1) == Defs.Dmg.BALLISTIC else "gun"
	return "stuff"


static func is_large(s: Node) -> bool:
	return Defs.game_time() - float(s.get_meta("burst_at", -INF)) >= GAP


static func go(s: Node3D, i: int) -> void:
	var k := kind(s.types[i])
	count[k] = int(count.get(k, 0)) + 1
	if DisplayServer.get_name() == "headless" or not s.is_inside_tree():
		return
	var large := is_large(s)
	if large:
		s.set_meta("burst_at", Defs.game_time())
	var out := _way_out(s, i)
	var at: Vector3 = _skin(s, i, out)
	var root := Node3D.new()
	s.add_child(root)
	root.position = at + out * Unit.CELL * 0.35
	root.get_tree().create_timer(LONG + 0.6).timeout.connect(root.queue_free)
	var far := ArtFx._far_size(s, s.to_global(at))
	var size: float = Unit.CELL * pow(float(maxi(1, s.cells_of(i).size())), 0.34)
	var wide := size * far
	ArtFx.impact_flash(root, out * 0.2, Color(1.0, 0.97, 0.9), wide * (0.9 if large else 0.6), 0.1, 1.2)
	if not large:
		ArtFx.chunks(root, Vector3.ZERO, 2, 9.0, size * 0.3 * sqrt(far), 1.0, ArtFx.debris_shards(s.team))
		return
	match k:
		"shells":
			_throw(root, _barrel_mesh(), ArtFx.char_material(), out, 1, size * sqrt(far) * 0.55, 10.0, END)
			for p in POPS.size():
				var off := ArtFx._jitter(size * 0.45)
				ArtFx.flip(root, off + out * size * 0.3, wide * [0.62, 0.45, 0.5, 0.34][p], 0.4, POPS[p], 2.4, out * 4.0)
				_sparks_at(root, off, 9, 26.0, out, far, POPS[p])
		"gun":
			_throw(root, _barrel_mesh(), ArtFx.char_material(), out, 1, size * sqrt(far) * 0.55, 10.0, END)
			ArtFx.sparks(root, Vector3.ZERO, 26, 34.0, 0.6, out, 35.0, far)
			_jet(root, out, wide * 1.5, wide * 0.3, Color(1.0, 0.8, 0.5), [[BURST, 1.0], [0.3, 0.8], [BREATH, 0.0]], 1.0)
		"engine":
			var side := out.cross(Vector3.UP if absf(out.y) < 0.8 else Vector3.RIGHT).normalized()
			_jet(root, (out + side * 0.5).normalized(), wide * 2.4, wide * 0.42, FIRE, [[BURST, 1.0], [0.42, 0.9], [0.5, 0.1], [0.62, 0.7], [0.74, 0.1], [0.9, 0.45], [END, 0.0]], 1.0)
			ArtFx.sparks(root, Vector3.ZERO, 14, 22.0, 0.7, out, 60.0, far)
		"arcs":
			_arcs(root, wide * 1.5, far, LONG)
			ArtFx.flip(root, Vector3.ZERO, wide * 0.55, 0.45, BURST, 2.2, out * 3.0)
		"cells":
			_throw(root, _hex_mesh(), _glass_mat(), out, 9, wide * 0.32, 11.0, END, 70.0)
			ArtFx.sparks(root, Vector3.ZERO, 10, 18.0, 0.5, out, 80.0, far)
		"air":
			_throw(root, _glass_mesh(), _glass_mat(), out, 10, size * 0.16 * far, 16.0, END, 45.0)
			_jet(root, out, wide * 2.2, wide * 0.32, AIR, [[BURST, 0.75], [BREATH, 0.6], [END, 0.35], [LONG, 0.0]], 0.4)
		"plates":
			_throw(root, null, null, out, 3, size * 0.75 * sqrt(far), 7.0, END * 1.4, 50.0, s.team)
		_:
			_throw(root, _crate_mesh(), ArtFx.char_material(s.team), out, 5, size * 0.24 * sqrt(far), 7.0, END * 1.4, 60.0)
			_jet(root, out, wide * 1.2, wide * 0.25, AIR, [[BURST, 0.5], [END, 0.0]], 0.4)


## The way from part i into open space, in the ship's own frame.
static func _way_out(s: Node3D, i: int) -> Vector3:
	var sum := Vector3.ZERO
	for p: Vector3i in s.cells_of(i):
		for d: Vector3i in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
			var j: int = s.cell_owner.get(p + d, -1)
			if j != i and (j < 0 or s.ghost[j]):
				sum += Vector3(d)
	if sum.length() < 0.1:   # deep inside: up through the deck, the side one mostly sees
		return Vector3.UP if s.cell_pos(i).y >= -0.1 else Vector3.DOWN
	return sum.normalized() if sum.length() > 0.01 else Vector3.UP


## Where the burst comes out: the part itself, or the plates over it if it lies inside.
static func _skin(s: Node3D, i: int, out: Vector3) -> Vector3:
	var p: Vector3i = s.cells_of(i)[0]
	var way := Vector3i.ZERO
	way[out.abs().max_axis_index()] = int(signf(out[out.abs().max_axis_index()]))
	var top := 0
	for k in range(1, 7):
		var j: int = s.cell_owner.get(p + way * k, -1)
		if j >= 0 and j != i and not s.ghost[j]:
			top = k
	return s.cell_pos(i) + Vector3(way) * top * Unit.CELL


static func _sparks_at(root: Node3D, at: Vector3, n: int, speed: float, out: Vector3, far: float, wait: float) -> void:
	root.get_tree().create_timer(wait).timeout.connect(func():
		if is_instance_valid(root):
			ArtFx.sparks(root, at, n, speed, 0.45, out, 70.0, far))


## Pieces thrown out of the part; null = plates of the hull in the team's paint.
static func _throw(root: Node3D, mesh: Mesh, mat: Material, out: Vector3, n: int, size: float, speed: float, life: float, spread := 25.0, team := -1) -> void:
	for q in n:
		var m := MeshInstance3D.new()
		m.mesh = mesh if mesh != null else ArtFx.debris_shards(team)[q % 6]
		if mat != null:
			m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.scale = Vector3.ONE * size * randf_range(0.7, 1.15)
		m.rotation = Vector3(randf(), randf(), randf()) * TAU
		root.add_child(m)
		var axis := out.cross(ArtFx._jitter(1.0)).normalized()
		var v := out.rotated(axis if axis.length() > 0.5 else Vector3.UP, deg_to_rad(randf_range(0.2, 1.0) * spread)) * speed * randf_range(0.6, 1.1)
		var spin := ArtFx._jitter(7.0)
		var turn := m.rotation
		var full := m.scale
		var tw := m.create_tween()
		tw.tween_method(func(t: float):
			m.position = v * maxf(0.0, t - BURST)
			m.rotation = turn + spin * t
			m.scale = full * (1.0 - smoothstep(life * 0.7, life, t)) + Vector3.ONE * 0.001
		, 0.0, life, life)
		tw.tween_callback(m.queue_free)


## A jet along `out`; `beats` = [[second, strength], ...], straight lines between them.
static func _jet(root: Node3D, out: Vector3, length: float, radius: float, col: Color, beats: Array, rough: float) -> void:
	if _cone == null:
		_cone = CylinderMesh.new()
		_cone.top_radius = 1.0       # wide at the far end
		_cone.bottom_radius = 0.22
		_cone.height = 1.0
		_cone.cap_top = false
		_cone.cap_bottom = false
		_cone.radial_segments = 14
		_cone.rings = 1
	var m := MeshInstance3D.new()
	m.mesh = _cone
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = JET
	mat.set_shader_parameter("col", col)
	mat.set_shader_parameter("rough", rough)
	mat.set_shader_parameter("seed", randf() * 50.0)
	mat.set_shader_parameter("power", 0.0)
	m.material_override = mat
	m.basis = Basis(Quaternion(Vector3.UP, out)).scaled_local(Vector3(radius, length, radius))
	m.position = out * length * 0.5
	root.add_child(m)
	var tw := m.create_tween()
	var was := 0.0
	var t := 0.0
	for b: Array in beats:
		tw.tween_method(func(a: float): mat.set_shader_parameter("power", a), was, float(b[1]), maxf(0.01, float(b[0]) - t))
		was = b[1]
		t = b[0]
	tw.tween_callback(m.queue_free)


## White-blue arcs that jump over the plates round the part, ever more seldom.
static func _arcs(root: Node3D, reach: float, far: float, life: float) -> void:
	if _arc_mat == null:
		_arc_mat = StandardMaterial3D.new()
		_arc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_arc_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_arc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_arc_mat.albedo_color = Color(1.3, 1.6, 2.2)
	var t := BURST
	while t < life:
		root.get_tree().create_timer(t).timeout.connect(func():
			if is_instance_valid(root):
				_arc(root, reach, 0.09 * far))
		t += randf_range(0.05, 0.1) * (1.0 + 6.0 * t / life)


static func _arc(root: Node3D, reach: float, thick: float) -> void:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in 2:
		var to := ArtFx._jitter(1.0).normalized() * reach * randf_range(0.6, 1.0)
		var p := Vector3.ZERO
		for q in 6:
			var next := to * (q + 1) / 6.0 + ArtFx._jitter(reach * 0.13)
			var wide := (next - p).cross(ArtFx._jitter(1.0)).normalized() * thick
			var up := (next - p).cross(wide).normalized() * thick
			for w: Vector3 in [wide, up]:   # a cross, so it shows from everywhere
				for v: Vector3 in [p - w, p + w, next + w, p - w, next + w, next - w]:
					im.surface_add_vertex(v)
			p = next
	im.surface_end()
	var m := MeshInstance3D.new()
	m.mesh = im
	m.material_override = _arc_mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)
	root.get_tree().create_timer(0.07).timeout.connect(m.queue_free)


static func _barrel_mesh() -> Mesh:
	if _barrel == null:
		_barrel = CylinderMesh.new()
		_barrel.top_radius = 0.16
		_barrel.bottom_radius = 0.24
		_barrel.height = 2.0
		_barrel.radial_segments = 8
		_barrel.rings = 1
	return _barrel


static func _hex_mesh() -> Mesh:
	if _hex == null:
		_hex = CylinderMesh.new()
		_hex.top_radius = 1.0
		_hex.bottom_radius = 1.0
		_hex.height = 0.06
		_hex.radial_segments = 6
		_hex.rings = 1
	return _hex


static func _glass_mesh() -> Mesh:
	return ArtFx._shards()[0]


static func _glass_mat() -> Material:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glass.albedo_color = Color(0.85, 0.94, 1.0, 0.75)
	return _glass


static func _crate_mesh() -> Mesh:
	if _crate == null:
		_crate = BoxMesh.new()
		_crate.size = Vector3(1.0, 0.8, 1.3)
	return _crate

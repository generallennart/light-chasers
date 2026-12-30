class_name PartBurst
extends RefCounted
## A part breaks (specs/fight-to-watch-plan.md): a crack, the burst, a last breath.
## What the part WAS decides the burst, so one sees what broke. Called once per part
## on every player's machine by combat_arena.part_broke, whatever broke it.
## Everything hangs on the ship and flies along with it.

## The beats, seconds after the break; sound reads the same numbers.
const CRACK := 0.0
const BURST := 0.08
const BREATH := 0.5
const END := 1.2
const LONG := 3.0     # reactors, bridges

const JET := preload("res://assets/shaders/burst_jet.gdshader")
const FIRE := Color(1.0, 0.55, 0.2)
const AIR := Color(0.82, 0.9, 1.0)

static var _cone: CylinderMesh = null
static var _barrel: CylinderMesh = null
static var _hex: ArrayMesh = null
static var _crate: BoxMesh = null
static var _steel: StandardMaterial3D = null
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


static func go(s: Node3D, i: int) -> void:
	var k := kind(s.types[i])
	count[k] = int(count.get(k, 0)) + 1
	if DisplayServer.get_name() == "headless" or not s.is_inside_tree():
		return
	if not s.alive:
		return   # its death has a show of its own
	var out := _way_out(s, i)
	if out == Vector3.ZERO:
		return   # deep inside: nothing shows through the hull (vision, 30 Dec)
	var large := BreakSound.large(s, i)
	var at: Vector3 = s.cell_pos(i) + out * _half(s, i, out)
	var root := Node3D.new()
	s.add_child(root)
	root.position = at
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
			_throw(root, _barrel_mesh(), ArtFx.char_material(), out, 1, size * far * 0.5, 6.0 * far, END)
			for p in Defs.SHELL_POPS.size():
				var off := ArtFx._jitter(size * 0.45)
				ArtFx.flip(root, off + out * size * 0.3, wide * [0.62, 0.45, 0.5, 0.34][p], 0.4, Defs.SHELL_POPS[p], 2.4, out * 4.0)
				_sparks_at(root, off, 9, 26.0, out, far, Defs.SHELL_POPS[p])
		"gun":
			_throw(root, _barrel_mesh(), ArtFx.char_material(), out, 1, size * far * 0.5, 6.0 * far, END)
			ArtFx.sparks(root, Vector3.ZERO, 26, 34.0, 0.6, out, 35.0, far)
			_jet(root, out, wide * 1.8, wide * 0.5, Color(1.0, 0.8, 0.5), [[BURST, 1.0], [0.3, 0.8], [BREATH, 0.0]], 1.0)
		"engine":
			var side := out.cross(Vector3.UP if absf(out.y) < 0.8 else Vector3.RIGHT).normalized()
			_jet(root, (out + side * 0.5).normalized(), wide * 2.6, wide * 0.7, FIRE, _sputter(), 1.0)
			ArtFx.sparks(root, Vector3.ZERO, 14, 22.0, 0.7, out, 60.0, far)
		"arcs":
			_arcs(root, wide * 1.5, far, LONG)
			ArtFx.flip(root, Vector3.ZERO, wide * 0.55, 0.45, BURST, 2.2, out * 3.0)
		"cells":
			_cells(root, out, wide * 0.42)
			ArtFx.sparks(root, Vector3.ZERO, 10, 18.0, 0.5, out, 80.0, far)
		"air":
			_throw(root, _glass_mesh(), _glass_mat(), out, 10, size * 0.2 * far, 9.0 * far, END, 45.0)
			_jet(root, out, wide * 2.4, wide * 0.5, AIR, [[BURST, 0.75], [BREATH, 0.6], [END, 0.35], [LONG, 0.0]], 0.4)
		"plates":
			_throw(root, null, _steel_mat(), out, 4, size * 0.6 * far, 4.0 * far, END * 1.4, 50.0)
		_:
			_throw(root, _crate_mesh(), _steel_mat(), out, 6, size * 0.2 * far, 4.0 * far, END * 1.4, 60.0)
			_jet(root, out, wide * 1.2, wide * 0.25, AIR, [[BURST, 0.5], [END, 0.0]], 0.4)


## The way from part i into open space, in the ship's own frame: of its open sides the
## one that looks at you most, leaning over the edge it stands at. ZERO = none is open.
static func _way_out(s: Node3D, i: int) -> Vector3:
	var open := {}
	for p: Vector3i in s.cells_of(i):
		for d: Vector3i in BreakSound.DIRS:
			var j: int = s.cell_owner.get(p + d, -1)
			if j != i and (j < 0 or s.part_gone(j)):
				open[d] = true
	if open.is_empty():
		return Vector3.ZERO
	var cam: Camera3D = PhenomenaArt.main_view(s).get("cam")
	if cam == null:
		cam = s.get_viewport().get_camera_3d()
	var eye: Vector3 = (s.to_local(cam.global_position) - s.cell_pos(i)).normalized() if cam else Vector3.UP
	var best := Vector3.ZERO
	for d: Vector3i in open:
		if best == Vector3.ZERO or Vector3(d).dot(eye) > best.dot(eye):
			best = Vector3(d)
	var lean := Vector3.ZERO
	for d: Vector3i in open:
		if not open.has(-d) and Vector3(d) != best:
			lean += Vector3(d)
	return (best + lean * 0.7).normalized()


## From the middle of part i to its skin along `out`, metres.
static func _half(s: Node3D, i: int, out: Vector3) -> float:
	var e: Vector3 = Vector3(s.sizes[i]) * Unit.CELL * 0.5
	return e.x * absf(out.x) + e.y * absf(out.y) + e.z * absf(out.z)


## An engine's flame: out at once, then two sputters where the recording has them.
static func _sputter() -> Array:
	var a := [[BURST, 1.0], [Defs.ENGINE_SPUTTERS[0] - 0.12, 0.85], [Defs.ENGINE_SPUTTERS[0] - 0.02, 0.05]]
	for t: float in Defs.ENGINE_SPUTTERS:
		a += [[t + 0.04, 0.75], [t + 0.2, 0.05]]
	return a + [[END, 0.0]]


static func _sparks_at(root: Node3D, at: Vector3, n: int, speed: float, out: Vector3, far: float, wait: float) -> void:
	root.get_tree().create_timer(wait).timeout.connect(func():
		if is_instance_valid(root):
			ArtFx.sparks(root, at, n, speed, 0.45, out, 70.0, far))


## Pieces thrown out of the part; null = bent plates.
static func _throw(root: Node3D, mesh: Mesh, mat: Material, out: Vector3, n: int, size: float, speed: float, life: float, spread := 25.0) -> void:
	for q in n:
		var m := MeshInstance3D.new()
		m.mesh = mesh if mesh != null else ArtFx._shards()[q % 6]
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


## One cell of a shield: a six-sided rim with a breath of light in it, facing +Z.
static func _hex_mesh() -> Mesh:
	if _hex == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for q in 6:
			var a := Vector3.RIGHT.rotated(Vector3.BACK, TAU * q / 6.0)
			var b := Vector3.RIGHT.rotated(Vector3.BACK, TAU * (q + 1) / 6.0)
			for v: Array in [[a, 1.0], [b, 1.0], [b * 0.8, 1.0], [a, 1.0], [b * 0.8, 1.0], [a * 0.8, 1.0], [a * 0.8, 0.16], [b * 0.8, 0.16], [Vector3.ZERO, 0.05]]:
				st.set_color(Color(0.75, 0.92, 1.0, v[1]))
				st.add_vertex(v[0])
		_hex = st.commit()
	return _hex


## A shield generator is gone: a patch of its shield stands in the open for a moment and
## its cells go out one after the other, each tipping away.
static func _cells(root: Node3D, out: Vector3, size: float) -> void:
	var face := Basis.looking_at(-out, Vector3.UP if absf(out.y) < 0.9 else Vector3.RIGHT)
	var spots := [Vector2.ZERO]
	for q in 6:
		spots.append(Vector2.from_angle(TAU * (q + 0.5) / 6.0) * 1.76)
	for q in 3:
		spots.append(Vector2.from_angle(TAU * q / 3.0 + 0.3) * 3.05)
	spots.shuffle()
	for k in spots.size():
		var m := MeshInstance3D.new()
		m.mesh = _hex_mesh()
		var mat := _glass_mat().duplicate() as StandardMaterial3D
		mat.vertex_color_use_as_albedo = true
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(1, 1, 1, 0)
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.basis = face.scaled_local(Vector3.ONE * size)
		var at: Vector3 = face * Vector3(spots[k].x, spots[k].y, 0.0) * size + out * size * (1.2 - 0.12 * spots[k].length_squared())
		m.position = at
		root.add_child(m)
		var off := BURST + (END - BURST) * (0.25 + 0.75 * k / spots.size())
		var tip: Vector3 = (face * Vector3(randf_range(-1, 1), randf_range(-1, 1), 0)).normalized()
		var tw := m.create_tween()
		tw.tween_method(func(t: float):
			var gone := clampf((t - off) / 0.3, 0.0, 1.0)
			mat.albedo_color.a = smoothstep(0.0, BURST, t) * (1.0 - gone)
			m.position = at + out * gone * size * 1.2
			m.basis = (Basis(tip, gone * 1.4) * face).scaled_local(Vector3.ONE * size)
		, 0.0, off + 0.3, off + 0.3)
		tw.tween_callback(m.queue_free)


static func _glass_mesh() -> Mesh:
	return ArtFx._shards()[0]


static func _glass_mat() -> Material:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glass.albedo_color = Color(0.85, 0.94, 1.0, 0.6)
	return _glass


## Bare steel, pale even on the side away from the star: it has to be told from the hull.
static func _steel_mat() -> Material:
	if _steel == null:
		_steel = StandardMaterial3D.new()
		_steel.albedo_color = Color(0.74, 0.73, 0.7)
		_steel.metallic = 0.3
		_steel.roughness = 0.6
		_steel.cull_mode = BaseMaterial3D.CULL_DISABLED
		_steel.emission_enabled = true
		_steel.emission = Color(0.2, 0.2, 0.195)
	return _steel


static func _crate_mesh() -> Mesh:
	if _crate == null:
		_crate = BoxMesh.new()
		_crate.size = Vector3(1.0, 0.8, 1.3)
	return _crate

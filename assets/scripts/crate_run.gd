class_name CrateRun
extends Node3D
## The load goes ashore: while a docked ship's hold empties, a few crates rise out of it,
## swing over its deck and go down into the Outpost's dock (specs/first-ten-minutes-plan.md).
## They stand for the whole load, their lid shows which ore it is. Pictures only: what is
## unloaded, and when, is the economy's (start / stop on every screen).

signal landed(at: Vector3)   # one crate went into the dock (it rings by itself, DockSound)

const MOST := 6          # a visit
const EVERY := 0.8       # s between two: 40 units go over in a second, a full Prospector is about five crates
const WAY := 3.5         # s from ship to dock, however far
const SIZE := 2.4        # m
const SEEN := 700.0      # m from the eye: no crate starts farther off

var ship: Node3D
var base: Node3D
var ore := ""
var _left := MOST
var _wait := 0.0
var _under_way: Array = []   # [node, s, s it takes, four points in the base's space]

static var _meshes := {}


static func start(s: Node3D, b: Node3D, material: String) -> CrateRun:
	var c := CrateRun.new()
	c.name = "CrateRun"
	c.ship = s
	c.base = b
	c.ore = material
	b.add_child(c)
	return c


## The hold is empty, the store full or the ship gone: those under way still arrive.
func stop() -> void:
	_left = 0


func _process(delta: float) -> void:
	if not is_instance_valid(ship) or not ship.alive or not base.alive:
		stop()
	_wait -= delta
	if _left > 0 and _wait <= 0.0:
		_wait = EVERY
		_left -= 1
		var eye: Camera3D = PhenomenaArt.main_view(self).get("cam")
		eye = eye if eye else get_viewport().get_camera_3d()
		if eye and eye.global_position.distance_to(base.global_position) < SEEN:
			_send()
	# Who walks in the open ship or base sees rooms, not what swings over their roof.
	var inside: bool = is_instance_valid(ship) and ship._cutaway != -999 or base._cutaway != -999
	for k in range(_under_way.size() - 1, -1, -1):
		var c: Array = _under_way[k]
		(c[0] as MeshInstance3D).layers = Clarity.LAYER_OUTSIDE if inside else 1
		c[1] += delta
		var t: float = minf(c[1] / c[2], 1.0)
		(c[0] as Node3D).position = _along(c[3], t * t * (3.0 - 2.0 * t))
		if t >= 1.0:
			var at: Vector3 = (c[0] as Node3D).global_position
			landed.emit(at)
			if base.arena_node != null:
				DockSound.crate(base.arena_node, ship, base, at, _left <= 0 and _under_way.size() == 1)
			c[0].queue_free()
			_under_way.remove_at(k)
	if _left <= 0 and _under_way.is_empty():
		queue_free()


func _send() -> void:
	var from := _hatch(ship, "cargo", base)
	var to := _hatch(base, "dock", ship)
	var way: float = from[0].distance_to(to[0])
	var lift := clampf(way * 0.35, 8.0, 30.0)
	var path: Array = [from[0], from[0] + from[1] * lift, to[0] + to[1] * lift, to[0]].map(func(p: Vector3) -> Vector3: return base.to_local(p))
	var crate := MeshInstance3D.new()
	crate.mesh = _crate(ore)
	add_child(crate)
	crate.position = path[0]
	_under_way.append([crate, 0.0, WAY, path])


static func _along(p: Array, t: float) -> Vector3:
	return (p[0] as Vector3).bezier_interpolate(p[1], p[2], p[3], t)


## Where goods leave or enter: the middle of such a part, and the way out of it, up if
## its roof is free, else through the free side that looks most to the other one.
static func _hatch(s: Node3D, family: String, other: Node3D) -> Array:
	var full := {}
	var at := -1
	for i in s.types.size():
		if s.hp[i] > 0.0:
			for x in s.sizes[i].x:
				for y in s.sizes[i].y:
					for z in s.sizes[i].z:
						full[s.cells[i] + Vector3i(x, y, z)] = i
			if at < 0 and Defs.family(s.types[i]) == family:
				at = i
	if at < 0:
		return [s.global_position, s.global_basis.y]
	var to: Vector3 = s.global_basis.inverse() * (other.global_position - s.global_position).normalized()
	var out := Vector3.UP
	var best := -INF
	for d: Vector3i in [Vector3i.UP, Vector3i.RIGHT, Vector3i.LEFT, Vector3i.FORWARD, Vector3i.BACK, Vector3i.DOWN]:
		var c: Vector3i = s.cells[at] + d * (s.sizes[at] if d.x + d.y + d.z > 0 else Vector3i.ONE)
		var worth: float = Vector3(d).dot(to) + (2.0 if d == Vector3i.UP else 0.0)
		for k in 6:
			if full.has(c + d * k):
				worth = -9.0
		if worth > best:
			best = worth
			out = Vector3(d)
	return [s.to_global(s.cell_pos(at)), (s.global_basis * out).normalized()]


## A steel crate: dark sides in a pale frame, on every side the ore's own form as on its
## stones (Asteroids), and one steady lamp above.
static func _crate(material: String) -> Mesh:
	if _meshes.has(material):
		return _meshes[material]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := SIZE * 0.5
	_box(st, Vector3.ZERO, Vector3.ONE * SIZE * 0.92, Color(0.3, 0.3, 0.31))
	for a: float in [-1.0, 1.0]:
		for b: float in [-1.0, 1.0]:
			_box(st, Vector3(a, 0, b) * h * 0.92, Vector3(0.12, 1.0, 0.12) * SIZE, Color(0.72, 0.73, 0.74))
			_box(st, Vector3(a, b, 0) * h * 0.92, Vector3(0.12, 0.12, 1.0) * SIZE, Color(0.72, 0.73, 0.74))
			_box(st, Vector3(0, a, b) * h * 0.92, Vector3(1.0, 0.12, 0.12) * SIZE, Color(0.72, 0.73, 0.74))
	var round_one := 8 if material == "volatiles" else 4
	for d: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var at := Transform3D(Basis(Quaternion(Vector3.UP, d)) * Basis(Vector3.UP, PI / round_one), d * h * 1.02)
		for k in range(1, round_one - 1):
			for q: int in [0, k + 1, k]:
				st.set_color(Color(0.86, 0.86, 0.84))
				st.add_vertex(at * (Vector3(cos(q * TAU / round_one), 0, -sin(q * TAU / round_one)) * SIZE * 0.3))
	st.generate_normals()
	var mesh := st.commit()
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.vertex_color_is_srgb = true
	steel.roughness = 0.8
	steel.emission_enabled = true
	steel.emission = Color(0.1, 0.1, 0.1)
	mesh.surface_set_material(0, steel)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a: float in [-1.0, 1.0]:
		_box(st, Vector3(a, 1.1, a) * h * 0.92, Vector3.ONE * 0.3, Color.WHITE)
	st.commit(mesh)
	var lamp := StandardMaterial3D.new()
	lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp.albedo_color = CacheRack.LAMP
	mesh.surface_set_material(1, lamp)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	box.size = Vector3.ONE * SIZE * 1.16
	box.flip_faces = true   # seen from inside: a dark edge round the crate, before a bright world too
	st.append_from(box, 0, Transform3D.IDENTITY)
	st.commit(mesh)
	var edge := StandardMaterial3D.new()
	edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	edge.albedo_color = Color(0.03, 0.03, 0.035)
	mesh.surface_set_material(2, edge)
	_meshes[material] = mesh
	return mesh


static func _box(st: SurfaceTool, at: Vector3, size: Vector3, col: Color) -> void:
	var b := BoxMesh.new()
	b.size = size
	var faces := b.get_faces()
	for v in faces:
		st.set_color(col)
		st.add_vertex(at + v)

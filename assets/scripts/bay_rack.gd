class_name BayRack
extends Node3D
## A drone bay's rack (make_rooms.py drone_bay). On the stand in its middle is the
## drone you start, awake and whole, its lights on while the bay has power. The
## spares lie folded and small in two nests at its foot. The one that is out is
## gone from the stand, and its outline lies there instead: the room says what
## the bay's line says (QA round 51). Lost for good, a spare takes its place.
## In the third gap is the socket for the battery that starts one: an empty
## battery's outline while the bay waits, the battery itself while a drone is
## out. It calls (the sockets' amber ring) only when you carry one it would take.

const TOP := 0.67        # the stand's plate
const NEST := 0.255      # the nests' floor
const NESTS := [PI, PI / 3.0]      # turned from -Z, as in make_rooms.py
const OUT := 0.50        # m from the middle
const WIDE := 1.0        # m, the one on the stand fits in this ...
const HIGH := 0.75       # ... and under this
const SPARE := 0.42      # a spare
const LIT := Color(0.86, 0.95, 1.0)

static var _baked := {}   # [team, kind, folded, asleep] -> [[mesh, material], ...]
static var _flat := {}    # [team, kind] -> [line, inside]
static var _bar_lit: StandardMaterial3D
static var _bar_dark: StandardMaterial3D

const POST := Vector3(-0.44, 0, -0.26)     # in the gap between the two nests
const POST_H := 0.50

var _cell: Node3D
var _hollow: Node3D
var _ring: MeshInstance3D
var _awake: Node3D
var _asleep: Node3D
var _gone: Node3D
var _rim: MeshInstance3D
var _bodies: Array[Node3D] = []
var _bars: Array[MeshInstance3D] = []
var _shown := []


static func make(team: int, kind: String) -> BayRack:
	var r := BayRack.new()
	r.name = "BayRack"
	if _bar_lit == null:
		_bar_lit = StandardMaterial3D.new()
		_bar_lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bar_lit.albedo_color = LIT
		_bar_dark = StandardMaterial3D.new()
		_bar_dark.albedo_color = Color(0.05, 0.055, 0.06)
	r._awake = r._body(_baked_body(team, kind, false, false), WIDE, Vector3(0, TOP, 0), 0.0)
	r._asleep = r._body(_baked_body(team, kind, false, true), WIDE, Vector3(0, TOP, 0), 0.0)
	r._gone = r._outline(_baked_body(team, kind, false, true), [team, kind])
	var ring := TorusMesh.new()
	ring.inner_radius = 0.355
	ring.outer_radius = 0.40
	ring.rings = 28
	ring.ring_segments = 6
	r._rim = MeshInstance3D.new()
	r._rim.mesh = ring
	r._rim.position = Vector3(0, TOP - 0.01, 0)
	r._rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	r.add_child(r._rim)
	var bar := BoxMesh.new()
	bar.size = Vector3(0.34, 0.05, 0.04)
	for a: float in NESTS:
		var turn := Basis(Vector3.UP, a)
		r._bodies.append(r._body(_baked_body(team, kind, true, true), SPARE, turn * Vector3(0, NEST, -OUT), a))
		var b := MeshInstance3D.new()
		b.mesh = bar
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.transform = Transform3D(turn, turn * Vector3(0, NEST - 0.01, -0.66))
		r.add_child(b)
		r._bars.append(b)
	r._socket()
	r.follow(BayDrones.BODIES, true, false)
	return r


## A baked figure under a node of its own, as large as fits in wide metres,
## standing on `foot`.
func _body(parts: Array, wide: float, foot: Vector3, turn: float) -> Node3D:
	var box := _box(parts)
	var k := minf(wide / maxf(box.size.x, box.size.z), HIGH / box.size.y)
	var n := Node3D.new()
	var mid := box.get_center()
	n.transform = Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * k), foot) * Transform3D(Basis.IDENTITY, -Vector3(mid.x, box.position.y, mid.z))
	for part in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = part[0]
		mi.material_override = part[1]
		n.add_child(mi)
	add_child(n)
	return n


static func _box(parts: Array) -> AABB:
	var box: AABB = (parts[0][0] as Mesh).get_aabb()
	for part in parts:
		box = box.merge((part[0] as Mesh).get_aabb())
	return box


## The empty place: the body's own shape from above, flat on the plate, a pale
## line round nothing.
func _outline(parts: Array, key: Array) -> Node3D:
	var box := _box(parts)
	var k := minf(WIDE / maxf(box.size.x, box.size.z), HIGH / box.size.y)
	if not _flat.has(key):
		var two := []
		for pale in [true, false]:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for a in 12 if pale else 1:   # the line: the shape pushed out all round
				var off := Vector3(cos(a * TAU / 12.0), 0, sin(a * TAU / 12.0)) * (0.022 / k if pale else 0.0)
				for part in parts:
					for n in (part[0] as Mesh).get_surface_count():
						st.append_from(part[0], n, Transform3D(Basis.from_scale(Vector3(1, 0.002, 1)), off - box.get_center() * Vector3(1, 0.002, 1)))
			two.append(st.commit())
		_flat[key] = two
	var n := Node3D.new()
	n.position.y = TOP + 0.008
	n.scale = Vector3.ONE * k
	for layer in 2:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.72, 0.78, 0.84) if layer == 0 else Color(0.10, 0.10, 0.11)
		var mi := MeshInstance3D.new()
		mi.mesh = _flat[key][layer]
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position.y = layer * 0.008 / k
		n.add_child(mi)
	add_child(n)
	return n


func _socket() -> void:
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.07, 0.075, 0.09)
	dark.roughness = 0.6
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = Color(0.55, 0.60, 0.66)
	var post := Node3D.new()
	post.position = POST
	add_child(post)
	_slab(post, Vector3(0, POST_H * 0.5, 0), Vector3(0.12, POST_H, 0.12), dark)
	_slab(post, Vector3(0, POST_H, 0), Vector3(0.30, 0.05, 0.24), dark)
	_slab(post, Vector3(0, POST_H + 0.26, -0.10), Vector3(0.30, 0.52, 0.03), dark)
	_hollow = Node3D.new()
	_hollow.position = Vector3(0, POST_H + 0.25, -0.08)
	post.add_child(_hollow)
	for q: Array in [[Vector3(-0.085, -0.02, 0), Vector3(0.022, 0.34, 0.01)], [Vector3(0.085, -0.02, 0), Vector3(0.022, 0.34, 0.01)], [Vector3(0, -0.19, 0), Vector3(0.192, 0.022, 0.01)],
			[Vector3(0, 0.15, 0), Vector3(0.192, 0.022, 0.01)], [Vector3(0, 0.185, 0), Vector3(0.08, 0.05, 0.01)]]:
		_slab(_hollow, q[0], q[1], pale)
	_cell = CrewProps.make("battery")
	_cell.position = Vector3(0, POST_H + 0.175, 0.01)
	post.add_child(_cell)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.20
	ring.outer_radius = 0.235
	ring.rings = 20
	ring.ring_segments = 6
	_ring = MeshInstance3D.new()
	_ring.mesh = ring
	_ring.position = Vector3(0, POST_H + 0.03, 0)
	_ring.material_override = CrewArt.glow_mat(CrewArt.WANT, 2.0, 1.0)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	post.add_child(_ring)
	socket(false, false)


static func _slab(to: Node3D, at: Vector3, size: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(mi)


## full = a battery is in it (its drone is out), wants = you carry one for it.
func socket(full: bool, wants: bool) -> void:
	_cell.visible = full
	_hollow.visible = not full
	_ring.visible = wants


## left = bodies in the bay, on = it has power, out = one of its drones is at work.
func follow(left: int, on: bool, out: bool) -> void:
	if _shown == [left, on, out]:
		return
	_shown = [left, on, out]
	var ready := left > 0 and not out
	_awake.visible = ready and on
	_asleep.visible = ready and not on
	_gone.visible = not ready
	_rim.material_override = _bar_lit if ready and on else _bar_dark
	for k in _bodies.size():
		_bodies[k].visible = k < left - (0 if out else 1)
		_bars[k].material_override = _bar_lit if on and _bodies[k].visible else _bar_dark


## One body as few meshes: a mesh for each material, once per team.
static func _baked_body(team: int, kind: String, folded: bool, asleep: bool) -> Array:
	var key := [team, kind, folded, asleep]
	if _baked.has(key):
		return _baked[key]
	var fig: Node3D
	if OutDrones.is_out(kind):
		fig = FlyerArt.figure(team, kind)
		if folded:
			FlyerArt.pose(fig, false, Vector3.ZERO, Vector3.ZERO, 9.0)
		for flame: Node3D in fig.get_meta("flames", []):
			flame.visible = false
	else:
		fig = WalkerArt.figure(team, kind)
		WalkerArt.pose(fig, "fold" if folded else ("off" if asleep and kind == "mend" else "idle"), 0.0, 0.0, 9.0)
	var tools := {}
	for mi: MeshInstance3D in fig.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "ink" or not mi.visible:
			continue                                  # its material decides below
		var at := mi.transform
		var up := mi.get_parent()
		while up != fig:
			at = (up as Node3D).transform * at
			up = up.get_parent()
		for m: MeshInstance3D in [mi] + mi.get_children():
			var mat: Material = m.material_override
			if asleep and mi in fig.get_meta("lights", []):
				mat = fig.get_meta("dark")
			if not tools.has(mat):
				tools[mat] = SurfaceTool.new()
				tools[mat].begin(Mesh.PRIMITIVE_TRIANGLES)
			for k in m.mesh.get_surface_count():
				(tools[mat] as SurfaceTool).append_from(m.mesh, k, at)
	var out := []
	for mat in tools:
		out.append([(tools[mat] as SurfaceTool).commit(), mat])
	fig.free()
	_baked[key] = out
	return out

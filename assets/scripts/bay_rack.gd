class_name BayRack
extends Node3D
## A drone bay's rack: a low drum with three nests (make_rooms.py drone_bay). A
## folded body sits in a nest for every one the ship has left, with a lit bar on
## the rim before it. An empty nest is an empty nest, its bar dark. All round and
## low, not in a row: from every door you count them, none hides another. The
## one that walks out is gone from here in that moment (BayDrones, drone_rack).
## Between two nests stands the socket for the battery that starts one: an empty
## battery's outline while the bay waits, the battery itself while a drone is
## out. It calls (the sockets' amber ring) only when you carry one it would take.

const SMALL := 0.85      # folded bodies: three on a drum of one tile
const OUT := 0.37        # m from the middle
const TOP := 0.31        # the drum's top
const SIT := {"mend": 0.17, "watch": 0.2, "guard": 0.2, "fight": 0.16}      # the body's middle over it
const LIT := Color(0.86, 0.95, 1.0)

static var _baked := {}   # [team, kind] -> [[mesh, material], ...]
static var _bar_lit: StandardMaterial3D
static var _bar_dark: StandardMaterial3D

const POST := Vector3(0.52, 0, -0.30)     # between two nests, behind the drum for the crew's camera
const POST_H := 0.60

var _cell: Node3D
var _hollow: Node3D
var _ring: MeshInstance3D
var _bodies: Array[Node3D] = []
var _bars: Array[MeshInstance3D] = []
var _shown := [-1, false]


static func make(team: int, kind: String) -> BayRack:
	var r := BayRack.new()
	r.name = "BayRack"
	if _bar_lit == null:
		_bar_lit = StandardMaterial3D.new()
		_bar_lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bar_lit.albedo_color = LIT
		_bar_dark = StandardMaterial3D.new()
		_bar_dark.albedo_color = Color(0.05, 0.055, 0.06)
	var bar := BoxMesh.new()
	bar.size = Vector3(0.5, 0.09, 0.05)
	for k in BayDrones.BODIES:
		var turn := Basis(Vector3.UP, -k * TAU / BayDrones.BODIES)
		var nest := Node3D.new()
		nest.transform = Transform3D(turn.scaled(Vector3.ONE * SMALL), turn * Vector3(0, TOP + SIT[kind], -OUT))
		for part in _folded(team, kind):
			var mi := MeshInstance3D.new()
			mi.mesh = part[0]
			mi.material_override = part[1]
			nest.add_child(mi)
		r.add_child(nest)
		r._bodies.append(nest)
		var b := MeshInstance3D.new()
		b.mesh = bar
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.transform = Transform3D(turn, turn * Vector3(0, TOP - 0.01, -0.675))
		r.add_child(b)
		r._bars.append(b)
	r._socket()
	r.follow(BayDrones.BODIES, true)
	return r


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


## bodies left; on = the bay has power.
func follow(left: int, on: bool) -> void:
	if _shown[0] == left and _shown[1] == on:
		return
	_shown = [left, on]
	for k in _bodies.size():
		_bodies[k].visible = k < left
		_bars[k].material_override = _bar_lit if on and k < left else _bar_dark


## One folded body as few meshes: a mesh for each material, once per team.
static func _folded(team: int, kind: String) -> Array:
	var key := [team, kind]
	if _baked.has(key):
		return _baked[key]
	var fig: Node3D
	var whole := Transform3D.IDENTITY
	if OutDrones.is_out(kind):
		fig = FlyerArt.figure(team, kind)
		FlyerArt.pose(fig, false, Vector3.ZERO, Vector3.ZERO, 9.0)
		whole = Transform3D(Basis.from_scale(Vector3.ONE * FlyerArt.NEST), Vector3(0, 0, -0.06))   # far bigger than the room: small and folded here
	else:
		fig = WalkerArt.figure(team, kind)
		WalkerArt.pose(fig, "fold", 0.0, 0.0, 9.0)
	var tools := {}
	for mi: MeshInstance3D in fig.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "ink" or not mi.visible:
			continue                                  # its material decides below
		var at := mi.transform
		var up := mi.get_parent()
		while up != fig:
			at = (up as Node3D).transform * at
			up = up.get_parent()
		at = whole * at
		for m: MeshInstance3D in [mi] + mi.get_children():
			var mat: Material = m.material_override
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

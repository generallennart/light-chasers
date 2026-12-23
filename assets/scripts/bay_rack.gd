class_name BayRack
extends Node3D
## A drone bay's rack: a low drum with three nests (make_rooms.py drone_bay). A
## folded body sits in a nest for every one the ship has left, with a lit bar on
## the rim before it. An empty nest is an empty nest, its bar dark. All round and
## low, not in a row: from every door you count them, none hides another. The
## one that walks out is gone from here in that moment (BayDrones, drone_rack).

const SMALL := 0.85      # folded bodies: three on a drum of one tile
const OUT := 0.37        # m from the middle
const TOP := 0.31        # the drum's top
const SIT := {"mend": 0.17, "watch": 0.2, "guard": 0.2, "fight": 0.16}      # the body's middle over it
const MODEL := 0.17      # the two that fly are far bigger than the room: they lie here small, wings folded
const LIT := Color(0.86, 0.95, 1.0)

static var _baked := {}   # [team, kind] -> [[mesh, material], ...]
static var _bar_lit: StandardMaterial3D
static var _bar_dark: StandardMaterial3D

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
	r.follow(BayDrones.BODIES, true)
	return r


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
		whole = Transform3D(Basis.from_scale(Vector3.ONE * MODEL), Vector3(0, 0, -0.06))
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

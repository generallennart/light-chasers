class_name RoundRack
extends Node3D
## The heart of a missile room: a cradle for every round its launcher holds, a
## rocket standing in each one that is really there (Supply.shots_left, the
## number on the gun's tile). An empty cradle shows a rocket's outline on its
## plate. A warhead gets the cage instead: one place, on a rail, and nothing in
## it but bars until one is loaded.

const STEP := 0.44         # m from cradle to cradle
const PLATE_H := 1.04
const DARK := Color(0.10, 0.11, 0.13)
const PALE := Color(0.55, 0.60, 0.66)

var _cradles: Node3D
var _rounds: Array[Node3D] = []
var _hollows: Array[Node3D] = []
var _cage: Node3D
var _heads := {}            # warhead kind -> Node3D
var _empty: Node3D
var _shown := [-1, "?"]
var _wall: Vector3
var _pale: StandardMaterial3D
var _dark: StandardMaterial3D


## wall = towards the launcher's outer wall, reach = m to it: there the rounds
## go out, along a rail and through a hatch.
static func make(type: String, wall: Vector3, reach: float) -> RoundRack:
	var r := RoundRack.new()
	r.name = "RoundRack"
	r._wall = wall
	r._pale = StandardMaterial3D.new()
	r._pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	r._pale.albedo_color = PALE
	r._dark = FabArt._metal(DARK, 0.6)
	if Supply.is_warhead(type):
		r.follow(0, "strange_warhead")
	else:
		r._build_cradles(clampi(roundi(Supply.capacity(type)), 1, 4))
		r.follow(0, "")
	r._rail(reach)
	return r


## Two rails with ties on the floor to a closed hatch in the wall. Flat and
## unlit: it is what the room does, not something to use.
func _rail(reach: float) -> void:
	var b := {"root": self, "metal": null}
	var steel := FabArt._metal(Color(0.62, 0.64, 0.68), 0.45)
	var side := _wall.cross(Vector3.UP)
	var turned := absf(_wall.x) > 0.5
	var size := func(across: float, high: float, along: float) -> Vector3:
		return Vector3(along, high, across) if turned else Vector3(across, high, along)
	var from := 0.30
	var to := reach - 0.34
	if to - from > 0.2:
		for s in [-0.19, 0.19]:
			RoomArt._box(b, _wall * (from + to) * 0.5 + side * s + Vector3(0, 0.045, 0), size.call(0.06, 0.05, to - from), steel)
		var n := maxi(2, roundi((to - from) / 0.34))
		for k in n:
			RoomArt._box(b, _wall * lerpf(from + 0.1, to - 0.1, float(k) / (n - 1)) + Vector3(0, 0.02, 0), size.call(0.56, 0.03, 0.10), _dark)
	var at := _wall * (reach - 0.24)
	RoomArt._box(b, at + Vector3(0, 0.60, 0), size.call(0.98, 1.14, 0.20), steel)
	for s in [-0.215, 0.215]:      # two leaves
		RoomArt._box(b, at - _wall * 0.10 + side * s + Vector3(0, 0.58, 0), size.call(0.40, 0.98, 0.05), _dark)
	for y in [0.32, 0.84]:
		RoomArt._box(b, at - _wall * 0.13 + Vector3(0, y, 0), size.call(0.74, 0.07, 0.04), steel)


func _build_cradles(n: int) -> void:
	_cradles = Node3D.new()
	add_child(_cradles)
	var b := {"root": _cradles, "metal": null}
	var steel := FabArt._metal(Color(0.62, 0.64, 0.68), 0.5)
	RoomArt._box(b, Vector3(0, 0.07, 0), Vector3(n * STEP + 0.06, 0.14, 0.56), steel)
	RoomArt._box(b, Vector3(0, 0.15, 0), Vector3(n * STEP, 0.03, 0.50), _dark)
	var big := 2.3 if n > 1 else 2.9          # one heavy missile stands alone
	for k in n:
		var x := (k - (n - 1) * 0.5) * STEP
		RoomArt._box(b, Vector3(x, 0.16 + PLATE_H * 0.5, -0.24), Vector3(STEP - 0.04, PLATE_H, 0.04), _dark)
		var h := _outline(b, Vector3(x, 0.18, -0.205), 0.9 * PLATE_H)
		_hollows.append(h)
		var p := CrewProps.make("rocket")
		p.scale = Vector3.ONE * big
		p.position = Vector3(x, 0.17 + 0.2 * big, 0.0)
		_cradles.add_child(p)
		_rounds.append(p)
		for z in [-0.24, 0.20]:
			RoomArt._box(b, Vector3(x, 0.30, z), Vector3(STEP - 0.04, 0.06, 0.04), steel)


## A rocket's outline on a plate that looks to the crew's camera.
func _outline(b: Dictionary, foot: Vector3, tall: float) -> Node3D:
	var root := Node3D.new()
	root.position = foot
	(b.root as Node3D).add_child(root)
	var o := {"root": root, "metal": null}
	var w := 0.085
	var top := tall * 0.72
	for s in [-1.0, 1.0]:
		RoomArt._box(o, Vector3(s * w, (top + 0.10) * 0.5, 0), Vector3(0.022, top - 0.10, 0.012), _pale)
		var slope := Vector2(w, tall - top)
		RoomArt._box(o, Vector3(s * w * 0.5, (top + tall) * 0.5, 0), Vector3(0.022, slope.length(), 0.012), _pale, Vector3(0, 0, s * atan2(slope.x, slope.y)))
		RoomArt._box(o, Vector3(s * (w + 0.035), 0.11, 0), Vector3(0.022, 0.20, 0.012), _pale, Vector3(0, 0, s * 0.42))
	RoomArt._box(o, Vector3(0, 0.03, 0), Vector3(0.30, 0.022, 0.012), _pale)
	return root


func _build_cage() -> void:
	_cage = Node3D.new()
	add_child(_cage)
	var b := {"root": _cage, "metal": null}
	var steel := FabArt._metal(Color(0.62, 0.64, 0.68), 0.45)
	RoomArt._cyl(b, Vector3(0, 0.07, 0), 0.54, 0.14, steel, Vector3.ZERO, 0.50, 6)
	RoomArt._cyl(b, Vector3(0, 0.15, 0), 0.44, 0.03, _dark, Vector3.ZERO, -1.0, 6)
	for k in 6:
		var a := TAU * (k + 0.5) / 6.0
		RoomArt._box(b, Vector3(sin(a) * 0.45, 0.72, cos(a) * 0.45), Vector3(0.05, 1.16, 0.05), _dark, Vector3(0, a, 0))
	for y in [0.52, 1.30]:
		var t := TorusMesh.new()
		t.inner_radius = 0.42
		t.outer_radius = 0.49
		t.rings = 6
		t.ring_segments = 4
		RoomArt._mesh(b, t, Vector3(0, y, 0), steel, Vector3(0, PI / 6.0, 0))
	RoomArt._box(b, Vector3(0, 0.72, -0.40), Vector3(0.42, 1.10, 0.03), _dark)
	_empty = _outline(b, Vector3(0, 0.22, -0.375), 0.96)


## left = rounds in the launcher now. head = a warhead kind when this launcher
## is one's, whether or not it is in (left says so).
func follow(left: int, head: String) -> void:
	if _shown[0] == left and _shown[1] == head:
		return
	_shown = [left, head]
	if head != "" and _cage == null:
		_build_cage()
	if _cage:
		_cage.visible = head != ""
		_empty.visible = left <= 0
	if _cradles:
		_cradles.visible = head == ""
		for k in _rounds.size():
			_rounds[k].visible = k < left
			_hollows[k].visible = k >= left
	if head != "" and not _heads.has(head):
		var p := CrewProps.make(head)
		p.rotation.x = -PI / 2.0
		p.scale = Vector3.ONE * 1.35
		p.position.y = 0.17 + 0.34 * 1.35
		_cage.add_child(p)
		_heads[head] = p
	for k in _heads:
		(_heads[k] as Node3D).visible = k == head and left > 0

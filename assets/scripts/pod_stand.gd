class_name PodStand
extends Node3D
## The boarding pod's room: the pod stands on its tail at the middle of a long
## wall, taller than the walls, its door open to the room; across the way is the
## post for the battery it flies on. Both stand between the two cells, where no
## door can be, so whichever way you look one of them is before you.
##
## Inside and outside are one grid, so the pod leaves where there really is space
## (vision 24 Dec: no pod pointing into a neighbour room):
##   up    nose up under an open hatch frame in the roof
##   down  nose down over the hatch in the floor, where a deck lies above
##   side  a hatch in the wall behind it, where both are built over
##   none  nowhere: no hatch at all; the builder says so (DesignLib "pod_shut")
## Lamps (door frame, neck band): it can fly. No battery: the whole pod is dark,
## with the battery's outline on its door and back. While one is away its outline
## stands on the plate.

const BODY := Color(0.60, 0.62, 0.66)
const DARK := Color(0.09, 0.10, 0.12)
const STEEL := Color(0.36, 0.38, 0.42)
const LIT := Color(0.62, 1.0, 0.92)
const PALE := Color(0.62, 0.68, 0.74)
const WALL := 0.94                       # m from the middle to the wall's face
const R := Vector2(0.44, 0.29)           # half of the pod along the wall, across the room
const AT := -(WALL - 0.36)               # its middle
const FOOT := 0.16
const TALL := 1.62
const SHAPE := [Vector2(0.0, 0.0), Vector2(0.62, 0.0), Vector2(0.86, 0.10), Vector2(1.0, 0.24), Vector2(1.0, 0.98), Vector2(0.90, 1.12), Vector2(0.66, 1.34), Vector2(0.34, 1.52), Vector2(0.0, TALL)]
const NECK := 1.05

static var _lathe: Mesh
static var _bright: StandardMaterial3D
static var _unlit: StandardMaterial3D
static var _dead: StandardMaterial3D

var _pod: Node3D
var _wire: Node3D
var _lamps: Array[MeshInstance3D] = []
var _skins: Array = []     # [mesh, its material while the pod is live]
var _empty: Node3D
var _post: BatteryPost
var _shown := []


## [kind, flip]: where the pod of part i gets out; flip = it stands at the other wall.
static func way_out(ship: Node, i: int) -> Array:
	var mine: Array = ship.cells_of(i)
	return DesignLib.pod_way(mine, func(c: Vector3i) -> bool: return ship.cell_owner.has(c))


## Whether this ship's pod is still on its way: the launch is seen on every
## machine as the battery going out of the bay.
static func is_away(ship: Node, i: int) -> bool:
	var now: float = ship.arena_node._time if ship.get("arena_node") else 0.0
	var had := "pod_was_%d" % i
	var left := "pod_left_%d" % i
	if ship.get_meta(had, false) and not ship.pod_ready(i) and ship.hp[i] > 0.0:
		ship.set_meta(left, now)
	ship.set_meta(had, ship.pod_ready(i))
	return now - float(ship.get_meta(left, -INF)) < Defs.POD_COOLDOWN


## Stands at the middle of the room. along_x = the room's long side runs along x.
static func make(team: int, out: Array, along_x: bool) -> PodStand:
	var r := PodStand.new()
	r.name = "PodStand"
	r.rotation.y = (0.0 if along_x else PI * 0.5) + (PI if out[1] else 0.0)
	if _bright == null:
		_bright = StandardMaterial3D.new()
		_bright.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bright.albedo_color = LIT
		_unlit = StandardMaterial3D.new()
		_unlit.albedo_color = Color(0.05, 0.055, 0.06)
		_dead = FabArt._metal(Color(0.13, 0.14, 0.16), 0.8)
	var paint := FabArt._metal(Clarity.hull(team), 0.5)
	r._stand(out[0], paint)
	r._body(paint, out[0] == "down")
	r._outline(out[0] == "down")
	r._post = BatteryPost.make()
	r._post.position = Vector3(0, 0, WALL - 0.16)
	r._post.rotation.y = PI
	r.add_child(r._post)
	for m: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		if m.get_parent() != r._pod:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	r.follow(true, false, false, false)
	return r


## The plate, the two rails, and the hatch it leaves by.
func _stand(kind: String, paint: Material) -> void:
	var n := Node3D.new()
	add_child(n)
	var b := {"root": n, "metal": null}
	var steel := FabArt._metal(STEEL, 0.5)
	var dark := FabArt._metal(DARK, 0.6)
	var top := 1.98 if kind == "up" else 1.5
	RoomArt._box(b, Vector3(0, 0.05, AT), Vector3(1.24, 0.10, 0.70), dark)
	for x in [-0.55, 0.55]:
		RoomArt._box(b, Vector3(x, top * 0.5, AT - 0.18), Vector3(0.09, top, 0.12), steel)
		for y in [0.40, 1.10]:       # clamps that hold it
			RoomArt._box(b, Vector3(x * 0.88, y, AT - 0.10), Vector3(0.14, 0.09, 0.20), paint)
	match kind:
		"up":
			_hatch(b, Transform3D(Basis.IDENTITY, Vector3(0, top, AT)), Vector2(0.60, 0.37), steel)
		"down":
			_hatch(b, Transform3D(Basis.IDENTITY, Vector3(0, 0.11, AT)), Vector2(0.60, 0.34), steel)
		"side":
			_hatch(b, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.80, -WALL + 0.03)), Vector2(0.60, 0.76), steel)
	RoomWorks._merge(n, [])


## An open round hatch: its frame and four bolts, lying in x and z.
func _hatch(b: Dictionary, at: Transform3D, r: Vector2, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 28
	for k in N:
		for q: Array in [[0.80, 1.0, 0.03, 0.03], [1.0, 1.0, 0.03, -0.03], [1.0, 0.80, -0.03, -0.03], [0.80, 0.80, -0.03, 0.03]]:
			var v := func(e: int, far: bool) -> Vector3:
				var w := TAU * (k + e) / N
				var s: float = q[1] if far else q[0]
				return at * Vector3(cos(w) * r.x * s, q[3] if far else q[2], sin(w) * r.y * s)
			for w: Vector3 in [v.call(0, false), v.call(0, true), v.call(1, true), v.call(0, false), v.call(1, true), v.call(1, false)]:
				st.add_vertex(w)
	st.generate_normals()
	st.index()          # else it vanishes beside an indexed mesh in one surface
	var ring := st.commit()
	st = SurfaceTool.new()
	st.append_from(ring, 0, Transform3D.IDENTITY)
	var bolt := BoxMesh.new()
	bolt.size = Vector3(0.10, 0.07, 0.10)
	for k in 4:
		var a := TAU * (k + 0.5) / 4.0
		st.append_from(bolt, 0, at * Transform3D(Basis.IDENTITY, Vector3(cos(a) * r.x, 0, sin(a) * r.y) * 0.97))
	RoomArt._mesh(b, st.commit(), Vector3.ZERO, mat)


func _body(paint: Material, down: bool) -> void:
	_pod = _turned(down)
	if _lathe == null:
		_lathe = _turn_shape()
	var b := {"root": _pod, "metal": null}
	RoomArt._mesh(b, _lathe, Vector3.ZERO, FabArt._metal(BODY, 0.45))
	RoomArt._mesh(b, _band(1.13, 1.36, 0.012), Vector3.ZERO, paint)
	RoomArt._mesh(b, _band(0.10, 0.235, 0.012), Vector3.ZERO, paint)
	# The door: open to the room, a seat with its two straps in the dark.
	var z := R.y - 0.02
	b["dark"] = FabArt._metal(DARK, 0.9)
	RoomArt._box(b, Vector3(0, 0.55, z), Vector3(0.46, 0.80, 0.07), b.dark)
	RoomArt._box(b, Vector3(0, 0.30, z + 0.04), Vector3(0.36, 0.10, 0.04), paint)
	for x in [-0.09, 0.09]:
		RoomArt._box(b, Vector3(x, 0.60, z + 0.036), Vector3(0.045, 0.52, 0.01), paint)
	RoomWorks._merge(_pod, [])
	for m: MeshInstance3D in _pod.get_children():
		if m.material_override != b.dark:
			_skins.append([m, m.material_override])
	_hollows(z + 0.045, down)
	var st := SurfaceTool.new()
	for q: Array in [[Vector3(-0.255, 0.55, 0), Vector3(0.05, 0.90, 0.10)], [Vector3(0.255, 0.55, 0), Vector3(0.05, 0.90, 0.10)],
			[Vector3(0, 0.975, 0), Vector3(0.56, 0.05, 0.10)], [Vector3(0, 0.125, 0), Vector3(0.56, 0.05, 0.10)]]:
		var bm := BoxMesh.new()
		bm.size = q[1]
		st.append_from(bm, 0, Transform3D(Basis.IDENTITY, q[0] + Vector3(0, 0, z)))
	st.append_from(_band(NECK - 0.03, NECK + 0.05, 0.016), 0, Transform3D.IDENTITY)
	_lamps.append(RoomArt._mesh(b, st.commit(), Vector3.ZERO, _bright))


## No battery: the battery's bare outline on the pod's door, and on its back for
## whoever looks over the wall. The straps behind it are not lit then either.
func _hollows(front: float, down: bool) -> void:
	_empty = Node3D.new()
	_pod.add_child(_empty)
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = PALE
	var b := {"root": _empty, "metal": null}
	var up := -1.0 if down else 1.0
	for z: float in [front, -R.y - 0.02]:
		if z < 0.0:
			RoomArt._box(b, Vector3(0, 0.62, z + 0.012), Vector3(0.40, 0.66, 0.02), _unlit)
		for q: Array in [[Vector3(-0.12, 0, 0), Vector3(0.035, 0.46, 0.02)], [Vector3(0.12, 0, 0), Vector3(0.035, 0.46, 0.02)], [Vector3(0, -0.23, 0), Vector3(0.275, 0.035, 0.02)],
				[Vector3(0, 0.23, 0), Vector3(0.275, 0.035, 0.02)], [Vector3(0, 0.275, 0), Vector3(0.12, 0.07, 0.02)]]:
			RoomArt._box(b, Vector3(0, 0.57 if z > 0.0 else 0.62, z) + (q[0] as Vector3) * Vector3(1, up, 1), q[1], pale)
	RoomWorks._merge(_empty, [])


func _turned(down: bool) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(0, FOOT + (TALL if down else 0.0), AT)
	n.rotation.z = PI if down else 0.0
	add_child(n)
	return n


## Its own outline standing there: four seams and three rings of a pale line.
func _outline(down: bool) -> void:
	_wire = _turned(down)
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = PALE
	var st := SurfaceTool.new()
	var bar := func(a: Vector3, c: Vector3) -> void:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.024, a.distance_to(c) + 0.02, 0.024)
		st.append_from(bm, 0, Transform3D(Basis(Quaternion(Vector3.UP, (c - a).normalized())), (a + c) * 0.5))
	for k in 4:
		var way := Vector3(cos(k * PI * 0.5) * R.x, 0, sin(k * PI * 0.5) * R.y)
		for j in range(1, SHAPE.size() - 1):
			bar.call(way * SHAPE[j].x + Vector3.UP * SHAPE[j].y, way * SHAPE[j + 1].x + Vector3.UP * SHAPE[j + 1].y)
	for q: Vector2 in [SHAPE[1], SHAPE[4]]:
		for k in 16:
			var a := TAU * k / 16.0
			var c := TAU * (k + 1) / 16.0
			bar.call(Vector3(cos(a) * R.x * q.x, q.y, sin(a) * R.y * q.x), Vector3(cos(c) * R.x * q.x, q.y, sin(c) * R.y * q.x))
	RoomArt._mesh({"root": _wire, "metal": null}, st.commit(), Vector3.ZERO, pale)


## The pod's round body from SHAPE.
static func _turn_shape() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in SHAPE.size() - 1:
		_ring(st, SHAPE[j], SHAPE[j + 1], 0.0)
	st.generate_normals()
	st.index()          # else it vanishes beside an indexed mesh in one surface
	return st.commit()


## A strip round the body from height a to b, off outside it.
static func _band(a: float, b: float, off: float) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ring(st, Vector2(_wide(a), a), Vector2(_wide(b), b), off)
	st.generate_normals()
	st.index()          # else it vanishes beside an indexed mesh in one surface
	return st.commit()


static func _wide(y: float) -> float:
	for j in SHAPE.size() - 1:
		if y <= SHAPE[j + 1].y:
			return lerpf(SHAPE[j].x, SHAPE[j + 1].x, inverse_lerp(SHAPE[j].y, SHAPE[j + 1].y, y))
	return 0.0


static func _ring(st: SurfaceTool, a: Vector2, b: Vector2, off: float) -> void:
	const N := 24
	st.set_smooth_group(0)
	for k in N:
		var p := TAU * k / N
		var q := TAU * (k + 1) / N
		var v := func(t: float, s: Vector2) -> Vector3:
			return Vector3(cos(t) * (R.x * s.x + off), s.y, sin(t) * (R.y * s.x + off))
		for w: Vector3 in [v.call(p, a), v.call(q, b), v.call(p, b), v.call(p, a), v.call(q, a), v.call(q, b)]:
			st.add_vertex(w)


## on = the bay has power, loaded = its battery is in, away = the last pod is
## still out, wants = you carry a battery for it.
func follow(on: bool, loaded: bool, away: bool, wants: bool) -> void:
	if _shown == [on, loaded, away, wants]:
		return
	_shown = [on, loaded, away, wants]
	_pod.visible = not away
	_wire.visible = away
	for m in _lamps:
		m.material_override = _bright if on and loaded else _unlit
	for q: Array in _skins:      # nothing on it shines without a battery (vision 24 Dec)
		(q[0] as MeshInstance3D).material_override = q[1] if loaded else _dead
	_empty.visible = not loaded
	_post.follow(loaded, wants)

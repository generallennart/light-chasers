class_name RoomWorks
extends Node3D
## The machine of a room whose work happens outside the hull, seen from inside:
##   grinder  gear wheels on the front wall and the chute the pieces fall into,
##            behind a barred grate; the wheels turn while it grinds
##   saw      motor, belt and the root of the arm; the belt runs while the disc does
##   mines    the slide under the ceiling: as many mines as can still be laid
##            before the oldest one goes, a bare outline for each one that is out
##   probe    the launching tube and the lift that raises the next probe to it as it charges
## True metres, no lamp that is not a real state, and never the shape of a door.

const STEEL := Color(0.62, 0.64, 0.68)
const DARK := Color(0.10, 0.11, 0.13)
const PALE := Color(0.55, 0.60, 0.66)
const SEATS := 6           # Mines.MAX_OUT
const TURN := 2.0          # rad/s of the big wheel
const BELT := 1.1          # m/s
const CLEATS := 22

var kind := ""
var _b: Dictionary
var _steel: StandardMaterial3D
var _dark: StandardMaterial3D
var _paint: Material
var _lamp: StandardMaterial3D
var _wheels: Array = []    # [node, turns per turn of the first]
var _cleats: MultiMesh
var _way := 0.0
var _speed := 0.0
var _items: Array[Node3D] = []
var _hollows: Array[Node3D] = []
var _step := 0.5
var _start := 0.0


## Stands at the middle of the foot of a wall, +z into the room. long = m of
## that wall (the slide's length).
static func make(what: String, team: int, long := 2.0) -> RoomWorks:
	var r := RoomWorks.new()
	r.kind = what
	r.name = "RoomWorks"
	r._b = {"root": r, "metal": null}
	r._steel = FabArt._metal(STEEL, 0.5)
	r._dark = FabArt._metal(DARK, 0.6)
	r._paint = FabArt._metal(Clarity.hull(team), 0.5)
	r._lamp = StandardMaterial3D.new()
	r._lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	match what:
		"grinder":
			r._grinder()
		"saw":
			r._saw()
		"mines":
			r._slide(long)
		"probe":
			r._tube(false)
		"probe2":
			r._tube(true)
	_merge(r, r._items)
	for k in r.get_children():
		if k.get_script() == null and k.get_child_count() > 0:
			_merge(k, [])
	for m: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return r


## One mesh for each material under a node: the same picture in far fewer draws.
static func _merge(root: Node3D, but: Array) -> void:
	var by := {}
	for m in root.get_children():
		if m is MeshInstance3D and not m in but:
			if not by.has(m.material_override):
				by[m.material_override] = []
			by[m.material_override].append(m)
	for mat: Material in by:
		if by[mat].size() < 2:
			continue
		var st := SurfaceTool.new()
		for m: MeshInstance3D in by[mat]:
			st.append_from(m.mesh, 0, m.transform)
			root.remove_child(m)
			m.free()
		var one := MeshInstance3D.new()
		one.mesh = st.commit()
		one.material_override = mat
		root.add_child(one)


# --- Grinder ------------------------------------------------------------------------

func _grinder() -> void:
	RoomArt._box(_b, Vector3(0, 0.92, 0.06), Vector3(1.72, 0.92, 0.10), _dark)
	RoomArt._box(_b, Vector3(0, 1.40, 0.10), Vector3(1.76, 0.07, 0.16), _paint)
	_wheel(Vector3(-0.34, 0.95, 0.19), 0.36, 14, 1.0)
	_wheel(Vector3(0.31, 0.99, 0.19), 0.215, 8, -14.0 / 8.0)
	# The chute: a hopper on the floor, its mouth barred and looking up at you.
	var h := 0.46
	for s in [-1.0, 1.0]:
		RoomArt._box(_b, Vector3(s * 0.62, h * 0.5, 0.36), Vector3(0.08, h, 0.56), _steel)
	RoomArt._box(_b, Vector3(0, 0.12, 0.64), Vector3(1.24, 0.24, 0.07), _steel)
	RoomArt._box(_b, Vector3(0, 0.10, 0.34), Vector3(1.18, 0.10, 0.54), _hole())
	RoomArt._box(_b, Vector3(0, 0.42, 0.10), Vector3(1.18, 0.10, 0.10), _steel)
	var tilt := atan2(h - 0.24, 0.50)
	for k in 7:
		RoomArt._box(_b, Vector3(lerpf(-0.50, 0.50, k / 6.0), 0.355, 0.37), Vector3(0.045, 0.045, 0.62), _steel, Vector3(tilt, 0, 0))
	RoomArt._box(_b, Vector3(0, 0.375, 0.37), Vector3(1.20, 0.04, 0.05), _steel, Vector3(tilt, 0, 0))


func _hole() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.015, 0.016, 0.02)
	return m


## A spoked, toothed wheel facing the room, one mesh.
func _wheel(at: Vector3, r: float, teeth: int, ratio: float) -> void:
	var st := SurfaceTool.new()
	var disc := CylinderMesh.new()
	disc.top_radius = r
	disc.bottom_radius = r
	disc.height = 0.09
	disc.radial_segments = 28
	disc.rings = 1
	var lie := Basis(Vector3.RIGHT, PI * 0.5)
	st.append_from(disc, 0, Transform3D(lie, Vector3.ZERO))
	var tooth := BoxMesh.new()
	tooth.size = Vector3(PI * r / teeth * 0.95, 0.09, 0.085)
	for k in teeth:
		var a := TAU * k / teeth
		st.append_from(tooth, 0, Transform3D(Basis(Vector3.BACK, a), Vector3(-sin(a), cos(a), 0) * (r + 0.035)))
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var b := {"root": root, "metal": null}
	RoomArt._mesh(b, st.commit(), Vector3.ZERO, _steel)
	for k in 5:                       # holes between the spokes: without them nobody sees it turn
		var a := TAU * k / 5.0
		RoomArt._cyl(b, Vector3(-sin(a), cos(a), 0) * r * 0.62 + Vector3(0, 0, 0.047), r * 0.2, 0.006, _dark, Vector3(PI * 0.5, 0, 0), -1.0, 10)
	RoomArt._cyl(b, Vector3(0, 0, 0.06), r * 0.24, 0.09, _paint, Vector3(PI * 0.5, 0, 0), -1.0, 8)
	_wheels.append([root, ratio])


# --- Saw ----------------------------------------------------------------------------

const SMALL := Vector3(-0.56, 0.42, 0.13)   # x, y, radius of the motor's wheel
const LARGE := Vector3(0.30, 0.86, 0.36)    # ... of the wheel on the arm's axle
const BELT_Z := 0.40

func _saw() -> void:
	var out := Vector3(PI * 0.5, 0, 0)
	RoomArt._box(_b, Vector3(0, 0.72, 0.05), Vector3(1.76, 1.30, 0.08), _dark)
	# The arm's root: a painted block through the wall, held by four braces.
	RoomArt._box(_b, Vector3(LARGE.x, LARGE.y, 0.17), Vector3(0.86, 0.86, 0.18), _paint)
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			RoomArt._cyl(_b, Vector3(LARGE.x + x * 0.36, LARGE.y + y * 0.36, 0.28), 0.05, 0.05, _steel, out, -1.0, 6)
	# The motor on its bed.
	RoomArt._box(_b, Vector3(SMALL.x, 0.09, 0.24), Vector3(0.52, 0.18, 0.42), _steel)
	RoomArt._cyl(_b, Vector3(SMALL.x, SMALL.y, 0.22), 0.23, 0.30, _steel, out, -1.0, 16)
	for k in 5:
		var a := PI * (0.1 + 0.2 * k)
		RoomArt._box(_b, Vector3(SMALL.x + cos(a) * 0.235, SMALL.y + sin(a) * 0.235, 0.22), Vector3(0.05, 0.03, 0.26), _dark, Vector3(0, 0, a))
	for q: Array in [[SMALL, LARGE.z / SMALL.z], [LARGE, 1.0]]:
		var w: Vector3 = q[0]
		var root := Node3D.new()
		root.position = Vector3(w.x, w.y, BELT_Z)
		add_child(root)
		var b := {"root": root, "metal": null}
		RoomArt._cyl(b, Vector3.ZERO, w.z, 0.10, _steel, out, -1.0, 24)
		for k in 4:
			var a := TAU * k / 4.0
			RoomArt._cyl(b, Vector3(cos(a), sin(a), 0) * w.z * 0.58 + Vector3(0, 0, 0.052), w.z * 0.2, 0.006, _dark, out, -1.0, 10)
		RoomArt._cyl(b, Vector3(0, 0, 0.06), w.z * 0.22, 0.08, _paint, out, -1.0, 8)
		_wheels.append([root, q[1]])
	# The belt: a dark band with pale cleats, so that its run shows.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 72
	for k in n:
		var a := _belt(float(k) / n)
		var c := _belt(float(k + 1) / n)
		var pts := []
		for q: Array in [[a, 0.0, 0.0], [a, 0.0, 1.0], [a, 0.035, 1.0], [a, 0.035, 0.0], [c, 0.0, 0.0], [c, 0.0, 1.0], [c, 0.035, 1.0], [c, 0.035, 0.0]]:
			var t: Transform3D = q[0]
			pts.append(t.origin + t.basis.y * float(q[1]) + Vector3(0, 0, (float(q[2]) - 0.5) * 0.12))
		for f: Array in [[1, 2, 6, 5], [3, 7, 6, 2]]:   # the side to the room, the outer face
			for v: int in [f[0], f[1], f[2], f[0], f[2], f[3]]:
				st.set_normal(Vector3.BACK if f[0] == 1 else (a.basis.y as Vector3))
				st.add_vertex(pts[v])
	var band := StandardMaterial3D.new()
	band.albedo_color = Color(0.05, 0.05, 0.06)
	band.roughness = 0.8
	band.cull_mode = BaseMaterial3D.CULL_DISABLED
	RoomArt._mesh(_b, st.commit(), Vector3.ZERO, band)
	var box := BoxMesh.new()
	box.size = Vector3(0.035, 0.03, 0.128)
	_cleats = MultiMesh.new()
	_cleats.transform_format = MultiMesh.TRANSFORM_3D
	_cleats.mesh = box
	_cleats.instance_count = CLEATS
	var mm := MultiMeshInstance3D.new()
	mm.multimesh = _cleats
	mm.material_override = FabArt._metal(Color(0.75, 0.77, 0.80), 0.6)
	mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mm)
	_lay_cleats()


## A place on the belt, u from 0 to 1 round it: x along, y outwards.
static func _belt(u: float) -> Transform3D:
	var a := Vector2(SMALL.x, SMALL.y)
	var b := Vector2(LARGE.x, LARGE.y)
	var d := b - a
	var turn := asin((LARGE.z - SMALL.z) / d.length())
	var way := d.angle()
	var up := way + PI * 0.5 + turn       # where the upper run touches both wheels
	var low := way - PI * 0.5 - turn
	var run := sqrt(d.length_squared() - pow(LARGE.z - SMALL.z, 2.0))
	var big := (PI + 2.0 * turn) * LARGE.z
	var little := (PI - 2.0 * turn) * SMALL.z
	var s := fposmod(u, 1.0) * (2.0 * run + big + little)
	var p: Vector2
	var n: float
	if s < run:
		p = (a + Vector2.from_angle(up) * SMALL.z).lerp(b + Vector2.from_angle(up) * LARGE.z, s / run)
		n = up
	elif s < run + big:
		n = up - (s - run) / LARGE.z
		p = b + Vector2.from_angle(n) * LARGE.z
	elif s < 2.0 * run + big:
		p = (b + Vector2.from_angle(low) * LARGE.z).lerp(a + Vector2.from_angle(low) * SMALL.z, (s - run - big) / run)
		n = low
	else:
		n = low - (s - 2.0 * run - big) / SMALL.z
		p = a + Vector2.from_angle(n) * SMALL.z
	return Transform3D(Basis(Vector3.BACK, n - PI * 0.5), Vector3(p.x, p.y, BELT_Z))


static func _belt_long() -> float:
	var d := Vector2(LARGE.x - SMALL.x, LARGE.y - SMALL.y).length()
	var turn := asin((LARGE.z - SMALL.z) / d)
	return 2.0 * sqrt(d * d - pow(LARGE.z - SMALL.z, 2.0)) + (PI + 2.0 * turn) * LARGE.z + (PI - 2.0 * turn) * SMALL.z


func _lay_cleats() -> void:
	for k in CLEATS:
		var t := _belt(float(k) / CLEATS + _way / _belt_long())
		t.origin += t.basis.y * 0.045
		_cleats.set_instance_transform(k, t)


# --- Mine rack ----------------------------------------------------------------------

## Under the ceiling along the longer wall, over doors and wall units. +x = the
## end they leave by.
func _slide(long: float) -> void:
	const HIGH := 1.34
	const OFF := 0.34      # from the wall
	_step = (long - 0.55) / SEATS
	_start = long * 0.5 - 0.42
	for z in [-0.13, 0.13]:
		RoomArt._box(_b, Vector3(0, HIGH, OFF + z), Vector3(long - 0.16, 0.05, 0.05), _steel)
	var n := maxi(2, roundi(long / 1.0) + 1)
	for k in n:
		var x := lerpf(-long * 0.5 + 0.14, long * 0.5 - 0.14, float(k) / (n - 1))
		RoomArt._box(_b, Vector3(x, HIGH + 0.04, OFF * 0.5 + 0.08), Vector3(0.07, 0.05, OFF + 0.16), _dark)
	# The hatch they leave by, on the end wall; its lamp is lit when the next one is ready.
	var end := long * 0.5
	RoomArt._box(_b, Vector3(end - 0.04, HIGH - 0.12, OFF), Vector3(0.10, 0.62, 0.62), _steel)
	RoomArt._box(_b, Vector3(end - 0.10, HIGH - 0.12, OFF), Vector3(0.04, 0.48, 0.48), _dark)
	RoomArt._box(_b, Vector3(end - 0.10, HIGH + 0.24, OFF), Vector3(0.10, 0.06, 0.30), _lamp)
	var ball := _mine_mesh(0.165)
	var shell := FabArt._metal(Color(0.30, 0.32, 0.37), 0.45)
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = PALE
	for k in SEATS:
		var seat := Vector3(_start - _step * k, HIGH - 0.22, OFF)
		var m := RoomArt._mesh(_b, ball, seat, shell)
		_items.append(m)
		var ring := Node3D.new()      # an outline of the ball with its horns, facing the crew's camera
		ring.position = seat
		ring.rotation.x = -0.75
		add_child(ring)
		var t := TorusMesh.new()
		t.inner_radius = 0.145
		t.outer_radius = 0.165
		t.rings = 24
		t.ring_segments = 4
		var rb := {"root": ring, "metal": null}
		RoomArt._mesh(rb, t, Vector3.ZERO, pale, Vector3(PI * 0.5, 0, 0))
		for q in 6:
			var a := TAU * q / 6.0
			RoomArt._box(rb, Vector3(cos(a), sin(a), 0) * 0.195, Vector3(0.06, 0.022, 0.012), pale, Vector3(0, 0, a))
		_hollows.append(ring)


## The mine as it lies outside (MineArt), small, in one mesh.
static func _mine_mesh(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	var ball := SphereMesh.new()
	ball.radius = r
	ball.height = r * 2.0
	ball.radial_segments = 16
	ball.rings = 8
	st.append_from(ball, 0, Transform3D.IDENTITY)
	var horn := CylinderMesh.new()
	horn.top_radius = r * 0.10
	horn.bottom_radius = r * 0.17
	horn.height = r * 0.5
	horn.radial_segments = 6
	horn.rings = 1
	for d: Vector3 in [Vector3.UP, Vector3(1, 0.4, 0), Vector3(-1, 0.4, 0), Vector3(0, 0.4, 1), Vector3(0, 0.4, -1),
			Vector3(1, -0.6, 1), Vector3(-1, -0.6, 1), Vector3(1, -0.6, -1), Vector3(-1, -0.6, -1)]:
		var n := d.normalized()
		st.append_from(horn, 0, Transform3D(Basis(Quaternion(Vector3.UP, n)), n * r * 1.18))
	return st.commit()


# --- Probe launcher -----------------------------------------------------------------

const TUBE_X := 0.42
const TUBE_Y := 0.80

func _tube(heavy: bool) -> void:
	var out := Vector3(PI * 0.5, 0, 0)
	var r := 0.27 if heavy else 0.23
	RoomArt._cyl(_b, Vector3(TUBE_X, TUBE_Y, 0.07), r + 0.07, 0.14, _steel, out, -1.0, 14)       # through the wall
	RoomArt._cyl(_b, Vector3(TUBE_X, TUBE_Y, 0.15), r + 0.02, 0.03, _hole(), out, -1.0, 14)
	for a in [-1.35, 1.35]:   # an open cradle, not a pipe: the probe shows
		RoomArt._box(_b, Vector3(TUBE_X + sin(a) * (r + 0.03), TUBE_Y - cos(a) * (r + 0.03), 0.36), Vector3(0.045, 0.045, 0.44), _steel)
	# The lift that brings the next one up. All of it stays on the corner's own
	# metre, clear of a door in the side wall.
	RoomArt._box(_b, Vector3(TUBE_X, 0.04, 0.38), Vector3(0.62, 0.08, 0.60), _dark)
	for x in [-1.0, 1.0]:
		RoomArt._box(_b, Vector3(TUBE_X + x * (r + 0.06), TUBE_Y * 0.5, 0.12), Vector3(0.06, TUBE_Y, 0.06), _steel)
	RoomArt._box(_b, Vector3(TUBE_X, TUBE_Y + r + 0.13, 0.12), Vector3(0.36, 0.07, 0.14), _lamp)
	var u := 0.21 if heavy else 0.18
	var p := RoomArt._mesh(_b, ShotLook.probe_mesh(u, heavy, false), Vector3(TUBE_X, TUBE_Y, 0.42), FabArt._metal(Color(0.55, 0.58, 0.64), 0.4), out)
	_items.append(p)
	# Where a ready one lies: its outline as long as none is there.
	var seat := Node3D.new()
	seat.position = Vector3(TUBE_X, TUBE_Y, 0.50)
	add_child(seat)
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = PALE
	var sb := {"root": seat, "metal": null}
	var ring := TorusMesh.new()
	ring.inner_radius = u * 0.62
	ring.outer_radius = u * 0.74
	ring.rings = 20
	ring.ring_segments = 4
	RoomArt._mesh(sb, ring, Vector3.ZERO, pale, out)
	for q in 4:
		var a := TAU * (q + 0.5) / 4.0
		RoomArt._box(sb, Vector3(cos(a), sin(a), 0) * u * 1.08, Vector3(u * 0.75, 0.02, 0.012), pale, Vector3(0, 0, a))
	_hollows.append(seat)


# --- What it does now ---------------------------------------------------------------

## on = the part works. what: grinder / saw = whether it turns; mines = [how many
## are out, s to the next one]; probe = its charge, 0 to 1.
func follow(on: bool, what: Variant, delta: float) -> void:
	match kind:
		"grinder", "saw":
			_speed = move_toward(_speed, 1.0 if on and what else 0.0, delta * 2.0)
			if _speed <= 0.0:
				return
			_way += _speed * delta * (BELT if kind == "saw" else TURN)
			var turn := -_way / LARGE.z if kind == "saw" else _way
			for w: Array in _wheels:
				(w[0] as Node3D).rotation.z = turn * float(w[1])
			if _cleats:
				_lay_cleats()
		"mines":
			var left := clampi(SEATS - int(what[0]), 0, SEATS)
			var wait := clampf(float(what[1]) / Mines.COOLDOWN, 0.0, 1.0)
			for k in SEATS:
				_items[k].visible = k < left
				_items[k].position.x = _start - _step * (k + wait * 0.9)
				_hollows[k].visible = k >= left
			_lit(on and left > 0 and wait <= 0.0)
		_:
			var full := clampf(float(what), 0.0, 1.0)
			_items[0].position.y = lerpf(0.26, TUBE_Y, full)
			_hollows[0].visible = full < 0.999
			_lit(on and full >= 0.999)


func _lit(on: bool) -> void:
	_lamp.albedo_color = Color(1.0, 0.95, 0.90) if on else Color(0.16, 0.16, 0.17)

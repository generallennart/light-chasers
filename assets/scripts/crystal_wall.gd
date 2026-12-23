class_name CrystalWall
extends Node3D
## The Crystal's wall in one doorway (vision passed the plan, 23 Dec):
## spikes from both posts and the floor meet in the middle, every point leans
## OUT, against whoever wants in. What looks closed is closed: it opens only
## in front of somebody walking out and shuts behind them at once. In the last
## two seconds the points break off, the stumps still bar the way to the end.
## Local +x runs along the doorway, +z points out of the room, floor at y = 0.

const GROW := 0.3        # s
const SINK := 0.12       # s, in front of somebody leaving
const CLOSE := 0.15      # s, behind them
const CRUMBLE := 2.0     # s before the end
const HIGH := 1.3        # m, the door leaf's height: the camera sees into the room
const PALE := Color(0.8, 0.94, 1.0)

static var _meshes := {}

var left := 8.0          # s, RoomSeal sets it every step
var open := false        # somebody is walking out through it
var _up := 0.0
var _mat: ShaderMaterial
var _pieces: CPUParticles3D


## ladder: a clump over a ladder or its hatch instead of a wall in a doorway.
static func make(team_col: Color, ladder := false) -> CrystalWall:
	var w := CrystalWall.new()
	w._mat = ShaderMaterial.new()
	w._mat.shader = preload("res://assets/shaders/crystal_wall.gdshader")
	w._mat.set_shader_parameter("team", team_col)
	w._mat.set_shader_parameter("pale", PALE)
	var mi := MeshInstance3D.new()
	mi.name = "Spikes"
	mi.mesh = _spikes(ladder)
	mi.material_override = w._mat
	mi.custom_aabb = AABB(Vector3(-1, 0, -1), Vector3(2, 1.6, 2))
	w.add_child(mi)
	w._pieces = _chips(PALE.lerp(team_col, 0.2))
	w.add_child(w._pieces)
	if ladder:
		w._pieces.position = Vector3(0, 0.6, 0)
	return w


func _process(delta: float) -> void:
	var want := 0.0 if open or left <= 0.0 else 1.0
	var secs := GROW if want > 0.0 and left > 7.0 else (CLOSE if want > 0.0 else SINK)
	_up = move_toward(_up, want, delta / secs)
	_mat.set_shader_parameter("up", _up)
	_mat.set_shader_parameter("wear", clampf(1.0 - left / CRUMBLE, 0.0, 1.0))
	_pieces.emitting = left < CRUMBLE and left > 0.1
	if left <= 0.0 and _up <= 0.0:
		visible = false
		if left < -0.8:
			queue_free()
	if left <= 0.0:
		left -= delta


## [foot, tip, thickness] of every spike.
static func _plan() -> Array:
	var out := []
	# The body: five stout ones side by side, no gap a person fits through.
	for k in 5:
		var x := (k - 2) * 0.27
		var h: float = [1.02, 1.2, HIGH, 1.14, 1.06][k]
		out.append([Vector3(x, 0.0, 0.1), Vector3(x + [0.05, -0.03, 0.02, 0.04, -0.05][k], h, 0.36), 0.2])
	# From the posts, up and in, meeting before the body.
	for s in [-1.0, 1.0]:
		for k in 3:
			var y: float = [0.32, 0.68, 1.0][k] + (0.06 if s > 0.0 else 0.0)
			out.append([Vector3(s * 0.68, y, 0.16), Vector3(s * [0.16, 0.1, 0.2][k], y + [0.2, 0.18, 0.2][k], 0.62 - 0.06 * k), 0.13])
	# In front, low, straight at whoever comes.
	for k in 4:
		var x := (k - 1.5) * 0.34
		out.append([Vector3(x, 0.0, 0.26), Vector3(x * 1.1, [0.5, 0.66, 0.58, 0.46][k], [0.8, 0.92, 0.88, 0.78][k]), 0.12])
	return out


## Over a ladder: a tight clump, points up and out on every side.
static func _clump() -> Array:
	var out := [[Vector3(0, 0, 0), Vector3(0.05, 1.05, -0.04), 0.24]]
	for k in 6:
		var way := Vector3(cos(k * TAU / 6 + 0.3), 0, sin(k * TAU / 6 + 0.3))
		out.append([way * 0.3, way * [0.5, 0.42, 0.55][k % 3] + Vector3(0, [0.8, 0.95, 0.7][k % 3], 0), 0.18])
	for k in 7:
		var way := Vector3(cos(k * TAU / 7), 0, sin(k * TAU / 7))
		out.append([way * 0.42, way * 0.8 + Vector3(0, [0.42, 0.3, 0.5][k % 3], 0), 0.12])
	return out


static func _spikes(ladder: bool) -> ArrayMesh:
	if _meshes.has(ladder):
		return _meshes[ladder]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGB_FLOAT)
	st.set_custom_format(1, SurfaceTool.CUSTOM_RGB_FLOAT)
	st.set_smooth_group(-1)
	var plan := _clump() if ladder else _plan()
	for n in plan.size():
		_spike(st, plan[n][0], plan[n][1], plan[n][2], fmod(n * 0.618, 1.0))
	_meshes[ladder] = st.commit()
	return _meshes[ladder]


## Six-sided, a little thicker at the shoulder, then a point off its middle.
static func _spike(st: SurfaceTool, foot: Vector3, tip: Vector3, r: float, id: float) -> void:
	var way := tip - foot
	var side := way.cross(Vector3.FORWARD).normalized()
	var up := way.cross(side).normalized()
	var ring := func(at: float, wide: float, k: int) -> Array:
		var a := TAU * (k % 6) / 6.0 + id * 2.0
		return [foot + way * at + (side * cos(a) + up * sin(a)) * r * wide * (0.85 + 0.3 * fmod(id * 9.0 + (k % 6) * 0.37, 1.0)), at]
	for k in 6:
		var a: Array = ring.call(0.0, 0.85, k)
		var b: Array = ring.call(0.0, 0.85, k + 1)
		var c: Array = ring.call(0.62, 1.0, k)
		var d: Array = ring.call(0.62, 1.0, k + 1)
		for tri in [[a, c, b], [b, c, d], [c, [tip, 1.0], d]]:
			var n: Vector3 = (tri[2][0] - tri[0][0]).cross(tri[1][0] - tri[0][0]).normalized()
			var mid: Vector3 = (tri[0][0] + tri[1][0] + tri[2][0]) / 3.0
			if n.dot(mid - (foot + way * clampf((mid - foot).dot(way) / way.length_squared(), 0.0, 1.0))) < 0.0:
				n = -n
			for v in tri:
				st.set_normal(n)
				st.set_uv(Vector2(v[1], id))
				st.set_custom(0, Color(foot.x, foot.y, foot.z))
				st.set_custom(1, Color(way.x, way.y, way.z))
				st.add_vertex(v[0])


## The bits that break off and drop beside the wall.
static func _chips(col: Color) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Pieces"
	var m := PrismMesh.new()
	m.size = Vector3(0.09, 0.16, 0.07)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.3
	m.material = mat
	p.mesh = m
	p.amount = 22
	p.lifetime = 0.55
	p.emitting = false
	p.position = Vector3(0, 0.95, 0.4)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.6, 0.25, 0.15)
	p.direction = Vector3(0, 0.3, 1)
	p.spread = 40.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, -6, 0)
	p.local_coords = true
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.scale_amount_min = 0.5
	return p

class_name PostMast
extends Node3D
## The mast of a field post (specs/places-look-plan.md, B): nothing else in space
## stands upright, so its outline says "base" from far off, where the post itself
## looks like a small ship lying still. Its top carries the team's shape on four
## sides. A silent post's mast is broken off halfway, without the sign.
## A look: it stops nothing and has no life of its own.

const FOOT := Vector3(0, 1.0, 2.0)   # x and z in cells, y in m: on the truss, clear of every gun's place
const TALL := 34.0        # m, about as tall as the post is long
const THICK := 0.62       # half, at the foot: still a line at 250 m on Low
const ARMS := [[0.42, 6.5], [0.6, 4.8], [0.76, 3.2]]   # [share of the height, half its length]
const SIGN := 2.0         # half the sign's plate, cells
const SIGN_M := Vector2(420.0, 520.0)   # m: past that no screen shows the shape
const POLL := 0.5

var ship: Node
var state := -1           # 0 none yet, 1 whole, 2 broken
var _mast: MeshInstance3D
var _sign: MeshInstance3D
var _t := 0.0
static var _meshes := {}
static var _paint: StandardMaterial3D
static var _shape: ShaderMaterial


static func wants(s: Node) -> bool:
	return FieldPost.is_post(s)


static func make(s: Node) -> PostMast:
	var m := PostMast.new()
	m.name = "PostMast"
	m.ship = s
	m.position = FOOT * Vector3(s.CELL, 1.0, s.CELL)
	m._mast = MeshInstance3D.new()
	m._mast.material_override = _steel()
	m.add_child(m._mast)
	m._sign = MeshInstance3D.new()
	m._sign.material_override = _shapes()
	m._sign.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m._sign.scale = Vector3.ONE * s.CELL
	m._sign.position.y = TALL
	m.add_child(m._sign)
	return m


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = POLL
	_shapes().set_shader_parameter("dark", HullSign._material().get_shader_parameter("dark"))   # in a dark cloud as the ships' signs
	var heart: int = ship.types.find("reactor")
	var now := 2 if Hulk.is_wreck(ship) or ship.wreck >= 0.0 else 0 if heart < 0 or ship.ghost[heart] else 1
	if now != state:
		state = now
		_mast.mesh = null if now == 0 else mast(now == 2)
	_sign.visible = now == 1
	if now == 1:
		var lit: bool = ship.has_power()
		var key := [ship.team, lit]
		if _sign.get_meta("shows", []) != key:
			_sign.set_meta("shows", key)
			_sign.mesh = sign_box(ship.team, 1.0 if lit else HullSign.UNLIT)


## The ships' signs, seen from farther: this one is larger.
static func _shapes() -> ShaderMaterial:
	if _shape == null:
		_shape = HullSign._material().duplicate()
		_shape.set_shader_parameter("fade_m", SIGN_M)
	return _shape


static func sign_box(team: int, light: float) -> Mesh:
	return HullSign._mesh_of(HullSign.SIDES.map(func(d: Vector3i) -> Array:
		return [Vector3i.ZERO, d, team, SIGN, Vector3(d) * (SIGN - HullSign.PROUD)]), light)


## The whole mast, or its lower half with a bent stump.
static func mast(broken: bool) -> Mesh:
	if _meshes.has(broken):
		return _meshes[broken]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var top := TALL * (0.46 if broken else 1.0)
	_beam(st, Vector3.ZERO, Vector3.UP * top, THICK, lerpf(THICK, THICK * 0.55, top / TALL))
	for a: Array in ARMS:
		if broken and a[0] > 0.45:
			break
		var y: float = TALL * a[0]
		_beam(st, Vector3(-a[1] * (0.35 if broken else 1.0), y, 0), Vector3(a[1], y, 0), THICK * 0.6, THICK * 0.6)
		_beam(st, Vector3(0, y, -a[1]), Vector3(0, y, a[1] * (0.6 if broken else 1.0)), THICK * 0.6, THICK * 0.6)
	if broken:
		_beam(st, Vector3.UP * top, Vector3(3.6, top + 1.2, 1.4), THICK * 0.75, THICK * 0.2)
	for k in 4:   # stays from its foot to the first arms
		var way := Vector3(0, 0, 1).rotated(Vector3.UP, PI * 0.5 * k)
		_beam(st, way * (1.6 if k % 2 == 1 else 7.0), Vector3.UP * TALL * 0.28, 0.14, 0.14)
	st.generate_normals()
	_meshes[broken] = st.commit()
	return _meshes[broken]


## A square beam, clockwise seen from outside.
static func _beam(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.BACK if absf(d.z) < 0.9 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	var c := [u + v, v - u, -u - v, u - v]
	for k in 4:
		var p: Vector3 = c[k]
		var q: Vector3 = c[(k + 1) % 4]
		var f := [a + p * ra, a + q * ra, b + q * rb, b + p * rb]
		var out := (p + q)
		if (f[1] - f[0] as Vector3).cross(f[2] - f[0]).dot(out) > 0.0:
			f = [f[0], f[3], f[2], f[1]]
		for w: Vector3 in [f[0], f[1], f[2], f[0], f[2], f[3]]:
			st.add_vertex(w)
	for e: Array in [[b, rb, d], [a, ra, -d]]:
		var f := c.map(func(q: Vector3) -> Vector3: return e[0] + q * e[1])
		if (f[1] - f[0] as Vector3).cross(f[2] - f[0]).dot(e[2]) > 0.0:
			f.reverse()
		for w: Vector3 in [f[0], f[1], f[2], f[0], f[2], f[3]]:
			st.add_vertex(w)


static func _steel() -> StandardMaterial3D:
	if _paint == null:
		_paint = StandardMaterial3D.new()
		_paint.albedo_color = Color(0.72, 0.74, 0.76)
		_paint.roughness = 0.6
		_paint.emission_enabled = true   # a line on its night side as well
		_paint.emission = Color(0.12, 0.123, 0.128)
	return _paint

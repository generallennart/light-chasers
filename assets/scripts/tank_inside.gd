class_name TankInside
extends RespawnBed
## A clone cockpit from the inside: the same glass tank that stands on its hull
## (CloneTank), slim, in the corner behind the seat, and a cable from the
## cockpit's battery to its foot. People come back to life here: the glass fills
## and a body stands in it while somebody does. It eats the battery all the time:
## dashes run along the cable from the battery to the tank and stop when it is
## empty. On its end sits the ship bar's lightning, lit only while it draws. All of it follows respawn_state(), the same as the ship bar's words.

const SCALE := Vector3(0.42, 0.52, 0.42)   # low: the seat and its desks stay in sight
const FOOT_R := (CloneTank.R + 0.34) * 0.42
const PACE := 1.1          # dashes a second past one point: a crawl, no flicker

var _tank: CloneTank
var _cable: ShaderMaterial
var _sign: StandardMaterial3D
var _st := {}


## foot = the tank's place, way = the cable's corners from the battery to it
## (both in the room's metres, on the floor).
static func build(foot: Vector3, way: PackedVector3Array) -> TankInside:
	var r := TankInside.new()
	r.name = "TankInside"
	r._tank = CloneTank.new()
	r._tank.manual = true
	r._tank.scale = SCALE
	r._tank.position = foot
	r.add_child(r._tank)
	r._tank.hollow()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var run := 0.0
	for k in way.size() - 1:
		var a := way[k]
		var b := way[k + 1]
		var f := (b - a).normalized()
		var side := f.cross(Vector3.UP) * 0.09
		var long := a.distance_to(b)
		a -= f * 0.075
		b += f * 0.075
		var q := [[a + side, Vector2(0, run)], [a - side, Vector2(1, run)], [b - side, Vector2(1, run + long)], [b + side, Vector2(0, run + long)]]
		for j in [0, 2, 1, 0, 3, 2]:
			st.set_normal(Vector3.UP)
			st.set_uv(q[j][1])
			st.add_vertex(q[j][0] + Vector3.UP * (0.055 + 0.002 * k))
		run += long
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	r._cable = ShaderMaterial.new()
	r._cable.shader = preload("res://assets/shaders/drain_cable.gdshader")
	mi.material_override = r._cable
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	r.add_child(mi)
	r._power_sign(way[way.size() - 1])
	return r


## The cable's plug: a dark plate with the lightning the ship bar uses for
## power, tilted to the crew's camera.
func _power_sign(at: Vector3) -> void:
	var plug := Node3D.new()
	plug.position = at + Vector3(0, 0.30, -0.14)
	plug.rotation.x = -0.95
	add_child(plug)
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = Color(0.06, 0.065, 0.075)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.34, 0.40, 0.08)
	box.mesh = bm
	box.material_override = dark
	plug.add_child(box)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v: Vector2 in [Vector2(0.25, 1.0), Vector2(0.1, -0.2), Vector2(-0.55, -0.2), Vector2(-0.1, 0.2), Vector2(-0.25, -1.0), Vector2(0.55, 0.2)]:
		st.set_normal(Vector3.BACK)
		st.add_vertex(Vector3(v.x * 0.17, v.y * 0.17, 0.045))
	var bolt := MeshInstance3D.new()
	bolt.mesh = st.commit()
	_sign = StandardMaterial3D.new()
	_sign.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sign.cull_mode = BaseMaterial3D.CULL_DISABLED
	bolt.material_override = _sign
	plug.add_child(bolt)
	for mi: MeshInstance3D in [box, bolt]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func follow(st: Dictionary, part: int, hp_frac: float, _online: bool) -> void:
	_st = {"works": hp_frac > 0.0 and st.why != "broken", "fed": st.why == "",
		"p": float(st.progress) if float(st.left) >= 0.0 and (int(st.part) == part or st.why != "") else -1.0}
	_want = _st.p
	if _want < 0.0 or _p < 0.0 or _want < _p - 0.05:
		_p = _want
	_apply()


func power(_level: float) -> void:
	pass   # the tank has its own light, whatever the room's lamps do


func _apply() -> void:
	if _st.is_empty():
		return
	_tank.set_state(_st.works, _p, _st.fed)
	_cable.set_shader_parameter("pace", PACE if _st.works and _st.fed else 0.0)
	_sign.albedo_color = Color(0.50, 0.80, 1.0) if _st.works and _st.fed else Color(0.20, 0.21, 0.23)
	_cable.set_shader_parameter("lit", 1.0 if _st.works and _st.fed else 0.0)

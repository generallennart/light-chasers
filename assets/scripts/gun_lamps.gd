class_name GunLamps
extends MultiMeshInstance3D
## A lamp at every gun of an Outpost that runs, out when the gun is off, broken or
## lost: when the command deck falls, a raider counts two lamps where nine were
## (vision, 29 Dec: no line on the screen for it). A gun is some four pixels wide
## from 300 m, so its paint tells nothing there. A plain pale light, bigger than a
## star of the sky, steady; on exactly while that gun can fire. One mesh, one draw.

const POLL := 0.2   # s
const PULL := 2.0   # m a lamp stands out of its gun, towards who looks

static var _shader: Shader = preload("res://assets/shaders/gun_lamps.gdshader")

var ship: Node
var lit := 0
var _guns: PackedInt32Array = []
var _was := -1
var _t := 0.0


static func make(s: Node) -> GunLamps:
	var g := GunLamps.new()
	g.name = "GunLamps"
	g.ship = s
	for i in s.types.size():
		if ChartTable.is_gun(s.types[i]):
			g._guns.append(i)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("pull", PULL)
	quad.material = mat
	g.multimesh = MultiMesh.new()
	g.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	g.multimesh.mesh = quad
	g.multimesh.instance_count = g._guns.size()
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.extra_cull_margin = 4.0
	return g


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = POLL
	var on := 0
	var power: bool = ship.wreck < 0.0 and ship.has_power()
	for k in _guns.size():
		var i := _guns[k]
		if power and ship.hp[i] > 0.0 and not ship.ghost[i] and ship.is_online(i) and not ShipSystems.disabled(ship, i) and Supply.can_fire(ship, i):
			on |= 1 << k
	if on == _was:
		return
	_was = on
	lit = 0
	for k in _guns.size():
		var burns := on >> k & 1
		lit += burns
		multimesh.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * burns), ship._meshes[_guns[k]].position))

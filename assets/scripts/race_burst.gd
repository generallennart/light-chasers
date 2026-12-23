class_name RaceBurst
extends Node3D
## A Zoltan dies (vision passed the plan, 23 Dec): the light from its chest
## swells, a thin ball of it runs out to exactly as far as it hurts
## (Skill.BLAST_REACH) and goes out. Team light, 0.4 s. It does the ship no
## harm, so it leaves no scorch and no fire. A wall that stops the harm stops
## the light.

const SWELL := 0.1
const LIFE := 0.4
const WAYS := 96

var _t := 0.0
var _core: MeshInstance3D
var _mats: Array[ShaderMaterial] = []


static func light(s: Node, local: Vector3, team: int) -> void:
	if DisplayServer.get_name() == "headless" or s.interior == null:
		return
	var b := RaceBurst.new()
	b.position = local
	var reach := PackedFloat32Array()
	for k in WAYS:
		var a := ((k + 0.5) / WAYS - 0.5) * TAU
		var way := Vector3(cos(a), 0, sin(a))
		var far := Skill.BLAST_REACH
		if not ShipInterior.line_of_sight(s, local, local + way * far):
			var lo := 0.0
			for i in 7:
				var mid := (lo + far) * 0.5
				if ShipInterior.line_of_sight(s, local, local + way * mid):
					lo = mid
				else:
					far = mid
			far = lo
		reach.append(far)
	var col := Clarity.hull(team).lightened(0.35)
	for flat in [false, true]:
		var mi := MeshInstance3D.new()
		if flat:
			var q := PlaneMesh.new()
			q.size = Vector2.ONE * (Skill.BLAST_REACH * 2.0 + 0.1)
			mi.mesh = q
			mi.position.y = ShipInterior.floor_y(ShipInterior.tile_of(local).y) + 0.05 - local.y
		else:
			var ball := SphereMesh.new()
			ball.radius = 1.0
			ball.height = 2.0
			ball.radial_segments = 64
			ball.rings = 24
			mi.mesh = ball
			mi.custom_aabb = AABB(Vector3.ONE * -3.0, Vector3.ONE * 6.0)
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/race_burst.gdshader")
		m.set_shader_parameter("reach", reach)
		m.set_shader_parameter("flat_ring", flat)
		m.set_shader_parameter("col", col)
		mi.material_override = m
		mi.sorting_offset = 1.0 if flat else 2.0
		b._mats.append(m)
		b.add_child(mi)
	b._core = MeshInstance3D.new()
	var c := SphereMesh.new()
	c.radius = 0.3
	c.height = 0.6
	c.radial_segments = 24
	c.rings = 12
	b._core.mesh = c
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.albedo_color = Clarity.hull(team).lightened(0.6)
	b._core.material_override = cm
	b._core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.add_child(b._core)
	s.interior._deck(ShipInterior.tile_of(local).y).add_child(b)
	b._draw_at(0.0)


func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFE:
		queue_free()
		return
	_draw_at(_t)


func _draw_at(t: float) -> void:
	var out := clampf((t - SWELL) / 0.2, 0.0, 1.0)
	var r := Skill.BLAST_REACH * (1.0 - pow(1.0 - out, 1.7))
	for m in _mats:
		m.set_shader_parameter("radius", r)
		m.set_shader_parameter("fade", 1.0 - smoothstep(0.3, LIFE, t))
	_core.scale = Vector3.ONE * maxf(0.01, lerpf(0.4, 1.0, minf(t / SWELL, 1.0)) if t < SWELL else 1.0 - out)

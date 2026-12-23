extends Node3D
## A Halberd winding up, in the world: a thin line in the shooter's colour from
## the gun to the spot it points at, and across it the 12 m the cut will take.
## A dark case round it keeps it readable on a bright nebula and in grey
## (vision 23 Dec). It grows until the cut comes.

var arena: Node
var drawn := 0   # guard: lines on screen
var _pool := []  # [core, case]


func _process(_delta: float) -> void:
	drawn = 0
	var cam := get_viewport().get_camera_3d()
	if arena.controller != null and arena.controller._split_on():
		cam = arena.controller._split._cams[0]
	if cam != null:
		for id in arena.ships:
			var s = arena.ships[id]
			if not s.alive or s.wind.size() < 6 or s.stowed or not is_instance_valid(s):
				continue
			var gun: int = s.wind[5]
			var col: Color = arena.shot_color(arena.relation(id, s.team, s.seat_of[gun] if gun < s.seat_of.size() else ""), s.team)
			var a: Vector3 = s.wind[2]
			var b: Vector3 = s.wind[3]
			var from: Vector3 = s.global_transform * s.cell_pos(gun)
			var grown := 1.0 + (1.0 - float(s.wind[0]) / Defs.HALBERD_WIND)
			_line(from, (a + b) * 0.5, col, grown, cam)
			_line(a, b, col, grown, cam)
	for k in range(drawn, _pool.size()):
		_pool[k][0].visible = false
		_pool[k][1].visible = false


func _line(a: Vector3, b: Vector3, col: Color, grown: float, cam: Camera3D) -> void:
	if drawn >= _pool.size():
		_pool.append([_rod(false), _rod(true)])
	var near := Geometry3D.get_closest_point_to_segment(cam.global_position, a, b).distance_to(cam.global_position)
	var wide := clampf(near * 0.0011, 0.04, 0.9) * grown
	for k in 2:
		var m: MeshInstance3D = _pool[drawn][k]
		ShipSystems.place_beam(m, a, b)
		m.basis = m.basis.scaled_local(Vector3(wide * (1.0 + k), 1.0, wide * (1.0 + k)))
	(_pool[drawn][0].material_override as StandardMaterial3D).albedo_color = col.lerp(Color.WHITE, 0.25)
	drawn += 1


func _rod(dark: bool) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 1.0
	c.height = 1.0
	c.radial_segments = 8
	c.rings = 1
	m.mesh = c
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_FRONT if dark else BaseMaterial3D.CULL_BACK   # the case shows round the line only
	mat.albedo_color = Color(0.0, 0.0, 0.0)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m

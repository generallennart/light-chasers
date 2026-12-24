class_name PostGround
## What a FIELD POST stands on when it is unfolded on a world (vision 24 Dec:
## "footings and a body that reads as a building on ground"). The post itself is
## a 57 m truss with its dock to the sky; this is the ground works round its
## foot. Origin = the ground under the post, +y up, metres.

const PAD := 24.0         # radius of the slab
const PAD_H := 3.0        # its top over the ground: the post stands on it
const COLLAR := 22.5      # where the legs hold the truss, over the slab
const REACH := 34.0       # the farthest solid thing


static func build(team: int, world_r: float) -> Node3D:
	var root := Node3D.new()
	root.name = "PostGround"
	var steel := Art.body_material(Color(0.42, 0.45, 0.5))
	var dark := Art.body_material(Color(0.2, 0.22, 0.26))
	var paint := Art.body_material(Clarity.hull(team))
	var lamp := StandardMaterial3D.new()
	lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp.albedo_color = Color(1.0, 0.93, 0.8)
	var drop := func(r: float) -> float: return world_r - sqrt(maxf(world_r * world_r - r * r, 0.0))
	# The slab, sunk into the ball of the world, with a painted edge.
	_cyl(root, dark, PAD + 3.0, PAD + 5.0, 9.0, Vector3(0, PAD_H - 1.2 - 4.5, 0), 8)
	_cyl(root, steel, PAD, PAD + 1.0, 1.2, Vector3(0, PAD_H - 0.6, 0), 8)
	_cyl(root, dark, 9.0, 10.0, 2.4, Vector3(0, PAD_H + 1.2, 0), 8)
	# Four raking legs up to a collar.
	for k in 4:
		var a := PI * 0.25 + PI * 0.5 * k
		var d := Vector3(cos(a), 0, sin(a))
		var foot := d * 21.0 + Vector3(0, PAD_H, 0)
		var top := d * 5.0 + Vector3(0, PAD_H + COLLAR, 0)
		_rod(root, steel, foot, top, 1.1)
		_rod(root, dark, foot.lerp(top, 0.45), d * 2.0 + Vector3(0, PAD_H + 5.0, 0), 0.6)
		_box(root, dark, Vector3(5, 2.4, 5), foot + Vector3(0, 0.6, 0), -a)
		_box(root, paint, Vector3(5.2, 0.7, 5.2), foot + Vector3(0, 1.9, 0), -a)
		# Lamp on each foot, shining up the tower.
		_box(root, lamp, Vector3(1.4, 0.7, 1.4), foot + Vector3(0, 2.6, 0) - d * 0.6, -a)
		var spot := SpotLight3D.new()
		spot.light_color = Color(1.0, 0.93, 0.8)
		spot.light_energy = 6.0
		spot.spot_range = 75.0
		spot.spot_angle = 24.0
		spot.spot_attenuation = 0.6
		root.add_child(spot)
		spot.look_at_from_position(foot + Vector3(0, 3.2, 0) + d * 5.0, Vector3(0, PAD_H + 34.0, 0))
		var next := PI * 0.25 + PI * 0.5 * (k + 1)
		_rod(root, paint, top, Vector3(cos(next), 0, sin(next)) * 5.0 + Vector3(0, PAD_H + COLLAR, 0), 0.8)
	# The halls round it: two barrel roofs and a dome, joined by tubes.
	for one in [[0.0, 17.0], [PI, 13.0]]:
		var a: float = one[0]
		var d := Vector3(cos(a), 0, sin(a))
		var at: Vector3 = d * (PAD + 1.0)
		at.y = PAD_H - 1.0
		_hall(root, steel, dark, paint, lamp, at, a, one[1])
		_rod(root, dark, at * Vector3(0.6, 0, 0.6) + Vector3(0, PAD_H + 1.0, 0), d * 8.0 + Vector3(0, PAD_H + 1.0, 0), 1.4)
	var dome_at := Vector3(0, PAD_H - 0.4, PAD - 4.0)
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 5.5
	sm.height = 5.5
	sm.is_hemisphere = true
	sm.radial_segments = 12
	sm.rings = 4
	dome.mesh = sm
	dome.material_override = steel
	dome.position = dome_at
	root.add_child(dome)
	_cyl(root, lamp, 5.62, 5.62, 0.5, dome_at + Vector3(0, 0.9, 0), 12)
	# The lit ground: a warm pool that follows the ball.
	root.add_child(_pool(world_r, 70.0))
	# Low posts with lamps, a wide broken circle: the edge of the landing site.
	for k in 12:
		if k % 3 == 2:
			continue
		var a := TAU * k / 12.0
		var p := Vector3(cos(a), 0, sin(a)) * 62.0
		p.y = -drop.call(62.0)
		_cyl(root, dark, 0.5, 0.9, 4.0, p + Vector3(0, 1.4, 0), 6)
		_box(root, lamp, Vector3(1.3, 0.8, 1.3), p + Vector3(0, 3.7, 0), a)
	return root


static func _hall(root: Node3D, steel: Material, dark: Material, paint: Material, lamp: Material, at: Vector3, a: float, long: float) -> void:
	var h := Node3D.new()
	h.position = at
	h.rotation.y = -a
	root.add_child(h)
	var roof := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 4.5
	cm.bottom_radius = 4.5
	cm.height = long
	cm.radial_segments = 12
	cm.rings = 1
	roof.mesh = cm
	roof.material_override = steel
	roof.rotation = Vector3(PI * 0.5, 0, 0)
	h.add_child(roof)
	_box(h, dark, Vector3(10.0, 3.0, long + 0.6), Vector3(0, -1.0, 0), 0.0)
	for s in [-1.0, 1.0]:
		_box(h, paint, Vector3(9.4, 0.7, 0.7), Vector3(0, 1.0, s * long * 0.5), 0.0)
		for w in int(long / 3.2):   # windows
			_box(h, lamp, Vector3(0.35, 1.0, 1.7), Vector3(s * 4.35, 1.4, (w - (int(long / 3.2) - 1) * 0.5) * 3.2), 0.0)


static func _pool(world_r: float, r: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 10
	var segs := 40
	for i in rings:
		for k in segs:
			for q in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var rr: float = r * (i + q[0]) / rings
				var a: float = TAU * (k + q[1]) / segs
				st.set_color(Color(1.0, 0.86, 0.62, pow(1.0 - rr / r, 1.4) * 0.55))
				st.add_vertex(Vector3(cos(a) * rr, 0.5 - (world_r - sqrt(maxf(world_r * world_r - rr * rr, 0.0))), sin(a) * rr))
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override = mat
	return m


static func _cyl(root: Node3D, mat: Material, top: float, bottom: float, h: float, at: Vector3, segs: int) -> void:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	m.position = at
	root.add_child(m)


static func _box(root: Node3D, mat: Material, size: Vector3, at: Vector3, yaw: float) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = at
	m.rotation.y = yaw
	root.add_child(m)


static func _rod(root: Node3D, mat: Material, a: Vector3, b: Vector3, r: float) -> void:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = a.distance_to(b)
	c.radial_segments = 6
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	var y := (b - a).normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.UP).normalized()
	m.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
	root.add_child(m)

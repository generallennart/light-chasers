class_name PostGround
## What a FIELD POST stands on when it is unfolded on a world (vision 24 Dec:
## "footings and a body that reads as a building on ground"). The post itself is
## a 57 m truss with its dock to the sky; this is the ground works round its
## foot. Origin = the ground under the post, +y up, metres.

##
## The works are solid, like rock: nothing breaks or boards them (vision 24
## Dec). solids() gives the balls that shots, ships and gun sights meet; the
## arena mixes them into rocks_near(). When the post falls they stay as a dark
## ruin until a post stands there again. Every peer keeps its own list
## (arena.ground_works), found from where the posts stand; the ruins also
## travel in the economy's snapshot, for whoever joins later.

const RUIN := preload("res://assets/shaders/ruin.gdshader")
const PAD := 24.0         # radius of the slab
const PAD_H := 3.0        # its top over the ground: the post stands on it
const COLLAR := 14.0      # where the legs hold the truss, over the slab: under its side guns (22 m), so they see out
const REACH := 40.0       # no solid thing lies farther from the foot
const NEAR := 85.0        # who is this near the foot asks for the solids (a big hull is 45 m)
const HALLS := [[0.0, 12.0], [PI, 9.0]]   # angle, length: low and plain, the tower is the target
const HALL_R := 3.0
const DOME_R := 4.0
const LEG_FOOT := 21.0
const LEG_TOP := 5.0
const HALF := 28.5        # the post's middle over the slab: the side guns clear the legs
const PIER := HALF - 9.5 * Unit.CELL   # its tail stands on a pier this high
const PIER_R := 2.4

const FLAT_R := 1.0e5     # m, the round of level ground

static var show_all := false   # stills: also what my team does not see


# --- Which works stand where -----------------------------------------------------

## Where a post stands on a site: its middle, and its turn (dock to the sky).
static func stand(ground: Vector3, up: Vector3) -> Transform3D:
	var y := up.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(x, x.cross(y), -y), ground + y * (PAD_H + HALF))


## The ground a post stands on, a world's or the giant asteroid's: {at: ground under it, up, r}, or {}.
static func under(arena: Node, p: Node) -> Dictionary:
	if arena.galaxy == null:
		return {}
	var sy: Dictionary = arena.galaxy.system(int(p.system))
	for w in sy.get("planets", []):
		if not SystemTypes.PLANETS[w[3]].solid:
			continue
		var mid: Vector3 = sy.offset + (w[0] as Vector3)
		var off: Vector3 = p.global_position - mid
		if absf(off.length() - float(w[1]) - HALF - PAD_H) < 8.0:
			return {"at": mid + off.normalized() * float(w[1]), "up": off.normalized(), "r": float(w[1])}
	var rock := GiantAsteroid.of(sy)
	for f in GiantAsteroid.flats(rock) if not rock.is_empty() else []:   # level ground, no ball
		if p.global_position.distance_to(sy.offset + f.pos + f.up * (HALF + PAD_H)) < 8.0:
			return {"at": sy.offset + f.pos, "up": f.up, "r": FLAT_R}
	return {}


## Twice a second, on every peer: new posts get their works, fallen ones leave
## a ruin, a ruin goes when a post stands there again.
static func step(arena: Node) -> void:
	for id in arena.ships:
		var p = arena.ships[id]
		if not p.alive or not FieldPost.is_post(p) or arena.ground_works.any(func(g): return g.post == id):
			continue
		var w := under(arena, p)
		if w.is_empty():
			continue
		for g in arena.ground_works.filter(func(o): return o.post == 0 and o.sys == int(p.system) and o.at.distance_to(w.at) < REACH * 2.0):
			_drop(arena, g)
		_add(arena, w.at, w.up, w.r, int(p.system), p.team, id)
	for g in arena.ground_works:
		if g.post == 0:
			continue
		var p = arena.ships.get(g.post)
		if p == null or not p.alive:
			g.post = 0
			_show(arena, g)
		elif g.node:   # an enemy post nobody sees gives nothing away
			g.node.visible = p.visible or show_all


static func _add(arena: Node, at: Vector3, up: Vector3, r: float, sys: int, team: int, post: int) -> void:
	var g := {"at": at, "up": up, "r": r, "sys": sys, "team": team, "post": post, "node": null, "solids": []}
	var turn := _turn(up)
	for s in solids():
		g.solids.append([at + turn * (s[0] as Vector3), s[1]])
	arena.ground_works.append(g)
	_show(arena, g)


static func _drop(arena: Node, g: Dictionary) -> void:
	if g.node:
		g.node.queue_free()
	arena.ground_works.erase(g)


static func _show(arena: Node, g: Dictionary) -> void:
	if g.node:
		g.node.queue_free()
		g.node = null
	if DisplayServer.get_name() == "headless":
		return
	g.node = build(g.team, g.r, g.post != 0)
	arena.add_child(g.node)
	g.node.global_transform = Transform3D(_turn(g.up), g.at)


static func _turn(up: Vector3) -> Basis:
	return stand(Vector3.ZERO, up).basis * Basis(Vector3.RIGHT, -PI * 0.5)


## What rocks_near() adds round a point.
static func near(arena: Node, pos: Vector3, sys: int) -> Array:
	for g in arena.ground_works:
		if g.sys == sys and pos.distance_squared_to(g.at) < NEAR * NEAR:
			return g.solids
	return []


static func owns(arena: Node, rk: Array) -> bool:
	return arena.ground_works.any(func(g): return g.solids.any(func(s): return is_same(s, rk)))


## The ruins for the snapshot, and taken from it.
static func ruins(arena: Node) -> Array:
	return arena.ground_works.filter(func(g): return g.post == 0).map(func(g): return [g.at, g.up, g.r, g.sys, g.team])


static func take_ruins(arena: Node, list: Array) -> void:
	for r in list:
		if not arena.ground_works.any(func(g): return g.sys == int(r[3]) and g.at.distance_to(r[0]) < REACH):
			_add(arena, r[0], r[1], r[2], int(r[3]), int(r[4]), 0)


# --- Its shape ---------------------------------------------------------------------

## The solid part as balls, [middle, radius], origin and axes as in build().
static func solids() -> Array:
	var out := []
	# The slab: the top of one great ball, 3 m high in the middle, level with the ground at the rim.
	var big := (PAD * PAD + PAD_H * PAD_H) / (2.0 * PAD_H)
	out.append([Vector3(0, PAD_H - big, 0), big])
	for k in 3:
		out.append([Vector3(0, PAD_H + PIER * (k + 0.5) / 3.0, 0), PIER_R])
	for k in 4:
		var d := _leg_dir(k)
		var foot := d * LEG_FOOT + Vector3(0, PAD_H, 0)
		var top := d * LEG_TOP + Vector3(0, PAD_H + COLLAR, 0)
		out.append([foot + Vector3(0, 0.6, 0), 2.6])
		var n := 11
		for i in range(1, n + 1):
			out.append([foot.lerp(top, float(i) / n), 1.6])
	for h in HALLS:
		var d := Vector3(cos(h[0]), 0, sin(h[0]))
		var n := ceili(float(h[1]) / HALL_R)
		for i in n:
			out.append([_hall_at(h[0]) + d.cross(Vector3.UP) * ((i + 0.5) / n - 0.5) * float(h[1]), HALL_R + 0.3])
	out.append([Vector3(0, PAD_H - 0.4, PAD - 5.0), DOME_R])
	return out


static func _leg_dir(k: int) -> Vector3:
	var a := PI * 0.25 + PI * 0.5 * k
	return Vector3(cos(a), 0, sin(a))


static func _hall_at(a: float) -> Vector3:
	return Vector3(cos(a) * (PAD - 3.0), PAD_H, sin(a) * (PAD - 3.0))


## lit: a post stands here. Else a ruin: no light, no team colour.
static func build(team: int, world_r: float, lit := true) -> Node3D:
	var root := Node3D.new()
	root.name = "PostGround"
	var steel: Material = Art.body_material(Color(0.42, 0.45, 0.5)) if lit else _ruin(0.26)
	var dark: Material = Art.body_material(Color(0.2, 0.22, 0.26)) if lit else _ruin(0.17)
	var paint: Material = Art.body_material(Clarity.hull(team)) if lit else dark
	var lamp: Material = dark
	if lit:
		var l := StandardMaterial3D.new()
		l.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		l.albedo_color = Color(1.0, 0.93, 0.8)
		lamp = l
	# The slab, sunk into the ball of the world.
	_cyl(root, dark, PAD + 3.0, PAD + 5.0, 9.0, Vector3(0, PAD_H - 1.2 - 4.5, 0), 8)
	_cyl(root, steel, PAD, PAD + 1.0, 1.2, Vector3(0, PAD_H - 0.6, 0), 8)
	_cyl(root, dark, 9.0, 10.0, 1.2, Vector3(0, PAD_H + 0.6, 0), 8)
	_cyl(root, dark, PIER_R, PIER_R + 0.8, PIER, Vector3(0, PAD_H + PIER * 0.5, 0), 8)
	_cyl(root, steel, PIER_R + 0.7, PIER_R + 0.7, 1.0, Vector3(0, PAD_H + PIER - 0.5, 0), 8)
	# Four raking legs up to a collar.
	for k in 4:
		var a := PI * 0.25 + PI * 0.5 * k
		var d := _leg_dir(k)
		var foot := d * LEG_FOOT + Vector3(0, PAD_H, 0)
		var top := d * LEG_TOP + Vector3(0, PAD_H + COLLAR, 0)
		_rod(root, steel, foot, top, 1.1)
		_rod(root, dark, foot.lerp(top, 0.45), d * 2.0 + Vector3(0, PAD_H + 3.0, 0), 0.6)
		_box(root, dark, Vector3(5, 2.4, 5), foot + Vector3(0, 0.6, 0), -a)
		_box(root, paint, Vector3(5.2, 0.7, 5.2), foot + Vector3(0, 1.9, 0), -a)
		_rod(root, paint, top, _leg_dir(k + 1) * LEG_TOP + Vector3(0, PAD_H + COLLAR, 0), 0.8)
		if not lit:
			continue
		# A lamp on each foot, shining up the tower.
		_box(root, lamp, Vector3(1.4, 0.7, 1.4), foot + Vector3(0, 2.6, 0) - d * 0.6, -a)
		if not Quality.low():
			var spot := SpotLight3D.new()
			spot.light_color = Color(1.0, 0.93, 0.8)
			spot.light_energy = 6.0
			spot.spot_range = 75.0
			spot.spot_angle = 24.0
			spot.spot_attenuation = 0.6
			root.add_child(spot)
			spot.look_at_from_position(foot + Vector3(0, 3.2, 0) + d * 5.0, Vector3(0, PAD_H + 34.0, 0))
	# Two low halls and a dome.
	for h in HALLS:
		var d := Vector3(cos(h[0]), 0, sin(h[0]))
		_hall(root, steel, dark, lamp, _hall_at(h[0]), h[0], h[1])
		_rod(root, dark, d * (PAD - 5.0) + Vector3(0, PAD_H + 0.6, 0), d * 8.0 + Vector3(0, PAD_H + 0.6, 0), 1.0)
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = DOME_R
	sm.height = DOME_R
	sm.is_hemisphere = true
	sm.radial_segments = 12
	sm.rings = 4
	dome.mesh = sm
	dome.material_override = steel
	dome.position = Vector3(0, PAD_H - 0.4, PAD - 5.0)
	root.add_child(dome)
	_bake(root)
	if lit:
		root.add_child(_pool(world_r, 70.0))   # a warm pool that follows the ball
	return root


static func _ruin(grey: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = RUIN
	m.set_shader_parameter("grey", grey)
	return m


## One mesh with a surface per material, instead of sixty.
static func _bake(root: Node3D) -> void:
	var by := {}
	for m in root.find_children("*", "MeshInstance3D", true, false):
		if not by.has(m.material_override):
			by[m.material_override] = SurfaceTool.new()
			by[m.material_override].begin(Mesh.PRIMITIVE_TRIANGLES)
		var t: Transform3D = m.transform
		var up: Node = m.get_parent()
		while up != root:
			t = up.transform * t
			up = up.get_parent()
		by[m.material_override].append_from(m.mesh, 0, t)
	for c in root.get_children():
		if c is MeshInstance3D or c.get_class() == "Node3D":
			root.remove_child(c)
			c.free()
	var mesh := ArrayMesh.new()
	for mat in by:
		by[mat].commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	var one := MeshInstance3D.new()
	one.mesh = mesh
	root.add_child(one)


static func _hall(root: Node3D, steel: Material, dark: Material, lamp: Material, at: Vector3, a: float, long: float) -> void:
	var h := Node3D.new()
	h.position = at
	h.rotation.y = -a
	root.add_child(h)
	var roof := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = HALL_R
	cm.bottom_radius = HALL_R
	cm.height = long
	cm.radial_segments = 12
	cm.rings = 1
	roof.mesh = cm
	roof.material_override = steel
	roof.rotation = Vector3(PI * 0.5, 0, 0)
	h.add_child(roof)
	_box(h, dark, Vector3(HALL_R * 2.0 + 0.8, 1.4, long + 0.6), Vector3(0, 0, 0), 0.0)
	_box(h, lamp, Vector3(0.3, 0.8, 1.5), Vector3(HALL_R - 0.2, 1.5, long * 0.25), 0.0)   # one window


## The marked ground of a landing site (scripts/galaxy/landing_sites.gd), post
## or no post: lamps let into the ground, each with its patch of light, in a
## circle broken in four places. Flat, so there is nothing to run into.
## The levelled, paler floor inside is the world's own shader (site_dir).
static func site_marks(world_r: float, wide: float) -> Node3D:
	var spots: Array = []
	for k in 24:
		if k % 6 != 0:
			var tilt := Basis(Vector3.UP, TAU * k / 24.0) * Basis(Vector3.RIGHT, wide / world_r)
			spots.append(Transform3D(tilt, tilt.y * world_r - Vector3(0, world_r, 0)))
	return marks_at(spots, _pool(world_r, 13.0, 0.6, 3, 12))


## The lamps themselves, one on each spot (y = up from the ground there), each
## with a copy of the patch of light `glow`.
static func marks_at(spots: Array, glow: MeshInstance3D) -> Node3D:
	var root := Node3D.new()
	root.name = "SiteMarks"
	var lamp := StandardMaterial3D.new()
	lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp.albedo_color = Color(1.0, 0.93, 0.8)
	var plate := Art.body_material(Color(0.13, 0.14, 0.16))
	for at: Transform3D in spots:
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 1.2
		c.bottom_radius = 1.6
		c.height = 1.4
		c.radial_segments = 8
		c.rings = 1
		m.mesh = c
		m.material_override = lamp
		m.transform = at
		root.add_child(m)
		_box(root, plate, Vector3(6.0, 1.0, 6.0), at.origin, 0.0)   # a dark plate: on ice the light alone is lost
		root.get_child(-1).transform = at
		var g := MeshInstance3D.new()
		g.mesh = glow.mesh
		g.material_override = glow.material_override
		g.transform = at
		root.add_child(g)
	glow.free()
	_bake(root)
	return root


static func _pool(world_r: float, r: float, strong := 0.55, rings := 10, segs := 40) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rings:
		for k in segs:
			for q in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var rr: float = r * (i + q[0]) / rings
				var a: float = TAU * (k + q[1]) / segs
				st.set_color(Color(1.0, 0.86, 0.62, pow(1.0 - rr / r, 1.4) * strong))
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

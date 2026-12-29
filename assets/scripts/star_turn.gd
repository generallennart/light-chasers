class_name StarTurn
## A star that a strange seed turns (Phenomena.seed_progress): flat plates of
## crystal close over its fire, one after another from four places at once,
## until the ball has become a cut stone with corners. It shows by its outline
## and its greys, not by its hue. All of it closed = its wind eats ships.
## Drawing only; the star burns and kills as far out as before.

const SHADER := preload("res://assets/shaders/star_turn.gdshader")
const PLATES := 36
const LAST := 8      # stay open all round until the count is at zero, then close together
static var _mesh: ArrayMesh


## Every drawn frame for a seeded system. `turned`: 0 the first plate, 1 all.
static func show_on(centre: Node3D, turned: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var stars: Array = centre.get_children().filter(func(c: Node) -> bool: return c.has_meta("star_r"))
	for n: Node3D in stars:
		var stone := n.get_node_or_null("Stone") as MeshInstance3D
		if stone == null:
			stone = make(float(n.get_meta("star_r")), 0.0)
			n.add_child(stone)
			# The fire's light goes with the fire.
			for c in n.get_children():
				if c is MeshInstance3D and c.material_override is ShaderMaterial and c.material_override.shader == PhenomenaArt.STAR_GLOW:
					c.set_meta("was", c.material_override.get_shader_parameter("strength"))
		if float(n.get_meta("turned", -1.0)) == turned:
			continue
		n.set_meta("turned", turned)
		(stone.material_override as ShaderMaterial).set_shader_parameter("turned", turned)
		(n.get_meta("star_body") as Node3D).visible = turned < 1.0
		for c in n.get_children():
			if c.has_meta("was"):
				if c.name == "Face":
					c.visible = turned < 1.0
				c.material_override.set_shader_parameter("strength", float(c.get_meta("was")) * lerpf(1.0, 0.3, turned * turned))


## The closed stone alone, for a star that was strange from the start.
static func make(r: float, turned := 1.0) -> MeshInstance3D:
	var stone := MeshInstance3D.new()
	stone.name = "Stone"
	stone.mesh = _plates()
	stone.scale = Vector3.ONE * r
	stone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.render_priority = 2   # after the face light (1), which would veil it
	m.set_shader_parameter("turned", turned)
	stone.material_override = m
	return stone


## A ball cut flat on PLATES sides, one unit in radius to its flats. Each corner
## knows its plate: COLOR.r a number of its own, COLOR.g when it closes (0..1);
## UV.x is 0 in the plate's middle and 1 on its rim.
static func _plates() -> ArrayMesh:
	if _mesh:
		return _mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var out: Array[Vector3] = []
	var far: Array[float] = []
	# Uneven on purpose, big sides beside slivers: even ones made a football.
	while out.size() < PLATES:
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		if out.all(func(o: Vector3) -> bool: return o.angle_to(d) > 0.27):
			out.append(d)
			far.append(rng.randf_range(1.02, 1.1))
	# It begins in four places far apart, so from any side one sees some of it closed.
	var near := func(i: int) -> float:
		return [Vector3(1, 1, 1), Vector3(-1, -1, 1), Vector3(-1, 1, -1), Vector3(1, -1, -1)].map(func(q: Vector3) -> float: return out[i].dot(q)).max()
	var order := range(PLATES)
	order.sort_custom(func(i: int, j: int) -> bool: return near.call(i) > near.call(j))
	# The last ones lie spread over the whole ball: from any side some stand open
	# and burn until the end (vision: it must not look shut while the count runs).
	var last := [order[-1]]
	while last.size() < LAST:
		var apart := func(i: int) -> float: return last.map(func(j: int) -> float: return out[i].angle_to(out[j])).min()
		last.append(order.reduce(func(best: int, i: int) -> int: return i if apart.call(i) > apart.call(best) else best))
	order = order.filter(func(i: int) -> bool: return i not in last) + last
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in PLATES:
		var side := out[i].cross(Vector3.UP if absf(out[i].y) < 0.9 else Vector3.RIGHT).normalized()
		var up := side.cross(out[i])
		var face: Array[Vector3] = []
		for c: Vector2 in [Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2)]:
			face.append(out[i] * far[i] + side * c.x + up * c.y)
		for j in PLATES:   # what the other sides leave of it
			if j == i:
				continue
			var left: Array[Vector3] = []
			for k in face.size():
				var p := face[k]
				var q := face[(k + 1) % face.size()]
				var dp := p.dot(out[j]) - far[j]
				var dq := q.dot(out[j]) - far[j]
				if dp <= 0.0:
					left.append(p)
				if dp * dq < 0.0:
					left.append(p.lerp(q, dp / (dp - dq)))
			face = left
		if face.size() < 3:
			continue
		var mid := Vector3.ZERO
		for p in face:
			mid += p / face.size()
		var note := Color(rng.randf(), minf(float(order.find(i)) / (PLATES - LAST), 1.0), 0.0)
		for k in face.size():
			var tri := [mid, face[(k + 1) % face.size()], face[k]]
			if (tri[1] - tri[0] as Vector3).cross(tri[2] - tri[0]).dot(out[i]) > 0.0:   # clockwise from outside
				tri = [mid, face[k], face[(k + 1) % face.size()]]
			for q in 3:
				st.set_color(note)
				st.set_uv(Vector2(0.0 if q == 0 else 1.0, 0.0))
				st.set_normal(out[i])
				st.add_vertex(tri[q])
			# Its broken edge, down into the fire: a plate, no sheet of paper.
			var a := face[k]
			var b := face[(k + 1) % face.size()]
			var side_out := (b - a).cross(out[i])
			if side_out.dot(a - mid) < 0.0:
				side_out = -side_out
			a *= 0.997   # a hair under the rim, or the two show in patches
			b *= 0.997
			for v: Vector3 in [a, b, b * 0.9, a, b * 0.9, a * 0.9]:
				st.set_color(Color(note.r, note.g, 1.0))
				st.set_uv(Vector2(0.97 if v == a or v == b else 0.5, 0.0))
				st.set_normal(side_out.normalized())
				st.add_vertex(v)
	_mesh = st.commit()
	return _mesh


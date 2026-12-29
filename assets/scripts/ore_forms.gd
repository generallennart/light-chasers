class_name OreForms
## The forms of the six rare ores: each the sign it has in the store (Items
## "shape"), cut as a thick plate that stands on the rock. An eye that sees no
## hue tells them apart by the outline (vision, 29 Dec 2026).

const THICK := 0.34      # of its height
static var _made: Dictionary = {}


## One unit high, its foot a little below the ground. `plain`: the same outline
## with fewer faces and open inside its hole, for the many of a cut rock's pieces.
static func of(kind: String, plain := false) -> Mesh:
	var shape := str(Items.KINDS.get(kind, {}).get("shape", ""))
	var key := [shape, plain]
	if not _made.has(key):
		_made[key] = _make_plain(shape) if plain else _make(shape)
	return _made[key]


static func _make(shape: String) -> Mesh:
	var line := PackedVector2Array()
	match shape:
		"diamond":
			return _gem([[-0.6, 0.0], [0.0, 0.38], [0.66, 0.0]], 4, false)   # one double point: a diamond from any side
		"hexagon":
			# A nut: six corners, a small hole, the rim cut in six slopes.
			return _gem([[-0.15, 0.17], [-0.15, 0.42], [0.0, 0.6], [0.15, 0.42], [0.15, 0.17], [-0.15, 0.17]], 6, true)
		"star":
			for k in 10:
				line.append(Vector2.from_angle(PI / 2 + TAU * k / 10.0) * (0.82 if k % 2 == 0 else 0.24))
		"cross":
			for q: Vector2 in [Vector2(0.15, 0.5), Vector2(0.15, 0.15), Vector2(0.5, 0.15)]:
				line.append(q)
			var arm := line.duplicate()
			for k in range(1, 4):
				for q in [arm[2], arm[1], arm[0]] if k % 2 == 1 else [arm[0], arm[1], arm[2]]:
					line.append(Vector2(q.x if k == 0 or k == 1 else -q.x, -q.y if k == 1 or k == 2 else q.y))
		"triangle":   # on its point, as in the store
			line = [Vector2(0, -0.5), Vector2(0.52, 0.4), Vector2(-0.52, 0.4)]
		"ring":
			return _ring()
	return _plate(line)


## The same outline from a third to a half of the faces: for a piece of a cut
## rock, which carries many of them (frame time on Low, 29 Dec 2026).
static func _make_plain(shape: String) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	match shape:
		"hexagon":
			return _gem([[-0.15, 0.2], [-0.13, 0.56], [0.13, 0.56], [0.15, 0.2]], 6, true)
		"ring":   # a sharp rim, open inside
			return _gem([[-0.17, 0.27], [0.0, 0.52], [0.17, 0.27]], 8, true)
		"star":   # two low points on one outline
			var up := Vector3(0, 0.24, 0)
			for k in 10:
				var a := Vector2.from_angle(PI / 2 + TAU * k / 10.0) * (0.82 if k % 2 == 0 else 0.24)
				var b := Vector2.from_angle(PI / 2 + TAU * (k + 1) / 10.0) * (0.24 if k % 2 == 0 else 0.82)
				for z: float in [THICK * 0.6, -THICK * 0.6]:
					_tri(st, Vector3(a.x, a.y, 0) + up, Vector3(b.x, b.y, 0) + up, Vector3(0, 0, z) + up, up)
		"cross":
			_slab(st, [Vector2(-0.15, -0.5), Vector2(0.15, -0.5), Vector2(0.15, 0.5), Vector2(-0.15, 0.5)])
			_slab(st, [Vector2(-0.5, -0.15), Vector2(0.5, -0.15), Vector2(0.5, 0.15), Vector2(-0.5, 0.15)])
		"triangle":
			_slab(st, [Vector2(0, -0.5), Vector2(0.52, 0.4), Vector2(-0.52, 0.4)])
		_:
			return _make(shape)
	st.generate_normals()
	return st.commit()


## A plate of any outline without inward corners.
static func _slab(st: SurfaceTool, line: Array) -> void:
	var z := Vector3(0, 0, THICK * 0.5)
	var p := line.map(func(q: Vector2) -> Vector3: return Vector3(q.x, q.y + 0.24, 0))
	var mid := p.reduce(func(m: Vector3, q: Vector3) -> Vector3: return m + q) / p.size() as Vector3
	for k in range(1, p.size() - 1):
		_tri(st, p[0] + z, p[k] + z, p[k + 1] + z, mid)
		_tri(st, p[0] - z, p[k] - z, p[k + 1] - z, mid)
	for k in p.size():
		var q: Vector3 = p[(k + 1) % p.size()]
		_tri(st, p[k] + z, q + z, q - z, mid)
		_tri(st, p[k] + z, q - z, p[k] - z, mid)


static func _ring() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := 12
	for k in n:
		var a := Vector2.from_angle(TAU * k / n)
		var b := Vector2.from_angle(TAU * (k + 1) / n)
		_box(st, [a * 0.27, a * 0.5, b * 0.5, b * 0.27])
	st.generate_normals()
	return st.commit()


## A cut stone: rings of `n` corners, each [height, half width] along its axis.
## `flat`: the axis lies level, the stone stands on its rim.
static func _gem(rings: Array, n: int, flat: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var up := Vector3(0, 0.24, 0)
	var at := func(ring: Array, k: int) -> Vector3:
		var q := Vector2.from_angle(TAU * k / n) * float(ring[1])
		return (Vector3(q.x, q.y, ring[0]) if flat else Vector3(q.x, ring[0], q.y)) + up
	for i in rings.size() - 1:
		for k in n:
			var a: Vector3 = at.call(rings[i], k)
			var b: Vector3 = at.call(rings[i], k + 1)
			var c: Vector3 = at.call(rings[i + 1], k)
			var d: Vector3 = at.call(rings[i + 1], k + 1)
			# Away from the middle of its own ring of stone, or a hole's wall turns inside out.
			var mid := up if rings[0][1] == 0.0 else at.call([0.0, 0.38], k) as Vector3
			if not a.is_equal_approx(b):
				_tri(st, a, b, d if c.is_equal_approx(d) else c, mid)
			if not c.is_equal_approx(d):
				_tri(st, b, d, c, mid)
	st.generate_normals()
	return st.commit()


## The outline, thick. Any star-shaped outline round its middle will do.
static func _plate(line: PackedVector2Array) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for k in line.size():
		_box(st, [Vector2.ZERO, line[k], line[(k + 1) % line.size()]])
	st.generate_normals()
	return st.commit()


## Front, back and the outer side(s) of one piece of a plate.
static func _box(st: SurfaceTool, p: Array) -> void:
	var up := Vector3(0, 0.24, 0)   # its foot stands in the stone
	var f := p.map(func(q: Vector2) -> Vector3: return Vector3(q.x, q.y, THICK * 0.5) + up)
	var b := p.map(func(q: Vector2) -> Vector3: return Vector3(q.x, q.y, -THICK * 0.5) + up)
	var mid := (f[0] + f[1] + f[2] + b[0] + b[1] + b[2]) / 6.0 as Vector3
	for k in range(1, p.size() - 1):
		_tri(st, f[0], f[k], f[k + 1], mid)
		_tri(st, b[0], b[k], b[k + 1], mid)
	var sides := [[1, 2]] if p.size() == 3 else [[1, 2], [3, 0]]
	for s: Array in sides:
		_tri(st, f[s[0]], f[s[1]], b[s[1]], mid)
		_tri(st, f[s[0]], b[s[1]], b[s[0]], mid)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, inside: Vector3) -> void:
	if (b - a).cross(c - a).dot((a + b + c) / 3.0 - inside) > 0.0:   # clockwise from outside
		var t := b
		b = c
		c = t
	for v in [a, b, c]:
		st.add_vertex(v)

class_name OreForms
## The forms of the six rare ores: each the sign it has in the store (Items
## "shape"), cut as a thick plate that stands on the rock. An eye that sees no
## hue tells them apart by the outline (vision, 29 Dec 2026).

const THICK := 0.34      # of its height
static var _made: Dictionary = {}


## One unit high, its foot a little below the ground.
static func of(kind: String) -> Mesh:
	var shape := str(Items.KINDS.get(kind, {}).get("shape", ""))
	if not _made.has(shape):
		_made[shape] = _make(shape)
	return _made[shape]


static func _make(shape: String) -> Mesh:
	var line := PackedVector2Array()
	match shape:
		"diamond":
			line = [Vector2(0, -0.55), Vector2(0.33, 0), Vector2(0, 0.6), Vector2(-0.33, 0)]
		"hexagon":
			for k in 6:
				line.append(Vector2.from_angle(TAU * k / 6.0) * 0.48)
		"star":
			for k in 10:
				line.append(Vector2.from_angle(PI / 2 + TAU * k / 10.0) * (0.58 if k % 2 == 0 else 0.23))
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

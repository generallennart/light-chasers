class_name InteriorSkin
## Interior shell meshes (art thread): deck plating, corridor grating, thin
## wall panels with a kick plate and a team trim line, armour blocks and
## door frames. Vertex colour = grey shading (multiplied with the material),
## cached per size, flat normals. Sizes in interior units (tile = 3).

static var _cache: Dictionary = {}


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, shade: float) -> void:
	var col := Color(shade, shade, shade)
	for p in [a, b, c, a, c, d]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)


## Box with flat shading per face (top shade, side shade), centred at c.
static func _cube(st: SurfaceTool, c: Vector3, s: Vector3, top: float, side: float, bottom := 0.2) -> void:
	var h := s / 2.0
	var x0 := c.x - h.x; var x1 := c.x + h.x
	var y0 := c.y - h.y; var y1 := c.y + h.y
	var z0 := c.z - h.z; var z1 := c.z + h.z
	_quad(st, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.UP, top)
	_quad(st, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3.DOWN, bottom)
	_quad(st, Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3.BACK, side)
	_quad(st, Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3.FORWARD, side)
	_quad(st, Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3.RIGHT, side * 0.9)
	_quad(st, Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3.LEFT, side * 0.9)


static func _done(key: String, st: SurfaceTool) -> Mesh:
	st.index()
	var m := st.commit()
	_cache[key] = m
	return m


## Room deck: 2x2 steel plates with dark seams and corner rivets, a slightly
## raised edge strip. Top at y = 0.
static func floor_plates(tile: float, variant := 0) -> Mesh:
	var key := "floor:%.1f:%d" % [tile, variant % 3]
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cube(st, Vector3(0, -0.12, 0), Vector3(tile, 0.2, tile), 0.25, 0.3)      # seam bed
	var n := 2
	var g := 0.05
	var p := tile / n
	for i in n:
		for j in n:
			var cx := -tile / 2.0 + p * (i + 0.5)
			var cz := -tile / 2.0 + p * (j + 0.5)
			var sh: float = [0.78, 0.72, 0.84, 0.75][(i * 2 + j + variant) % 4]
			_cube(st, Vector3(cx, -0.025, cz), Vector3(p - g, 0.05, p - g), sh, 0.5)
			for rx in [-1, 1]:
				for rz in [-1, 1]:
					_cube(st, Vector3(cx + rx * (p / 2 - 0.12), 0.008, cz + rz * (p / 2 - 0.12)), Vector3(0.05, 0.015, 0.05), 0.95, 0.6)
	return _done(key, st)


## Corridor deck: a dark frame with grating bars across, a guide strip down
## the middle is drawn by the caller.
static func floor_grate(tile: float) -> Mesh:
	var key := "grate:%.1f" % tile
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cube(st, Vector3(0, -0.14, 0), Vector3(tile, 0.16, tile), 0.12, 0.2)     # dark pit
	for e in [-1, 1]:
		_cube(st, Vector3(e * (tile / 2 - 0.1), -0.03, 0), Vector3(0.2, 0.06, tile), 0.7, 0.5)
		_cube(st, Vector3(0, -0.03, e * (tile / 2 - 0.1)), Vector3(tile, 0.06, 0.2), 0.7, 0.5)
	var bars := 12
	for k in bars:
		var z := -tile / 2 + 0.2 + (tile - 0.4) * (k + 0.5) / bars
		_cube(st, Vector3(0, -0.04, z), Vector3(tile - 0.4, 0.05, 0.09), 0.6, 0.45)
	return _done(key, st)


## A thin wall panel along X (length x, height h), centred on its base;
## kick plate low, plain panel, a thin trim line at the top (drawn by the
## caller in team colour). Turn it for walls along Z.
static func wall(length: float, h: float, thick := 0.12) -> Mesh:
	var key := "wall:%.2f:%.2f:%.2f" % [length, h, thick]
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cube(st, Vector3(0, 0.15, 0), Vector3(length, 0.3, thick + 0.04), 0.45, 0.35)   # kick plate
	_cube(st, Vector3(0, (h + 0.3) / 2.0, 0), Vector3(length, h - 0.3, thick), 0.7, 0.62)
	# vertical ribs every ~1.5 units
	var ribs := maxi(1, int(round(length / 1.5)))
	for k in ribs + 1:
		var x := -length / 2.0 + length * k / ribs
		_cube(st, Vector3(clampf(x, -length / 2 + 0.05, length / 2 - 0.05), h / 2.0, 0), Vector3(0.08, h, thick + 0.06), 0.55, 0.5)
	return _done(key, st)


## Doorway frame (opening wide, h tall) along X: two posts and a lintel.
static func door_frame(opening: float, h: float, thick := 0.2) -> Mesh:
	var key := "frame:%.2f:%.2f" % [opening, h]
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in [-1, 1]:
		_cube(st, Vector3(s * (opening / 2.0 + 0.07), h / 2.0, 0), Vector3(0.14, h, thick), 0.5, 0.42)
	_cube(st, Vector3(0, h - 0.06, 0), Vector3(opening + 0.28, 0.12, thick), 0.5, 0.42)
	return _done(key, st)


## Door leaf: two sliding halves with a seam and a window slit (closed door).
static func door_leaf(opening: float, h: float) -> Mesh:
	var key := "leaf:%.2f:%.2f" % [opening, h]
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in [-1, 1]:
		_cube(st, Vector3(s * opening / 4.0, 0, 0), Vector3(opening / 2.0 - 0.03, h, 0.1), 0.8, 0.7)
		_cube(st, Vector3(s * opening / 4.0, h * 0.22, 0), Vector3(opening / 2.0 - 0.25, 0.1, 0.12), 0.15, 0.15)
	return _done(key, st)

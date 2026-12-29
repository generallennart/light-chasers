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


## One floor for the whole ship (v0.25): one even plate a tile, a fine seam around
## it, nothing that reads as a pattern from the crew's camera.
static func floor_calm(tile: float) -> Mesh:
	var key := "calm:%.1f" % tile
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cube(st, Vector3(0, -0.12, 0), Vector3(tile, 0.2, tile), 0.5, 0.3)
	_cube(st, Vector3(0, -0.025, 0), Vector3(tile - 0.03, 0.05, tile - 0.03), 0.8, 0.55)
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


# --- Hull breach -------------------------------------------------------------------------

## Jagged hole radius at angle index k of n (same numbers for every piece
## of one breach, so floor, shaft and shards line up).
static func _breach_r(k: int, n: int, r: float, seed: int) -> float:
	# Low-frequency torn outline, small jitter, and three cracks that run out.
	var a := TAU * (k % n) / n
	var sd := float(seed % 97)
	var w := 0.82 + 0.13 * sin(2.0 * a + sd) + 0.09 * sin(3.0 * a + sd * 1.7) + 0.05 * sin(7.0 * a + sd * 0.3)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + (k % n) * 104729
	w += rng.randf_range(-0.05, 0.05)
	for c in 3:
		var ck := (seed * 13 + c * n / 3 + c * 5) % n
		var dk := mini(absi(k % n - ck), n - absi(k % n - ck))
		if dk == 0:
			w += 0.38
		elif dk == 1:
			w += 0.12
	return r * w


## A deck tile with a torn hole: steel plating scorched dark toward the
## hole, the plate edge (0.35 m deep shaft walls fading to black) and
## shards of floor bent down into the hole. hole = centre in tile space
## (x, z), top at y = 0, so it replaces floor_plates for that tile.
static func floor_holed(tile: float, hole: Vector2, r: float, seed: int) -> Mesh:
	var key := "holed:%.1f:%.2f:%.2f:%.2f:%d" % [tile, hole.x, hole.y, r, seed]
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 72
	var h := tile / 2.0
	var depth := 0.38
	var inner: Array[Vector3] = []
	var outer: Array[Vector3] = []
	for k in n:
		var a := TAU * k / n
		var d := Vector2(cos(a), sin(a))
		# ray from the hole centre to the tile's edge square
		var tx := ((h if d.x > 0 else -h) - hole.x) / d.x if absf(d.x) > 1e-4 else INF
		var tz := ((h if d.y > 0 else -h) - hole.y) / d.y if absf(d.y) > 1e-4 else INF
		var o := hole + d * minf(tx, tz)
		var ri := _breach_r(k, n, r, seed)
		var i := hole + d * ri
		inner.append(Vector3(i.x, 0.0, i.y))
		outer.append(Vector3(o.x, 0.0, o.y))
	for k in n:
		var k2 := (k + 1) % n
		# plating: scorched toward the hole (vertex shade), mid ring for the gradient
		var m1 := inner[k].lerp(outer[k], 0.35)
		var m2 := inner[k2].lerp(outer[k2], 0.35)
		_tri_c(st, inner[k], m1, m2, Vector3.UP, [0.16, 0.5, 0.5])
		_tri_c(st, inner[k], m2, inner[k2], Vector3.UP, [0.16, 0.5, 0.16])
		_tri_c(st, m1, outer[k], outer[k2], Vector3.UP, [0.5, 0.78, 0.78])
		_tri_c(st, m1, outer[k2], m2, Vector3.UP, [0.5, 0.78, 0.5])
		# torn edge: shaft wall down into the dark
		var b1 := inner[k] + Vector3(0, -depth, 0)
		var b2 := inner[k2] + Vector3(0, -depth, 0)
		var wn := -(Vector3(inner[k].x + inner[k2].x, 0, inner[k].z + inner[k2].z) / 2.0 - Vector3(hole.x, 0, hole.y)).normalized()
		_tri_c(st, inner[k], inner[k2], b2, wn, [0.42, 0.42, 0.0])
		_tri_c(st, inner[k], b2, b1, wn, [0.42, 0.0, 0.0])
	# shards of deck plate bent down into the hole
	for k in range(seed % 4, n, 9):
		var k2 := (k + 4) % n
		var c := Vector3(hole.x, 0, hole.y)
		var tip := inner[(k + 2) % n].lerp(c, 0.45) + Vector3(0, -0.28, 0)
		var a := inner[k] + Vector3(0, -0.01, 0)
		var b := inner[k2] + Vector3(0, -0.01, 0)
		var nn := (b - a).cross(tip - a).normalized()
		if nn.y < 0:
			nn = -nn
		_tri_c(st, a, tip, b, nn, [0.55, 0.2, 0.55])
		_tri_c(st, a, b, tip, -nn, [0.1, 0.1, 0.05])
	return _done(key, st)


static func _tri_c(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, shades: Array) -> void:
	# winding: make the triangle face n
	var pts := [a, b, c]
	var sh := shades.duplicate()
	if (b - a).cross(c - a).dot(n) > 0.0:
		pts = [a, c, b]
		sh = [shades[0], shades[2], shades[1]]
	for i in 3:
		var s: float = sh[i]
		st.set_color(Color(s, s, s))
		st.set_normal(n)
		st.add_vertex(pts[i])


## What you see through a hull breach: black space with a few stars, a
## disc under the hole (y = -depth). Unshaded, its own material.
static func breach_void(r: float, seed: int) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 24
	var rr := r * 1.5
	for k in n:
		var a1 := TAU * k / n
		var a2 := TAU * (k + 1) / n
		_tri_c(st, Vector3.ZERO, Vector3(cos(a1), 0, sin(a1)) * rr, Vector3(cos(a2), 0, sin(a2)) * rr, Vector3.UP, [0.0, 0.0, 0.0])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for i in 14:
		var p := Vector3(rng.randf_range(-1, 1), 0.002, rng.randf_range(-1, 1)) * r * 0.9
		var s := rng.randf_range(0.012, 0.03)
		var b := rng.randf_range(0.5, 1.0)
		_tri_c(st, p + Vector3(-s, 0, s), p + Vector3(s, 0, s), p + Vector3(0, 0, -s), Vector3.UP, [b, b, b])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.85, 0.9, 1.0)
	mi.material_override = m
	return mi

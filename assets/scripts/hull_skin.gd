class_name HullSkin
## Hull and armour cells as one continuous plated skin (Cosmoteer look):
## a cell draws only the faces that look out of the ship, edge to edge with
## its neighbours, so a ship reads as one hull, not a pile of cubes. Faces
## that touch a neighbour get a dark inner wall, so a blown-off neighbour
## leaves a dark hole, not a see-through gap.
##
## Plain hull: flat panels with recessed seams. Armour: thick raised plates
## with dark gaps between them (G: armoured parts must look different).
## Unit cell (-0.5..0.5); meshes are cached per (type, neighbour mask, variant).
##   mask bit k set = a neighbour in DIRS[k].

const DIRS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const PANEL := 1.0
const SEAM := 0.5
const DARK := 0.22
const METAL_PANEL := 0.6
const HOLE := 0.3   # dark metal: shows where a small neighbour (gun base) leaves the face open

static var _cache: Dictionary = {}


## Neighbour mask of module i on a ship (any part, ghosts included).
static func mask_of(ship: Node, i: int) -> int:
	var c: Vector3i = ship.cells[i]
	var m := 0
	for k in DIRS.size():
		if ship.cell_owner.has(c + DIRS[k]):
			m |= 1 << k
	return m


## [painted mesh, metal mesh] for a hull or armour cell.
static func meshes(type: String, mask: int, variant: int) -> Array:
	var key := "%s:%d:%d" % [type, mask, variant]
	if _cache.has(key):
		return _cache[key]
	var paint := SurfaceTool.new()
	var metal := SurfaceTool.new()
	paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in DIRS.size():
		var n := Vector3(DIRS[k])
		var u := Vector3(DIRS[(k + 2) % 6]).abs()
		var v := n.cross(u)
		if mask & (1 << k):
			_quad(metal, n * 0.5, u * 0.5, v * 0.5, n, HOLE)
			continue
		# Which sides of this face meet another outward face (a ship edge):
		# there the face stops short so the two meet cleanly.
		var open := {}
		for side in [u, -u, v, -v]:
			var kk := DIRS.find(Vector3i(side))
			open[side] = not (mask & (1 << kk))
		if type == "armor":
			_armor_face(paint, metal, n, u, v, open, variant + k)
		else:
			_hull_face(paint, metal, n, u, v, variant + k)
	var out := [paint.commit(), metal.commit()]
	_cache[key] = out
	return out


static func _hull_face(paint: SurfaceTool, metal: SurfaceTool, n: Vector3, u: Vector3, v: Vector3, variant: int) -> void:
	var b := 0.06     # seam width
	var d := 0.025    # seam depth
	var s := 0.5 - b
	var c := n * 0.5
	# Seam ring (flush), recess walls, panel.
	_ring(metal, c, u, v, n, 0.5, s, SEAM)
	var cin := c - n * d
	for side in [[u, v], [-u, -v], [v, -u], [-v, u]]:
		var a: Vector3 = side[0]
		var t: Vector3 = side[1]
		_quad_pts(metal, c + a * s - t * s, c + a * s + t * s, cin + a * s + t * s, cin + a * s - t * s, -a, DARK)
	# Mostly bare metal plates; team paint on some top panels and as a band
	# along the sides (Cosmoteer look: metal ship, bold team accents), so the
	# gunmetal frame still reads at range.
	var g := 0.02
	if n.y > 0.5:
		_hull_top(paint, metal, cin, n, u, v, s, variant)
	elif n.y < -0.5:
		_rect(metal, cin, u, v, n, -s, s, -s, s, METAL_PANEL * 0.85)
	else:
		# Side face: metal above and below a team band (v is vertical here or u).
		var up := v if absf(v.y) > 0.5 else u
		var across := u if up == v else v
		var sgn := signf(up.y)
		for band in [[-s, -0.14, metal, METAL_PANEL * 0.9], [-0.14, 0.14, paint, PANEL], [0.14, s, metal, METAL_PANEL]]:
			var y0: float = band[0] * sgn
			var y1: float = band[1] * sgn
			var st2: SurfaceTool = band[2]
			if up == v:
				_rect(st2, cin, across, up, n, -s, s, minf(y0, y1), maxf(y0, y1), band[3])
			else:
				_rect(st2, cin, up, across, n, minf(y0, y1), maxf(y0, y1), -s, s, band[3])


## Top of a hull cell: four plates (1.5 m) with seams. Team paint on a
## pattern of them (stripes, diagonals, L-shapes, full), so a hull reads as
## painted at range but never as one flat colour up close; some bare plates
## carry a vent grille or a hatch ring.
const TOP_PATTERNS := [[1, 1, 0, 0], [1, 0, 0, 1], [1, 1, 1, 0], [0, 1, 1, 1], [1, 1, 1, 1], [1, 0, 1, 1], [1, 1, 0, 1]]

static func _hull_top(paint: SurfaceTool, metal: SurfaceTool, c: Vector3, n: Vector3, u: Vector3, v: Vector3, s: float, variant: int) -> void:
	var g := 0.018
	_rect(metal, c - n * 0.004, u, v, n, -s, s, -s, s, DARK)   # seam floor under the plates
	var pat: Array = TOP_PATTERNS[posmod(variant * 5 + 3, TOP_PATTERNS.size())]
	var q := [[-s, -g, -s, -g], [g, s, -s, -g], [-s, -g, g, s], [g, s, g, s]]
	var greeble := -1
	for k in 4:
		var r: Array = q[k]
		var painted: bool = pat[k] == 1
		var sh := (PANEL if painted else METAL_PANEL) * (0.9 + 0.1 * float((variant + k * 3) % 3) / 2.0)
		_rect(paint if painted else metal, c, u, v, n, r[0], r[1], r[2], r[3], sh)
		if not painted and greeble < 0:
			greeble = k
	if greeble < 0 or variant % 3 == 2:
		return
	var r: Array = q[greeble]
	var cu := (float(r[0]) + float(r[1])) * 0.5
	var cv := (float(r[2]) + float(r[3])) * 0.5
	var lift := n * 0.006
	if variant % 3 == 0:
		# vent grille: dark slot with five slats
		_rect(metal, c + lift, u, v, n, cu - 0.14, cu + 0.14, cv - 0.12, cv + 0.12, DARK)
		for j in 5:
			var y := cv - 0.1 + 0.05 * j
			_rect(metal, c + lift * 2.0, u, v, n, cu - 0.13, cu + 0.13, y - 0.008, y + 0.008, SEAM * 1.2)
	else:
		# maintenance hatch: ring with a dark seam and a handle
		_ring(metal, c + lift + u * cu + v * cv, u, v, n, 0.15, 0.125, DARK)
		_ring(metal, c + lift * 2.0 + u * cu + v * cv, u, v, n, 0.12, 0.0, METAL_PANEL * 1.1)
		_rect(metal, c + lift * 3.0, u, v, n, cu - 0.05, cu + 0.05, cv - 0.012, cv + 0.012, DARK)


static func _armor_face(paint: SurfaceTool, metal: SurfaceTool, n: Vector3, u: Vector3, v: Vector3, open: Dictionary, variant: int) -> void:
	var base := 0.42  # gap floor depth plane
	var top := 0.5
	var c0 := n * base
	var c1 := n * top
	# Gap floor: reaches the cell edge where a neighbour face continues,
	# stops at the plate line where the ship's edge turns.
	var eu1: float = 0.42 if open[u] else 0.5
	var eu0: float = -0.42 if open[-u] else -0.5
	var ev1: float = 0.42 if open[v] else 0.5
	var ev0: float = -0.42 if open[-v] else -0.5
	_rect(metal, c0, u, v, n, eu0, eu1, ev0, ev1, DARK)
	# One or two raised plates with chamfered walls.
	var plates := [[-0.42, 0.42]] if variant % 2 else [[-0.42, -0.02], [0.02, 0.42]]
	for p in plates:
		var a0: float = p[0]
		var a1: float = p[1]
		var ch := 0.05
		var t0 := [a0 + ch, a1 - ch, -0.42 + ch, 0.42 - ch]   # top rect (u0,u1,v0,v1)
		var b0 := [a0, a1, -0.42, 0.42]                       # bottom rect
		if n.y > 0.5:
			_rect(paint, c1, u, v, n, t0[0], t0[1], t0[2], t0[3], 0.8)
		else:   # sides and belly: heavy dark plate, no paint
			_rect(metal, c1, u, v, n, t0[0], t0[1], t0[2], t0[3], 0.5)
		# walls (chamfers)
		var T := func(x: float, y: float) -> Vector3: return c1 + u * x + v * y
		var B := func(x: float, y: float) -> Vector3: return c0 + u * x + v * y
		_quad_pts(metal, B.call(b0[1], b0[2]), B.call(b0[1], b0[3]), T.call(t0[1], t0[3]), T.call(t0[1], t0[2]), (u + n).normalized(), SEAM)
		_quad_pts(metal, B.call(b0[0], b0[3]), B.call(b0[0], b0[2]), T.call(t0[0], t0[2]), T.call(t0[0], t0[3]), (-u + n).normalized(), SEAM * 0.8)
		_quad_pts(metal, B.call(b0[1], b0[3]), B.call(b0[0], b0[3]), T.call(t0[0], t0[3]), T.call(t0[1], t0[3]), (v + n).normalized(), SEAM * 0.9)
		_quad_pts(metal, B.call(b0[0], b0[2]), B.call(b0[1], b0[2]), T.call(t0[1], t0[2]), T.call(t0[0], t0[2]), (-v + n).normalized(), SEAM * 0.7)
		# Four bolts at the plate corners (tiny raised squares).
		for bx in [t0[0] + 0.05, t0[1] - 0.05]:
			for by in [t0[2] + 0.05, t0[3] - 0.05]:
				_rect(metal, c1 + n * 0.004, u, v, n, bx - 0.018, bx + 0.018, by - 0.018, by + 0.018, 0.7)


## The hull shell under a machine (Cosmoteer: every part sits in the ship's
## hull): metal plating on the outward sides up to `top` and on the belly,
## so a ship reads as one hull with machinery in it, not loose blocks.
## Returns [painted (team band), metal].
static func skirt(mask: int, variant: int, top := 0.14) -> Array:
	var key := "skirt:%d:%d:%.2f" % [mask, variant, top]
	if _cache.has(key):
		return _cache[key]
	var paint := SurfaceTool.new()
	var metal := SurfaceTool.new()
	paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b := 0.05
	for k in [0, 1, 4, 5]:
		if mask & (1 << k):
			continue
		var n := Vector3(DIRS[k])
		var across := Vector3(DIRS[(k + 2) % 6]).abs()
		if absf(across.y) > 0.5:
			across = n.cross(Vector3.UP).abs()
		var c := n * 0.5
		# plate (slightly recessed) with a seam lip on top; the upper part is
		# the same team band hull sides carry, so the band runs round the ship
		var band := -0.14
		_rect(metal, c - n * 0.015, across, Vector3.UP, n, -0.5 + b, 0.5 - b, -0.5 + b, minf(band, top - b), METAL_PANEL * (0.9 if (variant + k) % 2 else 0.8))
		if top - b > band:
			_rect(paint, c - n * 0.015, across, Vector3.UP, n, -0.5 + b, 0.5 - b, band, top - b, PANEL)
		_rect(metal, c, across, Vector3.UP, n, -0.5, 0.5, top - b, top, SEAM)
		_rect(metal, c, across, Vector3.UP, n, -0.5, -0.5 + b, -0.5, top - b, SEAM)
		_rect(metal, c, across, Vector3.UP, n, 0.5 - b, 0.5, -0.5, top - b, SEAM)
		_rect(metal, c, across, Vector3.UP, n, -0.5 + b, 0.5 - b, -0.5, -0.5 + b, SEAM)
		# top edge cap, so the plate has thickness
		_rect(metal, Vector3(0, top, 0) + n * 0.47, across, n, Vector3.UP, -0.5, 0.5, -0.03, 0.03, DARK)
	if not (mask & (1 << 3)):
		_rect(metal, Vector3(0, -0.5, 0), Vector3.RIGHT, Vector3.BACK, Vector3.DOWN, -0.5, 0.5, -0.5, 0.5, METAL_PANEL * 0.75)
	var out := [paint.commit(), metal.commit()]
	_cache[key] = out
	return out


# --- geometry helpers (flat normals, colour = grey shading mask) ----------------

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, shade: float) -> void:
	var col := Color(shade, shade, shade)
	# Godot front faces are clockwise seen from the front.
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	for p in [a, b, c]:
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(p)


static func _quad_pts(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, shade: float) -> void:
	_tri(st, a, b, c, n, shade)
	_tri(st, a, c, d, n, shade)


static func _quad(st: SurfaceTool, c: Vector3, hu: Vector3, hv: Vector3, n: Vector3, shade: float) -> void:
	_quad_pts(st, c - hu - hv, c + hu - hv, c + hu + hv, c - hu + hv, n, shade)


static func _rect(st: SurfaceTool, c: Vector3, u: Vector3, v: Vector3, n: Vector3, u0: float, u1: float, v0: float, v1: float, shade: float) -> void:
	_quad_pts(st, c + u * u0 + v * v0, c + u * u1 + v * v0, c + u * u1 + v * v1, c + u * u0 + v * v1, n, shade)


## Flat frame between an outer square (half size ro) and inner (ri).
static func _ring(st: SurfaceTool, c: Vector3, u: Vector3, v: Vector3, n: Vector3, ro: float, ri: float, shade: float) -> void:
	_rect(st, c, u, v, n, -ro, ro, ri, ro, shade)
	_rect(st, c, u, v, n, -ro, ro, -ro, -ri, shade)
	_rect(st, c, u, v, n, -ro, -ri, -ri, ri, shade)
	_rect(st, c, u, v, n, ri, ro, -ri, ri, shade)

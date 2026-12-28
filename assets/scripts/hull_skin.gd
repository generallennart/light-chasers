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

## Outer edges are sloped (vision 24 Dec): a cell's edge between two sides that
## both look out of the ship is cut at 45 degrees, this wide (cells). At most a
## sixth: the ship must still read as the grid its builder drew.
const BEVEL := 0.15
## On since G's yes of 28 Dec 2026; --square-hulls shows the old look, to compare.
## The neutral grey metal and the paler star light on ships hang on it too.
static var sloped := not "--square-hulls" in OS.get_cmdline_user_args()
## The twelve edges of a cell as pairs of DIRS. Mask bit 6 + k set: a cell
## touches edge k from across the corner, so it stays square: a slope on both
## would leave a slit of space where a shot still hits.
const EDGES := [[0, 2], [0, 3], [0, 4], [0, 5], [1, 2], [1, 3], [1, 4], [1, 5], [2, 4], [2, 5], [3, 4], [3, 5]]

## Mask bits from here on: a machine stands on side k. Most are lower than the
## plating, so its edge there is sloped too and the wall below it is plated: a
## frame round the machine, not a black step.
const LOW := 1 << 18

## No edge sloped: for a block inside a room or a cut-open view.
const SQUARE := 0xFFF << 6

static var _cache: Dictionary = {}
static var _lo := -Vector3.INF     # the face being drawn ends here: a sloped edge follows
static var _hi := Vector3.INF


## Neighbour mask of module i on a ship (any part, ghosts included).
static func mask_of(ship: Node, i: int) -> int:
	return mask_at(ship.cells[i], ship.cell_owner, func(o: int) -> String: return ship.types[o])


## The same for any grid (the builder's too): `owner` = cell -> whose it is,
## `type_of` = that owner's part type.
static func mask_at(c: Vector3i, owner: Dictionary, type_of: Callable) -> int:
	var m := 0
	for k in DIRS.size():
		if owner.has(c + DIRS[k]):
			m |= 1 << k
	if not sloped:
		return m
	for k in EDGES.size():
		var a: int = EDGES[k][0]
		var b: int = EDGES[k][1]
		if not (m & (1 << a) or m & (1 << b)) and owner.has(c + DIRS[a] + DIRS[b]):
			m |= 1 << (6 + k)
	for k in [0, 1, 4, 5]:
		if m & (1 << k) and not type_of.call(owner[c + DIRS[k]]) in ["hull", "armor"]:
			m |= LOW << k
	return m


## Is the edge between sides a and b sloped?
static func _sloped(mask: int, a: int, b: int) -> bool:
	if not sloped:
		return false
	if (a == 2 and mask & (LOW << b)) or (b == 2 and mask & (LOW << a)):
		return not (mask & (1 << 2))
	if mask & (1 << a) or mask & (1 << b):
		return false
	return not (mask & (1 << (6 + EDGES.find([mini(a, b), maxi(a, b)]))))


## Hold everything drawn on side k inside its sloped edges.
static func _trim(mask: int, k: int) -> void:
	_lo = -Vector3.INF
	_hi = Vector3.INF
	for j in DIRS.size():
		if j / 2 != k / 2 and _sloped(mask, k, j):
			var ax := j / 2
			if j % 2 == 0:
				_hi[ax] = 0.5 - BEVEL
			else:
				_lo[ax] = -0.5 + BEVEL


## The slopes themselves, and the small triangles where three meet. `top`: how
## high the plating goes (a machine's skirt ends below its roof).
static func _slopes(mask: int, st_of: Callable, top := 0.5) -> void:
	_lo = -Vector3.INF
	_hi = Vector3.INF
	var q := 0.5 - BEVEL
	for e in EDGES:
		if (top < 0.5 and e.has(2)) or not _sloped(mask, e[0], e[1]):
			continue
		var a := Vector3(DIRS[e[0]])
		var b := Vector3(DIRS[e[1]])
		var t := a.cross(b).abs()
		var ax := t.max_axis_index()
		# It stops where another slope begins, else it runs to the neighbour's.
		var up: int = ax * 2
		var hi := q if _sloped(mask, e[0], up) or _sloped(mask, e[1], up) else 0.5
		var lo := -q if _sloped(mask, e[0], up + 1) or _sloped(mask, e[1], up + 1) else -0.5
		if ax == 1:
			hi = minf(hi, top) if top == 0.5 else top
		var how: Array = st_of.call(a, b)
		var p := a * 0.5 + b * q
		var r := a * q + b * 0.5
		_quad_pts(how[0], p + t * lo, p + t * hi, r + t * hi, r + t * lo, (a + b).normalized(), how[1])
		# A corner: three slopes (or two and a square edge) leave a triangle.
		for s in [[hi, up, 1.0], [lo, up + 1, -1.0]]:
			if absf(s[0]) != q:
				continue
			var c: Vector3 = t * float(s[2])
			var ac := _sloped(mask, e[0], s[1])
			var bc := _sloped(mask, e[1], s[1])
			if ac and bc:
				if e[0] / 2 + e[1] / 2 == 1:   # once per corner
					_tri(how[0], a * 0.5 + (b + c) * q, b * 0.5 + (a + c) * q, c * 0.5 + (a + b) * q, (a + b + c).normalized(), how[1] * 1.05)
			else:   # one edge there is square: the two slopes meet in a line
				var o := a * 0.5 + b * q if bc else a * q + b * 0.5
				_tri(how[0], p + c * q, r + c * q, o + c * 0.5, (a + b).normalized(), how[1])


## Ship-coherent paint (v1 look pass): instead of every cell carrying its own
## random pattern (a ship read as a mat of blue tiles), the ship decides where
## team colour goes: full paint along the outer rim and the spine, a stripe
## every few rows, bare weathered metal with vents and hatches elsewhere.
## Encoded into the skin variant: level * 1000 + per-cell hash.
static func paint_variant(ship: Node, i: int) -> int:
	return paint_at(ship.cells[i], mask_of(ship, i), width_of(ship.cells))


## Leftmost and rightmost column.
static func width_of(cells: Array) -> Vector2i:
	var lo := 1 << 30
	var hi := -(1 << 30)
	for cc: Vector3i in cells:
		lo = mini(lo, cc.x)
		hi = maxi(hi, cc.x)
	return Vector2i(lo, hi)


static func paint_at(c: Vector3i, mask: int, width: Vector2i) -> int:
	var h := absi(c.x * 7 + c.y * 13 + c.z * 3) % 25 * 4 + posmod(c.x, 2) * 2 + posmod(c.z, 2)
	var mid2 := width.x + width.y          # twice the centre column (exact for odd and even widths)
	var level := 0
	var rim := not (mask & 1 and mask & 2 and mask & 16 and mask & 32)
	if rim or absi(2 * c.x - mid2) <= 1:
		level = 2
	elif posmod(c.z, 4) == 0:
		level = 1
	return level * 1000 + h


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
			if mask & (LOW << k) and not (mask & (1 << 2)):
				_lo = -Vector3.INF
				_hi = Vector3.INF
				var side := n.cross(Vector3.UP)
				_rect(metal, n * 0.5, side, Vector3.UP, n, -0.5, 0.5, -0.1, 0.5 - BEVEL, METAL_PANEL * 0.75)
				_rect(metal, n * 0.5, side, Vector3.UP, n, -0.5, 0.5, -0.5, -0.1, HOLE)
			else:
				_quad(metal, n * 0.5, u * 0.5, v * 0.5, n, HOLE)
			continue
		# Which sides of this face meet another outward face (a ship edge):
		# there the face stops short so the two meet cleanly.
		var open := {}
		for side in [u, -u, v, -v]:
			var kk := DIRS.find(Vector3i(side))
			open[side] = not (mask & (1 << kk))
		_trim(mask, k)
		if type == "armor":
			_armor_face(paint, metal, n, u, v, open, variant + k)
		else:
			_hull_face(paint, metal, n, u, v, variant + k)
	# Painted plates carry their paint over the edge; bare ones show worn metal.
	var level := variant / 1000
	_slopes(mask, func(a: Vector3, b: Vector3) -> Array:
		if type == "armor":
			return [metal, 0.62 if a.y + b.y > 0.5 else 0.5]
		if a.y + b.y > 0.5 and level == 2:
			return [paint, PANEL * 0.95]
		return [metal, METAL_PANEL * (1.2 if a.y + b.y > -0.5 else 0.8)])
	paint.index()      # shared corners: a third fewer to turn and light
	metal.index()
	var out := [paint.commit(), metal.commit()]
	_cache[key] = out
	return out


static func _hull_face(paint: SurfaceTool, metal: SurfaceTool, n: Vector3, u: Vector3, v: Vector3, variant: int) -> void:
	var b := 0.06     # seam width
	var d := 0.025    # seam depth
	var s := 0.5 - b
	var c := n * 0.5
	if n.y > 0.5:
		# Top: big plates run across cells (no per-cell seam ring).
		_hull_top(paint, metal, c - n * 0.004, n, u, v, 0.5, variant)
		return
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
	# Big plates (v1 look pass): every 2x2 cells form one plate, seams only on
	# its outer edges, so the hull reads as continuous plating, not tiles.
	# u runs along z, v along x for the top face. Paint level from the ship.
	var g := 0.035
	var level := variant / 1000
	var h := variant % 1000
	var pz := h % 2           # cell parity along z (u)
	var px := (h / 2) % 2     # along x (v)
	var hash := h / 4
	var dep := 0.035
	_rect(metal, c - n * dep, u, v, n, -s, s, -s, s, DARK)   # seam floor
	var u0 := -s + (g if pz == 0 else 0.0)
	var u1 := s - (g if pz == 1 else 0.0)
	var v0 := -s + (g if px == 0 else 0.0)
	var v1 := s - (g if px == 1 else 0.0)
	# Chamfered plate edges on the big plate's outer sides: they catch the
	# light (top-lit edge bright, far edge dark), so plating has relief.
	var P := func(a: float, b: float, down: float) -> Vector3: return c + u * a + v * b - n * down
	var ch := 0.022
	var edge_mat := paint if level == 2 else metal
	var esh := (PANEL if level == 2 else METAL_PANEL)
	if pz == 0:
		_quad_pts(edge_mat, P.call(u0 - ch, v1, dep), P.call(u0 - ch, v0, dep), P.call(u0, v0, 0.0), P.call(u0, v1, 0.0), (-u + n).normalized(), esh * 0.62)
	else:
		_quad_pts(edge_mat, P.call(u1 + ch, v0, dep), P.call(u1 + ch, v1, dep), P.call(u1, v1, 0.0), P.call(u1, v0, 0.0), (u + n).normalized(), esh * 0.8)
	if px == 0:
		_quad_pts(edge_mat, P.call(u0, v0 - ch, dep), P.call(u1, v0 - ch, dep), P.call(u1, v0, 0.0), P.call(u0, v0, 0.0), (-v + n).normalized(), esh * 0.7)
	else:
		_quad_pts(edge_mat, P.call(u1, v1 + ch, dep), P.call(u0, v1 + ch, dep), P.call(u0, v1, 0.0), P.call(u1, v1, 0.0), (v + n).normalized(), esh * 0.9)
	var shade := 0.92 + 0.08 * float(hash % 3) / 2.0
	if level == 2:
		_rect(paint, c, u, v, n, u0, u1, v0, v1, PANEL * shade)
	elif level == 1:
		# Half-painted: a band across the plate, bare metal beside it.
		var mid := 0.0
		_rect(paint, c, u, v, n, u0, mid - g * 0.5, v0, v1, PANEL * shade)
		_rect(metal, c, u, v, n, mid + g * 0.5, u1, v0, v1, METAL_PANEL * shade)
	else:
		_rect(metal, c, u, v, n, u0, u1, v0, v1, METAL_PANEL * shade)
	# Rivet rows along the plate's outer edges (tiny raised squares).
	var lift := n * 0.006
	var sh_r := (PANEL if level == 2 else METAL_PANEL) * 0.75
	var mat_r := paint if level == 2 else metal
	for k in 3:
		var t := -0.3 + 0.3 * k
		if pz == 0:
			_rect(mat_r, c + lift, u, v, n, u0 + 0.03, u0 + 0.06, t - 0.015, t + 0.015, sh_r)
		else:
			_rect(mat_r, c + lift, u, v, n, u1 - 0.06, u1 - 0.03, t - 0.015, t + 0.015, sh_r)
	if level != 0 or hash % 3 == 2:
		return
	# Bare plates carry a vent grille or a maintenance hatch at the plate join.
	var cu := s * 0.45 * (1.0 if pz == 0 else -1.0)
	var cv := s * 0.45 * (1.0 if px == 0 else -1.0)
	if hash % 3 == 0:
		_rect(metal, c + lift, u, v, n, cu - 0.14, cu + 0.14, cv - 0.12, cv + 0.12, DARK)
		for j in 5:
			var y := cv - 0.1 + 0.05 * j
			_rect(metal, c + lift * 2.0, u, v, n, cu - 0.13, cu + 0.13, y - 0.008, y + 0.008, SEAM * 1.2)
	else:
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
		_trim(mask, k)
		_hi.y = INF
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
		_trim(mask, 3)
		_rect(metal, Vector3(0, -0.5, 0), Vector3.RIGHT, Vector3.BACK, Vector3.DOWN, -0.5, 0.5, -0.5, 0.5, METAL_PANEL * 0.75)
	_slopes(mask, func(_a: Vector3, b: Vector3) -> Array: return [metal, METAL_PANEL * (0.8 if b.y < -0.5 else 1.1)], top)
	paint.index()      # shared corners: a third fewer to turn and light
	metal.index()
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
	a = a.clamp(_lo, _hi)
	b = b.clamp(_lo, _hi)
	c = c.clamp(_lo, _hi)
	if (b - a).cross(c - a).length_squared() < 1e-12:
		return   # lies wholly on a sloped edge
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

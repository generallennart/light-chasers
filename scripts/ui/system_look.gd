class_name SystemLook
## How a star system is drawn from above on the Galaxies screen and in its
## editor (plan specs/galaxy-designer-look-plan.md): soft clouds, each kind with
## its own grain (told apart in grey too), a star that glows, worlds lit by it, a
## starry ground. Nothing here moves or sizes a thing: where the map shows a
## cloud, the game has it.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Hud := preload("res://scripts/galaxy/galaxy_hud.gd")
const GROUND := Color(0.012, 0.018, 0.038)
const SPACE := Color(0.026, 0.036, 0.07)     # inside a system
const GATE := Color("8ccbff")
const REACH := 1.1          # a picture shows this many system radii each way

static var _grain: PackedFloat32Array   # GRAIN x GRAIN, 0 to 1, soft
static var _fine: PackedFloat32Array
static var _glow_tex: GradientTexture2D
static var _patches := {}
const GRAIN := 256


## Full inside the system, soft where the outermost circle cuts a cloud.
static func rim(q: Vector2) -> float:
	return 1.0 - smoothstep(0.985, 1.015, q.length())


static func colour(kind: String) -> Color:
	return Hud.CLOUD_MAP_COL.get(kind, Color(0.8, 0.8, 0.9))


static func word(kind: String, type := "") -> String:
	match kind:
		"belt": return "Rock"
		"burn": return "Burning ring"
	return PhenomenaArt.region_name(kind, type).capitalize()


static func _noise(freq: float, octaves: int, seed_v: int) -> PackedFloat32Array:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = freq
	n.fractal_octaves = octaves
	var im := n.get_seamless_image(GRAIN, GRAIN)
	im.convert(Image.FORMAT_L8)
	var out := PackedFloat32Array()
	for b in im.get_data():
		out.append(b / 255.0)
	return out


## What a kind of cloud looks like at one place: x light, y cover. Rock is
## separate stones, dust soft lumps, soot dark lumps with gaps, a nebula veils,
## an ion nebula streaks, a dark one nearly black.
static func _stuff(kind: String, x: int, y: int) -> Vector2:
	var g := _grain[(y % GRAIN) * GRAIN + x % GRAIN]
	var f := _fine[(y % GRAIN) * GRAIN + x % GRAIN]
	match kind:
		"belt", "burn": return Vector2(0.4 + 0.45 * smoothstep(0.5, 0.75, f), lerpf(0.3, 0.95, smoothstep(0.48, 0.56, f)))
		"dust": return Vector2(0.55 + 0.6 * g, 0.62 + 0.2 * f)
		"soot": return Vector2(0.35 + 0.8 * smoothstep(0.45, 0.8, g), lerpf(0.3, 0.95, smoothstep(0.35, 0.55, g)))
		"nebula_dark": return Vector2(0.28 + 0.2 * g, 0.9)
		"nebula_ion":
			var s := _grain[(y * 4 % GRAIN) * GRAIN + (x / 2) % GRAIN]
			return Vector2(0.45 + 0.9 * smoothstep(0.5, 0.75, s), 0.4 + 0.4 * smoothstep(0.4, 0.7, s))
	return Vector2(0.5 + 0.85 * smoothstep(0.35, 0.8, g), 0.36 + 0.46 * g)


static func _ready_noise() -> void:
	if _fine.is_empty():
		_grain = _noise(0.022, 4, 11)
		_fine = _noise(0.075, 2, 5)


## The clouds of a system as one picture (px wide, REACH radii each way), and per
## kind where it lies ({kind: Image}, small). Slow: for the worker.
static func clouds(sys: Dictionary, grid: int, px: int) -> Dictionary:
	_ready_noise()
	var mk: Array = Gen.region_mask(sys, grid)
	var kinds: Array = mk[1]
	var by := {}
	var soft: Array = []
	for k in kinds.size():
		var im := Image.create(grid, grid, false, Image.FORMAT_RGBA8)
		im.fill(Color(1, 1, 1, 0))
		by[str(kinds[k])] = im
	for i in mk[0].size():
		if mk[0][i] >= 0:
			by[str(kinds[mk[0][i]])].set_pixel(i % grid, i / grid, Color.WHITE)
	for k in kinds.size():
		var im: Image = by[str(kinds[k])].duplicate()
		im.resize(grid * 2 / 3, grid * 2 / 3, Image.INTERPOLATE_LANCZOS)   # round edges, not steps
		im.resize(px, px, Image.INTERPOLATE_CUBIC)
		soft.append(im.get_data())
	var out := PackedByteArray()
	out.resize(px * px * 4)
	for y in px:
		for x in px:
			var at := (y * px + x) * 4
			var a := 0.0
			var c := Color(0, 0, 0)
			for k in soft.size():
				var m: float = soft[k][at + 3] / 255.0
				if m < 0.08:
					continue
				var st := _stuff(str(kinds[k]), x, y)
				# A light edge: one sees where it begins, whatever is inside.
				var edge := smoothstep(0.2, 0.45, m) * (1.0 - smoothstep(0.55, 0.95, m))
				var body := smoothstep(0.25, 0.6, m)
				var b := maxf(body * st.y * 0.85, edge * 0.8)
				var col := colour(str(kinds[k])) * lerpf(st.x, 1.05, edge * 0.6)
				c = c.lerp(col, b / maxf(a + b, 0.001))
				a = maxf(a, b)
			if a > 0.0:
				a *= rim((Vector2(x, y) + Vector2(0.5, 0.5)) / px * 2.0 * REACH - Vector2(REACH, REACH))
			out[at] = int(clampf(c.r, 0.0, 1.0) * 255.0)
			out[at + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
			out[at + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
			out[at + 3] = int(clampf(a, 0.0, 1.0) * 255.0)
	return {"image": Image.create_from_data(px, px, false, Image.FORMAT_RGBA8, out), "by": by}


## A patch of one kind for the key.
static func patch(kind: String) -> ImageTexture:
	if not _patches.has(kind):
		_ready_noise()
		var im := Image.create(40, 28, false, Image.FORMAT_RGBA8)
		for y in 28:
			for x in 40:
				var st := _stuff(kind, x + 30, y + 60)
				var c := colour(kind) * st.x
				var on_edge := x < 2 or y < 2 or x > 37 or y > 25
				im.set_pixel(x, y, Color(colour(kind), 0.8) if on_edge else Color(c.r, c.g, c.b, st.y * 0.85))
		_patches[kind] = ImageTexture.create_from_image(im)
	return _patches[kind]


static func _glow() -> Texture2D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.22, 0.5, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.13), Color(1, 1, 1, 0)])
		_glow_tex = GradientTexture2D.new()
		_glow_tex.gradient = g
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.5)
		_glow_tex.fill_to = Vector2(1.0, 0.5)
		_glow_tex.width = 128
		_glow_tex.height = 128
	return _glow_tex


static func haze(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	ci.draw_texture_rect(_glow(), Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), false, col)


## The ground of a map: far stars and a breath of colour, always the same.
static func sky(ci: CanvasItem, size: Vector2) -> void:
	ci.draw_rect(Rect2(Vector2.ZERO, size), GROUND)
	var far := maxf(size.x, size.y)
	haze(ci, size * Vector2(0.18, 0.75), far * 0.55, Color(0.16, 0.2, 0.5, 0.22))
	haze(ci, size * Vector2(0.86, 0.2), far * 0.5, Color(0.35, 0.16, 0.38, 0.16))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 260:
		var p := Vector2(rng.randf(), rng.randf()) * size
		var b := rng.randf()
		ci.draw_rect(Rect2(p, Vector2.ONE * (2.0 if b > 0.93 else 1.0)), Color(0.8, 0.88, 1.0, 0.12 + 0.55 * b * b))


## The star in the middle: r its real size on the map in px, heat how far it burns.
static func star(ci: CanvasItem, c: Vector2, r: float, heat: float, col: Color, kind: String, least := 3.0) -> void:
	if kind == "none":
		return
	var d := maxf(r, least)
	if kind == "hole":
		haze(ci, c, d * 3.2, Color(1.0, 0.72, 0.4, 0.8))
		ci.draw_circle(c, d, Color.BLACK)
		ci.draw_arc(c, d, 0, TAU, 32, Color(1.0, 0.9, 0.75), maxf(1.5, d * 0.16), true)
		return
	haze(ci, c, maxf(d * 4.0, heat), Color(col, 0.7))
	if heat > d:   # where a hull burns
		ci.draw_circle(c, heat, Color(col, 0.13))
		ci.draw_arc(c, heat, 0, TAU, 48, Color(col, 0.4), 1.0, true)
	ci.draw_circle(c, d, col)
	ci.draw_circle(c, d * 0.62, col.lerp(Color.WHITE, 0.6))


## A world, bright on the side of the star.
static func world(ci: CanvasItem, at: Vector2, r: float, star_at: Vector2) -> void:
	ci.draw_circle(at, r + 1.0, Color(0, 0, 0, 0.7))
	ci.draw_circle(at, r, Color(0.36, 0.38, 0.46))
	ci.draw_circle(at + (star_at - at).normalized() * r * 0.32, r * 0.68, Color(0.86, 0.87, 0.92))


static func gate(ci: CanvasItem, at: Vector2, r: float) -> void:
	for k in [[r + 1.5, Color(0, 0, 0, 0.8)], [r, GATE]]:
		var q: float = k[0]
		ci.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -q), at + Vector2(q, 0), at + Vector2(0, q), at + Vector2(-q, 0)]), k[1])


static func exchange(ci: CanvasItem, at: Vector2, r: float) -> void:
	ci.draw_rect(Rect2(at - Vector2(r + 1.5, r + 1.5), Vector2(r + 1.5, r + 1.5) * 2.0), Color(0, 0, 0, 0.8))
	ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), Color.WHITE)


## A home base: a square in its team's colour with a light rim, as in the editor.
static func outpost(ci: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col.darkened(0.5))
	ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col, false, 2.0)


static func nest(ci: CanvasItem, at: Vector2, r: float) -> void:
	for k in [[r + 1.0, Color(0, 0, 0, 0.8), 0.66], [r, Color("ff7a4d"), 0.34]]:
		for q in 3:
			ci.draw_line(at, at + Vector2.from_angle(-PI * 0.5 + TAU * q / 3.0) * float(k[0]), k[1], r * float(k[2]))

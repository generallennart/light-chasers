class_name TeamSign
## One shape for each team, the same four wherever a team is marked (vision
## 24 Dec: G is colour-blind, and a letter in a dark box is how we draw a key):
## BLUE moon, RED star, YELLOW bell, GREY tower. Pale on an opaque dark square
## with a rim in the team's colour; never the bare shape (a star alone could be
## a sun on the map). One outline feeds the HUD and the 3D signs.

const NAMES := ["moon", "star", "bell", "tower"]
const OTHERS := {Sides.PIRATE: "skull", Sides.TRADER: "disc"}   # as on the map (vision, 28 Dec)
const PALE := Color(0.95, 0.96, 1.0)
const DARK := Color(0.03, 0.03, 0.045)
const LEAST := 9.0   # px: below this radius the tower's notches run together

static var _points := {}
static var _meshes := {}


## The outline within -1..1, y down. Empty for nobody.
static func points(team: int) -> PackedVector2Array:
	if (team < 0 or team > 3) and not OTHERS.has(team):
		return PackedVector2Array()
	if _points.has(team):
		return _points[team]
	var out := PackedVector2Array()
	match team:
		0:   # the outer arc, then the bite back to its start
			for k in 21:
				out.append(Vector2.from_angle(deg_to_rad(-52.0 - 256.0 * k / 20.0)) * 0.98)
			var bite := Vector2(0.42, 0.0)
			var a := (out[20] - bite).angle()
			var b := (out[0] - bite).angle()
			var r := bite.distance_to(out[0])
			for k in range(1, 14):
				out.append(bite + Vector2.from_angle(fposmod(a, TAU) + (fposmod(b, TAU) - fposmod(a, TAU)) * k / 14.0) * r)
		1:
			for k in 10:
				out.append(Vector2.from_angle(TAU * k / 10.0 - PI * 0.5) * (1.0 if k % 2 == 0 else 0.45) + Vector2(0, 0.06))
		2:   # a bell: round top, wide lip, the clapper under it
			out = PackedVector2Array([Vector2(-0.98, 0.62), Vector2(-0.72, 0.3), Vector2(-0.62, -0.2)])
			for k in 11:
				var a := deg_to_rad(190.0 + 16.0 * k)
				out.append(Vector2(0.6 * cos(a), -0.36 + 0.58 * sin(a)))
			out.append_array([Vector2(0.62, -0.2), Vector2(0.72, 0.3), Vector2(0.98, 0.62)])
			for k in 7:
				var a := deg_to_rad(5.0 + 170.0 * k / 6.0)
				out.append(Vector2(0.3 * cos(a), 0.64 + 0.32 * sin(a)))
		3:   # tall, with a narrow waist
			out = PackedVector2Array([Vector2(-0.8, 0.97), Vector2(-0.8, 0.68), Vector2(-0.34, 0.42), Vector2(-0.34, -0.12), Vector2(-0.78, -0.34), Vector2(-0.78, -0.97),
				Vector2(-0.4, -0.97), Vector2(-0.4, -0.66), Vector2(-0.19, -0.66), Vector2(-0.19, -0.97), Vector2(0.19, -0.97), Vector2(0.19, -0.66), Vector2(0.4, -0.66), Vector2(0.4, -0.97),
				Vector2(0.78, -0.97), Vector2(0.78, -0.34), Vector2(0.34, -0.12), Vector2(0.34, 0.42), Vector2(0.8, 0.68), Vector2(0.8, 0.97)])
		Sides.PIRATE:   # a round head, the jaw below it; the eyes are holes
			for k in 21:
				out.append(Vector2.from_angle(deg_to_rad(146.0 + 248.0 * k / 20.0)) * 0.86 + Vector2(0, -0.12))
			out.append_array([Vector2(0.5, 0.5), Vector2(0.5, 0.98), Vector2(-0.5, 0.98), Vector2(-0.5, 0.5)])
		Sides.TRADER:
			for k in 28:
				out.append(Vector2.from_angle(TAU * k / 28.0) * 0.8)
	_points[team] = out
	return out


## Dark holes in the shape: [centre, radius].
static func holes(team: int) -> Array:
	return [[Vector2(-0.36, -0.06), 0.25], [Vector2(0.36, -0.06), 0.25], [Vector2(0.0, 0.4), 0.13]] if team == Sides.PIRATE else []


## The shape laid whole into a round of 1: [its middle, how large]. In the world
## a round patch says whose it is, a square plate which room (vision, 29 Dec).
## The moon keeps a wider margin: with its back at the rim it reads as an eye.
static func fit(team: int) -> Array:
	var box := Rect2(points(team)[0], Vector2.ZERO)
	for p in points(team):
		box = box.expand(p)
	var reach := 0.0
	for p in points(team):
		reach = maxf(reach, p.distance_to(box.get_center()))
	return [box.get_center(), (0.84 if team == 0 else 0.93) / reach]


## The sign on a canvas. `radius` = half the shape; the square is 1.45 times that.
static func draw(on: CanvasItem, centre: Vector2, radius: float, team: int) -> void:
	var p := points(team)
	if p.is_empty():
		return
	radius = maxf(radius, LEAST)
	var half := roundf(radius * 1.45)
	var rim := maxf(1.5, radius * 0.14)
	var box := Rect2(centre - Vector2.ONE * half, Vector2.ONE * half * 2.0)
	on.draw_rect(box, DARK)
	_note(on, box, team)
	on.draw_rect(box.grow(-rim * 0.5), Clarity.glow(team), false, rim)
	var at := Transform2D(0.0, Vector2.ONE * radius, 0.0, centre) * p
	on.draw_colored_polygon(at, PALE)
	at.append(at[0])
	on.draw_polyline(at, PALE, 0.8, true)   # smooths the edge
	for h: Array in holes(team):
		on.draw_circle(centre + h[0] * radius, h[1] * radius, DARK)


## The same shape as a flat mesh, `radius` m, facing +z.
static func mesh(team: int, radius: float) -> ArrayMesh:
	var key := [team, radius]
	if _meshes.has(key):
		return _meshes[key]
	var p := points(team)
	if p.is_empty():
		return null
	var v := PackedVector3Array()
	for q in p:
		v.append(Vector3(q.x, -q.y, 0.0) * radius)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_INDEX] = Geometry2D.triangulate_polygon(p)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_meshes[key] = m
	return m


const SIDE := 26.0    # the least square, 2 x roundf(LEAST x 1.45)
const ROOM := 31.0    # what it takes before a name

## Ships of two or more enemy teams are in sight: each side counts its own, so
## two of them can be "Ranger 1", and colour alone would tell them apart (G is
## colour-blind). Held 3 s, so the shapes do not come and go. Game time.
static var _mixed_until := -INF

static func see(enemy_teams: Array) -> void:
	if enemy_teams.size() > 1:
		_mixed_until = Defs.game_time() + 3.0


static func mixed() -> bool:
	return Defs.game_time() < _mixed_until and _mixed_until - Defs.game_time() < 4.0   # a new match starts its clock anew


## Has this team a shape, and is it the moment for it beside names (Tab, or
## several sides in sight)? Pirates and traders always: they stand among the
## teams' ships at any time.
static func named(team: int) -> bool:
	return OTHERS.has(team) or (Clarity.informed or mixed()) and team >= 0 and team < NAMES.size()


## The least sign before a name whose baseline starts at `at`; the words go
## ROOM further right.
static func before(on: CanvasItem, at: Vector2, fs: int, team: int) -> void:
	draw(on, (at + Vector2(SIDE * 0.5, -fs * 0.35)).round(), LEAST, team)


static var drawn := []   # guard: [team, square on the screen, who drew it], this frame
static var _drawn_frame := -1

static func _note(on: CanvasItem, box: Rect2, team: int) -> void:
	if Engine.get_process_frames() != _drawn_frame:
		_drawn_frame = Engine.get_process_frames()
		drawn = []
	drawn.append([team, on.get_global_transform_with_canvas() * box, on])


static var _pictures := {}

## The sign as a picture, for a sprite in the world beside a name tag.
static func picture(team: int) -> Texture2D:
	if points(team).is_empty():
		return null
	if not _pictures.has(team):
		var n := 48
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		img.fill(DARK)
		var rim := Clarity.glow(team)
		var p := points(team)
		for y in n:
			for x in n:
				if mini(mini(x, y), mini(n - 1 - x, n - 1 - y)) < 4:
					img.set_pixel(x, y, rim)
					continue
				var hit := 0
				for k in 4:
					var q := (Vector2(x + 0.25 + 0.5 * (k % 2), y + 0.25 + 0.5 * (k / 2)) / n * 2.0 - Vector2.ONE) * 1.45
					hit += int(Geometry2D.is_point_in_polygon(q, p) and not holes(team).any(func(h: Array) -> bool: return q.distance_to(h[0]) < h[1]))
				if hit > 0:
					img.set_pixel(x, y, DARK.lerp(PALE, hit / 4.0))
		img.generate_mipmaps()
		_pictures[team] = ImageTexture.create_from_image(img)
	return _pictures[team]


## Beside a name tag in the world, at its left, while Tab is held.
static func beside(tag: Label3D, team: int) -> void:
	var s := tag.get_node_or_null("TeamSign") as Sprite3D
	if not named(team):
		if s != null:
			s.visible = false
		return
	if s == null:
		s = Sprite3D.new()
		s.name = "TeamSign"
		s.billboard = tag.billboard
		s.no_depth_test = tag.no_depth_test
		s.fixed_size = tag.fixed_size
		s.shaded = false
		tag.add_child(s)
	s.visible = true
	s.texture = picture(team)
	s.pixel_size = tag.pixel_size * tag.font_size * 1.5 / 48.0
	var f: Font = tag.font if tag.font != null else ThemeDB.fallback_font
	var w := f.get_string_size(tag.text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag.font_size).x * tag.pixel_size / s.pixel_size
	s.offset = Vector2((tag.offset.x * tag.pixel_size) / s.pixel_size - w * 0.5 - 34.0, tag.offset.y * tag.pixel_size / s.pixel_size)
	s.no_depth_test = tag.no_depth_test

class_name TeamSign
## One shape for each team, the same four wherever a team is marked (vision
## 24 Dec: G is colour-blind, and a letter in a dark box is how we draw a key):
## BLUE moon, RED star, YELLOW bell, GREY tower. Pale on an opaque dark square
## with a rim in the team's colour; never the bare shape (a star alone could be
## a sun on the map). One outline feeds the HUD and the 3D signs.

const NAMES := ["moon", "star", "bell", "tower"]
const PALE := Color(0.95, 0.96, 1.0)
const DARK := Color(0.03, 0.03, 0.045)
const LEAST := 9.0   # px: below this radius the tower's notches run together

static var _points := {}
static var _meshes := {}


## The outline within -1..1, y down. Empty for pirates and nobody.
static func points(team: int) -> PackedVector2Array:
	if team < 0 or team > 3:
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
	_points[team] = out
	return out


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
	on.draw_rect(box.grow(-rim * 0.5), Clarity.glow(team), false, rim)
	var at := Transform2D(0.0, Vector2.ONE * radius, 0.0, centre) * p
	on.draw_colored_polygon(at, PALE)
	at.append(at[0])
	on.draw_polyline(at, PALE, 0.8, true)   # smooths the edge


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

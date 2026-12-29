class_name DangerSign
extends RefCounted
## Danger told by a form, so it reads without colour (vision, 29 Dec), two only:
## the octagon = what is done to you (shots, ram, warhead, saw, mine, boarder),
## the triangle = what you can put right (fire, bad air). Both hold a "!".

const RED := Color(0.85, 0.12, 0.06)
const AMBER := Color(1.0, 0.6, 0.1)


static func octagon(ci: CanvasItem, f: Font, mid: Vector2, r: float) -> void:
	var pts := PackedVector2Array()
	for k in 8:
		pts.append(mid + Vector2.from_angle(PI / 8.0 + k * PI / 4.0) * r)
	ci.draw_colored_polygon(pts, RED)
	pts.append(pts[0])
	ci.draw_polyline(pts, Color.WHITE, 2.0, true)
	var fs := roundi(r * 1.45)
	ci.draw_string(f, mid + Vector2(-f.get_string_size("!", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, fs * 0.36), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


static func triangle(ci: CanvasItem, mid: Vector2, r: float, col := AMBER) -> void:
	ci.draw_colored_polygon(PackedVector2Array([mid + Vector2(0, -r), mid + Vector2(r * 1.1, r * 0.9), mid + Vector2(-r * 1.1, r * 0.9)]), col)
	ci.draw_line(mid + Vector2(0, -r * 0.4), mid + Vector2(0, r * 0.3), Color.BLACK, r * 0.24)
	ci.draw_line(mid + Vector2(0, r * 0.5), mid + Vector2(0, r * 0.74), Color.BLACK, r * 0.24)

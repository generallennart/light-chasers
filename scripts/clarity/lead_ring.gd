class_name LeadRing
extends RefCounted
## Where to shoot so the shot meets a moving target: a small ring with ticks,
## the same for a ship (markers.gd) and for a drone (gun_sight.gd). When it
## stands well clear of what it leads, a thin dashed line says whose it is
## (vision 23 Dec: a ring a quarter of the screen away belonged to nobody).

const R := 7.0
const TIE_FROM := 24.0    # px of gap from which the line is drawn
const DASH := 7.0

static var ties := 0      # drawn this session (guards read it)


## p = the ring's place, box = what it leads, on screen.
static func draw(on: CanvasItem, p: Vector2, box: Rect2, col: Color) -> void:
	var t := tie(p, box)
	if not t.is_empty():
		ties += 1
		on.draw_dashed_line(t[0], t[1], Color(0, 0, 0, 0.5), 3.0, DASH)
		on.draw_dashed_line(t[0], t[1], Color(col, 0.6), 1.5, DASH)
	for w in [[Color(0, 0, 0, 0.7), 4.5], [col, 2.0]]:
		on.draw_arc(p, R, 0.0, TAU, 16, w[0], w[1])
	for x in [-1.0, 1.0]:
		on.draw_line(p + Vector2(11.0 * x, 0), p + Vector2(4.0 * x, 0), col, 2.0)


## The line's two ends, from the edge of the box to the ring; [] = no need.
static func tie(p: Vector2, box: Rect2) -> Array:
	if not box.has_area() or box.grow(TIE_FROM).has_point(p):
		return []
	var c := box.get_center()
	var d := p - c
	var k := minf(box.size.x * 0.5 / maxf(absf(d.x), 0.01), box.size.y * 0.5 / maxf(absf(d.y), 0.01))
	return [c + d * k, p - d.normalized() * (R + 3.0)]

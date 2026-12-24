class_name DroneGate
extends RefCounted
## Where the drone of a guard or fighting bay leaves the ship
## (specs/drones-plan.md, "Builder"): one flat side of the bay with a clear
## line out to space. The skin keeps that side open, the plan draws an arrow
## there, NO WAY OUT is the fault without one, and in play the drone comes out
## at the same spot (OutDrones.gate).

const FAR := 40                # cells a line is followed before it counts as space
const LANE := 12               # cells of it the auto skin leaves alone
const COL := DroneReach.COL


## A mine rack too: what is dangerous must be seen (vision 24 Dec).
static func needs(t: String) -> bool:
	return Defs.MODULES.get(t, {}).get("mine_rack", false) or OutDrones.is_out(str(Defs.MODULES.get(t, {}).get("bay", "")))


## own = the bay's cells, taken(cell) = something is built there. {dir, from:
## own cells that look out}, {} when every side is walled in. The side with
## the most open cells, then the one that points away from the ship's middle.
static func of(own: Array, taken: Callable) -> Dictionary:
	var mid := Vector3.ZERO
	for c: Vector3i in own:
		mid += Vector3(c) / own.size()
	mid.y = 0.0
	var best := {}
	var top := -INF
	for dv: Vector3i in DesignLib.FLAT_DIRS:
		var from := own.filter(func(c): return not c + dv in own and range(1, FAR).all(func(k): return not taken.call(c + dv * k)))
		var score := from.size() * 10.0 + mid.normalized().dot(Vector3(dv))
		if not from.is_empty() and score > top:
			top = score
			best = {"dir": dv, "from": from}
	return best


## The cells in front of the gate.
static func lane(g: Dictionary, n := LANE) -> Array:
	var out := []
	for c: Vector3i in g.get("from", []):
		for k in range(1, n + 1):
			out.append(c + g.dir * k)
	return out


## The armour to take away for a way out, [] when something else is in the
## way on every side. at = cell -> index into entries.
static func armour_in_way(own: Array, at: Dictionary, entries: Array) -> Array:
	var best := []
	for dv: Vector3i in DesignLib.FLAT_DIRS:
		for c: Vector3i in own:
			if c + dv in own:
				continue
			var hit := []
			for k in range(1, FAR):
				var q := c + dv * k
				if at.has(q):
					hit.append(q)
			if not hit.is_empty() and hit.all(func(q): return entries[at[q]][0] == "armor") and (best.is_empty() or hit.size() < best.size()):
				best = hit
	return best


## What gets out there, for the fault and the line beside the mouse.
static func what(t: String) -> String:
	return "mine" if Defs.MODULES.get(t, {}).get("mine_rack", false) else "drone"


## Saw arm and grinder: they work straight ahead of the ship, however turned.
static func ahead(e: Array) -> Dictionary:
	return {"dir": Vector3i.FORWARD, "from": [Vector3i(e[1], e[2], e[3])]}


## The open flap on the bay's edge and an arrow out of it.
static func draw(ed: Control, g: Dictionary, layer: int, cell_rect: Callable, alpha := 1.0) -> void:
	if g.is_empty() or g.from[0].y != layer:
		return
	var out := Vector2(g.dir.x, g.dir.z)
	var side := out.orthogonal().abs()
	var mid := Vector2.ZERO
	var cs := 0.0
	for c: Vector3i in g.from:
		var r: Rect2 = cell_rect.call(c)
		cs = r.size.x
		var edge := r.get_center() + out * cs * 0.5
		mid += edge / g.from.size()
		ed.draw_line(edge - side * cs * 0.5, edge + side * cs * 0.5, Color(0.02, 0.03, 0.05, alpha), 7.0)
		ed.draw_line(edge - side * cs * 0.42, edge + side * cs * 0.42, Color(COL, alpha), 3.5)
	var tip := mid + out * cs * 1.5
	for w in [[Color(0.02, 0.03, 0.05, alpha), 6.0], [Color(COL, alpha), 2.5]]:
		ed.draw_line(mid + out * cs * 0.25, tip, w[0], w[1])
		ed.draw_polyline(PackedVector2Array([tip - out * cs * 0.5 + side * cs * 0.4, tip, tip - out * cs * 0.5 - side * cs * 0.4]), w[0], w[1])


## The ring a guard drone rides, at its true size, dashed, once the view has
## room for all of it: scraps of it in the corners say nothing.
static func draw_ring(ed: Control, centre: Vector2, r: float, view: Rect2) -> void:
	if not view.encloses(Rect2(centre - Vector2(r, r), Vector2(r, r) * 2.0)):
		return
	var steps := 72
	for k in range(0, steps, 2):
		var a := centre + Vector2.from_angle(TAU * k / steps) * r
		var b := centre + Vector2.from_angle(TAU * (k + 1) / steps) * r
		ed.draw_line(a, b, Color(0.02, 0.03, 0.05, 0.9), 5.0)
		ed.draw_line(a, b, COL, 2.0)
	var font := ThemeDB.fallback_font
	var s := "IT FLIES HERE"
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	for deg in [-60.0, -120.0, -45.0, -135.0, -30.0, -150.0, 30.0, 150.0, 45.0, 135.0]:
		var dir := Vector2.from_angle(deg_to_rad(deg))
		var p := centre + dir * (r + 8.0)
		var box := Rect2(p + Vector2(0.0 if dir.x > 0.0 else -w, -8.0), Vector2(w, 15.0))
		if view.encloses(box):
			ed.draw_string_outline(font, box.position + Vector2(0, 12), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 5, Color(0.02, 0.03, 0.05))
			ed.draw_string(font, box.position + Vector2(0, 12), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COL)
			return

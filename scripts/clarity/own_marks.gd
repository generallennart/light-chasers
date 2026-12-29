class_name OwnMarks
## The marks of hurt parts, ONE look at every seat (vision, 29 Dec): light damage
## shows on the ship itself; under NEAR_BREAK cracks; broken a white X with the part's
## name; lost, for a moment, a dashed square. The big view of the helm (split_view)
## and every other picture of your own ship (markers) draw them from here.

const NEAR_BREAK := 0.3
const SMALL := 14.0     # px a tile: below it no names, and of your own ship only FAR_MOST crosses
const FAR_MOST := 5
const BARE := ["hull", "armor", "spikes"]   # their holes are seen, no name


static func cross(ci: CanvasItem, p: Vector2, k: float) -> void:
	for w: Array in [[Color.BLACK, 6.0], [Color.WHITE, 3.0]]:
		ci.draw_line(p + Vector2(-k, -k), p + Vector2(k, k), w[0], w[1])
		ci.draw_line(p + Vector2(-k, k), p + Vector2(k, -k), w[0], w[1])


static func hole(ci: CanvasItem, p: Vector2, k: float, a: float) -> void:
	var q := k * 0.75
	var rr := Rect2(p - Vector2(q, q), Vector2(q, q) * 2.0)
	var col := Color("ffb070", a)
	ci.draw_rect(rr, Color(0, 0, 0, 0.55 * a))
	for e in 4:
		var c0: Vector2 = [rr.position, Vector2(rr.end.x, rr.position.y), rr.end, Vector2(rr.position.x, rr.end.y)][e]
		var c1: Vector2 = [Vector2(rr.end.x, rr.position.y), rr.end, Vector2(rr.position.x, rr.end.y), rr.position][e]
		ci.draw_line(c0, c0.lerp(c1, 0.35), col, 2.0)
		ci.draw_line(c1, c1.lerp(c0, 0.35), col, 2.0)


static func cracked(ci: CanvasItem, p: Vector2, k: float, ship: Node, m: int, frac: float) -> void:
	Clarity.cracks(ci, p, k * 0.9, ship.ship_id * 1000 + m, 1 if frac >= 0.2 else (2 if frac >= 0.1 else 3), Color("ffb070"))


static func diamond(ci: CanvasItem, p: Vector2, d: float, col: Color) -> void:
	var dia := PackedVector2Array([p + Vector2(0, -d), p + Vector2(d, 0), p + Vector2(0, d), p + Vector2(-d, 0), p + Vector2(0, -d)])
	# Black edge: the reactor diamond must not melt into red panels, which turn
	# olive for deutan/protan eyes.
	ci.draw_polyline(dia, Color.BLACK, 5.0)
	ci.draw_polyline(dia, col, 2.0)


## A part the ship bar has a tile for: its loss is told from far too.
static func in_bar(type: String) -> bool:
	return type in Defs.BRAINS or Defs.family(type) in ["reactor", "shield", "thruster"] or Defs.WEAPONS.has(type)


## May this name stand for the part at p? It stands beside the ship, so on a big one it
## is far from its part and belongs to nothing (vision, 29 Dec: LASER S · BROKEN alone
## in space): then none, the cross and the ship bar have it.
static func near(name_at: Rect2, p: Vector2) -> bool:
	return maxf(name_at.position.x - p.x, p.x - name_at.end.x) <= NEAR_NAME


const NEAR_NAME := 110.0   # px


# --- Your own ship, from a gun, a room or outside ------------------------------------

var drawn := []        # guard: [part, "hole" | "crack" | "cross" | "diamond"] of this frame
var said := {}         # guard: text -> its rect
var _since := {}       # part -> when it was first seen broken: the newest first
var _ship := 0
var _own := Rect2()     # the ship in the picture: no name lies on it


func draw(ci: Control, ship: Node, at: Callable, px: float, trouble: Callable) -> void:
	drawn.clear()
	said.clear()
	if ship.ship_id != _ship:
		_ship = ship.ship_id
		_since.clear()
	var k := clampf(px * 0.32, 4.0, 14.0)
	var small := px < SMALL
	_own = Clarity.own_ship_now()
	if not _own.has_area() and not small:   # the control room's picture: nobody has measured the ship there
		for m in ship.cells.size():
			var q = at.call(m)
			if q != null and not ship.ghost[m]:
				var tile := Rect2(q, Vector2.ZERO).grow(px * 0.6)
				_own = tile if not _own.has_area() else _own.merge(tile)
	var broken := []
	for m in ship.cells.size():
		if ship.ghost[m]:
			var a: float = ship.lost_mark(m) if ship.part_gone(m) and not small else 0.0
			var h = at.call(m) if a > 0.0 else null
			if h != null:
				hole(ci, h, k, a)
				drawn.append([m, "hole"])
			_since.erase(m)
			continue
		if RefitYard.unmade(ship, m):
			continue
		var frac: float = ship.hp[m] / ship.max_hp[m]
		if frac > 0.0:
			_since.erase(m)
		elif not _since.has(m):
			_since[m] = Defs.game_time()
		if frac <= 0.0 and (not small or in_bar(ship.types[m])):
			broken.append(m)
		if frac <= 0.0 or small:
			continue
		var type: String = ship.types[m]
		var heart: bool = Defs.family(type) == "reactor" or type in Defs.BRAINS
		if frac >= NEAR_BREAK and not heart:
			continue
		var p = at.call(m)
		if p == null:
			continue
		if heart:
			var c := Clarity.ACT if Defs.family(type) == "reactor" else Color(0.5, 0.95, 1.0)
			diamond(ci, p, k + 3.0, c)
			drawn.append([m, "diamond"])
			if frac < 0.999:
				_name(ci, p, k, Clarity.part_name(type).to_upper() + trouble.call(ship, m), c)
		if frac < NEAR_BREAK:
			cracked(ci, p, k, ship, m, frac)
			drawn.append([m, "crack"])
	broken.sort_custom(func(a: int, b: int) -> bool: return _since[a] > _since[b] if _since[a] != _since[b] else a < b)
	for m: int in broken.slice(0, FAR_MOST) if small else broken:
		var p = at.call(m)
		if p == null:
			continue
		cross(ci, p, k)
		drawn.append([m, "cross"])
		if not small and not ship.types[m] in BARE:
			_name(ci, p, k, Clarity.part_name(ship.types[m]).to_upper() + trouble.call(ship, m), Color.WHITE)


## Beside your ship at the part's height, on the nearer side; no room there, no name:
## the ship bar has it.
func _name(ci: Control, p: Vector2, k: float, text: String, col: Color) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var own := _own
	var sides := [own.end.x + 8.0, own.position.x - 8.0 - w] if own.has_area() else [p.x + k + 3.0, p.x - k - 3.0 - w]
	if own.has_area() and p.x < own.get_center().x:
		sides.reverse()
	for dy: float in [0.0, 18.0, -18.0, 36.0]:
		for x: float in sides:
			var q := Rect2(x, p.y - 8.0 + dy, w, 17.0)
			if near(q, p) and Rect2(Vector2.ZERO, ci.size).encloses(q) and not Clarity.under_hud(q) and not said.values().any(func(o: Rect2) -> bool: return o.intersects(q)):
				if said.has(text):
					return   # two of one kind: one name
				said[text] = q
				ci.draw_string_outline(font, q.position + Vector2(0, 13), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.85))
				ci.draw_string(font, q.position + Vector2(0, 13), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
				return

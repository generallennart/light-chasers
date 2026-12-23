class_name StationMark
## A ship's respawn station, told from far away (vision + art, 23 Dec). Ships
## designed without a medbay carry a clone tank on the hull; once that is too
## small on screen to read, a capsule of the same shape stands before the
## ship's name. No capsule = a medbay ship. States by shape: outline = idle,
## filled = someone forming, X through it = broken, dashed = no energy.
## All of it reads Respawn.station_state, the one synced record.

const TANK_M := 3.0      # the clone tank's height (art)
const FULL_PX := 7.5     # tank this tall on screen: the mark alone tells
const GONE_PX := 9.0     # tank this tall: it tells by itself


## "" (a medbay ship), "idle", "forming", "broken" or "unpowered".
static func state(arena: Node, s: Node) -> String:
	if arena == null or not Respawn.clone_cockpit(s) or Respawn.is_base(s):
		return ""
	var st: Dictionary = Respawn.station_state(arena, s)
	if st.why != "":
		return str(st.why)
	return "forming" if float(st.left) >= 0.0 else "idle"


## 0..1 by the tank's height on screen (px per metre), so zoom follows.
static func alpha(px_per_m: float) -> float:
	return clampf(inverse_lerp(GONE_PX, FULL_PX, TANK_M * px_per_m), 0.0, 1.0)


## Room the mark takes before a name of this font size.
static func width(fs: int) -> float:
	return fs * 0.55 + 6.0


## Draws it with its foot on the name's baseline at `at`.
static func draw(ci: CanvasItem, at: Vector2, fs: int, col: Color, st: String, a := 1.0) -> void:
	var h := fs * 0.95
	var r := fs * 0.26
	var c := Vector2(at.x + r + 1.0, at.y - h * 0.5 + 1.0)
	var pts := PackedVector2Array()
	for k in 13:
		var an := PI + PI * k / 12.0
		pts.append(c + Vector2(cos(an) * r, -h * 0.5 + r + sin(an) * r))
	for k in 13:
		var an := PI * k / 12.0
		pts.append(c + Vector2(cos(an) * r, h * 0.5 - r + sin(an) * r))
	pts.append(pts[0])
	var ink := Color(col, col.a * a)
	var w := maxf(1.5, fs * 0.1)
	ci.draw_polyline(pts, Color(0, 0, 0, 0.8 * a), w + 2.0, true)
	match st:
		"forming":
			ci.draw_colored_polygon(pts.slice(0, pts.size() - 1), ink)
		"unpowered":
			for k in range(0, pts.size() - 1, 4):
				ci.draw_polyline(pts.slice(k, mini(k + 3, pts.size())), ink, w, true)
			for y in [-0.12, 0.12]:
				for sx in [-1.0, 1.0]:
					ci.draw_line(c + Vector2(sx * r, h * y - 0.7), c + Vector2(sx * r, h * y + 0.7), ink, w)
		_:
			ci.draw_polyline(pts, ink, w, true)
	if st == "broken":
		var d := Vector2(r + 2.0, h * 0.5)
		for m in [Vector2(1, 1), Vector2(1, -1)]:
			ci.draw_line(c - d * m, c + d * m, Color(0, 0, 0, 0.8 * a), w + 2.5, true)
		for m in [Vector2(1, 1), Vector2(1, -1)]:
			ci.draw_line(c - d * m, c + d * m, ink, w, true)


## The target window's line, or "". A working medbay is named only once you
## went for it: its tile is declared, or one of yours is aboard (vision).
static func line(arena: Node, s: Node, knows_medbay: bool) -> String:
	if arena == null or Respawn.is_base(s):
		return ""
	var st: Dictionary = Respawn.station_state(arena, s)
	var word := Respawn.station_word(s)
	match str(st.why):
		"broken":
			return word + " BROKEN · no respawn"
		"unpowered":
			return word + " · no energy, no respawn"
	if st.kind == "medbay":
		return word + " · crew respawn here" if knows_medbay else ""
	return word + (" · someone is respawning" if float(st.left) >= 0.0 else " · crew respawn here")

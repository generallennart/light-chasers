class_name StationMark
## A ship's respawn station, told from far away (vision + art, 23 Dec). Ships
## designed without a medbay carry a clone tank on the hull; once that is too
## small on screen to read, a small domed glass on a foot stands before the
## ship's name. No mark = a medbay ship. States by shape: outline = idle,
## filled = someone forming, X through it = no respawn now (broken
## or without energy).
## All of it reads Respawn.station_state, the one synced record.

const TANK_M := 3.0      # the clone tank's height (art)
const FULL_PX := 7.5     # tank this tall on screen: the mark alone tells
const GONE_PX := 9.0     # tank this tall: it tells by itself


## "" (a medbay ship), "idle", "forming", "broken" or "unpowered".
static func state(arena: Node, s: Node) -> String:
	if arena == null or s._hulk != null or not Respawn.clone_cockpit(s) or Respawn.is_base(s):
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
	return roundf(fs * 0.29) * 2.0 + 11.0


## Draws it with its foot on the name's baseline at `at`: the tank's domed
## glass on a wide foot. (A plain capsule read as the digit 0 before a name.)
static func draw(ci: CanvasItem, at: Vector2, fs: int, col: Color, st: String, a := 1.0) -> void:
	var r := roundf(fs * 0.29)
	var top := roundf(at.y - fs * 0.92) + 0.5
	var foot := roundf(at.y) + 0.5
	var cx := roundf(at.x + r + 2.0) + 0.5
	var pts := PackedVector2Array([Vector2(cx - r, foot)])
	for k in 13:
		var an := PI + PI * k / 12.0
		pts.append(Vector2(cx + cos(an) * r, top + r + sin(an) * r))
	pts.append(Vector2(cx + r, foot))
	var ink := Color(col, col.a * a)
	var dark := Color(0, 0, 0, 0.8 * a)
	var w := maxf(1.5, fs * 0.1)
	var base := [Vector2(cx - r - 2.5, foot), Vector2(cx + r + 2.5, foot)]
	ci.draw_polyline(pts, dark, w + 2.0, true)
	ci.draw_line(base[0], base[1], dark, w + 2.5)
	match st:
		"forming":
			ci.draw_colored_polygon(pts, ink)
		_:
			ci.draw_polyline(pts, ink, w, true)
	ci.draw_line(base[0], base[1], ink, w + 0.5)
	if st in ["broken", "unpowered"]:   # no respawn there now; the target window says why
		var c := Vector2(cx, (top + foot) * 0.5)
		var d := Vector2(r + 2.0, (foot - top) * 0.5 - 1.0)
		for m: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
			ci.draw_line(c - d * m, c + d * m, dark, w + 2.5, true)
		for m: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
			ci.draw_line(c - d * m, c + d * m, ink, w, true)


## The target window's line, or "". A working medbay is named only once you
## went for it: its tile is declared, or one of yours is aboard (vision).
static func line(arena: Node, s: Node, knows_medbay: bool) -> String:
	if FieldPost.is_post(s) and Hulk.is_wreck(s):
		return FieldPost.silent_words(s)
	if s._hulk != null:
		if s.wreck > 0.0 and wreck(s) == "open":   # the clock stands behind its name (vision: one clock)
			return "WAY IN AT THE LIGHT"
		return WRECK.get(wreck(s), "")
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


## A wreck, in the same place (vision's three readings, art's look: light out
## of an opening / one dark piece / pieces).
const WRECK := {"open": "TAKEABLE · way in at the light", "shut": "CUT A WAY IN · no opening yet",
	"scrap": "NOT TAKEABLE · reactor gone"}


## "" (no wreck), "open", "shut" or "scrap". Crew's rule sets the ship's meta
## "wreck_state" when it exists; until then the same test from its parts.
static func wreck(s: Node) -> String:
	if s._hulk == null:
		return ""
	if s.has_meta("wreck_state"):
		return str(s.get_meta("wreck_state"))
	for i in s.types.size():
		if Defs.family(s.types[i]) == "reactor" and s.hp[i] > 0.0 and not s.ghost[i]:
			return "open" if not HulkLook.ways(s).is_empty() else "shut"
	return "scrap"

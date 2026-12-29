class_name StationMark
## A ship's respawn station in words, in the target window: all of it reads
## Respawn.station_state, the one synced record. The small tank that stood before
## a name is gone: team yellow's bell looks the same (vision, 24 Dec). From afar
## the tank on the hull tells.


## The target window's line, or "". A working medbay is named only once you
## went for it: its tile is declared, or one of yours is aboard (vision).
static func line(arena: Node, s: Node, knows_medbay: bool) -> String:
	if FieldPost.is_post(s) and Hulk.is_wreck(s):
		return FieldPost.silent_words(s)
	if s._hulk != null:
		if s.wreck > 0.0 and wreck(s) == "open":   # the clock stands behind its name (vision: one clock)
			return "WAY IN AT THE LIGHT"
		return WRECK.get(wreck(s), "")
	if Sides.is_free(s):
		return FREE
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


## A ship nobody owns; its title says ABANDONED (vision, 29 Dec).
const FREE := "nobody aboard · free to take"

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

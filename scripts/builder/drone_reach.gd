class_name DroneReach
extends RefCounted
## Where the drone of a bay can walk (specs/drones-plan.md, "Builder"; vision
## 2026-12-23): drawn on the deck plan while the bay is in your hand or
## pointed at, so a cut-off room is seen before the click. The guard compares
## it with the way a real drone finds (BayDrones.way).

const COL := Color(0.45, 0.95, 0.85)   # one meaning, one colour; never the orange of a fault
## The words of the lesson sheets' BEATS IT (tutorial.gd, DRONE BAYS and DRONES
## OUTSIDE); {hits} = pistol hits, so nobody walks alone into a watch drone.
const BEATS := {"mend": "shoot it, {hits} hits. Or break its bay, or cut the ship's power.",
	"watch": "shoot it, {hits} hits, two people do it easily. Or break its bay.",
	"guard": "any gun, or point defence.", "fight": "any gun, or point defence."}


static func beats(bay: String) -> String:
	return BEATS[bay].format({"hits": ceili(BayDrones.HP[bay] / Defs.PISTOL_DAMAGE)})


## "mend" or "watch"; "" for every other part, also for the drones that fly
## outside: they walk nowhere.
static func kind(t: String) -> String:
	var k := str(Defs.MODULES.get(t, {}).get("bay", ""))
	return "" if OutDrones.is_out(k) else k


## {seen: cells it walks to, missed: walkable cells it can't, rooms: part
## indices with no cell in reach}. entries = design entries as built, doors =
## Doorways keys, from = the bay's own cells.
static func of(entries: Array, doors: Array, from: Array) -> Dictionary:
	var lay := Doorways._layout(entries)
	var at: Dictionary = lay[0]
	var types: Array = lay[1]
	var plan: Dictionary = lay[2]
	var built := {}
	for k in doors:
		if Doorways.can_hold(at, types, k, plan):
			built[k] = true
	var seen := {}
	var todo := []
	for c in from:
		if Doorways.open_cell(at, types, c, plan):
			seen[c] = true
			todo.append(c)
	while not todo.is_empty():
		var c: Vector3i = todo.pop_back()
		for d in Doorways.SIX:
			var n: Vector3i = c + d
			if not seen.has(n) and at.has(n) and (Doorways.free_pass(at, types, c, n, plan) or built.has(Doorways.key(c, n))):
				seen[n] = true
				todo.append(n)
	var missed := {}
	var ok := {}
	for c: Vector3i in at:
		if seen.has(c):
			ok[at[c]] = true
		elif Doorways.open_cell(at, types, c, plan):
			missed[c] = true
	var rooms := []
	for c in missed:
		if not ok.has(at[c]) and not at[c] in rooms:
			rooms.append(at[c])
	rooms.sort()
	return {"seen": seen, "missed": missed, "rooms": rooms}


## Reached rooms in teal with a clear edge, the others dark
## with a cross: it reads without colour too.
static func draw(ed: Control, r: Dictionary, layer: int, cell_rect: Callable) -> void:
	var col := COL
	for c: Vector3i in r.missed:
		if c.y == layer:
			var q: Rect2 = cell_rect.call(c)
			ed.draw_rect(q, Color(0.01, 0.015, 0.03, 0.72))
			var g := q.grow(-q.size.x * 0.3)
			ed.draw_line(g.position, g.end, Color(1, 1, 1, 0.7), 2.0)
			ed.draw_line(Vector2(g.end.x, g.position.y), Vector2(g.position.x, g.end.y), Color(1, 1, 1, 0.7), 2.0)
	for c: Vector3i in r.seen:
		if c.y != layer:
			continue
		var q: Rect2 = cell_rect.call(c)
		ed.draw_rect(q, Color(col, 0.2))
		for side in [[q.position, Vector2(q.end.x, q.position.y), Vector3i(0, 0, -1)], [Vector2(q.position.x, q.end.y), q.end, Vector3i(0, 0, 1)],
				[q.position, Vector2(q.position.x, q.end.y), Vector3i(-1, 0, 0)], [Vector2(q.end.x, q.position.y), q.end, Vector3i(1, 0, 0)]]:
			if not r.seen.has(c + side[2]):
				ed.draw_line(side[0], side[1], Color(col, 0.95), 2.5)


## The line on the card beside the mouse: [text, all in reach].
static func words(r: Dictionary, entries: Array) -> Array:
	var names := {}
	for i in r.rooms:
		names[DesignLib._plain(entries[i][0])] = true
	if names.is_empty():
		return ["Its drone gets into every room.", true]
	var l: Array = names.keys()
	return ["Its drone can't get into %s%s." % [", ".join(l.slice(0, 2)), (" and %d more" % (l.size() - 2)) if l.size() > 2 else ""], false]

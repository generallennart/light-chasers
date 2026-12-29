class_name Deeds
## What each person did in a match, counted by the host and told once, on the last page.
## Kept by name: whoever drops out and comes back goes on counting. No score, no order,
## and nothing that shames anybody. Bots and hired crewmates are not counted.

const LAST_HIT := 15.0   # s: a ship lost within this time after your hit is yours
## what it is: [the words after the number, what "most" says, what somebody is called who did
## mostly this, about how much of it fills an evening]
const KINDS := {
	"cores": ["Cores brought home", "most Cores brought home", "CORE RUNNER", 0.7],
	"ships": ["ships beaten", "most ships beaten", "HUNTER", 4.0],
	"hits": ["hits on ships", "most hits on ships", "GUNNER", 80.0],
	"built": ["ships printed", "most ships printed", "SHIPWRIGHT", 5.0],
	"ore": ["ore brought home", "most ore brought home", "MINER", 1500.0],
	"fix": ["mending", "most mending", "MENDER", 300.0],
	"loads": ["loads carried", "most loads carried", "HAULER", 20.0],
	"hand": ["hits with the hand gun", "most hits with the hand gun", "FIGHTER", 25.0],
	"km": ["km flown", "most km flown", "PILOT", 6000.0],
}


static func add(arena: Node, peer: int, kind: String, n: float) -> void:
	var who := str(Net.players.get(peer, ""))
	if who == "" or n <= 0.0 or not arena.crew.has(peer):
		return
	var d: Dictionary = arena.deeds.get_or_add(who, {})
	d["team"] = int(arena.crew[peer].get("team", 0))
	d[kind] = float(d.get(kind, 0.0)) + n


## The person at that seat, 0 = nobody or a bot.
static func at_seat(arena: Node, ship_id: int, seat: String) -> int:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if int(c.get("ship", 0)) == ship_id and str(c.get("seat", "")) == seat and Net.players.has(p):
			return p
	return 0


## The host, every few ticks: how far each pilot has come under their own hand.
static func fly(arena: Node, secs: float) -> void:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if str(c.get("seat", "")) == "helm" and Net.players.has(p):
			var s: Node = arena.ships.get(int(c.get("ship", 0)))
			if s != null and s.alive:
				add(arena, p, "km", s.velocity.length() * secs / 1000.0)


## An enemy Core came home: everybody aboard brought it, not the pilot alone.
static func core(arena: Node, ship_id: int) -> void:
	for p in arena.crew:
		if int(arena.crew[p].get("ship", 0)) == ship_id and Net.players.has(p):
			add(arena, p, "cores", 1.0)


static func printed(arena: Node, peer: int, design: String) -> void:
	add(arena, peer, "built", 1.0)
	arena.deeds_prints[design] = int(arena.deeds_prints.get(design, 0)) + 1


## What somebody was, by what they did most, measured against themselves.
static func called(d: Dictionary) -> String:
	var best := ""
	var most := 0.0
	for kind: String in KINDS:
		var share := float(d.get(kind, 0.0)) / float(KINDS[kind][3])
		if share > most:
			most = share
			best = KINDS[kind][2]
	return best if best != "" else "CREW"


## One line for the whole table, "" when nothing was printed twice.
static func table_line(prints: Dictionary) -> String:
	var best := ""
	for k: String in prints:
		if best == "" or int(prints[k]) > int(prints[best]):
			best = k
	return "" if best == "" or int(prints[best]) < 2 else "Ship of the evening: the %s, printed %d times." % [best, prints[best]]


static func struck(arena: Node, target: Node, ship_id: int, seat: String) -> void:
	var p := at_seat(arena, ship_id, seat)
	if p != 0:
		add(arena, p, "hits", 1.0)
		target.set_meta("struck_by", [p, Defs.game_time()])
	elif target.has_meta("struck_by"):
		target.remove_meta("struck_by")   # a bot's hit since: not yours


static func lost(arena: Node, ship: Node) -> void:
	var by: Array = ship.get_meta("struck_by", [])
	if not by.is_empty() and Defs.game_time() - float(by[1]) <= LAST_HIT:
		add(arena, by[0], "ships", 1.0)


static func count(kind: String, n: float) -> String:
	if kind == "fix":
		return "%d:%02d min" % [int(n) / 60, int(n) % 60]
	var t := str(roundi(n))
	return t if t.length() < 4 else t.insert(t.length() - 3, ",")


## One person's line: [[words, is the most of all], ...], their biggest things first as in KINDS.
static func line(who: String, all: Dictionary) -> Array:
	var out := []
	var d: Dictionary = all.get(who, {})
	for kind: String in KINDS:
		var n := float(d.get(kind, 0.0))
		if n < 1.0:
			continue
		var top := n >= 2.0 and all.size() > 1 and all.keys().all(func(o): return o == who or float(all[o].get(kind, 0.0)) < n)
		var word: String = KINDS[kind][0]
		if roundi(n) == 1 and not kind in ["fix", "ore", "km"]:
			word = word.replace("ships beaten", "ship beaten").replace("hits", "hit").replace("loads", "load").replace("ships printed", "ship printed").replace("Cores", "Core")
		out.append([float(not top) * 100.0 - n / float(KINDS[kind][3]), "%s: %s" % [KINDS[kind][1], count(kind, n)] if top else "%s %s" % [count(kind, n), word], top])
	out.sort()   # the most of all first, then what they did most
	return out.map(func(e): return [e[1], e[2]])

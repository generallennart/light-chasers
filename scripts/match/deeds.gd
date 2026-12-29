class_name Deeds
## What each person did in a match, counted by the host and told once, on the last page.
## Kept by name: whoever drops out and comes back goes on counting. No score, no order,
## and nothing that shames anybody. Bots and hired crewmates are not counted.

const LATE := 180.0      # s: who was here for less came in the last minutes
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
		var s: Node = arena.ships.get(on_board(c))
		if s == null or not s.alive or float(c.get("dead", 0.0)) > 0.0:
			continue
		var seat := str(c.get("seat", ""))
		if seat == "helm":
			add(arena, p, "km", s.velocity.length() * secs / 1000.0)
		add(arena, p, "secs", secs)
		var who := str(Net.players.get(p, ""))
		if arena.deeds.has(who):   # where they spent the evening: a seat, or on foot aboard which design
			var at: Dictionary = arena.deeds[who].get_or_add("at", {})
			var k := seat if seat != "" else "aboard the " + str(s.design_name)
			at[k] = float(at.get(k, 0.0)) + secs


## [word, line] for somebody with nothing to count: the place they held longest.
static func spent(d: Dictionary, clock: float) -> Array:
	var at: Dictionary = d.get("at", {})
	var best := ""
	for k: String in at:
		if best == "" or float(at[k]) > float(at[best]):
			best = k
	if best == "" or (float(d.get("secs", 0.0)) < LATE and clock > LATE * 2.0):
		return ["CREW", "joined late"]
	var mins := "%d min " % maxi(1, roundi(float(at[best]) / 60.0))
	if best == "helm":
		return ["PILOT", mins + "at the helm"]
	if best.begins_with("gun"):
		return ["GUNNER", mins + "at Gun " + best.trim_prefix("gun")]
	if best == "control":
		return ["CREW", mins + "in the control room"]
	return ["CREW", mins + best]


## The ship somebody is in, sitting or on foot.
static func on_board(c: Dictionary) -> int:
	return int(c.get("ship", 0)) if int(c.get("ship", 0)) != 0 else int(c.get("walk", 0))


## What a ship did, everybody aboard did: a Core brought home, a ship beaten.
static func aboard(arena: Node, ship_id: int, kind: String) -> void:
	for p in arena.crew:
		if on_board(arena.crew[p]) == ship_id and arena.ships.has(ship_id) and int(arena.crew[p].get("team", -1)) == arena.ships[ship_id].team:   # a boarder did not help
			add(arena, p, kind, 1.0)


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
	return best


## One line for the whole table, "" when nothing was printed twice.
static func table_line(prints: Dictionary) -> String:
	var best := ""
	for k: String in prints:
		if best == "" or int(prints[k]) > int(prints[best]):
			best = k
	return "" if best == "" or int(prints[best]) < 2 else "Ship of the evening: the %s, printed %d times." % [best, prints[best]]


## A hit on a ship goes to whoever sat at the gun.
static func struck(arena: Node, ship_id: int, seat: String) -> void:
	var p := at_seat(arena, ship_id, seat)
	if p != 0:
		add(arena, p, "hits", 1.0)


## Whose shot met this ship last, person or bot.
static func harm(target: Node, ship_id: int, team: int) -> void:
	target.set_meta("harmed_by", [ship_id, team, Defs.game_time()])


## A ship beaten counts for its team and for everybody aboard the ship that did it.
static func lost(arena: Node, ship: Node) -> void:
	var by: Array = ship.get_meta("harmed_by", [])
	if by.is_empty() or by[1] == ship.team or Defs.game_time() - float(by[2]) > LAST_HIT:
		return
	if arena.match_rules != null and arena.match_rules.stats.has(by[1]):
		arena.match_rules.stats[by[1]].kills += 1
	aboard(arena, by[0], "ships")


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

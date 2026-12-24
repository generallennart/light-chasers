class_name StationMeter
extends RefCounted
## QA, measuring only: what STATION would a person have earned in a whole match
## of bots? Four people a team who shoot and fly as well as the bot whose seat
## they take, a pilot and a gunner, each twice:
##   stays  sits in one armed ship until it dies, then in the next (their bar is gone)
##   swaps  as "stays", but changes ship when hers has not fought for two minutes and
##          another one of the team fights right now: what a person would do
##   eager  always in the ship of their team that fights right now: more than anybody can
## Each as a Human (starts at 1, learns 1.5 times) and as everybody else.
## On with --station-meter; --match-soak prints it at the end.

static var on := "--station-meter" in OS.get_cmdline_user_args()
static var who := {}      # [team, seat, way] -> {ship, human: [level, points], other: [...], ups: [], earned, died, fly, hits}
static var paid := {}     # [ship, seat] -> when a hit last paid
static var by_class := {} # "Ranger helm" -> [points, ships]
static var _next := 0.0


static func _fights(s: Node) -> bool:
	return maxf(float(s.get_meta("foe_hit_t", -99.0)), float(s.get_meta("did_hit_t", -99.0))) > Defs.game_time() - Skill.FLIGHT_MEMORY


static func _seat(s: Node, what: String) -> String:
	if what == "helm":
		return "helm"
	for q in s.seats():
		if str(q).begins_with("gun"):
			return str(q)
	return ""


static func pay(arena: Node, ship_id: int, seat: String, points: float, flying: bool) -> void:
	if not arena.ships.has(ship_id):
		return
	var s: Node = arena.ships[ship_id]
	var c: Array = by_class.get_or_add("%s %s" % [s.design.get("name", "?"), seat], [0.0, {}])
	c[0] += points
	c[1][ship_id] = true
	for k in who:
		var p: Dictionary = who[k]
		if p.ship != ship_id or _seat(s, k[1]) != seat:
			continue
		p.earned += points
		p["fly" if flying else "hits"] += points
		for kind in ["human", "other"]:
			var l: Array = p[kind]
			if l[0] >= Skill.TOP:
				continue
			l[1] += points * (1.5 if kind == "human" else 1.0)
			if l[1] >= Skill.NEED_STATION[l[0]]:
				l[1] -= Skill.NEED_STATION[l[0]]
				l[0] += 1
				p.ups.append("%s %d at min %.0f" % [kind, l[0], Defs.game_time() / 60.0])


static func hit(arena: Node, ship_id: int, seat: String) -> void:
	var now := Defs.game_time()
	if now - float(paid.get([ship_id, seat], -9.0)) < Skill.SHOT_GAP:
		return
	paid[[ship_id, seat]] = now
	pay(arena, ship_id, seat, Skill.PER_SHOT, false)


## From Skill.step_races, every RACE_SECS.
static func step(arena: Node) -> void:
	if who.is_empty():
		for team in 2:
			for seat in ["helm", "gun"]:
				for way in ["stays", "swaps", "eager"]:
					who[[team, seat, way]] = {"ship": 0, "human": [1, 0.0], "other": [0, 0.0], "ups": [], "earned": 0.0, "died": 0, "fly": 0.0, "hits": 0.0, "secs": 0.0, "fought": 0.0, "last": 0.0, "ships": []}
	var brain = load("res://scripts/combat/bot.gd")
	for k in who:
		var p: Dictionary = who[k]
		var s = arena.ships.get(p.ship)
		if p.ship != 0 and (s == null or not s.alive or s.team != k[0]):
			p.died += 1
			p.human[1] = 0.0
			p.other[1] = 0.0
			p.ship = 0
			s = null
		if s != null:
			p.secs += Skill.RACE_SECS
			if _fights(s):
				p.fought += Skill.RACE_SECS
				p.last = Defs.game_time()
			if k[2] == "stays" or _fights(s) or k[2] == "swaps" and Defs.game_time() - p.last < 120.0:
				continue
		var best := 0.0
		for id in arena.ships:
			var o: Node = arena.ships[id]
			if not o.alive or o.team != k[0] or o.design.get("base", false) or _seat(o, k[1]) == "" \
					or arena.economy != null and arena.economy.is_parked(id):
				continue
			var worth: float = brain.firepower(o) + (10000.0 if _fights(o) else 0.0)
			if brain.firepower(o) > 0.0 and worth > best and (s == null or _fights(o)):
				best = worth
				p.ship = id
				p.last = Defs.game_time()
		if p.ship != 0 and (p.ships.is_empty() or p.ships[-1][0] != p.ship):
			p.ships.append([p.ship, "%s@%d" % [arena.ships[p.ship].design.get("name", "?"), Defs.game_time() / 60.0]])
	for id in arena.ships:
		var o: Node = arena.ships[id]
		if o.alive and o.velocity.length() > 5.0 and not o.cruise and _fights(o):
			pay(arena, id, "helm", Skill.PER_FLIGHT * Skill.RACE_SECS, true)


static func told() -> PackedStringArray:
	var out: PackedStringArray = []
	for k in who:
		var p: Dictionary = who[k]
		out.append("T%d %s %s: human %d, other %d, %d points (%d hits, %d flying), lost %d ships, aboard %d min, in fights %d s; %s; %s" % [k[0], k[1], k[2], p.human[0], p.other[0], p.earned, p.hits, p.fly, p.died, p.secs / 60.0, p.fought, ", ".join(PackedStringArray(p.ups)), " ".join(PackedStringArray(p.ships.slice(0, 9).map(func(x): return x[1])))])
	var names := by_class.keys()
	names.sort_custom(func(a, b): return by_class[a][0] > by_class[b][0])
	var said: PackedStringArray = []
	for n in names.slice(0, 14):
		said.append("%s %d in %d ships" % [n, by_class[n][0], by_class[n][1].size()])
	out.append("BY CLASS " + "; ".join(said))
	return out

class_name BotAim
## What a bot gunner aims at with a weapon that does more than damage (vision
## 23 Dec, specs/weapons-wave1-weapons-plan.md): by purpose, not at random.
##   ion, EMP     the shield generator while its shield stands, then the guns,
##                then the engines; engines first on a runner. Never a part
##                that is off already.
##   stun EMP     the helm, and only for a boarding (about to start or under
##                way). A ship that cannot board uses it like an EMP.
##   fire bomb    reactor, then ammo stores (rooms that burn worst)
##   breach bomb  helm, then the gun rooms (crew there lose their air)
##   probe        the shield generator, then the best gun, engines first on a
##                runner; not thrown at a shield it bounces off, and switched
##                on in the same moment as the ship's own volley
## A part a human called (TARGET PART) always wins.

const GUNS := ["laser", "cannon", "rocket", "ion", "emp", "stunner", "firebomb", "breachbomb"]
const HELM := ["helm", "bridge", "command"]
const ENGINES := ["thruster", "jump"]
const STORES := ["shell", "rocket", "charge"]
## A choice stands this long unless its part goes off or breaks: a slow shot
## needs the same aim from trigger to hit.
const KEEP := 2.5
## Worth of one hit in "damage", for fight-or-flee sums only.
const WORTH := {"ion": 60.0, "emp": 220.0, "fire": 110.0, "breach": 90.0, "hack": 40.0}
## A ship whose guns break nothing stays while a friend with real guns is this near.
const FRIEND_RANGE := 1500.0


static func effect(weapon: String) -> String:
	return str(Defs.WEAPONS.get(weapon, {}).get("effect", ""))


## The seat's working gun with an effect, else the one given.
static func effect_gun(ship: Node, seat: String, other: String) -> String:
	for i in ship.types.size():
		if ship.seat_of[i] == seat and ship.hp[i] > 0.0:
			var w: String = str(Defs.MODULES[ship.types[i]].get("weapon", ""))
			if effect(w) in WORTH:
				return w
	return other


## The part this seat should aim at, or -1 = no opinion.
static func part_for(ship: Node, seat: String, weapon: String, target: Node, arena: Node) -> int:
	var e := effect(weapon)
	if not e in WORTH:
		return -1
	if str(ship.get_meta("dev_aim", "")) != "":   # bench (duel_sim): always this kind of part
		var fams: Array = {"helm": HELM, "gun": GUNS, "shield": ["shield"]}[ship.get_meta("dev_aim")]
		var at := range(target.types.size()).filter(func(i): return target.hp[i] > 0.0 and Defs.family(target.types[i]) in fams)
		return at[0] if not at.is_empty() else -1
	var now := Defs.game_time()
	var key := "bot_aim_" + seat
	var had: Array = ship.get_meta(key, [])   # [target id, part, until]
	if had.size() == 3 and had[0] == target.ship_id and now < float(had[2]) and _good(target, had[1], e):
		return had[1]
	var m := _choose(ship, weapon, e, target, arena)
	ship.set_meta(key, [target.ship_id, m, now + KEEP])
	return m


static func _good(t: Node, m: int, e: String) -> bool:
	return m >= 0 and m < t.types.size() and t.hp[m] > 0.0 and not (e in ["ion", "emp"] and m < t.ion_t.size() and (t.ion_t[m] > 1.0 or ShipSystems.holds_out(t, m) > 1)) \
			and not (e == "hack" and t.hacks.has(m))


## What a probe is for, a new pick each throw (vision 24 Dec: it was always the
## same laser): the gun that hurts most twice in five, else something else.
static func hack_order(roll: float) -> Array:
	var rest := [GUNS, ["shield"], ENGINES]
	if roll < 0.4:
		return rest
	if roll < 0.6:
		return [["shield"]] + rest
	if roll < 0.75:
		return [["reactor"]] + rest
	return ([HELM] if roll < 0.9 else [ENGINES]) + rest


static func _choose(ship: Node, weapon: String, e: String, t: Node, arena: Node) -> int:
	var order: Array = []
	match e:
		"ion", "emp":
			if Defs.WEAPONS[weapon].get("stun", false) and can_board(ship):
				order = [HELM]
			elif BotBrain.is_fleeing(t, arena):
				order = [ENGINES, ["shield"], GUNS]
			elif t.shield_hp > 1.0:
				order = [["shield"], GUNS, ENGINES]
			else:
				order = [GUNS, ENGINES, ["shield"]]
		"hack":
			order = [ENGINES, ["shield"], GUNS] if BotBrain.is_fleeing(t, arena) else hack_order(randf())
		"fire":
			order = [["reactor"], STORES, GUNS]
		"breach":
			order = [HELM, GUNS]
	for fams in order:
		var m := _best_gun(t) if e == "hack" and fams == GUNS else _nearest(ship, t, fams, e)
		if m >= 0:
			return m
	return -1


## The nearest part of these kinds to the shooter: the least hull in the way.
static func _nearest(ship: Node, t: Node, fams: Array, e: String) -> int:
	var best := -1
	var bd := INF
	for i in t.types.size():
		var hit: bool = Defs.family(t.types[i]) in fams
		if fams == STORES:
			hit = t.types[i] == "cargo" or Supply.ammo_kind(t.types[i]) != ""
		if not hit or not _good(t, i, e):
			continue
		var d: float = (t.global_transform * t.cell_pos(i)).distance_to(ship.global_position)
		if d < bd:
			bd = d
			best = i
	return best


## A person's probe: the key steps through these, one part each (QA round 63: the
## card promises "the system you choose", and only the chase view let you).
static func hack_choices(ship: Node, t: Node) -> Array:
	return [HELM, ["reactor"], GUNS, ENGINES, ["shield"]].map(func(f): return _best_gun(t) if f == GUNS else _nearest(ship, t, f, "hack")).filter(func(m): return m >= 0)


## The one after what the ship aims at now, or -1.
static func hack_next(ship: Node, t: Node) -> int:
	var all := hack_choices(ship, t)
	if all.is_empty():
		return -1
	var now: int = ship.target_module
	var kind := func(m: int) -> String: return "gun" if Defs.MODULES[t.types[m]].has("weapon") else ("helm" if t.types[m] in Defs.BRAINS else Defs.family(t.types[m]))
	var at := -1
	if now >= 0 and now < t.types.size():
		for k in all.size():
			if kind.call(all[k]) == kind.call(now):
				at = k
	return all[(at + 1) % all.size()]


## Has this seat a probe launcher that works?
static func has_probe(ship: Node, seat: String) -> bool:
	return range(ship.types.size()).any(func(i): return ship.hp[i] > 0.0 and effect(str(Defs.MODULES[ship.types[i]].get("weapon", ""))) == "hack" and ControlLinks.gun_seat(ship, i, ship.control_guns) == seat)


## The gun that hurts most and has no probe on it.
static func _best_gun(t: Node) -> int:
	var best := -1
	var most := 0.0
	for i in t.types.size():
		var w: String = str(Defs.MODULES[t.types[i]].get("weapon", ""))
		if w == "" or not _good(t, i, "hack"):
			continue
		var d := BotBrain.gun_worth(w)
		if d > most:
			most = d
			best = i
	return best


## Our probe already sits on that ship.
static func probe_on(ship: Node, target: Node) -> bool:
	for k in target.hacks:
		if target.hacks[k][4] == ship.ship_id:
			return true
	return false


## Should the probe launchers stay loaded through this click? Yes while a
## shield would throw the probe off.
static func probe_waits(ship: Node, target: Node) -> bool:
	if probe_on(ship, target):
		return false
	return not target.shield_blocks(ship.global_position, target.global_position, Defs.POD_SHIELD_PASS).is_empty()


## A pilot's bombs leave with the pilot's other guns and are slow, so while one
## is loaded the nose leads for the bomb and holds still for it: BOMB_NOSE off
## the line at most (cosine of 5 degrees).
const BOMB_NOSE := 0.996


static func stun_loaded(ship: Node) -> bool:
	return range(ship.types.size()).any(func(i): return Defs.WEAPONS.get(str(Defs.MODULES[ship.types[i]].get("weapon", "")), {}).get("stun", false) and ship.hp[i] > 0.0 and ship.is_online(i) and i < ship.charges.size() and ship.charges[i] >= 0.8)


static func has_bombs(ship: Node) -> bool:
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and Defs.WEAPONS.get(str(Defs.MODULES[ship.types[i]].get("weapon", "")), {}).has("turns"):
			return true
	return false


## The seat's first working gun that is no bomb and no probe.
static func other_gun(ship: Node, seat: String) -> String:
	for i in ship.types.size():
		var w: String = str(Defs.MODULES[ship.types[i]].get("weapon", ""))
		if w != "" and ship.hp[i] > 0.0 and not Defs.WEAPONS[w].has("turns") and effect(w) != "hack" and ControlLinks.gun_seat(ship, i, ship.control_guns) == seat:
			return w
	return "laser"


## The bomb this seat has loaded, or "".
static func loaded_bomb(ship: Node, seat: String) -> String:
	for i in ship.types.size():
		var w: String = str(Defs.MODULES[ship.types[i]].get("weapon", ""))
		if w != "" and Defs.WEAPONS.get(w, {}).has("turns") and ship.hp[i] > 0.0 and ship.is_online(i) \
				and i < ship.charges.size() and ship.charges[i] >= 1.0 and ControlLinks.gun_seat(ship, i, ship.control_guns) == seat:
			return w
	return ""


## Seconds-to-ready does not matter for a probe or a bomb (13 s): the seat's other guns never
## wait for it. A seat with nothing but probes switches on (or throws) when
## the ship's other guns are loaded, so the part goes dark as their volley lands.
## bombs = false: they stay loaded this time, the seat's other guns decide.
static func seat_ready(ship: Node, seat: String, bombs := true) -> bool:
	var probe := 0.0
	var bomb := -1.0
	var own := -1.0
	var others := -1.0
	for i in ship.types.size():
		var w: String = str(Defs.MODULES[ship.types[i]].get("weapon", ""))
		if w == "" or ship.hp[i] <= 0.0 or not ship.is_online(i):
			continue
		var c: float = ship.charges[i] if i < ship.charges.size() else 1.0
		var mine: bool = ControlLinks.gun_seat(ship, i, ship.control_guns) == seat
		if effect(w) == "hack":
			if mine:
				probe = maxf(probe, c)
		elif mine and Defs.WEAPONS[w].has("turns"):
			bomb = maxf(bomb, c)
		elif mine:
			own = c if own < 0.0 else minf(own, c)
		elif float(Defs.WEAPONS[w].damage) > 0.0:
			others = maxf(others, c)
	if not bombs:
		return own >= 1.0
	if own >= 0.0 or bomb >= 0.0:
		return own >= 1.0 or bomb >= 1.0
	return probe >= 1.0 and (others < 0.0 or others >= 0.95)


## Parts a ship boards with.
static func can_board(ship: Node) -> bool:
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and (Defs.family(ship.types[i]) in ["pod", "teleporter"] or ship.types[i] in ["teleporter_l", "dock_spike"]):
			return true
	return false


## Our crew are aboard that ship, or stand ready to go (a loaded pod, or a
## human off their seat on a ship that can board).
static func boarding(ship: Node, target: Node, arena: Node) -> bool:
	if ship.pod_loaded:
		return true
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != ship.team or float(c.get("dead", 0.0)) > 0.0:
			continue
		if c.walk == target.ship_id or (c.walk == ship.ship_id and can_board(ship)):
			return true
	return false


## Keep the shot for later? The stun EMP of a ship that boards, and everything
## that hurts while bots of its team are aboard that enemy: they would die with
## it (soak 24 Dec: two did, 7 s after they landed).
static func holds(ship: Node, weapon: String, target: Node, arena: Node) -> bool:
	if BotBoard.aboard_of(arena, ship.team, target) and not effect(weapon) in ["hook", "tractor"]:
		return true
	return Defs.WEAPONS.get(weapon, {}).get("stun", false) and can_board(ship) and not boarding(ship, target, arena)


## True when every working gun aboard only switches things off.
static func breaks_nothing(ship: Node) -> bool:
	var any := false
	for i in ship.types.size():
		var md: Dictionary = Defs.MODULES[ship.types[i]]
		if ship.hp[i] <= 0.0 or not md.has("weapon") or Defs.family(ship.types[i]) == "pd":
			continue
		if effect(md.weapon) in ["ion", "emp"]:
			any = true
		elif float(Defs.WEAPONS[md.weapon].damage) > 0.0:
			return false
	return any


## A friend close by whose guns do break things.
static func has_friend(ship: Node, arena: Node) -> bool:
	for id in arena.ships:
		var s = arena.ships[id]
		if s != ship and s.team == ship.team and s.alive and not s.stowed and arena.same_space(s, ship) \
				and s.global_position.distance_to(ship.global_position) < FRIEND_RANGE \
				and not breaks_nothing(s) and BotBrain.firepower(s) > 0.0:
			return true
	return false

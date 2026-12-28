class_name BotBoard
extends RefCounted
## Bots that board (vision 24 Dec, specs/bot-boarding-plan.md). A boarder is
## one of its ship's own gun bots: its station stays empty until it is back.
## Aboard the enemy it is a crew record like a person's, marked "bot":
## [ship, station], so doors, locks, fire, air, the watch drone, pistols, the
## ALARM and the taking of a ship treat it as a person. It has no levels and
## never wakes at a station: dead means its seat waits for the medbay.
## It knows the ship's layout, never where people are. The host thinks.
## All numbers are knobs; G: bots "should be leagues worse than a player".

const FIRST_ID := 700000        # crew ids of boarders: no player ever has one
static var HP := 60.0
static var DAMAGE := 10.0
static var HITS := 0.85         # share of its shots that land
static var GAP := 1.0           # s between shots
static var AIM := 0.7           # s before the first one at somebody new
static var PACE := 0.8          # of a person's walk
static var BREAKS := 0.5        # of a person's sabotage
const STANDS := 0.58             # m its body floats over the floor, as at a seat
const REMEMBERS := 3.0          # s it goes for where it last saw somebody
const RETHINK := 0.5
const PATIENCE := 90.0          # s aboard with nothing begun
const WEAK := 20.0              # health it leaves at, with nobody in sight
const HOME_REACH := 250.0       # m to its own ship, or it stays and fights


static func is_bot(arena: Node, peer: int) -> bool:
	return arena.crew.get(peer, {}).has("bot")


## People in a list of crew: boarders of a bot ship are none.
static func person(c: Dictionary) -> bool:
	return not c.has("bot")


## Is the bot of this station away boarding? Every peer.
static func away(arena: Node, s: Node, seat: String) -> bool:
	for p in arena.crew:
		var b = arena.crew[p].get("bot")
		if b != null and b[0] == s.ship_id and b[1] == seat and float(arena.crew[p].get("dead", 0.0)) <= 0.0:
			return true
	return false


## Are bots of this team aboard `on`, or in a pod on the way? Not for longer
## than their friends' patience.
const HOLD_FIRE := 45.0   # s
static func aboard_of(arena: Node, team: int, on: Node) -> bool:
	if on == null or arena.bot_minds.is_empty():
		return false
	for p in arena.bot_minds:
		var c: Dictionary = arena.crew.get(p, {})
		if c.has("bot") and c.team == team and float(arena.bot_minds[p].aboard) < HOLD_FIRE and (int(c.get("walk", 0)) == on.ship_id or c.has("pod") and int(arena.bot_minds[p].get("on", 0)) == on.ship_id):
			return true
	return false


## Host: the bot of `seat` on `home` becomes a boarder (nowhere yet).
static func make(arena: Node, home: Node, seat: String) -> int:
	var id := FIRST_ID
	while arena.crew.has(id):
		id += 1
	arena.crew[id] = {"team": home.team, "ship": 0, "seat": "", "walk": 0, "hp": HP * arena.drone_health(home, seat) / Defs.DRONE_HP,
		"dead": 0.0, "carry": 0, "item": {}, "race": "human", "bot": [home.ship_id, seat]}
	arena.bot_minds[id] = mind()
	return id


static func mind() -> Dictionary:
	return {"path": [], "wait": 0.0, "think": 0.0, "see": 0.0, "shot": 0.0, "foe": null, "aboard": 0.0, "begun": false, "leave": "", "last": null, "skip": []}


## Host: it died (arena._kill). The record goes at the next step: whoever
## killed it may be walking through the crew list now.
static func died(arena: Node, peer: int) -> void:
	var c: Dictionary = arena.crew[peer]
	if arena.avatar_pos.has(peer):
		arena.bay_drone_gone.rpc(arena.avatar_pos[peer][0], arena.avatar_pos[peer][1])
	c.dead = 1.0
	c.hp = 0.0
	c.ship = 0
	c.seat = ""
	c.walk = 0
	for k in ["pod", "eva", "stun", "capture", "drone_told"]:
		c.erase(k)
	arena.evas.erase(peer)
	arena.avatar_pos.erase(peer)
	arena._captures.erase(peer)
	var home = arena.ships.get(c.bot[0])
	if home != null and home.alive:
		_gone(arena, home, c.bot[1])


## Its station stands empty for good; the hand is missed till the ship docks.
static func _gone(arena: Node, home: Node, seat: String) -> void:
	if seat == HAND:
		home.set_meta("hand_lost", true)
	else:
		arena.drone_down(home, seat)


static func _forget(arena: Node, peer: int) -> void:
	var m: Dictionary = arena.bot_minds.get(peer, {})
	if float(m.get("aboard", 0.0)) > 0.0:
		var c: Dictionary = arena.crew.get(peer, {})
		arena.log_event("bot_boarding_over", {"secs": snappedf(m.aboard, 0.1), "why": "dead" if float(c.get("hp", 0.0)) <= 0.0 else m.leave if m.leave != "" else "took it", "broke": m.has("done")})
	arena.bot_minds.erase(peer)
	arena._pistol_cd.erase(peer)
	arena.crew.erase(peer)
	arena._crew_dirty = true


static func step(arena: Node, delta: float) -> void:
	for id: int in arena.bot_minds.keys():
		var c = arena.crew.get(id)
		if c == null or float(c.dead) > 0.0:
			_forget(arena, id)
			continue
		if arena._pods.has(id):
			_steer(arena, id, arena.bot_minds[id])
			continue
		if c.get("eva", false):
			_fly(arena, id, c, arena.bot_minds[id], delta)
			continue
		var s = arena.ships.get(c.walk)
		if s != null and s.ship_id == c.bot[0] and s.team == c.team and arena.avatar_pos.has(id):
			_back(arena, id, c, s)
			continue
		if s != null and s.alive and s.team == c.team:
			_joins(arena, c, s)
			_forget(arena, id)
			continue
		if s != null and arena.avatar_pos.has(id) and arena.person_stun(id) <= 0.0:
			_aboard(arena, id, c, s, arena.bot_minds[id], delta)


## The ship is its team's now: the boarder is the pilot, as a bot of that ship.
static func took(arena: Node, peer: int, s: Node) -> void:
	var c: Dictionary = arena.crew[peer]
	var home = arena.ships.get(c.bot[0])
	if home != null and home.alive:
		_gone(arena, home, c.bot[1])   # its old station gets a new one
	_sits(s, "helm")
	c.dead = 1.0
	c.walk = 0
	arena.avatar_pos.erase(peer)


## The other one of the party, once the ship is theirs: it takes a gun there.
static func _joins(arena: Node, c: Dictionary, s: Node) -> void:
	var home = arena.ships.get(c.bot[0])
	if home != null and home.alive:
		_gone(arena, home, c.bot[1])
	for seat: String in s.seats():
		if seat.begins_with("gun") and s.drones_down.has(seat):
			_sits(s, seat)
			return


static func _sits(s: Node, seat: String) -> void:
	var down: PackedStringArray = s.drones_down.duplicate()
	if down.has(seat):
		down.remove_at(down.find(seat))
	s.drones_down = down


static func _aboard(arena: Node, id: int, c: Dictionary, s: Node, m: Dictionary, delta: float) -> void:
	var a: Array = arena.avatar_pos[id]
	var d := {"at": a[1], "yaw": a[2], "pace": ShipInterior.walk_speed(s, a[1]) * PACE, "job": ""}
	m.aboard += delta
	m.think -= delta
	m.wait -= delta
	m.shot -= delta
	if not _fight(arena, id, c, s, d, m, delta):
		_go(arena, id, c, s, d, m, delta)
	if arena.avatar_pos.has(id):
		arena.avatar_pos[id] = [s.ship_id, d.at, d.yaw, d.job]


## Everybody it can see from `at`: [key, place], nearest first. Never read for
## anything else, so it knows of nobody behind a wall or a closed door.
static func seen(arena: Node, c: Dictionary, s: Node, at: Vector3) -> Array:
	var out := []
	var look := func(key: Array, there: Vector3) -> void:
		if ShipInterior.tile_of(there).y == ShipInterior.tile_of(at).y and there.distance_to(at) <= Defs.PISTOL_RANGE and ShipInterior.line_of_sight(s, at, there):
			out.append([key, there])
	for p in arena.crew:
		var o: Dictionary = arena.crew[p]
		if o.team == c.team or float(o.get("dead", 0.0)) > 0.0 or o.get("covered", false):
			continue
		if int(o.get("walk", 0)) == s.ship_id and arena.avatar_pos.has(p):
			look.call(["person", p], arena.avatar_pos[p][1])
		elif int(o.get("ship", 0)) == s.ship_id and str(o.get("seat", "")) != "":
			look.call(["person", p], ShipInterior.tile_center(ShipInterior.seat_tile(s, o.seat)))
	if s.team != c.team:
		for seat: String in arena.drone_seats(s):
			look.call(["bot", seat], BotFix.spot(s, seat))
		for i in s.house_drones:
			if not OutDrones.is_out(s.house_drones[i].kind):
				look.call(["drone", i], s.house_drones[i].at)
	out.sort_custom(func(x, y): return (x[1] as Vector3).distance_to(at) < (y[1] as Vector3).distance_to(at))
	return out


## An enemy in sight comes before everything else: it stands and shoots.
static func _fight(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	var foes := seen(arena, c, s, d.at)
	if foes.is_empty():
		m.see = 0.0
		m.foe = null
		return false
	var foe: Array = foes[0]
	for f in foes:
		if f[0] == m.foe:
			foe = f   # stays on the one it aims at
	if foe[0] != m.foe:
		m.foe = foe[0]
		m.see = 0.0
	m.see += delta
	m.last = [foe[1], m.aboard + REMEMBERS]
	m.path = []
	d.yaw = atan2(d.at.x - foe[1].x, d.at.z - foe[1].z)
	if m.see >= AIM and m.shot <= 0.0:
		m.shot = GAP
		arena.boarder_shoots(id, s, foe)
	return true


static func _go(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	if m.last != null and m.aboard < float(m.last[1]):
		if (d.at as Vector3).distance_to(m.last[0]) > 1.0:
			if m.path.is_empty() and m.think <= 0.0:
				m.think = RETHINK
				var there := ShipInterior.tile_of(m.last[0])
				_way(s, d, m, func(_p, t): return t == there)
			if _walk(arena, c, s, d, m, delta):
				return
		m.last = null
	elif m.last != null:
		m.last = null
		m.path = []
	if m.leave == "":
		m.leave = _enough(arena, id, c, s, m)
		if m.leave != "":
			m.path = []
			arena._stop_capture(id, "", "the enemy left your %s. It is still yours")
			arena.log_event("bot_boarder_leaves", {"ship": s.display_name(), "why": m.leave})
	var goal := ShipInterior.seat_tile(s, "helm")
	var at_goal: bool = ShipInterior.tile_of(d.at) == goal
	var prize := _prize(s, m)
	if m.leave != "":
		if _out(arena, id, c, s, d, m, delta):
			return
	elif prize >= 0 and ShipInterior.in_reach(s, d.at, prize):
		m.path = []
		m.begun = true
		_break(arena, s, d, prize, delta)
		if s.hp[prize] <= 0.0:
			arena.log_event("bot_broke_room", {"ship": s.display_name(), "team": s.team, "part": s.types[prize], "after": snappedf(m.aboard, 0.1)})
		return
	elif at_goal and m.path.is_empty():
		_at_helm(arena, id, c, s, d, m, delta)
		return
	if m.path.is_empty() and m.think <= 0.0:
		m.think = RETHINK
		if prize < 0 or not _way(s, d, m, func(p, _t): return ShipInterior.in_reach(s, p, prize)):
			if prize >= 0:
				m.skip.append(prize)
				m.erase("prize")
			_way(s, d, m, func(_p, t): return t == goal)
	if not _walk(arena, c, s, d, m, delta) and m.path.is_empty():
		_sabotage(arena, s, d, m, delta)   # no way on: what stands beside it


## The one room it came for: the ship's shield generator, or its biggest gun
## where none works (vision 24 Dec). Never the reactor: a ship without one is
## dead. -1 = that is done, or no such room can be reached.
static func _prize(s: Node, m: Dictionary) -> int:
	if m.has("prize"):
		if s.hp[m.prize] > 0.0:
			return m.prize
		m.erase("prize")   # that room is broken: its work is done
		m["done"] = true
	if m.has("done"):
		return -1
	for fam in ["shield", "gun"]:
		var best := -1
		for i in s.types.size():
			var fits: bool = Defs.family(s.types[i]) == "shield" if fam == "shield" else s.seat_of[i].begins_with("gun") and Defs.MODULES[s.types[i]].has("weapon")
			if fits and s.hp[i] > 0.0 and not s.ghost[i] and not i in m.skip and (best < 0 or s.max_hp[i] > s.max_hp[best]):
				best = i
		if best >= 0:
			m["prize"] = best
			return best
	return -1


static func _way(s: Node, d: Dictionary, m: Dictionary, good: Callable) -> bool:
	var w = BayDrones.way(s, d.at, good)
	m.path = w if w != null else []
	return w != null


## One step along its path; a closed door is broken like a person breaks it.
static func _walk(arena: Node, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	if m.path.is_empty():
		return false
	var here := ShipInterior.tile_of(d.at)
	var next := ShipInterior.tile_of(BayDrones._pos(m.path[0]))
	if not Hulk.ours(s, c.team) and ShipInterior.door_blocks(s, here, next):
		var k := ShipInterior.door_key(here, next)
		var mid := ShipInterior.door_mid(k)
		d.yaw = atan2(d.at.x - mid.x, d.at.z - mid.z)
		arena._work_door(c, s, k, d.at, delta)
		d.job = "sabotage|BREAKING A DOOR|%.2f" % float(arena._door_hurt.get([s.ship_id, k], 1.0))
		return true
	return BayDrones._walk(s, d, m, delta)


## In the cockpit or bridge: nobody living aboard, then it takes the ship;
## else it breaks the place (vision's call 1: at half a person's speed).
static func _at_helm(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	if s.team == c.team:
		return
	if arena._captures.has(id):
		m.begun = true
		return
	if arena._captures.values().any(func(k): return int(k.ship) == s.ship_id):
		return   # the other one takes it: this one watches the door
	if arena.capture_block(s, c.team) == "" and not arena.team_out(s.team):
		arena._start_capture(id, s)
		m.begun = arena._captures.has(id)
		return
	if arena.crew_aboard_of(s) == 0 and arena.drone_seats(s).is_empty() and BayDrones.guards(s) == 0:
		return   # its bots leave this very moment
	m.begun = true
	var i := Hulk.brain(s)
	if i >= 0 and s.hp[i] > 0.0:
		_break(arena, s, d, i, delta)
		if s.hp[i] <= 0.0:
			arena.log_event("bot_broke_helm", {"ship": s.display_name(), "team": s.team, "after": snappedf(m.aboard, 0.1)})


static func _sabotage(arena: Node, s: Node, d: Dictionary, _m: Dictionary, delta: float) -> void:
	for i in s.types.size():
		if s.hp[i] > 0.0 and (Defs.family(s.types[i]) == "shield" or Defs.MODULES[s.types[i]].has("weapon")) and ShipInterior.in_reach(s, d.at, i):
			_break(arena, s, d, i, delta)
			return


static func _break(arena: Node, s: Node, d: Dictionary, i: int, delta: float) -> void:
	s.damage_module(i, Defs.SABOTAGE_RATE * BREAKS * delta, 0.0, arena)
	d.job = "sabotage|BREAKING THE %s|%.2f" % [ShipInterior.part_name(s.types[i]), clampf(1.0 - s.hp[i] / maxf(s.max_hp[i], 1.0), 0.0, 1.0)]


## Why it goes home now, "" = it stays. Without its own ship near there is
## nothing to go back to: it fights on.
static func _enough(arena: Node, id: int, c: Dictionary, s: Node, m: Dictionary) -> String:
	var home = arena.ships.get(c.bot[0])
	if m.has("shut_in") or home == null or not home.alive or home.team != c.team or not arena.same_space(home, s) or home.global_position.distance_to(s.global_position) > HOME_REACH:
		return ""
	if c.hp < WEAK and not arena._captures.has(id):
		return "hurt"
	if m.has("done") and not arena._captures.has(id) and arena.capture_block(s, c.team) != "":
		return "done"
	if m.aboard > PATIENCE and not m.begun:
		return "too long"
	if arena.galaxy and arena.galaxy.jumping.has(s.ship_id):
		return "the ship jumps"
	return ""


## To the nearest hatch and out. False = there is no way out.
static func _out(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	var k = Eva.hatch_here(s, d.at)
	if k != null and m.path.is_empty():
		c["hatch_at"] = [s.ship_id, k, arena._time]
		arena.board_heard.rpc("eva_out", s.ship_id, d.at, id, 0.0)
		arena.eva_start(id, Eva.hatch_outside(s, k), s.velocity, s)
		return true
	if m.path.is_empty() and m.think <= 0.0:
		m.think = RETHINK
		if not _way(s, d, m, func(p, _t): return Eva.hatch_here(s, p) != null):
			m.leave = ""
			m["shut_in"] = true   # it goes on with what it came for
			return false
	_walk(arena, c, s, d, m, delta)
	return true


# --- Off to board (step 2): when, the walk to the pod, the flight ---------------------

static var FIRST := 900.0       # s of a match without any (vision 24 Dec: the first quarter hour)
static var FOUGHT := 20.0       # s against this enemy: never the opening
const FOUGHT_THIN := 8.0        # ... against one with few stations: it would not last 20 s
const PAUSE := 15.0             # s without an enemy after which a fight is over
const CLEAR := 3.0              # s without a working shield in the pod's way
const NEAR := 200.0             # m
const SLOWED := 0.4             # working share of its thrust
const HULL := 0.5               # of its own ship, or everybody is needed
const LOOK := 0.5               # s between two looks
const LOAD_AFTER := 8.0         # s of a fight before they carry a battery to the pod
const SHIPS := ["Wasp", "Siege Barge", "Vanguard"]   # Citadel later: a base breaker, it has other work
static var TALLY := "--board-why" in OS.get_cmdline_user_args()   # dev: counts why nobody goes
static var tally := {}
const HAND := "hand"            # the second boarder: aboard beside the crew, without a station
## Bot teams stay as they are, crewed by NPCs (vision, specs/no-automation.md, 4).
## false = no pairs and no trips.
static var PARTIES := true
const PAIRS := ["Wasp", "Siege Barge"]   # bot teams' ships with a hand; they board in twos or not at all
const ALONE := 2                # a single boarder goes only to a ship with this many stations at work
static var EVERY := 720.0       # s between two tries of a team
const YOUNG := 600.0            # s a team's only ship is left alone
static var ANY := false         # tests: no wait, and a whole target will do


## Host, per ship: does its crew send somebody across?
static func plan(arena: Node, s: Node, delta: float) -> void:
	var t: float = float(s.get_meta("board_look", 0.0)) - delta
	if t > 0.0:
		s.set_meta("board_look", t)
		return
	s.set_meta("board_look", LOOK)
	if not s.alive or not s.types.has("pod") or s.design.get("base", false) or FieldPost.is_post(s) or CrewDrones.on(s) or s.has_meta("bots_sit") \
			or arena.tutorial != null or arena._team_has_humans(s.team):
		return
	if s.has_meta("hand_lost") and arena.economy != null and arena.economy.docked_base(s) != null:
		s.remove_meta("hand_lost")
	var on = pick(arena, s)
	var fight: Array = s.get_meta("board_fight", [0, 0.0, 0.0])   # whom, how long, how long without a shield in the way
	s.set_meta("keeps_pods", _pair(s))
	if on == null or not _target(arena, s, on):
		# One enemy is gone: the fight goes on with the next one.
		if float(fight[1]) > 0.0 and arena._time - float(s.get_meta("board_foe_at", -INF)) > PAUSE:
			s.set_meta("board_fight", [0, 0.0, 0.0])
		return
	s.set_meta("board_foe_at", arena._time)
	if fight[0] != on.ship_id:   # the fight goes on, only the way for the pod is looked at anew
		fight = [on.ship_id, fight[1], 0.0]
	var bay := _bay(arena, s)
	var from: Vector3 = s.global_transform * s.cell_pos(bay) if bay >= 0 else s.global_position
	var bare: bool = on.shield_blocks(from, on.global_position, Defs.POD_SHIELD_PASS).is_empty()
	fight = [fight[0], fight[1] + LOOK, fight[2] + LOOK if bare else 0.0]
	s.set_meta("board_fight", fight)
	if bay < 0 or not s.bot_out.is_empty() or not ready(arena, s, on, fight):
		return
	var seat := _who(arena, s)
	if seat == "":
		return
	var m := {"path": [], "think": 0.0, "wait": 0.0, "goal": "board", "bay": bay, "on": on.ship_id, "until": arena._time + 15.0}
	var way = BayDrones.way(s, BotFix.spot(s, seat), func(_p, q): return bay in ShipInterior.tiles(s).get(q, []))
	if way == null:
		return
	m.path = way
	var minds: Dictionary = s.get_meta("bot_fix", {})
	minds[seat] = m
	s.set_meta("bot_fix", minds)
	var out: Dictionary = s.bot_out.duplicate(true)
	out[seat] = {"at": BotFix.spot(s, seat), "yaw": 0.0, "job": ""}
	s.bot_out = out
	arena.log_event("bot_board_go", {"ship": s.display_name(), "on": on.display_name(), "seat": seat, "why": open_to(arena, on)})


## Whom to board: of the enemies a pod reaches that are open, the one with the
## fewest stations at work, then the one shot at last; else whom it fights. It
## changes only for a ship with fewer.
static func pick(arena: Node, s: Node) -> Node:
	var best = arena.ships.get(s.target_id)
	var fight: Array = s.get_meta("board_fight", [0, 0.0, 0.0])
	if float(fight[1]) < FOUGHT:
		return best
	var had = arena.ships.get(fight[0])
	if had != null and _target(arena, s, had):
		best = had
	if best != null and (not _target(arena, s, best) or open_to(arena, best) == ""):
		best = arena.ships.get(s.target_id)
	for o in arena.ships.values():
		if o == best or not _target(arena, s, o) or o.global_position.distance_to(s.global_position) > NEAR or open_to(arena, o) == "":
			continue
		if best == null or not _target(arena, s, best) or open_to(arena, best) == "" or stations(arena, o) < stations(arena, best) \
				or stations(arena, o) == stations(arena, best) and best != had and o.last_hit > best.last_hit:
			best = o
	return best


## A shuttle is no ship to board: it is shot apart before a pod is across.
static func big(design: Dictionary) -> bool:
	return not design.get("class", "") in ["Shuttle", DesignLib.CLASS_BELOW]


## Host, a bot team's boarding ship and where it goes (MatchRules._bot_decide):
## in a match nobody comes to it, so once the team may try again it goes for a
## miner or a lone warship, first in this system, else where the nearest enemy
## mines. {} = no trip now.
const TRIP := 300.0         # s of looking there before it gives up; the next one waits half as long as after a landing
const WAY := 480.0          # s the way there takes: it sets out so much earlier
const SHUTTLE_NEAR := 350.0 # m: on the way it fights a shuttle only this close
const CLOSE_IN := 800.0     # m: the fight begins; farther off it cruises up. With a target
                            # it burns in at 10 m/s, under fire all the way (soak 24 Dec: two were lost so)
const PEST := 40.0          # s with one shuttle, then it flies on ...
const PEST_OFF := 90.0      # ... and looks at none for so long
const THERE := 15000.0      # m from the enemy's base: the search begins
const SEARCH_OUT := 1200.0  # m from the enemy's base: its miners are there, its guns are not
static func trip(arena: Node, s: Node, rules: Node) -> Dictionary:
	if not _pair(s) or s.has_meta("hand_lost") or rules.clock < FIRST - WAY or arena._team_has_humans(s.team) or s.rest_fraction() < 0.7 \
			or arena._time - float(arena.get_meta("board_try", {}).get(s.team, -INF)) < EVERY - WAY or rules._raids.get(s.team, {}).get("go", false):
		s.remove_meta("board_trip")
		s.remove_meta("board_there")
		return {}
	var since: float = s.get_meta("board_trip", arena._time)
	s.set_meta("board_trip", since)
	if arena._time - since > TRIP + WAY * 2.0 or arena._time - float(s.get_meta("board_there", arena._time)) > TRIP:
		s.remove_meta("board_trip")
		var tries: Dictionary = arena.get_meta("board_try", {})
		tries[s.team] = arena._time - EVERY * 0.5
		arena.set_meta("board_try", tries)
		return {}
	var gal: Node = rules.galaxy
	var here: int = gal.ship_system(s)
	# One shuttle must not hold it up for the whole trip.
	var foe = arena.ships.get(s.target_id)
	if foe != null and foe.team < 4 and (foe.design.get("base", false) or _at_home(arena, foe)):
		s.target_id = 0
	elif foe != null and foe.alive and foe.team != s.team and not big(foe.design):
		if not s.has_meta("board_pest"):
			s.set_meta("board_pest", arena._time)
		elif arena._time - float(s.get_meta("board_pest")) > PEST:
			s.set_meta("board_pest_off", arena._time + PEST_OFF)
			s.target_id = 0
	else:
		s.remove_meta("board_pest")
	var prey: Node = null
	for id in gal.contacts.get(s.team, []):
		var e = arena.ships.get(id)
		if e == null or not e.alive or e.team >= 4 or not big(e.design) or rules.is_base(e) or gal.ship_system(e) != here or _spared(arena, e) or _shot_down(e) or _nobody(arena, e):
			continue
		if _at_home(arena, e) or rules._outmatched(s, e):
			continue
		if prey == null or stations(arena, e) < stations(arena, prey) or stations(arena, e) == stations(arena, prey) and s.global_position.distance_to(e.global_position) < s.global_position.distance_to(prey.global_position):
			prey = e
	if prey != null:
		var far: float = s.global_position.distance_to(prey.global_position)
		if far < CLOSE_IN and s.target_id != prey.ship_id:
			s.target_id = prey.ship_id
			s.target_module = -1
		elif far > CLOSE_IN * 1.5 and s.target_id == prey.ship_id:
			s.target_id = 0
		return {"goal": "hunt", "dest": prey.global_position, "sys": here}
	var best: Node = null
	var hops := 99
	for t in rules.teams:
		var b = rules.home_base(t) if t != s.team and not rules.out.has(t) else null
		if b != null and gal.route(here, gal.ship_system(b)).size() < hops:
			hops = gal.route(here, gal.ship_system(b)).size()
			best = b
	if best == null:
		return {}
	if hops == 0 and not s.has_meta("board_there") and s.global_position.distance_to(best.global_position) < THERE:
		s.set_meta("board_there", arena._time)
	# Round the base, a new side every 40 s.
	var a: float = floorf((arena._time - since) / 40.0) * 2.4 + s.ship_id
	return {"goal": "hunt", "dest": gal.inside(gal.ship_system(best), best.global_position + Vector3(cos(a), 0.0, sin(a)) * (best.radius + SEARCH_OUT)), "sys": gal.ship_system(best)}


## Under the guns of its own base: whoever follows it there is shot down.
static func _at_home(arena: Node, e: Node) -> bool:
	var rules: Node = arena.match_rules
	var b = rules.home_base(e.team) if rules != null and e.team < 4 else null
	return b != null and arena.same_system(b, e) and b.global_position.distance_to(e.global_position) < b.radius + rules.HOME_GUNS


## May a ship on such a trip fight this one? (Bot._target)
static func trip_fights(arena: Node, s: Node, foe: Node) -> bool:
	if foe.design.get("base", false) or _at_home(arena, foe):
		return false
	if big(foe.design):
		return s.global_position.distance_to(foe.global_position) < CLOSE_IN
	return arena._time > float(s.get_meta("board_pest_off", 0.0)) and s.global_position.distance_to(foe.global_position) < SHUTTLE_NEAR


## Its stations with somebody at work: what fires and steers is seen from
## outside. Never how many people are aboard, or where: a ship of people counts
## with every station it has, or a lone player would always be the one they
## pick (vision, 24 Dec).
static func stations(arena: Node, o: Node) -> int:
	if CrewDrones.on(o):
		return o.seats().size()
	return Array(o.seats()).filter(func(q): return arena.seat_taken(o.ship_id, q) or arena.bot_at(o, q)).size()


## A team that has only this ship, and not for long: nobody boards it.
static func _spared(arena: Node, o: Node) -> bool:
	if arena._time - float(o.get_meta("seen_first", 0.0)) > YOUNG:
		return false
	return arena.ships.values().filter(func(q): return q.alive and q.team == o.team and not q.design.get("base", false) and not FieldPost.is_post(q)).size() <= 1


static func _pair(s: Node) -> bool:
	return PARTIES and s.design_name in PAIRS


## The pod bays that work, have their Command Points and a pod with a charge.
static func _full(arena: Node, s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return s.pod_ready(i) and s.is_online(i) and s.pod_back(i, arena._time))


static func _target(arena: Node, s: Node, on: Node) -> bool:
	return on.alive and on.team != s.team and (ANY or big(on.design)) and not on.design.get("base", false) and not FieldPost.is_post(on) and arena.same_space(s, on) \
		and not Cloak.hides(on, s.team) and on.global_position.distance_to(s.global_position) < Defs.FIGHT_RANGE and not on.cruise and not _nobody(arena, on)


## A ship of people with none of them aboard, standing somewhere: no prey.
static func _nobody(arena: Node, o: Node) -> bool:
	if arena.team_out(o.team):
		return true   # free for people to take by hand, never for bots (vision, 25 Dec)
	return CrewDrones.on(o) and arena.crew_aboard_of(o) == 0 and CrewDrones.alive(o) == 0


## The pod bay its gunner goes to: one with a pod, else any that works and has
## its Command Points, -1 = none.
static func _bay(arena: Node, s: Node) -> int:
	var full := _full(arena, s)
	if not full.is_empty():
		return full[0]
	for i in s.types.size():
		if s.types[i] == "pod" and s.hp[i] > 0.0 and s.is_online(i):
			return i
	return -1


## Slowed, held, or a shield it had is gone: "" = none of it, no boarding.
static func open_to(arena: Node, on: Node) -> String:
	var had := 0
	var works := 0
	for i in on.types.size():
		if Defs.family(on.types[i]) == "thruster":
			had += 1
			works += int(on.hp[i] > 0.0)
	if had > 0 and works < had * SLOWED:
		return "slowed"
	if ShipSystems.held_by(on, arena) != "":
		return "held"
	for a in on.shield_mods.size():
		if on.hp[on.shield_mods[a]] <= 0.0 or on.shield_arc_hp[a] <= 1.0:
			return "no shield"
	return "tests" if ANY else ""


static func ready(arena: Node, s: Node, on: Node, fight: Array) -> bool:
	var why := why_not(arena, s, on, fight)
	if TALLY:
		tally[why] = int(tally.get(why, 0)) + 1
	return why == ""


## What still speaks against sending somebody, "" = nothing.
static func why_not(arena: Node, s: Node, on: Node, fight: Array) -> String:
	var clock: float = arena.match_rules.clock if arena.match_rules else arena._time
	if not ANY and (clock < FIRST or fight[1] < (FOUGHT_THIN if stations(arena, on) <= ALONE else FOUGHT) or not s.design_name in SHIPS):
		return "too early" if clock < FIRST else "the fight is young" if s.design_name in SHIPS else "no boarding ship"
	if arena._time - float(arena.get_meta("board_try", {}).get(s.team, -INF)) < EVERY and not ANY:
		return "the team tried not long ago"
	if _full(arena, s).size() < (2 if _pair(s) else 1):
		return "pod not ready"
	if _pair(s) and s.has_meta("hand_lost"):
		return "the second hand is dead"
	if not ANY and (_spared(arena, on) or not _pair(s) and stations(arena, on) > ALONE):
		return "their only ship, new" if _spared(arena, on) else "too many stations for one"
	if s.rest_fraction() < HULL or s.get_meta("bot_flee", false):
		return "hurt or fleeing"
	if s.jump_charge > 0.0:
		return "it jumps"
	if open_to(arena, on) == "":
		return "the enemy is whole"
	if fight[2] < CLEAR:
		return "a shield in the way"
	if _shot_down(on):
		return "point defence"
	if _boarded(arena, s, on):
		return "boarded itself"
	if s.global_position.distance_to(on.global_position) > NEAR:
		return "too far"
	if not _way_free(arena, s, on):
		return "way not free"
	# One party at a time.
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != s.team or float(c.get("dead", 0.0)) > 0.0:
			continue
		if c.has("pod") or c.get("capture", {}).get("ship", 0) == on.ship_id or c.has("bot") and c.get("eva", false):
			return "one is on the way"
		if int(c.get("walk", 0)) == on.ship_id:
			return "enough aboard"
	return ""


## Somebody is aboard s or on the way: its gunner stays and defends (two Wasps
## sent theirs at each other in the same second and swapped ships).
static func _boarded(arena: Node, s: Node, on: Node) -> bool:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != s.team and float(c.get("dead", 0.0)) <= 0.0 \
				and (int(c.get("walk", 0)) == s.ship_id or int(arena.bot_minds.get(p, {}).get("on", 0)) == s.ship_id):
			return true
	return on.get_meta("bot_fix", {}).values().any(func(m): return m.get("goal", "") == "board" and int(m.get("on", 0)) == s.ship_id)


## Its point defence still works: a pod never gets through that.
static func _shot_down(on: Node) -> bool:
	for i in on.types.size():
		if Defs.family(on.types[i]) == "pd" and on.hp[i] > 0.0 and on.is_online(i):
			return true
	return false


## No rock and no other ship between them.
static func _way_free(arena: Node, s: Node, on: Node) -> bool:
	var a: Vector3 = s.global_position
	var b: Vector3 = on.global_position
	for rk in arena.rocks_near(a, int(s.system)):
		if Geometry3D.get_closest_point_to_segment(rk[0], a, b).distance_to(rk[0]) < rk[1] + 6.0:
			return false
	for o in arena.ships.values():
		if o != s and o != on and o.alive and arena.same_space(o, s) and Geometry3D.get_closest_point_to_segment(o.global_position, a, b).distance_to(o.global_position) < o.radius + 6.0:
			return false
	return true


## Who goes: a healthy gun bot at its station, never the pilot.
static func _who(arena: Node, s: Node) -> String:
	var best := ""
	var most := Defs.DRONE_HP * 0.7
	for seat: String in arena.drone_seats(s):
		if seat.begins_with("gun") and not s.bot_out.has(seat) and arena.drone_health(s, seat) > most:
			most = arena.drone_health(s, seat)
			best = seat
	return best


## BotFix: the bot of `seat` stands in the pod bay. True = it is gone.
static func board(arena: Node, s: Node, seat: String, m: Dictionary) -> bool:
	var on = arena.ships.get(m.on)
	var bay: int = m.bay
	if arena._time > m.until or on == null or not _target(arena, s, on) or not s.pod_ready(bay) or s.get_meta("bot_flee", false):
		m.goal = "home"   # the moment has passed
		return false
	var from: Vector3 = s.global_transform * s.cell_pos(bay)
	var there := _lead(from, on, s.velocity)
	if not on.shield_blocks(from, on.global_position, Defs.POD_SHIELD_PASS).is_empty() or from.distance_to(there) > NEAR * 1.2 or not _way_free(arena, s, on):
		return false   # it waits in the pod
	var id := make(arena, s, seat)
	arena.bot_minds[id]["on"] = on.ship_id
	Cloak.end(s, arena, "a boarding pod")
	arena._launch(id, arena.crew[id], s, bay, (there - from).normalized())
	var tries: Dictionary = arena.get_meta("board_try", {})
	tries[s.team] = arena._time
	arena.set_meta("board_try", tries)
	var more := _full(arena, s)
	if _pair(s) and not more.is_empty() and not s.has_meta("hand_lost"):   # the hand sat in the other pod
		var two := make(arena, s, HAND)
		arena.bot_minds[two]["on"] = on.ship_id
		from = s.global_transform * s.cell_pos(more[0])
		arena._launch(two, arena.crew[two], s, more[0], (_lead(from, on, s.velocity) - from).normalized())
	return true


## Where the enemy will be when the pod gets there.
static func _lead(from: Vector3, on: Node, _own: Vector3) -> Vector3:
	var at: Vector3 = on.global_position
	for k in 3:
		at = on.global_position + on.velocity * (from.distance_to(at) / Defs.POD_SPEED)
	return at


static func _steer(arena: Node, id: int, m: Dictionary) -> void:
	var on = arena.ships.get(int(m.get("on", 0)))
	if on != null and on.alive:
		var p: Dictionary = arena._pods[id]
		p.want = (_lead(p.pos, on, Vector3.ZERO) - (p.pos as Vector3)).normalized()


## Bots carry a battery to the pod once a fight lasts; a bot team's boarding
## ship has its pods ready before (Supply).
static func wants_load(s: Node) -> bool:
	return (not s.pod_loaded or not s.pods_out.is_empty()) and (s.get_meta("keeps_pods", false) or float(s.get_meta("board_fight", [0, 0.0, 0.0])[1]) >= LOAD_AFTER) and range(s.types.size()).any(func(i): return s.types[i] == "pod" and s.hp[i] > 0.0 and s.is_online(i))


## Outside in a suit, on its way to its own ship: round every hull, then in by
## the nearest hatch. Its own ship too far or gone: it drifts, like anybody.
static func _fly(arena: Node, id: int, c: Dictionary, m: Dictionary, _delta: float) -> void:
	var e = arena.evas.get(id)
	var home = arena.ships.get(c.bot[0])
	if e == null or home == null or not home.alive or home.team != c.team:
		return
	var goal := Vector3.INF
	var ways: Array = Eva.entries(arena, c.team, e.pos, 2000.0, int(e.get("sys", -1))).filter(func(w): return w.ship == home)
	if ways.is_empty():
		return
	goal = ways[0].pos
	if goal.distance_to(e.pos) <= Eva.ENTER_DIST * 0.9:
		arena.eva_enter_as(id)
		return
	var want: Vector3 = (goal - e.pos).normalized()
	for o in arena.ships.values():
		if not (o.alive or Hulk.is_wreck(o)) or not Eva._in_sys(arena, o, int(e.get("sys", -1))):
			continue
		var away: Vector3 = e.pos - o.global_position
		if away.length() > o.radius + 12.0 or o.raycast_module(e.pos, goal) < 0:
			continue
		# A hull lies between: out from it and round.
		var out := away.normalized()
		var round := want - out * want.dot(out)
		want = (round.normalized() if round.length() > 0.05 else out.cross(Vector3.UP).normalized()) + out * (0.9 if away.length() < o.radius + 3.0 else 0.0)
	e.want = want.normalized()


## Back aboard its own ship: a bot on its feet, on the way to its station.
static func _back(arena: Node, id: int, c: Dictionary, s: Node) -> void:
	var seat: String = c.bot[1]
	if seat == HAND:   # it goes and waits at its pod
		arena.log_event("bot_boarder_back", {"ship": s.display_name(), "seat": seat})
		arena.avatar_pos.erase(id)
		_forget(arena, id)
		return
	arena._drone_hp[[s.ship_id, seat]] = Defs.DRONE_HP * clampf(c.hp / HP, 0.0, 1.0)
	var out: Dictionary = s.bot_out.duplicate(true)
	out[seat] = {"at": arena.avatar_pos[id][1], "yaw": 0.0, "job": ""}
	s.bot_out = out
	var minds: Dictionary = s.get_meta("bot_fix", {})
	minds[seat] = {"path": [], "think": 0.0, "wait": 0.0, "goal": "home"}
	s.set_meta("bot_fix", minds)
	arena.log_event("bot_boarder_back", {"ship": s.display_name(), "seat": seat})
	arena.avatar_pos.erase(id)
	_forget(arena, id)

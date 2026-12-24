class_name Cloak
extends RefCounted
## Cloak generator (vision 24 Dec, specs/cloak-plan.md + cloak-plan-clarity.md):
## the pilot taps I, the ship fades for 3 s and is then gone for 20 s from
## everybody farther than 250 m. A way to leave or to get close, never a way to
## shoot first: a shot ends it and leaves a full second later.
##   - A team is one pair of eyes: whoever of them sees the ship, all of them do.
##   - Its shields are down while it is hidden; a hit on the hull ends it.
##   - Beaten by: a hull hit while it fades, coming close, a scanner, waiting.
## Host decides (step). Synced on every ship: cloak, cloak_t, cloak_seen,
## cloak_by, cloak_lock. Whoever draws, locks, hunts or homes asks hides().

const _Bot := preload("res://scripts/combat/bot.gd")

const OFF := 0
const FADING := 1
const HIDDEN := 2
const RESTING := 3

const FADE := 3.0          # s it takes to go; a hull hit in them stops it
const HIDE := 20.0         # s at most
const REST := 60.0         # s from its end, however early
const SEE := 250.0         # m to the hull: closer, everybody sees it
const LOSE := 300.0        # m: seen once, it is lost only beyond this
const SCAN := [0.0, 600.0, 1200.0]   # m a Scanner and a Deep scanner see it
const GUN_WAIT := 1.0      # s between its end and the first shot
const ASK_LEAST := 0.4     # s after the first click before the second one counts
const ASK := 3.0           # s the question stands
const PRESS_AGAIN := 0.5   # s in which a second press of the key counts for nothing
const SHIELD_BACK := 1.5   # s from one shield to the next when it is over
const OFF_SAID := 2.0      # s its plate reads CLOAK OFF
const LOOK := 0.1          # s between two looks at who sees it

const BY_SUIT := -1        # cloak_by: somebody outside
const BY_BOARDER := -2     # cloak_by: somebody aboard


# --- Asked by everybody -----------------------------------------------------------------

## Is ship s gone for this team? team < 0 = a spectator, who sees all.
static func hides(s: Node, team: int) -> bool:
	return s != null and s.get("cloak") == HIDDEN and s.alive and team >= 0 and team != s.team and not (s.cloak_seen >> team & 1)


static func on(s: Node) -> bool:
	return s != null and (s.get("cloak") == FADING or s.get("cloak") == HIDDEN)


## Is its look cloaked for this team: hidden, or seen through the cloak.
static func thin(s: Node) -> bool:
	return s != null and s.get("cloak") == HIDDEN and s.alive


## Its plate reads CLOAK OFF for a moment.
static func just_off(s: Node) -> bool:
	return s != null and s.get("cloak") == RESTING and s.alive and s.cloak_t > REST - OFF_SAID


## Where the team saw it last while it is cloaked: [place, way it went, s ago] or [].
static func last_seen(s: Node, team: int) -> Array:
	if not hides(s, team) or not s.cloak_last.has(team):
		return []
	var l: Array = s.cloak_last[team]
	return [l[0], l[1], Defs.game_time() - float(l[2])]


## The team of the person at this screen, -1 = a spectator.
static func viewer_team(arena: Node) -> int:
	if arena == null or not is_instance_valid(arena) or not arena.is_inside_tree():
		return -1
	return int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("team", -1))


static func part(s: Node) -> int:
	for i in s.types.size():
		if s.types[i] == "cloak" and s.hp[i] > 0.0 and not s.ghost[i]:
			return i
	return -1


## Why the pilot cannot start it now, "" = he can. Every peer.
static func why_not(arena: Node, s: Node) -> String:
	var i := part(s)
	if i < 0:
		return "cloak generator broken"
	if not s.is_online(i) or not s.has_power():
		return "cloak generator off"
	if too_big(s):
		return "ship too big for a cloak"
	if _core(arena, s):
		return "no cloak with a stolen Core"
	if s.cloak == RESTING:
		return "cloak resting %d s" % ceili(s.cloak_t)
	return "no cloak " + _busy(s, arena) if _busy(s, arena) != "" else ""


## Nothing above a frigate.
static func too_big(s: Node) -> bool:
	return s.design.get("base", false) or str(s.design.get("class", "")) in ["Juggernaut", "Behemoth"]


static func _core(arena: Node, s: Node) -> bool:
	var r = arena.get("match_rules")
	return r != null and r.has_method("carried_core") and r.carried_core(s.ship_id) >= 0


## What gives a ship away: it cannot start with it, and starting it ends the
## cloak. A jump may charge while hidden, only the jump itself ends it: hiding
## alone bought 20 s and the hunter was back (--cloak-bench: 3 of 24 got away,
## 8 of 24 with it). An emergency jump takes 25 s, so its end is in the open.
static func _busy(s: Node, arena: Node) -> String:
	if s.cruise:
		return "while cruising"
	if s.boosting:
		return "while boosting"
	if s.tractor_on != "":
		return "while the tractor holds"
	if s.hook_on != "" or _hooked(s, arena):
		return "on a hook's line"
	if s.array_on:
		return "while the beam burns"
	if not s.saws.is_empty():
		return "while the saw turns"
	if s.charge_hold > 0.0:
		return "while a charge is armed"
	return ""


static func _hooked(s: Node, arena: Node) -> bool:
	for id in arena.ships:
		if arena.ships[id].hook_on.begins_with("ship:%d:" % s.ship_id):
			return true
	return false


# --- Host --------------------------------------------------------------------------------

## Host, once per tick and ship.
static func step(s: Node, delta: float, arena: Node) -> void:
	_step_lock(s, arena)
	if s.cloak == OFF and not "cloak" in s.types:
		return
	var press := _pressed(s, arena)
	match s.cloak:
		OFF, RESTING:
			_shields_back(s)
			if s.cloak == RESTING:
				s.cloak_t = maxf(0.0, s.cloak_t - delta)
				if s.cloak_t <= 0.0:
					s.cloak = OFF
			if press:
				var why := why_not(arena, s)
				if why == "":
					start(s, arena)
				else:
					ShipSystems._label_to_seat(arena, s, "helm", why)
		FADING, HIDDEN:
			var before: float = s.cloak_t
			s.cloak_t = maxf(0.0, s.cloak_t - delta)
			if s.cloak == HIDDEN:
				_shields_down(s)
				if floori(before / LOOK) != floori(s.cloak_t / LOOK):
					look(s, arena)
			var why := "" if not press else "switched off"
			if why == "":
				why = _ends(s, arena)
			if why != "":
				end(s, arena, why)
			elif s.cloak_t <= 0.0:
				if s.cloak == HIDDEN:
					end(s, arena, "time is up")
				else:
					s.cloak = HIDDEN
					s.cloak_t = HIDE
					s.set_meta("cloak_shields", s.shield_arc_hp.duplicate())
					_shields_down(s)
					look(s, arena)
					arena.log_event("cloaked", {"ship": s.display_name()})


static func start(s: Node, arena: Node) -> void:
	s.cloak = FADING
	s.cloak_t = FADE
	s.cloak_seen = 0
	s.cloak_by = 0
	_shields_back(s, true)
	arena.log_event("cloak_starts", {"ship": s.display_name()})


static func end(s: Node, arena: Node, why: String) -> void:
	if not on(s):
		return
	if s.cloak == HIDDEN:
		s.set_meta("cloak_over", Defs.game_time())
	s.cloak = RESTING
	s.cloak_t = REST
	s.cloak_seen = 0
	s.cloak_by = 0
	s.set_meta("cloak_guns", Defs.game_time() + GUN_WAIT)
	arena.log_event("cloak_ends", {"ship": s.display_name(), "why": why})
	if why != "switched off":
		ShipSystems._label_to_seat(arena, s, "helm", "CLOAK OFF: " + why)


## Why it ends by itself in this tick.
static func _ends(s: Node, arena: Node) -> String:
	var i := part(s)
	if i < 0:
		return "the generator broke"
	if not s.is_online(i) or not s.has_power():
		return "the generator has no power"
	if _core(arena, s):
		return "a stolen Core aboard"
	var busy := _busy(s, arena)
	if busy != "":
		return "not " + busy
	# Whoever is about to be rammed reads who comes, at the usual moment.
	if "ram" in s.types:
		for id in arena.ships:
			var o = arena.ships[id]
			if o.team != s.team and o.alive and ShipSystems.ram_from(o, s, arena) <= ShipSystems.RAM_WARN:
				return "a ram is seen coming"
	return ""


## A hit on the hull: the one thing that stops the fade, and it ends the cloak.
static func hull_hit(s: Node, arena: Node) -> void:
	if on(s):
		end(s, arena, "the hull was hit")


## The pilot's key, counted like the mine key: only a change is a press.
static func _pressed(s: Node, arena: Node) -> bool:
	if not s.inputs.has("helm"):
		s.remove_meta("cloak_pilot")
		return false
	if not s.inputs.helm.has("cloak"):
		return false   # a bot that thinks of something else
	var n := int(s.inputs.helm.cloak)
	var pilot := 0
	for peer in arena.crew:
		if arena.crew[peer].get("ship", 0) == s.ship_id and arena.crew[peer].get("seat", "") == "helm":
			pilot = peer
	var seen: int = int(s.get_meta("cloak_taps", 0)) if s.get_meta("cloak_pilot", -1) == pilot else n
	s.set_meta("cloak_pilot", pilot)
	s.set_meta("cloak_taps", n)
	if n <= seen or ShipSystems.stunned(s, "helm") or Defs.game_time() - float(s.get_meta("cloak_press", -9.0)) < PRESS_AGAIN:
		return false
	s.set_meta("cloak_press", Defs.game_time())
	return true


## Clicks at the guns: a cloaked ship asks first, then ends the cloak, and the
## shot leaves GUN_WAIT later. Returns the seats that fire now. Bots never end it.
static func hold_fire(s: Node, clicked: Array, arena: Node) -> Array:
	if not s.has_meta("cloak_guns") and not on(s):
		return clicked
	var now := Defs.game_time()
	var wait: Array = s.get_meta("cloak_wait", [])
	if on(s):
		for seat in clicked:
			if not arena.seat_taken(s.ship_id, seat):
				continue
			var asked: float = now - float(s.get_meta("cloak_ask_" + seat, -100.0))
			if asked >= ASK_LEAST and asked <= ASK:
				end(s, arena, "a gun fires")
				ShipSystems._label_to_seat(arena, s, seat, "CLOAK ENDS: fires in %d s" % roundi(GUN_WAIT))
				s.set_meta("cloak_wait", [seat])
				return []
			if asked > ASK:
				s.set_meta("cloak_ask_" + seat, now)
				ShipSystems._label_to_seat(arena, s, seat, "CLICK AGAIN: ends the cloak")
		return []
	if now < float(s.get_meta("cloak_guns")):
		for seat in clicked:
			if not seat in wait:
				wait.append(seat)
		s.set_meta("cloak_wait", wait)
		return []
	s.remove_meta("cloak_guns")
	s.remove_meta("cloak_wait")
	for seat in clicked:
		if not seat in wait:
			wait.append(seat)
	return wait


## Point defence and everything else that shoots by itself keeps still.
static func quiet(s: Node) -> bool:
	return on(s) or s.has_meta("cloak_guns")


static func _shields_down(s: Node) -> void:
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = 0.0
		s._arc_delay[a] = 1.0
	s.shield_hp = 0.0


## Every peer: s until the last shield is back after a cloak, 0 = none is on its way.
static func shields_due(s: Node) -> float:
	if s.cloak != RESTING:
		return 0.0
	for a in range(s.shield_arc_hp.size() - 1, -1, -1):
		if s.shield_arc_hp[a] <= 0.0 and s.hp[s.shield_mods[a]] > 0.0:
			return maxf(0.0, SHIELD_BACK * (a + 1) - (REST - s.cloak_t))
	return 0.0


## One shield after the other, as strong as it was when the ship went.
static func _shields_back(s: Node, all := false) -> void:
	if not s.has_meta("cloak_shields") or not s.has_meta("cloak_over"):
		return
	var was: PackedFloat32Array = PackedFloat32Array(s.get_meta("cloak_shields"))
	var since: float = Defs.game_time() - float(s.get_meta("cloak_over"))
	var done: int = s.get_meta("cloak_back", 0)
	while done < was.size() and (all or since >= SHIELD_BACK * (done + 1)):
		if done < s.shield_arc_hp.size() and s.hp[s.shield_mods[done]] > 0.0 and s.is_online(s.shield_mods[done]):
			s.shield_arc_hp[done] = maxf(s.shield_arc_hp[done], was[done])
			s._arc_delay[done] = 0.0
		done += 1
	s.set_meta("cloak_back", done)
	for a in range(done, s.shield_arc_hp.size()):
		s._arc_delay[a] = 1.0
	if done >= was.size():
		for m in ["cloak_shields", "cloak_over", "cloak_back"]:
			s.remove_meta(m)


## Which teams see it: one ship, scanner, suit or boarder of theirs is enough.
static func look(s: Node, arena: Node) -> void:
	var teams := 0
	var by := 0
	var near := INF
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == s.team or o.team < 0 or not o.alive or o.stowed or not arena.same_system(o, s):
			continue
		var d := apart(o.global_position, s)
		if d <= maxf(_reach(s, o.team), SCAN[mini(o.scan_tier(), SCAN.size() - 1)]):
			teams |= 1 << int(o.team)
			if d < near:
				near = d
				by = id
	for peer in arena.evas:
		var e: Dictionary = arena.evas[peer]
		if e.team != s.team and Eva._in_sys(arena, s, int(e.get("sys", -1))) and apart(e.pos, s) <= _reach(s, e.team):
			teams |= 1 << int(e.team)
			by = by if by != 0 else BY_SUIT
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		if c.get("walk", 0) == s.ship_id and c.team != s.team and c.team >= 0 and c.get("dead", 0.0) <= 0.0:
			teams |= 1 << int(c.team)
			by = by if by != 0 else BY_BOARDER
	s.cloak_seen = teams
	s.cloak_by = by


## Metres from a place to the ship's hull, as Clarity measures sight.
static func apart(at: Vector3, s: Node) -> float:
	return s.global_position.distance_to(at) - s.radius


static func _reach(s: Node, team: int) -> float:
	return LOSE if s.cloak_seen >> team & 1 else SEE


## A ship that had it locked loses it, and gets the lock back together with the
## bracket if its crew chose nothing else meanwhile.
static func _step_lock(s: Node, arena: Node) -> void:
	var t = arena.ships.get(s.target_id)
	if t != null and hides(t, s.team):
		s.cloak_lock = s.target_id
		s.set_meta("cloak_tile", s.target_module)
		s.target_id = 0
		s.target_module = -1
		return
	if s.cloak_lock == 0:
		return
	t = arena.ships.get(s.cloak_lock)
	if s.target_id != 0 or t == null or not t.alive or not arena.same_system(s, t):
		s.cloak_lock = 0
	elif not hides(t, s.team):
		if apart(s.global_position, t) <= Clarity.SIGHT_RADIUS:
			s.target_id = s.cloak_lock
			s.target_module = s.get_meta("cloak_tile", -1)
		s.cloak_lock = 0


## Every peer: remembers where each team saw a cloaking ship last.
static func track(arena: Node) -> void:
	for id in arena.ships:
		var s = arena.ships[id]
		if not on(s):
			if not s.cloak_last.is_empty():
				s.cloak_last = {}
			continue
		for t in _teams(arena):
			if t != s.team and not hides(s, t) and _knows(arena, t, s):
				s.cloak_last[t] = [s.global_position, s.velocity, Defs.game_time()]


static func _teams(arena: Node) -> Array:
	var out := {}
	for id in arena.ships:
		if arena.ships[id].team >= 0:
			out[int(arena.ships[id].team)] = true
	return out.keys()


## A team that never had the ship in sight has nothing to remember.
static func _knows(arena: Node, team: int, s: Node) -> bool:
	var g = arena.get("galaxy")
	if g != null and g.contacts.has(team):
		return s.ship_id in g.contacts[team]
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == team and o.alive and arena.same_system(o, s) and apart(o.global_position, s) <= Clarity.SIGHT_RADIUS:
			return true
	return false


# --- Bots --------------------------------------------------------------------------------

const BOT_HULL := 0.4      # a runner with less hull than this
const SNEAK := 650.0       # m: a raider hides from here, 20 s carry it to its target
const BOT_WAIT := 6.0      # it waits so long for a pause between volleys, then tries anyway
const BOT_NEAR := 900.0    # m: and its hunter closer than this (guns reach 560 to 760)
const BLIND_FOR := 4.0     # s a bot shoots at the empty place
const BLIND_SHOTS := 2     # volleys, and only every second bot does it

## A bot on the run: how often it has tapped I. It never starts what gives it away.
static func bot_taps(s: Node, target: Node, arena: Node) -> int:
	var n: int = s.get_meta("bot_cloaks", 0)
	if s.cloak == OFF and "cloak" in s.types and n == int(s.get_meta("cloak_taps", 0)) and s.health_fraction() < BOT_HULL \
			and s.global_position.distance_to(target.global_position) < BOT_NEAR and bot_could(s, arena) and _lull(s, target, arena):
		n += 1
		s.set_meta("bot_cloaks", n)
		s.set_meta("bot_cloak_side", 1.0 if randf() < 0.5 else -1.0)
	return n


## A bot with a saw crosses the last stretch hidden: [presses so far, no boost
## now]. From where the shimmer shows it anyway it boosts, which ends it.
static func bot_sneaks(s: Node, target: Node, arena: Node) -> Array:
	var n: int = s.get_meta("bot_cloaks", 0)
	var dist: float = s.global_position.distance_to(target.global_position)
	if s.cloak == FADING or s.cloak == HIDDEN:
		return [n, dist > SEE * 0.9]
	if s.cloak == RESTING or dist > SNEAK or dist < SEE * 1.4 or not bot_could(s, arena):
		return [n, false]
	if n == int(s.get_meta("cloak_taps", 0)) and _lull(s, target, arena):
		n += 1
		s.set_meta("bot_cloaks", n)
	return [n, true]


## The fade needs 3 s without a hit: right after the hunter's volley has gone
## by, like a pilot who counts its guns. Most of its fire must be reloading.
static func _lull(s: Node, target: Node, arena: Node) -> bool:
	if not s.has_meta("bot_cloak_wait"):
		s.set_meta("bot_cloak_wait", arena._time)
	var dist: float = s.global_position.distance_to(target.global_position)
	var all := 0.0
	var due := 0.0
	for i in target.types.size():
		var md: Dictionary = Defs.MODULES[target.types[i]]
		if target.hp[i] <= 0.0 or not md.has("weapon") or Defs.family(target.types[i]) == "pd" or not target.is_online(i):
			continue
		var w: Dictionary = Defs.WEAPONS[md.weapon]
		var load: float = maxf(float(w.get("charge", 0.0)), 0.1)
		var fly: float = dist / Clarity.speed(w)
		var c: float = target.charges[i] if i < target.charges.size() else 1.0
		all += float(w.damage)
		if (1.0 - c) * load + fly < FADE or c * load < fly:
			due += float(w.damage)
	if due > all / 3.0 and arena._time - float(s.get_meta("bot_cloak_wait")) < BOT_WAIT:
		return false
	s.remove_meta("bot_cloak_wait")
	return true


## Would it work once it stops boosting?
static func bot_could(s: Node, arena: Node) -> bool:
	return part(s) >= 0 and (why_not(arena, s) == "" or s.boosting and why_not(arena, s) == "no cloak while boosting")


## Sideways, not straight on: whoever follows the old line finds nothing.
static func bot_way(s: Node, away: Vector3) -> Vector3:
	if s.cloak != HIDDEN:
		return away
	if not s.has_meta("bot_cloak_way") or s.cloak_t > HIDE - 0.1:
		var side := away.cross(Vector3.UP if absf(away.y) < 0.9 else Vector3.RIGHT).normalized()
		s.set_meta("bot_cloak_way", (away * 0.45 + side * float(s.get_meta("bot_cloak_side", 1.0))).normalized())
	return s.get_meta("bot_cloak_way")


## A bot whose target cloaked goes to the place it saw it last, on along the way
## it went, and looks there until the time is up. {} = nothing to look for.
static func bot_search(s: Node, seat: String, arena: Node) -> Dictionary:
	var t = arena.ships.get(s.cloak_lock)
	var seen := last_seen(t, s.team) if t != null else []
	if seen.is_empty():
		return {}
	var at: Vector3 = seen[0] + (seen[1] as Vector3) * minf(float(seen[2]), 8.0)
	var to: Vector3 = at - s.global_position
	var volley: int = s.get_meta("bot_volley_" + seat, 0)
	var blind: bool = (s.ship_id + int(t.get_meta("cloak_taps", 0))) % 2 == 0 and float(seen[2]) < BLIND_FOR
	var shots: Array = s.get_meta("bot_blind_" + seat, [-1.0, 0])
	if float(shots[0]) != float(t.get_meta("cloak_press", 0.0)):
		shots = [float(t.get_meta("cloak_press", 0.0)), 0]
	var aim: Vector3 = to.normalized()
	if blind and int(shots[1]) < BLIND_SHOTS and (seat != "helm" or -s.global_basis.z.dot(aim) > 0.97):
		var was := volley
		volley = _Bot._volley(s, seat, _Bot._clear_shot(s, seat, aim))
		if volley != was:
			shots[1] = int(shots[1]) + 1
	s.set_meta("bot_blind_" + seat, shots)
	if seat != "helm":
		return {"aim": aim, "volley": volley}
	var local: Vector3 = (s.global_basis.inverse() * aim).normalized()
	var turn := Vector3(clampf(local.y * 2.0, -1, 1), clampf(-local.x * 2.0, -1, 1), 0.0)
	if local.z > 0.0:
		turn.y = 1.0 if local.x <= 0.0 else -1.0
	var far: bool = to.length() > 120.0
	return {"move": Vector3(0, 0, -1.0 if far and local.z < -0.5 else 0.0), "turn": turn, "volley": volley, "boost": to.length() > 300.0}

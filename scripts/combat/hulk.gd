class_name Hulk
extends RefCounted
## Wrecks you can go aboard (capture route A, specs/capture-a-plan.md; vision
## passed the plan 23 Dec). A ship that dies with its reactor alive stays: no
## pilot, no power, open to everyone. Nobody controls the reactor, so it runs
## hot and blows after MELT seconds, unless somebody aboard shuts it down
## (hold use at the reactor for SHUT seconds). Then the wreck is safe and can be
## rebuilt. A ship that dies with its reactor gone is scrap, as always.
##
## The state is one number on the ship, synced: ship.wreck
##   -1 a ship    > 0 seconds until the reactor blows    0 shut down, safe

const MELT := 60.0        # s from death to the blast (knob: raise it if a spacewalk can never make it)
const SHUT := 5.0         # s of holding use at the reactor
const WARN := 10.0        # s: everyone aboard is told to get out
const MAX := 6            # whole wrecks at once; each is a full ship to draw
const LIFE := 1200.0      # s a safe wreck stays (EconDefs.WRECK_LIFE)
const DRIFT := 1.5        # m/s it keeps of its last speed
const TURN := 0.03        # rad/s
const SUIT_REFILL := 30.0 # s of suit air gained per second in a room with air

## The light at the way in swells while the reactor runs hot, quicker towards
## the end; never above 3 Hz and never out (vision: no flash).
const BEAT_SLOW := 0.35   # Hz with a minute left
const BEAT_FAST := 2.4    # Hz at the end


static func is_wreck(s: Node) -> bool:
	return s != null and s.wreck >= 0.0


## The word before its name: a field post whose reactor is gone is no wreck,
## nothing there will blow and it flies nowhere (vision, 28 Dec).
static func word(s: Node) -> String:
	return "SILENT" if FieldPost.is_post(s) else "WRECK"


## May `team` use ship s as its own crew would (doors, hatches, repair)?
static func ours(s: Node, team: int) -> bool:
	return s.team == team or s.wreck >= 0.0


## Something `team` can lock, beam to, spike or land a pod on.
static func boardable(t: Node, team: int) -> bool:
	return t != null and ((t.alive and t.team != team) or t.wreck >= 0.0)


## Does this ship, dying now, stay as a wreck?
static func stays(arena: Node, s: Node) -> bool:
	if FieldPost.is_post(s):
		return FieldPost.stands(s) and not s.get_meta("erased", false)
	if s.design.get("base", false) or s.has_meta("lab_crew") or s.has_meta("tutorial_ship") or s.get_meta("erased", false):
		return false
	if arena.tutorial and not arena.tutorial.free_play and not s.has_meta("drill_wreck"):
		return false   # Flight School's kills stay as its cards tell them
	if s.has_meta("heat_t") and arena._time - float(s.get_meta("heat_t")) < 3.0:
		return false   # burned up in a star: nothing is left
	return s.count_alive("reactor") > 0


## Close enough to a wreck to be aboard before its reactor blows.
const REACH := 1000.0

static func can_reach(arena: Node, p: int, s: Node) -> bool:
	var c: Dictionary = arena.crew.get(p, {})
	if c.is_empty() or float(c.get("dead", 0.0)) > 0.0:
		return false
	if c.get("eva", false) and arena.evas.has(p):
		return Eva._in_sys(arena, s, int(arena.evas[p].get("sys", -1))) and s.global_position.distance_to(arena.evas[p].pos) < REACH
	var on = arena.ships.get(int(c.get("ship", 0)) if int(c.get("ship", 0)) != 0 else int(c.get("walk", 0)))
	return on != null and not on.design.get("base", false) and arena.same_system(on, s) and s.global_position.distance_to(on.global_position) < REACH + on.radius


static func start(arena: Node, s: Node) -> void:
	var post := FieldPost.is_post(s)
	s.wreck = 0.0 if post else MELT   # a post's reactor is what died: nothing left to blow
	if post:
		s.set_meta("apart_dmg", 0.0)
		s.set_meta("apart", 0.0)
	s.locked_doors = {}   # nobody's ship keeps nobody out
	s.set_meta("wreck_born", arena._time)
	s.velocity = s.velocity.limit_length(DRIFT)
	s.shield_hp = 0.0
	s.shield_power = 0.0
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = 0.0
	s.jump_charge = 0.0
	s.cruise = false
	s.autopilot = {}
	s.inputs = {}
	s.crew_aboard = 0
	s.target_id = 0
	for id in arena.ships:   # nobody shoots on by accident; it can be locked again
		if arena.ships[id].target_id == s.ship_id:
			arena.ships[id].target_id = 0
	if post:
		arena.log_event("post_silent", {"ship": s.display_name(), "team": s.team})
		var to := "Go aboard and rebuild its reactor to take it, or shoot it apart"
		arena._warn_team(int(s.get_meta("foe_hit_team", -1)), "FIELD POST SILENT", to)
		arena.news_to(s.team, "post_silent")
		arena._warn_team(s.team, "YOUR %s IS SILENT" % s.display_name().to_upper(), "its reactor is gone. Go aboard and rebuild it, or an enemy will")
		return
	arena.log_event("wreck_hot", {"ship": s.display_name(), "secs": MELT})
	var go := "go aboard and shut its %s down%s" % [source(s).to_lower(), "%s"]   # the clock stands at its mark, once (vision, 28 Dec)
	var by := int(s.get_meta("foe_hit_team", -1))
	if by != s.team:
		arena._warn_team(by, "%s IS A WRECK" % Sides.named(s, s.mark_title()), go % " to take it")   # by its name: you may stand aboard another ship
	# Only to who can get there in time. Who died aboard reads DESTROYED, no
	# second story about the same ship (vision, 24 Dec).
	for p: int in arena.crew:
		if arena.crew[p].team == s.team and can_reach(arena, p, s):
			arena._warn_team(s.team, "%s IS A WRECK" % whose(s, p), go % ", " + OURS, func(q: int) -> bool: return q == p)
	# One too many: the oldest one nobody is aboard of breaks up.
	var all: Array = arena.ships.values().filter(func(o): return o != s and is_wreck(o))
	all.sort_custom(func(a, b): return float(a.get_meta("wreck_born", 0.0)) < float(b.get_meta("wreck_born", 0.0)))
	for o in all:
		if all.size() < MAX:
			break
		if aboard(arena, o).is_empty():
			scrap(arena, o)
			break


const OURS := "or lose it"   # how the news of your own team's wreck ends (TopPlates)


## A lost ship of your team, as `peer` reads it: YOUR ... only for the one who
## flew it last, else by that person's name, TEAM ... when nobody of flesh flew.
static func whose(s: Node, peer: int) -> String:
	var by := int(s.get_meta("flew", 0))
	if by == peer:
		return "YOUR " + s.mark_title()
	if by == 0 or not Net.players.has(by):
		return "TEAM " + s.mark_title()
	return "%s's %s" % [Net.players[by], s.mark_title()]


## The small line for the rest of the team: no order, no place (vision, 29 Dec).
static func lost_words(s: Node, peer: int) -> String:
	var by := int(s.get_meta("flew", 0))
	if by == peer:
		return "Your %s is lost" % s.mark_name()   # left somewhere, and shot there
	return "%s is lost" % (s.mark_name() if by == 0 or not Net.players.has(by) else "%s's %s" % [Net.players[by], s.mark_name()])


static func aboard(arena: Node, s: Node) -> Array:
	return arena.crew.keys().filter(func(p): return arena.crew[p].get("dead", 0.0) <= 0.0 and arena.crew[p].walk == s.ship_id)


# --- Making it fly again (step 2) ---------------------------------------------

const MEND_OTHERS := 0.5   # repair speed of anyone but its builders, until it is theirs
const WORKS := 0.5         # a rebuilt cockpit or thruster counts from this health
const HULL_LINE := 0.35    # below this a living ship dies (combat_ship._check_destroyed)


static func mend_rate(s: Node, team: int) -> float:
	return MEND_OTHERS if is_wreck(s) and team != int(s.get_meta("built_by", s.team)) else 1.0


## The first thing between you and this wreck: [] = take it; else [what, the
## part to work on or -1]. what: hot, cockpit, thruster, hull. Of equally broken
## ones the nearest to `near` (interior metres), if given.
static func needs(s: Node, near = null) -> Array:
	if s.wreck > 0.0:
		return ["hot", -1]
	if FieldPost.is_post(s):   # one thing: power
		var r := brain(s)
		return ["reactor", r] if r >= 0 and (s.ghost[r] or s.hp[r] < WORKS * s.max_hp[r]) else []
	for want in [["cockpit", Defs.BRAINS], ["thruster", ["thruster"]]]:
		var best := -1
		var best_f := -1.0
		var best_d := INF
		for i in s.types.size():
			if Defs.family(s.types[i]) in want[1]:
				var f: float = 0.0 if s.ghost[i] else s.hp[i] / maxf(s.max_hp[i], 1.0)
				var d: float = 0.0 if near == null else ShipInterior.tile_center(s.cells[i]).distance_to(near)
				if f > best_f or (f == best_f and d < best_d):
					best = i
					best_f = f
					best_d = d
		if best >= 0 and best_f < WORKS:
			return [want[0], best]
	if s.rest_fraction() < HULL_LINE:
		return ["hull", -1]
	return []


## One line, only the first thing missing. "" while the reactor runs hot (the
## plate says that) and for a ship.
static func take_line(s: Node, team: int, near = null) -> String:
	if not is_wreck(s) or s.wreck > 0.0:
		return ""
	var n := needs(s, near)
	if n.is_empty():
		return "READY TO TAKE: go to the %s, press {man}%s" % [Clarity.brain_word(s), where(s, brain(s), near)]
	if n[0] == "hull":
		return "TO TAKE IT: mend any part, what is left stands at %d %%, needs %d %%" % [floori(100.0 * s.rest_fraction()), roundi(100.0 * HULL_LINE)]
	var part: String = "the " + Clarity.brain_word(s) if n[0] in ["cockpit", "reactor"] else "a THRUSTER"
	var i: int = n[1]
	if s.ghost[i] and Economy.current and not Economy.current.can_rebuild(s, i, team):
		var bill := []
		var cost: Dictionary = Economy.current.rebuild_cost(s, i, team)
		for m in cost:
			bill.append("%d %s" % [ceili(cost[m]), EconDefs.MATERIALS[m].name])
		return "TO TAKE IT: %s needs %s" % [part, ", ".join(bill)]
	if s.part_gone(i) and s.battle_left > 0.0:
		return "TO TAKE IT: rebuild %s after the fight (calm in %d s)" % [part, ceili(s.battle_left)]
	return "TO TAKE IT: rebuild %s%s" % [part, where(s, i, near)]


static func brain(s: Node) -> int:
	if FieldPost.is_post(s):
		return s.types.find("reactor")   # it has no cockpit: who runs its reactor has it
	for i in s.types.size():
		if Defs.family(s.types[i]) in Defs.BRAINS:
			return i
	return -1


## " (deck 2, up)" when part i is not on the deck of `near`.
static func where(s: Node, i: int, near) -> String:
	if near == null or i < 0:
		return ""
	var from: int = ShipInterior.tile_of(near).y
	var to: int = s.cells[i].y
	return "" if to == from else " (deck %d, %s)" % [to - ShipInterior.deck_range(s).x + 1, "up" if to > from else "down"]


## Host: the hold at the cockpit is done. It is a living ship again, with no
## shields and empty guns; who owns it is the caller's business.
static func revive(arena: Node, s: Node) -> void:
	s.wreck = -1.0
	s.alive = true
	for k in ["wreck_born", "foe_hit_team", "last_harm"]:
		s.remove_meta(k)
	for i in s.types.size():
		var def: Dictionary = Defs.MODULES[s.types[i]]
		if def.has("weapon"):
			s.cooldown[i] = Defs.WEAPONS[def.weapon].charge * (Defs.HELM_COOLDOWN_MULT if s.seat_of[i] == "helm" else 1.0)
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = 0.0
	s.shield_hp = 0.0
	s.velocity = Vector3.ZERO
	arena._first_hit.erase(s.ship_id)
	for p in aboard(arena, s):
		arena.crew[p].erase("suit")


## Every peer: its light goes out and the colours run from the cockpit.
static func recolour(s: Node) -> void:
	s.wreck = -1.0
	s.alive = true
	if s._hulk == null:
		return
	s._hulk.take_off(s.cell_pos(maxi(brain(s), 0)))


## Host, per wreck and tick.
static func step(arena: Node, s: Node, delta: float) -> void:
	# One write: each one walks through every part of the ship.
	var post := FieldPost.is_post(s)
	if not post:   # a post stands where it stood
		s.transform = Transform3D(s.transform.basis * Basis(Vector3(0.3, 1.0, 0.2).normalized(), TURN * delta), s.position + s.velocity * delta).orthonormalized()
	# Perf: with nobody aboard its air may take bigger steps (six Vanguard
	# wrecks cost as much as six living ships before).
	var empty := aboard(arena, s).is_empty()
	s.battle_left = maxf(0.0, Defs.REBUILD_CALM_SECS - (Defs.game_time() - s.last_hit))
	Hazards.step(s, delta, arena, EMPTY_AIR if empty else 0.05)
	if (Engine.get_physics_frames() + s.ship_id) % (30 if empty else 3) == 0:
		s.pack_interior()
	if FieldPost.shot_apart(s) if post else s.count_alive("reactor") == 0:
		scrap(arena, s)   # shot, or blown with a neighbour: scrap only
	elif s.wreck > 0.0:
		s.wreck = maxf(0.0, s.wreck - delta)
		if s.wreck <= 0.0:
			_blow(arena, s)
	elif arena._time - float(s.get_meta("wreck_born", 0.0)) > LIFE and empty:
		scrap(arena, s)


## Someone held use at the reactor long enough.
static func shut_down(arena: Node, s: Node, peer: int) -> void:
	if s.wreck <= 0.0:
		return
	arena.log_event("wreck_safe", {"ship": s.display_name(), "peer": peer, "left": snappedf(s.wreck, 0.1)})
	s.wreck = 0.0
	arena._warn_team(arena.crew[peer].team, source(s) + " SHUT DOWN", "the %s is safe. Rebuild it to take it" % s.display_name())


static func _blow(arena: Node, s: Node) -> void:
	arena.log_event("wreck_blew", {"ship": s.display_name()})
	for i in s.types.size():
		if Defs.family(s.types[i]) == "reactor" and s.hp[i] > 0.0:
			s._hurt(i, s.hp[i] + 1.0, arena)   # its own blast, in and out of the hull
	scrap(arena, s)


## The wreck ends as scrap: whoever is aboard dies with it, the rest is for
## salvage.
static func scrap(arena: Node, s: Node) -> void:
	if s.wreck < 0.0:
		return
	s.wreck = -1.0
	for p in aboard(arena, s):
		arena._kill(p, "wreck_blew")
	arena._sync_crew.rpc(arena.crew)
	arena._ship_blows(s)
	arena.get_tree().create_timer(2.0).timeout.connect(func():
		if is_instance_valid(s):
			s.queue_free())


# --- What everybody sees ------------------------------------------------------

const EMPTY_AIR := 0.5   # seconds between air steps with nobody aboard

## A wreck you did not lock: grey bracket, named within this range (m).
const MARK_RANGE := 600.0
const MARK_COL := Color("a9b4bd")


## What runs hot in it: REACTOR, or a shuttle's POWER CORE (vision, 24 Dec).
static func source(s: Node) -> String:
	for i in s.types.size():
		if Defs.family(s.types[i]) == "reactor" and s.hp[i] > 0.0:
			return ShipInterior.source_word(s.types[i])
	return "REACTOR"


## Behind a wreck's name: how long its reactor still holds, or "" once safe. The
## one place at the helm that counts it.
static func clock_text(s: Node) -> String:
	return "  ·  blows in %d s" % ceili(s.wreck) if is_wreck(s) and s.wreck > 0.0 else ""


## Hz of the swell with `left` seconds on the clock.
static func beat_hz(left: float) -> float:
	return lerpf(BEAT_FAST, BEAT_SLOW, sqrt(clampf(left / MELT, 0.0, 1.0)))


## Every peer, every frame: the wreck look on and its light in step.
static func look(s: Node, delta: float) -> void:
	if s.wreck < 0.0:
		return
	var key := hash([s.breaches, s.alive_sig()])
	if s._hulk == null:
		HulkLook.wear(s, HulkLook.ways(s))
		s.set_meta("ways_key", key)
	elif s.get_meta("ways_key", 0) != key:
		s._hulk.set_ways(HulkLook.ways(s))
		s.set_meta("ways_key", key)
	var ph: float = float(s.get_meta("beat", 0.0)) + delta * beat_hz(s.wreck)
	s.set_meta("beat", ph)
	# From full down to 45 %, softly; steady once it is safe.
	s._hulk.glow = 1.0 if s.wreck <= 0.0 else 0.725 + 0.275 * cos(ph * TAU)


## Suit air of someone aboard a wreck: seconds left.
static func suit(c: Dictionary) -> float:
	return float(c.get("suit", Eva.AIR_SECS))


## Host: breathe for delta aboard wreck s. True while the suit still holds.
static func breathe(s: Node, c: Dictionary, local: Vector3, delta: float) -> bool:
	if Skill.race(c).has("airless"):
		return true
	if s.air.get(ShipInterior.tile_of(local), 100.0) < Hazards.O2_DANGER:
		c["suit"] = maxf(0.0, suit(c) - delta)
	elif c.has("suit"):
		c["suit"] = minf(Eva.AIR_SECS, suit(c) + SUIT_REFILL * delta)
	return suit(c) > 0.0


## The live reactor you can reach, or -1.
static func reactor_here(s: Node, local: Vector3) -> int:
	for i in s.types.size():
		if Defs.family(s.types[i]) == "reactor" and s.hp[i] > 0.0 and ShipInterior.in_reach(s, local, i):
			return i
	return -1

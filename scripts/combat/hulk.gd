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


## May `team` use ship s as its own crew would (doors, hatches, repair)?
static func ours(s: Node, team: int) -> bool:
	return s.team == team or s.wreck >= 0.0


## Something `team` can lock, beam to, spike or land a pod on.
static func boardable(t: Node, team: int) -> bool:
	return t != null and ((t.alive and t.team != team) or t.wreck >= 0.0)


## Does this ship, dying now, stay as a wreck?
static func stays(arena: Node, s: Node) -> bool:
	if s.design.get("base", false) or s.has_meta("lab_crew") or s.has_meta("tutorial_ship") or s.get_meta("erased", false):
		return false
	if arena.tutorial and not arena.tutorial.free_play:
		return false   # Flight School's kills stay as its cards tell them
	if s.has_meta("heat_t") and arena._time - float(s.get_meta("heat_t")) < 3.0:
		return false   # burned up in a star: nothing is left
	return s.count_alive("reactor") > 0


static func start(arena: Node, s: Node) -> void:
	s.wreck = MELT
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
	arena.log_event("wreck_hot", {"ship": s.display_name(), "secs": MELT})
	var line := "reactor blows in %d s. Shut it down aboard to take it" % roundi(MELT)
	var by := int(s.get_meta("foe_hit_team", -1))
	if by != s.team:
		arena._warn_team(by, "WRECK", line)
	# One too many: the oldest one nobody is aboard of breaks up.
	var all: Array = arena.ships.values().filter(func(o): return o != s and is_wreck(o))
	all.sort_custom(func(a, b): return float(a.get_meta("wreck_born", 0.0)) < float(b.get_meta("wreck_born", 0.0)))
	for o in all:
		if all.size() < MAX:
			break
		if aboard(arena, o).is_empty():
			scrap(arena, o)
			break


static func aboard(arena: Node, s: Node) -> Array:
	return arena.crew.keys().filter(func(p): return arena.crew[p].get("dead", 0.0) <= 0.0 and arena.crew[p].walk == s.ship_id)


## Host, per wreck and tick.
static func step(arena: Node, s: Node, delta: float) -> void:
	# One write: each one walks through every part of the ship.
	s.transform = Transform3D(s.transform.basis * Basis(Vector3(0.3, 1.0, 0.2).normalized(), TURN * delta), s.position + s.velocity * delta).orthonormalized()
	# Perf: with nobody aboard its air may take bigger steps (six Vanguard
	# wrecks cost as much as six living ships before).
	var empty := aboard(arena, s).is_empty()
	Hazards.step(s, delta, arena, EMPTY_AIR if empty else 0.05)
	if (Engine.get_physics_frames() + s.ship_id) % (30 if empty else 3) == 0:
		s.pack_interior()
	if s.count_alive("reactor") == 0:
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
	arena._warn_team(arena.crew[peer].team, "REACTOR SHUT DOWN", "the %s is safe. Rebuild it to take it" % s.display_name())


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
	arena._ship_death_fx.rpc(s.ship_id, s.global_position, s.radius)
	if arena.economy:
		arena.economy.on_ship_destroyed(s)
	arena.get_tree().create_timer(2.0).timeout.connect(func():
		if is_instance_valid(s):
			s.queue_free())


# --- What everybody sees ------------------------------------------------------

const EMPTY_AIR := 0.5   # seconds between air steps with nobody aboard

## A wreck you did not lock: grey bracket, named within this range (m).
const MARK_RANGE := 600.0
const MARK_COL := Color("a9b4bd")


## Behind a wreck's name: how long its reactor still holds, or "" once safe.
static func clock_text(s: Node) -> String:
	return "  ·  reactor blows in %d s" % ceili(s.wreck) if is_wreck(s) and s.wreck > 0.0 else ""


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

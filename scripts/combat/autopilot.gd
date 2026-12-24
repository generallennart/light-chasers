class_name Autopilot
extends RefCounted
## The empty helm of a ship of people (G 9 Dec, answer 26: the autopilot "holds
## current movement or tries to hold current distance", goes on when the pilot
## leaves for slightly more energy, and does nothing else; vision 24 Dec:
## specs/no-automation-crew-plan.md, section 3).
##
## Leaving the seat turns it on. It uses up the cockpit's battery; with none
## left the ship drifts on as it was moving. It brakes in two cases only:
## somebody of the crew is on a spacewalk, or nobody at all is aboard. What
## else the seat ran goes off after Defs.CP_HOLD_SECONDS.
##
## For every screen, true on every peer: state, left, off_in, off_next.
## Host: input(), once a tick while nobody sits at the helm.

const LASTS := 300.0        # s a full cockpit battery holds it (knob)
const STILL := 1.5          # m/s: slower than this there is no movement to hold
const STATES := ["", "distance", "course", "still", "waits", "drifts"]
const LOST := ["", "target lost", "target hidden", "no energy"]


## What the ship does by itself: "distance" to its target, "course", "still"
## (it stands, no energy used), "waits" for somebody outside, "drifts" (no
## energy in the cockpit). "" = somebody flies, or NPCs do.
static func state(s: Node) -> String:
	return STATES[s.auto_state] if CrewDrones.on(s) and not s.helm_manned else ""


## Seconds of energy it has left (0 = none).
static func left(s: Node) -> float:
	var i := Supply.cockpit_of(s)
	return 0.0 if i < 0 else s.store[i] / s.store_max[i] * LASTS


## Seconds until the cockpit's Command Points are gone (0 = they are).
static func off_in(s: Node) -> float:
	return 0.0 if s.helm_manned else maxf(0.0, Defs.CP_HOLD_SECONDS - s.helm_empty_for)


## The parts that work now and go off at the end of that count.
static func off_next(s: Node) -> Array:
	if s.helm_manned or s.helm_empty_for >= Defs.CP_HOLD_SECONDS:
		return []
	var then: PackedByteArray = s.online_plan(false)
	return range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and s.is_online(i) and then[i] != 1 and CrewDrones.worked(s, i))


## Why the pilot does not find the ship as they left it: "" = they do. For the
## moment somebody sits down again.
static func why_changed(s: Node) -> String:
	return LOST[s.auto_lost] if CrewDrones.on(s) else ""


## The enemy it held when the pilot left, by name ("" = none).
static func lost_name(s: Node) -> String:
	return s.auto_name


static func input(arena: Node, s: Node, delta: float) -> Dictionary:
	if s.helm_empty_for == 0.0:
		s.auto_lost = 0   # somebody just got up
		s.auto_kept = []
		if s.autopilot.has("lock") and s.lock_ok(arena):
			# It holds the distance of this moment, set by the pilot or not (G,
			# answer 26: "tries to hold current distance"; vision, 25 Dec).
			s.auto_kept = [s.target_id, s.hold_range, s.hold_set]
			s.hold_range = s.global_position.distance_to(arena.ships[s.target_id].global_position)
		s.auto_name = arena.ships[s.target_id].display_name() if s.autopilot.has("lock") and arena.ships.has(s.target_id) else ""
	var brake := {"auto": 1, "hold_vel": Vector3.ZERO, "cruise": false}
	if arena.crew_outside(s.ship_id):
		return _say(s, "waits", brake)
	if not arena._has_human(s.ship_id):
		s.autopilot = {}
		return _say(s, "still", brake)
	var hold: Dictionary = s.autopilot
	if hold.has("lock") and not s.lock_ok(arena) or hold.is_empty():
		# The target is gone, or nobody flew yet: the movement of this moment.
		if hold.has("lock"):
			var t = arena.ships.get(s.target_id)
			# A cloak takes the lock too (cloak_lock): that ship is hidden, not dead.
			s.auto_kept = []
			s.auto_lost = 2 if s.cloak_lock != 0 else 1 if t == null or not t.alive or t.wreck >= 0.0 else 2
		hold = {"auto": 1, "hold_vel": s.velocity}
	if hold.has("hold_vel"):
		# Cruise ends with the pilot: what is above the drive's own speed goes.
		hold.hold_vel = (hold.hold_vel as Vector3).limit_length(maxf(s.normal_top, STILL)) if s.normal_top > 0.0 else hold.hold_vel
	s.autopilot = hold
	if hold.has("hold_vel") and hold.hold_vel.length() < STILL:
		return _say(s, "still", brake)
	var i := Supply.cockpit_of(s)
	if i < 0 or s.store[i] <= 0.0:
		if not s.autopilot.is_empty() and s.auto_state != STATES.find("drifts"):
			s.auto_lost = 3
		s.autopilot = {}
		return _say(s, "drifts", {"auto": 1, "drift": true, "cruise": false})
	s.store[i] = maxf(0.0, s.store[i] - s.store_max[i] / LASTS * delta)
	return _say(s, "distance" if hold.has("lock") else "course", hold)


static func _say(s: Node, what: String, input: Dictionary) -> Dictionary:
	s.auto_state = STATES.find(what)
	return input

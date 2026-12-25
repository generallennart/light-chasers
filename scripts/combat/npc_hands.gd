class_name NpcHands
extends RefCounted
## The hands of everyone the world sends: pirates, a nest's gunners, whoever
## comes later (specs/npc-hands-plan.md, vision's yes 25 Dec; G: an NPC is
## "leagues worse than a player"). One standard, the hired crewmate's
## (CrewDrones): the same aim error, a full gun waits two reloads, a load every
## 28 s. That crewmate never flies, but a pirate's one person must: so a pilot is
## here as bad as a gunner, and while they carry, nobody flies the ship. It
## drifts and is silent: the moment to strike.
##
## Their missiles are let go early: a missile that finds its way whoever fired it
## ended a Sparrow from 500 m twelve times of thirteen, bad hands or not (QA, 25
## Dec). After GUIDE seconds it flies on straight. Who crosses its way escapes
## it; who sits still, flies straight at it or lets the pirate come near does not.
##
## Bot teams' ships and Outpost staff stand in for people and keep their hands;
## so do the pirates of Flight School and the drills, whose fights are set by hand.

const FIRST_TEAM := 4        # teams from here on belong to the world
static var CARRY := 6.0      # s a lone pilot is away from the helm with a load
static var GUIDE := 1.0      # s from the launch that a missile of theirs steers


static func on(s: Node) -> bool:
	if s.has_meta("npc_hands"):
		return true   # bench: duel_sim --npc-hands
	return s.team >= FIRST_TEAM and is_instance_valid(s.arena_node) and s.arena_node.tutorial == null


## Host: a load is on its way. Only a ship with one seat stands still for it.
static func carries(s: Node) -> void:
	if on(s) and s.seats().size() == 1:
		s.set_meta("npc_busy", Defs.game_time() + CARRY)


static func busy(s: Node) -> bool:
	return s.has_meta("npc_busy") and Defs.game_time() < float(s.get_meta("npc_busy")) and on(s)


## Where a bad pilot points instead: one error a volley (a shaking aim would even out).
static func off_aim(s: Node, to: Vector3) -> Vector3:
	var n: int = s.get_meta("bot_volley_helm", 0)
	var err: Array = s.get_meta("npc_err", [])
	if err.is_empty() or err[0] != n:
		err = [n, Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * CrewDrones.AIM_ERROR]
		s.set_meta("npc_err", err)
	return (to.normalized() + err[1]) * to.length()


## Have the pilot's full guns waited long enough?
static func waited(s: Node, ready: bool, charge: float) -> bool:
	var now := Defs.game_time()
	var since: float = s.get_meta("npc_ready", -1.0) if ready else -1.0
	if ready and since < 0.0:
		since = now
	s.set_meta("npc_ready", since)
	return ready and now - since >= charge * CrewDrones.PATIENCE


## Is a missile from this seat steered by such a hand? A hired crewmate's is too.
## Asked once, when it is fired, by the host and by every peer.
static func at_gun(s: Node, seat: String) -> bool:
	return s != null and (on(s) or CrewDrones.on(s) and seat in s.hand_seats)

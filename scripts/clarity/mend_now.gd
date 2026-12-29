class_name MendNow
extends RefCounted
## Should a gunner leave the gun to mend? (vision's rule, 29 Dec 2026,
## playtest/2026-12-29/hour-for-two.md.) In four raids with two people mending
## everything kept 8 % of the hull and cost half the shells; the hull was never
## near its end. So while a gun of this seat can hit somebody, only what ends the
## fight or the ship calls its gunner away; the rest keeps its mark in the bar.
## One rule: every word that says "stand up and fix" at a gun asks here.

const LOOK := 0.25      # s between two looks
const FALLS := 0.04     # so much of the whole ship lost ...
const FALL_SECS := 10.0 # ... in so many seconds is falling fast (raids by two: 0.01)
const LEFT_BY := {"fire": "FIRE", "breach": "HULL BREACH", "air": "BAD AIR", "gun": "YOUR GUN", "reactor": "REACTOR", "bridge": "BRIDGE", "shield": "SHIELD"}

static var _was := {}   # ship id -> [[time, share of the ship left], ...], the last FALL_SECS
static var _said := {}  # "ship seat" -> [time, answer]


## What calls the person at `seat` of ship s away from it now, a key of LEFT_BY, or
## "idle": anything broken is worth it, for no gun here has a shot, or the pilot is in
## no fight. "" = stay. In a fight only fire, bad air and the bridge call the pilot:
## nobody else flies (vision, 29 Dec). Every peer can ask, about its own ship.
static func why(arena: Node, s: Node, seat: String) -> String:
	if s == null or not s.alive or seat == "":
		return "idle"
	var now := Defs.game_time()
	var key := "%d %s" % [s.ship_id, seat]
	var old: Array = _said.get(key, [-100.0, ""])
	if now - float(old[0]) < LOOK and now >= float(old[0]):
		return old[1]
	_said[key] = [now, look(arena, s, seat)]
	return _said[key][1]


static func look(arena: Node, s: Node, seat: String) -> String:
	var fast := falls_fast(s)   # (kept up to date also while nobody shoots)
	if not s.fires.is_empty():
		return "fire"
	if seat != "helm" and s.breaches.values().any(func(shut) -> bool: return float(shut) < 1.0):
		return "breach"
	if s.oxygen < Hazards.O2_DANGER:
		return "air"
	var near := NearEnd.of(s)
	if seat == "helm":
		if not ShipSystems.in_fight(s, arena):
			return "idle"
		return "bridge" if near.get("kind", "") == "brain" or range(s.types.size()).any(func(i: int) -> bool: return s.types[i] in Defs.BRAINS and s.hp[i] <= 0.0 and not s.ghost[i]) else ""
	if near.get("kind", "") in ["brain", "heart"]:
		return "bridge" if near.kind == "brain" else "reactor"
	for i in s.types.size():
		if s.hp[i] > 0.0 or s.ghost[i] or s.part_gone(i):
			continue
		if Defs.MODULES[s.types[i]].has("weapon") and ControlLinks.gun_seat(s, i, s.get("control_guns") == true) == seat:
			return "gun"
		match Defs.family(s.types[i]):
			"reactor":
				return "reactor"
			"helm", "bridge", "command":
				return "bridge"
			"shield":
				if fast:
					return "shield"
	return "" if IdleGun.bears(arena, s, seat) == 1 else "idle"


## Does the ship lose more than FALLS of itself in FALL_SECS?
static func falls_fast(s: Node) -> bool:
	var now := Defs.game_time()
	var l: Array = _was.get_or_add(s.ship_id, [])
	var left: float = s.rest_fraction()
	if not l.is_empty() and now < float(l[-1][0]):
		l.clear()
	l.append([now, left])
	while now - float(l[0][0]) > FALL_SECS:
		l.pop_front()
	return float(l[0][1]) - left >= FALLS

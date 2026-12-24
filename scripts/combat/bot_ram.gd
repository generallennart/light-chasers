class_name BotRam
## Bot pilots of ships with a ram spike (vision 23 Dec, second wave): they ram
## on purpose, nose first and at speed, then back off for another run-up.
## Boosting in commits them (ShipSystems.ram_committed): a dodged one flies past.
## Explosive charges go off at the end of the run, with the same two-second
## hold a player needs, and never with a human teammate aboard or in reach.

const LEAD_MAX := 2.5        # s the nose is laid ahead of the target at most
const RUNUP := 140.0         # m to back off to after a hit
const RUNUP_TIME := 6.0      # s of backing off at most
const RUN_FROM := 160.0      # m from which the pilot boosts in, once the nose is on the target
const RUN_AIM := 0.997        # cos of how well it must be lined up (4 deg)
const RUN_LOST := 0.85        # past this the run is off (32 deg): it went wide
const RUN_SPEED := 38.0       # m/s it expects to make on the way in
const ARM_AHEAD := 1.8       # s before touching at which the pilot starts to hold K


## Rams that target: a spike that still stands, and a ship (never a base).
## A ship with guns of its own rams only what is not much heavier.
static func wants(ship: Node, target: Node) -> bool:
	if target.design.get("base", false) or ship.count_alive("ram") == 0:
		return false
	return BotBrain.firepower(ship) <= 0.0 or target.types.size() <= ship.types.size() * 1.3


## Gap between the two hulls, roughly (m).
static func _gap(ship: Node, target: Node) -> float:
	return ship.global_position.distance_to(target.global_position) - (ship.radius + target.radius) * 0.6


static func think(ship: Node, target: Node, arena: Node) -> Dictionary:
	var now := Defs.game_time()
	var to: Vector3 = target.global_position - ship.global_position
	var closing: float = (ship.velocity - target.velocity).dot(to.normalized())
	var gap := _gap(ship, target)
	var out := {"boost": false, "volley": ship.get_meta("bot_volley_helm", 0)}
	# A hit: closing speed gone at the hull. Back off for the next run.
	if gap < ship.CELL * 2.0 and closing < 1.0 and now > float(ship.get_meta("ram_back", 0.0)):
		ship.set_meta("ram_back", now + RUNUP_TIME)
	var back: bool = now < float(ship.get_meta("ram_back", 0.0)) and gap < RUNUP
	var eta := gap / maxf(closing, 1.0)
	# Where the target will be when a run at full speed gets there, less the
	# sideways drift the ship still has.
	var speed: float = maxf(ship.velocity.length(), RUN_SPEED)
	var aim: Vector3 = to + target.velocity * clampf(to.length() / speed, 0.0, LEAD_MAX * 2.0)
	var line := aim.normalized()
	aim -= (ship.velocity - line * ship.velocity.dot(line)) * minf(to.length() / speed, 1.5)
	var local: Vector3 = (ship.global_basis.inverse() * aim).normalized()
	var turn := Vector3(clampf(local.y * 2.5, -1, 1), clampf(-local.x * 2.5, -1, 1), 0.0)
	if local.z > 0.0:
		turn.y = 1.0 if local.x <= 0.0 else -1.0
	var move := local if local.z < -0.5 else local * 0.4
	# The run-in is a promise: the boost stays on until it hit or went past.
	var run: bool = ship.get_meta("ram_run", false)
	if back or -local.z < RUN_LOST:
		run = false
	elif gap < RUN_FROM and -local.z > RUN_AIM:
		run = true
	ship.set_meta("ram_run", run)
	out["boost"] = run
	if back:
		move = Vector3(0.0, 0.0, 1.0)
	else:
		for rk in arena.rocks_near(ship.global_position, int(ship.system)):
			var rel: Vector3 = ship.global_basis.inverse() * (rk[0] - ship.global_position)
			if rel.z < 0.0 and rel.z > -90.0 and rel.length() < to.length() and Vector2(rel.x, rel.y).length() < rk[1] + ship.radius + 6.0:
				turn.y = -1.0 if rel.x < 0.0 else 1.0
				turn.x = -0.5 if rel.y > 0.0 else 0.5
				break
	out["turn"] = turn
	out["move"] = move
	_charges(ship, target, arena, gap, eta, out)
	return out


## Holds K as the hulls are about to meet; lets go when the target slips away.
static func _charges(ship: Node, target: Node, arena: Node, gap: float, eta: float, out: Dictionary) -> void:
	var n: int = ship.get_meta("bot_detonate", 0)
	var hold: float = ship.get_meta("bot_arming", 0.0)
	if ship.count_alive("charge") > 0 and (eta < ARM_AHEAD or gap < Defs.CHARGE_RADIUS) and not friend_in_reach(ship, arena):
		hold += 1.0 / Engine.physics_ticks_per_second
		if hold >= Defs.DETONATE_HOLD:
			if in_reach(ship, target):
				n += 1
				hold = 0.0
			else:
				hold = Defs.DETONATE_HOLD - 0.05   # armed there is no way back: a bot arms only what will hit
	else:
		hold = 0.0
	ship.set_meta("bot_detonate", n)
	ship.set_meta("bot_arming", hold)
	out["detonate"] = n
	out["arming"] = minf(hold, Defs.DETONATE_HOLD)


## Would one of our charges reach that ship now?
static func in_reach(ship: Node, target: Node) -> bool:
	for i in ship.types.size():
		if ship.types[i] != "charge" or ship.hp[i] <= 0.0:
			continue
		var at: Vector3 = target.global_transform.affine_inverse() * (ship.global_transform * ship.cell_pos(i))
		for j in target.types.size():
			if target.hp[j] > 0.0 and ShipSystems.part_gap(target, j, at / target.CELL) <= Defs.CHARGE_RADIUS:
				return true
	return false


## A human of our own team aboard this ship or aboard the ship being rammed.
static func friend_in_reach(ship: Node, arena: Node) -> bool:
	if arena._has_human(ship.ship_id):
		return true
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team == ship.team and float(c.get("dead", 0.0)) <= 0.0 and int(c.walk) != 0 \
				and (c.walk == ship.ship_id or (arena.ships.has(c.walk) and _gap(ship, arena.ships[c.walk]) < Defs.CHARGE_RADIUS * 2.0)):
			return true
	return false

class_name BotBrain
## Simple bots for empty seats, so a few players can test full fights.
## Deliberately a bit clumsy: they should lose to an attentive player.

const AIM_ERROR := 0.035
const ENGAGE_RANGE := 480.0
## Galaxy matches: bots only notice enemies this close (a test arena has no
## limit). Their strategy (scripts/match) moves them between fights.
const NOTICE_RANGE := 1500.0


static func think(ship: Node, seat: String, arena: Node) -> Dictionary:
	if not ship.alive:
		return {}
	# Economy matches: spare ships wait at base for a player; ships with
	# mining lasers farm instead of fighting.
	if arena.economy and arena.economy.is_parked(ship.ship_id):
		return {}
	if arena.economy and FarmBot.wants(ship, arena.economy):
		return FarmBot.think(ship, seat, arena, arena.economy)
	var target = arena.ships.get(ship.target_id)
	if target != null and arena.get("galaxy") and target.global_position.distance_to(ship.global_position) > NOTICE_RANGE * 1.3:
		target = null
	if target == null or not target.alive or target.team == ship.team:
		target = _target(ship, arena)
		if seat == "helm":
			ship.target_id = target.ship_id if target else 0
			ship.target_module = -1
	if target == null:
		return {}
	# With no human aboard, the bot crew declares a tile like a player would:
	# a gun or thruster first.
	if seat == "helm" and not arena._has_human(ship.ship_id):
		if ship.target_module < 0 or ship.target_module >= target.hp.size() or target.hp[ship.target_module] <= 0.0:
			ship.target_module = _pick_tile(target)
	var to: Vector3 = target.global_position - ship.global_position
	var dist := to.length()
	if seat == "helm":
		var local: Vector3 = (ship.global_basis.inverse() * to).normalized()
		var turn := Vector3(clampf(local.y * 3.0, -1, 1), clampf(-local.x * 3.0, -1, 1), 0.0)
		if local.z > 0.0:  # Target behind: swing round.
			turn.y = 1.0 if local.x <= 0.0 else -1.0
		var move := Vector3.ZERO
		if dist > 140.0:
			move.z = -1.0
		elif dist < 60.0:
			move.z = 0.6
		# Strafe in a slow weave so fights are not static.
		move.x = sin(Time.get_ticks_msec() / 1400.0 + ship.ship_id) * 0.6
		# Steer around asteroids ahead.
		for rk in arena.rocks_near(ship.global_position):
			var rel: Vector3 = ship.global_basis.inverse() * (rk[0] - ship.global_position)
			if rel.z < 0.0 and rel.z > -60.0 and Vector2(rel.x, rel.y).length() < rk[1] + ship.radius + 4.0:
				turn.y = -1.0 if rel.x < 0.0 else 1.0
				turn.x = -0.5 if rel.y > 0.0 else 0.5
				move.z = 0.3
				break
		return {"move": move, "turn": turn, "volley": _volley(ship, seat, local.z < -0.96 and dist < ENGAGE_RANGE and _clear_shot(ship, seat, -ship.global_basis.z))}
	# Gunner: lead the target a little, with some error.
	var w: Dictionary = Defs.WEAPONS[_weapon_for(ship, seat)]
	var point: Vector3 = target.global_position
	if ship.target_module >= 0 and ship.target_module < target.cells.size():
		point = target.global_transform * target.cell_pos(ship.target_module)
	var lead: Vector3 = (target.velocity - ship.velocity) * (dist / Clarity.speed(w))
	var aim: Vector3 = (point - ship.global_position + lead).normalized()
	aim = (aim + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * AIM_ERROR).normalized()
	return {"aim": aim, "volley": _volley(ship, seat, dist < ENGAGE_RANGE and _clear_shot(ship, seat, aim))}


## Bots hold fire when the line would hit an ally or none of the seat's guns
## can bear (friendly fire is full, G).
static func _clear_shot(ship: Node, seat: String, aim: Vector3) -> bool:
	var any := false
	for i in ship.types.size():
		if ship.seat_of[i] != seat or ship.hp[i] <= 0.0 or not Defs.MODULES[ship.types[i]].has("weapon"):
			continue
		var dir: Vector3 = Gunnery.fire_dir(ship, i, aim)
		if Gunnery.can_bear(ship, i, dir) != "":
			continue
		if Gunnery.friendly_fire() and Gunnery.predict_hit(ship, i, dir).ally:
			return false
		any = true
	return any


## Bots fire full volleys only: they wait until every gun of the seat is charged.
static func _volley(ship: Node, seat: String, want: bool) -> int:
	var key := "bot_volley_" + seat
	var n: int = ship.get_meta(key, 0)
	if Net.settings.get("bots", 1) == Net.BOTS_MOVING_DUMMIES:
		return n  # Moving target dummies never shoot.
	if want and ship.seat_full_charge(seat) >= 1.0:
		n += 1
		ship.set_meta(key, n)
	return n


static func _pick_tile(target: Node) -> int:
	var options := []
	for i in target.types.size():
		if target.hp[i] > 0.0 and Defs.family(target.types[i]) in ["laser", "cannon", "rocket", "thruster", "shield", "reactor", "helm", "bridge", "command"]:
			options.append(i)
	return options.pick_random() if options else -1


static func _target(ship: Node, arena: Node):
	var best = null
	var best_d := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team != ship.team and s.alive:
			var d: float = s.global_position.distance_squared_to(ship.global_position)
			if arena.get("galaxy") and d > NOTICE_RANGE * NOTICE_RANGE:
				continue
			if d < best_d:
				best_d = d
				best = s
	return best


static func _weapon_for(ship: Node, seat: String) -> String:
	for i in ship.types.size():
		if ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon"):
			return Defs.MODULES[ship.types[i]].weapon
	return "laser"

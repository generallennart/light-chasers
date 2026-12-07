class_name BotBrain
## Simple bots for empty seats, so a few players can test full fights.
## Deliberately a bit clumsy: they should lose to an attentive player.

const AIM_ERROR := 0.035
const ENGAGE_RANGE := 480.0


static func think(ship: Node, seat: String, arena: Node) -> Dictionary:
	if not ship.alive:
		return {}
	var target = arena.ships.get(ship.target_id)
	if target == null or not target.alive or target.team == ship.team:
		target = _target(ship, arena)
		if seat == "helm":
			ship.target_id = target.ship_id if target else 0
	if target == null:
		return {}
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
		for rk in arena.rocks:
			var rel: Vector3 = ship.global_basis.inverse() * (rk[0] - ship.global_position)
			if rel.z < 0.0 and rel.z > -60.0 and Vector2(rel.x, rel.y).length() < rk[1] + ship.radius + 4.0:
				turn.y = -1.0 if rel.x < 0.0 else 1.0
				turn.x = -0.5 if rel.y > 0.0 else 0.5
				move.z = 0.3
				break
		return {"move": move, "turn": turn, "fire": local.z < -0.96 and dist < ENGAGE_RANGE}
	# Gunner: lead the target a little, with some error.
	var w: Dictionary = Defs.WEAPONS[_weapon_for(ship, seat)]
	var lead: Vector3 = target.velocity * (dist / w.speed)
	var aim: Vector3 = (to + lead).normalized()
	aim = (aim + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * AIM_ERROR).normalized()
	return {"aim": aim, "fire": dist < ENGAGE_RANGE}


static func _target(ship: Node, arena: Node):
	var best = null
	var best_d := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team != ship.team and s.alive:
			var d: float = s.global_position.distance_squared_to(ship.global_position)
			if d < best_d:
				best_d = d
				best = s
	return best


static func _weapon_for(ship: Node, seat: String) -> String:
	for i in ship.types.size():
		if ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon"):
			return Defs.MODULES[ship.types[i]].weapon
	return "laser"

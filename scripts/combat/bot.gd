class_name BotBrain
## Simple bots for empty seats, so a few players can test full fights.
## Deliberately a bit clumsy: they should lose to an attentive player.

const AIM_ERROR := 0.035
const ENGAGE_RANGE := 480.0
## Where bots like to fight (vision 2026-12-10: 150-200 m, ships read as
## ships). Inside the band they hold; outside it they close or open calmly.
## Vision 2026-12-10 (provisional): measured in ship LENGTHS, so a corvette
## duel is ~60-120 m and big ships stand further off. preferred_range().
const PREFERRED_LENGTHS := 3.5
const PREFERRED_MIN := 50.0
const PREFERRED_MAX := 400.0
const BAND_SHARE := 0.18
## How fast bot stick inputs follow what they want (1/s): a competent pilot
## eases in and out, never snaps (G: "turned strangely", "scuffed").
const STICK_EASE := 3.0
## A new best side must beat the current one by this much before a bot
## swings to it (no pointless turns).
const SIDE_STICKY := 1.6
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
		# Point the nose where the target will be, so forward pilot guns lead
		# their shot like a decent human pilot would.
		var pw: Dictionary = Defs.WEAPONS[_weapon_for(ship, seat)]
		var aim_to: Vector3 = to + (target.velocity - ship.velocity) * (dist / Clarity.speed(pw))
		var local: Vector3 = (ship.global_basis.inverse() * aim_to).normalized()
		# Turn the side with the most firepower to the target (broadside
		# frigates show their gun deck, pilot-gun ships their nose), like the
		# preferred-spot autopilot a human sets.
		var side := _best_side(ship)
		var face: Vector3 = Basis(Vector3.UP, atan2(-side.x, -side.z)).inverse() * local
		var turn := Vector3(clampf(face.y * 1.6, -1, 1), clampf(-face.x * 1.6, -1, 1), 0.0)
		if face.z > 0.0:  # Target behind that side: swing round, the short way.
			turn.y = 1.0 if face.x <= 0.0 else -1.0
		var move := Vector3.ZERO
		var flat := Vector3(local.x, 0.0, local.z).normalized()
		# Close or open the range smoothly toward the preferred band.
		var pref := preferred_range(ship, target)
		var band := pref * BAND_SHARE
		var err := dist - pref
		if absf(err) > band:
			move = flat * clampf((absf(err) - band) / maxf(band * 2.0, 20.0), 0.0, 1.0) * signf(err) * (1.0 if err > 0.0 else 0.6)
		# Circle the target at a steady pace (one direction per ship, changing
		# rarely), like a pilot working an angle; harder while a shield faces us.
		var round_dir := Vector3(-flat.z, 0.0, flat.x)
		if not ship.has_meta("bot_orbit"):
			ship.set_meta("bot_orbit", 1.0 if ship.ship_id % 2 == 0 else -1.0)
		var orbit := float(ship.get_meta("bot_orbit"))
		if randf() < 0.0015:   # ~ every 10-15 s at 60 Hz: change the circling way
			ship.set_meta("bot_orbit", -orbit)
		var shielded: bool = target.has_method("shield_arc_for") and target.shield_arc_for(ship.global_position, 0.2) >= 0
		move += round_dir * orbit * (0.8 if shielded else 0.35)
		# Steer around asteroids ahead.
		for rk in arena.rocks_near(ship.global_position):
			var rel: Vector3 = ship.global_basis.inverse() * (rk[0] - ship.global_position)
			if rel.z < 0.0 and rel.z > -60.0 and Vector2(rel.x, rel.y).length() < rk[1] + ship.radius + 4.0:
				turn.y = -1.0 if rel.x < 0.0 else 1.0
				turn.x = -0.5 if rel.y > 0.0 else 0.5
				move.z = 0.3
				break
		# Ease the sticks: no snaps, no jitter.
		var k := 1.0 - exp(-STICK_EASE / float(Engine.physics_ticks_per_second))
		var pm: Vector3 = ship.get_meta("bot_move", move)
		var pt: Vector3 = ship.get_meta("bot_turn", turn)
		move = pm.lerp(move, k)
		turn = pt.lerp(turn, k * 1.5)
		ship.set_meta("bot_move", move)
		ship.set_meta("bot_turn", turn)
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


## Ship-local direction (front, back, left or right) that most of the
## ship's gun damage points along; pilot guns count for the front.
static func _best_side(ship: Node) -> Vector3:
	var key := "bot_side"
	if ship.has_meta(key) and Engine.get_physics_frames() - int(ship.get_meta(key + "_f", 0)) < 120:
		return ship.get_meta(key)
	var score := {}
	for i in ship.types.size():
		var md: Dictionary = Defs.MODULES[ship.types[i]]
		if ship.hp[i] <= 0.0 or not md.has("weapon") or Defs.family(ship.types[i]) == "pd":
			continue
		var w: Dictionary = Defs.WEAPONS[md.weapon]
		var f: Vector3 = Gunnery.gun_dir(ship, i)
		if absf(f.y) > 0.5:
			continue  # Up/down guns bear on anything level enough anyway.
		var k := Vector3(roundf(f.x), 0.0, roundf(f.z))
		var v: float = float(w.damage) * float(w.get("burst", 1)) * float(w.get("barrels", 1)) / maxf(0.5, float(w.charge))
		# Broadside rhythm (Cosmoteer bots): a side whose guns are loaded and
		# charged counts double, so the ship turns to fire it, then swings back.
		if ship.cooldown[i] <= 1.0 and ShipSystems.shots_left(ship, i).x > 0:
			v *= 2.0
		score[k] = score.get(k, 0.0) + v
	# Keep the side we show unless another is clearly better (SIDE_STICKY).
	var best: Vector3 = ship.get_meta(key, Vector3(0, 0, -1))
	var best_v: float = score.get(best, 0.0) * SIDE_STICKY
	for k in score:
		if score[k] > best_v:
			best_v = score[k]
			best = k
	ship.set_meta(key, best)
	ship.set_meta(key + "_f", Engine.get_physics_frames())
	return best


## Where a bot likes to fight a target: a few lengths of the bigger ship.
## Clarity's lock camera uses the same number (knob agreed with clarity).
static func preferred_range(ship: Node, target: Node) -> float:
	var length: float = 2.0 * maxf(ship.radius, target.radius if target else 0.0)
	return clampf(length * PREFERRED_LENGTHS, PREFERRED_MIN, PREFERRED_MAX)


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
			# NPC haulers are fair game for pirates only; team bots leave
			# them alone (players may still attack them).
			if s.team == Haulers.TRADER_TEAM and ship.team != 8:
				continue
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

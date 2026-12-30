class_name BotBrain
## Simple bots for empty seats, so a few players can test full fights.
## Deliberately a bit clumsy: they should lose to an attentive player.

const AIM_ERROR := 0.035
const DRONE_RANGE := 300.0   # m: farther off, a shot at a drone is a wasted one
const ENGAGE_RANGE := 480.0
## Vision 12-19 r2 (provisional): bots open fire at the seat's own gun range
## (capped at sight) instead of ENGAGE_RANGE, so a duel that starts just
## outside reach opens in ~10-20 s even for slow frigates.
## --bot-engage-480 brings back the old fixed 480 m.
const FIRE_FLIGHT_MAX := 7.5        # homing shots: seconds of flight at most
const TOUGH_SHOT := 30.0            # a homing shot with this much health flies its whole range (Heavy missile)
const FIRE_FLIGHT_UNGUIDED := 4.0   # unguided shots: a target dodges a long lob
const SLOW_SHOT_SPEED := 100.0      # unguided shots slower than this are lobs...
const FIRE_FLIGHT_LOB := 1.2        # ...thrown only from this close (s of flight)
const FIRE_FLIGHT_EMP := 2.5        # an EMP bursts over several parts, so from twice as far
static var fire_at_reach: bool = not "--bot-engage-480" in OS.get_cmdline_user_args()


## How far this seat's guns shoot (m); ENGAGE_RANGE unless fire_at_reach.
## A target barely moving can't dodge: against it every gun fires from its
## full range (vision 19 Dec, QA r14: a holding player is reached in ~20 s).
const STILL_SPEED := 3.0


static func _homing_flight(w: Dictionary) -> float:
	return INF if float(w.get("hp", 0.0)) >= TOUGH_SHOT else FIRE_FLIGHT_MAX


static func engage_range(ship: Node, seat: String, target: Node = null) -> float:
	if not fire_at_reach:
		return ENGAGE_RANGE
	var still: bool = target != null and "velocity" in target and target.velocity.length() < STILL_SPEED
	var key := "bot_rng_" + seat + ("_still" if still else "")
	if ship.has_meta(key):
		return float(ship.get_meta(key))
	var r := 0.0
	for i in ship.types.size():
		if ship.seat_of[i] == seat:
			var w: String = str(Defs.MODULES[ship.types[i]].get("weapon", ""))
			if w != "" and w != "tractor" and Defs.WEAPONS.has(w):
				# Slow-shot margin (vision 12-19 r3): only as far as the shot
				# gets in FIRE_FLIGHT_MAX s, so a volley fired can arrive
				# (bombs lobbed from 700 m are eaten by point defence).
				var wd: Dictionary = Defs.WEAPONS[w]
				var fly: float = _homing_flight(wd) if wd.has("homing") else FIRE_FLIGHT_UNGUIDED
				if not wd.has("homing") and Clarity.speed(wd) < SLOW_SHOT_SPEED:
					fly = FIRE_FLIGHT_EMP if BotAim.effect(w) == "emp" else FIRE_FLIGHT_LOB   # bombs: thrown from close, where they cannot be dodged
				if still and Clarity.speed(wd) >= SLOW_SHOT_SPEED:
					fly = INF
				r = maxf(r, minf(float(wd.get("range", 0.0)), Clarity.speed(wd) * fly))
	r = ENGAGE_RANGE if r <= 0.0 else minf(r, Clarity.SIGHT_RADIUS)
	ship.set_meta(key, r)
	return r
## Where bots like to fight (vision 2026-12-10: 150-200 m, ships read as
## ships). Inside the band they hold; outside it they close or open calmly.
## Vision 2026-12-10 (provisional): measured in ship LENGTHS, so a corvette
## duel is ~60-120 m and big ships stand further off. preferred_range().
const PREFERRED_LENGTHS := 2.25
const PREFERRED_MIN := 40.0
const PREFERRED_MAX := 400.0
const BAND_SHARE := 0.18
## Circling strength (stick share) while holding range: steady, against a
## facing shield, and for DODGE_TIME s after our own volley (jink).
const ORBIT_STEADY := 0.6
const ORBIT_SHIELDED := 0.9
const ORBIT_DODGE := 1.0
const DODGE_TIME := 1.6
## Bots boost to close a gap past this many preferred ranges.
const BOOST_GAP := 1.6
## Far from the fight (vision 12-19): past this many preferred distances a
## bot points its nose at the target and burns straight in (boost if fitted),
## then drops to its normal approach. Never cruise inside a fight.
const FAR_CLOSE_MULT := 2.0
## Flight School pirates stand this far off (fewer hits on a new player).
const TUTORIAL_RANGE := 80.0
## How fast bot stick inputs follow what they want (1/s): a competent pilot
## eases in and out, never snaps (G: "turned strangely", "scuffed").
const STICK_EASE := 3.0
## A new best side must beat the current one by this much before a bot
## swings to it (no pointless turns).
const SIDE_STICKY := 1.6
## Galaxy matches: bots only notice enemies this close (a test arena has no
## limit). Their strategy (scripts/match) moves them between fights.
const NOTICE_RANGE := 1500.0   # unused in galaxies now: Bot.sees (contacts) decides
## Kinds of fights (G 2026-12-10 21:37): the side that sees it is losing
## tries to flee; the chaser then shoots for thrusters (and jump drives).
## PROVISIONAL knobs. A bot flees when its hull is below FLEE_HEALTH and the
## enemy clearly outguns or outlasts it, or when it has no working guns.
const APART_HELP := 8.0          # s they go on after your last shot
const FLEE_HEALTH := 0.45
const FLEE_GUN_SHARE := 0.6      # my firepower below this share of theirs
const FLEE_HULL_GAP := 0.2       # or my hull this far below theirs
const FLEE_SAFE := 1100.0        # far enough: stop fleeing, think again


static func think(ship: Node, seat: String, arena: Node) -> Dictionary:
	if not ship.alive:
		return {}
	# Economy matches: spare ships wait at base for a player; ships with
	# mining lasers farm instead of fighting.
	if arena.economy and arena.economy.is_parked(ship.ship_id):
		return {}
	if CrewDrones.on(ship) and seat in ship.hand_seats:
		return _crew_drone(ship, seat, arena)
	if arena.economy and FarmBot.wants(ship, arena.economy):
		return FarmBot.think(ship, seat, arena, arena.economy)
	if NpcHands.busy(ship):
		return {}   # its one person carries: the ship drifts and is silent
	var target = arena.ships.get(ship.target_id)
	if target != null and not arena.same_space(ship, target):
		target = null
	var apart := (seat != "helm" or ship.has_meta("bench_apart")) and target != null and _shoots_apart(ship, target, arena)
	if target != null and not apart and not sees(ship, target, arena):   # wrecks are no contacts
		target = null
	if target != null and arena.team_out(target.team) and not arena._has_human(ship.ship_id):
		target = null   # its team went out: nobody is left to fight
	if not apart and (target == null or not target.alive or target.team == ship.team):
		target = _target(ship, arena)
		if seat == "helm":
			ship.target_id = target.ship_id if target else 0
			ship.target_module = -1
			ship.set_meta("staff_ship", ship.target_id)
	var staffed: bool = seat == "helm" and ship.design.get("base", false) and not FieldPost.is_post(ship)
	if target != null and staffed and _staff_may(ship, arena, false):
		target = _share_fire(ship, target, arena)
	if target != null and FieldPost.is_post(ship):
		target = FieldPost.shares_fire(ship, target, arena)
	if target == null:
		var hunt := Cloak.bot_search(ship, seat, arena) if ship.cloak_lock != 0 and not arena._has_human(ship.ship_id) else {}
		if not hunt.is_empty():
			return hunt
		return {} if seat == "helm" else _at_drone(ship, seat, arena)
	if seat != "helm" and NpcHands.on(ship):
		return _crew_drone(ship, seat, arena, target)
	FabGear.bot_choice(ship, seat, target)
	Warhead.bot_choice(ship, seat, target, arena)
	# Dev: a stand-in for a passive player who locked on and holds, touching
	# nothing else (duel audit --fsm-passive, vision 19 Dec / QA r14).
	if ship.has_meta("dev_back") and seat == "helm":   # hold bench: nose and shield to the enemy, S held (controls' way out)
		return {"pilot": 1, "lock": true, "face": Vector3.ZERO, "move": Vector3(0, 0, 1), "boost": bool(ship.get_meta("dev_back")), "volley": _volley(ship, seat, true)}
	if ship.has_meta("dev_hold_lock"):
		return {"pilot": 1, "lock": true, "face": Vector3.ZERO, "move": Vector3.ZERO} if seat == "helm" else {}
	# With no human aboard, the bot crew declares a tile like a player would:
	# a gun or thruster first.
	if (staffed and _staff_may(ship, arena, true)) or (seat == "helm" or FieldPost.is_post(ship)) and not arena._has_human(ship.ship_id):   # a post has no helm: its gunners call the part
		if (ship.design.get("base", false) or looks_again(target)) and Engine.get_physics_frames() - int(ship.get_meta("staff_look", -100000)) >= STAFF_LOOK * Engine.physics_ticks_per_second:
			ship.set_meta("staff_look", Engine.get_physics_frames())
			# The Outpost's staff take another part with every volley, so the
			# damage spreads over the raider's hull.
			if not _open_to(ship, target, ship.target_module) or ship.design.get("base", false):
				ship.target_module = -1
		if dist_to(ship, target) < Saws.SHOOT_IT and not Saws.arms(target).is_empty():
			ship.target_module = Saws.arms(target)[0]   # with its saw gone it has nothing left up close
		if ship.target_module < 0 or ship.target_module >= target.hp.size() or target.hp[ship.target_module] <= 0.0:
			# Base staff shoot to disable: they strip guns, engines and
			# shields, so a raider leaves hurt instead of dying to one hit
			# on its bridge (vision 23 Dec).
			ship.target_module = _staff_part(ship, target) if ship.design.get("base", false) \
				else (_open_part(ship, target, TILES) if looks_again(target) else _pick_tile(target))
		if BattleStations.no_part(ship, target):
			ship.target_module = -1   # nobody marks a part of a small ship there, the staff neither
		if staffed:
			ship.set_meta("staff_call", ship.target_module)
	var to: Vector3 = target.global_position - ship.global_position
	var dist := to.length()
	if seat == "helm" and not arena._has_human(ship.ship_id) and is_fleeing(target, arena):
		_stop_runner(ship, target)
	var war := BotDodge.warhead_in(ship, arena)
	if not war.is_empty():
		var answer := BotDodge.answer(ship, seat, war, arena)
		if not answer.is_empty():
			return answer
	if seat == "helm":
		var off := BotDodge.way_out(ship, arena)
		if off != Vector3.ZERO:
			var stand := BotDodge.meets(ship, arena)
			return BotDodge.think(ship, off) if stand.is_empty() else stand
	if seat == "helm":
		var free := Saws.bot_tears_free(ship, arena)
		if not free.is_empty():
			return free
		if Saws.spent(ship) and ship.hook_on != "" and not arena._has_human(ship.ship_id):
			ShipSystems.hook_release(ship, arena, "let go")
		if Saws.bot_wants(ship, target):
			return Saws.bot_think(ship, target, arena)
	if seat == "helm" and BotRam.wants(ship, target):
		return BotRam.think(ship, target, arena)
	if seat == "helm" and _wants_flee(ship, target, dist, arena):
		return _flee(ship, target, to)
	if seat == "helm":
		_aim_part(ship, seat, _weapon_for(ship, seat), target, arena)
		# Point the nose where the target will be, so forward pilot guns lead
		# their shot like a decent human pilot would.
		var bomb := BotAim.loaded_bomb(ship, seat) if dist >= Defs.BOMB_NEAR else ""
		if bomb.begins_with("probe") and BotAim.probe_on(ship, target):
			bomb = ""   # it sits already: the click only switches it on
		var pw: Dictionary = Defs.WEAPONS[bomb if bomb != "" else _weapon_for(ship, seat)]
		var aim_to: Vector3 = to + (target.velocity - ship.velocity) * (dist / Clarity.speed(pw))
		if ship.has_meta("dev_nose"):   # bench (duel_sim): a pilot who keeps the nose on the cockpit, nothing marked
			var there := range(target.types.size()).filter(func(i): return target.hp[i] > 0.0 and Defs.family(target.types[i]) in BotAim.HELM)
			ship.target_module = -1
			if not there.is_empty() and ship.get_meta("dev_nose"):
				aim_to += target.global_transform * target.cell_pos(there[0]) - target.global_position
		if NpcHands.on(ship):
			aim_to = NpcHands.off_aim(ship, aim_to)
		var local: Vector3 = (ship.global_basis.inverse() * aim_to).normalized()
		# Turn the side with the most firepower to the target (broadside
		# frigates show their gun deck, pilot-gun ships their nose), like the
		# preferred-spot autopilot a human sets.
		var side := _best_side(ship)
		if ship.has_meta("dev_shield_turn") and _halberd_ready(target, dist):
			side = _strongest_arc(ship)
		var face: Vector3 = Basis(Vector3.UP, atan2(-side.x, -side.z)).inverse() * local
		var turn := Vector3(clampf(face.y * 1.6, -1, 1), clampf(-face.x * 1.6, -1, 1), 0.0)
		if face.z > 0.0:  # Target behind that side: swing round, the short way.
			turn.y = 1.0 if face.x <= 0.0 else -1.0
		var move := Vector3.ZERO
		var flat := Vector3(local.x, 0.0, local.z).normalized()
		# Close or open the range smoothly toward the preferred band.
		var pref := maxf(preferred_range(ship, target), Warhead.keep_off(ship))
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
		# Rhythm (vision round 4: load, fire, turn, dodge): never park. Circle
		# steadily; right after our volley jink (maybe switch circling way)
		# so the reply has to lead; a slow rise and fall keeps it 3D.
		var vol: int = ship.get_meta("bot_volley_helm", 0) + ship.get_meta("bot_volley_gun1", 0) + ship.get_meta("bot_volley_gun2", 0)
		var now := float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)
		if vol != int(ship.get_meta("bot_vol_seen", vol)):
			ship.set_meta("bot_dodge_until", now + DODGE_TIME)
			if randf() < 0.5:
				ship.set_meta("bot_orbit", -orbit)
				orbit = -orbit
		ship.set_meta("bot_vol_seen", vol)
		var dodging: bool = now < float(ship.get_meta("bot_dodge_until", 0.0))
		move += round_dir * orbit * (ORBIT_DODGE if dodging else (ORBIT_SHIELDED if shielded else ORBIT_STEADY))
		move.y += sin(now * 0.45 + ship.ship_id * 1.7) * 0.25
		if ship.has_meta("dev_keep"):   # bench (duel_sim): a pilot who does what the ship's card says
			var keep: Array = ship.get_meta("dev_keep")
			var spot: Vector3 = target.global_position + (target.global_basis * keep[1] if keep[1] != Vector3.ZERO else -to.normalized()) * float(keep[0])
			move = (ship.global_basis.inverse() * (spot - ship.global_position) / 30.0).limit_length(1.0) + round_dir * orbit * (0.6 if keep[1] == Vector3.ZERO else 0.0)
		var mines := Mines.bot_sees(arena, ship)
		# Steer around asteroids ahead.
		var near: Array = arena.rocks_near(ship.global_position, int(ship.system)) + mines
		for rk in near:
			var rel: Vector3 = ship.global_basis.inverse() * (rk[0] - ship.global_position)
			if rel.z < 0.0 and rel.z > -60.0 and Vector2(rel.x, rel.y).length() < rk[1] + ship.radius + 4.0:
				turn.y = -1.0 if rel.x < 0.0 else 1.0
				turn.x = -0.5 if rel.y > 0.0 else 0.5
				move.z = 0.3
				break
		var far_in: bool = dist > pref * FAR_CLOSE_MULT and not ship.has_meta("dev_keep")
		# Broadside close (vision 19 Dec):
		# once a side's guns reach, close in showing that side instead of the
		# nose, thrusting toward the target in the ship's own frame.
		var reach_side := _reach_side(ship, target, dist) if far_in and broadside_in_reach else Vector3.ZERO
		if far_in and reach_side != Vector3.ZERO and reach_side != Vector3(0, 0, -1):
			var face2: Vector3 = Basis(Vector3.UP, atan2(-reach_side.x, -reach_side.z)).inverse() * local
			turn = Vector3(clampf(face2.y * 1.6, -1, 1), clampf(-face2.x * 1.6, -1, 1), 0.0)
			if face2.z > 0.0:
				turn.y = 1.0 if face2.x <= 0.0 else -1.0
			move = flat
			far_in = false   # boost below still closes a long gap (BOOST_GAP)
		if far_in:
			# Nose on, full burn (the main thrusters push forward).
			turn = Vector3(clampf(local.y * 2.0, -1, 1), clampf(-local.x * 2.0, -1, 1), 0.0)
			if local.z > 0.0:
				turn.y = 1.0 if local.x <= 0.0 else -1.0
			move = Vector3(0.0, 0.0, -1.0 if local.z < -0.8 else -0.3)
			for rk in near:
				var rel2: Vector3 = ship.global_basis.inverse() * (rk[0] - ship.global_position)
				if rel2.z < 0.0 and rel2.z > -90.0 and Vector2(rel2.x, rel2.y).length() < rk[1] + ship.radius + 6.0:
					turn.y = -1.0 if rel2.x < 0.0 else 1.0
					turn.x = -0.5 if rel2.y > 0.0 else 0.5
					break
		if about_to_crash(ship, target):
			# Everybody to their own right, brakes on: two that meet part.
			move = Vector3(1.0, 0.0, 1.0)
			far_in = false
			dodging = false
			dist = minf(dist, pref)   # no boost for a long gap either
		# Ease the sticks: no snaps, no jitter.
		var k := 1.0 - exp(-STICK_EASE / float(Engine.physics_ticks_per_second))
		var pm: Vector3 = ship.get_meta("bot_move", move)
		var pt: Vector3 = ship.get_meta("bot_turn", turn)
		move = pm.lerp(move, k)
		turn = pt.lerp(turn, k * 1.5)
		ship.set_meta("bot_move", move)
		ship.set_meta("bot_turn", turn)
		# Boost (v0.15): close a long gap, or jink harder after a volley when
		# boosters are fitted. Never a speed setting: only in those moments.
		var boost := far_in or dist > pref * BOOST_GAP or (dodging and _has_boosters(ship))
		# The nose must stand still for a bomb, not for the seat's other guns: with
		# a fire bomb loaded a Stun Ranger never fired its stun EMP (QA round 62).
		var on_line: bool = local.z < -(BotAim.BOMB_NOSE if bomb != "" else 0.96)
		var keep_bomb := bomb != "" and not on_line
		if keep_bomb:
			var gun_to: Vector3 = to + (target.velocity - ship.velocity) * (dist / Clarity.speed(Defs.WEAPONS[BotAim.other_gun(ship, seat)]))
			on_line = (ship.global_basis.inverse() * gun_to).normalized().z < -0.96
		return {"move": move, "turn": turn, "volley": _volley(ship, seat, not BotAim.holds(ship, _weapon_for(ship, seat), target, arena) and on_line and dist < engage_range(ship, seat, target) and _clear_shot(ship, seat, -ship.global_basis.z), not keep_bomb), "boost": boost, "hold_probe": keep_bomb or BotAim.probe_waits(ship, target), "hold_bomb": keep_bomb or dist < Defs.BOMB_NEAR, "mine": _mine_taps(ship, arena)}
	# Gunner: lead the target a little, with some error.
	var w: Dictionary = Defs.WEAPONS[_weapon_for(ship, seat)]
	var point: Vector3 = target.global_position
	var weapon := _weapon_for(ship, seat)
	var purpose := _aim_part(ship, seat, weapon, target, arena)
	if purpose >= 0:
		point = target.global_transform * target.cell_pos(purpose)
	elif ship.target_module >= 0 and ship.target_module < target.cells.size():
		point = target.global_transform * target.cell_pos(ship.target_module)
	if ship.has_meta("dev_point_at"):   # bench (duel_sim): a person who points at the cockpit
		var helm := range(target.types.size()).filter(func(i): return target.hp[i] > 0.0 and Defs.family(target.types[i]) in BotAim.HELM)
		var sees: bool = seat in ship.get_meta("dev_point_at") and not helm.is_empty()
		point = target.global_transform * target.cell_pos(helm[0]) if sees else target.global_position
		ship.target_module = helm[0] if sees and ship.has_meta("dev_point_mark") else -1
	if apart:
		if float(w.get("damage", 0.0)) <= 0.0:
			return {}   # a tractor or a hook would only pull us into it
		point = target.global_transform * target.cell_pos(FieldPost.thickest(target))
	var lead: Vector3 = (target.velocity - ship.velocity) * (dist / Clarity.speed(w))
	var aim: Vector3 = (point - ship.global_position + lead).normalized()
	aim = (aim + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * AIM_ERROR).normalized()
	var fires: bool = not BotAim.holds(ship, weapon, target, arena) and dist < engage_range(ship, seat, target) and _clear_shot(ship, seat, aim)
	if not fires:   # nothing better in its arc: an enemy drone is (vision 23 Dec)
		var other := _at_drone(ship, seat, arena)
		if not other.is_empty():
			return other
	# Hook and tractor seats reel a runner in, and close a long gap; else hold.
	var reel := -1.0 if is_fleeing(target, arena) or dist > preferred_range(ship, target) * 1.3 else 0.0
	return {"aim": aim, "volley": _volley(ship, seat, fires), "tractor": reel, "reel": reel, "hold_probe": BotAim.probe_waits(ship, target), "hold_bomb": dist < Defs.BOMB_NEAR}


## Where the seat's first working gun stands.
static func _gun_at(ship: Node, seat: String) -> Vector3:
	for i in ship.types.size():
		if ship.seat_of[i] == seat and ship.hp[i] > 0.0 and Defs.MODULES[ship.types[i]].has("weapon"):
			return ship.global_transform * ship.cell_pos(i)
	return ship.global_position


## A bought crewmate at a gun (CrewDrones): the pilot's lock, nobody else. It aims worse than a bot and
## lets a full gun wait. A gunner the world sends (NpcHands) works the same at the ship it is given.
static func _crew_drone(ship: Node, seat: String, arena: Node, at: Node = null) -> Dictionary:
	var target = at if at != null else arena.ships.get(ship.hand_foe)
	if target == null or not target.alive or not seat.begins_with("gun"):
		return {}
	var weapon := _weapon_for(ship, seat)
	var w: Dictionary = Defs.WEAPONS[weapon]
	var dist: float = ship.global_position.distance_to(target.global_position)
	var lead: Vector3 = (target.velocity - ship.velocity) * (dist / Clarity.speed(w))
	# Once a volley: the part nearest to it, whatever that is (no eye for a
	# reactor, no ear for the pilot's called tile), and one error (a shaking
	# aim would even out).
	var key := "crew_err_" + seat
	var n: int = ship.get_meta("bot_volley_" + seat, 0)
	var err: Array = ship.get_meta(key, [])
	if err.is_empty() or err[0] != n:
		var from: Vector3 = target.to_local(ship.global_position)
		var part := -1
		for i in target.cells.size():
			if target.hp[i] > 0.0 and (part < 0 or target.cell_pos(i).distance_squared_to(from) < target.cell_pos(part).distance_squared_to(from)):
				part = i
		err = [n, Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * CrewDrones.AIM_ERROR, part]
		ship.set_meta(key, err)
	var point: Vector3 = target.global_transform * target.cell_pos(err[2]) if err[2] >= 0 and err[2] < target.cells.size() else target.global_position
	var aim: Vector3 = ((point - ship.global_position + lead).normalized() + err[1]).normalized()
	var ready: bool = BotAim.seat_ready(ship, seat)
	var since: float = ship.get_meta("crew_ready_" + seat, -1.0)
	if not ready:
		since = -1.0
	elif since < 0.0:
		since = arena._time
	ship.set_meta("crew_ready_" + seat, since)
	var fires: bool = ready and arena._time - since >= float(w.charge) * CrewDrones.PATIENCE and not BotAim.holds(ship, weapon, target, arena) \
		and dist < engage_range(ship, seat, target) and _clear_shot(ship, seat, aim)
	return {"aim": aim, "volley": _volley(ship, seat, fires), "tractor": 0.0, "reel": 0.0, "hold_probe": BotAim.probe_waits(ship, target)}


## A gunner with no ship to shoot takes the nearest enemy drone its guns can
## bear on, or {}. Rockets are not spent on drones.
static func _at_drone(ship: Node, seat: String, arena: Node) -> Dictionary:
	var w: Dictionary = Defs.WEAPONS[_weapon_for(ship, seat)]
	if float(w.get("damage", 0.0)) <= 0.0 or w.type == Defs.Dmg.ROCKET:
		return {}
	var best := {}
	var far := minf(engage_range(ship, seat), DRONE_RANGE)
	var gun: Vector3 = _gun_at(ship, seat)   # some metres off the ship's middle, and a drone is only hit within 2.5
	for e in OutDrones.foes(arena, ship):
		var at: Vector3 = OutDrones.world(e[0], e[0].house_drones[e[1]])
		var d := at.distance_to(ship.global_position)
		if d >= far:
			continue
		var to: Vector3 = OutDrones.meet(e[0], e[1], ship, gun, Clarity.speed(w)) - gun
		var aim := (to.normalized() + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * (CrewDrones.AIM_ERROR if NpcHands.on(ship) else AIM_ERROR)).normalized()
		if _clear_shot(ship, seat, aim):
			far = d
			best = {"aim": aim}
	if not best.is_empty():
		best["volley"] = _volley(ship, seat, true)
	return best



## A gunner shoots at something small on its way, if the gun bears: {} = not this one.
static func shoot_at(ship: Node, seat: String, at: Vector3, vel: Vector3, _arena: Node) -> Dictionary:
	var w: Dictionary = Defs.WEAPONS[_weapon_for(ship, seat)]
	if float(w.get("damage", 0.0)) <= 0.0 or w.type == Defs.Dmg.ROCKET:
		return {}
	var gun: Vector3 = _gun_at(ship, seat)
	if at.distance_to(gun) > float(w.range):
		return {}
	var to: Vector3 = at + (vel - ship.velocity) * (at.distance_to(gun) / Clarity.speed(w)) - gun
	var aim := (to.normalized() + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * AIM_ERROR).normalized()
	if not _clear_shot(ship, seat, aim):
		return {}
	return {"aim": aim, "volley": _volley(ship, seat, true)}


## The part this seat aims at for its weapon's purpose (BotAim), told to the
## ship's aim assist too; -1 = the ship's TARGET PART. A human's call wins.
static func _aim_part(ship: Node, seat: String, weapon: String, target: Node, arena: Node) -> int:
	var m := -1
	if not (arena._has_human(ship.ship_id) and ship.target_module >= 0):
		m = BotAim.part_for(ship, seat, BotAim.effect_gun(ship, seat, weapon), target, arena)
	ship.seat_part[seat] = [m, target.ship_id, Engine.get_physics_frames()]
	return m


## Bots hold fire when the line would hit an ally or none of the seat's guns
## can bear (friendly fire is full, G).
static func _clear_shot(ship: Node, seat: String, aim: Vector3) -> bool:
	var any := false
	for i in ship.parts_of("weapon"):
		if ship.seat_of[i] != seat or ship.hp[i] <= 0.0 or not Defs.MODULES[ship.types[i]].has("weapon"):
			continue
		var dir: Vector3 = Gunnery.fire_dir(ship, i, aim)
		if Gunnery.can_bear(ship, i, dir) != "":
			continue
		if Gunnery.friendly_fire() and Gunnery.ally_hit(ship, i, dir):
			return false
		any = true
	return any


## Bots fire full volleys only: they wait until every gun of the seat is charged.
static func _volley(ship: Node, seat: String, want: bool, bombs := true) -> int:
	if seat == "helm" and NpcHands.on(ship):
		want = NpcHands.waited(ship, BotAim.seat_ready(ship, seat, bombs), float(Defs.WEAPONS[_weapon_for(ship, seat)].charge)) and want
	var key := "bot_volley_" + seat
	var n: int = ship.get_meta(key, 0)
	if Net.settings.get("bots", 1) == Net.BOTS_MOVING_DUMMIES:
		return n  # Moving target dummies never shoot.
	if want and BotAim.seat_ready(ship, seat, bombs) and (not FieldPost.is_post(ship) or FieldPost.turn_of(ship, seat)):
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
	for i in ship.parts_of("weapon"):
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


## Vision 19 Dec: on by default; --bot-no-broadside = the old nose-on close.
static var broadside_in_reach: bool = not "--bot-no-broadside" in OS.get_cmdline_user_args()


## The side (ship-local, level) with the most firepower whose guns reach
## dist; ZERO when nothing reaches yet.
static func _reach_side(ship: Node, target: Node, dist: float) -> Vector3:
	var score := {}
	for i in ship.parts_of("weapon"):
		var md: Dictionary = Defs.MODULES[ship.types[i]]
		if ship.hp[i] <= 0.0 or not md.has("weapon") or Defs.family(ship.types[i]) == "pd" or not Defs.WEAPONS.has(md.weapon):
			continue
		var w: Dictionary = Defs.WEAPONS[md.weapon]
		if w.has("kind"):
			continue   # tractors and beams are not the opening shot
		var f: Vector3 = Gunnery.gun_dir(ship, i)
		if absf(f.y) > 0.5:
			continue
		var fly: float = _homing_flight(w) if w.has("homing") else FIRE_FLIGHT_UNGUIDED
		if target != null and "velocity" in target and target.velocity.length() < STILL_SPEED:
			fly = INF
		if minf(float(w.get("range", 0.0)), Clarity.speed(w) * fly) < dist:
			continue
		var k := Vector3(roundf(f.x), 0.0, roundf(f.z))
		score[k] = score.get(k, 0.0) + float(w.damage) * float(w.get("burst", 1)) * float(w.get("barrels", 1)) / maxf(0.5, float(w.charge))
	var best := Vector3.ZERO
	var bv := 0.0
	for k in score:
		if score[k] > bv * (1.0 if best != Vector3(0, 0, -1) else SIDE_STICKY):
			bv = score[k]
			best = k
	return best


## Where a bot likes to fight a target: a few lengths of the bigger ship.
## Clarity's lock camera uses the same number (knob agreed with clarity).
static func preferred_range(ship: Node, target: Node) -> float:
	if ship.has_meta("tutorial_pirate"):
		return TUTORIAL_RANGE   # Flight School: pirates keep a gentle distance
	var length: float = 2.0 * maxf(ship.radius, target.radius if target else 0.0)
	var pref := clampf(length * PREFERRED_LENGTHS, PREFERRED_MIN, PREFERRED_MAX)
	pref = maxf(pref, Defs.BOMB_KEEP) if BotAim.has_bombs(ship) else pref
	return minf(pref, STUN_FROM) if BotAim.stun_loaded(ship) else pref


const CRASH_S := 3.0       # a pilot looks this far ahead, s
const CRASH_ROOM := 14.0   # m to spare between the hulls
const CRASH_FAST := 20.0   # m/s towards each other: slower does little

## Going on like this the two hulls meet. Two Darts boosted nose on into each
## other: both cockpits gone after 6 s, 9 fights of 12 (24 Dec).
static func about_to_crash(ship: Node, target: Node) -> bool:
	var at: Vector3 = target.global_position - ship.global_position
	var v: Vector3 = target.velocity - ship.velocity
	if at.normalized().dot(-v) < CRASH_FAST:
		return false
	var when := -at.dot(v) / v.length_squared()
	return when < CRASH_S and (at + v * when).length() < ship.radius + target.radius + CRASH_ROOM


## A loaded stun EMP brings its ship this close, m: from 230 m it was never
## fired (QA round 63).
const STUN_FROM := 140.0


static func dist_to(a: Node, b: Node) -> float:
	return a.global_position.distance_to(b.global_position)


const TILES := ["laser", "cannon", "rocket", "thruster", "shield", "reactor", "helm", "bridge", "command"]

## A chaser goes for a runner's thrusters, and for its jump drive while that charges and a
## shot from here meets it (vision, 29 Dec: pointing at a drive behind the whole hull
## stopped no jump). Covered again, it goes back to what it shot at before.
static func _stop_runner(ship: Node, target: Node) -> void:
	var tm: int = ship.target_module
	var kind: String = Defs.family(target.types[tm]) if tm >= 0 and tm < target.types.size() and target.hp[tm] > 0.0 else ""
	var free: Array = DriveMark.drives(target).filter(func(i): return DriveMark.meets(target, i, ship.global_position)) if target.jump_charge > 0.0 else []
	if not free.is_empty():
		if kind != "jump":
			ship.set_meta("before_drive", tm)
			ship.target_module = free[0]
		return
	if kind == "jump":
		tm = int(ship.get_meta("before_drive", -1))
		kind = Defs.family(target.types[tm]) if tm >= 0 and tm < target.types.size() and target.hp[tm] > 0.0 else ""
	if kind == "thruster":
		ship.target_module = tm
		return
	var tt := _pick_tile(target, ["thruster"])
	ship.target_module = tt if tt >= 0 else tm


static func _pick_tile(target: Node, families := TILES) -> int:
	var options := []
	for i in target.types.size():
		if target.hp[i] > 0.0 and Defs.family(target.types[i]) in families:
			options.append(i)
	return options.pick_random() if options else -1


## A base's staff look again this often whether their part still faces them, s.
const STAFF_LOOK := 5.0


## The Outpost's staff turn to the next raider in reach every STAFF_SHARE: all fire
## on one ship killed one of three corvettes while the others had no scratch
## (controls, 28 Dec).
const STAFF_SHARE := 10.0

## May the Outpost's staff call the ship (part: the part) to shoot at? Always with
## nobody of the team aboard, else only while the call is still their own: what a
## person marks stays, and the whole crew shoots at it. Until 29 Dec they took it
## back every ten seconds, and with a person at a gun they called no part at all:
## the vault fell sooner than with nobody home (crew's raid).
static func _staff_may(base: Node, arena: Node, part: bool) -> bool:
	if not arena._has_human(base.ship_id):
		return true
	return base.target_module in [-1, base.get_meta("staff_call", -9)] and (part or base.target_id == base.get_meta("staff_ship", 0))


## A person aboard chose the ship or the part: the staff follow from now on.
static func person_called(ship: Node) -> void:
	ship.remove_meta("staff_ship")
	ship.remove_meta("staff_call")


static func _share_fire(base: Node, target: Node, arena: Node) -> Node:
	var now := Engine.get_physics_frames()
	if now - int(base.get_meta("staff_turn", -100000)) < STAFF_SHARE * Engine.physics_ticks_per_second:
		return target
	base.set_meta("staff_turn", now)
	var near := []
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team != base.team and arena.same_space(base, s) and dist_to(base, s) < Defs.WEAPONS.laser_base.range and sees(base, s, arena):
			near.append(id)
	if near.size() < 2:
		return target
	near.sort()
	base.target_id = near[(near.find(target.ship_id) + 1) % near.size()]
	base.target_module = -1
	base.set_meta("staff_ship", base.target_id)
	return arena.ships[base.target_id]


## A part the base can really hit from here: nothing of the raider stands in
## front of it. Staff who picked any part shot for minutes at a stern engine
## through the whole hull, and the raider left unhurt (1 raid in 5).
static func _staff_part(base: Node, target: Node) -> int:
	if not FieldPost.is_post(base):
		return _open_part(base, target, Outpost.STAFF_AIM)
	if str(target.design.get("class", "")) in Defs.WEAPONS.laser_heavy.tracks:
		return _open_part(base, target, FieldPost.STAFF_AIM_BIG)
	return FieldPost.staff_part(base, target)


## A post stands still and so does who fights it: a gun on its far side stayed
## out of reach for minutes (GitHub, 25 Dec). --raid-any-part = the old way;
## --raid-look = against an Outpost too.
static func looks_again(target: Node) -> bool:
	if FieldPost.is_post(target):
		return not "--raid-any-part" in OS.get_cmdline_user_args()
	return target.design.get("base", false) and "--raid-look" in OS.get_cmdline_user_args()


static func _open_part(base: Node, target: Node, want: Array) -> int:
	var open := []
	for i in target.types.size():
		if target.hp[i] > 0.0 and Defs.family(target.types[i]) in want and _open_to(base, target, i):
			open.append(i)
	return open.pick_random() if open else _pick_tile(target, want)


## Does the line from the base to part i of this ship reach it first?
static func _open_to(base: Node, target: Node, i: int) -> bool:
	if i < 0 or i >= target.hp.size() or target.hp[i] <= 0.0:
		return false
	var at: Vector3 = target.global_transform * target.cell_pos(i)
	var way: Vector3 = (base.global_position - at).normalized()
	return target.raycast_module(at + way * target.shield_radius() * 2.0, at) == i


## What a bot may know about an enemy ship is what a player in its seat
## could (vision 2026-12-17): in a galaxy, its team's contacts (sensors,
## scanner parts, nebula sight limits, shared like a player's map), or, for
## sides without a shared map (pirates), its own sensors. Test fights: all.
static func sees(ship: Node, s: Node, arena: Node) -> bool:
	if Cloak.hides(s, ship.team):
		return false
	var g = arena.get("galaxy")
	if g == null:
		return true
	if not arena.same_space(ship, s):
		return false
	var c = g.contacts.get(ship.team)
	if c != null:
		return s.ship_id in c
	var d: float = s.global_position.distance_to(ship.global_position)
	return d <= g.sensor_range(ship) and d <= VoidSight.reach(g, s)


## A silent post is left alone (somebody may want to take it) until a person
## aboard shoots at it: then this ship's gunners help to shoot it apart.
static func _shoots_apart(ship: Node, target: Node, arena: Node) -> bool:
	if not FieldPost.is_post(target) or not Hulk.is_wreck(target):
		return false
	var now := Defs.game_time()
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.ship != ship.ship_id or c.seat == "":
			continue
		var n: int = ship.inputs.get(c.seat, {}).get("volley", 0)
		var had: Dictionary = ship.get_meta("apart_by", {})
		if n != int(had.get(p, n)):
			ship.set_meta("apart_t", now)
		had[p] = n
		ship.set_meta("apart_by", had)
	return now - float(ship.get_meta("apart_t", -100.0)) < APART_HELP


static func _target(ship: Node, arena: Node):
	var bot_posts := BotPosts.of(arena)
	var rules = arena.get("match_rules")
	var best = null
	var best_d := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == ship.team or s.global_position.distance_squared_to(ship.global_position) >= best_d:
			continue   # a nearer one is found already
		if s.alive and not s.stowed and arena.same_space(s, ship):
			# NPC haulers are fair game for pirates only; team bots leave
			# them alone (players may still attack them).
			if s.team == Haulers.TRADER_TEAM and ship.team != 8:
				continue
			if s.team == Finds.TEAM or arena.team_out(s.team):
				continue   # abandoned ships: nobody is aboard to fight
			if s.has_meta("lesson_target") and not arena._has_human(ship.ship_id):
				continue   # a lesson's ship is the player's: friends leave it whole
			if not sees(ship, s, arena):
				continue
			if rules and rules.scout_spares(ship, s):
				continue
			if ship.has_meta("board_trip") and not BotBoard.trip_fights(arena, ship, s):
				continue   # out to board a miner: neither the Outpost nor a chase after a shuttle
			if bot_posts and (FieldPost.is_post(s) or BotPosts.is_nest(s)) and not bot_posts.may_shoot(ship, s):
				continue   # a field post is a raid, not a chance meeting
			var d: float = s.global_position.distance_squared_to(ship.global_position)
			if d < best_d:
				best_d = d
				best = s
	return best


static func _weapon_for(ship: Node, seat: String) -> String:
	for i in ship.parts_of("weapon"):
		if ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon"):
			return Defs.MODULES[ship.types[i]].weapon
	return "laser"


## Dev (--duel-human): a stand-in for a person who sees the Halberd wind up at
## them and turns the strongest shield to it.
static func _halberd_ready(foe: Node, dist: float) -> bool:
	for i in foe.types.size():
		if foe.types[i] == "halberd" and foe.hp[i] > 0.0 and i < foe.charges.size():
			return dist < float(Defs.WEAPONS.halberd.range) and not foe.wind.is_empty()
	return false


static func _strongest_arc(ship: Node) -> Vector3:
	var best := -1
	for a in ship.shield_arc_hp.size():
		if ship.shield_arc_hp[a] > 1.0 and (best < 0 or ship.shield_arc_hp[a] > ship.shield_arc_hp[best]):
			best = a
	return ship.arc_dir(best) if best >= 0 else _best_side(ship)


## Damage per second of one gun; guns that only switch things off count by BotAim.WORTH.
static func gun_worth(weapon: String) -> float:
	var w: Dictionary = Defs.WEAPONS[weapon]
	return (float(w.damage) + float(BotAim.WORTH.get(BotAim.effect(weapon), 0.0))) * float(w.get("burst", 1)) * float(w.get("barrels", 1)) / maxf(0.5, float(w.charge))


## Damage per second of a ship's working guns (point defence left out).
static func firepower(ship: Node) -> float:
	var v := 0.0
	for i in ship.types.size():
		var md: Dictionary = Defs.MODULES[ship.types[i]]
		if ship.hp[i] <= 0.0 or not md.has("weapon") or Defs.family(ship.types[i]) == "pd" or ShipSystems.mag_dead(ship, i):
			continue
		v += gun_worth(md.weapon)
	return v


## True while a ship's bot pilot is running from a fight (other bots read it
## to go for the runner's thrusters).
static func is_fleeing(ship: Node, _arena: Node) -> bool:
	return ship.get_meta("bot_flee", false)


static func _wants_flee(ship: Node, target: Node, dist: float, arena: Node) -> bool:
	if ship.has_meta("tutorial_pirate") or ship.has_meta("tutorial_safe") or arena._has_human(ship.ship_id):
		return false
	if not ship.has_family("thruster"):
		return false   # bases and buoys can't run
	if ship.get_meta("bot_flee", false):
		# Safe and armed again (crew fixed the guns): think again. A ship
		# with no working guns stays away.
		if not target.alive or (dist > FLEE_SAFE and firepower(ship) > 0.0 and not Saws.spent(ship)):   # nor one whose saw is gone: it changed its mind sixty times a second
			ship.set_meta("bot_flee", false)
		return ship.get_meta("bot_flee", false)
	var mine := firepower(ship)
	var theirs := firepower(target)
	if Saws.spent(ship) and mine < theirs:
		mine = 0.0
	var hull: float = ship.rest_fraction()
	# Every bot pilot has its own nerve (vision: players can't count on the
	# moment): +-0.12 around FLEE_HEALTH, fixed per ship.
	var nerve: float = FLEE_HEALTH + (float((ship.ship_id * 7919) % 25) / 100.0 - 0.12)
	# Guns that only switch things off win nothing alone: stay beside a
	# friend with real guns, leave without one.
	if theirs > 0.0 and BotAim.breaks_nothing(ship) and not BotAim.has_friend(ship, arena):
		mine = 0.0
	var flee: bool = (mine <= 0.0 and theirs > 0.0) or (hull < nerve and theirs > 0.0 and (mine < theirs * FLEE_GUN_SHARE or hull < target.rest_fraction() - FLEE_HULL_GAP))
	if flee:
		ship.set_meta("bot_flee", true)
		arena.log_event("flee", {"ship": ship.display_name(), "hull": snappedf(hull, 0.01), "guns": snappedf(mine, 0.1), "vs": snappedf(theirs, 0.1)})
	return flee


## Run: tail to the enemy, full thrust, swing a little so shots must lead.
## Rear guns (gunner seats) keep shooting; the pilot doesn't.
static func _flee(ship: Node, target: Node, to: Vector3) -> Dictionary:
	if to.length() > FLEE_SAFE:
		return {"move": Vector3.ZERO, "turn": Vector3.ZERO, "volley": ship.get_meta("bot_volley_helm", 0)}
	# Run toward help when an ally is near (and not past the chaser),
	# otherwise straight away from the chaser.
	var run_dir: Vector3 = -to.normalized()
	var arena = Gunnery.arena
	if arena:
		var best_d := 2000.0
		for id in arena.ships:
			var a = arena.ships[id]
			if a == ship or not a.alive or a.team != ship.team or not arena.same_space(a, ship):
				continue
			var rel: Vector3 = a.global_position - ship.global_position
			if rel.length() < best_d and rel.normalized().dot(to.normalized()) < 0.3:
				best_d = rel.length()
				run_dir = rel.normalized()
	# Never run out past the system's edge (vision): near it, run along it
	# and back inward instead.
	var gx = arena.get("galaxy") if arena else null
	if gx:
		var sys: int = gx.ship_system(ship)
		var rel_c: Vector3 = ship.global_position - gx.to_world(sys, Vector3.ZERO)
		var r_sys: float = GalaxyGen.radius_of(gx.system(sys))
		if rel_c.length() > r_sys * 0.85 and run_dir.dot(rel_c.normalized()) > 0.0:
			run_dir = (run_dir - rel_c.normalized() * (run_dir.dot(rel_c.normalized()) + 0.5)).normalized()
	var hiding := Cloak.on(ship)
	run_dir = Cloak.bot_way(ship, run_dir)
	var cloaks := Cloak.bot_taps(ship, target, arena) if arena else 0
	hiding = hiding or cloaks != int(ship.get_meta("cloak_taps", cloaks))
	var away: Vector3 = (ship.global_basis.inverse() * run_dir).normalized()
	var turn := Vector3(clampf(away.y * 1.6, -1, 1), clampf(-away.x * 1.6, -1, 1), 0.0)
	if away.z > 0.0:
		turn.y = 1.0 if away.x <= 0.0 else -1.0
	# A runner with a jump drive starts an emergency jump (galaxy only; the
	# chaser stops it by hitting the drive or holding on with hook/tractor).
	var ej: int = ship.get_meta("bot_ejump", 0)
	if ship.jump_charge <= 0.0 and Gunnery.arena and Gunnery.arena.get("galaxy") != null:
		var t_try: float = ship.get_meta("bot_ej_try", -100.0)
		var now := Time.get_ticks_msec() / 1000.0
		if now - t_try > 6.0:
			ship.set_meta("bot_ej_try", now)
			ej += 1
			ship.set_meta("bot_ejump", ej)
	var move := Vector3(0.0, 0.0, -1.0)
	move.x = sin(Time.get_ticks_msec() / 1000.0 * 0.7 + ship.ship_id) * 0.35
	var k := 1.0 - exp(-STICK_EASE / float(Engine.physics_ticks_per_second))
	var pm: Vector3 = ship.get_meta("bot_move", move)
	var pt: Vector3 = ship.get_meta("bot_turn", turn)
	move = pm.lerp(move, k)
	turn = pt.lerp(turn, k * 1.5)
	ship.set_meta("bot_move", move)
	ship.set_meta("bot_turn", turn)
	# Runners boost away whenever they can.
	return {"move": move, "turn": turn, "volley": ship.get_meta("bot_volley_helm", 0), "ejump": ej, "boost": not hiding, "cloak": cloaks}


static func _has_boosters(ship: Node) -> bool:
	return ship.has_family("booster")


## How often this bot has tapped K for a mine: once more when one is worth it.
static func _mine_taps(ship: Node, arena: Node) -> int:
	var n: int = ship.get_meta("bot_mines", 0)
	if ship.count_alive("mines") > 0 and n == int(ship.get_meta("mine_seen", 0)) and Mines.bot_lays(arena, ship):
		n += 1
		ship.set_meta("bot_mines", n)
	return n

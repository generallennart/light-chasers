class_name FarmBot
## Bot pilot for ships with mining lasers: fly to the nearest rock (or wreck)
## with something left, hover while the miners work, go home to a dock when
## the hold is full, unload, repeat. Used for empty helms in economy matches
## and by the headless economy and greed tests.

const HOVER := 28.0       # metres from the rock's surface
const FULL := 0.95
const TRIP := 1200.0      # metres a farmer flies happily for a rock
const CRUISE_MIN := 250.0 # metres left worth a cruise
const WRECK_MIN_RATE := 0.6   # salvage share worth stopping for (own 0.95, derelict 0.6, enemy 0.35)


## Whether this ship should farm instead of fight.
static func wants(ship: Node, econ: Node) -> bool:
	return "mining" in ship.types and ship.has_family("cargo") and not econ.is_base(ship)


static func think(ship: Node, seat: String, arena: Node, econ: Node) -> Dictionary:
	if seat != "helm" or not ship.alive:
		return {}
	var cap: float = econ.capacity(ship)
	var full: bool = cap <= 0.0 or econ.used(ship.ship_id) >= cap * FULL or ship.has_meta("hold_full")
	var dest := Vector3.INF
	var stop := 0.0
	var state: String = ship.get_meta("farm_state", "mine")
	if full or ship.has_meta("retiring"):
		state = "home"
		ship.set_meta("farm_rock", -1)  # pick afresh next trip (what the team needs)
	elif state == "home" and econ.used(ship.ship_id) < 1.0:
		state = "mine"
	if state == "home":
		var best = null
		# Space-local: a base in this system first (distances across systems
		# mean nothing once they are stacked), else any.
		var my_sys: int = econ.sys_of(ship)
		var best_key := INF
		for b in econ.team_bases(ship.team):
			var key: float = b.global_position.distance_to(ship.global_position) + (0.0 if Economy.same_sys(my_sys, econ.sys_of(b)) else 1e9)
			# No dock works: it waits beside the base, where its load helps to
			# pay for a new one (BaseStaff). It hung at its rock instead.
			if b.count_alive("dock") <= 0:
				key += 1e10
			if key < best_key:
				best_key = key
				best = b
		if best:
			dest = best.global_position
			stop = best.radius + EconDefs.DOCK_RANGE * 0.5
	if state == "mine" or dest == Vector3.INF:
		var t := _pick(ship, arena, econ)
		if t.is_empty():
			ship.set_meta("farm_state", state)
			return {"move": Vector3.ZERO, "turn": Vector3.ZERO}
		dest = t[0]
		stop = t[1] + HOVER
	ship.set_meta("farm_state", state)
	var way := steer(ship, arena, dest, stop)
	var rise := GunCut.rise(arena, ship) if state == "mine" and ship.global_position.distance_to(dest) < stop + 15.0 else 0.0
	if rise != 0.0:
		var local: Vector3 = (ship.global_basis.inverse() * (dest - ship.global_position)).normalized()
		if local.z < -0.5:
			way.turn.x = clampf((local.y - rise) * 3.0, -1.0, 1.0)
	return way


## Nearest rock or wreck with material, sticky so the bot does not dither.
static func _pick(ship: Node, arena: Node, econ: Node) -> Array:
	var bot_posts := BotPosts.of(arena)   # no rock under the guns of an enemy's field post
	var cur: int = ship.get_meta("farm_rock", -1)
	if cur >= 0 and cur < econ.rock_info.size() and econ.rock_info[cur].amount > 0.5 and econ.asteroids.minable(cur):
		if bot_posts == null or not bot_posts.covered(ship, arena.rocks[cur][0]):
			return [arena.rocks[cur][0], arena.rocks[cur][1]]
	# Wrecks close by, but only ones that pay at least WRECK_MIN_RATE: soak
	# 2026-12-10, farmers hovered for 10+ min over a 4,000-value enemy wreck
	# at the 0.35 enemy rate while 20,000 of rock sat in the system.
	var poor_wreck := []
	var ssys: int = econ.sys_of(ship)
	for w in econ.wreck_list():
		if Economy.same_sys(ssys, int(w.get("sys", -1))) and w.pos.distance_to(ship.global_position) < 400.0:
			if econ.salvage_rate(ship.team, int(w.get("team", ship.team))) >= WRECK_MIN_RATE:
				return [w.pos, w.radius]
			if poor_wreck.is_empty():
				poor_wreck = [w.pos, w.radius]
	# Mine what the team is short of: Volatiles should be about a third of
	# the stock by value (recipes need roughly that much).
	var stock: Dictionary = econ.team_refined(ship.team)
	EconDefs.add_to(stock, econ.team_raw(ship.team))
	var fv: float = stock.get("ferrite", 0.0)
	var vv: float = stock.get("volatiles", 0.0) * EconDefs.MATERIALS.volatiles.value
	var want := "volatiles" if vv < (fv + vv) * 0.35 else ("ferrite" if vv > (fv + vv) * 0.5 else "")
	# Ore the base can't take is a wasted trip: a farmer full of it waits at
	# the dock forever. Room per material at the team's bases (squares
	# kept free for the refinery count against ore).
	var room := {}
	for m in EconDefs.MATERIALS:
		room[m] = 0.0
		for b in econ.team_bases(ship.team):
			var free: int = econ.store().squares_total(b) - econ.store().squares_used(b) - econ.UNLOAD_RESERVE
			var have: float = econ.store().count(b, Items.ore(m))
			var partial: float = Items.squares_for(Items.ore(m), have) * Items.per_square(Items.ore(m)) - have
			room[m] += partial + maxf(0, free) * Items.per_square(Items.ore(m))
	var best := -1
	var best_d := INF
	var g = arena.get("galaxy")
	var here: int = g.ship_system(ship) if g != null and g.built else -1
	var hold_value: float = econ.capacity(ship) * 15.0 * 2.0   # squares x ore per square x ~value
	for k in econ.rock_info.size():
		var r: Dictionary = econ.rock_info[k]
		if r.amount <= 0.5 or r.get("kind", "rock") == "gas" or not econ.asteroids.minable(k) or Items.is_rare(r.material):
			continue
		if here >= 0 and int(r.get("system", here)) != here:
			continue   # galaxy: farm the system the ship is in (no blind jumps)
		if bot_posts and bot_posts.covered(ship, arena.rocks[k][0]):
			continue
		# Prefer rocks no other farmer of the team is on.
		var taken := false
		for id in arena.ships:
			var o = arena.ships[id]
			if o != ship and o.team == ship.team and o.get_meta("farm_rock", -1) == k:
				taken = true
		var d: float = arena.rocks[k][0].distance_to(ship.get_meta("farm_at", ship.global_position)) * (3.0 if taken else 1.0)
		if want != "" and r.material != want:
			d *= 4.0   # prefer what the team needs, but not across the system
		if room.get(r.material, 0.0) < 1.0:
			d *= 50.0  # the base is full of it
		# Long trips waste the hold's time: past TRIP metres the cost climbs.
		if d > TRIP:
			d = TRIP + (d - TRIP) * 3.0
		# A pebble is not worth the trip: weigh by how much of a hold it fills.
		var fill: float = r.amount * float(EconDefs.MATERIALS.get(r.material, {"value": 1.0}).value) / maxf(60.0, hold_value)
		d /= clampf(fill, 0.08, 1.0)
		if d < best_d:
			best_d = d
			best = k
	ship.set_meta("farm_rock", best)
	if best < 0:
		return poor_wreck   # nothing better to do: salvage it anyway
	return [arena.rocks[best][0], arena.rocks[best][1]]


## Simple flight toward a point, stopping at `stop` metres.
static func steer(ship: Node, arena: Node, dest: Vector3, stop: float) -> Dictionary:
	var bot_posts := BotPosts.of(arena)
	if bot_posts:
		dest = bot_posts.way(ship, dest)
	if arena.get("galaxy") and arena.galaxy.has_method("nav_local"):
		var nav: Vector3 = arena.galaxy.nav_local(ship.global_position, dest, ship.system)
		if nav != dest:
			dest = nav
			stop = 0.0   # tangled space: fly into the throat
		elif arena.galaxy.has_method("safe_detour"):
			var clear: Vector3 = arena.galaxy.way_round(ship, dest)
			if clear != dest:
				dest = clear
				stop = 0.0   # round the dust that would stop its cruise
			var way: Vector3 = arena.galaxy.safe_detour(ship.global_position, dest, 400.0, ship.system)
			if way != dest:
				dest = way
				stop = 0.0   # round a star or giant (QA r8)
	# ... and round every Outpost on the way: a fresh miner cruised into its own
	# at 65 m/s five seconds after it was printed and lost its mining laser (QA r44).
	var by_base := false
	var rules = arena.get("match_rules")
	if rules != null and rules.has_method("round_base"):
		var beside: Vector3 = rules.round_base(ship, dest)
		if beside != dest:
			dest = beside
			stop = 0.0
			by_base = true   # by hand until it is past
	var to: Vector3 = dest - ship.global_position
	var dist := to.length()
	var local: Vector3 = (ship.global_basis.inverse() * to).normalized()
	var turn := Vector3(clampf(local.y * 3.0, -1, 1), clampf(-local.x * 3.0, -1, 1), 0.0)
	if local.z > 0.0:
		# Target behind: keep swinging the way it started (no left/right flip-flop).
		var sw: float = ship.get_meta("swing", 1.0 if local.x <= 0.0 else -1.0)
		if absf(local.x) > 0.5:
			sw = 1.0 if local.x <= 0.0 else -1.0
		ship.set_meta("swing", sw)
		turn.y = sw
	elif ship.has_meta("swing"):
		ship.remove_meta("swing")
	var move := Vector3.ZERO
	var speed: float = ship.velocity.length()
	if dist > stop + 10.0:
		var facing := local.z < -0.8
		# Brake ahead of the stop point so the ship does not overshoot.
		move.z = -1.0 if facing and speed * 2.5 < dist - stop else 0.0
		if speed * 2.5 >= dist - stop:
			move = ship.global_basis.inverse() * (-ship.velocity.normalized()) * 0.8
	else:
		move = ship.global_basis.inverse() * (-ship.velocity) * 0.3
		move = move.limit_length(1.0)
	# A rock in the way: slide sideways past it while still facing the
	# destination (turning away instead made bots spin in place forever).
	var g = arena.get("galaxy")
	var ssys: int = g.ship_system(ship) if g != null else -1
	var info: Array = arena.rock_info if "rock_info" in arena else []
	var at: Vector3 = ship.global_position
	for ri in arena.rocks.size():
		var rk: Array = arena.rocks[ri]
		# Far off it cannot be in the way: most are, and this is the cheapest question.
		var near: float = rk[1] + ship.radius + 50.0
		if at.distance_squared_to(rk[0]) > 2.0 * near * near:
			continue
		if ssys >= 0 and ri < info.size() and int(info[ri].get("system", ssys)) != ssys:
			continue   # space-local: another system's rock is not in the way
		if rk[0].distance_to(dest) < 1.0:
			continue
		var rel: Vector3 = ship.global_basis.inverse() * (rk[0] - ship.global_position)
		var clear: float = rk[1] + ship.radius + 6.0
		if rel.z < 0.0 and rel.z > -(clear + 40.0) and Vector2(rel.x, rel.y).length() < clear and -rel.z < dist:
			var side := Vector2(-rel.x, -rel.y)
			if side.length() < 0.5:
				side = Vector2(1, 0)
			side = side.normalized()
			move.x = side.x
			move.y = side.y
			move.z = minf(move.z, 0.0) * 0.7
			break
	# Long legs: cruise like a player holding the key, and let go early enough
	# to coast in (a cruise runs out over 1.25 s of its speed). A laden miner
	# makes 7 m/s without it, so the last kilometre is cruised too.
	var cruise: bool = not by_base and dist - stop > maxf(CRUISE_MIN, speed * 1.6) and local.z < -0.9
	return {"move": move, "turn": turn, "cruise": cruise}

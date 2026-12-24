class_name BotDodge
## Bot pilots break away from a bomb thrown at them and from a ram's run-in,
## the way the warning tells a player to: nose across its way in, full boost.
## Like people they do not always look (vision 24 Dec): each volley of bombs and
## each run is noticed or not, once, and answered a moment later.

const LOOKS := 0.5       # share of bombs and rams a bot notices (knob; --bot-looks=0.8)
const REACT := 1.0       # s until it answers
const LATEST := 0.5      # s before the blow at which breaking away is no use any more


static var looks := -1.0


static func share() -> float:
	if looks < 0.0:
		looks = LOOKS
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--bot-looks="):
				looks = float(a.trim_prefix("--bot-looks="))
	return looks


## Whether this ship's pilot notices that one: the same answer all the way in.
## nth: a ram that came once is watched, so its next runs surprise less and
## less (half, three quarters, seven eighths ...).
static func notices(ship: Node, key: int, nth := 1) -> bool:
	if ship.has_meta("dev_no_look"):   # mirror duel check
		return false
	return float(absi(hash([luck(ship), ship.ship_id, key])) % 1000) < (1.0 - pow(1.0 - share(), nth)) * 1000.0


## Rolled once a match: without it ship 2 noticed the same volleys of ship 1 in
## every match (QA round 38).
static func luck(ship: Node) -> int:
	var arena = ship.get("arena_node")
	if arena == null:
		return 0
	if not arena.has_meta("bot_luck"):
		arena.set_meta("bot_luck", randi())
	return arena.get_meta("bot_luck")


## Which volley a bomb belongs to: bombs of one ship thrown within VOLLEY s are
## one, with one answer. Asked each on its own, seven volleys of three in eight
## were noticed (QA round 38).
const VOLLEY := 1.5

static func volley_of(ship: Node, id: int, thrower: int) -> int:
	var now := Defs.game_time()
	var known: Dictionary = ship.get_meta("bomb_volleys", {})   # thrower -> [volley, last new bomb at, {its bombs}]
	var v: Array = known.get(thrower, [0, -INF, {}])
	if not v[2].has(id):
		v = [v[0], now, v[2]] if now - float(v[1]) < VOLLEY else [int(v[0]) + 1, now, {}]
		v[2][id] = true
		known[thrower] = v
		ship.set_meta("bomb_volleys", known)
	return int(v[0]) * 1000 + thrower % 1000


## How often that ship has come at this one with its ram: a new run begins
## when the warning does, after a pause. Bots and people ram alike.
const RUN_PAUSE := 2.0

static func run_of(ship: Node, rammer: Node) -> int:
	var now := Defs.game_time()
	var seen: Dictionary = ship.get_meta("ram_runs_seen", {})   # rammer -> [runs, last warned at]
	var r: Array = seen.get(rammer.ship_id, [0, -INF])
	seen[rammer.ship_id] = [int(r[0]) + (1 if now - float(r[1]) > RUN_PAUSE else 0), now]
	ship.set_meta("ram_runs_seen", seen)
	return seen[rammer.ship_id][0]


## The way out (world direction), or ZERO: nothing comes, or nobody looked.
static func way_out(ship: Node, arena: Node) -> Vector3:
	if ship.has_meta("tutorial_pirate") or ship.has_meta("tutorial_safe") or arena._has_human(ship.ship_id):
		return Vector3.ZERO
	var from := Vector3.ZERO
	var soon := INF
	var key := 0
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if int(p.target) != ship.ship_id or not Defs.WEAPONS[p.weapon].has("turns"):
			continue
		var volley := volley_of(ship, int(id), int(p.owner))
		if not notices(ship, volley):
			continue
		var to: Vector3 = ship.global_position - p.pos
		var secs: float = to.length() / maxf(((p.vel as Vector3) - ship.velocity).dot(to.normalized()), 1.0)
		if secs < soon:
			soon = secs
			from = p.pos
			key = volley
	var ram := ShipSystems.ram_coming(ship, arena)
	if not ram.is_empty():
		var nth := run_of(ship, ram[1])
		var run: int = -(nth * 1000 + int(ram[1].ship_id) % 1000)
		if ram[0] < soon and notices(ship, run, nth):
			soon = ram[0]
			from = ram[1].global_position
			key = run
	if soon == INF or soon < LATEST:
		return Vector3.ZERO
	var now := Defs.game_time()
	if int(ship.get_meta("dodge_key", 0)) != key:
		ship.set_meta("dodge_key", key)
		ship.set_meta("dodge_from", now)
	if now - float(ship.get_meta("dodge_from")) < REACT:
		return Vector3.ZERO
	var line: Vector3 = (ship.global_position - from).normalized()
	var nose: Vector3 = -ship.global_basis.z
	var off: Vector3 = nose - line * nose.dot(line)
	if off.length() < 0.3:   # it comes from ahead or behind: to the side
		off = ship.global_basis.x * (1.0 if key % 2 == 0 else -1.0)
		off -= line * off.dot(line)
	return off.normalized()


## A ship with spike plates on its bow does not break away from a ram: it turns
## the plates to it and stands, as long as it can still come round in time.
const COME_ROUND := 1.3     # its turning takes this much longer than angle / rate

static func bow_plates(ship: Node) -> bool:
	var bow := INF
	for c in ship.cells:
		bow = minf(bow, c.z)
	return range(ship.types.size()).any(func(i): return ship.hp[i] > 0.0 and ship.cells[i].z == bow and Defs.MODULES[ship.types[i]].get("spiked", false))


## The helm that meets the ram coming at it, {} when it had better break away.
static func meets(ship: Node, arena: Node) -> Dictionary:
	if not bow_plates(ship):
		return {}
	var ram := ShipSystems.ram_coming(ship, arena)
	if ram.is_empty():
		return {}
	var to: Vector3 = (ram[1].global_position - ship.global_position).normalized()
	var left: float = (-ship.global_basis.z).angle_to(to)
	if left / maxf(ship.turn_limits(ship.turn_thrusters(), float(ship.types.size())).x, 0.05) * COME_ROUND > float(ram[0]) + 0.5 and left > 0.6:
		return {}
	# The nose held on it, like a pilot who locked on.
	return {"pilot": 1, "heading": to, "move": Vector3.ZERO, "boost": false, "volley": ship.get_meta("bot_volley_helm", 0)}


static func think(ship: Node, off: Vector3) -> Dictionary:
	var local: Vector3 = ship.global_basis.inverse() * off
	var turn := Vector3(clampf(local.y * 2.5, -1, 1), clampf(-local.x * 2.5, -1, 1), 0.0)
	return {"move": local, "turn": turn, "volley": ship.get_meta("bot_volley_helm", 0), "boost": true}


# --- An antimatter warhead (Warhead) --------------------------------------------------

const BOT := preload("res://scripts/combat/bot.gd")
const WAR_NEAR := 550.0   # m from which a bot sees it for what it is

## The warhead on its way to this ship, once it was noticed and thought about,
## {} = none.
static func warhead_in(ship: Node, arena: Node) -> Dictionary:
	if ship.has_meta("tutorial_pirate") or ship.has_meta("tutorial_safe"):
		return {}
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.weapon != Warhead.WEAPON or int(p.owner) == ship.ship_id or not arena._shot_in(p, ship):
			continue
		var to: Vector3 = ship.global_position - p.pos
		if to.length() > WAR_NEAR or (int(p.target) != ship.ship_id and Geometry3D.get_closest_point_to_segment(ship.global_position, p.pos, p.pos + p.vel * 12.0).distance_to(ship.global_position) > Warhead.REACH + ship.radius):
			continue
		if not notices(ship, 9000000 + int(id)):
			continue
		var key := "war_seen_%d" % int(id)
		if not ship.has_meta(key):
			ship.set_meta(key, Defs.game_time())
		if Defs.game_time() - float(ship.get_meta(key)) >= REACT:
			return p
	return {}


## Guns on it if it is in their arc; the pilot turns a raised shield to it,
## without one the pilot's own guns; with neither it is full boost away.
static func answer(ship: Node, seat: String, p: Dictionary, arena: Node) -> Dictionary:
	if seat != "helm":
		return BOT.shoot_at(ship, seat, p.pos, p.vel, arena)
	if arena._has_human(ship.ship_id):
		return {}
	var to: Vector3 = (p.pos - ship.global_position).normalized()
	for a in ship.shield_arc_hp.size():
		if ship.shield_arc_hp[a] > 1.0:
			var side := BOT._strongest_arc(ship)
			var face: Vector3 = Basis(Vector3.UP, atan2(-side.x, -side.z)).inverse() * (ship.global_basis.inverse() * to)
			var turn := Vector3(clampf(face.y * 2.5, -1, 1), clampf(-face.x * 2.5, -1, 1), 0.0)
			if face.z > 0.0:
				turn.y = 1.0 if face.x <= 0.0 else -1.0
			return {"move": Vector3.ZERO, "turn": turn, "volley": ship.get_meta("bot_volley_helm", 0)}
	# Nobody outruns it from less than 600 m (counted: 13 m/s against 45), so a
	# pilot with guns turns them on it.
	if ship.seat_of.has("helm") and range(ship.types.size()).any(func(i): return ship.seat_of[i] == "helm" and ship.hp[i] > 0.0 and Defs.MODULES[ship.types[i]].has("weapon")):
		var at := think(ship, to)
		at.erase("boost")
		at.move = Vector3.ZERO
		at.merge(BOT.shoot_at(ship, "helm", p.pos, p.vel, arena), true)
		return at
	var away := think(ship, -to)
	if (ship.global_basis.inverse() * -to).z > 0.0:   # it comes from ahead: swing all the way round
		away.turn.y = 1.0 if away.turn.y >= 0.0 else -1.0
	return away

class_name BotDodge
## Bot pilots break away from a bomb thrown at them and from a ram's run-in,
## the way the warning tells a player to: nose across its way in, full boost.
## Like people they do not always look (vision 24 Dec): each bomb and each run
## is noticed or not, once, and answered a moment later.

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
static func notices(ship: Node, key: int) -> bool:
	return float(absi(hash([ship.ship_id, key])) % 1000) < share() * 1000.0


## The way out (world direction), or ZERO: nothing comes, or nobody looked.
static func way_out(ship: Node, arena: Node) -> Vector3:
	if ship.has_meta("tutorial_pirate") or ship.has_meta("tutorial_safe") or arena._has_human(ship.ship_id):
		return Vector3.ZERO
	var from := Vector3.ZERO
	var soon := INF
	var key := 0
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if int(p.target) != ship.ship_id or not Defs.WEAPONS[p.weapon].has("turns") or not notices(ship, int(id)):
			continue
		var to: Vector3 = ship.global_position - p.pos
		var secs: float = to.length() / maxf(((p.vel as Vector3) - ship.velocity).dot(to.normalized()), 1.0)
		if secs < soon:
			soon = secs
			from = p.pos
			key = int(id)
	var ram := ShipSystems.ram_coming(ship, arena)
	if not ram.is_empty() and ram[0] < soon:
		var run: int = -int(1000.0 * float(ram[1].get_meta("ram_run_from", 0.0))) - ram[1].ship_id
		if notices(ship, run):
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


static func think(ship: Node, off: Vector3) -> Dictionary:
	var local: Vector3 = ship.global_basis.inverse() * off
	var turn := Vector3(clampf(local.y * 2.5, -1, 1), clampf(-local.x * 2.5, -1, 1), 0.0)
	return {"move": local, "turn": turn, "volley": ship.get_meta("bot_volley_helm", 0), "boost": true}

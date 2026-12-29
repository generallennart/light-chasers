extends Node
## Guard: the fields of pure metal (PureFields) in a running match. Their rocks are marked, no
## home has one, a field post may stand beside each, and a Prospector that lies there for
## 12 minutes (behind a rock, where the star flares) keeps its hull.
## godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate --pirates=0 \
##   --no-bot-teams --systems=3 --seed=9 --pure-guard

const STAY := 720.0
const LEAST := 0.9

var rules: Node
var _bad := 0


func _check(ok: bool, what: String) -> void:
	print("  %s   %s" % ["ok" if ok else "BAD", what])
	_bad += int(not ok)


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	Engine.physics_ticks_per_second = 20
	var g: Node = rules.galaxy
	var arena: Node = rules.arena
	var econ: Node = arena.economy
	var fields: Array = g.data.get("pure", [])
	_check(not fields.is_empty(), "%d fields" % fields.size())
	var there := {}
	for info in econ.rock_info:
		if EconDefs.is_pure(info):
			var key := [int(info.system), int(info.pocket)]
			there[key] = there.get(key, 0) + 1
			if not g.system(int(info.system)).homes.is_empty():
				_check(false, "a home holds one")
	_check(there.size() == fields.size() and fields.all(func(f): return there.has([int(f[0]), int(f[1])])), "their rocks are marked, no others: %s" % there)
	var ships: Array = []
	for f in fields:
		var s: Dictionary = g.system(int(f[0]))
		var p: Dictionary = s.pockets[int(f[1])]
		var why := []
		var free := false
		for k in 8:
			var no: String = econ.posts.refusal(0, s.offset + p.pos + Vector3(600, 250, 0).rotated(Vector3.UP, TAU * k / 8.0), int(s.id))
			free = free or no == ""
			why.append(no)
		_check(free, "%s: a post may stand beside it %s" % [s.type, "" if free else why])
		var at: Vector3 = p.pos + Vector3(0, 700, 0)
		if s.type in PureFields.SHADE:
			var rock: Array = s.rocks.filter(func(r): return int(r[5]) == int(f[1]) and r[1] >= PureFields.SHADE_R)[0]
			at = rock[0] + (rock[0] as Vector3).normalized() * (float(rock[1]) * 1.3 + 45.0)
		var ship: Node = arena.ships[arena.spawn_ship_at(ships.size() % 2, "Prospector", DesignLib.get_design("Prospector"), s.offset + at, 0.0, int(s.id))]
		var still := {"pilot": 1, "lock": false, "heading": Vector3.FORWARD, "move": Vector3.ZERO, "turn": Vector3.ZERO, "volley": 0, "cruise": false}
		ship.set_meta("dev_helm", still)
		ship.set_meta("test_helm", still)
		ship.set_meta("least", 1.0)
		ship.set_meta("where", s.type)
		ships.append(ship)
	var t := 0.0
	while t < STAY:
		for ship in ships:
			if is_instance_valid(ship):
				var h: float = ship.health_fraction() if ship.alive else 0.0
				if h < float(ship.get_meta("least")) - 0.01:
					print("  %4.0f s %s hull %.2f, %d fires, %s" % [t, ship.get_meta("where"), h, ship.fires.size(), ship.get_meta("last_harm", "")])
					ship.set_meta("least", h)
		await get_tree().physics_frame
		t += 0.05
	for ship in ships:
		_check(is_instance_valid(ship) and float(ship.get_meta("least")) >= LEAST, "after 12 min beside the %s field: hull %.2f" % [ship.get_meta("where"), ship.get_meta("least")] if is_instance_valid(ship) else "a ship is gone")
	print("PURE GUARD %s" % ("PASS" if _bad == 0 else "FAIL"))
	get_tree().quit(1 if _bad else 0)

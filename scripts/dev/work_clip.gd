extends Node
## Dev: what mining sounds like (WorkSound), from the seat and on foot.
##   -- --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --work-clip [--shelled]
## A Gleaner at a rock: the laser and the pieces coming aboard; the hold fills;
## a wreck; then the same rock heard on foot, by the storage. --shelled = a fight starts at the rock.

var arena: Node
var _me: Node
var _to := Vector3.ZERO
var _spot := Vector3.ZERO
var _n := 0
var _shell := false


func _ready() -> void:
	process_physics_priority = 1000
	_go.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _say(t: String) -> void:
	print("WORK CLIP %.2f s  %s" % [Engine.get_frames_drawn() / 20.0, t])


## Beside `at`, nose on it, and still.
func _physics_process(_d: float) -> void:
	if _me == null or not is_instance_valid(_me) or _to == Vector3.ZERO:
		return
	_n += 1
	_me.global_position = _spot
	_me.velocity = Vector3.ZERO
	_me.global_basis = Basis.looking_at((_to - _spot).normalized(), Vector3.UP)
	_me.online.fill(1)
	if _shell and _n % 8 == 0:
		var at: Vector3 = _me.to_global(_me.cell_pos((_n / 8 * 7) % _me.cells.size()))
		arena._impact.rpc(at, arena.IMPACT_HULL, 0, -1, "", _me.ship_id, 0, 0.0, false, "cannon")


func _rock() -> int:
	var econ: Node = arena.economy
	var best := -1
	var far := INF
	for k in econ.rock_info.size():
		var r: Dictionary = econ.rock_info[k]
		if r.amount > 200.0 and econ.asteroids.minable(k) and int(r.get("system", -1)) in [-1, int(_me.system)] and arena.rocks[k][1] > 8.0:
			var d: float = _me.global_position.distance_to(arena.rocks[k][0])
			if d < far:
				far = d
				best = k
	return best


func _go() -> void:
	await _wait(4.0)
	get_viewport().disable_3d = "--blind" in OS.get_cmdline_user_args()
	var c: Dictionary = arena.crew[1]
	var dart: Node = arena.ships.get(c.ship)
	var id: int = arena.spawn_ship_at(c.team, "Gleaner", DesignLib.get_design("Gleaner"), dart.global_position + Vector3(0, 400, 0), 0.0, int(dart.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	_me = arena.ships.get(id)
	var econ: Node = arena.economy
	var k := _rock()
	if k < 0:
		_say("no rock")
		get_tree().quit(1)
		return
	_to = arena.rocks[k][0]
	_spot = _to + (_me.global_position - _to).normalized() * (float(arena.rocks[k][1]) + _me.radius + 25.0)
	_say("at rock %d (%s, %d left)" % [k, econ.rock_info[k].material, econ.rock_info[k].amount])
	if "--shelled" in OS.get_cmdline_user_args():
		await _wait(10.0)
		_shell = true
		_say("a fight starts")
		await _wait(6.0)
		_shell = false
		_say("and ends")
		await _wait(8.0)
		get_tree().quit()
		return
	await _wait(16.0)
	_say("on foot")
	arena.crew[901] = {"team": _me.team, "ship": id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}   # somebody has to fly on
	arena.request_stand()
	arena._sync_crew.rpc(arena.crew)
	await _wait(12.0)
	_say("the hold fills")
	econ.store().put(_me, "ferrite_ore", 1e6)
	await _wait(8.0)
	_say("a wreck, hold emptied (%s)" % [econ.hold_full(_me)])
	econ.store().stores.erase(id)
	_me.remove_meta("hold_full")
	var at := _spot + Vector3(0, 900, 0)
	econ.add_wreck(at, 12.0, {"ferrite": 500.0}, -1, null, true, [], Basis.IDENTITY, int(_me.system))
	_to = at
	_spot = at + Vector3(0, 0, _me.radius + 45.0)
	await _wait(14.0)
	econ.toggle_mining(id)
	econ.mining_off[id] = true
	_say("laser off")
	await _wait(3.0)
	get_tree().quit()

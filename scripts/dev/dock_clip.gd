extends Node
## Dev: what the dock and the yard sound like (DockSound).
##   -- --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --dock-clip [--yard] [--blind]
## A Gleaner comes to its dock with ore and a dented hull, and leaves. --yard: the
## yard, 100 m off outside and on foot beside it: a print, short of ferrite, on again, done.

var arena: Node
var _me: Node
var _spot := Vector3.INF


func _ready() -> void:
	process_physics_priority = 1000
	_go.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _say(t: String) -> void:
	print("DOCK CLIP %.2f s  %s" % [Engine.get_frames_drawn() / 20.0, t])


func _physics_process(_d: float) -> void:
	if _me != null and is_instance_valid(_me) and _spot != Vector3.INF:
		_me.global_position = _spot
		_me.velocity = Vector3.ZERO
		_me.online.fill(1)


func _go() -> void:
	await _wait(4.0)
	get_viewport().disable_3d = "--blind" in OS.get_cmdline_user_args()
	var econ: Node = arena.economy
	var c: Dictionary = arena.crew[1]
	var base: Node = econ.team_bases(c.team)[0]
	var yard: Vector3 = base.to_global(DockSound._yard_spot(base))
	var out: Vector3 = (yard - base.global_position).normalized() if yard.distance_to(base.global_position) > 1.0 else base.global_basis.x
	var far: Vector3 = base.global_position + out * (base.radius + 400.0)
	var id: int = arena.spawn_ship_at(c.team, "Gleaner", DesignLib.get_design("Gleaner"), far, 0.0, int(base.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(id)
	_spot = far
	econ.set_materials(base, {"ferrite": 900.0, "volatiles": 500.0, "lumen": 200.0, "biomass": 200.0})
	if not "--yard" in OS.get_cmdline_user_args():
		await _wait(3.0)
		econ.set_materials(base, {"ferrite": 200.0})   # room for the ore, or it waits for the refinery
		econ.store().put(_me, "ferrite_ore", 250.0)
		for i in 4:
			_me.set_module_hp.rpc(i, _me.max_hp[i] * 0.8)
		_say("docks, with ore and a dented hull")
		_spot = base.global_position + out * (base.radius + _me.radius + 40.0)
		await _wait(13.0)
		_say("leaves")
		_spot = far
		await _wait(4.0)
		print("DOCK CLIP DONE")
		get_tree().quit()
		return
	econ.mining_off[id] = true
	econ.order_print(c.team, "Dart")
	_say("a print begins, 100 m from the yard outside")
	_spot = yard + out * 100.0
	await _wait(12.0)
	_say("on foot, 8 m from the yard")
	arena.crew[901] = {"team": _me.team, "ship": id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	arena._put_on_foot(1, base.ship_id, DockSound._yard_spot(base) + Vector3(0, 0, 3))
	arena._sync_crew.rpc(arena.crew)
	await _wait(8.0)
	var had: Dictionary = econ.team_refined(c.team)
	econ.clear_materials(base)
	_say("material runs out")
	await _wait(10.0)
	econ.set_materials(base, had)
	_say("material is back")
	await _wait(8.0)
	for j in econ.prints:
		j.work = 1e6
	_say("the print is done")
	await _wait(6.0)
	print("DOCK CLIP DONE")
	get_tree().quit()

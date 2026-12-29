extends "res://scripts/dev/hired_shots.gd"
## Guard and stills: somebody waits at the loaded pod, and the pilot and the gunners
## read what they can do about it (BoarderNeeds, vision 28 Dec).
##   -- --offline --bots=0 --scenario=1 --my-ship=Wasp --enemy-ship=Vanguard --needs-guard[=DIR]

const MARA := 9601
const DANA := 9602
var _bad: Array = []
var _s: Node
var _foe: Node
var _off := Vector3(0, 0, -200)
var _why := ""      # what Mara's pod reckons, "" = it lands
var _guns := true
var _bay := Vector3.ZERO


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--needs-guard="):
			_dir = a.trim_prefix("--needs-guard=")
			DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if _foe == null or not is_instance_valid(_foe):
		return
	_foe.global_position = _s.global_transform * _off
	_foe.velocity = Vector3.ZERO
	_s.velocity = Vector3.ZERO
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) == "pd" and not _guns:
			_foe.hp[i] = 0.0
	if arena.crew.has(MARA) and int(arena.crew[MARA].walk) == _s.ship_id:
		arena.avatar_pos[MARA] = [_s.ship_id, _bay, 0.0, "" if _why == "" else "%s|%s|%d" % [BoarderNeeds.KIND, _why, _foe.ship_id]]


func _line() -> String:
	return arena.controller.ship_bar.asked_drawn


func _marks() -> int:
	var c: Node = arena.controller
	return maxi(c._split.pod_marks.size() if c._split_on() else 0, maxi(c._target_view.pod_marks.size() if c._target_view.visible else 0, c._markers.pod_marks.size() if c._markers.visible else 0))


func _case(n: String, why: String, line: String, marks: bool) -> void:
	_why = why
	await _wait(0.8)
	print("[needs] %s: '%s', %d marks" % [n, _line(), _marks()])
	if _line() != line:
		_bad.append("%s: it reads '%s', not '%s'" % [n, _line(), line])
	if (_marks() > 0) != marks:
		_bad.append("%s: %d marks" % [n, _marks()])
	if _dir != "":
		await _still(n)


## Somebody else at the helm, or nobody.
func _helm(on: bool) -> void:
	arena.crew[DANA] = {"team": _s.team, "ship": _s.ship_id if on else 0, "seat": "helm" if on else "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	if not on:
		arena.crew.erase(DANA)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)


## The pilot is gone while Mara stands at the pod: the cockpit comes first, so her
## request falls, and on her way her chip says where she goes (vision, 28 Dec).
func _nobody_flies() -> void:
	await _case("helm_taken", "shot", "MARA · shoot off point defence", true)
	await _helm(false)
	await _case("helm_empty", "shot", "", false)
	_why = ""
	var stood := _bay
	var goal := ShipInterior.seat_tile(_s, "helm")
	var far := CrewDoing.steps(_s, goal)
	var t := goal   # from the far end of the ship: the pod is next door to the cockpit here
	for x: Vector3i in far:
		if far[x] > far[t]:
			t = x
	_bay = ShipInterior.tile_center(t)
	await _wait(0.5)
	print("[needs] a way of %d tiles" % far[t])
	while far[t] > 1:
		for d: Vector3i in ShipInterior.NEIGHBOURS:
			if far.get(t + d, 9999) < far[t] and ShipInterior.connected(_s, t, t + d):
				t += d
				break
		_bay = ShipInterior.tile_center(t)
		await _wait(0.5)
	await _case("mara_goes", "", "", false)
	var chip := str(arena.controller.ship_bar.chip_low.get(MARA, ""))
	print("[needs] on her way: '%s', %d tiles left" % [chip, far[t]])
	if chip != "TO THE COCKPIT":
		_bad.append("Mara walks to the empty cockpit and her chip reads '%s'" % chip)
	_bay = stood
	await _helm(true)


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(2.0)
	_s = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _s.team:
			_foe = arena.ships[id]
	_foe.set_meta("tutorial_safe", true)
	_s.set_meta("tutorial_safe", true)
	_s.target_id = _foe.ship_id
	_bay = ShipInterior.tile_center(ShipInterior.nearest_walkable(_s, _s.cells[_s.types.find("pod")]))
	Net.players[MARA] = "Mara"
	Net.players[DANA] = "Dana"
	arena.crew[MARA] = {"team": _s.team, "ship": 0, "seat": "", "walk": _s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await _case("pilot_shot", "shot", "MARA · shoot off point defence", true)
	_s.target_id = 0   # not your target: it says whose
	await _case("pilot_other", "shot", "MARA · shoot off point defence, on RED Vanguard", true)
	_s.target_id = _foe.ship_id
	await _case("pilot_shield", "shield", "MARA · get round the shield", false)
	await _case("pilot_far", "far", "MARA · fly nearer", false)
	await _case("pilot_free", "", "", false)
	var gun: String = Array(_s.seats()).filter(func(k): return k.begins_with("gun"))[0]
	arena._put_in_seat(1, _s.ship_id, gun)
	await _helm(true)
	await _case("gunner_shot", "shot", "MARA · shoot off point defence", true)
	await _case("gunner_shield", "shield", "MARA · shoot the shield down", false)
	await _case("gunner_far", "far", "", false)   # nothing a gunner can do
	_off = Vector3(0, 0, -1500)
	await _wait(1.5)
	await _case("gunner_no_reach", "shot", "", false)
	_off = Vector3(0, 0, -200)
	await _nobody_flies()
	_guns = false   # shot off: nothing left to mark or to ask for
	await _case("gunner_done", "shot", "", false)
	var calls: int = arena.controller.ship_bar.calls
	print("[needs] %d calls" % calls)
	if calls != 4 and DisplayServer.get_name() != "headless":   # one for each thing asked, none for the same again
		_bad.append("%d calls for 4 requests" % calls)
	print("NEEDS GUARD ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)

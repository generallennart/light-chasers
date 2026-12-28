extends "res://scripts/dev/qa_session.gd"
## One person at a gun of a crewed ship, played with the real keys and the mouse,
## through one fight: does getting up when the line says so help the ship
## (vision, 28 Dec)? The rest of the crew are bots, on both sides.
##   -- --offline --scenario=1 --bots=1 --no-loading --ride --placed-crew
##      --my-ship=Vanguard --enemy-ship=Vanguard --playtest=gunner
##      [--hands=stay|rise] [--hands-seat=gun2] [--hands-secs=240]
## stay = never leaves the seat; rise = follows NO SHOT and the arrow on foot.
## Prints one HANDS line: seconds of each kind, jobs done, both ships' health.

var _rise := false
var _my_seat := "gun2"
var _limit := 240.0
var _did := {}
var _jobs := {}
var _began := -1.0
var _mine: Node = null
var _foe: Node = null
var _health := [1.0, 1.0]
var _what := "seated"


func _ready() -> void:
	super._ready()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hands="):
			_rise = a.get_slice("=", 1) == "rise"
		elif a.begins_with("--hands-seat="):
			_my_seat = a.get_slice("=", 1)
		elif a.begins_with("--hands-secs="):
			_limit = float(a.get_slice("=", 1))


func _physics_process(d: float) -> void:
	super._physics_process(d)
	if not _on():
		return
	if _began < 0.0:
		if _mine.last_hit > 0.0 or _mine.last_fired > 0.0:
			_began = now_s()
		return
	var c := me()
	var k := "on foot: " + _what
	if float(c.get("dead", 0.0)) > 0.0:
		k = "dead"
	elif c.get("seat", "") != "":
		k = ["seated, empty or off", "seated, no shot", "seated, a gun bears"][IdleGun.bears(arena, _mine, c.seat) + 1]
	_did[k] = float(_did.get(k, 0.0)) + d
	_health = [_mine.health_fraction(), _foe.health_fraction()]


func _on() -> bool:
	return is_instance_valid(_mine) and is_instance_valid(_foe) and _mine.alive and _foe.alive and _mine.wreck < 0.0 and _foe.wreck < 0.0 \
		and (_began < 0.0 or now_s() - _began < _limit)


func _run() -> void:
	await wait(2.0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_mine = ship()
	for s in arena.ships.values():
		if s.team != _mine.team and s.alive:
			_foe = s
	arena.request_seat(_mine.ship_id, _my_seat)
	await wait(0.5)
	await tap(KEY_T)
	while _on():
		if float(me().get("dead", 0.0)) > 0.0:
			key(KEY_W, false)
			key(Keybinds.key("fix"), false)
			await wait(0.5)
		elif me().get("seat", "") != "":
			await _at_the_gun()
		else:
			await _on_foot()
	var end := "open"
	if is_instance_valid(_mine) and (not _mine.alive or _mine.wreck >= 0.0):
		end = "lost"
		_health[0] = 0.0
	elif not is_instance_valid(_foe) or not _foe.alive or _foe.wreck >= 0.0:
		end = "won"
		_health[1] = 0.0
	var all := 0.0
	for k in _did:
		all += _did[k]
	var parts := PackedStringArray()
	for k in _did:
		parts.append("%s %d%%" % [k, roundi(100.0 * _did[k] / maxf(all, 0.1))])
	print("HANDS %s %s: %s after %d s, health %d%% to %d%% | %s | %s" % ["rise" if _rise else "stay", _my_seat, end, all, roundi(100.0 * _health[0]), roundi(100.0 * _health[1]), ", ".join(parts), _jobs])
	get_tree().quit(0)


## The sight follows the enemy as a hand does, a volley leaves when it is loaded.
func _at_the_gun() -> void:
	var cam := get_viewport().get_camera_3d()
	if target() == null:
		await tap(KEY_T)
	if cam != null and is_instance_valid(_foe):
		var v: Vector3 = cam.global_basis.inverse() * (_foe.global_position - cam.global_position).normalized()
		var off: Vector2 = Vector2(atan2(v.x, -v.z), -asin(clampf(v.y, -1.0, 1.0))) / ctl().AIM_SENS
		var e := InputEventMouseMotion.new()
		e.relative = (off * 0.3).limit_length(120.0)
		e.screen_relative = e.relative
		Input.parse_input_event(e)
	if _mine.seat_full_charge(_my_seat) >= 1.0 and IdleGun.bears(arena, _mine, _my_seat) == 1:
		await click(MOUSE_BUTTON_LEFT)
		_jobs["volleys"] = int(_jobs.get("volleys", 0)) + 1
	if _rise and ctl()._volley_bar.idle.line != "":
		_jobs["got up"] = int(_jobs.get("got up", 0)) + 1
		await wait(0.7)   # to read it
		if _on() and me().get("seat", "") != "":
			await tap(Keybinds.key("man"))
			await wait(0.4)
		return
	await frames(1)


## Up: what the arrow says, nothing else.
func _on_foot() -> void:
	var over: Control = ctl()._crew_overlay
	_what = "looking"
	await wait(0.3)
	if not _on() or walk_ship() != _mine:
		return
	var kind: String = str(over.troubles_said[0]) if not over.troubles_said.is_empty() else ""
	var job: int = over.job_part
	if kind in ["", "GUN", "COCKPIT"] or not over.jobs.has(job):
		_what = "back to the gun"
		if not await go_sit(_my_seat):
			await wait(0.3)
		return
	var goal: Vector3i = tile_of_module(_mine, job) if kind == "BROKEN" else (over.jobs[job][3] if over.jobs[job][3] is Vector3i else Interior.tile_of(over.jobs[job][3]))
	_what = "walking"
	if not await walk_to(goal, 12.0, "to_job"):
		await wait(0.3)
		return
	_what = "working"
	key(Keybinds.key("fix"), true)
	var t0 := now_s()
	while _on() and walk_ship() == _mine and now_s() - t0 < 15.0:
		var left: bool = _mine.fires.has(goal) if kind == "FIRE" else _mine.breaches.has(goal) if kind == "HULL BREACH" else _mine.hp[job] < _mine.max_hp[job] * 0.6
		if not left:
			_jobs[kind] = int(_jobs.get(kind, 0)) + 1
			break
		await get_tree().physics_frame
	key(Keybinds.key("fix"), false)

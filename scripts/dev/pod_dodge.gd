extends "res://scripts/dev/pod_guard.gd"
## Dev: boarding pods fired the moment the sight says LANDS ABOARD, at an enemy that
## turns after the shot. What does the boarder read, and do they get aboard?
##   -- --offline --no-loading --bots=N --scenario=1 --my-ship=Wasp --enemy-ship=Ranger --quality=0 --pod-guard --pod-dodge=TIMES --pod-ways=bot,cross,...
## ways: bot (its own pilot flies it), straight, side, back, weave (from 40 m/s, by its own thrust)
## hands: still (keeps looking where they fired), follow (goes after the arrow, 0.35 s late, 150 degrees a second)

const LATE := 0.35
const SLEW := 150.0

var _way := ""
var _t := -1.0      # s since the shot
var _vel := Vector3.ZERO
var _go_off := Vector3.ZERO
var _push := 10.0
var _real := false
const START := 25.0


func _physics_process(d: float) -> void:
	if _way == "" or _foe == null or not is_instance_valid(_foe):
		return
	_s.helm_empty_for = 0.0
	_s.global_position = Vector3(0, 5000, 0)   # no rocks here
	_s.velocity = Vector3.ZERO
	_s.ang_velocity = Vector3.ZERO
	_foe.helm_empty_for = 0.0
	_shields(false)
	for i in _foe.types.size():
		if Defs.MODULES[_foe.types[i]].has("point_defense"):
			_foe.hp[i] = 0.0
		elif Defs.family(_foe.types[i]) != "shield":
			_foe.hp[i] = _foe.max_hp[i]
	if _way == "bot":
		return
	if _real:   # its own thrusters do it, boost held
		var goal := Vector3(START, 0, 0)
		if _t >= 0.6:
			match _way:
				"up": goal = Vector3(0, 90, 0)
				"back": goal = Vector3(-90, 0, 0)
				"sprint": goal = Vector3(90, 0, 0)
				"away": goal = Vector3(0, 0, -90)
				"weave": goal = Vector3(0, 90, 0) if fposmod(_t, 3.0) < 1.5 else Vector3(0, -90, 0)
		_foe.inputs["helm"] = {"auto": 1, "hold_vel": goal, "boost": _t >= 0.6}
		_foe.global_basis = Basis.looking_at(Vector3.RIGHT)
		_foe.ang_velocity = Vector3.ZERO
		return
	if _t >= 0.6:   # its pilot has seen the pod
		var want := _vel
		match _way:
			"side": want = Vector3(0, 40, 0)
			"back": want = -Vector3(40, 0, 0)
			"weave": want = Vector3(40, 0, 0) if fposmod(_t, 3.0) < 1.5 else Vector3(-10, 40, 0)
			"away": want = Vector3(0, 0, -40)
		_vel = _vel.move_toward(want, _push * d)
	_off += _vel * d
	_foe.global_position = _s.global_position + _off
	_foe.velocity = _vel


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(2.0)
	ctl = arena.controller
	_s = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _s.team:
			_foe = arena.ships[id]
	_s.set_meta("tutorial_safe", true)
	_s.set_meta("bots_gone", true)
	_s.target_id = _foe.ship_id
	_bay = _s.types.find("pod")
	for t: Vector3i in ShipInterior.tiles(_s):
		if _bay in ShipInterior.tiles(_s)[t] and ShipInterior.can_stand(_s, ShipInterior.tile_center(t)):
			_spot = ShipInterior.tile_center(t)
	var times := 2
	var ways := ["bot", "straight", "side", "back", "weave", "away"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pod-dodge="):
			times = int(a.trim_prefix("--pod-dodge="))
		if a.begins_with("--pod-ways="):
			ways = Array(a.trim_prefix("--pod-ways=").split(","))
		_real = _real or a == "--pod-real"
		if a.begins_with("--pod-push="):
			_push = float(a.trim_prefix("--pod-push="))
	for w: String in ways:
		for hands: String in ["still", "follow"]:
			var got := 0
			for n in times:
				got += 1 if await _try(w, hands, n) else 0
			print("[dodge] SUM %s %s %s: aboard %d of %d" % [_foe.design.name, w, hands, got, times])
	print("POD DODGE DONE, %d words went before they could be read" % _hops)
	get_tree().quit()


func _try(w: String, hands: String, n: int) -> bool:
	_way = ""
	_t = -1.0
	if int(arena.crew[1].get("walk", 0)) != _s.ship_id:
		await _wait(0.2)
	await _at_pod()
	_s.global_position = Vector3(0, 5000, 0)
	_vel = Vector3(40, 0, 0)
	_off = Vector3(-140 + 25 * n, 10 * n, -200)
	if _real:
		_foe.global_position = _s.global_position + Vector3(-60, 10 * n, -[200, 150, 100][n % 3])
		_foe.velocity = Vector3(START, 0, 0)
	if w == "bot" and n == 0:
		_foe.global_position = _s.global_position + Vector3(-60, 0, -220)
	_way = w
	var secs := 0.0
	while secs < 25.0 and not arena.crew[1].has("pod"):   # look where the arrow leads, fire at LANDS
		var p := PodFlight.start(arena, _s, _bay, PodSight.aim(ctl, _s))
		_look_to(PodFlight.meet(p, _foe))
		await get_tree().process_frame
		secs += get_process_delta_time()
		if PodSight.on and not PodSight.deadly():
			_press("use", true)
			await get_tree().process_frame
			_press("use", false)
			await get_tree().process_frame
	if not arena.crew[1].has("pod"):
		print("[dodge] %s %s %d: never LANDS in 25 s, says %s" % [w, hands, n, PodSight.said])
		return false
	var far: float = _foe.global_position.distance_to(_s.global_position)
	var v0: Vector3 = _foe.velocity
	_t = 0.0
	var read := []
	var orders := []   # [time, where to look]
	var top := 0.0
	while arena.crew[1].has("pod") and _t < 9.0:
		var pod: Node3D = arena.pod_node(1)
		if pod != null:
			if read.is_empty() or _head(read[-1].split(" ", true, 1)[1]) != _head(" / ".join(PodSight.said)):
				read.append("%.1f %s" % [_t, " / ".join(PodSight.said)])
			if hands == "follow":
				orders.append([_t, PodSight.steer])
				var at = null
				for o in orders:
					if o[0] <= _t - LATE:
						at = o[1]
				if at != null:
					var d: Vector3 = (at - pod.global_position).normalized()
					var now := Basis.from_euler(Vector3(ctl._aim_pitch, ctl._aim_yaw, 0)) * Vector3.FORWARD
					var a := now.angle_to(d)
					if a > 0.001:
						now = now.slerp(d, minf(1.0, deg_to_rad(SLEW) * get_process_delta_time() / a)).normalized()
					ctl._aim_yaw = atan2(-now.x, -now.z)
					ctl._aim_pitch = asin(clampf(now.y, -1.0, 1.0))
		top = maxf(top, _foe.velocity.distance_to(v0))
		await get_tree().process_frame
		_t += get_process_delta_time()
	await _wait(0.2)
	var ok: bool = int(arena.crew[1].get("walk", 0)) == _foe.ship_id
	print("[dodge] %s %s %d: fired at %d m, enemy %d m/s, changed by %d m/s, %.1f s: %s | %s" % [w, hands, n, far, v0.length(), top, _t, "ABOARD" if ok else arena.crew[1].get("cause", "?"), " > ".join(read)])
	return ok


## Without the metres that count down.
func _head(t: String) -> String:
	return t.split(" / ")[0] + (" /order" if "look" in t or "steer" in t else " /none")

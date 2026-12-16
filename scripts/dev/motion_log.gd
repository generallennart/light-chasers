extends Node
## Dev (perf thread): how evenly ships move on screen, per drawn frame.
## --motion-log[=SECS]: every SECS (default 10) prints
## "[motion] peer=client|host frames=N ships=K uneven=X" where X is the mean
## |speed this frame / speed around it - 1| over ships faster than 5 m/s
## (0 = perfectly even; a 30 Hz step drawn at 60 fps gives ~1).

var arena: Node
var every := 10.0
var _t := 0.0
var _series := {}   # ship id -> [[t, pos], ...]


func _ready() -> void:
	process_priority = 100000   # after everything placed this frame
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--motion-log="):
			every = float(a.get_slice("=", 1))
		elif a.begins_with("--tick-hz="):   # clips: a tick slower than the 60 fps movie, like a 60 Hz tick on an 80 Hz screen
			Engine.physics_ticks_per_second = int(a.get_slice("=", 1))


var _clock := 0.0


func _process(delta: float) -> void:
	_clock += delta   # the engine's frame time (what the picture is timed by)
	var now := _clock
	for id in arena.ships:
		var s = arena.ships[id]
		if not is_instance_valid(s) or not s.alive:
			continue
		if not _series.has(id):
			_series[id] = []
		_series[id].append([now, s.global_position])
	_t += delta
	if _t >= every:
		_t = 0.0
		_report()


func _report() -> void:
	var total := 0.0
	var n := 0
	var ships := 0
	var frames := 0
	var moved := 0
	var back := 0
	var speeds := []
	for id in _series:
		var ser: Array = _series[id]
		if ser.size() > 1:
			var dd: float = (ser[-1][1] - ser[0][1]).length()
			moved += int(dd > 1.0)
			speeds.append(snappedf(dd / maxf(ser[-1][0] - ser[0][0], 0.01), 0.1))
		frames = maxi(frames, ser.size())
		var v: Array[float] = []
		for k in range(1, ser.size()):
			var dt: float = ser[k][0] - ser[k - 1][0]
			v.append((ser[k][1] - ser[k - 1][1]).length() / maxf(dt, 1e-4))
		var used := false
		for k in range(5, v.size() - 5):
			var m := 0.0
			for j in range(k - 5, k + 6):
				m += v[j]
			m /= 11.0
			if m < 5.0 or m > 5000.0:
				continue
			total += absf(v[k] / m - 1.0)
			# A step against the way it is going (rubber-banding).
			var way: Vector3 = ser[mini(k + 6, ser.size() - 1)][1] - ser[k - 4][1]
			var stp: Vector3 = ser[k + 1][1] - ser[k][1]
			if stp.dot(way.normalized()) < -0.1 * m * (ser[k + 1][0] - ser[k][0]):
				back += 1
			n += 1
			used = true
		ships += int(used)
	print("[motion] peer=%s frames=%d ships=%d uneven=%.3f back=%d of %d (of %d ships, %d moved; m/s %s)" % ["host" if multiplayer.is_server() else "client", frames, ships, total / maxf(n, 1), back, n, _series.size(), moved, str(speeds)])
	_series.clear()

extends Node
## Scripted crew playtest (v1 gate: our own playtesting). Plays the walking
## crew job through the REAL client path (controller input, client-side
## movement, solid machinery, hold bars) while a battle runs:
##   fire on board -> walk there, hold R until it is out;
##   breach -> seal it; broken / damaged system -> repair it;
##   a system wants energy -> walk to the reactor, hold G for a battery,
##   walk to the system, hold G to plug it in.
## Logs every job with its time, flags STUCK walking, and saves a screenshot
## every SHOT_EVERY seconds and at each event.
##   godot ... -- --offline --bots=3 --shot-inside --crew-playtest=SECS [--crew-playtest-out=DIR]
## (Run under xvfb with the opengl3 driver; headless has no machinery.)

const Interior := preload("res://scripts/interior/interior.gd")
const SHOT_EVERY := 15.0

var arena: Node
var seconds := 120.0
var out_dir := "/tmp/crew_playtest"

var _t := 0.0
var _shot_t := 0.0
var _job: Dictionary = {}
var _path: Array = []
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _log: Array = []
var _stats := {"jobs": 0, "done": 0, "failed": 0, "stuck": 0, "batteries": 0, "fires": 0, "breaches": 0, "repairs": 0, "walked_m": 0.0, "deaths": 0, "extinguishers": 0, "heals": 0}
var _shots := 0
var _dead := false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	_say("crew playtest: %d s, out %s" % [seconds, out_dir])


func _physics_process(delta: float) -> void:
	var ctl: Node = arena.controller
	if ctl == null:
		return
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	_t += delta if me.get("walk", 0) == 0 else 0.0
	if me.get("hp", 100.0) <= 0.0 or float(me.get("dead", 0.0)) > 0.0:
		if not _dead:
			_dead = true
			_stats.deaths += 1
			_say("DIED (job %s)" % _job.get("kind", "-"))
			_shot("died_%d" % _stats.deaths)
			_job = {}
			_path = []
		if _t >= seconds:
			_finish()
		return
	_dead = false
	if me.get("walk", 0) == 0 or not arena.ships.has(me.walk):
		if me.get("seat", "") != "" and arena.ships.has(me.get("ship", 0)):
			arena.controller._call("request_stand")   # respawned in a seat: get up
		if _t >= seconds:
			_finish()
		return
	var s: Node = arena.ships[me.walk]
	if s.interior == null:
		return
	ctl.bot_drive = true
	_t += delta
	_shot_t += delta
	if _shot_t >= SHOT_EVERY:
		_shot_t = 0.0
		_shot("t%03d" % int(_t))
	if _t >= seconds:
		_finish()
		return
	_stats.walked_m += ctl._walk_pos.distance_to(_last_pos) if _last_pos != Vector3.ZERO else 0.0
	if _job.is_empty() or _t - float(_job.start) > 60.0:
		if not _job.is_empty():
			var ua: Dictionary = Interior.use_action(s, ctl._walk_pos, me, arena.crew, multiplayer.get_unique_id())
			_say("timeout at %s (tile %s) path left %s, USE here: %s %s, carry %s" % [ctl._walk_pos, Interior.tile_of(ctl._walk_pos), _path, ua.get("do", ""), ua.get("module", -1), me.get("carry", 0)])
			if _job.has("module"):
				var jm: int = _job.module
				_say("  job module %d %s cells %s hp %.0f wants %s reach %.2f online %s" % [jm, s.types[jm], s.cells_of(jm), s.hp[jm], s.cell_sink_wants(jm) if s.has_method("cell_sink_wants") else "?", Interior._reach_dist(s, ctl._walk_pos, jm), s.is_online(jm)])
			_end_job(false, "timed out")
		_job = _next_job(s, me)
		if _job.is_empty():
			ctl.bot_move = Vector2.ZERO
			ctl.bot_keys = {}
			_last_pos = ctl._walk_pos
			return
		_job["start"] = _t
		_path = _route(s, Interior.tile_of(ctl._walk_pos), _job.tile)
		_stats.jobs += 1
		_say("job %s at %s (path %d tiles)" % [_job.kind, _job.tile, _path.size()])
	_do_job(s, me, ctl, delta)
	_last_pos = ctl._walk_pos


func _next_job(s: Node, me: Dictionary) -> Dictionary:
	var here: Vector3i = Interior.tile_of(arena.controller._walk_pos)
	var best: Dictionary = {}
	var best_d := INF
	# Hurt: heal first (a medbay, if the ship has one).
	if float(me.get("hp", 100.0)) < Defs.CREW_HP * 0.45:
		for i in s.types.size():
			if Defs.family(s.types[i]) == "medbay" and s.hp[i] > 0.0:
				return {"kind": "heal", "tile": s.cells[i], "module": i}
	for t: Vector3i in s.fires:
		var d := float((t - here).length())
		if d < best_d:
			best_d = d
			best = {"kind": "fire", "tile": t}
	if not best.is_empty():
		# Grab an extinguisher on the way if one is stocked (3x faster, less burning).
		if me.get("item", {}).get("kind", "") != "extinguisher" and me.get("carry", 0) == 0 and me.get("item", {}).is_empty():
			for i in s.types.size():
				if s.types[i] == "extinguisher" and s.hp[i] > 0.0 and not Interior.cabinet_empty(arena.crew, s, i):
					return {"kind": "extinguisher", "tile": _stand_tile(s, i), "module": i}
		return best
	for t: Vector3i in s.breaches:
		return {"kind": "breach", "tile": t}
	if me.get("carry", 0) > 0:
		for i in s.types.size():
			if s.cell_sink_wants(i):
				return {"kind": "plug", "tile": _stand_tile(s, i), "module": i}
	for i in s.types.size():
		if s.hp[i] < s.max_hp[i] * 0.6 and not Interior.is_structure(s.types[i]):
			return {"kind": "repair", "tile": _stand_tile(s, i), "module": i}
	for i in s.types.size():
		if Supply.kind(s.types[i]) == "energy" and s.hp[i] > 0.0 and i < s.store.size() and s.store[i] < s.store_max[i] * 0.4:
			for r in s.types.size():
				if Defs.MODULES.get(s.types[r], {}).has("power_out") and Supply.battery_ready(s, r):
					return {"kind": "battery", "tile": _stand_tile(s, r), "module": r}
	return {}


func _stand_tile(s: Node, i: int) -> Vector3i:
	# A walkable cell of the part itself first (its station room; a turned
	# thruster has it in its second cell), else the nearest walkable tile.
	for c: Vector3i in s.cells_of(i):
		if Interior.walkable(s, c):
			return c
	return Interior.nearest_walkable(s, s.cells[i])


## Tiles from a to b (BFS over joined tiles, ladders included).
func _route(s: Node, a: Vector3i, b: Vector3i) -> Array:
	var prev := {a: a}
	var q := [a]
	var dirs: Array = Interior.FLAT + [Vector3i(0, 1, 0), Vector3i(0, -1, 0)]
	while not q.is_empty():
		var t: Vector3i = q.pop_front()
		if t == b:
			break
		for d: Vector3i in dirs:
			var n := t + d
			if prev.has(n) or not Interior.walkable(s, n) or not Interior.connected(s, t, n):
				continue
			prev[n] = t
			q.append(n)
	if not prev.has(b):
		return []
	var out := [b]
	while out[0] != a:
		out.push_front(prev[out[0]])
	out.pop_front()
	return out


func _do_job(s: Node, me: Dictionary, ctl: Node, delta: float) -> void:
	var pos: Vector3 = ctl._walk_pos
	# Done?
	if _job.has("done") and _job.done.call():
		_end_job(true, _job.kind)
		return
	match _job.kind:
		"fire":
			if not s.fires.has(_job.tile):
				_stats.fires += 1
				_end_job(true, "fire out")
				return
		"breach":
			if not s.breaches.has(_job.tile):
				_stats.breaches += 1
				_end_job(true, "breach sealed")
				return
		"repair":
			if s.hp[_job.module] >= s.max_hp[_job.module] - 0.5:
				_stats.repairs += 1
				_end_job(true, "repaired %s" % s.types[_job.module])
				return
		"battery":
			if me.get("carry", 0) > 0:
				_stats.batteries += 1
				_end_job(true, "took a battery")
				return
		"plug":
			if me.get("carry", 0) == 0:
				_end_job(true, "plugged into %s" % s.types[_job.module])
				return
		"extinguisher":
			if me.get("item", {}).get("kind", "") == "extinguisher":
				_stats.extinguishers += 1
				_end_job(true, "took the extinguisher")
				return
		"heal":
			if float(me.get("hp", 0.0)) >= Defs.CREW_HP * 0.95:
				_stats.heals += 1
				_end_job(true, "healed")
				return
	# At the job: hold the key.
	var at_job: bool = _path.is_empty() or (_path.size() == 1 and Interior.tile_of(pos) == _path[0])
	if _job.kind == "heal":
		at_job = Interior.tile_of(pos) == _job.tile
		if at_job:
			ctl.bot_move = Vector2.ZERO
			ctl.bot_keys = {}
			return
	if _job.has("do") or _job.kind in ["battery", "plug", "repair", "extinguisher"]:
		var mi: int = _job.module
		var want_do: String = {"battery": "take_cell", "plug": "plug", "extinguisher": "take_ext"}.get(_job.kind, _job.get("do", ""))
		# Only "at the job" when the key really acts on it here (else the
		# bot held E at a gun someone else had already filled).
		if _job.kind == "repair":
			at_job = Interior.work_target(s, pos, true) == mi
		else:
			var ua: Dictionary = Interior.use_action(s, pos, me, arena.crew, multiplayer.get_unique_id())
			at_job = ua.get("do", "") == want_do and (ua.get("module", -1) == mi or _job.has("do") and Defs.family(s.types[ua.module]) != "cargo")
	if at_job:
		ctl.bot_move = Vector2.ZERO
		var key: int = Keybinds.key("fix") if _job.kind in ["fire", "breach", "repair"] else Keybinds.key("use")
		if key == Keybinds.key("fix") and ctl.bot_keys.get(key, false) and ctl._fix_mem.done:
			ctl.bot_keys = {}   # one hold, one job: let go, then press again
			return
		if not ctl.bot_keys.get(key, false):
			ctl._use_first = key == Keybinds.key("use")
			_shot("%s_start" % _job.kind)
		ctl.bot_keys = {key: true}
		return
	ctl.bot_keys = {}
	# Walk the path.
	if not _path.is_empty() and Interior.tile_of(pos) == _path[0]:
		_path.pop_front()
	if _path.is_empty():
		# Arrived but the job is not offered here: if the system no longer
		# needs it (someone else served it), drop the job; else step to the
		# part's centre.
		if _job.kind == "plug" and _job.has("module") and s.has_method("cell_sink_wants") and not s.cell_sink_wants(_job.module):
			_end_job(true, "no longer needed")
			return
		var tc := Interior.tile_center(_job.tile)
		var dd := tc - pos
		dd.y = 0.0
		if dd.length() > 0.3:
			ctl._walk_yaw = atan2(-dd.x, -dd.z)
			ctl.bot_move = Vector2(0, -1)
		else:
			ctl.bot_move = Vector2.ZERO
		return
	var nxt: Vector3i = _path[0]
	var here := Interior.tile_of(pos)
	if nxt.y != here.y:
		ctl._walk_pos = Interior.climb(s, pos, nxt.y - here.y)
		return
	var goal := Interior.tile_center(nxt)
	var d := goal - pos
	d.y = 0.0
	if d.length() > 0.05:
		ctl._walk_yaw = atan2(-d.x, -d.z)
		ctl.bot_move = Vector2(0, -1)
	if pos.distance_to(_last_pos) < 0.01:
		_stuck_t += delta
		if _stuck_t > 2.0:
			_stats.stuck += 1
			_say("STUCK at %s heading to %s (%s)" % [here, nxt, _job.kind])
			_shot("stuck_%d" % _stats.stuck)
			_stuck_t = 0.0
			_end_job(false, "stuck")
	else:
		_stuck_t = 0.0


func _end_job(ok: bool, what: String) -> void:
	var took := _t - float(_job.get("start", _t))
	_stats.done += 1 if ok else 0
	_stats.failed += 0 if ok else 1
	_say("%s %s in %.1f s" % ["DONE" if ok else "FAILED", what, took])
	if ok:
		_shot("%s_done" % _job.get("kind", "job"))
	_job = {}
	_path = []
	arena.controller.bot_keys = {}


func _shot(tag: String) -> void:
	if _shots > 80 or DisplayServer.get_name() == "headless":
		return
	_shots += 1
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%03d_%s.png" % [out_dir, _shots, tag])


func _say(line: String) -> void:
	var l := "[crew-playtest %6.1f] %s" % [_t, line]
	print(l)
	_log.append(l)


func _finish() -> void:
	_say("SUMMARY %s" % JSON.stringify(_stats))
	var f := FileAccess.open(out_dir + "/log.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_log) + "\n")
	set_physics_process(false)
	get_tree().quit(0)

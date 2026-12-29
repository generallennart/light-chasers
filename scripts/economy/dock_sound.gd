class_name DockSound
extends RefCounted
## The sound of work, step B (specs/sound-work-plan.md): your dock and the yards.
##   - in reach of your dock, once there is something to do: its arm swings out,
##     and back in when you leave. No clamp: a ship is not held there.
##   - unloading, arming, mending: one conveyor, which stops with the last of them
##   - a yard prints: a press at a steady beat. Short of material it runs down;
##     a finished ship is one last heavy stroke. A ship that is changed: its old
##     rooms are lifted off first, once.
## The dock is heard aboard the ship it serves. A yard is heard in its base, and
## outside within YARD_HEAR by both teams, but only from a base you can see.

const YARD_HEAR := 150.0
const ARM_TIME := 1.3      # s from the arm to the conveyor
const WORK_MIN := 1.5      # s: one round loaded is not a click
const AWAY := 1.0          # s out of reach before the arm folds
const YARD_OUT := -8.0     # dB: from a ship outside it was louder than for somebody beside the press
const SHORT := 1.5         # s without material before the press runs down
const RUN_DOWN := 2.2

static var _ship := 0          # the ship we are aboard
static var _arm := false       # its dock's arm is out
static var _arm_t := -100.0
static var _reach_t := -100.0  # last time in reach
static var _busy_t := -100.0   # last time the dock did something
static var _work: Node = null
static var _work_t := -100.0
static var _of := 0            # the economy looked at: another match, another count
static var _yards := {}        # ship_id -> {"p": player or null, "aboard", "ran": s, "done": prints finished}


static func step(arena: Node, econ: Node, now: float, duck: float) -> void:
	_dock(arena, econ, now, duck)
	_step_yards(arena, econ, now, duck)


static func _dock(arena: Node, econ: Node, now: float, duck: float) -> void:
	var s = arena.ships.get(arena._aboard())
	if s == null or not s.alive or econ.is_base(s):
		_stop_work()
		_ship = 0
		_arm = false
		return
	var e: Array = econ.view.snap.get("ships", {}).get(s.ship_id, [])
	var busy: bool = e.size() > 15 and bool(e[15])
	if busy:
		_busy_t = now
	if _ship != s.ship_id:   # we came aboard: whatever its dock is doing began without us
		_stop_work()
		_ship = s.ship_id
		_arm = busy
		_arm_t = -100.0
		_reach_t = now
		_busy_t = now if busy else -100.0
	var reach: bool = econ.docked_base(s) != null
	if reach:
		_reach_t = now
	var at := WorkSound._bin(s)
	var dist: float = arena._ear_in(s).distance_to(at)
	if busy and reach and not _arm:   # the news lags: it may still say busy after we left
		_arm = true
		_arm_t = now
		Sfx.through_hull("dock_out", s.to_global(at), dist, s, duck)
	elif _arm and now - _reach_t > AWAY:
		_arm = false
		Sfx.through_hull("dock_in", s.to_global(at), dist, s, duck)
	if _arm and now - _busy_t < 0.3 and now - _arm_t > ARM_TIME and not is_instance_valid(_work):
		_work = Sfx.loop("dock_work_loop", s)
		_work_t = now
		if _work != null:
			_work.position = at
			_work.bus = Sfx.cat_bus("crew", Sfx.BUS_IN)
	if is_instance_valid(_work):
		if now - _busy_t > 0.3 and now - _work_t > WORK_MIN:
			_stop_work()
		else:
			Sfx.set_hull(_work, Sfx.level("dock_work_loop") + duck, dist)


static func _stop_work() -> void:
	if is_instance_valid(_work):
		Sfx._fade_out(_work, 0.2)
	_work = null


static func _step_yards(arena: Node, econ: Node, now: float, duck: float) -> void:
	var at: Dictionary = econ.view.snap.get("yards", {})
	if econ.view.snap.is_empty():
		return
	var joined: bool = _of != econ.get_instance_id()   # what was done before we looked is no news
	if joined:
		_yards.clear()
		_of = econ.get_instance_id()
	for id: int in at:
		var s = arena.ships.get(id)
		if s == null or not is_instance_valid(s):
			continue
		var y: Dictionary = _yards.get_or_add(id, {"p": null, "aboard": false, "ran": -100.0, "done": int(at[id][1]) if joined else 0, "gone": int(at[id][2]) if joined else 0})
		if at[id][0]:
			y.ran = now
		var spot := _yard_spot(s)
		var aboard: bool = arena._aboard() == id
		var heard: bool = s.alive and (aboard or _near(arena, s, s.to_global(spot)))
		var finished: bool = int(at[id][1]) > int(y.done)
		y.done = int(at[id][1])
		var lifted: bool = int(at[id][2]) > int(y.gone)
		y.gone = int(at[id][2])
		if is_instance_valid(y.p) and (not heard or finished or y.aboard != aboard):
			Sfx._fade_out(y.p, 0.1 if finished else 0.4)
			y.p = null
		if not heard:
			continue
		if lifted:
			_stroke("yard_lift", arena, s, spot, aboard, duck)
			y["rest"] = now + 1.5   # the press begins after it
		if finished:
			y.ran = -100.0   # the next one starts after this stroke
			_stroke("yard_done", arena, s, spot, aboard, duck)
			y["rest"] = now + 2.0
		elif now - float(y.ran) > SHORT:
			if is_instance_valid(y.p):
				Sfx.run_down(y.p, RUN_DOWN)
				y.p = null
		elif not is_instance_valid(y.p) and now > float(y.get("rest", 0.0)):
			y.p = Sfx.loop("yard_loop", s)
			y.aboard = aboard
			if y.p != null:
				y.p.position = spot
				if aboard:
					y.p.bus = Sfx.cat_bus("crew", Sfx.BUS_IN)
		if is_instance_valid(y.p):
			if aboard:
				Sfx.set_hull(y.p, Sfx.level("yard_loop") + duck, arena._ear_in(s).distance_to(spot))
			else:
				y.p.volume_db = Sfx.level("yard_loop") + YARD_OUT + duck


## The yard takes the old rooms off a ship, or is done with one.
static func _stroke(snd: String, arena: Node, s: Node, spot: Vector3, aboard: bool, duck: float) -> void:
	if aboard:
		Sfx.through_hull(snd, s.to_global(spot), arena._ear_in(s).distance_to(spot), s, duck)
	else:
		Sfx.play(snd, s.to_global(spot), duck, 0.0, s)


## Where in a base the yard stands.
static func _yard_spot(b: Node) -> Vector3:
	for i in b.types.size():
		if b.hp[i] > 0.0 and Defs.family(b.types[i]) == "yard":
			return b.cell_pos(i)
	return Vector3.ZERO


static func _near(arena: Node, b: Node, at: Vector3) -> bool:
	var ear = Ear.at(arena)
	return ear != null and (ear as Vector3).distance_to(at) < YARD_HEAR and arena.in_view_system(int(b.system)) and Clarity.fog_sees(ear, b)

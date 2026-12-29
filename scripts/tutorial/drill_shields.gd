extends "res://scripts/tutorial/drill_flying.gd"
## TRAINING: SHIELDS AND DAMAGE (G 2026-12-18, aspect list with vision).
## In your Gleaner, out in open space (drill_flying's start): a practice
## target with a shield on its front and no guns. Break the shield, see it
## come back, hit the hull until parts glow red, smoke and crack, then break
## its cockpit. A last card: broken (crew can repair) vs lost (breaks off,
## rebuilt later). About three minutes (reading pace).

const TARGET := {
	"name": "Practice target", "category": "Pirates", "size": "S",
	"note": "Training: a shield on its front, no guns, no engines.",
	"layers": {0: [
		"# Sf+ # ",
		"h + + h ",
		"h + + h ",
		"# H h # ",
		"h * h h ",
	]},
}

var _shield0 := 0.0
var _tgt_keep := 0   # sheet still: the target, put back after the damage picture
var _lost_at := Vector3.ZERO
var _posing := false   # sheet still: parts posed at every damage stage
var _shield_store := {}


func _spawn_target() -> void:
	var p := _clear_spot(150.0, 0.0)
	var d := _spawn_pirate("target", TARGET, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)   # whole until the shield lesson


func _shield_left() -> float:
	var d := ship_of("target")
	return float(d.shield_hp) if d else 0.0


func _shield_down() -> bool:
	var d := ship_of("target")
	return d != null and float(d.shield_max) > 0.0 and float(d.shield_hp) < 1.0


func _arm_target() -> void:
	var d := ship_of("target")
	if d:
		# (Its cockpit and core still hold: whoever kept the button down blew it
		# up a second after the shield, before it had cracked, 30 Dec.)
		# A shield out-regenerates one cheap laser (40/s): this one is low
		# on power, so its battery runs flat and the shield stays down.
		for k in d.shield_arc_hp.size():
			d.shield_arc_hp[k] = minf(d.shield_arc_hp[k], 80.0)
		for i in d.types.size():
			if Defs.family(d.types[i]) == "shield" and i < d.store.size():
				d.store[i] = minf(d.store[i], 0.3)
			elif d.max_hp[i] > 0.0:
				d.set_module_hp.rpc(i, minf(d.hp[i], d.max_hp[i] * 0.5))
	_shield0 = maxf(1.0, _shield_left())
	_aim_at_part("target", "helm")   # its middle: the front row is the shield and air


## A part of the target is badly hurt (cracked: under 30%) but still there.
## Its parts are worn already (one cheap laser alone takes minutes to crack
## a part from half health, and its crew patches it meanwhile).
func _wear_target() -> void:
	var d := ship_of("target")
	if d:
		for i in d.types.size():
			if Defs.family(d.types[i]) != "shield" and d.max_hp[i] > 0.0:
				d.set_module_hp.rpc(i, minf(d.hp[i], d.max_hp[i] * 0.34))


const WATCH := 5.0   # s to see parts go red, smoke and crack
var _early := false  # guard: the target was gone before you were asked to break it

func _let_break() -> void:
	var d := ship_of("target")
	_early = d == null or not d.alive
	if d:
		d.remove_meta("tutorial_safe")
		for i in parts(d, "helm"):
			d.set_module_hp.rpc(i, d.max_hp[i] * 0.34)   # shots of the step before left it at nothing
	_aim_at_part("target", "helm")


func end_faults() -> PackedStringArray:
	return PackedStringArray(["end/the target blew up before its parts had cracked"] if _early else [])


## The SHIELDS picture: close on the target from your side, taken the
## frame a shot lands on the bubble (its flash shows where it is).
func _shield_hit() -> void:
	var d := ship_of("target")
	if d == null:
		return
	var hp0: float = d.shield_hp
	await until(func(): return d.shield_hp < hp0 - 0.5, 12.0)


## A point beside the target, square to the line from you: the damage
## picture looks at it side-on, the cockpit picture from your seat.
func _side_of(role: String) -> Vector3:
	var d := ship_of(role)
	var me := my_ship()
	if d == null or me == null:
		return Vector3.ZERO
	var to: Vector3 = d.global_position - me.global_position
	return d.global_position + to.cross(Vector3.UP).normalized() * 40.0 - to.normalized() * 20.0


## The RED, SMOKE, FIRE picture: the parts spread over the stages, the
## fires out so the stages read (the cockpit picture keeps its fire).
func _pose_damage() -> void:
	_posing = true
	var d := ship_of("target")
	if d == null:
		return
	d.fires = {}
	var k := 0
	for i in d.types.size():
		if Defs.family(d.types[i]) != "shield" and d.max_hp[i] > 0.0:
			d.set_module_hp.rpc(i, d.max_hp[i] * [0.7, 0.5, 0.26, 0.6, 0.4][k % 5])
			k += 1


## THE COCKPIT picture: every part whole, no fire, no smoke.
var _hp_keep: Array = []
func _pose_clean() -> void:
	_posing = true
	var d := ship_of("target")
	if d == null:
		return
	_hp_keep = Array(d.hp).duplicate()
	d.fires = {}
	for i in d.types.size():
		if Defs.family(d.types[i]) != "shield" and d.max_hp[i] > 0.0:
			d.set_module_hp.rpc(i, d.max_hp[i])


## The shield cap facing you: its index, centre and size.
func _cap() -> int:
	var d := ship_of("target")
	var me := my_ship()
	if d == null or d.shield_mods.is_empty():
		return -1
	var best := 0
	for a in d.shield_mods.size():
		if me and (d.global_basis * d.arc_dir(a)).dot(me.global_position - d.global_position) > (d.global_basis * d.arc_dir(best)).dot(me.global_position - d.global_position):
			best = a
	return best


func _cap_reach() -> float:
	var d := ship_of("target")
	var a := _cap()
	return 14.0 if a < 0 else maxf(8.0, d.shield_reach(a))


## Between the shield part and its cap's rim: the bubble's middle.
func _cap_mid() -> Variant:
	var d := ship_of("target")
	var a := _cap()
	if a < 0:
		return _mark("target")
	# The bubble is a sphere round the shield part (its cap faces you).
	return d.global_transform * d.cell_pos(d.shield_mods[a])


## The SHIELDS crop: the whole cap (points on its rim and front, as the
## view sees them) and the ship it guards, at least 380 x 280.
func _bubble_box() -> Dictionary:
	var d := ship_of("target")
	var a := _cap()
	if d == null or a < 0:
		return screen_box(_mark("target"), 420.0, 300.0)
	var c: Vector3 = d.global_transform * d.cell_pos(d.shield_mods[a])
	var dir: Vector3 = (d.global_basis * d.arc_dir(a)).normalized()
	var reach: float = d.shield_reach(a)
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.1:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(dir).normalized()
	var half := deg_to_rad(d.shield_half(a))
	var pts: Array = [d.global_position, c + dir * reach]
	for k in 12:
		var ang := TAU * k / 12.0
		var off := (side * cos(ang) + up * sin(ang)) * sin(half)
		pts.append(c + (dir * cos(half) + off).normalized() * reach)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for q in pts:
		var v = tut._screen_px([q, 1.0])
		if v != null:
			lo = lo.min(Vector2(v[0], v[1]))
			hi = hi.max(Vector2(v[0], v[1]))
	if lo.x == INF:
		return screen_box(_mark("target"), 420.0, 300.0)
	var r := Rect2(lo, hi - lo).grow(24.0)
	var w := maxf(380.0, maxf(r.size.x, r.size.y * 1.35))
	var h := maxf(280.0, w / 1.35)
	var b := screen_box(r.get_center(), w, h)
	b["slide"] = true
	return b


func _cracked() -> bool:
	if _posing:
		return false
	var d := ship_of("target")
	if d == null or not d.alive:
		return true
	for i in d.types.size():
		if Defs.family(d.types[i]) != "shield" and d.max_hp[i] > 0.0 and d.hp[i] < d.max_hp[i] * 0.3:
			return true
	return false


## The target's shield stays starved (its bot crew would haul it a battery)
## and your cockpit stays fed (this drill is about the target, not supply).
func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if tut.free_play:
		return
	var d := ship_of("target")
	if s == d and _posing:
		s.fires = {}   # the damage-stages picture: red, smoke, cracks, no fire
	if s == d:
		# A practice target waits where it is (a bot-flown drift once rammed
		# us mid-lesson: guns lost, BREAK IT failed).
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
	if s == d and _shield0 > 0.0:
		# Its battery only ever goes down: what the shield spends is gone.
		for i in s.types.size():
			if Defs.family(s.types[i]) == "shield" and i < s.store.size():
				var cap: float = float(_shield_store.get(i, 0.3))
				s.store[i] = minf(s.store[i], cap)
				_shield_store[i] = s.store[i]
	elif s == my_ship():
		# Every battery of yours (cockpit, laser) stays full here.
		for i in mini(s.types.size(), s.store.size()):
			if Supply.kind(s.types[i]) == "energy" and s.store_max[i] > 0.0:
				s.store[i] = s.store_max[i]


var _dbg_t := 0.0

func tick(_delta: float) -> void:
	var d := ship_of("target")
	if not tut.autoplay or d == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < _dbg_t:
		return
	_dbg_t = now + 20.0
	var si := first_part(d, "shield")
	print("[shields] step %d  shield %.0f/%.0f arcs %s  store %.2f  health %.2f  volleys %d" % [tut.step_i, d.shield_hp, d.shield_max, str(d.shield_arc_hp),
		d.store[si] if si >= 0 and si < d.store.size() else -1.0, d.health_fraction(), ctl()._volley])


## The target window (top right): the target big enough to read.
func _card() -> Variant:
	return Clarity.card_windows[0] if not Clarity.card_windows.is_empty() else _mark("target")


func _fire_at_target(cond: Callable, limit: float) -> void:
	if not _locked_on("target"):
		await _lock_solve("target")
	await _hold_fire_until(cond, limit)


func steps() -> Array:
	return _steps_all().filter(func(st): return not st.get("sheet_only", false) or tut.sheet_shots != "")


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "SHIELDS AND DAMAGE",
			"text": "How ships take hits: shields first, then the parts behind them, which glow, smoke and crack before they break. A practice target waits ahead; nothing here can hurt you."},
		{"id": "lock", "text": "Lock on to the target: {RIGHT CLICK}.",
			"enter": _spawn_target,
			"check": func(): return _locked_on("target"),
			"marker": func(): return _mark("target"), "label": "TARGET",
			"solve": func(): await wait(0.8); await _lock_solve("target")},
		{"id": "shield", "sheet": 0.5, "text": "Its **shield** catches your shots first. Hold {CLICK} until the shield breaks.",
			"enter": _arm_target,
			# QA r15: the picture shows the bubble itself, close, at a hit.
			# QA r17: the whole bubble in the frame (camera back by its size),
			# and no TARGET plate over the hexes (lock bracket off for the still).
			"sheet_pre": func(): sheet_cam(_cap_mid(), (_side_of("target") + my_ship().global_position) * 0.5, _cap_reach() * 3.6); await wait(0.3),
			"sheet_moment": func():
				await _shield_hit()
				_tgt_keep = my_ship().target_id
				my_ship().target_id = 0
				await frames(2),
			"sheet_post": func():
				sheet_cam_off()
				if _tgt_keep != 0: my_ship().target_id = _tgt_keep,
			"sheet_hide": ["aim", "marks"],
			"sheet_out": func(): return [_bubble_box()],
			"check": _shield_down,
			"progress": func(): return 1.0 - _shield_left() / _shield0,
			"marker": func(): return _mark("target"), "label": "SHIELD",
			"hint": "The bubble flashes where it's hit. A shield refills from its own battery; with power, a broken one comes back after a few seconds.",
			"solve": func(): await _fire_at_target(_shield_down, 60.0), "limit": 80.0},
		{"id": "hull", "sheet_out": func(): return [screen_box(_mark("target"), 270.0, 190.0, 0.0)], "sheet": 1.0, "sheet_keep": ["labels"], "sheet_hide": ["aim"], "text": "Down, and its battery is flat, so it stays down. Keep firing: watch its parts turn **red**, smoke and **crack**.",
			# Vision: on a part that is plainly not the cockpit, no lock
			# bracket, so it never pairs with THE COCKPIT picture.
			"sheet_pre": func():
				_pose_damage()
				_tgt_keep = my_ship().target_id
				my_ship().target_id = 0   # no bracket, no TARGET label in this still
				await sheet_cam(_back_part(), _side_of("target"), 16.0)
				await wait(1.5),
			"sheet_post": func():
				sheet_cam_off(); _posing = false; _wear_target()
				my_ship().target_id = _tgt_keep,   # the pose raised some parts: back to worn, or BREAK IT dragged on past its limit while the crew patched
			"sheet_focus": func(): return [[_mark("target"), -1.0]], "sheet_scale": 1.3,
			"enter": _wear_target, "min_time": WATCH,
			"check": _cracked,
			"marker": func(): return _mark("target"), "label": "TARGET",
			"hint": "Cracked parts are close to breaking. Your own ship shows its damage the same way.",
			"solve": func(): await _fire_at_target(_cracked, 60.0), "limit": 80.0},
		# QA r17: THE COCKPIT read like RED, SMOKE, FIRE (a burning ship).
		# Now the whole ship whole and clean, no bracket, its cockpit ringed.
		{"id": "break", "sheet_out": func(): return [screen_box(_part_mark("target"), 420.0, 300.0, 40.0)].map(func(b): b["slide"] = true; return b),
			"sheet": 1.0, "sheet_hide": ["aim", "marks"], "text": "Break its **cockpit**: a ship is out when its cockpit or its power core breaks.",
			"enter": _let_break,
			"sheet_pre": func():
				_pose_clean()
				_tgt_keep = my_ship().target_id
				my_ship().target_id = 0
				await sheet_cam(_mark("target"), _side_of("target").lerp(my_ship().global_position, 0.5), 15.0)
				await wait(1.2),
			"sheet_post": func():
				sheet_cam_off(); _posing = false
				var d := ship_of("target")
				if d:   # back to the hurt it had: BREAK IT stays as quick as without the picture
					for i in mini(_hp_keep.size(), d.hp.size()):
						d.set_module_hp.rpc(i, _hp_keep[i])
				if _tgt_keep != 0: my_ship().target_id = _tgt_keep,
			"sheet_focus": func(): return [[_part_mark("target"), 30.0], [_mark("target"), -1.0]], "sheet_scale": 1.3,
			"check": func(): return _dead("target"),
			"progress": func(): return 1.0 - _health("target"),
			"marker": func(): return _part_mark("target"), "label": "COCKPIT",
			"solve": func(): await _fire_at_target(func(): return _dead("target"), 80.0), "limit": 100.0},
		# Card 4's two pictures (G: images and text): a fresh target, the same
		# part broken, then gone, from the same place.
		{"id": "broken", "sheet_only": true, "text": "", "sheet_out": [], "sheet": 1.0, "sheet_hide": ["aim", "marks"],
			"enter": _spawn_target,
			"sheet_pre": func(): await _pose_part(false),
			"check": func(): return tut._t_step > 12.0,
			"solve": func(): await until(func(): return tut._t_step > 12.0, 30.0)},
		{"id": "lost", "sheet_only": true, "text": "", "sheet": 1.0, "sheet_hide": ["aim", "marks"],
			"sheet_out": func(): return [_part_box().merged({"to": "shields/lost", "pair": ["broken", _part_box().box], "captions": ["BROKEN", "LOST"]})],
			"sheet_pre": func(): await _pose_part(true),
			"sheet_post": sheet_cam_off,
			"check": func(): return tut._t_step > 12.0,
			"solve": func(): await until(func(): return tut._t_step > 12.0, 30.0)},
		{"id": "stages", "card": true, "title": "BROKEN OR LOST",
			"text": "A part at zero is BROKEN: it stops working but stays, and the crew can fix it by hand. Hit it more and it is LOST: it breaks off and leaves a hole. Rebuild it after the fight (costs parts) or dock at your base."},
	]


## BROKEN OR LOST: the target whole but for one part, at zero or gone.
func _pose_part(gone: bool) -> void:
	_pose_clean()
	my_ship().target_id = 0
	var d := ship_of("target")
	var i: int = Array(d.types).rfind("hull") if d else -1
	if i < 0:
		return
	_lost_at = part_world(d, i)
	d.set_module_hp.rpc(i, 0.0)
	if gone:
		d.remove_meta("tutorial_safe")
		d._destroy_part.rpc(i)
	# From the side: what breaks off flies away past the camera, not at it.
	var off: Vector3 = (_lost_at - d.global_position).normalized().rotated(Vector3.UP, 1.1)
	await sheet_cam(d.global_position.lerp(_lost_at, 0.5), _lost_at + off * 12.0, 13.0)
	await wait(8.0 if gone else 2.0)


func _part_box() -> Dictionary:
	return screen_box(_lost_at, 360.0, 300.0)


## The target's part farthest from its cockpit (the damage picture's subject).
func _back_part() -> Vector3:
	var d := ship_of("target")
	if d == null:
		return Vector3.ZERO
	var h := first_part(d, "helm")
	var hp: Vector3 = (part_world(d, h) if h >= 0 else d.global_position)
	var best: Vector3 = d.global_position
	var far := -1.0
	for i in d.types.size():
		if Defs.family(d.types[i]) in ["shield", "helm"] or d.max_hp[i] <= 0.0:
			continue
		var p = part_world(d, i)
		if p != null and (p as Vector3).distance_to(hp) > far:
			far = (p as Vector3).distance_to(hp)
			best = p
	return best


## Between the target and the middle of its shield cap (the side facing you).
func _arc_mid() -> Variant:
	var d := ship_of("target")
	if d == null or d.shield_mods.is_empty():
		return _mark("target")
	var best := 0
	var me := my_ship()
	for a in d.shield_mods.size():
		var w: Vector3 = d.global_basis * d.arc_dir(a)
		if me and w.dot(me.global_position - d.global_position) > (d.global_basis * d.arc_dir(best)).dot(me.global_position - d.global_position):
			best = a
	var cap: Vector3 = d.global_transform * (d.cell_pos(d.shield_mods[best]) + d.arc_dir(best) * d.shield_reach(best))
	return cap * 0.65 + d.global_position * 0.35

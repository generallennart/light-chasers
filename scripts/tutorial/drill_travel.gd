extends "res://scripts/tutorial/lesson.gd"
## TRAINING: TRAVEL (G 2026-12-18, aspect list with vision).
## You start seated in your Gleaner by the Exchange (Flight School's acts set
## it up silently). Cruise to a jump gate, slow down there, jump to the next
## system, then start an emergency jump away from any gate and cancel it.
## About three minutes.

const FLOOR := 0.35

var _gate := Vector3.ZERO
var _to := -1
var _from_sys := -1


## Gates sit far out (space-big: ~100 km from the Exchange). The drill
## starts you 12 km short of the nearest one, on its open star side, so the
## cruise leg takes seconds, not minutes.
const START_OUT := 12000.0


func setup_host() -> void:
	tut.ejump_ok = true   # this drill teaches the emergency jump
	var s := my_ship()
	if s == null or _gal() == null:
		return
	_pick_gate()
	var star: Vector3 = tut.world(Vector3.ZERO)
	var back: Vector3 = star - _gate
	back.y = 0.0
	var p: Vector3 = _gate + back.normalized() * START_OUT
	for k in 8:
		var clear := true
		for r in arena.rocks:
			if (r[0] as Vector3).distance_to(p) < float(r[1]) + 400.0:
				clear = false
				break
		if clear:
			break
		p = _gate + back.normalized().rotated(Vector3.UP, 0.15 * (k + 1)) * START_OUT
	place(s, p)
	s.velocity = Vector3.ZERO


func before_simulate(s: Node) -> void:
	if s != my_ship() or tut.free_play:
		return
	for i in s.types.size():
		if not s.ghost[i] and s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * FLOOR:
			s.set_module_hp.rpc(i, s.max_hp[i] * FLOOR)


func _gal() -> Node:
	return arena.get("galaxy")


func _sys() -> int:
	var g := _gal()
	return g.ship_system(my_ship()) if g else -1


## The jump gate the drill flies to: the nearest one out of this system.
func _pick_gate() -> void:
	var g := _gal()
	_from_sys = _sys()
	var nj: Array = g.nearest_jump(my_ship().global_position, _from_sys)
	_to = int(nj[0])
	_gate = g.jump_point(_from_sys, _to)


func _ensure_gate() -> void:
	if _to < 0:
		_pick_gate()


func _gate_name() -> String:
	var g := _gal()
	return str(g.system(_to).name) if g and _to >= 0 else "the next system"


func _to_gate() -> float:
	var s := my_ship()
	return s.global_position.distance_to(_gate) if s else INF


func _nose_off(p: Vector3) -> float:
	var s := my_ship()
	return PI if s == null else (-s.global_basis.z).angle_to(p - s.global_position)


func _speed() -> float:
	var s := my_ship()
	return s.velocity.length() if s else 0.0


func _cruising() -> bool:
	var s := my_ship()
	return s != null and bool(s.cruise)


func _charging(kind: int) -> bool:
	var s := my_ship()
	return s != null and int(s.jump_kind) == kind and float(s.jump_charge) > 0.0


func _in_range() -> bool:
	return _to_gate() < 600.0   # Galaxy.JUMP_RANGE


## The arrival gate is behind you after a jump; the emergency jump step
## wants you clear of every gate.
func _clear_of_gates() -> bool:
	var g := _gal()
	if g == null or my_ship() == null:
		return false
	return float(g.nearest_jump(my_ship().global_position, _sys())[1]) > 900.0


func _away_point() -> Vector3:
	var g := _gal()
	var s := my_ship()
	var nj: Array = g.nearest_jump(s.global_position, _sys())
	var gate: Vector3 = g.jump_point(_sys(), int(nj[0]))
	var out: Vector3 = s.global_position - gate
	out.y = 0.0
	return s.global_position + out.normalized() * 1500.0


var _dbg_t := 0.0

func tick(_delta: float) -> void:
	if not tut.autoplay or my_ship() == null or _to < 0:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < _dbg_t:
		return
	_dbg_t = now + 20.0
	var s := my_ship()
	print("[travel] step %d  gate %.0f m  speed %.0f  nose %.2f  vel-off %.2f  cruise %s" % [tut.step_i, _to_gate(), _speed(),
		_nose_off(_gate), s.velocity.angle_to(_gate - s.global_position) if _speed() > 1.0 else 0.0, _cruising()])


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "TRAVEL",
			"text": "Systems are big. Cruise gets you across one fast; jump gates take you to the next system; an emergency jump gets you out from anywhere, slowly. Nothing here can hurt you."},
		{"id": "aim", "text": "The marker is a **jump gate**. Move the {MOUSE} to point your nose at it.",
			"enter": _ensure_gate,
			"check": func(): return _nose_off(_gate) < 0.12,
			"marker": func(): return _gate, "label": "JUMP GATE",
			"solve": func():
				for attempt in 3:
					if await until(func(): aim_step(_gate); return _nose_off(_gate) < 0.08, 20.0):
						return
					# The stick can rest where it reads "on course" while the
					# nose sits still (seen after a long pause at the card):
					# swing aside first, then come round to the gate.
					var me := my_ship()
					var side: Vector3 = me.global_position + me.global_basis.x * 1000.0
					await until(func(): aim_step(side); return false, 2.0)},
		{"id": "cruise", "sheet_out": func(): _cruise_ship = _ship_box(); return _cruise_box(), "sheet": 0.05,
			"sheet_pre": func(): await _row_up(), "sheet_scale": 1.4, "sheet_keep": ["keys"], "sheet_focus": func(): return [Clarity.travel_row_rect, [my_ship().global_position, -60.0]], "text": "Hold {CRUISE} to **cruise**: fast travel inside a system.",
			"check": _cruising,
			"marker": func(): return _gate, "label": "JUMP GATE",
			"hint": "Cruise takes a moment to build up. It turns wide, so point first. It won't start in a fight.",
			"solve": func():
				key(Keybinds.key("cruise"), true)   # that key alone: the words say no other
				await until(func(): aim_step(_gate); return _cruising(), 15.0)},
		{"id": "arrive", "sheet": 0.2, "text": "Let go of {CRUISE} before the gate: the ship needs a few seconds to slow down. Stop inside the ring.",
			"check": func(): return _in_range() and not _cruising() and _speed() < 40.0,
			"progress": func(): return clampf(1.0 - (_to_gate() - 600.0) / 6000.0, 0.0, 1.0),
			"marker": func(): return _gate, "label": "JUMP GATE",
			"hint": "Cruise ends a few seconds after you let go. Brake with {S}.",
			# QA r15: the picture shows slowing down: shot while cruise bleeds
			# off after the key is let go (the row reads "cruise off, slowing down").
			"sheet_pre": func():
				# The last let-go, near the gate (an off-course let-go is
				# followed by a new cruise).
				await until(func(): return my_ship() and my_ship().cruise_state == 3 and _to_gate() < 8000.0, 600.0)
				await _row_up(),
			"sheet_moment": func(): await until(func(): return my_ship() and my_ship().cruise_state == 3, 5.0),
			# QA r16: the point sat in the key row's small print. Now the
			# ship cruising beside the same ship let go, captioned big.
			"sheet_out": func(): return [{"to": "travel/arrive", "box": _ship_box(), "pair": ["cruise", _cruise_ship], "captions": ["holding SHIFT: cruising", "let go: slowing down"]}],   # keys: fixed (words on a printed sheet)
			"solve": func():
				# Cruise while far and on course; let go ~1.6 s of speed out
				# (cruise bleeds off in ~1.25 v metres; normal speed is slow), fly in, brake at 450 m.
				key(KEY_W, true)
				await until(func():
					aim_step(_gate)
					key(Keybinds.key("cruise"), _nose_off(_gate) < 0.25 and _to_gate() > maxf(1200.0, _speed() * 1.6))
					return _to_gate() < 450.0, 180.0)
				key(Keybinds.key("cruise"), false)
				key(KEY_W, false)
				key(KEY_S, true)
				await until(func(): aim_step(_gate); return _speed() < 20.0, 20.0)
				key(KEY_S, false),
			"limit": 240.0},
		{"id": "jump", "sheet": 2.0, "sheet_keep": ["keys"], "sheet_pre": func(): await _row_up(), "sheet_out": func(): return _gate_box(), "text": "Tap {JUMP} to jump through the gate. It charges a few seconds.",
			"check": func(): return _sys() >= 0 and _sys() != _from_sys,
			"progress": func(): return float(my_ship().jump_charge) if my_ship() else 0.0,
			"marker": func(): return _gate, "label": "JUMP GATE",
			"hint": "Tap, don't hold. Tap again while it charges to cancel. Jumps burn a little Volatiles fuel.",
			"solve": func():
				await tap(Keybinds.key("jump"))
				await until(func(): return _sys() != _from_sys, 80.0),
			"limit": 100.0},
		{"id": "away", "text": "A new system. Fly away from the gate behind you.",
			"check": _clear_of_gates,
			"progress": func(): return clampf(float(_gal().nearest_jump(my_ship().global_position, _sys())[1]) / 900.0, 0.0, 1.0),
			"solve": func():
				var p := _away_point()
				key(KEY_W, true)
				await until(func(): aim_step(p); return _clear_of_gates(), 60.0)
				key(KEY_W, false),
			"limit": 80.0},
		{"id": "ejump", "text": "Far from any gate, hold {JUMP} to start an **emergency jump**.",
			"check": func(): return _charging(2),
			"hint": "It jumps toward the gate your nose points at, but takes 25 s, without jump fuel 60 s. A hit on your jump drive or a tractor stops it.",
			"solve": func():
				key(Keybinds.key("jump"), true)
				await until(func(): return _charging(2), 8.0)
				key(Keybinds.key("jump"), false),
			"limit": 20.0},
		{"id": "cancel", "sheet": 0.4, "sheet_keep": ["keys", "volley"], "sheet_focus": func(): return [hud_rect("_volley_label"), [Clarity.travel_row_rect, -1.0]], "text": "Tap {JUMP} again to cancel it: you stay here.",
			"check": func(): return not _charging(2) and int(my_ship().jump_kind) == 0,
			"solve": func():
				await wait(1.5)
				await tap(Keybinds.key("jump"))
				await until(func(): return int(my_ship().jump_kind) == 0, 6.0)},
	]


## The cruise picture: own ship and the travel row under it (vision: the key
## row whole). The row is placed per frame, so the box follows it.
func _cruise_box() -> Array:
	var r: Rect2 = Clarity.travel_row_rect
	if r.size.x < 1.0:
		return [{"box": [250, 300, 1010, 560]}]
	var w := maxf(670.0, r.size.x + 24.0)   # the ship whole: the row alone would cut its top
	var x0 := clampf(r.get_center().x - w * 0.5, 0.0, maxf(0.0, 1280.0 - w))
	var y1 := clampf(r.end.y + 24.0, 260.0, 720.0)
	var h := w * 0.42
	return [{"box": [int(x0), int(maxf(0.0, y1 - h)), int(minf(1280.0, x0 + w)), int(y1)]}]


## The gate, your ship and the row below it that counts the jump down.
func _gate_box() -> Array:
	var r: Rect2 = Clarity.travel_row_rect
	var w := maxf(640.0, r.size.x + 24.0)
	return [{"box": [int(640.0 - w * 0.5), 196, int(640.0 + w * 0.5), int(maxf(r.end.y, 540.0) + 14.0)]}]


## Wait (up to 3 s) until the travel row is on screen for the still.
func _row_up() -> void:
	for i in 180:
		if Clarity.travel_row_on() and Clarity.travel_row_rect.size.x > 1.0:
			return
		await tut.get_tree().process_frame


## The SLOW DOWN picture: own ship and the travel row reading "cruise off,
## slowing down", whole.
func _slow_box() -> Dictionary:
	var r: Rect2 = Clarity.travel_row_rect
	var v = tut._screen_px([my_ship().global_position, 1.0])
	if r.size.x < 1.0 or v == null:
		return {"to": "travel/arrive", "box": [250, 220, 1010, 560]}
	var area := r.expand(Vector2(v[0], v[1]) + Vector2(0, -90)).expand(Vector2(v[0], v[1]) + Vector2(0, 60)).grow(24.0)
	var w := maxf(area.size.x, 760.0)
	var h := maxf(area.size.y, w * 9.0 / 32.0)
	var cx := area.get_center().x
	var cy := area.get_center().y
	var x0 := clampf(cx - w * 0.5, 0.0, maxf(0.0, 1280.0 - w))
	var y0 := clampf(cy - h * 0.5, 0.0, maxf(0.0, 720.0 - h))
	return {"to": "travel/arrive", "slide": true, "box": [int(x0), int(y0), int(minf(1280.0, x0 + w)), int(minf(720.0, y0 + h))]}


var _cruise_ship := [400, 220, 880, 500]

## Own ship and the space round it (its engine flare, the speed streaks).
func _ship_box() -> Array:
	var v = tut._screen_px([my_ship().global_position, 1.0])
	var c := Vector2(640, 360) if v == null else Vector2(v[0], v[1])
	var x0 := clampf(c.x - 200.0, 0.0, 880.0)
	var y0 := clampf(c.y - 190.0, 0.0, 440.0)   # bottom 90 px under the ship: the key row stays out
	return [int(x0), int(y0), int(x0 + 400.0), int(y0 + 280.0)]

extends "res://scripts/tutorial/drill_ram.gd"
## TRAINING: MINES (vision 24 Dec 2026, specs/training-mines-saw-plan.md).
## You lay three mines and see one work without you; then a line of theirs lies
## in your way and you shoot a gap or fly round. All at the helm. The saw has
## its own lesson (drill_saw.gd), because it may show later.

const LAYER := "Minelayer"
const LAID := 3              # mines you lay
const REFILL := 1.0          # s the lesson lets the rack take, a match has Mines.COOLDOWN
const CHASE := 25.0          # m/s the corvette comes over your line at
const FIELD_AT := 200.0      # m to their mines
const FIELD_GAP := 40.0      # m between them: no way through without shooting one
const SHOOT_AT := 75.0       # m from a mine: most shots hit it, and it does not reach you
const BEYOND := 160.0        # m behind them: where you are going
var _seen_laid := 0          # mines you laid
var _known := {}
var _went_off := false       # one of yours blew under the enemy
var _torn_rooms := 0
var _line := []              # their mines: [the middle one, the way over them, where you started, your yaw]
var _warned_mine := false
var _field_hits := 0
var _through := false


func setup_host() -> void:
	_held = false
	_go_clear()
	_take_ship(LAYER, "helm")


## Lessons start beside the Exchange, and no mine may lie at a dock: the
## nearest place from which a whole line fits, with no rock on it.
func _go_clear() -> void:
	var s := my_ship()
	var fwd: Vector3 = -s.global_basis.z
	for far in range(0, 2000, 100):
		for way: Vector3 in [fwd, -fwd, s.global_basis.x, -s.global_basis.x]:
			var p: Vector3 = s.global_position + way * far
			if range(-200, 500, 100).all(func(d): return _free_for_mines(p + fwd * d)):
				place(s, p)
				return


func _free_for_mines(p: Vector3) -> bool:
	return Mines.no_lay(arena, p, int(my_ship().system)) == "" \
		and not arena.rocks.any(func(r): return (r[0] as Vector3).distance_to(p) < float(r[1]) + 90.0)


## The small corvette without its shield: what a mine does to it shows.
static func bare(title: String, front := "Lp") -> Dictionary:
	var d := boat(front, title)
	var rows: Array = d.layers[0].duplicate()
	if front == "Lp":
		rows[0] = ". TbLp^fLpTb. "   # two lasers: a mine takes four volleys of one
	rows[2] = "Trh h h h m Tl"
	rows[3] = "+ h h h QaQa+ "
	rows[4] = "~ h h h QaQa# "
	d.layers = {0: rows}
	return d


func _step() -> String:
	return str(tut.step().get("id", ""))


# --- Stage --------------------------------------------------------------------

func _clear_mines() -> void:
	for id in arena.mines.keys():
		arena.mine_gone.rpc(id, Mines.GONE)
	_known = {}


## You look back along your line, and a corvette comes over it after you.
func _put_chaser() -> void:
	if _own_mines().is_empty():   # this step was started on its own
		_drop_line()
	var s := my_ship()
	var far := _far_mine()
	var way: Vector3 = (far - s.global_position).normalized()
	s.velocity = Vector3.ZERO
	s.rotation = Vector3(0, atan2(-way.x, -way.z), 0)
	ctl()._set_heading_from(s)
	var p: Vector3 = far + way * 170.0
	var e := spawn("foe", PIRATE, bare("Practice ship", "h "), p, _face_me(p), false)
	if e:
		e.set_meta("lesson_target", true)


func _drop_line() -> void:
	var s := my_ship()
	for k in LAID:
		arena.mine_add.rpc(arena.next_mine, s.global_position + s.global_basis.z * (60.0 + 40.0 * k), Vector3.ZERO, int(s.system), s.team, s.ship_id, Mines.WAKE)
		arena.next_mine += 1


func _own_mines() -> Array:
	return Mines.out_of(arena, my_ship()) if my_ship() else []


func _mine_at(id: int) -> Vector3:
	return Mines.at(arena.mines[id], Defs.game_time())


## The one of yours farthest from you: the first the chaser meets.
func _far_mine() -> Vector3:
	var s := my_ship()
	var best: Vector3 = s.global_position + s.global_basis.z * 60.0
	var far := 0.0
	for id in _own_mines():
		var d := _mine_at(id).distance_to(s.global_position)
		if d > far:
			far = d
			best = _mine_at(id)
	return best


## Three of theirs across your way, closer together than your ship is wide with
## the reach of a mine on both sides.
func _put_field() -> void:
	_send_off()
	_clear_mines()
	_take_ship(bare("Trainer"), "helm")
	await wait(0.5)
	var s := my_ship()
	s.remove_meta("tutorial_safe")   # a mine you touch costs a real room
	var goal := _clear_spot(FIELD_AT + BEYOND, 0.0)
	var way: Vector3 = (goal - s.global_position).normalized()
	_line = [s.global_position + way * FIELD_AT, way, s.global_position, s.rotation.y]
	_lay_field()


func _lay_field() -> void:
	_clear_mines()
	var side: Vector3 = (_line[1] as Vector3).cross(Vector3.UP).normalized()
	for k in [-1, 0, 1]:
		arena.mine_add.rpc(arena.next_mine, _line[0] + side * FIELD_GAP * k, Vector3.ZERO, int(my_ship().system), PIRATE, 0, Mines.WAKE)
		arena.next_mine += 1


func _goal() -> Variant:
	return null if _line.is_empty() else _line[0] + _line[1] * BEYOND


## Their mine nearest to your nose, or null.
func _their_mine() -> Variant:
	var best = null
	var off := 0.5
	for id in arena.mines:
		if int(arena.mines[id].team) == PIRATE:
			var o := nose_off(_mine_at(id))
			if o < off:
				off = o
				best = _mine_at(id)
	return best


# --- Rules of the stage ---------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s == my_ship():
		return false
	if s == ship_of("foe"):
		s.inputs[seat] = {}
		return true
	return super.seat_input(s, seat)   # the ships you left stay where they are


func before_simulate(s: Node) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var step := _step()
	if s == my_ship():
		if step == "lay":
			for i in s.types.size():
				if s.types[i] == "mines":
					s.cooldown[i] = minf(s.cooldown[i], REFILL)
	elif s == ship_of("foe") and not s.has_meta("lesson_done"):
		if step == "works":
			s.velocity = Vector3.ZERO if _went_off else s.global_position.direction_to(_far_mine()) * CHASE
			s.ang_velocity = Vector3.ZERO


func tick(_delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var s := my_ship()
	if s == null:
		return
	match _step():
		"lay":
			for id in _own_mines():
				if not _known.has(id):
					_known[id] = true
					_seen_laid += 1
		"works":
			_watch_chaser()
		"field":
			_watch_field(s)


func _watch_chaser() -> void:
	var e := ship_of("foe")
	if e == null or _went_off or _own_mines().size() >= LAID:   # a room lost to anything else does not count
		return
	var n := _dead_rooms(e).size()
	if n > 0:
		_went_off = true
		_torn_rooms = n
		_look_t = Defs.game_time()
		print("[mines] one of yours broke %d room(s) of the corvette, %d of 3 left" % [n, _own_mines().size()])


func _watch_field(s: Node) -> void:
	if _line.is_empty() or _through:
		return
	if not Mines.ahead(arena, s).is_empty():
		_warned_mine = true
	if not _dead_rooms(s).is_empty():
		_field_hits += 1
		print("[mines] you touched one: %d room(s) gone, once more" % _dead_rooms(s).size())
		for i in s.types.size():
			if s.max_hp[i] > 0.0:
				s.set_module_hp.rpc(i, s.max_hp[i])
		s.breaches = {}
		s.fires = {}
		place(s, _line[2])
		s.velocity = Vector3.ZERO
		s.rotation = Vector3(0, _line[3], 0)
		ctl()._set_heading_from(s)
		_lay_field()
		return
	if (s.global_position - _line[0]).dot(_line[1]) > s.radius + Mines.EDGE:
		_through = true
		print("[mines] through, warned %s, %d hit(s) before" % [_warned_mine, _field_hits])


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if _seen_laid < LAID:
		out.append("end/you laid %d mines, not %d" % [_seen_laid, LAID])
	if not _went_off or _torn_rooms != Mines.ROOMS:
		out.append("end/your mine broke %d rooms of the corvette, the card says %d" % [_torn_rooms, Mines.ROOMS])
	if not _through or not _warned_mine:
		out.append("end/you did not get past their mines after a warning")
	return out


# --- Stills ---------------------------------------------------------------------

func _freeze_cam(at: Vector3, off: Vector3) -> void:
	Engine.time_scale = 0.02
	await sheet_cam(at, at + off, 20.0)
	if _sheet_pin:
		_sheet_pin.xf = Transform3D(Basis.IDENTITY, at + off).looking_at(at, Vector3.UP)
	await frames(3)


func _thaw_cam() -> void:
	Engine.time_scale = 1.0
	sheet_cam_off()


func _pose_lay() -> void:
	await until(func(): return _own_mines().size() >= 2, 60.0)
	await wait(0.7)
	var s := my_ship()
	var last := Vector3.ZERO
	for id in _own_mines():
		last = _mine_at(id)
	var b: Basis = s.global_basis
	await _freeze_cam(s.global_position.lerp(last, 0.5), b.z * 24.0 + b.x * 16.0 + Vector3.UP * 14.0)


func _pose_works() -> void:
	await until(func(): return _went_off, 60.0)
	var e := ship_of("foe")
	await _freeze_cam(e.global_position, e.global_basis.z * -16.0 + e.global_basis.x * 14.0 + Vector3.UP * 14.0)


# --- Autoplay -------------------------------------------------------------------

func _lay_solve() -> void:
	key(KEY_W, true)
	for k in 12:
		await wait(1.4)
		if _seen_laid >= LAID:
			break
		await tap(Keybinds.key("mine"))
	key(KEY_W, false)


func _field_solve() -> void:
	await until(func(): return not _line.is_empty() and _their_mine() != null, 10.0)
	await until(func(): aim_step(_line[0]); return nose_off(_line[0]) < 0.01, 14.0)
	for _go in 3:   # near enough for most shots to hit so small a thing
		key(KEY_W, true)
		await until(func(): aim_step(_line[0]); return _to_line() < SHOOT_AT + my_ship().velocity.length() * 1.5, 60.0)
		key(KEY_W, false)
		key(KEY_S, true)
		await until(func(): aim_step(_line[0]); return my_ship().velocity.dot(_line[1]) < 1.0, 8.0)
		key(KEY_S, false)
		if _to_line() < SHOOT_AT + 15.0:
			break
	print("[mines] shooting from %.0f m" % _to_line())
	var t0 := Defs.game_time()
	button(MOUSE_BUTTON_LEFT, true)
	await until(func(): aim_step(_line[0]); return not _middle_stands() or _through, 60.0)
	button(MOUSE_BUTTON_LEFT, false)
	print("[mines] a gap after %.0f s" % (Defs.game_time() - t0))
	key(KEY_W, true)
	await until(func(): aim_step(_goal()); return _through, 60.0)
	key(KEY_W, false)


## The one straight ahead: a stray shot may take one beside it, that is no gap.
func _middle_stands() -> bool:
	return arena.mines.keys().any(func(id): return int(arena.mines[id].team) == PIRATE and _mine_at(id).distance_to(_line[0]) < FIELD_GAP * 0.5)


func _to_line() -> float:
	return my_ship().global_position.distance_to(_line[0])


func _count_theirs() -> int:
	return arena.mines.values().filter(func(m): return int(m.team) == PIRATE).size()


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "MINES",
			"text": "A **mine** holds a place while you are gone. You start in a Minelayer."},
		{"id": "lay", "sheet": 0.0, "sheet_out": [{"to": "mines/lay", "box": [350, 235, 900, 544]}], "sheet_hide": ["marks", "aim"], "sheet_pre": _pose_lay, "sheet_post": _thaw_cam,
			"text": "Fly on ({W}) and press {MINE} **three times**: each leaves a mine behind you. This lesson refills your rack at once, in a match the next one takes %d s." % int(Mines.COOLDOWN),
			"check": func(): return _seen_laid >= LAID,
			"hint": "Let a second pass between two, so they do not lie on one spot.",
			"solve": _lay_solve, "limit": 60.0},
		{"id": "works", "enter": _put_chaser, "sheet": 0.0, "sheet_out": [{"to": "mines/works", "box": [400, 287, 1166, 717]}], "sheet_hide": ["marks", "aim"], "sheet_pre": _pose_works, "sheet_post": _thaw_cam,
			"text": "You look back: a ship comes after you, over your line. Do nothing. A mine goes off **%d m** from an enemy hull and breaks one room." % int(Mines.NEAR),
			"check": func(): return _went_off and Defs.game_time() - _look_t > 4.0,
			"marker": func(): return _mark("foe"), "label": "PRACTICE SHIP",
			"solve": func(): await until(func(): return _went_off and Defs.game_time() - _look_t > 4.0, 40.0), "limit": 60.0},
		{"id": "field", "enter": _put_field, "sheet": 0.0, "sheet_out": [{"to": "mines/ahead", "box": [330, 130, 950, 530]}], "sheet_hide": ["marks", "aim"],
			"sheet_pre": func(): await until(func(): return not Mines.ahead(arena, my_ship()).is_empty() and _count_theirs() == 3, 60.0),
			"text": "Now three of **theirs** lie across your way. No map shows them, only their lamps. Shoot a gap, or fly well round them, and get past. Touch one and you lose a room and start again.",
			"check": func(): return _through,
			"marker": _goal, "label": "GET PAST",
			"hint": "Brake ({S}) at about %d m and shoot: from far off most shots miss so small a thing." % int(SHOOT_AT),
			"solve": _field_solve, "limit": 150.0},
		{"id": "end", "card": true, "title": "MINES",
			"text": "Mines hold a place you cannot watch, and whoever looks flies round them. So lay them where nobody looks."},
	]

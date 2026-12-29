extends "res://scripts/tutorial/drill_mines.gd"
## TRAINING: SAW (vision 24 Dec 2026, specs/training-mines-saw-plan.md): you
## grapple a hull, saw a room out of it behind its raised shield, and last tear
## free of an enemy saw. All at the helm.

const SAWYER := "Sawfish"
## Nobody aboard, no thrusters: it stays where it is. A raised shield in front.
const RAFT := {
	"name": "Practice hull", "category": "Pirates", "size": "S",
	"note": "Training: a hull to saw open, behind a raised shield.",
	"layers": {0: [
		"h h h h h ",
		"h Sf+ h h ",
		"h + + h h ",
		"h + + * h ",
		"h h H h h ",
		"# h h h # ",
	]},
}
const SAW_AT := 45.0         # m to the hull you saw: a Sawfish pilot scatters 2.7 m at 90 m, past so flat a hull

var _hooked := false
var _shield_up := false      # while your saw ate, the shield still stood
var _sawn := false
var _held_by := false        # their saw was in you
var _paid := 0              # rooms tearing free cost you
var _free := false


func setup_host() -> void:
	_held = false
	_go_clear()
	_take_ship(SAWYER, "helm")


# --- Stage --------------------------------------------------------------------

func _put_raft() -> void:
	_clear_mines()
	_send_off()
	_take_ship(SAWYER, "helm")
	await wait(0.5)
	var p := _clear_spot(SAW_AT, 0.0)
	var d := _spawn_pirate("drone", RAFT, p, _face_me(p), 1.0)
	if d:
		d.set_meta("lesson_target", true)
		# The click that throws the hook fires the lasers too: its cockpit and
		# reactor hold, or nothing is left to saw. Every other room comes out.
		d.set_meta("mercy", range(d.types.size()).filter(func(i): return d.types[i] in Defs.BRAINS or Defs.family(d.types[i]) == "reactor"))
		_rooms = range(d.types.size()).filter(func(i): return not d.ghost[i] and d.hp[i] > 0.0)


## Ahead of you, its disc in your bow, where people meet it (QA round 44): a boost back tears you off it.
func _put_sawyer() -> void:
	_send_off()
	_take_ship("Ranger", "helm")
	await wait(0.5)
	var s := my_ship()
	var e := spawn("foe", PIRATE, SAWYER, s.global_position - s.global_basis.z * 60.0, s.rotation.y + PI, true)
	if e == null:
		return
	e.set_meta("lesson_target", true)
	var k := _bow_part(s)
	e.global_position += s.to_global(s.cell_pos(k)) - s.global_basis.z * s.CELL * 0.8 - e.global_transform * Saws.disc(e, Saws.arms(e)[0])
	e.velocity = s.velocity
	_held_by = false


## The tip of your left side: between the two arms of the bow the disc would not show.
func _bow_part(s: Node) -> int:
	var live := range(s.types.size()).filter(func(i): return not s.ghost[i] and s.hp[i] > 0.0)
	var left: float = live.map(func(i): return s.cell_pos(i).x).min()
	var tip := live.filter(func(i): return s.cell_pos(i).x < left + s.CELL * 1.6)
	tip.sort_custom(func(a, b): return s.cell_pos(a).z < s.cell_pos(b).z)
	return tip[0]


# --- Rules of the stage ---------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	var ours := super(s, seat)
	if ours and s == ship_of("foe") and seat == "helm" and _step() == "onyou" and my_ship() and not Saws.arms(s).is_empty() and not _free:
		s.inputs[seat] = Saws.bot_think(s, my_ship(), arena)
	return ours


func before_simulate(s: Node) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var step := _step()
	if s == my_ship() and step == "onyou" and not _free:   # reading takes longer than the saw does
		for i in s.types.size():
			if not s.ghost[i] and s.hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * 0.5:
				s.set_module_hp.rpc(i, s.max_hp[i] * 0.5)
	elif s == ship_of("foe") and step == "onyou" and _free and not s.has_meta("lesson_done"):
		s.velocity = Vector3.ZERO
	elif s == ship_of("drone") and step in ["hook", "saw"]:
		for a in s.shield_arc_hp.size():   # down for the harpoon, then one layer, always up
			s.shield_arc_hp[a] = 99.0 if step == "saw" else 0.0


func tick(_delta: float) -> void:
	if _free and my_ship() and (tut.free_play or _step() == "end"):
		my_ship().fires = {}   # the torn parts smoulder on, also under the done panel: not the learner's to fight
		my_ship().breaches = {}
	if tut.free_play or tut.lesson != self:
		return
	var s := my_ship()
	if s == null:
		return
	match _step():
		"hook":
			_hooked = _hooked or s.hook_on.begins_with("ship:")
		"saw":
			_watch_saw(s)
		"onyou":
			_watch_free(s)


func _watch_saw(s: Node) -> void:
	var d := ship_of("drone")
	if d == null or _sawn:
		return
	for n in range(0, s.saws.size(), 3):
		if s.saws[n + 1] == d.ship_id:
			_shield_up = _shield_up or d.shield_arc_hp.size() > 0 and d.shield_arc_hp[0] > 50.0
	if _shield_up and _dead_rooms(d).size() > _lost.size():
		_sawn = true
		_look_t = Defs.game_time()
		print("[saw] your saw cut a room out behind the raised shield")


func _watch_free(s: Node) -> void:
	var e := ship_of("foe")
	if e == null or _free:
		return
	_held_by = _held_by or not Saws.on_us(s, arena).is_empty()
	if _held_by and (s.get_meta("saw_free", {}).has(e.ship_id) or Saws.arms(e).is_empty()):
		_free = true
		_look_t = Defs.game_time()
		_paid = _dead_rooms(s).size()
		print("[saw] you are free, %d room(s) lost, its arm %s" % [_paid, "stands" if not Saws.arms(e).is_empty() else "is off"])


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if not _hooked:
		out.append("end/the hook held nothing")
	if not _sawn:
		out.append("end/your saw cut no room out behind a raised shield")
	if not _free:
		out.append("end/you did not get free of their saw")
	elif _paid < 2:
		out.append("end/tearing free cost %d room(s), the lesson says two" % _paid)
	return out


# --- Stills ---------------------------------------------------------------------

func _pose_saw() -> void:
	await until(func(): return not my_ship().saws.is_empty() and my_ship().saws[1] > 0, 60.0)
	await wait(0.4)
	var s := my_ship()
	var at: Vector3 = s.global_transform * Saws.disc(s, Saws.arms(s)[0])
	await _freeze_cam(at, s.global_basis.x * 15.0 + s.global_basis.z * 6.0 + Vector3.UP * 9.0)


func _pose_hook() -> void:
	await until(func(): return my_ship().hook_on != "", 60.0)
	var s := my_ship()
	var mid: Vector3 = s.global_position.lerp(ship_of("drone").global_position, 0.5)
	# Above the middle of the frame: clear of the ship panel and the second view.
	await _freeze_cam(mid + Vector3.DOWN * 9.0, s.global_basis.x * 36.0 + s.global_basis.z * 12.0 + Vector3.UP * 26.0)


## From their right: the disc leans that way, from the other side only its edge shows.
func _pose_onyou() -> void:
	await until(func(): return _held_by, 30.0)
	await wait(0.5)
	var e := ship_of("foe")
	var at: Vector3 = e.global_transform * Saws.disc(e, Saws.arms(e)[0])
	var b: Basis = my_ship().global_basis
	await _freeze_cam(at + Vector3.UP * 3.0, b.x * -15.0 - b.z * 6.0 + Vector3.UP * 11.0)


# --- Autoplay -------------------------------------------------------------------

func _hook_solve() -> void:
	await until(func(): aim_step(_drone_at()); return nose_off(_drone_at()) < 0.02, 14.0)
	var d := ship_of("drone")
	for i in d.types.size():   # guard: a lucky volley into its cockpit and reactor does not end the lesson
		if d.types[i] in Defs.BRAINS or Defs.family(d.types[i]) == "reactor":
			d._hurt(i, 999.0, arena)
	for k in 10:
		if _hooked:
			return
		await click(MOUSE_BUTTON_LEFT)
		await until(func(): aim_step(_drone_at()); return _hooked, 3.0)


func _saw_solve() -> void:
	key(Keybinds.key("saw"), true)
	await until(func():
		aim_step(_drone_at())
		return _sawn, 60.0)
	key(Keybinds.key("saw"), false)


func _free_solve() -> void:
	await until(func(): return _held_by, 20.0)
	await wait(1.5)   # a person has to read it first
	key(KEY_S, true)
	key(Keybinds.key("cruise"), true)
	await until(func(): return _free, 15.0)
	key(Keybinds.key("cruise"), false)
	key(KEY_S, false)


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "SAW",
			"text": "A **saw** eats whatever it touches, and it only reaches %d m. You start in a Sawfish." % roundi(Saws.REACH * my_ship().CELL if my_ship() else 6)},
		{"id": "hook", "enter": _put_raft, "sheet": 0.0, "sheet_out": [{"to": "saw/hook", "box": [386, 14, 984, 314]}], "sheet_hide": ["marks", "aim"], "sheet_pre": _pose_hook, "sheet_post": _thaw_cam,
			"text": "You fly a Sawfish. First hold them: point your nose at the hull and click. The **hook** bites, but never through a raised shield. Theirs is down now.",
			"check": func(): return _hooked,
			"marker": _drone_at, "label": "HULL",
			"solve": _hook_solve, "limit": 60.0},
		{"id": "saw", "enter": func(): _lost = _dead_rooms(ship_of("drone")) if ship_of("drone") else [], "sheet": 0.0, "sheet_out": [{"to": "saw/saw", "box": [380, 200, 882, 482]}], "sheet_hide": ["marks", "aim"], "sheet_pre": _pose_saw, "sheet_post": _thaw_cam,
			"text": "Hold {SAW}: the line reels them in, and at your arm the saw starts. Their shield is up again: the saw does not care. Cut **one room** out.",
			"check": func(): return _sawn and Defs.game_time() - _look_t > 2.0,
			"marker": _drone_at, "label": "HULL",
			"hint": "Keep it held. Is the line gone, go slowly ({W}) until your arm touches them, under %d m/s." % int(Defs.RAM_MIN_SPEED),
			"solve": _saw_solve, "limit": 90.0},
		{"id": "onyou", "enter": _put_sawyer, "sheet": 0.0, "sheet_out": [{"to": "saw/onyou", "box": [330, 140, 883, 540]}], "sheet_hide": ["marks", "aim"],
			"sheet_pre": _pose_onyou, "sheet_post": _thaw_cam,
			"text": "One of theirs saws at your bow. This lesson mends what it eats until you answer. Its disc is in, so tearing free costs that part and the one behind: hold {S} and {CRUISE}, a **boost** away from the arm. Boost while it only pulls you in, and you lose nothing.",
			"check": func(): return _free and Defs.game_time() - _look_t > 2.0,
			"marker": func(): return _mark("foe"), "label": "SAWFISH",
			"solve": _free_solve, "limit": 60.0},
		{"id": "end", "card": true, "title": "SAW",
			"text": "A saw wins only while they stay: hold them first, and never sit still when one touches you. Whoever tears free takes a third of your arm along, and your boost for %d s. Without the arm a Sawfish rarely gets away." % int(Saws.BOOST_REST)},
	]

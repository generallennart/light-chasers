extends "res://scripts/tutorial/drill_flying.gd"
## TRAINING: THE MATCH (G 2026-12-18 aspect list with vision). What a match
## is about: your Outpost, the Core in its vault, how a team goes out. The
## playable part uses YOUR OWN Core (safe: no enemy reacts to it): it is
## knocked loose near you, you fly into it to take it aboard and carry it
## home to the vault. Vision: no respawn detail and no capture rules beyond
## one neutral line ("you come back at your base or a ship").

const LOOSE_AT := 420.0     # metres behind you where the Core is knocked loose

var _base: Node = null
var _dropped := false


func _rules() -> Node:
	return arena.get("match_rules")


func _team() -> int:
	return int(me().get("team", 0))


func _core() -> Dictionary:
	var r := _rules()
	return r.cores.get(_team(), {}) if r else {}


func _outpost() -> Node:
	if _base == null or not is_instance_valid(_base):
		var r := _rules()
		_base = r.home_base(_team()) if r else null
	return _base


func _outpost_pos() -> Variant:
	var b := _outpost()
	return b.global_position if b else null


## Start 380 m out from your Outpost (outside its 300 m delivery reach),
## so it reads on screen; the Core is knocked loose behind you.
func setup_host() -> void:
	var s := my_ship()
	var p = _outpost_pos()
	if s == null or p == null:
		return
	var d: Vector3 = s.global_position - (p as Vector3)
	d.y = 0.0
	place(s, (p as Vector3) + d.normalized() * 380.0)
	s.velocity = Vector3.ZERO


func _vault_pos() -> Variant:
	var r := _rules()
	var b := _outpost()
	return r.vault_world(b) if r and b else null


## The vault part itself (sheet still: the camera looks at it).
func _vault_part() -> Variant:
	var b := _outpost()
	if b == null:
		return null
	var i: int = b.types.find("vault")
	return part_world(b, i) if i >= 0 else _vault_pos()


func _to_outpost() -> float:
	var p = _outpost_pos()
	return my_ship().global_position.distance_to(p) if p != null else 0.0


func _core_pos() -> Variant:
	var c := _core()
	return c.get("pos") if c.get("state", "") == "dropped" else null


func _carrying() -> bool:
	var c := _core()
	var s := my_ship()
	return s != null and c.get("state", "") == "carried" and int(c.get("carrier", 0)) == int(s.ship_id)


func _knock_loose() -> void:
	var r := _rules()
	var c := _core()
	if r == null or c.is_empty() or c.state != "home":
		return
	r._drop_core(_team(), _clear_spot(LOOSE_AT, PI), "knocked loose for practice")
	# A loose Core reveals its team every minute; not in practice (the
	# notice would sit on the Core's own marker).
	r._next_reveal[_team()] = r.clock + 9999.0
	_dropped = true


## Your Core goes home whatever happens (skip, leave, fail): the match after
## the drill is a real one.
func _core_home() -> void:
	var r := _rules()
	var b := _outpost()
	if r:
		r._next_reveal[_team()] = 0.0   # the real rule again
	if r and b and _core().get("state", "") != "home":
		r._core_home(_team(), b)


## Your team's bot ships hold still while you practise: they fetch a loose
## Core themselves and would carry yours home before you reach it.
func seat_input(s: Node, seat: String) -> bool:
	var me := my_ship()
	if tut.free_play or me == null or s == me or s.team != me.team or s.design.get("base", false):
		return false
	# The match's bot strategy picks goals of its own (fetch a loose Core):
	# keep it guarding where it is.
	var r := _rules()
	if r and r.get("_bot_state") != null:
		r._bot_state[s.ship_id] = {"goal": "guard", "at": r.clock + 5.0, "dest": s.global_position, "sys": arena.galaxy.ship_system(s) if arena.galaxy else 0}
	s.inputs[seat] = {"auto": 1, "hold_vel": Vector3.ZERO} if seat == "helm" else {}
	return true


## Skipped or left early: the Core still goes home once the drill is over.
func tick(_delta: float) -> void:
	if _dropped and tut.free_play:
		_dropped = false
		_core_home()


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "THE MATCH",
			"text": "Every team has an **Outpost**, and in its vault the team's **Core**. If the enemy takes your Core home and keeps it, or you have no ships, no spares and no hangar left, your team is out. The last team standing wins."},
		{"id": "outpost", "sheet": 2.5, "text": "Turn to your **Outpost**: it repairs ships close by, keeps spare ships, and holds your Core.",
			"sheet_focus": func(): return [[_outpost_pos(), 90.0]],
			"marker": _outpost_pos, "label": "YOUR OUTPOST",
			"check": func(): return _nose_to(_outpost_pos()) < 0.25, "min_time": 3.5,
			"solve": func(): await until(func(): aim_step(_outpost_pos()); return _nose_to(_outpost_pos()) < 0.15 and tut._t_step > 4.0, 25.0)},
		{"id": "loose", "sheet_out": [{"box": [8, 12, 300, 300], "ring": [106, 190, 22]}, {"to": "finding/core", "box": [330, 300, 575, 420]}], "sheet": 1.5, "enter": _knock_loose,
			"text": "Your Core was knocked **loose**, somewhere behind you! Find its marker and fly into it to take it aboard.",
			"sheet_keep": ["labels"],
			"sheet_pre": func():
				var c: Vector3 = _core_pos()
				var side: Vector3 = (c - my_ship().global_position).cross(Vector3.UP).normalized()
				await sheet_cam(c + side * 4.0, my_ship().global_position, 13.0),
			"sheet_post": sheet_cam_off,
			"check": _carrying,
			"hint": "A loose Core shows on every map, for every team. Whoever touches it first takes it.",
			"solve": func():
				await until(func():
					var p = _core_pos()
					if p != null:
						# Straight behind, the stick has no side to turn to.
						if _nose_to(p) > 2.4:
							aim_step(my_ship().global_position + my_ship().global_basis.x * 200.0)
						else:
							aim_step(p)
						key(KEY_W, _speed() < 25.0 or my_ship().global_position.distance_to(p) > 120.0)
					return _carrying(), 90.0)
				key(KEY_W, false),
			"limit": 120.0},
		{"id": "home", "sheet": 2.0, "text": "Carry it home: fly back to your **Outpost**. A Core is heavy: it slows you.",
			"marker": _outpost_pos, "label": "YOUR OUTPOST",
			"sheet_focus": func(): return [Clarity.own_ship_rect],
			"check": func(): return _core().get("state", "") == "home",
			"progress": func(): return clampf(1.0 - (_to_outpost() - 300.0) / 2500.0, 0.0, 1.0),
			"solve": func():
				key(KEY_W, true)
				await until(func():
					# Straight behind, the stick has no side to turn to: turn
					# off to one side first.
					if _nose_to(_outpost_pos()) > 2.4:
						aim_step(my_ship().global_position + my_ship().global_basis.x * 200.0)
					else:
						aim_step(_outpost_pos())
					key(Keybinds.key("cruise"), _nose_to(_outpost_pos()) < 0.25 and _to_outpost() > maxf(1000.0, _speed() * 1.6))
					return _core().get("state", "") == "home", 180.0)
				key(Keybinds.key("cruise"), false)
				key(KEY_W, false),
			"limit": 240.0},
		{"id": "vault", "sheet_out": [], "sheet": 2.5, "enter": _core_home,
			"solve": func(): await until(func(): aim_step(_vault_pos()); return tut._t_step > 4.5, 10.0),
			"text": "Home: your Core is back in the **vault**. An enemy Outpost has one just like it.",
			"sheet_keep": ["labels"],
			"sheet_pre": func(): await sheet_cam(_vault_part(), my_ship().global_position, 34.0),
			"sheet_post": sheet_cam_off,
			"marker": _vault_pos, "label": "VAULT",
			"check": func(): return true, "min_time": 4.0},
		# Re-check "a boarder holding {FIX} at it" against the capture rules
		# once capture lands (vision).
		{"id": "steal", "card": true, "title": "TAKING THEIRS",
			"text": "A Core is taken by breaking its vault, or by a boarder holding {FIX} at it. Bring it to your Outpost: they have 5 minutes to take it back, or they're out. " + tut.RESPAWN_LINE},
	]

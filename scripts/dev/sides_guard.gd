extends "res://scripts/dev/shape_guard.gd"
## Pirates, traders and the teams told apart (Sides, specs/pirate-trader-plan.md):
## GREY, RED, pirates and traders in one picture, calm and in a fight. Every
## name has its side's sign, a trader has no corners and in a fight no name but
## the one you aim at, and the lock takes every foe before a trader.
##   --offline --galaxy --teams=4 --seed=5 --pirates=0 --no-bot-teams --no-loading --sides-guard[=DIR]

const FAR := 330.0

var _bad: Array[String] = []
var _at := {}   # ship -> [degrees right, degrees up, metres]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sides-guard="):
			_dir = a.trim_prefix("--sides-guard=")
	add_child(_view)
	_run.call_deferred()


func _physics_process(_d: float) -> void:
	for s: Node in _at.keys():
		if is_instance_valid(s) and s.alive:
			var dir := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(_at[s][1])).rotated(Vector3.UP, -deg_to_rad(_at[s][0]))
			s.global_position = _me.global_position + _me.global_basis * dir * float(_at[s][2])
			s.velocity = _me.velocity


func _no(why: String) -> void:
	_bad.append(why)


func _ship(team: int, design: String, at: Array) -> Node:
	var s: Node = arena.ships[arena.spawn_ship_at(team, design, DesignLib.get_design(design), _me.global_position + Vector3(0, 0, -FAR), 0.0, int(_me.system))]
	s.set_meta("tutorial_safe", true)
	_at[s] = at
	return s


func _run() -> void:
	await _wait(4.0)
	ctl = arena.controller
	_me = arena.ships.get(arena.crew[1].ship)
	hud = arena.match_rules._hud
	_me.set_meta("tutorial_safe", true)
	_me.global_basis = _me.global_basis.rotated(Vector3.UP, PI)   # away from the star
	ctl.reset_heading(_me) if ctl.has_method("reset_heading") else null
	await _wait(0.5)
	for s: Node in arena.ships.values():   # nobody else in the picture
		if s != _me and not s.design.get("base", false):
			s.alive = false
			s.visible = false
	var trader := _ship(Sides.TRADER, "Gleaner", [-24, 8, 260.0])
	var grey := _ship(3, "Gleaner", [-12, 8, 420.0])
	var red := _ship(1, "Mosquito", [10, 9, 430.0])
	var pirate := _ship(Sides.PIRATE, "Mosquito", [24, 9, 440.0])
	var trader2 := _ship(Sides.TRADER, "Gleaner", [22, -4, 300.0])
	_me.target_id = 0
	await _wait(1.5)
	# Side by side with GREY, everybody named: Tab in the middle of it.
	await _tab(true)
	await _wait(0.6)
	await _look("tab")
	_marks("with Tab", trader, true, false)   # the others stand behind the big window
	_marks("with Tab", grey, true, true)
	await _tab(false)
	# No foe about: traders have their names.
	var near := _at.duplicate()
	for s: Node in [grey, red, pirate]:
		s.visible = false
		_at[s] = [180, 0, 30000.0]
	for k in 30:
		await _wait(0.5)
		if not Clarity.fight_now:
			break
	await _wait(0.5)
	await _look("calm")
	for s: Node in [trader, trader2]:
		_marks("calm", s, true, false)
	_at = near
	for s: Node in [grey, red, pirate]:
		s.visible = true
	await _wait(1.5)
	if ctl._split.cards.is_empty() or Sides.is_trader(ctl._split.cards[0]):
		_no("the window shows a trader, not the nearest foe")
	var fight := func() -> void: Clarity.fight_now = true
	get_tree().process_frame.connect(fight)
	RenderingServer.frame_pre_draw.connect(fight)
	await _wait(0.5)
	await _look("fight")
	for s: Node in [trader, trader2]:
		_marks("fight", s, false, false)
	for s: Node in [grey, red, pirate]:
		_marks("fight", s, true, true)
	var home: Array = _at[trader2]
	_at[trader2] = [0, 3, 300.0]
	await _wait(0.6)
	await _look("aimed")
	_marks("under your aim", trader2, true, false)
	_at[trader2] = home
	get_tree().process_frame.disconnect(fight)
	RenderingServer.frame_pre_draw.disconnect(fight)
	# The lock: a trader is nearest of all and still comes last.
	var got := []
	for k in 5:
		ctl._pilot_next_target()
		got.append(int(arena.ships[_me.target_id].team))
	if got.slice(3) != [Sides.TRADER, Sides.TRADER] or Sides.TRADER in got.slice(0, 3):
		_no("the lock steps through the sides %s" % [got])
	if ctl.nearest_lockable() != grey.ship_id or arena._nearest_enemy(_me.team, _me.global_position, int(_me.system)) != grey.ship_id:
		_no("the nearest to lock is not the nearest foe")
	near = _at.duplicate()
	for s: Node in [grey, red, pirate]:   # the same foes at 700 m, the traders nearer
		_at[s] = [near[s][0], near[s][1], 700.0]
	_me.target_id = 0
	await _wait(1.5)
	if ctl._split.cards.is_empty() or Sides.is_trader(ctl._split.cards[0]):
		_no("foes at 700 m, and the window shows a trader")
	for s: Node in [grey, red, pirate]:
		_at[s] = near[s]
	await _wait(0.6)
	for s: Node in [trader, pirate]:
		_me.target_id = s.ship_id
		await _wait(1.2)
		await _look("window_%d" % s.team)
		if not TeamSign.drawn.any(func(d: Array) -> bool: return d[0] == s.team and ctl._split._rects[1].encloses(d[1])):
			_no("the window of %s has no sign" % Sides.titled(s))
	var said := [Sides.titled(trader), Sides.titled(pirate), Sides.named(red), ctl._side_name(trader, ctl.my()), ctl._side_name(pirate, ctl.my())]
	if said != ["TRADER " + trader.mark_title(), "PIRATE " + pirate.mark_title(), "RED " + red.mark_name(), "trader " + trader.mark_title(), "pirate " + pirate.mark_title()]:
		_no("the words are %s" % [said])
	if Sides.opens(pirate) != "Pirate " + pirate.mark_name() or Sides.opens(red) != "RED " + red.mark_name():
		_no("a line begins with %s, %s" % [Sides.opens(pirate), Sides.opens(red)])
	if Clarity.glow(Sides.TRADER) == Clarity.glow(Sides.PIRATE):
		_no("traders and pirates share a colour")
	print("SIDES GUARD ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)


func _look(name: String) -> void:
	await _view.still("" if _dir == "" else "%s/%s.png" % [_dir, name])


## Has this ship its sign beside a name, and corners round it?
func _marks(what: String, s: Node, sign_there: bool, corners: bool) -> void:
	var split: Control = ctl._split
	var p = split._project(0, s.global_position)
	if p == null:
		return _no("%s: %s is not in the picture" % [what, Sides.titled(s)])
	var near := func(r: Rect2) -> bool: return r.get_center().distance_to(p) < (240.0 if what == "under your aim" else 180.0)   # a name may step aside, with a line to its ship
	var sign: bool = TeamSign.drawn.any(func(d: Array) -> bool: return d[0] == s.team and near.call(d[1]))
	var c: int = split.corners_drawn.filter(func(r: Rect2) -> bool: return r.get_center().distance_to(p) < 45.0).size()
	if sign != sign_there:
		_no("%s: %s has %s sign" % [what, Sides.titled(s), "a" if sign else "no"])
	if (c >= 3) != corners:
		_no("%s: %s has %d corners" % [what, Sides.titled(s), c])

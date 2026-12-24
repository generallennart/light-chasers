extends "res://scripts/dev/lock_shots.gd"
## Every place that marks a team shows its shape (TeamSign), not its colour
## alone: Core news, both maps, names on Tab, an enemy's target window, people
## aboard. Needs a display (xvfb):
##   --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --shape-guard[=DIR]

const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080)]
const RAIDER := 88

var ctl: Node
var hud: Control   # the galaxy HUD
var _me: Node
var _foe: Node
var _size: Vector2i
var _aboard := false
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shape-guard="):
			_dir = a.trim_prefix("--shape-guard=")
	add_child(_view)
	_run.call_deferred()


func _physics_process(_d: float) -> void:
	if not is_instance_valid(_foe) or not is_instance_valid(_me):
		return
	_foe.global_position = _me.global_position - _me.global_basis.z * 260.0 + _me.global_basis.x * 60.0
	_foe.velocity = _me.velocity
	if _aboard and arena.crew.has(RAIDER):
		arena.avatar_pos[RAIDER] = [_me.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm")) + Vector3(1.2, 0, 0.6), 0.0]


func _snap(what: String) -> void:
	await _view.still("" if _dir == "" else "%s/%s_%d.png" % [_dir, what, _size.x])


## The teams whose shapes stand on the screen now, or what is wrong with them.
func _seen(where: String, want: Array) -> String:
	var got := {}
	var vis := get_viewport().get_visible_rect()
	for d: Array in TeamSign.drawn:
		got[d[0]] = true
		if not vis.encloses(d[1]):
			return "%s: the %s leaves the window (%s)" % [where, TeamSign.NAMES[d[0]], d[1]]
		for e: Array in TeamSign.drawn:
			if e != d and (e[1] as Rect2).grow(-1.0).intersects(d[1]):
				return "%s: the %s lies on the %s (%s)" % [where, TeamSign.NAMES[d[0]], TeamSign.NAMES[e[0]], d[1]]
	for t: int in want:
		if not got.has(t):
			return "%s: team %s has no shape (%s)" % [where, Clarity.TEAM_NAMES[t], TeamSign.drawn]
	return ""


func _run() -> void:
	await _wait(4.0)
	ctl = arena.controller
	_me = arena.ships.get(arena.crew[1].ship)
	hud = arena.match_rules._hud
	var mine := int(_me.team)
	_foe = arena.ships[arena.spawn_ship_at(1 - mine, "Ranger", DesignLib.get_design("Ranger"), _me.global_position + Vector3(0, 0, -260), 0.0, int(_me.system))]
	_foe.set_meta("tutorial_safe", true)
	_me.set_meta("tutorial_safe", true)
	Net.players[RAIDER] = "Raider"
	await _wait(1.0)
	var bad := "" if _me != null and hud != null else "no ship or no galaxy HUD"
	for size: Vector2i in SIZES:
		if bad != "":
			break
		_size = size
		get_window().size = size
		await _wait(0.5)
		bad = await _places(mine)
	print("SHAPE GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


func _places(mine: int) -> String:
	var foe := 1 - mine
	# Names on Tab; without Tab no name carries a shape.
	_me.target_id = 0
	await _wait(0.5)
	if TeamSign.drawn.any(func(d): return d[2] == ctl._markers) and Engine.get_process_frames() - TeamSign._drawn_frame <= 1:
		return "names carry shapes without Tab"
	await _tab(true)
	await _wait(0.4)
	await _snap("names_tab")
	var bad := _seen("names on Tab", [foe])
	await _tab(false)
	if bad != "":
		return bad
	# The target window of an enemy, Tab or not.
	_me.target_id = _foe.ship_id
	await _wait(1.5)
	await _snap("target_window")
	bad = _seen("target window", [foe])
	if bad != "":
		return bad
	# Core news: both Cores out.
	var had: Dictionary = arena.match_rules.cores.duplicate(true)
	for t: int in had:
		if t in [mine, foe]:
			arena.match_rules.cores[t].merge({"state": "dropped", "pos": _me.global_position + Vector3(900.0 - 1800.0 * t, 0, 500), "sys": int(_me.system), "holder": -1}, true)
	arena.match_rules.process_mode = Node.PROCESS_MODE_DISABLED
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	await _wait(0.4)
	await _snap("core_news")
	bad = _seen("Core news", [mine, foe])
	for m in [1, 2]:
		if bad == "":
			hud.map_mode = m
			await _wait(0.6)
			await _snap(["", "map_system", "map_galaxy"][m])
			bad = _seen(["", "system map", "galaxy map"][m], [mine, foe])
	hud.map_mode = 0
	arena.match_rules.cores = had
	arena.match_rules.process_mode = Node.PROCESS_MODE_INHERIT
	hud.process_mode = Node.PROCESS_MODE_INHERIT
	if bad != "":
		return bad
	# An enemy beside you aboard, on Tab.
	arena.crew[RAIDER] = {"team": foe, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_aboard = true
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(_me, ShipInterior.seat_tile(_me, "helm"))))
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	await _tab(true)
	await _wait(0.4)
	await _snap("person_tab")
	var a: Node3D = arena._avatars.get(RAIDER)
	var sp: Sprite3D = a.get_node_or_null("NameTag/TeamSign") if is_instance_valid(a) else null
	if sp == null or not sp.visible or sp.texture != TeamSign.picture(foe):
		bad = "an enemy aboard has no shape beside the name on Tab (%s)" % a
	await _tab(false)
	_aboard = false
	arena.crew.erase(RAIDER)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	return bad

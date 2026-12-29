extends Node
## What a pilot is told round field posts (vision, 24 Dec): an enemy post says
## what it takes before the first shot, looked at or locked; a silent one how to
## take it; your own has an arrow; and a hole in the cockpit starts the count
## of its air at once, at rest and in flight. Needs a display (xvfb):
##   --offline --galaxy --economy --seed=5 --pirates=0 --no-bot-teams --no-loading --post-guard[=DIR]

const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080)]

var arena: Node
var ctl: Node
var hud: Control
var dir := ""
var _size: Vector2i
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--post-guard="):
			dir = a.trim_prefix("--post-guard=")
	add_child(_view)
	_run.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _snap(what: String) -> void:
	await _view.still("" if dir == "" else "%s/%s_%d.png" % [dir, what, _size.x])


func _run() -> void:
	await _wait(5.0)
	ctl = arena.controller
	hud = arena.match_rules._hud
	var me: Node = arena.ships[arena.crew[1].ship]
	var g = arena.galaxy
	var posts: FieldPosts = arena.economy.posts
	var sys: int = g.ship_system(me)
	var at: Vector3 = g.jump_point(sys, int(g.system(sys).links[0])) + Vector3(5000, 1500, 0)
	var foe: Node = posts.raise(1 if me.team == 0 else 0, at, 0.0, sys, {})
	posts.finish(foe)
	for what in ["guns", "shield"]:
		if posts.buy(foe, what):
			posts.finish(foe)
	var mine: Node = posts.raise(me.team, at + Vector3(4000, 0, 0), 0.0, sys, {})
	posts.finish(mine)
	foe.set_meta("tutorial_safe", true)
	me.set_meta("tutorial_safe", true)
	var bad := ""
	for size: Vector2i in SIZES:
		_size = size
		get_window().size = size
		for part: Callable in [_window.bind(me, foe), _way.bind(me, mine), _air.bind(me)]:
			if bad == "":
				bad = await part.call()
	if bad == "":
		bad = await _names(me)
	if bad == "":
		bad = await _hit(mine)
	if bad == "":
		bad = await _silent(me, foe)
	print("POST GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


func _place(me: Node, at: Vector3, to: Vector3) -> void:
	arena.galaxy.place(me, arena.galaxy.ship_system(me), at)
	me.velocity = Vector3.ZERO
	me.look_at(to)


func _window(me: Node, foe: Node) -> String:
	var split: Control = ctl._split
	for locked: bool in [false, true]:
		_place(me, foe.global_position + Vector3(0, 60, 420), foe.global_position)
		ctl._lock_on = locked
		me.target_id = foe.ship_id if locked else 0
		split._win_ship = foe
		await _wait(0.4)
		_place(me, foe.global_position + Vector3(0, 60, 420), foe.global_position)
		await _wait(1.2)
		await _snap("window_%s" % ("locked" if locked else "looked_at"))
		if split.cards.is_empty() or split.cards[0] != foe:
			return "no target window for the post (%s)" % ("locked" if locked else "looked at")
		if split.base_said != "A match for a frigate or three corvettes":
			return "the post's window says '%s'" % split.base_said
		if not split._rects[1].grow(-4.0).encloses(split.base_rect):
			return "its line %s runs out of the window %s" % [split.base_rect, split._rects[1]]
		if split.facing_said != Gunnery.facing_words(foe, me) or not split._rects[1].grow(-4.0).encloses(split.facing_rect):
			return "the guns that face us: '%s' at %s, the window is %s" % [split.facing_said, split.facing_rect, split._rects[1]]
		if split.facing_rect.intersects(split.base_rect):
			return "the two lines of the window lie on each other: %s and %s" % [split.facing_rect, split.base_rect]
	return ""


func _way(me: Node, mine: Node) -> String:
	me.target_id = 0
	ctl._lock_on = false
	for k in 3:   # ahead, behind you, behind you with Tab: only then an arrow (G: no waypoints but for a Core)
		var side := 1.0 if k == 0 else -1.0
		_place(me, mine.global_position + Vector3(0, 0, 1800), mine.global_position + Vector3(0, 0, 1800) - Vector3(0, 0, side * 1800))
		ctl._set_heading_from(me)
		await _wait(1.2)   # the camera comes round
		if k == 2:
			_tab(true)
			await _wait(0.6)
		await _snap("way_%s" % ["ahead", "behind", "behind_tab"][k])
		var shown: int = hud.posts_shown
		if k == 2:
			_tab(false)
			await _wait(0.2)
		if shown != [1, 0, 1][k]:
			return "%d marks of your own post, %s" % [shown, ["ahead", "behind you", "behind you with Tab"][k]]
	return ""


## A small ship has a POWER CORE: every line calls it what the bar calls it (QA,
## 24 Dec: "take a BATTERY from the REACTOR").
func _names(me: Node) -> String:
	var r: int = range(me.types.size()).filter(func(i): return Defs.family(me.types[i]) == "reactor")[0]
	if not str(me.types[r]).begins_with("core"):
		return "the test ship %s has no power core" % me.display_name()
	me.target_id = 0
	me.reactor_store = 1.0
	for i in me.store.size():
		me.store[i] = 0.0
	var at = ShipInterior.reach_spot(me, r, ShipInterior.tile_center(me.cells[r]))
	if at == null:
		return "nowhere to stand at the power core"
	arena._put_on_foot(1, me.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	var rows := []
	for k in 30:
		await _wait(0.1)
		rows = ctl.walk_info.get("acts", []).map(func(a): return str(a[1]))
		if rows.any(func(x): return "BATTERY from" in x):
			break
	await _snap("power_core")
	arena._put_in_seat(1, me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	if not rows.any(func(x): return "take a BATTERY from the POWER CORE" in x) or rows.any(func(x): return "REACTOR" in x):
		return "at the power core the rows read %s" % [rows]
	var why := preload("res://scripts/clarity/walk_hud.gd").air_act("NO AIR IS COMING: the ship has no power", false, false, true, ctl.walk_hud._source())
	return "" if "power core" in str(why[1]) else "no power, and the way out reads %s" % [why]


## Under attack its amber mark calls, so the quiet arrow goes.
func _hit(mine: Node) -> String:
	ShipSystems.mark_foe_hit(mine, 1 - int(mine.team))
	for k in 40:
		await _wait(0.1)
		if mine.get_meta("post_hit", false):
			await _wait(0.1)
			if not hud.posts_said.any(func(t): return t.begins_with("YOUR ") and t.ends_with("UNDER ATTACK")):
				return "your post under attack is told as %s" % [hud.posts_said]
			return "" if hud.posts_shown == 0 else "a post under attack has two arrows"
	return "the hit on your post was not told"


func _air(me: Node) -> String:
	var walk: Control = ctl.walk_hud
	var seat: Vector3i = ShipInterior.seat_tile(me, "helm")
	for speed: float in [0.0, 120.0]:
		me.breaches = {}
		for t in me.air:
			me.air[t] = 100.0
		await _wait(0.6)
		if not walk.air_drawn.is_empty():
			return "with no hole the plate reads %s" % [walk.air_drawn]
		me.velocity = -me.global_basis.z * speed
		me.breaches = {seat: 0.0}
		var t0 := Defs.game_time()
		await _wait(0.25)
		var first: Array = walk.air_drawn.duplicate()
		await _snap("holed_%d" % int(speed))
		if first.is_empty() or not str(first[0]).begins_with("NO AIR HERE IN "):
			return "%.1f s after the hole the plate reads %s" % [Defs.game_time() - t0, first]
		if first[1][1] != "stand up and seal the hull breach":
			return "the plate offers %s" % [first[1]]
		var said := Defs.game_time() + float(str(first[0]).get_slice(" IN ", 1).get_slice(" ", 0))
		while not Hazards.breath(me, seat).hurts:
			me.breaches = {seat: 0.0}   # nobody mends it here
			if Defs.game_time() - t0 > 25.0:
				return "the air never ran out"
			if walk.air_drawn.is_empty():
				return "the plate went away before the air did"
			await get_tree().process_frame
		if absf(said - Defs.game_time()) > 1.6:
			return "the count was %.1f s off" % (said - Defs.game_time())
		await _wait(0.3)
		if walk.air_drawn.is_empty() or not str(walk.air_drawn[0]).begins_with("THIS ROOM: "):
			return "out of air the plate reads %s" % [walk.air_drawn]
	me.breaches = {}
	for t in me.air:
		me.air[t] = 100.0
	arena.crew[1].hp = Defs.CREW_HP
	await _wait(0.6)
	return ""


func _silent(me: Node, foe: Node) -> String:
	_size = SIZES[0]
	get_window().size = _size
	foe.remove_meta("tutorial_safe")
	foe.set_module_hp(foe.types.find("reactor"), 0.0)
	foe._check_destroyed(arena)
	await _wait(1.0)
	foe.set_meta("apart_dmg", 0.38 * FieldPost.SHOT_APART)
	_place(me, foe.global_position + Vector3(0, 60, 420), foe.global_position)
	ctl._lock_on = true
	me.target_id = foe.ship_id
	var split: Control = ctl._split
	for i in me.types.size():
		if Defs.MODULES[me.types[i]].has("weapon"):
			me.set_module_hp(i, 0.0)
	await _wait(1.5)
	await _snap("silent")
	if ctl.ship_bar._keys.is_empty() or ctl.ship_bar._keys[0][1] != ("stand up" if ShipSystems.in_fight(me, arena) else "stand up and fix") or ctl.ship_bar._foot.contains("stand up"):
		return "with broken guns the ship bar's F reads %s, its foot '%s'" % [ctl.ship_bar._keys, ctl.ship_bar._foot]
	if split.own_labels.is_empty() or split.own_labels.values().any(func(r): return r.intersects(Clarity.own_ship_rect)):
		return "your own broken guns' names %s lie on your ship %s" % [split.own_labels, Clarity.own_ship_rect]
	if split.base_said != "" or not split.station_said.begins_with("REBUILD ITS REACTOR to take it"):
		return "a silent post's window says '%s' and '%s'" % [split.base_said, split.station_said]
	if not split._rects[1].grow(-4.0).encloses(split.base_rect):
		return "the silent post's line %s runs out of the window %s" % [split.base_rect, split._rects[1]]
	return ""


func _tab(down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_TAB
	e.keycode = KEY_TAB
	e.pressed = down
	Input.parse_input_event(e)

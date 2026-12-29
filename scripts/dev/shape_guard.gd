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
var _foe_at := Vector3(60, 0, 260)   # right, up, ahead of me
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
	_foe.global_position = _me.global_transform * Vector3(_foe_at.x, _foe_at.y, -_foe_at.z)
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
	# Your own team is never told by its colour.
	var said := ""
	for w: Array in [["BLUE CORE broke. BLUE is out.", "YOUR CORE broke. Your team is out."], ["RED took the BLUE CORE. It shows on every map.", "RED took YOUR CORE. It shows on every map."],
			["BLUE CORE is in the RED vault: 90 s to retake it", "YOUR CORE is in the RED vault: 90 s to retake it"], ["The BLUE CORE left BLUE Outpost aboard RED Dart", "YOUR CORE left Your Outpost aboard RED Dart"],
			["BLUE IS OUT", "YOUR TEAM IS OUT"], ["A BLUE boarder has the RED CORE inside RED Outpost!", "Your boarder has the RED CORE inside RED Outpost!"]]:
		if arena.match_rules.own_words(w[0], 0) != w[1]:
			said = "a BLUE player reads '%s'" % arena.match_rules.own_words(w[0], 0)
	_foe = arena.ships[arena.spawn_ship_at(1 - mine, "Ranger", DesignLib.get_design("Ranger"), _me.global_position + Vector3(0, 0, -260), 0.0, int(_me.system))]
	_foe.set_meta("tutorial_safe", true)
	_me.set_meta("tutorial_safe", true)
	Net.players[RAIDER] = "Raider"
	for i in _foe.types.size():   # no medbay: its crew comes back in a clone cockpit
		if Defs.family(_foe.types[i]) in Respawn.STATIONS:
			_foe.types[i] = "hull"
	await _wait(1.0)
	var bad := said if _me != null and hud != null else "no ship or no galaxy HUD"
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
	if bad == "" and ctl._split.station_said != "CLONE COCKPIT · crew respawn here":
		bad = "the target window says '%s' of a clone cockpit, without Tab" % ctl._split.station_said
	if bad != "":
		return bad
	# INCOMING never lies on a close target's name (QA r32).
	ctl._shot_incoming = true
	for at: Vector2 in [Vector2(0, 14), Vector2(-14, 14), Vector2(-25, 20), Vector2(12, 24)]:
		_foe_at = Vector3(at.x, at.y, 90.0)
		await _wait(0.6)
		if Engine.get_process_frames() - Clarity.target_frame <= 2 and Clarity.target_label_rect.intersects(Clarity.incoming_now):
			await _snap("incoming_target")
			bad = "INCOMING %s lies on the target's name %s" % [Clarity.incoming_now, Clarity.target_label_rect]
		if Engine.get_process_frames() - Clarity.target_frame <= 2 and Clarity.card_windows.any(func(c): return c.intersects(Clarity.target_label_rect)):
			bad = "the target's name %s runs onto its window %s" % [Clarity.target_label_rect, Clarity.card_windows]
	await _snap("incoming_target")
	# With Tab the clock, heading and Core lines stand beside the globe: neither
	# INCOMING nor the target's name lies on them (QA, 24 Dec).
	await _tab(true)
	for at: Vector3 in [Vector3(-14, 14, 90), Vector3(-25, 20, 90), Vector3(-12, 9, 45), Vector3(-9, 12, 30), Vector3(0, 9, 90), Vector3(8, 4, 120)]:
		_foe_at = at
		ctl._split.name_searches = at.x >= 0.0   # as when other words hold every usual place (GitHub, 24 Dec)
		await _wait(0.6)
		var on: Array = [Clarity.tab_info_rect, Clarity.core_line_rect if Engine.get_process_frames() - Clarity.core_line_frame <= 2 else Rect2()]
		if bad == "" and absf(Clarity.incoming_now.position.y - (ctl.INCOMING_Y - 2.0)) > 60.0:
			bad = "Tab moves INCOMING to %s" % Clarity.incoming_now
		if bad == "" and on.any(func(r): return r.has_area() and r.intersects(Clarity.incoming_now)):
			bad = "on Tab INCOMING %s lies on the lines %s" % [Clarity.incoming_now, on]
		if bad == "" and Engine.get_process_frames() - Clarity.target_frame <= 2 and on.any(func(r): return r.has_area() and r.intersects(Clarity.target_label_rect)):
			bad = "on Tab the target's name %s lies on the lines %s" % [Clarity.target_label_rect, on]
		if bad != "":
			break
		var split: Control = ctl._split
		if bad == "" and Engine.get_process_frames() - Clarity.target_frame <= 2 and split.corners_drawn.any(func(r): return r.grow(split.corner_reach).intersects(Clarity.target_label_rect)):
			bad = "the target's name %s lies on its thick corners %s" % [Clarity.target_label_rect, split.corners_drawn]
		if bad == "" and split.corners_drawn.any(func(r): return r.intersects(Clarity.incoming_now)):
			bad = "a corner of the target's bracket sticks out of INCOMING %s: %s" % [Clarity.incoming_now, split.corners_drawn]
	ctl._split.name_searches = false
	await _snap("incoming_tab")
	await _tab(false)
	ctl._shot_incoming = false
	var Bar := preload("res://scripts/clarity/ship_bar.gd")
	var gun: int = range(_me.types.size()).filter(func(i): return _me.seat_of[i] == "helm" and Defs.MODULES[_me.types[i]].has("weapon")).front()
	if bad == "" and (Bar.free_words(_me, [[gun, 0.26]]) != "FREE SHOT: 26 % saved up by the pilot's skill" or Bar.free_words(_me, [[gun, 0.26], [gun, 0.13]]) != "FREE SHOTS saved up by the pilot's skill: 26 %, 13 %"):
		bad = "saved shots read '%s'" % Bar.free_words(_me, [[gun, 0.26], [gun, 0.13]])
	# The same line as a player meets it: Tab, the cursor on the guns' row.
	var sb: Control = ctl.ship_bar
	_me.set_meta("dev_station", 2)
	_me.shots_saved = {gun: 0.26}
	await _tab(true)
	await _wait(0.4)
	sb._fake = "sys:%d" % range(sb._sys.size()).filter(func(k): return sb._sys[k].supply.any(func(p): return p.size() > 3 and p[4] == gun)).front()
	await _wait(0.5)
	var hops := 0
	for k in 30:
		var had := Clarity.target_label_rect.has_area()
		await get_tree().process_frame
		hops += int(had != Clarity.target_label_rect.has_area())
	if bad == "" and hops > 1:
		bad = "beside a plate the target's name blinks (%d times in 30 frames)" % hops
	if bad == "" and Engine.get_process_frames() - Clarity.target_frame <= 2 and Clarity.target_label_rect.has_area() and (Clarity.target_label_rect.intersects(Clarity.tab_info_rect) or Clarity.target_label_rect.intersects(sb._tip_rect)):
		bad = "beside a plate the target's name %s lies on other words" % Clarity.target_label_rect
	await _snap("free_shot")
	sb._fake = ""
	await _tab(false)
	_me.remove_meta("dev_station")
	_me.shots_saved = {}
	_foe_at = Vector3(60, 0, 260)
	if bad == "":
		bad = await _own_ship_free()
	if bad != "":
		return bad
	# Core news: both Cores out.
	var had: Dictionary = arena.match_rules.cores.duplicate(true)
	for t: int in had:
		if t in [mine, foe]:
			arena.match_rules.cores[t].merge({"state": "dropped", "pos": _me.global_position + Vector3(900.0 - 1800.0 * t, 0, 500), "sys": int(_me.system), "holder": -1}, true)
	# A pirate nest beside them, to see that its skull is none of the shapes.
	var here: Dictionary = arena.galaxy.system(int(_me.system))
	if here.get("nests", []).is_empty():
		here["nests"] = [Vector3(60000, 0, 60000)]
	arena.match_rules.process_mode = Node.PROCESS_MODE_DISABLED
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	await _wait(0.4)
	await _snap("core_news")
	bad = _seen("Core news", [mine, foe])
	ctl._show_notice("RED SHIPS REVEALED for 10 s")
	await _wait(0.4)
	await _snap("core_notice")
	for b: Rect2 in Clarity.card_windows + [Clarity.core_line_rect]:
		if b.intersects(Clarity.notice_now()):
			bad = "a notice %s lies on %s" % [Clarity.notice_now(), b]
	var wide: float = arena.galaxy.Gen.radius_of(here) * 0.2   # in a big system 1800 m are no width on its map
	for t in [mine, foe]:
		arena.match_rules.cores[t].pos = _me.global_position + Vector3(wide - 2.0 * wide * t, 0, 500)
	for m in [1, 2]:
		if bad == "":
			hud.map_mode = m
			await _wait(0.6)
			await _snap(["", "map_system", "map_galaxy"][m])
			bad = _seen(["", "system map", "galaxy map"][m], [mine, foe])
			if bad == "" and (ctl._split._win_a > 0.0 or not ctl._split.cards.is_empty()):
				bad = "the target window stands under the open map"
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


## Locked on, in a fight: the way out stands as a key row, and no world label
## lies on your ship (QA r34). What can kill you keeps its name all the same.
func _own_ship_free() -> String:
	var g: Node = arena.galaxy
	var made := []
	for text: String in ["GUARD BELT · cruise crawls, openings are faster", "GUARD SUN · kills on touch"]:
		var l := Label3D.new()
		l.text = text
		l.font_size = 40
		l.pixel_size = 0.0006
		l.fixed_size = true
		g._roots[g.view_system].add_child(l)
		l.global_position = _me.global_position
		made.append(l)
	g._label_cache.erase(g.view_system)
	_me.last_hit = Defs.game_time()
	ctl._lock_on = true
	await _wait(1.0)
	_me.last_hit = Defs.game_time()
	await _wait(0.4)
	await _snap("way_out")
	var own := Clarity.own_ship_now()
	var seen := {}
	var bad := ""
	if own.size.x <= 0.0:
		bad = "no place of your own ship while locked on"
	for f: Array in g._flat_labels:
		var w := ThemeDB.fallback_font.get_string_size(f[0], HORIZONTAL_ALIGNMENT_LEFT, -1, f[3])
		seen[f[0]] = Rect2(f[1] - w * 0.5, w)
		if own.intersects(seen[f[0]]) and not "kill" in str(f[0]):
			bad = "'%s' at %s lies on your ship %s" % [f[0], seen[f[0]], own]
	if bad == "" and not seen.has(made[1].text):
		bad = "a thing that kills lost its name at your ship: %s" % [seen.keys()]
	if bad == "" and ctl.pilot_locked() and Engine.get_process_frames() - ctl.PilotHud.way_out_frame > 2:
		bad = "locked on and hit: no emergency jump row"
	if bad == "" and not ctl.pilot_locked():
		bad = "the pilot is not locked on: nothing tested"
	for l in made:
		l.queue_free()
	g._label_cache.erase(g.view_system)
	return bad

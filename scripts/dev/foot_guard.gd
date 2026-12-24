extends "res://scripts/dev/lock_shots.gd"
## On foot: three arrows at most, in the order of what kills soonest; HEALTH
## thins to a line under a job's bar and is big again when hit or low; a watch
## drone says it has seen you, then that it hunts you, never on your own
## figure (vision, 24 Dec). Needs a display (xvfb):
##   --offline --bots=0 --scenario=1 --no-loading --my-ship=Ranger --enemy-ship=Vanguard --foot-guard[=DIR]

const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080)]
const RAIDER := 88

var ctl: Node
var over: Control
var _me: Node
var _foe: Node
var _size: Vector2i
var _raider = null   # where a boarder stands, null = none
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--foot-guard="):
			_dir = a.trim_prefix("--foot-guard=")
	add_child(_view)
	_run.call_deferred()


func _physics_process(_d: float) -> void:
	if not is_instance_valid(_me):
		return
	_me.oxygen = 100.0
	if _raider != null and arena.crew.has(RAIDER):
		arena.avatar_pos[RAIDER] = [_me.ship_id, _raider, 0.0]


func _snap(what: String) -> void:
	await _view.still("" if _dir == "" or _size.x != 1280 else "%s/%s_%d.png" % [_dir, what, _size.x])


func _run() -> void:
	await _wait(2.5)
	ctl = arena.controller
	over = ctl._crew_overlay
	_me = arena.ships[arena.crew[1].ship]
	Net.players[RAIDER] = "Raider"
	for id in arena.ships:
		arena.ships[id].set_meta("tutorial_safe", true)
		if arena.ships[id] != _me:
			_foe = arena.ships[id]
	var bad := ""
	# --foot-size=1280: one size only, to run the two side by side.
	var only := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--foot-size="):
			only = int(a.trim_prefix("--foot-size="))
	for size: Vector2i in SIZES:
		if only != 0 and size.x != only:
			continue
		_size = size
		get_window().size = size
		await _wait(0.3)
		for part: Callable in [_plate_at_once, _arrows, _ahead, _below, _health_line, _hunted]:
			if bad == "":
				bad = await part.call()
	print("FOOT GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


## A spot far from the cockpit and everything on `off`.
func _far_spot() -> Vector3i:
	var helm := ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm"))
	var best := Vector3i.ZERO
	var far := -1.0
	for t: Vector3i in ShipInterior.tiles(_me):
		var c := ShipInterior.tile_center(t)
		if ShipInterior.walkable(_me, t) and ShipInterior.can_stand(_me, c) and c.distance_to(helm) > far:
			far = c.distance_to(helm)
			best = t
	return best


func _arrows() -> String:
	var me_t := _far_spot()
	var here := ShipInterior.tile_center(me_t)
	arena._put_on_foot(1, _me.ship_id, here)
	arena._sync_crew.rpc(arena.crew)
	var ts: Array = ShipInterior.tiles(_me).keys().filter(func(t): return ShipInterior.walkable(_me, t) and ShipInterior.tile_center(t).distance_to(here) > 3.5)
	ts.sort_custom(func(a, b): return ShipInterior.tile_center(a).distance_to(here) < ShipInterior.tile_center(b).distance_to(here))
	var room := func(t: Vector3i) -> int: return ShipInterior.tiles(_me)[t][0]
	var helm_room: int = room.call(ShipInterior.seat_tile(_me, "helm"))
	var fire: Vector3i = ts[-1]
	for t: Vector3i in ts:
		if room.call(t) != helm_room:
			fire = t
	var hole: Vector3i = ts.filter(func(t): return not room.call(t) in [room.call(fire), helm_room])[-1]
	var broken: Array = range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) in ["guns", "thruster", "shield", "cargo"] and _me.hp[i] > 0.0 and not i in [room.call(fire), room.call(hole)])
	broken = broken.slice(0, 3)
	var was := broken.map(func(i): return _me.hp[i])
	for i in broken:
		_me.hp[i] = 0.0
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	var bad := ""
	# [holes, fires, a boarder, what the arrows must stand for]
	for c: Array in [[{hole: 0.0}, {}, false, ["HULL BREACH", "COCKPIT", "BROKEN"]], [{hole: 0.0}, {fire: 0.4}, false, ["FIRE", "HULL BREACH", "COCKPIT"]], [{hole: 0.0}, {}, true, ["BOARDER", "HULL BREACH", "COCKPIT"]]]:
		_me.breaches = c[0]
		_me.fires = c[1]
		if c[2]:
			_raider = ShipInterior.tile_center(fire)
			arena.crew[RAIDER] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			await _wait(0.3)
			# Nobody sees them: their place is not told.
			if PeopleSeen.level(arena, _me, _me.team, RAIDER) != PeopleSeen.SPOT and "BOARDER" in over.troubles_said:
				bad = "an arrow to a boarder nobody sees"
			# A mate of yours beside them does.
			arena.crew[89] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[89] = [_me.ship_id, _raider, 0.0]
			Net.players[89] = "Mate"
		await _wait(0.4)
		_me.fires = c[1]
		_me.breaches = c[0]
		await _wait(0.1)
		await _snap("arrows_%s" % str(c[3][0]).to_lower().replace(" ", "_"))
		if over.troubles_said != c[3]:
			bad = "arrows to %s, wanted %s" % [over.troubles_said, c[3]]
		elif over.arrows_drawn > 3 or over.arrows_drawn < 1:
			bad = "%d arrows on the screen for %s" % [over.arrows_drawn, c[3]]
		if bad != "":
			break
	arena.crew.erase(RAIDER)
	arena.crew.erase(89)
	arena.avatar_pos.erase(RAIDER)
	arena.avatar_pos.erase(89)
	_raider = null
	_me.fires = {}
	_me.breaches = {}
	for k in broken.size():
		_me.hp[broken[k]] = was[k]
	return bad


## A hole a few steps ahead lies behind your own figure on the screen: its
## arrow must not stand on your head (played round, 24 Dec).
func _ahead() -> String:
	var spots: Array = ShipInterior.tiles(_me).keys().filter(func(t): return ShipInterior.walkable(_me, t) and ShipInterior.can_stand(_me, ShipInterior.tile_center(t)))
	var tried := 0
	var bad := ""
	for a: Vector3i in spots:
		for b: Vector3i in spots:
			var p := ShipInterior.tile_center(a)
			var way := ShipInterior.tile_center(b) - p
			if bad != "" or tried >= 6 or a.y != b.y or way.length() < 2.5 or way.length() > 6.5 or not ShipInterior.line_of_sight(_me, p, p + way):
				continue
			tried += 1
			ctl._walk_yaw = atan2(-way.x, -way.z)
			arena._put_on_foot(1, _me.ship_id, p)
			_me.breaches = {b: 0.0}
			await _wait(0.6)
			_me.breaches = {b: 0.0}
			await _wait(0.05)
			await _snap("ahead_%d" % tried)
			var h: Rect2 = over._own_figure(_me, ctl._range.main_cam())
			h = Rect2(h.get_center().x - 30.0, h.position.y + 34.0, 60.0, 90.0)
			for q: Rect2 in over._edge_used:
				if over._scene_arrows.any(func(o): return o.intersects(q)):
					bad = "an edge arrow %s lies on another arrow or its words %s" % [q, over._scene_arrows]
			for q: Array in Clarity._pointers:
				if (q[1] as Rect2).intersects(h):
					bad = "the arrow %s to a hole %.1f m ahead lies on your figure %s" % [q[1], way.length(), h]
	_me.breaches = {}
	ctl._walk_yaw = 0.0
	return bad if bad != "" or tried > 0 else "no two spots to test with"


## A notice has its dark plate, cut to its words, from its first frame (it
## stood bare over lit walls, vision 24 Dec).
func _plate_at_once() -> String:
	for words: String in ["WATCH DRONE has seen you", "A WATCH DRONE SHOOTS AT YOU: [CLICK] the marked one, 6 hits"]:
		ctl._notice.text = ""
		await _wait(0.2)
		ctl._show_notice(words)
		var box := ctl._notice.get_theme_stylebox("normal") as StyleBoxFlat
		var w: float = ctl._notice.get_theme_font("font").get_string_size(ctl._notice.text, HORIZONTAL_ALIGNMENT_LEFT, -1, ctl._notice.get_theme_font_size("font_size")).x
		if box == null or box.bg_color.a < 0.7:
			return "'%s' has no dark plate at once" % words
		if absf(ctl._notice.size.x - w) > 40.0:
			return "the plate of '%s' is %.0f px wide for %.0f px of words" % [words, ctl._notice.size.x, w]
	return ""


## The nearest bot is on the deck below or above: at the ladder and round it
## the arrow and its word keep off your own figure too (vision, 24 Dec).
func _below() -> String:
	Net.settings["bots"] = 1
	var bad := await _ladders()
	Net.settings["bots"] = 0
	_foe.drones_down = PackedStringArray()
	return bad


func _ladders() -> String:
	_foe.drones_down = PackedStringArray()
	var decks := {}
	for q: String in arena.drone_seats(_foe):
		decks[ShipInterior.tile_of(BotFix.spot(_foe, q)).y] = true
	var tried := {}
	for deck: int in range(ShipInterior.deck_range(_foe).x, ShipInterior.deck_range(_foe).y + 1):
		var goal := deck + 1 if decks.has(deck + 1) else deck - 1
		if not decks.has(goal):
			continue
		_foe.drones_down = PackedStringArray(arena.drone_seats(_foe).filter(func(q): return ShipInterior.tile_of(BotFix.spot(_foe, q)).y != goal))
		var up: bool = goal > deck
		var foot: Array = ShipInterior.tiles(_foe).keys().filter(func(t): return t.y == deck and ShipInterior.has_ladder(_foe, t, 1 if up else -1))
		if foot.is_empty():
			continue
		var from := ShipInterior.tile_center(foot[0])
		for off: float in [0.0, 1.2, 2.4]:
			for k in (1 if off == 0.0 else 8):
				var at := from + Vector3(off, 0, 0).rotated(Vector3.UP, k * PI / 4.0)
				if not ShipInterior.can_stand(_foe, at) or not ShipInterior.line_of_sight(_foe, from, at):
					continue
				ctl._walk_yaw = 0.0
				arena._put_on_foot(1, _foe.ship_id, at)
				await _wait(0.5 if tried.is_empty() else 0.25)
				if over.drone_said == "":
					continue   # one is in sight through the ladder's hole
				tried[up] = int(tried.get(up, 0)) + 1
				await _snap("below_%s_%d_%d" % ["up" if up else "down", int(off * 10), k])
				if not over.drone_said.ends_with("up" if up else "down"):
					return "a bot %s: the arrow says '%s'" % ["above" if up else "below", over.drone_said]
				# It stands at the ladder, not somewhere beyond it.
				var rung := RoomSeal.ladder_at(_foe, foot[0], foot[0] + Vector3i(0, 1 if up else -1, 0))
				var rp: Vector2 = ctl._range.main_cam().unproject_position(_foe.interior.global_transform * (rung + Vector3(0, 0.9 - ShipInterior.BODY_Y, 0)))
				if off < 1.5 and not Clarity._pointers.is_empty() and Clarity._pointers.all(func(q): return rp.distance_to(rp.clamp(q[1].position, q[1].end)) > 80.0):
					return "%.1f m from the ladder %s the arrow %s is not at it (%s)" % [off, "up" if up else "down", Clarity._pointers[0][1], rp]
				if over.arrows_drawn != 1:
					return "a bot %s, %.1f m from the ladder: %d arrows" % ["above" if up else "below", off, over.arrows_drawn]
				var you: Rect2 = over._own_figure(_foe, ctl._range.main_cam())
				for q: Array in Clarity._pointers:
					if (q[1] as Rect2).intersects(you.grow(-6.0)):
						return "%.1f m from the ladder %s the arrow %s lies on your figure %s" % [off, "up" if up else "down", q[1], you]
	return "" if tried.size() == 2 else "no ladder both ways to test with: %s" % tried


func _health_line() -> String:
	var gun: int = -1
	var at := Vector3.ZERO
	for i in _me.types.size():
		if gun >= 0 or not Defs.family(_me.types[i]) in ["guns", "reactor", "shield", "cargo"]:
			continue
		for t: Vector3i in ShipInterior.tiles(_me):
			var c := ShipInterior.tile_center(t)
			if ShipInterior.walkable(_me, t) and ShipInterior.in_reach(_me, c, i) and ShipInterior.can_stand(_me, c):
				gun = i
				at = c
				break
	if gun < 0:
		return "nothing to mend in the test ship"
	var full: float = _me.hp[gun]
	arena._put_on_foot(1, _me.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	var seen := []
	# [health, seconds after it changed, thin?]
	arena.crew[1].hp = Defs.CREW_HP * 0.8
	_me.hp[gun] = 0.0
	ctl.bot_keys[Keybinds.key("fix")] = true
	await _wait(2.6)
	for c: Array in [[0.8, 0.0, true, "work"], [0.7, 0.3, false, "work_hit"], [0.7, 2.2, true, "work_after"], [0.3, 2.6, false, "work_low"]]:
		arena.crew[1].hp = Defs.CREW_HP * c[0]
		_me.hp[gun] = minf(_me.hp[gun], full * 0.3)   # work without an end
		await _wait(c[1])
		await _snap(c[3])
		seen.append([over.action.get("label", ""), over.health_thin.size.x > 0.0])
		if over.action.is_empty():
			seen.append("no job at hand")
		elif (over.health_thin.size.x > 0.0) != c[2]:
			seen.append("wrong at %s" % [c])
		elif over.job_moved > 1.0:
			seen.append("the job's words step %.0f px off their bar" % over.job_moved)
		else:
			continue
		break
	ctl.bot_keys.erase(Keybinds.key("fix"))
	_me.hp[gun] = full
	arena.crew[1].hp = Defs.CREW_HP
	await _wait(0.3)
	return "" if seen.size() == 4 else "HEALTH beside a job's bar: %s" % [seen]


static func _reaches(box: Rect2, p: Vector2, r: float) -> bool:
	return p.distance_to(p.clamp(box.position, box.end)) < r


func _hunted() -> String:
	var rooms := range(_foe.types.size()).filter(func(i): return Defs.family(_foe.types[i]) in ["cargo", "o2", "scanner", "medbay"] and _foe.hp[i] > 0.0)
	var b: int = rooms[0]
	var was: String = _foe.types[b]
	_foe.types[b] = "drones_watch"
	# The widest floor: room for it on every side of you.
	var here := Vector3.ZERO
	var best := -1
	for t: Vector3i in ShipInterior.tiles(_foe):
		var c := ShipInterior.tile_center(t)
		if not ShipInterior.walkable(_foe, t) or not ShipInterior.can_stand(_foe, c):
			continue
		var n := range(8).filter(func(k): return ShipInterior.line_of_sight(_foe, c, c + Vector3(1.6, 0, 0).rotated(Vector3.UP, k * PI / 4.0)) and ShipInterior.can_stand(_foe, c + Vector3(1.6, 0, 0).rotated(Vector3.UP, k * PI / 4.0))).size()
		if n > best:
			best = n
			here = c
	for k in 3:   # hands enough for the bay's power
		arena.crew[9610 + k] = {"team": _foe.team, "ship": _foe.ship_id, "seat": ["helm", "control", "gun1"][k], "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		Net.players[9610 + k] = ["Cleo", "Dan", "Eva"][k]
	arena._put_on_foot(1, _foe.ship_id, here)
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.6)
	if not BayDrones.running(_foe, b):
		return "the watch bay has no power: %s" % BayDrones._off(_foe, b)
	arena.set_physics_process(false)   # it stands where the test puts it
	var bad := ""
	var told := 0
	for k in 12:   # all round you, then nearly in your place
		var at := here + Vector3(1.6 if k < 8 else 0.5, 0, 0).rotated(Vector3.UP, k * PI / 4.0)
		if not ShipInterior.can_stand(_foe, at) or not ShipInterior.line_of_sight(_foe, here, at):
			continue
		for after: bool in [false, true]:
			_foe.house_drones = {b: {"kind": "watch", "hp": 90.0, "at": at, "yaw": 0.0, "job": "aim" if after else "", "foe": 1 if after else 0, "aim": 0.6}}
			over.plate_drawn = Rect2()
			over.plate_said = ""
			over.plate_missed = false
			ctl._notice.modulate.a = 0.0
			for f in 14:
				BayDrones.look(_foe)
				await get_tree().process_frame
			var note: String = ctl.notice_now()
			await _snap("hunt_%d_%s" % [k, "after_you" if after else "calm"])
			if after != (note == "WATCH DRONE has seen you"):
				bad = "it %s you, and the notice reads '%s'" % ["turns on" if after else "has not seen", note]
			elif over.plate_missed:
				bad = "no place for the name of a drone in view (%d)" % k
			elif over.plate_drawn.has_area():
				told += 1
				var cam: Camera3D = ctl._range.main_cam()
				var wp := cam.unproject_position((_foe.interior.get_meta("bay_figs")[b] as Node3D).global_position + Vector3(0, 0.3, 0))
				var you: Rect2 = over._own_figure(_foe, get_viewport().get_camera_3d() if ctl._range == null else ctl._range.main_cam())
				if over.plate_said != ("WATCH DRONE: HUNTS YOU" if after else "WATCH DRONE"):
					bad = "after you %s, and its name reads '%s'" % [after, over.plate_said]
				elif you.has_point(over.frame_drawn.get_center()) and over.frame_drawn.has_area():
					bad = "its frame %s lies on your own figure %s" % [over.frame_drawn, you]
				elif after and over.turn_ring > over.RING_BODY + 0.5 and _reaches(you, wp, over.turn_ring):
					bad = "its ring of %.0f px crosses your own figure %s" % [over.turn_ring, you]
				elif over.plate_drawn.intersects(you):
					bad = "its name %s lies on your own figure %s" % [over.plate_drawn, you]
			if bad != "":
				break
		if bad != "":
			break
	if bad == "" and told < 4:
		bad = "its name was drawn %d times only" % told
	# Out of view: arrow and word clear of each other, the rows and the panels.
	var pairs := []   # [metres, you, it] in one line of sight, the farthest first
	var spots: Array = ShipInterior.tiles(_foe).keys().map(func(t): return ShipInterior.tile_center(t)).filter(func(p): return ShipInterior.can_stand(_foe, p))
	for p: Vector3 in spots:
		for q: Vector3 in spots:
			var d := p.distance_to(q)
			if absf(p.y - q.y) < 0.1 and d > 5.0 and d < Defs.PISTOL_RANGE and ShipInterior.line_of_sight(_foe, p, q):
				pairs.append([d, p, q])
	pairs.sort_custom(func(x, y): return x[0] > y[0])
	var turns := 0
	for k in range(0, pairs.size(), maxi(1, pairs.size() / 12)):
		if bad != "" or turns >= 3:
			break
		var way: Vector3 = pairs[k][2] - pairs[k][1]
		ctl._walk_pos = pairs[k][1]
		arena.avatar_pos[1] = [_foe.ship_id, pairs[k][1], 0.0]
		ctl._walk_yaw = atan2(way.x, way.z) + [0.0, 0.6, -0.6][turns]   # it is behind you
		_foe.house_drones = {b: {"kind": "watch", "hp": 90.0, "at": pairs[k][2], "yaw": 0.0, "job": "shoot", "foe": 1, "aim": 0.0}}
		for f in 20:
			BayDrones.look(_foe)
			await get_tree().process_frame
		over.edge_mark = []
		await get_tree().process_frame
		await get_tree().process_frame
		if over.edge_mark.is_empty():
			continue
		turns += 1
		await _snap("behind_%d" % turns)
		if (over.edge_mark[0] as Rect2).intersects(over.edge_mark[1]) or over.edge_mark.any(func(r): return Clarity.under_hud(r)):
			bad = "a drone out of view: arrow %s, word %s" % over.edge_mark
	ctl._walk_yaw = 0.0
	if bad == "" and turns == 0:
		bad = "no drone stood out of view (%d places tried)" % pairs.size()
	# A click is a key: in a cap, in the notice and in the row below.
	ctl._show_notice("A WATCH DRONE SHOOTS AT YOU: [CLICK] the marked one, 6 hits")
	await _wait(0.3)
	await _snap("shoots_at_you")
	var clicks: Array = ctl.walk_info.get("acts", []).filter(func(a): return a[0] == "CLICK")
	if bad == "" and (ctl.notice_caps.size() != 1 or not Rect2(Vector2.ZERO, ctl._notice.size).encloses(ctl.notice_caps[0]) or ctl.notice_caps[0].size.x > 110.0):
		bad = "the cap in the notice stands at %s of %s" % [ctl.notice_caps, ctl._notice.size]
	elif bad == "" and clicks.size() != 1:
		bad = "aboard an enemy ship the rows read %s" % [ctl.walk_info.get("acts", [])]
	elif bad == "" and "crew" in str(clicks[0][1]):
		bad = "people aboard, and the key row tells it: '%s'" % clicks[0][1]
	# At its cockpit: the key as on any ship; that people live aboard is told
	# only to whoever presses it.
	arena.crew[9610].seat = "gun2"
	ctl._walk_pos = ShipInterior.tile_center(ShipInterior.seat_tile(_foe, "helm"))
	arena.avatar_pos[1] = [_foe.ship_id, ctl._walk_pos, 0.0]
	await _wait(0.4)
	await _snap("enemy_cockpit")
	var said := str(ctl.walk_info)
	if bad == "" and (said.contains("CREW ABOARD") or not said.contains("take this ship") or not arena.capture_block(_foe, arena.crew[1].team).begins_with("ENEMY CREW ABOARD")):
		bad = "at an enemy cockpit with people aboard it says %s" % said
	_foe.house_drones = {}
	_foe.types[b] = was
	arena.set_physics_process(true)
	for k in 3:
		arena.crew.erase(9610 + k)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	return bad

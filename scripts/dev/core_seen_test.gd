extends Node
## --core-seen-test: the Core is seen by who may see it, and by nobody else (vision, 30 Dec,
## specs/core-seen-plan.md). Drawn (xvfb):
##   --offline --galaxy --teams=2 --seed=7 --pirates=0 --no-bot-teams --no-loading --core-seen-test[=DIR]
## Also: on foot the arrow to a loose Core keeps off the news line.

var arena: Node
var rules: Node
var _dir := ""
var _bad := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--core-seen-test="):
			_dir = a.trim_prefix("--core-seen-test=")
	_run.call_deferred()


func _wait(secs: float) -> void:
	await get_tree().create_timer(secs).timeout


func _is(what: String, ok: bool) -> void:
	print("[core seen] ", "ok   " if ok else "BAD  ", what)
	if not ok and _bad == "":
		_bad = what


func _still(what: String) -> void:
	if _dir != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, what])


## The Cores that stand in the rooms of ship `s` as I see them.
func _seen(s: Node) -> Array:
	var root = s.interior.get_meta("cores_node") if s.interior.has_meta("cores_node") else null
	if not is_instance_valid(root) or not s.interior.is_visible_in_tree():
		return ["nothing"]
	var out: Array = root.get_children().map(func(n: Node) -> String: return str(n.name))
	out.sort()
	return out


## I walk in ship `s`, in the room a Core would stand in.
func _in(s: Node) -> void:
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(CoreLook.room_of(s)))
	arena._sync_crew(arena.crew)
	await _wait(1.0)


func _run() -> void:
	rules = arena.match_rules
	while arena.controller == null or int(arena.crew.get(1, {}).get("ship", 0)) == 0:
		await _wait(0.5)
	await _wait(2.0)
	var mine: Node = rules.home_base(0)
	var theirs: Node = rules.home_base(1)
	var ship: Node = arena.ships[arena.crew[1].ship]
	# 0) On every ship: a Core has a place, and one comes past it.
	var tight := []
	var rooms := {}
	for design: String in DesignLib.names():
		var q: Node = arena.ships[arena.spawn_design(0, design, Vector3(0, 90000, 0), 0.0, 0, {}, mine.system)]
		await get_tree().physics_frame
		var room := CoreLook.room_of(q)
		if room.x == 1 << 20:
			tight.append("%s: no room" % design)
		else:
			var way: Array = CoreLook.in_the_way(q, room, CoreLook.places(q)[0].origin - ShipInterior.tile_center(room) + Vector3(0, ShipInterior.BODY_Y, 0))
			if not way.is_empty():
				tight.append("%s, %s: %s" % [design, q.types[ShipInterior.tiles(q)[room][0]], way])
		if room.x != 1 << 20:
			var ty: String = q.types[ShipInterior.tiles(q)[room][0]]
			rooms[ty] = rooms.get(ty, 0) + 1
		arena.ships.erase(q.ship_id)
		q.queue_free()
	_is("on %d ships it stands in nobody's way: %s (rooms: %s)" % [DesignLib.names().size(), tight, rooms], tight.is_empty())
	# 1) What the host tells: only for the ship one is in, and then the truth.
	arena.crew[777] = arena.crew[1].duplicate(true)
	arena.crew[777].merge({"team": 0, "ship": 0, "seat": "", "walk": 0}, true)
	_is("outside an Outpost nobody is told what stands in it", rules._state(0, 777).aboard == [0, []])
	arena.crew[777].walk = theirs.ship_id
	_is("a boarder in the vault is told of the Core", rules._state(0, 777).aboard == [theirs.ship_id, [1]] and rules._state(0, 777).cores[1].state == "vault")
	var was: Dictionary = rules.cores[1].duplicate(true)
	var thief: Node = arena.ships.values().filter(func(s: Node) -> bool: return s.team == 1 and not MatchRules.is_base(s) and s.alive)[0]
	rules.cores[1].merge({"state": "carried", "carrier": thief.ship_id, "base": 0, "from": theirs.ship_id}, true)
	_is("the owners took it out: the boarder sees it gone, the map still says vault", rules._state(0, 777).aboard == [theirs.ship_id, []] and rules._state(0, 777).cores[1].state == "vault")
	arena.crew[777].walk = ship.ship_id
	_is("from another ship nobody is told", rules._state(0, 777).aboard == [ship.ship_id, []])
	rules.cores[1] = was.duplicate(true)
	arena.crew.erase(777)
	# 2) What I see in the rooms.
	_is("at the helm no room shows a Core", _seen(mine) == ["nothing"] and _seen(theirs) == ["nothing"])
	_is("from outside no room of an Outpost is drawn: not the vault's dark floor, not its sign", not mine.interior.is_visible_in_tree() and not theirs.interior.is_visible_in_tree())
	await _in(mine)
	_is("in my vault stands my Core on its cradle: %s" % [_seen(mine)], _seen(mine) == ["Cradle"])
	_is("nothing of the enemy's vault meanwhile", _seen(theirs) == ["nothing"])
	var root: Node = mine.interior.get_meta("cores_node")
	var loud: Array = root.find_children("*", "VisualInstance3D", true, false).filter(func(v: VisualInstance3D) -> bool: return v.layers != Clarity.LAYER_ROOMS)
	_is("no part of it is drawn from outside: %s" % [loud], loud.is_empty() and arena.controller._window_cam.cull_mask & Clarity.LAYER_ROOMS == 0)
	await _still("1-own-vault")
	rules.cores[1].merge({"state": "captured", "base": mine.ship_id, "holder": 0, "countdown": 200.0}, true)
	await _wait(1.0)
	_is("a stolen one stands beside it: %s" % [_seen(mine)], _seen(mine) == ["Core1", "Cradle"])
	await _still("2-stolen-beside")
	rules.cores[1] = was.duplicate(true)
	rules.cores[0].merge({"state": "carried", "carrier": ship.ship_id, "base": 0, "from": mine.ship_id}, true)
	await _wait(1.0)
	_is("my Core gone: the empty cradle: %s" % [_seen(mine)], _seen(mine) == ["EmptyCradle"])
	await _still("3-empty")
	await _in(ship)
	_is("it is strapped down aboard my ship: %s" % [_seen(ship)], _seen(ship) == ["Core0"] and _seen(mine) == ["nothing"])
	await _still("4-aboard")
	# 3) Loose in space, and the arrow to it while news stands.
	await _in(mine)
	rules.cores[0].merge({"state": "home", "carrier": 0, "base": mine.ship_id}, true)
	rules.cores[0].erase("from")
	rules.cores[1].merge({"state": "dropped", "base": 0, "carrier": 0, "pos": mine.global_position + Vector3(0, 900, 0), "sys": mine.system}, true)
	await _wait(1.0)
	_is("a loose Core is there to be seen", rules._loose.has(1) and rules._loose[1].visible)
	var halo: Array = rules._loose[1].find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.mesh is QuadMesh and m.material_override is ShaderMaterial)
	_is("no light on it that keeps its size from afar", halo.size() == 1 and halo[0].material_override.get_shader_parameter("least") == 0.0)
	var over := 0
	var stood := 0
	for k in 12:
		if k % 6 == 0:
			arena.controller.plates.now = {}
			arena.controller.plates.waiting.clear()
			arena.controller._show_notice("CORE: RED CORE knocked loose (its vault was breached)")
		await _wait(0.3)
		var news := Clarity.notice_now()
		if news.has_area() and not rules._hud._way_mine.is_empty():
			stood += 1
			over += int(news.intersects(rules._hud._way_mine[-1]))
	_is("on foot the arrow keeps off the news (%d of %d looks over it)" % [over, stood], over == 0 and stood > 3)
	await _still("5-arrow")
	rules.cores[1].sys = theirs.system
	await _wait(0.3)
	_is("not in this system: nothing", not rules._loose.has(1))
	print("CORE SEEN TEST ", "PASSED" if _bad == "" else "FAILED: " + _bad)
	get_tree().quit(int(_bad != ""))

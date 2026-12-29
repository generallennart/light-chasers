extends Control
## Storage HUD (top centre) and the shipyard panel (Y). Materials always show
## their shape: square = Ferrite, droplet = Volatiles. Colours are muted.

var view: Node
var _font: Font
var _notices: Array = []           # [text, until] in _clock seconds
var _notice_rects: Array = []      # last frame's plates (their own blocks)
var _clock := 0.0                  # game time: a notice lasts as long in a recorded clip as in play
var _panel: PanelContainer
var _list: VBoxContainer
var _panel_clock := 0.0
var _kit_held := 0.0
var _post: Control                 # post_panel.gd
var _yard: Control                 # shipyard_panel.gd

const TEXT := Color("e8e4da")
const DIM := Color("a09c92")
const TODO := Color("fffbe8")      # a thing to do (HUD's rule: pale; a state is white)
const KIT_HOLD := 1.0              # s
const WARN := Color("ffb000")      # amber: never relies on red vs green


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	if "--shot-notice" in OS.get_cmdline_user_args():
		# QA r16 repro (clarity): the yard's refusal over a crowded view.
		_notices.append(["The yard can't print this ship. NO COCKPIT: nobody can fly it. Add a Cockpit (Command tab).", 1.0e6, 1])
	_build_panel()
	_yard = load("res://scripts/economy/shipyard_panel.gd").new()
	_yard.hud = self
	_yard.visible = false
	# Its own layer, above every other HUD, so nothing shows through it.
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	layer.add_child(_yard)
	_yard.add_to_group("mouse_page")
	_post = load("res://scripts/economy/post_panel.gd").new()
	_post.hud = self
	_post.visible = false
	layer.add_child(_post)
	_post.add_to_group("mouse_page")
	if "--econ-panel" in OS.get_cmdline_user_args():
		get_tree().create_timer(4.0).timeout.connect(func():
			_yard.open())
	get_tree().create_timer(6.0).timeout.connect(_yard_hint_once)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--trade-panel="):
			_trade_panel_shot(a.trim_prefix("--trade-panel="))
		if a.begins_with("--matter-shots="):
			_matter_shots(a.trim_prefix("--matter-shots="))
		if a.begins_with("--yard-shots="):
			_yard_shots(a.trim_prefix("--yard-shots="))
		if a.begins_with("--rare-shots="):
			_rare_shots(a.trim_prefix("--rare-shots="))
		if a.begins_with("--home-shots="):
			_home_shots(a.trim_prefix("--home-shots="))
		if a.begins_with("--fab-shots="):
			FabShots.run(econ(), a.trim_prefix("--fab-shots="))
		if a.begins_with("--fab-strange="):
			FabShots.strange(econ(), a.trim_prefix("--fab-strange="))
		if a.begins_with("--fab-fight="):
			FabShots.fight(econ(), a.trim_prefix("--fab-fight="))
		if a.begins_with("--roof-shots="):
			_roof_shots(a.trim_prefix("--roof-shots="))
		if a.begins_with("--post-portrait="):
			PostPortrait.run(econ(), a.trim_prefix("--post-portrait="))
		if a.begins_with("--post-shots="):
			_post_shots(a.trim_prefix("--post-shots="))
		if a.begins_with("--post-site-shots="):
			_post_site_shots(a.trim_prefix("--post-site-shots="))
		if a.begins_with("--dock-shots="):
			_dock_shots(a.trim_prefix("--dock-shots="))
		elif a.begins_with("--war-shots="):
			_war_shots(a.trim_prefix("--war-shots="))


## Once per player: a galaxy match with saved ships of their own says where
## they print. The lasting places are the docked line and F1 (vision).
func _yard_hint_once() -> void:
	if not is_inside_tree() or bool(Net.settings.get("tutorial", false)):
		return
	if FirstTime.seen("yard_saved") or not _yard._galaxy():
		return
	var own := DesignLib.names().filter(func(n): return not DesignLib.is_preset(n))
	if own.is_empty():
		return
	econ().arena.notify_peer(multiplayer.get_unique_id(), TopPlates.YARD_TIP)
	FirstTime.mark("yard_saved")


## Dev: park my ship at the first Exchange, open the trade panel, save a
## screenshot to PATH and quit (QA of the panel at any resolution).
func _trade_panel_shot(path: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var me := _me()
	if e == null or e.merchants == null or e.merchants.stations.is_empty() or me.is_empty():
		push_warning("trade panel shot: no station or no ship")
		get_tree().quit(1)
		return
	var s = e.arena.ships.get(me.get("ship", 0))
	if s:
		var st: Dictionary = e.merchants.stations[0]
		s = e.arena.ships[e.arena.spawn_design(s.team, "Prospector", st.pos + Vector3(120, 30, 0), 0.0, 0, {}, int(st.get("sys", 0)))]
		e.arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, "helm")
		e.arena._sync_crew(e.arena.crew)
		Storage.current.put(s, "ferrite_ore", 30)
	await get_tree().create_timer(1.5).timeout
	_panel.visible = true
	# Something to sell and no Scrip, then money and an empty hold, then a full one.
	for n in 3:
		if s and n > 0:
			e.merchants.add_scrip(s.team, 60.0 if n == 1 else 500.0)
			Storage.current.store(s.ship_id).clear()
		if s and n == 2:
			Storage.current.put(s, "ferrite_ore", 1e6)
		_refresh_panel()
		await get_tree().create_timer(1.5).timeout
		get_viewport().get_texture().get_image().save_png("%s_%d.png" % [path.trim_suffix(".png"), n + 1])
	print("trade panel shots: ", path)
	get_tree().quit(0)


## Dev: the two matters that must never be taken for each other, antimatter and
## strange matter: in the hold and drifting ahead, at the
## dock, then at the Exchange: PREFIX_drift.png, PREFIX_market.png.
func _matter_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var me: int = multiplayer.get_unique_id()
	var first = e.arena.ships.get(_me().get("ship", 0))
	var b: Node = e.team_bases(first.team)[0]
	var st: Dictionary = e.merchants.stations[0]
	for shot: Array in [["drift", b.global_position + (first.global_position - b.global_position).normalized() * (b.radius + 60.0), e.sys_of(b)], ["market", st.pos + Vector3(120, 0, 0), int(st.get("sys", 0))]]:
		var id: int = e.arena.spawn_design(first.team, "Vanguard", shot[1] + Vector3(0, 30, 0), 0.0, 0, {}, shot[2])
		e.arena._put_in_seat(me, id, "helm")
		e.arena._sync_crew(e.arena.crew)
		var s = e.arena.ships[id]
		Storage.current.store(id).clear()
		for k in ["antimatter", "strange_matter"]:
			Storage.current.put(s, k, 2)
		if shot[0] == "drift":
			for k in 2:
				e.drift.spawn(["antimatter", "strange_matter"][k], 1, s.global_position + Vector3(-6 + 12 * k, 9, -s.radius - 6.0), Vector3.ZERO, shot[2])
		await get_tree().create_timer(1.0).timeout
		if shot[0] == "market":
			_panel.visible = true
			_refresh_panel()
			await get_tree().create_timer(1.0).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, shot[0]])
		if shot[0] == "market":   # the bars: a room full, one half full, one with two of a rare thing
			_panel.visible = false
			e.arena.controller._shot_info = true
			var zs: Array = Storage.current.zones(s)
			Storage.current.store(id).clear()
			Storage.current.put(s, "ferrite_ore", zs[0].squares * Items.per_square("ferrite_ore"))
			Storage.current.put(s, "volatiles_ore", zs[1].squares * Items.per_square("volatiles_ore") * 0.5)
			Storage.current.put(s, "strange_matter", 2)
			await get_tree().create_timer(1.5).timeout
			get_viewport().get_texture().get_image().save_png(prefix + "_bars.png")
	get_tree().quit(0)


## Dev: three ships in turn at my Outpost, the dock filling their holds, with
## a rich and with a nearly empty store: PREFIX_dart_rich.png and so on.
func _dock_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var me: int = multiplayer.get_unique_id()
	var first = e.arena.ships.get(_me().get("ship", 0))
	var b: Node = e.team_bases(first.team)[0]
	var at: Vector3 = b.global_position + (first.global_position - b.global_position).normalized() * (b.radius + 60.0)
	first.global_position += Vector3(0, 900, 0)
	for ship in ["Dart", "Vanguard", "Reclaimer"]:
		var id: int = e.arena.spawn_design(first.team, ship, at, 0.0, 0, {}, e.sys_of(b))
		e.arena._put_in_seat(me, id, "helm")
		e.arena._sync_crew(e.arena.crew)
		var s = e.arena.ships[id]
		for shot in ["rich", "poor"] + (["full"] if ship == "Dart" else []):
			Storage.current.store(id).clear()
			s.remove_meta("dock_load")
			if shot == "rich" and ship == "Vanguard":
				s.set_meta("dock_made", {"plate": 4})
				s.set_meta("dock_waits", {"dense_shell": 6})
			e.set_materials(b, {"ferrite": 1500, "volatiles": 600} if shot == "rich" else {"ferrite": 99999, "volatiles": 99999} if shot == "full" else {"ferrite": 400, "volatiles": 90})
			for k in 60:
				e._load_hold(s, 1.0)
			await get_tree().create_timer(1.5).timeout
			get_viewport().get_texture().get_image().save_png("%s_%s_%s.png" % [prefix, ship.to_lower(), shot])
			print("dock shot: ", ship, " ", shot, " ", s.get_meta("dock_load", []))
		if ship == "Dart":   # the same line docked and 1 km out: only the first is home
			for far in [0.0, 1000.0]:
				s.global_position = at + (at - b.global_position).normalized() * far
				await get_tree().create_timer(4.0).timeout
				get_viewport().get_texture().get_image().save_png("%s_home_%d.png" % [prefix, int(far)])
		s.global_position += Vector3(0, 1800, 0)
	get_tree().quit(0)


## Dev: a Watchtower's rocket gunner at the dock, what the sale of the
## antimatter warhead says: PREFIX_short.png, _offer, _wait, _sold.
func _war_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var me: int = multiplayer.get_unique_id()
	var first = e.arena.ships.get(_me().get("ship", 0))
	var b: Node = e.team_bases(first.team)[0]
	var at: Vector3 = b.global_position + (first.global_position - b.global_position).normalized() * (b.radius + 60.0)
	first.global_position += Vector3(0, 900, 0)
	var s: Node = e.arena.ships[e.arena.spawn_design(first.team, "Watchtower", at, 0.0, 0, {}, e.sys_of(b))]
	var seat: String = s.seat_of[s.types.find(Warhead.LAUNCHER)]
	e.arena._put_in_seat(me, s.ship_id, seat)
	e.arena._sync_crew(e.arena.crew)
	for shot in ["short", "offer", "card", "wait", "sold"]:
		e.arena.controller._shot_info = shot == "card"
		if shot in ["short", "offer"]:
			e.set_materials(b, {"ferrite": 60, "volatiles": 20} if shot == "short" else {"ferrite": 1500, "volatiles": 400})
		elif shot == "card":
			pass
		elif shot == "wait":
			e.war.press(s, seat, me)
		else:
			e.war.orders[s.team].left = 0.1
		await get_tree().create_timer(2.0).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, shot])
		print("war shot: ", shot, " ", WarheadDock.lines(s, seat, e.war.snapshot(), e.team_refined(s.team)))
	get_tree().quit(0)


## Dev: a miner at a rock of each rare matter in this galaxy, from 300 m, whole
## and being cut: PREFIX_neutronium_far.png, _whole.png, _cut.png ...
func _rare_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var me: int = multiplayer.get_unique_id()
	var g = e.arena.galaxy
	for m in Items.RARE + ["ferrite"]:
		# The candidate with the most rocks around it: a rare rock among many.
		var at := -1
		var crowd := -1
		for k in e.rock_info.size():
			var kr: float = e.arena.rocks[k][1]
			if e.rock_info[k].material != m or kr < 9.0 or kr > 25.0 or not g.system(e.rock_sys(k)).homes.is_empty():
				continue
			var near := 0
			for q in e.arena.rocks:
				near += 1 if e.arena.rocks[k][0].distance_to(q[0]) < 400.0 else 0
			if near > crowd:
				crowd = near
				at = k
		if at < 0:
			continue
		var r: float = e.arena.rocks[at][1]
		for away in [300.0, 46.0]:
			var pos: Vector3 = e.arena.rocks[at][0] + Vector3(0, -4, r + away)
			var id: int = e.arena.spawn_design(int(_me().team), "Gleaner", pos, 0.0, 0, {}, e.rock_sys(at))
			e.arena._put_in_seat(me, id, "helm")
			e.arena._sync_crew(e.arena.crew)
			for shot in (1 if away > 100.0 else 2):
				await get_tree().create_timer(6.0 if shot == 0 else 9.0).timeout
				get_viewport().get_texture().get_image().save_png("%s_%s_%s.png" % [prefix, m, "far" if away > 100.0 else ["whole", "cut"][shot]])
		print("rare shot: %s, rock %.0f m, %d rocks around it, %d pieces left of %d" % [m, r, crowd, int(e.rock_info[at].amount), int(e.rock_info[at].start)])
	get_tree().quit(0)


## Dev: open the shipyard on the Wayfarer and save one shot per
## print-button state: PREFIX_full.png, PREFIX_partial.png, PREFIX_short.png.
func _yard_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var me := _me()
	var yard = e.yard_of(int(me.get("team", 0))) if not me.is_empty() else null
	if yard == null:
		push_warning("yard shots: no yard")
		get_tree().quit(1)
		return
	if "--yard-crew" in OS.get_cmdline_user_args():   # the crewmate row needs a ship with guns
		var id: int = e.arena.spawn_design(int(me.team), "Vanguard", yard.global_position + Vector3(0, yard.radius + 40.0, 0), 0.0, 0, {}, e.sys_of(yard))
		e.arena._put_in_seat(1, id, "helm")
		await get_tree().create_timer(1.0).timeout
	if "--yard-ships" in OS.get_cmdline_user_args():   # more ships than TAKE A SHIP has rows for
		for kind: String in ["Dart", "Mosquito", "Gleaner", "Dart", "Mosquito", "Ranger", "Pathfinder", "Vanguard"]:
			var sid: int = e.arena.spawn_design(int(me.team), kind, yard.global_position + Vector3(randf_range(-300, 300), yard.radius + 200.0, 0), 0.0, 0, {}, e.sys_of(yard))
			if kind in ["Dart", "Mosquito"]:
				e.parked[sid] = true
			if kind == "Vanguard":
				Net.players[77] = "Mara"
				e.arena.crew[77] = e.arena.crew[1].duplicate(true)
				e.arena.crew[77].ship = sid
				e.arena.crew[77].seat = "helm"
				e.arena.crew[77].walk = 0
		await get_tree().create_timer(1.0).timeout
	var design := "Wayfarer"
	_yard.open()
	_yard.category = "Allrounder"
	_yard.selected = design
	_yard._user_picked = true
	var cost: Dictionary = e.quote(int(me.team), design).cost
	var states := {"full": 1.02, "short": 0.0}
	for f in [1.02, 1.1, 1.25, 1.5, 2.0]:
		var all := {}
		for m in cost:
			all[m] = cost[m] * f
		e.set_materials(yard, all)
		if e.quote(int(me.team), design).full:
			states["full"] = f
			break
	for f in [0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2]:
		var part := {}
		for m in cost:
			part[m] = cost[m] * f
		e.set_materials(yard, part)
		var q: Dictionary = e.quote(int(me.team), design)
		if q.ok and not q.full:
			states["partial"] = f
			break
	for st in ["full", "partial", "short"]:
		var f: float = states.get(st, 0.0)
		var have := {}
		for m in cost:
			have[m] = cost[m] * f
		e.set_materials(yard, have)
		await get_tree().create_timer(0.8).timeout
		var path := "%s_%s.png" % [prefix, st]
		get_viewport().get_texture().get_image().save_png(path)
		print("yard shot: ", path, " ", e.quote(int(me.team), design))
	if "--yard-ships" in OS.get_cmdline_user_args():   # pointing at the second free ship, whose tank is empty
		var over := InputEventMouseMotion.new()
		over.position = _yard.get_global_transform_with_canvas() * (_yard._take_area.position + Vector2(60, _yard.TAKE_STEP * 1.4))
		over.global_position = over.position
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Input.warp_mouse(over.position)
		Input.parse_input_event(over)
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png(prefix + "_point.png")
	get_tree().quit(0)


## Dev: the yard's page Your base before, while and after
## something is bought, and the roof from outside.
func _roof_shots(prefix: String) -> void:
	var snap := func(what: String, wait := 1.2):
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, what])
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var g = e.arena.galaxy
	var b: Node = e.yard_of(int(_me().team))
	var s: Node = e.arena.ships[_me().ship]
	var look := func(off: Vector3):
		g.place(s, g.ship_system(b), b.global_position + b.global_basis * off)
		s.look_at(b.global_position + Vector3.UP * 10.0)
		s.velocity = Vector3.ZERO
	e.set_materials(b, {"ferrite": 900.0, "volatiles": 400.0})
	look.call(Vector3(-20, 22, -95))
	await snap.call("1bare", 3.0)
	_yard.category = _yard.YOUR_BASE
	_yard._user_picked = true
	_yard.open()
	await snap.call("2page")
	e.roof.buy(b, "lookout")
	e.roof.buy(b, "storage")
	await snap.call("3building", 2.0)
	_yard.visible = false
	await snap.call("4frame")
	for k in 80:
		e.roof.step(0.5)
	await snap.call("5stands", 2.0)
	look.call(Vector3(70, 30, 95))
	await snap.call("6back", 2.5)
	_yard.open()
	await snap.call("7built")
	print("roof shots: ", prefix)
	get_tree().quit(0)


## Dev (--field-posts): the kit from the yard to a grown post, one picture each.
func _post_shots(prefix: String) -> void:
	var snap := func(what: String, wait := 1.2):
		if "--post-shots-hit" in OS.get_cmdline_user_args() and not "hit_" in what:
			return   # only the maps while it is attacked
		if "--post-shots-near" in OS.get_cmdline_user_args() and not "near" in what:
			return   # only the picture of it
		await get_tree().create_timer(wait).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, what])
		print("post shot: ", what, "  ", _kit_line())
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var arena: Node = e.arena
	var posts: FieldPosts = e.posts
	var g = arena.galaxy
	var me := _me()
	var home: Node = e.yard_of(int(me.team))
	var s: Node = arena.ships[me.ship]
	e.set_materials(home, {"ferrite": 900.0, "volatiles": 500.0})
	_yard.open()
	_yard.category = _yard.BASE_KIT
	_yard._user_picked = true
	await snap.call("1yard")
	for h in _yard._hits.duplicate():   # its sheet, by a click on the yard's own button
		if h[0].has_point(_yard.at_glance.get_center()):
			h[1].call()
			break
	await snap.call("1sheet")
	for sheet in get_tree().get_nodes_in_group("glance_sheet"):
		sheet._close()
	await get_tree().process_frame
	print("post shot: after the sheet the yard is up: ", _yard.visible, ", mouse free: ", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	_yard.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	e.clear_materials(s)
	posts.kits[home.ship_id] = 1
	g.place(s, g.ship_system(home), home.global_position + home.global_basis.x * (home.radius + 30.0))
	await snap.call("2load")
	print(posts.load_kit(s))
	var sys: int = g.ship_system(s)
	g.place(s, sys, g.jump_point(sys, int(g.system(sys).links[0])) + Vector3(1900, 0, 0))
	await snap.call("3why_not")
	arena.match_rules._hud.map_mode = 1
	await snap.call("4map")
	arena.match_rules._hud.map_mode = 0
	for k in 400:
		var at: Vector3 = home.global_position + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (2000.0 + 150.0 * k)
		if posts.refusal(s.team, at, sys) == "":
			g.place(s, sys, at)
			break
	s.velocity = Vector3.ZERO
	await snap.call("5unfold")
	var p := posts.unfold(s)
	if p == null:
		print("post shot: ", posts.unfold_refusal(s))
	for k in 250:
		posts.step(0.1)
	await snap.call("6unfolding", 2.0)
	posts.finish(p)
	await snap.call("7stands", 1.5)
	g.place(s, sys, p.global_position + p.global_basis.x * (p.radius + 30.0))
	await get_tree().create_timer(1.0).timeout
	_post.open()
	await snap.call("8plate")
	for what in ["guns", "shield", "storage"]:
		posts.buy(p, what)
	posts.finish(p)
	posts.buy(p, "medbay")
	await snap.call("9plate_grown")
	_post.visible = false
	g.place(s, sys, p.global_position + s.global_basis.z * 130.0 - s.global_basis.y * 25.0)
	await snap.call("10grown", 2.0)
	if "--post-shots-near" in OS.get_cmdline_user_args():   # broadside, lit by the star
		var sun: Vector3 = (g.star_pos(sys) - p.global_position).normalized() if g.has_method("star_pos") else p.global_basis.x
		for k in 4:
			var out: Vector3 = (p.global_basis.x * (1.0 if sun.dot(p.global_basis.x) >= 0.0 else -1.0)).rotated(Vector3.UP, (k - 1.5) * 0.45)
			g.place(s, sys, p.global_position + out * 75.0 - Vector3.UP * 16.0)
			s.look_at(p.global_position - Vector3.UP * 16.0)
			s.velocity = Vector3.ZERO
			await snap.call("near%d" % k, 2.5)
		get_tree().quit(0)
		return
	# It is hit: the line, and the mark on both maps.
	ShipSystems.mark_foe_hit(p, 1)
	await snap.call("10hit", 2.0)
	g.place(s, sys, p.global_position + Vector3(2500, 0, 0))
	s.look_at(s.global_position + Vector3(1, 0, 0.4))
	ShipSystems.mark_foe_hit(p, 1)
	await snap.call("10hit_arrow", 2.0)
	arena.match_rules._hud.map_mode = 1
	await snap.call("10hit_map", 1.0)
	arena.match_rules._hud.map_mode = 2
	await snap.call("10hit_galaxy", 1.0)
	arena.match_rules._hud.map_mode = 0
	if "--post-shots-hit" in OS.get_cmdline_user_args():
		get_tree().quit(0)
		return
	# Its reactor is gone: from outside, then aboard with the reactor mended.
	var r: int = p.types.find("reactor")
	p.set_module_hp(r, 0.0)
	p._check_destroyed(arena)
	await snap.call("11silent", 3.0)
	# Locked, before and after somebody shot at it.
	g.place(s, sys, p.global_position + Vector3(0, 60, 260))
	s.look_at(p.global_position)
	arena.controller._lock_on = true
	s.target_id = p.ship_id
	await snap.call("11window", 2.0)
	p.set_meta("apart_dmg", 0.38 * FieldPost.SHOT_APART)
	await snap.call("11window_shot", 2.0)
	var my_id := multiplayer.get_unique_id()
	arena._put_on_foot(my_id, p.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(p, "helm")))
	arena._sync_crew(arena.crew)
	await snap.call("12rebuild", 2.0)
	p.set_module_hp(r, p.max_hp[r])
	await snap.call("13take", 2.0)
	get_tree().quit(0)


## Dev, for the FIELD POST sheet: the post close by in open space (PREFIX_frame,
## _post, _silent.png), then a kit over my team's landing site, the empty ground and the post that
## stands on it, from three sides: PREFIX_ground.png, PREFIX_stands0.png ...
func _post_site_shots(prefix: String) -> void:
	await get_tree().create_timer(6.0).timeout
	var arena: Node = econ().arena
	var g = arena.galaxy
	var posts: FieldPosts = econ().posts
	var s: Node = arena.ships[_me().ship]
	var home: Node = econ().yard_of(int(_me().team))
	var sy: Dictionary = g.system(g.ship_system(home))
	var si: Dictionary = sy.sites.filter(func(q): return q.team == s.team)[0]
	var out: Vector3 = si.up
	var ground: Vector3 = sy.offset + (sy.planets[si.world][0] as Vector3) + out * float(sy.planets[si.world][1])
	var sun: Vector3 = (sy.offset - ground).normalized()
	var side := (sun - out * sun.dot(out)).normalized()   # out of the star's side: the lit one
	Storage.current.store(s.ship_id).clear()
	posts.kits[home.ship_id] = 1
	g.place(s, int(sy.id), home.global_position + home.global_basis.x * (home.radius + 30.0))
	print("site shots: load ", posts.load_kit(s))
	# In open space first, from the star's side: the frame, the post, and the post gone silent.
	var sys := int(sy.id)
	for k in 400:
		var at: Vector3 = home.global_position + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (2000.0 + 150.0 * k)
		if posts.refusal(s.team, at, sys) == "" and posts.site_near(at, sys).is_empty():
			g.place(s, sys, at)
			break
	s.velocity = Vector3.ZERO
	await get_tree().create_timer(1.0).timeout
	var far: Node = posts.unfold(s)
	for k in 270:
		posts.step(0.1)
	for what in ["frame", "post", "silent"]:
		if what == "post":
			posts.finish(far)
		elif what == "silent":
			far.set_module_hp(far.types.find("reactor"), 0.0)
			far._check_destroyed(arena)
		var lit: Vector3 = (sy.offset - far.global_position).normalized()
		var from: Vector3 = (far.global_basis.x * (1.0 if lit.dot(far.global_basis.x) >= 0.0 else -1.0)).rotated(Vector3.UP, 0.35)
		g.place(s, sys, far.global_position + from * 78.0 + Vector3.UP * 14.0)
		s.look_at(far.global_position - Vector3.UP * 4.0)
		s.velocity = Vector3.ZERO
		await get_tree().create_timer(2.0).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, what])
		print("site shot: ", what)
		await _close_up(far.global_position, far.global_position + from.rotated(Vector3.UP, 0.25) * 27.0 + Vector3.UP * 11.0, Vector3.UP, "%s_%s_close.png" % [prefix, what])
	posts.kits[home.ship_id] = 1
	g.place(s, sys, home.global_position + home.global_basis.x * (home.radius + 30.0))
	posts.load_kit(s)
	for shot: Array in [["ground", 0.0], ["stands0", 0.0], ["stands1", 0.9], ["stands2", -0.9]]:
		var from: Vector3 = side.rotated(out, shot[1])
		g.place(s, int(sy.id), ground + out * 110.0 + from * 190.0)
		s.velocity = Vector3.ZERO
		s.look_at(ground + out * 30.0, out)
		if shot[0] == "stands0":
			posts.finish(posts.raise(s.team, ground, 0.0, int(sy.id), posts.site_near(ground, int(sy.id))))
		await get_tree().create_timer(2.0).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, shot[0]])
		print("site shot: ", shot[0], "  ", _kit_line())
		if shot[0] != "ground":
			await _close_up(ground + out * 25.0, ground + out * 95.0 + from.rotated(out, 0.4) * 150.0, out, "%s_%s_close.png" % [prefix, shot[0]])
	get_tree().quit(0)



## A picture from a camera of its own, all words off the screen for that moment.
func _close_up(at: Vector3, from: Vector3, up: Vector3, path: String) -> void:
	var hidden := get_tree().root.find_children("*", "CanvasLayer", true, false).filter(func(n): return n.visible)
	var was := get_viewport().get_camera_3d()
	var ctl: Node = econ().arena.controller
	for n in hidden:
		n.visible = false
	ctl.set_process(false)
	ctl._split.set_process(false)
	get_viewport().disable_3d = false
	var cam := Camera3D.new()
	cam.far = 200000.0
	econ().arena.add_child(cam)
	cam.look_at_from_position(from, at, up)
	cam.make_current()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png(path)
	was.make_current()
	cam.queue_free()
	for n in hidden:
		n.visible = true
	ctl.set_process(true)
	ctl._split.set_process(true)

## Dev: a Vanguard at the dock gets a hold in place of its medbay (RefitYard), behind
## a Ranger that is being printed: PREFIX_wait.png, _work.png (the yard), _hud.png.
func _refit_shots(prefix: String, e: Node, yard: Node, team: int) -> void:
	var me: int = multiplayer.get_unique_id()
	var s: Node = e.arena.ships[e.arena.spawn_design(team, "Vanguard", yard.global_position + Vector3(0, yard.radius + 40.0, 0), 0.0, 0, {}, e.sys_of(yard))]
	e.arena.request_seat.rpc_id(1, s.ship_id, "helm")
	await get_tree().create_timer(1.5).timeout
	e.set_materials(yard, {"ferrite": 900.0, "volatiles": 200.0})
	var d: Dictionary = s.design.duplicate(true)
	for c in d.cells:
		if c[0] == "medbay":
			c[0] = "storage_l"
	d.erase("doors")
	print("REFIT SHOT ", RefitYard.order(e, me, s.ship_id, d), "|", RefitYard.quote(e, s, d).words)
	e.set_materials(yard, {"ferrite": 5.0, "volatiles": 0.0})
	e.order_print(team, "Ranger", me)
	_yard.open()
	e._step_prints(0.1)
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("%s_wait.png" % prefix)
	_yard.visible = false
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png("%s_hud_wait.png" % prefix)
	e.set_materials(yard, {"ferrite": 900.0, "volatiles": 200.0})
	e._step_prints(1.0)
	e.prints[0].work = -1.0e4   # it stands still for the picture
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("%s_hud.png" % prefix)
	_yard.open()
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("%s_work.png" % prefix)
	get_tree().quit(0)


## Dev: the yard with the base's market in the states of
## BUY THE REST, and the store plate on foot in the base: PREFIX_rest.png ...
func _home_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var e = econ()
	var team: int = _me().team
	var yard = e.yard_of(team)
	if yard == null or e.home == null:
		push_warning("home shots: no yard, or passive money is off")
		get_tree().quit(1)
		return
	var cost: Dictionary = e.quote(team, "Wayfarer").cost
	_yard.open()
	_yard.category = "Allrounder"
	_yard.selected = "Wayfarer"
	_yard._user_picked = true
	if "--home-refit" in OS.get_cmdline_user_args():
		await _refit_shots(prefix, e, yard, team)
		return
	for st in [] if "--home-frame" in OS.get_cmdline_user_args() else [["full", 1.1, 340.0, 600.0], ["rest", 0.85, 640.0, 600.0], ["market", 0.7, 3000.0, 90.0], ["scrip", 0.7, 120.0, 600.0], ["broke", 0.7, 0.0, 600.0]]:
		e.set_materials(yard, {"ferrite": cost.ferrite * st[1], "volatiles": cost.volatiles * st[1]})
		e.merchants.scrip[team] = st[2]
		e.home.can_sell[team] = st[3]
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, st[0]])
	# A frame that stands still for want of Volatiles: with money, with little, with none.
	e.set_materials(yard, {"ferrite": 900.0, "volatiles": 60.0})
	e.order_print(team, "Vanguard", multiplayer.get_unique_id())
	e.order_print(team, "Wayfarer", multiplayer.get_unique_id())
	for i in 15:
		e._step_prints(1.0)   # the clock is slow on a machine without a graphics card
	for q in [] if "--home-board" in OS.get_cmdline_user_args() else [["frame", 3000.0], ["frame_some", 90.0], ["frame_poor", 0.0]]:
		e.set_materials(yard, {"ferrite": 3000.0, "volatiles": 0.0})
		for i in 200:
			e._step_prints(1.0)
		e.merchants.scrip[team] = q[1]
		e.home.can_sell[team] = 600.0
		await get_tree().create_timer(0.3).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, q[0]])
	# Done while its owner looks on: the finished ship first, the rest behind it.
	e.prints.clear()
	e.set_materials(yard, {"ferrite": 3000.0, "volatiles": 900.0})
	for design in ["Gleaner", "Siege Barge", "Citadel"]:
		e.order_print(team, design, multiplayer.get_unique_id())
	for i in 60:
		if not e.ready_for.is_empty():
			break
		e._step_prints(1.0)
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("%s_ready.png" % prefix)
	e.prints.clear()
	_yard.visible = false
	var me: int = multiplayer.get_unique_id()
	e.set_materials(yard, {"ferrite": 700, "volatiles": 300})
	var mine: Node = e.arena.ships[e.arena.crew[me].ship]
	e.arena.galaxy.place(mine, e.arena.galaxy.ship_system(yard), yard.global_position + yard.global_basis.x * (yard.radius + 20.0))
	mine.velocity = Vector3.ZERO
	await get_tree().create_timer(1.0).timeout
	# The board of contracts: a delivery to load, then loaded.
	if not e.merchants.stations.is_empty() and e.arena.ships.size() > 0:
		var st: Dictionary = e.merchants.stations[0]
		var till: float = e.time + 400.0
		e.set_materials(yard, {"ferrite": 700, "volatiles": 300})
		st.quests = [{"id": 901, "kind": "deliver", "item": "volatiles", "n": 90.0, "reward": 396.0, "until": till, "text": "Deliver 90 Volatiles here"},
			{"id": 902, "kind": "bounty", "n": 1.0, "done": {}, "reward": 120.0, "until": till, "text": "Destroy 1 pirate ship in %s" % e.arena.galaxy.system(st.sys).name}]
		var ferry: Node = e.arena.ships[e.arena.spawn_design(team, "Wayfarer", yard.global_position + Vector3(0, yard.radius + 30.0, 0), 0.0, 0, {}, e.arena.galaxy.ship_system(yard))]
		e.arena.request_seat.rpc_id(1, ferry.ship_id, "helm")
		await get_tree().create_timer(1.5).timeout
		_yard.open()
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png("%s_board.png" % prefix)
		e.request_contract_load.rpc_id(1, 901)
		await get_tree().create_timer(1.0).timeout
		get_viewport().get_texture().get_image().save_png("%s_aboard.png" % prefix)
		_yard.visible = false
	if "--home-board" in OS.get_cmdline_user_args():
		get_tree().quit(0)
		return
	e.arena.request_seat.rpc_id(1, yard.ship_id, "crew")
	var with := []
	for n in ["", "Mara", "Kim", "Tom"]:
		if n != "":
			var p := 900 + with.size()
			with.append(p)
			Net.players[p] = n
			e.arena.crew[p] = {"team": team, "ship": 0, "seat": "", "walk": yard.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
			e.home.home_for[p] = 99.0
		e.home.home_for[me] = 99.0
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png("%s_plate%d.png" % [prefix, with.size()])
		if with.size() == 2:   # the yard with three at home, not all of it paid yet
			e.set_materials(yard, {"ferrite": cost.ferrite * 0.85, "volatiles": cost.volatiles * 0.85})
			e.merchants.scrip[team] = 640.0
			_yard.open()
			await get_tree().create_timer(0.8).timeout
			get_viewport().get_texture().get_image().save_png("%s_three.png" % prefix)
			_yard.visible = false
			e.set_materials(yard, {"ferrite": 700, "volatiles": 300})
	print("home shots: ", prefix)
	get_tree().quit(0)


func econ() -> Node:
	return view.econ


func _me() -> Dictionary:
	return econ().arena.crew.get(multiplayer.get_unique_id(), {})


func notice(text: String) -> void:
	if text.begins_with("CONTRACT DONE: "):
		var row := done_row(text)
		var of := ""   # the station that asked for it: another one's page says nothing of it
		for st in view.snap.get("merchants", {}).get("stations", []):
			if st[5].any(func(q): return row.begins_with(str(q[2]).get_slice(":", 0))):
				of = str(st[0])
				break
		contracts_done = contracts_done.filter(func(d): return _clock < d[1]) + [[row, _clock + DONE_STAYS, of]]
	var t = econ().arena.get("tutorial")
	if t != null and is_instance_valid(t) and t.holds_back(text):
		return
	var ctl = econ().arena.controller
	if ctl == null or not ctl.arrival.holds(text, ctl._plate_t, _say):
		_say(text)


func _say(text: String) -> void:
	for n in _notices:
		if n[0] == text:   # the same words never stand twice: one line, which counts finds
			n[1] = _clock + 4.0
			n[2] += int(text.begins_with("FOUND in"))
			return
		if n[0].contains(READY) and text.contains(READY) and n[1] > _clock:   # good news comes one at a time (vision 28 Dec)
			get_tree().create_timer(n[1] - _clock + 0.1).timeout.connect(_say.bind(text))
			return
	_notices.append([text, _clock + 4.0, 1])


## The shipyard, the Exchange or a post's panel lies over the view.
func panel_open() -> bool:
	return _panel.visible or _yard.visible or _post.visible


## One page at a time: the map comes up in place of an open yard.
func close_panels() -> void:
	_panel.visible = false
	_yard.visible = false
	_post.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _out() -> bool:
	return econ().arena.team_out(int(_me().get("team", -1)))


## In flight, at the helm, on a German keyboard: Y is also the slide to the left.
func _slides(e: InputEventKey) -> bool:
	return e.keycode == KEY_Y and e.physical_keycode == KEY_Z and _me().get("seat", "") == "helm" \
			and not panel_open() and not Clarity.docked_now


## Where SHIFT is boost and no cruise, because of a fight or an armed enemy near.
func _foe_near() -> bool:
	var s = econ().arena.ships.get(_me().get("ship", 0))
	return Clarity.fight_now or s != null and ShipSystems.shift_fight(s, econ().arena)


const TAP_MS := 250
var _y_down := -1   # when that key went down
const NO_LASER := "NO MINING LASER on this ship: the shipyard prints a miner"


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not event.echo and _slides(event):
		if event.pressed:
			_y_down = Time.get_ticks_msec()
			return
		var short: bool = _y_down >= 0 and Time.get_ticks_msec() - _y_down <= TAP_MS
		_y_down = -1
		# Locked on it rolls, and in a fight it dodges, often in short presses: no yard over the picture then.
		if not short or econ().arena.controller.pilot_locked() or _foe_near():
			return
		event = event.duplicate()
		event.pressed = true
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Y or (event.keycode == KEY_ESCAPE and panel_open()):
			# A team that is out watches: it has no yard any more (QA, 28 Dec).
			var open: bool = not panel_open() and event.keycode == KEY_Y and not _out()
			_panel.visible = false
			_yard.visible = false
			_post.visible = false
			if open:
				var maps = econ().arena.match_rules._hud if econ().arena.match_rules != null else null
				if maps != null:
					maps.map_mode = 0   # and a yard in place of the map
					maps.queue_redraw()
				var me := _me()
				var s = econ().arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
				if not _docked_station(s).is_empty():
					_panel.visible = true   # trade at a merchant
					_refresh_panel()
				elif _post.post() != null:
					_post.open()
				else:
					_yard.open()
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_N and _me().get("seat", "") == "helm":
			var mine: Node = econ().arena.ships.get(_me().ship)
			if mine != null and not mine.types.has("mining"):   # it did nothing and said nothing (the critic, 29 Dec)
				econ().arena.controller._show_notice(NO_LASER)
				RefusedShot.click()
			else:
				econ().toggle_mining.rpc_id(1, _me().ship)
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == Keybinds.key("kit") and _kit_line()[0] == "load":
			econ().post_action.rpc_id(1, "load")
			get_viewport().set_input_as_handled()


## What the helm is told about a base kit: [state, words], ["", ""] = nothing.
func _kit_line() -> Array:
	var me := _me()
	if me.get("seat", "") != "helm":
		return ["", ""]
	return view.snap.get("kit_lines", {}).get(me.get("ship", 0), ["", ""])


## Unfolding is for good: the key is held.
func _step_kit(delta: float) -> void:
	var held: bool = _kit_line()[0] == "unfold" and not _yard.visible and not _post.visible \
			and DisplayServer.get_name() != "headless" and Input.is_physical_key_pressed(Keybinds.key("kit"))
	if not held:
		_kit_held = 0.0
	elif _kit_held < KIT_HOLD:
		_kit_held += delta
		if _kit_held >= KIT_HOLD:
			econ().post_action.rpc_id(1, "unfold")


## The kit's line, where the guidance line stands: key cap, words, and the
## hold filling it from the left.
func _draw_kit_line(line: Array) -> void:
	var todo: bool = line[0] in ["load", "unfold"]
	var words: String = line[1]
	var cap := ("HOLD " if line[0] == "unfold" else "") + Keybinds.label("kit")   # said as elsewhere: HOLD SHIFT
	var cw := _font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 14.0 if todo else 0.0
	var w := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + cw + (8.0 if todo else 0.0)
	var at := Vector2((get_viewport_rect().size.x - w) * 0.5, 70)
	var box := Rect2(at.x - 10, at.y - 19, w + 20, 28)
	# Right under the big notice and the YOU plate while they stand there.
	# A lesson's card stands there too, and the FIELD POST lesson is about this line.
	var over := [Clarity.card_rect(), Clarity.notice_now(), Clarity.you_now()]
	over.sort_custom(func(a, b): return a.position.y < b.position.y)
	for said: Rect2 in over:
		if said.intersects(box):
			at.y += said.end.y + 6.0 - box.position.y
			box.position.y = said.end.y + 6.0
	draw_rect(box, Color(0.03, 0.04, 0.07, 0.8))
	if _kit_held > 0.0:
		draw_rect(Rect2(box.position, Vector2(box.size.x * minf(_kit_held / KIT_HOLD, 1.0), box.size.y)), Color(TODO, 0.3))
	if todo:
		var c := Rect2(at.x, at.y - 16, cw, 22)
		draw_rect(c, TODO, false, 1.5)
		_text(Vector2(c.position.x + 7, at.y), cap, TODO, 15)
	_text(Vector2(at.x + (cw + 8.0 if todo else 0.0), at.y), words, WARN if line[0] == "stopped" else TODO if todo else Color.WHITE, 16)


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()
	_step_kit(delta)
	if econ().arena.get("controller") != null:
		calm.step(econ().arena, econ().arena.controller, delta)
	if panel_open() and _out():   # it was open when the team went out
		for c: Control in [_yard, _panel, _post]:
			c.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if Clarity.map_open:   # nothing lies across an open map: its news waits
		for n in _notices:
			n[1] += delta
	# Big panels over the view (shipyard, trade): the HUD keeps its header clear.
	var modal := Rect2()
	for c in [_yard, _panel, _post]:
		if c != null and c.is_visible_in_tree():
			modal = modal.merge(c.get_global_rect()) if modal.size.x > 0.0 else c.get_global_rect()
	Clarity.modal_rect = modal
	if modal.has_area() and not _yard.visible:   # the yard names the place in its head itself
		PageWarn.page(modal, PageWarn.top(get_viewport().get_visible_rect().size) if modal.position.y >= PageWarn.TOP + PageWarn.H + 4.0 else Rect2())   # where it stands over the maps
	if _panel.visible:
		_panel_clock += delta
		if _panel_clock > 0.5 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):   # a page made anew under a press ate the click
			_panel_clock = 0.0
			_refresh_panel()


const HOLD_EMPTY := "YOUR HOLD IS EMPTY"
const DONE_STAYS := 10.0      # s
var contracts_done := []      # [row, until, station]: what my team finished just now

## "CONTRACT DONE: Deliver 45 Ferrite here  +99 Scrip" as its row on the page.
static func done_row(news: String) -> String:
	var rest := news.trim_prefix("CONTRACT DONE: ")
	var cut := rest.rfind("  +")
	return "%s   ·   DONE: %s" % [rest.left(cut), rest.substr(cut + 2)] if cut > 0 else rest


## Trade at a merchant: what your ship holds, what the station pays and
## charges, and its contracts. Bought goods land in your ship's storage.
func _merchant_panel(me: Dictionary, s: Node, st: Array) -> void:
	var scrip: float = float(view.snap.get("merchants", {}).get("scrip", {}).get(me.team, 0.0))
	_list.add_child(_wrap_label(str(st[0]).to_upper(), Color("e8e4d8"), 20))
	var purse := HBoxContainer.new()
	var coin := Control.new()
	coin.custom_minimum_size = Vector2(18, 18)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin.draw.connect(func() -> void: _scrip_icon_on(coin, Vector2(9, 9), 14.0))
	purse.add_child(coin)
	var purse_l := Label.new()
	purse_l.text = "%s Scrip" % Items.num(scrip)
	purse.add_child(purse_l)
	var close_l := Label.new()
	close_l.text = "     Y closes"
	close_l.add_theme_color_override("font_color", DIM)
	close_l.add_theme_font_size_override("font_size", 13)
	purse.add_child(close_l)
	_list.add_child(purse)
	_list.add_child(_wrap_label(EXCHANGE_LINE, DIM, 14))
	var held: Dictionary = Storage.current.view(s.ship_id) if Storage.current else {}
	var prices: Dictionary = st[4]
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 6)
	# Nothing aboard at all is said once, not in every row (vision, 29 Dec).
	var empty: bool = not Merchants.GOODS.any(func(kind): return prices.has(kind) and float(held.get(kind, 0.0)) >= 1.0)
	for h in ["Goods", "Aboard", "They pay", "They sell", "", HOLD_EMPTY if empty else "", ""]:
		var hl := Label.new()
		hl.text = h
		hl.add_theme_color_override("font_color", TEXT if h == HOLD_EMPTY else DIM)
		hl.add_theme_font_size_override("font_size", 13)
		grid.add_child(hl)
	for kind in Merchants.GOODS:
		var have: float = held.get(kind, 0.0)
		if Items.is_rare(kind) and have < 1.0:
			continue   # rare matter only shows when you bring some
		if not prices.has(kind):
			continue
		var bp: float = prices[kind][0]
		var sp: float = prices[kind][1]
		var name := Label.new()
		name.text = Items.label(kind).capitalize() if Items.label(kind) == Items.label(kind).to_lower() else Items.label(kind)
		name.custom_minimum_size = Vector2(150, 0)
		# Its sign from the hold in front: one sign for one thing, wherever it is listed.
		var sign := Control.new()
		sign.custom_minimum_size = Vector2(18, 18)
		sign.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sign.draw.connect(_kind_icon.bind(Vector2(9, 9), kind, 16.0, sign))
		var row := HBoxContainer.new()
		row.add_child(sign)
		row.add_child(name)
		grid.add_child(row)
		for txt in [Items.num(have), "%.2f" % sp, ("%.2f" % bp) if bp > 0.0 else "not sold"]:
			var c := Label.new()
			c.text = txt
			c.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			c.custom_minimum_size = Vector2(70, 0)
			grid.add_child(c)
		var note := Label.new()
		note.text = _why_price(kind, st, prices)
		note.custom_minimum_size = Vector2(150, 0)
		note.add_theme_color_override("font_color", DIM)
		note.add_theme_font_size_override("font_size", 13)
		grid.add_child(note)
		var k1: String = kind
		grid.add_child(_deal("Sell %s: %s Scrip" % [Items.num(have), Items.num(have * sp)], "" if have >= 1.0 else " " if empty else "none aboard", func(): econ().request_trade.rpc_id(1, k1, 1e6, false); _later_refresh()))
		if bp <= 0.0:
			grid.add_child(Control.new())   # "not sold" stands in the column before
			continue
		# As much as one press really brings: what the Scrip pays and the hold takes.
		var room: float = Storage.current.room_for(s, kind, held) if Storage.current else 0.0
		var step: float = minf(Items.per_hand(kind) * 2.0, minf(floorf(scrip / bp + 0.0001), floorf(room)))
		grid.add_child(_deal("Buy %d: %s Scrip" % [int(step), Items.num(step * bp)], "" if step >= 1.0 else "too little Scrip" if scrip < bp else "no room aboard",
			func(): econ().request_trade.rpc_id(1, k1, step, true); _later_refresh()))
	_list.add_child(grid)
	_list.add_child(_wrap_label("CONTRACTS   (the first team to finish gets the Scrip)", DIM, 14))
	var now: float = view.snap.get("t", 0.0)
	# What, what it pays, how long, how far you are: columns, so that two compare.
	var rows := GridContainer.new()
	rows.columns = 4
	rows.add_theme_constant_override("h_separation", 28)
	rows.add_theme_constant_override("v_separation", 6)
	for d: Array in contracts_done:
		if _clock < d[1] and d[2] in ["", str(st[0])]:   # its row does not just vanish from the page that is open
			_contract_row(rows, Array(str(d[0]).split("   ·   ")) + ["", ""])
	for q in st[5]:
		var left := maxf(0.0, float(q[4]) - now)
		_contract_row(rows, [str(q[2]), "%s Scrip" % Items.num(q[3]), "%d:%02d left" % [int(left) / 60, int(left) % 60], _how_far(q, me.team, held)])
	if rows.get_child_count() > 0:
		_list.add_child(rows)
	var next_q: float = float(st[7]) if st.size() > 7 else -1.0
	if next_q >= 0.0:
		var wait := maxf(0.0, next_q - now)
		var txt := "No open contracts right now. " if st[5].is_empty() else ""
		txt += "Next contract posted in about %d:%02d." % [int(wait) / 60, int(wait) % 60] if wait > 0.5 else "A new contract is posted any moment."
		_list.add_child(_wrap_label(txt, DIM, 13))


const EXCHANGE_LINE := "Sell what your ship carries. Buy what your base lacks."

## Why a price is what it is, in its own row.
static func _why_price(kind: String, st: Array, prices: Dictionary) -> String:
	var m := Items.material(kind)
	if Items.is_ore(kind) and prices.has(m):
		return "refined at home: %.2f" % prices[m][1]
	return "pays extra" if m == st[2] else "cheap here" if m == st[3] and prices[kind][0] > 0.0 else ""


## How far my team is with a contract: what counts for it, never an order.
static func _how_far(q: Array, team: int, held: Dictionary) -> String:
	match str(q[1]):
		"deliver":
			return "%s of %s aboard" % [Items.num(minf(float(held.get(q[6], 0.0)), float(q[7]))), Items.num(q[7])]
		"bounty":
			return "%d of %d" % [int(q[5].get(team, 0)), int(q[7])]
		"survey":
			return "%d of %d s" % [int(q[5].get(team, 0.0)), int(Merchants.SURVEY_TIME)]
	return ""


func _contract_row(rows: GridContainer, words: Array) -> void:
	for k in 4:
		var l := Label.new()
		l.text = str(words[k]) if k < words.size() else ""
		l.add_theme_font_size_override("font_size", 15)
		rows.add_child(l)


## One deal at the Exchange. A frame means that it works now: then it is a button
## like the shipyard's, brighter under the pointer. Else `why` not, in bare words
## (specs/newcomer-screen-plan5.md, 3).
func _deal(words: String, why: String, press: Callable) -> Control:
	if why != "":
		var l := Label.new()
		l.text = why
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.custom_minimum_size = DEAL
		l.add_theme_color_override("font_color", DIM)
		l.add_theme_font_size_override("font_size", 13)
		return l
	var b := Button.new()
	b.text = words
	b.custom_minimum_size = DEAL
	b.focus_mode = Control.FOCUS_NONE
	for look in [["normal", Color(0.16, 0.36, 0.5, 0.95)], ["hover", Color(0.24, 0.48, 0.64, 1.0)], ["pressed", Color(0.1, 0.26, 0.38, 1.0)]]:
		var box := StyleBoxFlat.new()
		box.bg_color = look[1]
		box.border_color = Color("9fd8ff")
		box.set_border_width_all(1)
		box.set_content_margin_all(3.0)
		b.add_theme_stylebox_override(look[0], box)
	b.pressed.connect(press)
	return b


const DEAL := Vector2(150, 29)   # words and button alike, or the rows would jump under the pointer


func _later_refresh() -> void:
	get_tree().create_timer(0.35).timeout.connect(func():
		if _panel.visible:
			_refresh_panel())


# --- Drawing ----------------------------------------------------------------------

func _icon(at: Vector2, m: String, size: float, raw := false, on: CanvasItem = self) -> void:
	EconDefs.draw_sign(on, at, m, size)
	if raw:
		# Raw crates have a jagged edge: a dark notch marks them.
		on.draw_line(at + Vector2(-size * 0.5, size * 0.5), at + Vector2(size * 0.5, -size * 0.5), Color(0, 0, 0, 0.7), 2.0)


## Scrip: a ringed coin (shape, not colour, tells it apart).
func _scrip_icon(at: Vector2, size: float) -> void:
	_scrip_icon_on(self, at, size)


func _scrip_icon_on(c: CanvasItem, at: Vector2, size: float) -> void:
	var col := Color("d8d4c8")
	c.draw_arc(at, size * 0.5, 0.0, TAU, 20, col, 2.0)
	c.draw_circle(at, size * 0.18, col)


## Any item's icon: shape first, colour second (colourblind rule).
func _kind_icon(at: Vector2, kind: String, size: float, on: CanvasItem = self) -> void:
	var m := Items.material(kind)
	if m != "":
		_icon(at, m, size, Items.is_ore(kind), on)
		return
	var col: Color = Items.KINDS.get(kind, {}).get("color", Color.WHITE)
	var h := size * 0.5
	match Items.KINDS.get(kind, {}).get("shape", ""):
		"bullet":
			on.draw_rect(Rect2(at + Vector2(-h * 0.45, -h * 0.4), Vector2(h * 0.9, h * 1.4)), col)
			on.draw_circle(at + Vector2(0, -h * 0.4), h * 0.45, col)
		"rocket":
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -h), at + Vector2(h * 0.5, h), at + Vector2(-h * 0.5, h)]), col)
		"warhead":
			EconDefs.draw_warhead(on, at, kind, size)
		"battery":
			on.draw_rect(Rect2(at + Vector2(-h * 0.5, -h * 0.7), Vector2(h, h * 1.6)), col, false, 1.5)
			on.draw_rect(Rect2(at + Vector2(-h * 0.5, 0), Vector2(h, h * 0.9)), col)
		"diamond":
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -h), at + Vector2(h * 0.8, 0), at + Vector2(0, h), at + Vector2(-h * 0.8, 0)]), col)
		"hexagon":
			var hp := PackedVector2Array()
			for k in 6:
				hp.append(at + Vector2.from_angle(k * TAU / 6.0) * h * 0.9)
			on.draw_colored_polygon(hp, col)
		"star":
			var sp := PackedVector2Array()
			for k in 10:
				sp.append(at + Vector2.from_angle(-PI / 2 + k * TAU / 10.0) * h * (0.95 if k % 2 == 0 else 0.42))
			on.draw_colored_polygon(sp, col)
		"ring":
			on.draw_arc(at, h * 0.7, 0.0, TAU, 18, col, 2.5)
		"cross":
			on.draw_line(at + Vector2(-h, 0), at + Vector2(h, 0), col, 3.0)
			on.draw_line(at + Vector2(0, -h), at + Vector2(0, h), col, 3.0)
		"triangle":
			on.draw_colored_polygon(PackedVector2Array([at + Vector2(0, h), at + Vector2(h, -h * 0.7), at + Vector2(-h, -h * 0.7)]), col)
		_:
			on.draw_circle(at, h * 0.7, col)


## My ship's storage rooms: [{kind, n, full 0..1}], those in use first. A room
## holds one kind and is taken whole by it (storage.gd).
static func hold_rooms(squares: Array) -> Array:
	var rooms := {}
	for q in squares:
		var r: Dictionary = rooms.get_or_add(q.zone, {"kind": "", "n": 0.0, "boxes": 0, "full": 0.0})
		r.boxes += 1
		if q.kind != "":
			r.kind = q.kind
			r.n += q.n
			r.full += q.n / q.cap
	for r in rooms.values():
		r.full /= r.boxes
	return rooms.values().filter(func(r): return r.kind != "") + rooms.values().filter(func(r): return r.kind == "")


static func free_rooms_words(rooms: Array) -> String:
	var free := rooms.filter(func(r): return r.kind == "").size()
	return "no room free" if free == 0 else "%d room%s free" % [free, "" if free == 1 else "s"]


const ROOM_BOX := Vector2(42, 15)

## One box a storage room: the sign of what lies in it, how much, and a bar for
## how full it is. A free room is a thin empty box (vision, 24 Dec: number and
## boxes must be one thing).
func _hold(at: Vector2, rooms: Array) -> float:
	var x := at.x
	for k in rooms.size():
		if k == 5 and rooms.size() > 6:
			return x + _text(Vector2(x + 2, at.y + 12), "+%d" % (rooms.size() - 5), DIM, 13)
		var r: Dictionary = rooms[k]
		var box := Rect2(Vector2(x, at.y), ROOM_BOX)
		x += ROOM_BOX.x + 2.0
		if r.kind == "":
			draw_rect(box, Color(1, 1, 1, 0.25), false, 1.0)
			continue
		draw_rect(box, TEXT, false, 1.0)
		_kind_icon(box.position + Vector2(8, 6.5), r.kind, 9.0)
		_text(box.position + Vector2(15, 11), Items.num(r.n), TEXT, 10)
		draw_rect(Rect2(box.position + Vector2(1, 12), Vector2(maxf(1.0, (ROOM_BOX.x - 2.0) * r.full), 2)), TEXT)
	return x


# --- Where to go and what to do next ------------------------------------------------

## The macro loop, one step at a time: a NEXT line at the top centre and a
## marker on your home Outpost (on screen, or an arrow at the screen edge).
func _draw_guidance(snap: Dictionary, me: Dictionary, sid: int, e: Array, is_docked: bool) -> void:
	var arena: Node = econ().arena
	var team: int = me.get("team", 0)
	var s = arena.ships.get(sid)
	var home = null
	for b in econ().team_bases(team):
		home = b
		break
	var step := ""
	var to_home := false
	var station := _docked_station(s)
	if me.get("ship", 0) == 0 and me.get("walk", 0) != 0 and s and econ().is_base(s):
		step = "Y: " + econ().rejoin_hint(team)
	elif s and me.get("seat", "") == "helm" and not econ().is_base(s):
		var full: bool = not e.is_empty() and e[4] > 0 and e.size() > 10 and e[10] >= e[4]
		var farmer: bool = "mining" in s.types and s.has_family("cargo")
		if not station.is_empty():
			step = "AT %s: Y to trade and take contracts" % station[0]
		elif is_docked:
			step = "DOCKED: cargo unloads, guns rearm, parts are rebuilt.  Y: print ships"
		elif farmer and full:
			step = "HOLD FULL: fly home and dock at your Outpost"
			to_home = true
		elif farmer:
			step = "MINE: point the nose at an asteroid within %d m (N: miners on/off)" % int(EconDefs.MINING_RANGE)
		elif not e.is_empty() and e[6] > 0 and e[5] == 0:
			step = "OUT OF AMMO: dock at your Outpost to rearm"
			to_home = true
		else:
			step = "Guard your farmers, or raid: find the enemy Outpost (M: map) and break its vault"
	var vs := get_viewport_rect().size
	if step != "" and _kit_line()[0] == "":
		var w := _font.get_string_size(step, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var at := Vector2(vs.x * 0.5 - w * 0.5, 70)
		draw_rect(Rect2(at.x - 10, at.y - 18, w + 20, 26), Color(0.03, 0.04, 0.07, 0.6))
		_text(at, step, WARN if to_home else TEXT, 16)
	# Merchant stations in the system you are in.
	var g = arena.get("galaxy")
	if s and g != null:
		var here: int = g.ship_system(s)
		for st in snap.get("merchants", {}).get("stations", []):
			if int(st[6]) == here and st != station:
				_marker(st[1], "EXCHANGE · buys %s" % Items.label(st[2]), s.global_position.distance_to(st[1]), Color("d8d4c8"))
	if home and s and s != home and is_instance_valid(home) and (g == null or g.ship_system(home) == g.ship_system(s)):
		_marker(home.global_position + Vector3(0, home.radius + 8.0, 0), "HOME OUTPOST · dock",
			s.global_position.distance_to(home.global_position), Clarity.glow(team), to_home)


## The merchant station a ship is docked at (snapshot entry), or [].
var shop_shown := false   # guard: [Y] trade stands in the plate

func _docked_station(s) -> Array:
	if s == null:
		return []
	var g = econ().arena.get("galaxy")
	var here: int = g.ship_system(s) if g != null else -1
	for st in view.snap.get("merchants", {}).get("stations", []):
		if (here < 0 or int(st[6]) == here) and s.global_position.distance_to(st[1]) <= Merchants.DOCK_RANGE:
			return st
	return []


## The camera you look through: the split view's big one when it is on (the
## viewport's own camera then stands somewhere else).
func _view_cam() -> Camera3D:
	var pc = econ().arena.get("controller")
	if pc != null and pc._split_on() and not pc._split._cams.is_empty():
		return pc._split._cams[0]
	return get_viewport().get_camera_3d()


const ROCK_NAME_RANGE := 600.0
var _aim_rock := -1          # the ore rock the nose points at
var _aim_rock_t := 0.0
var _aim_giant := INF        # m to the giant asteroid's ground under a miner's nose

## What the rock ahead is made of, beside the aim: "FERRITE ROCK", or
## "RARE · Neutronium" (the spikes say rare from afar, this says which). A miner
## that points at the giant asteroid reads TOO BIG TO MINE there.
func _draw_rock_name(s: Node3D) -> void:
	rock_named = ""
	if s.target_id != 0 or _point_rock >= 0 or Clarity.fight_now and not Clarity.informed:
		return   # a fight: the target's own labels stand there; or the pointer says what a rock is
	var e := econ()
	var from: Vector3 = s.global_position
	var nose: Vector3 = -s.global_basis.z
	var now := Time.get_ticks_msec() / 1000.0
	if now - _aim_rock_t > 0.15:
		_aim_rock_t = now
		_aim_rock = -1
		var best := ROCK_NAME_RANGE
		var g = e.arena.get("galaxy")
		var here: int = g.ship_system(s) if g != null else -1
		for i in mini(e.rock_info.size(), e.arena.rocks.size()):
			var info: Dictionary = e.rock_info[i]
			if float(info.amount) <= 0.5 or int(info.get("system", here)) != here:
				continue
			var to: Vector3 = e.arena.rocks[i][0] - from
			var along := to.dot(nose)
			if along <= 0.0 or along > best:
				continue
			# Far rocks are small on screen: a little help beyond their edge.
			if (to - nose * along).length() < float(e.arena.rocks[i][1]) + along * 0.02:
				best = along
				_aim_rock = i
		_aim_giant = INF
		if g != null and "mining" in s.types:      # a miner's nose on the giant asteroid
			var sys: Dictionary = g.system(here)
			_aim_giant = GiantAsteroid.ahead(sys, from - (sys.get("offset", Vector3.ZERO) as Vector3), nose, ROCK_NAME_RANGE)
	var words := ""
	var at := from + nose * minf(_aim_giant, ROCK_NAME_RANGE)
	var d := _aim_giant
	if _aim_rock >= 0 and _aim_rock < e.rock_info.size():
		var m := str(e.rock_info[_aim_rock].material)
		var pure := EconDefs.is_pure(e.rock_info[_aim_rock])
		var rare := Items.is_rare(m)
		var to: Vector3 = e.arena.rocks[_aim_rock][0]
		var off := maxf(from.distance_to(to) - float(e.arena.rocks[_aim_rock][1]), 0.0)
		if off < d and (rare or EconDefs.MATERIALS.has(m)):   # a rock before it is what you mine
			at = to
			d = off
			words = ("RARE · %s" if rare else "Pure %s rock" if pure else "%s rock") % Items.label(m) + "  " + Clarity.metres(d)
	if words == "":
		if _aim_giant == INF:
			return
		words = "TOO BIG TO MINE"      # how far it is stands on its own plate
	var cam := _view_cam()
	if cam == null or cam.is_position_behind(at):
		return
	var w := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	# Beside the aim, on a side where no star or world lies behind the name
	# (clarity: a plain name must not lie on another body). It stays there as
	# long as it can, so it does not hop.
	var aim := cam.unproject_position(from + nose * maxf(from.distance_to(at), 1.0))
	var spots := [Vector2(64, -36), Vector2(-64 - w, -36), Vector2(64, 30), Vector2(-64 - w, 30), Vector2(-w * 0.5, -80)]
	# Nor under a line of the HUD (a miner filmed, 29 Dec: the print's progress
	# lay over "Ferrite").
	var discs := _body_discs(cam)
	var blocks: Array = Clarity.all_blocks().filter(func(b: Rect2) -> bool: return b != _rock_box)
	var free := func(k: int) -> bool:
		var r := Rect2(aim + spots[k] + Vector2(-6, -16), Vector2(w + 12, 22))
		return not blocks.any(func(b: Rect2) -> bool: return b.intersects(r)) and not discs.any(func(d): return Galaxy.disc_hits(d, r))
	if not free.call(_rock_name_spot):
		for k in spots.size():
			if free.call(k):
				_rock_name_spot = k
				break
	var p: Vector2 = aim + spots[_rock_name_spot]
	var box := Rect2(p + Vector2(-6, -16), Vector2(w + 12, 22))
	_rock_box = box
	rock_named = words
	Clarity.add_block(box)   # region labels step clear
	draw_rect(box, Color(0.03, 0.04, 0.07, 0.75))
	_text(p, words, TEXT, 15)
	rock_where = [at, Engine.get_process_frames()]


var _rock_name_spot := 0
## Where the rock is that stands named with its distance, and in which frame: a
## lesson's marker on it says neither again.
static var rock_where := [Vector3.INF, -10]
var _rock_box := Rect2()
var rock_named := ""   # guard: the words drawn this frame

## Stars and worlds on screen, as boxes round their discs.
func _body_discs(cam: Camera3D) -> Array[Rect2]:
	var g = econ().arena.get("galaxy")
	if g == null or g.phenomena == null:
		return []
	var pc = econ().arena.controller
	var out: Array[Rect2] = g._star_discs(cam, pc._split if pc != null and pc._split_on() else null)
	var sy: Dictionary = g.system(g.view_system)
	for pl in sy.planets:
		var c: Vector3 = sy.offset + GalaxyGen.planet_pos(pl, g.phenomena.clock())
		if cam.is_position_behind(c):
			continue
		var at := cam.unproject_position(c)
		var edge := cam.unproject_position(c + cam.global_basis.y * float(pl[1]))
		var px := at.distance_to(edge)
		out.append(Rect2(at - Vector2(px, px), Vector2(px, px) * 2.0))
	return out


## A world marker: diamond + label + distance on screen; an arrow on a ring
## around the crosshair when it is behind you or off screen.
func _marker(world: Vector3, label: String, dist: float, col: Color, strong := false) -> void:
	# A map (M) has its own labels: world markers over it were unreadable
	# text-over-text (tutorial thread, system map at 1280x720).
	if Clarity.map_open:   # set by galaxy_hud for both maps
		return
	var cam := _view_cam()
	if cam == null:
		return
	var vs := get_viewport_rect().size
	var margin := 40.0
	var behind := cam.is_position_behind(world)
	var p := cam.unproject_position(world)
	var txt := "%s  %s" % [label, Clarity.metres(dist)]
	var a := 1.0 if strong else 0.8
	if not behind and Rect2(Vector2(margin, margin), vs - Vector2(margin, margin) * 2.0).has_point(p):
		var r := 9.0
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)]), Color(col, 0.35 * a))
		draw_polyline(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0), p + Vector2(0, -r)]), Color(col, a), 2.0)
		_text(p + Vector2(14, 5), txt, Color(col, a), 14)
		return
	# Off screen: an arrow on a ring around the crosshair pointing the way
	# (a ring, not the screen edge, so it never lands on HUD panels).
	var c := vs * 0.5
	var d := p - c
	if behind:
		d = -d
	if d.length() < 1.0:
		d = Vector2(0, 1)
	d = d.normalized()
	var ring := vs.y * 0.30
	var e := c + d * ring
	var n := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([e + d * 14.0, e - d * 6.0 + n * 10.0, e - d * 6.0 - n * 10.0]), Color(col, a))
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	# Label on the inner side of the arrow, clear of it.
	var tp := e - d * (22.0 + tw * 0.5 * absf(d.x) + 8.0 * absf(d.y)) + Vector2(-tw * 0.5, 5)
	_text(tp, txt, Color(col, a), 13)


func _text(at: Vector2, s: String, col := TEXT, size := 16) -> float:
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## The same with keys in square brackets drawn as caps.
func _caps(at: Vector2, line: String, col := TEXT, size := 13) -> float:
	var x := at.x
	for r: Array in econ().arena.controller.cap_runs(line):
		var tw := _font.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if r[1]:
			draw_rect(Rect2(x + 1.0, at.y - _font.get_ascent(size) - 1.0, tw + 10.0, _font.get_height(size) + 1.0), Color(1, 1, 1, 0.8), false, 1.5)
			Clarity.key_string(self, _font, Vector2(x + 6.0, at.y), r[0], size, TEXT)
			x += tw + 14.0
		else:
			x += _text(Vector2(x, at.y), r[0], col, size)
	return x - at.x


## A card you call up: its title, then its lines, in the middle under the aim
## (the left side is full while Tab is held).
func _card(lines: Array) -> void:
	if lines.is_empty():
		return
	var w: float = lines.map(func(l): return _font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x).max() + 24.0
	var vs := get_viewport_rect().size
	var r := Rect2(floorf((vs.x - w) * 0.5), floorf(vs.y * 0.54), w, 12 + lines.size() * 19)
	draw_rect(r, Color(0.03, 0.04, 0.07, 0.92))
	draw_rect(r, Color(1, 1, 1, 0.35), false, 1.0)
	Clarity.add_block(r)
	for k in lines.size():
		_text(r.position + Vector2(12, 20 + k * 19), lines[k], TEXT if k == 0 else DIM, 14 if k == 0 else 13)


## One row of material counts; returns the x after it.
func _row(x: float, y: float, label: String, ref: Dictionary, raw: Dictionary) -> float:
	x += _text(Vector2(x, y), label, DIM, 14) + 10
	for m in EconDefs.SLICE:
		_icon(Vector2(x + 7, y - 5), m, 13)
		x += 18 + _text(Vector2(x + 18, y), Items.num(ref.get(m, 0.0)))
		x += 14
	var any_raw := false
	for m in EconDefs.SLICE:
		if raw.get(m, 0.0) >= 1.0:
			any_raw = true
	if any_raw:
		x += _text(Vector2(x, y), "raw", DIM, 13) + 6
		for m in EconDefs.SLICE:
			if raw.get(m, 0.0) >= 1.0:
				_icon(Vector2(x + 6, y - 5), m, 11, true)
				x += 16 + _text(Vector2(x + 16, y), Items.num(raw[m]), DIM, 14) + 10
	return x


func _draw() -> void:
	job_said = []
	var snap: Dictionary = view.snap
	if not snap.has("ships"):   # a joined game hears single parts of it before the first whole one
		return
	var me := _me()
	if me.is_empty():
		return
	var team: int = me.team
	var ships: Dictionary = snap.ships
	# Team storage = cargo of the team's bases.
	var ref := {}
	var raw := {}
	var cap := 0.0
	var sq_used := 0
	for id in ships:
		var s = econ().arena.ships.get(id)
		if s and s.team == team and econ().is_base(s):
			var e: Array = ships[id]
			EconDefs.add_to(ref, {"ferrite": e[2], "volatiles": e[3]})
			EconDefs.add_to(raw, {"ferrite": e[0], "volatiles": e[1]})
			cap += e[4]
			sq_used += e[10] if e.size() > 10 else 0
	# Top left, above the sensor globe, at most 430 px wide so it never
	# reaches your ship's title on the right (clarity layout pass).
	var y := 20.0
	var x := 22.0
	var rows := 2
	var sid: int = me.get("ship", 0)
	if sid == 0:
		sid = me.get("walk", 0)
	var mine_e: Array = ships.get(sid, [])
	if not mine_e.is_empty():
		rows = 3
	var docked = econ().arena.ships.get(sid)
	if docked != null and econ().is_base(docked):   # inside your base: its cargo IS the team store
		docked = null
		mine_e = []
		rows = 2
	var is_docked: bool = docked != null and econ().docked_base(docked) != null
	# A gun ship's rounds take a row of their own: the cargo boxes hang into
	# the right end of it.
	var armed: bool = docked != null and Array(docked.types).any(func(t): return Supply.ammo_kind(t) != "")
	if armed and rows == 3:
		rows = 4
	# At an Exchange: the ship bar's line names it with its key ("AT VASNI EXCHANGE · [Y] trade"),
	# so the plate does not say it again (vision, 29 Dec). Only a dock's line hides that one.
	var at_shop: bool = docked != null and not _docked_station(docked).is_empty()
	var shop: bool = at_shop and is_docked
	if is_docked:
		rows += 1 if Economy.load_words(mine_e[13] if mine_e.size() > 13 else []).is_empty() else 2
	var made: PackedStringArray = FabGear.dock_words(mine_e[16], mine_e[17]) if is_docked and mine_e.size() > 17 else PackedStringArray()
	rows += made.size()
	var war: Array = WarheadDock.lines(docked, str(me.get("seat", "")), snap.get("war", {}), ref) if is_docked else []
	rows += war.size()
	var war_card: Array = WarheadDock.card(docked, str(me.get("seat", "")), snap.get("war", {})) if is_docked else []
	# Calm flight: one compact line (G's "focus on play"). The full block
	# shows at a yard, with cargo aboard, with the shipyard panel or map
	# open, or while Alt is held (clarity HUD pass, v1).
	var cargo := 0.0
	if not mine_e.is_empty():
		cargo = float(mine_e[0]) + float(mine_e[1]) + float(mine_e[2]) + float(mine_e[3])
	var mr = econ().arena.get("match_rules")
	var gh = mr.get("_hud") if mr != null else null
	var map_open: bool = gh != null and gh.get("map_mode") != null and int(gh.map_mode) != 0
	# G 2026-12-09: store, cargo and fuel show on Tab, unobtrusive (and in
	# the places where they matter: at a yard, the shipyard panel, the map).
	# Money by itself (home_market.gd) shows to whoever stands at home, too.
	var income: Array = snap.get("home", {}).get(team, [])
	var my_id := multiplayer.get_unique_id()
	var at_home: bool = not income.is_empty() and my_id in income[1]
	var full: bool = is_docked or at_shop or _panel.visible or map_open or Clarity.informed or at_home
	# The yard has its own store line and print queue: this block would only
	# show half cut behind it (vision 2026-12-23).
	if _yard.visible or _post.visible:
		Clarity.top_reserved = 0.0
		_draw_notices()
		return
	var kit := _kit_line()
	if kit[0] != "" and not map_open:   # also in calm flight, when the block below is one line
		_draw_kit_line(kit)
	if not map_open and not _panel.visible and docked != null and me.get("seat", "") == "helm":
		_draw_rock_name(docked)
	calm_dock = false
	if not full:
		Clarity.top_reserved = 0.0
		_draw_jobs_and_notices(snap, team)
		return
	var waits := waiting_words(snap, team)
	# In a fight at your base only the first line, and what is wrong (vision,
	# 24 Dec): the rest with Tab, and back when the fight is over.
	brief = (Clarity.fight_now or docked != null and ShipSystems.in_fight(docked, econ().arena)) and not (Clarity.informed or map_open or _panel.visible)
	if brief:
		income = []
		war = []
		war_card = []
		is_docked = false
		shop = false
		at_shop = false
		if not snap.get("lost_income", {}).has(team):
			waits = ""
		mine_e = []
		rows = 1
	# Start money that waits is no news in a fight, nor to the dead while theirs goes on (vision, 29 Dec).
	if Clarity.fight_seen and not (map_open or _panel.visible) and not snap.get("lost_income", {}).has(team):
		waits = ""
	# In peace two lines at the dock, the rest when it matters (vision, 29 Dec: six
	# lines from the first second, and none of them asked for anything).
	calm_dock = not (brief or Clarity.informed or map_open or _panel.visible or econ().arena.controller.in_lesson())
	if calm_dock:
		_draw_calm({"x": x, "me": me, "ref": ref, "raw": raw, "waits": waits, "lost": snap.get("lost_income", {}).has(team),
			"full": sq_used >= int(cap), "fill": "%d of %d full" % [sq_used, int(cap)], "scrip": float(snap.get("merchants", {}).get("scrip", {}).get(team, 0.0)),
			"e": mine_e, "ship": docked, "armed": armed, "shop": shop, "at_shop": at_shop, "docked": is_docked, "made": made, "war": war, "war_card": war_card})
		_draw_jobs_and_notices(snap, team)
		return
	# In a fight what comes in at home, or waits there, is no news: two rows less, so
	# the clock's row keeps clear of INCOMING (shape guard). For the whole fight: the
	# globe stands under these rows and would hop with every shot.
	if Clarity.incoming_now.has_area() or Clarity.incoming_keep.has_area():
		income = []
		if Clarity.informed or not snap.get("lost_income", {}).has(team):   # (income going to waste stays on the short plate; with TAB the amber count says it)
			waits = ""
	if not income.is_empty():
		rows += 1   # Scrip gets a row of its own
	if waits != "":
		rows += 1
	if Clarity.modal_rect.intersects(Rect2(x - 12, 4, STORE_W, 8 + rows * 19)):
		# The open panel shows the store itself; half a plate beside it reads as broken.
		Clarity.top_reserved = 0.0
		_draw_jobs_and_notices(snap, team)
		return
	if map_open and x - 12 + STORE_W > gh.map_left_edge(get_viewport_rect().size):
		# The same beside an open map; the globe under it keeps its place.
		Clarity.top_reserved = 12.0 + rows * 19.0
		_draw_jobs_and_notices(snap, team)
		return
	draw_rect(Rect2(x - 12, 4, STORE_W, 8 + rows * 19), Color(0.03, 0.04, 0.07, 0.7))
	Clarity.add_block(Rect2(x - 12, 4, STORE_W, 8 + rows * 19))   # world labels step clear (QA r13)
	Clarity.store_plate = Rect2(global_position + Vector2(x - 12, 4), Vector2(STORE_W, 8 + rows * 19))
	Clarity.store_frame = Engine.get_process_frames()
	Clarity.top_reserved = 12.0 + rows * 19.0
	# Amber only while there is something to do about it now (vision, 28 Dec: two
	# amber lines stood there from the first second and nothing was wrong). A full
	# store is a loss only once income goes to waste.
	var lost: bool = snap.get("lost_income", {}).has(team)
	# Raw goods in the store push the words after them on (24 Dec: one lay over the other).
	var xe := maxf(x + 250.0, _row(x, y, "TEAM STORE", ref, raw))
	var fill := "%d of %d %sfull" % [sq_used, int(cap), "squares " if Clarity.informed and xe < x + 260.0 else ""]
	xe += _text(Vector2(xe, y), fill, WARN if lost else DIM, 13) + 14.0
	xe = maxf(xe, x + 336.0)
	var scrip: float = float(snap.get("merchants", {}).get("scrip", {}).get(team, 0.0))
	if not income.is_empty():
		y += 19
		_scrip_icon(Vector2(x + 6, y - 5), 12)
		var names: Array = (income[1] as Array).map(func(p): return "you" if p == my_id else str(Net.players.get(p, Net.NAMELESS)))
		var xm := x + 18.0 + _text(Vector2(x + 18, y), scrip_text(scrip, true), TEXT, 14) + 14.0
		var iw := income_words(float(income[0]), names, HomeMarket.HOME_PER_MIN, x - 12 + STORE_W - 10.0 - xm, _font)
		_text(Vector2(xm, y), iw[0], WARN if iw[1] else DIM, 13)
	elif econ().arena.get("galaxy") != null:
		_scrip_icon(Vector2(xe + 6, y - 5), 12)
		_text(Vector2(xe + 16, y), scrip_text(scrip, Clarity.informed), TEXT, 14)
	else:
		_text(Vector2(xe, y), "Y shipyard", DIM, 13)
	if waits != "":
		y += 19
		_text(Vector2(x, y), waits, WARN if lost else DIM, 13)
		inks_now["waits"] = lost
	# My ship's cargo, magazines and miners.
	if not mine_e.is_empty():
		var e: Array = mine_e
		y += 19
		var ship = econ().arena.ships.get(sid)
		if e[4] > 0 and ship != null and Storage.current != null:
			# The boxes say what is aboard and how much: no second row of numbers.
			var rooms := hold_rooms(Storage.current.squares(ship, Storage.current.view(sid)))
			_text(Vector2(x, y), "SHIP CARGO", DIM, 14)
			var xw := _hold(Vector2(x + 96, y - 12), rooms)
			_text(Vector2(xw + 8.0, y), free_rooms_words(rooms), TEXT if rooms.all(func(r): return r.kind != "") else DIM, 13)
		else:
			_row(x, y, "SHIP CARGO", {"ferrite": e[2], "volatiles": e[3]}, {"ferrite": e[0], "volatiles": e[1]})
		y += 19
		var xs := x
		if e[6] > 0:
			xs += _text(Vector2(xs, y), "AMMO %d/%d" % [e[5], e[6]], WARN if e[5] == 0 else DIM, 13) + 14
		var s = econ().arena.ships.get(sid)
		var loading: Array = Economy.load_words(e[13] if e.size() > 13 else []) if is_docked else []
		if e.size() > 12:
			# Spare rounds in the hold. Amber only for a gun kind that could have
			# spares and has none (vision 23 Dec); a miner's hold is for ore.
			var kinds: Array = Array(s.types).map(func(t): return Supply.ammo_kind(t)) if s else []
			var want: Dictionary = econ().spares_for(s) if s else {}
			for r in [[11, "shell", "shells"], [12, "rocket", "missiles"]]:
				if e[r[0]] >= 1.0 and not loading.is_empty():
					continue   # the bill below counts them
				elif e[r[0]] >= 1.0:
					xs += _text(Vector2(xs, y), "%d spare %s" % [int(e[r[0]]), r[2]], DIM, 13) + 14
				elif float(want.get(r[1], 0.0)) >= 1.0:
					xs += _text(Vector2(xs, y), "NO SPARE %s" % r[2].to_upper(), WARN if is_docked else DIM, 13) + 14
				elif r[1] in kinds:
					xs += _text(Vector2(xs, y), "no spare %s%s" % [r[2], ": hold kept for ore" if "mining" in s.types else ""], DIM, 13) + 14
		if armed:
			y += 19
			xs = x
		if econ().arena.get("galaxy") != null and e.size() > 9:
			var jumps := int(e[9])
			var filled: Array = e[19] if is_docked and e.size() > 19 else []
			if jumps > 0 or not _slow_jump(s):
				var at_gate: bool = jumps <= 0 and s != null and _at_gate(s)
				var lack: float = econ()._jump_cost(s) - float(ref.get("volatiles", 0.0)) if is_docked and s != null and jumps < EconDefs.START_JUMPS else 0.0
				if lack > 0.0:
					xs += _text(Vector2(xs, y), unfilled_words(jumps, lack), WARN, 13) + 14
				elif filled.is_empty():
					xs += _text(Vector2(xs, y), fuel_words(jumps), WARN if at_gate else DIM, 13) + 14
				else:   # what the dock was paid for it, like the spare rounds
					xs += _text(Vector2(xs, y), filled_words(jumps), DIM, 13) + 6
					_kind_icon(Vector2(xs + 6, y - 5), "volatiles", 12.0, self)
					xs += 16 + _text(Vector2(xs + 16, y), Items.num(filled[1]), DIM, 13) + 14
				inks_now["fuel"] = at_gate
		if s and "mining" in s.types:
			_text(Vector2(xs, y), "MINING %s" % ("OFF" if e[7] else "ON"), DIM, 13)
		shop_shown = shop
		if is_docked:
			_caps(Vector2(x, y + 19), "[Y] trade" if shop else "[Y] %s" % ("add to this post" if _post.post() != null else "shipyard"), DIM, 13)
			var words: Array = loading
			if not words.is_empty():
				var xl := x + _text(Vector2(x, y + 38), words[0], WARN if words[2] else DIM, 13) + 12
				for m in words[1]:
					_icon(Vector2(xl, y + 33), m, 10.0)
					xl += 9 + _text(Vector2(xl + 9, y + 38), "%d" % roundi(words[1][m]), TEXT, 13) + 12
				y += 19
			for l in made:
				_text(Vector2(x, y + 38), l, DIM, 13)
				y += 19
			for l in war:
				var xw := x + _caps(Vector2(x, y + 38), l[0], WARN if l[2] else (TEXT if not l[1].is_empty() else DIM), 13) + 12
				for m in l[1]:
					_icon(Vector2(xw, y + 33), m, 10.0)
					xw += 9 + _text(Vector2(xw + 9, y + 38), "%d" % roundi(l[1][m]), TEXT, 13) + 12
				if not war_card.is_empty() and not Clarity.informed:
					_caps(Vector2(xw + 6, y + 38), "[HOLD TAB] about it", DIM, 13)
				y += 19
			if Clarity.informed:
				_card(war_card)
	# G (2026-12-09, Q37): no step line in matches ("this game should play too
	# dynamically for that"); only the tutorial scenario guides.
	# While a lesson card is up the card is the guide (and the line would sit
	# on the map titles): only the tutorial's free play gets this line.
	var tut = econ().arena.get("tutorial")
	if bool(Net.settings.get("tutorial", false)) and (tut == null or tut.free_play) and not map_open:
		_draw_guidance(snap, me, sid, mine_e, is_docked)
	_draw_jobs_and_notices(snap, team)


var inks_now := {}   # guard: line -> it is amber
var calm_dock := false     # the plate is down to what matters now
var calm_said: PackedStringArray = []   # guard: what stands on its second line and below


## The store plate at a dock in peace: store and Scrip, below it the way into the
## yard, and to the right of that only what is not as it should be: rounds down to
## half, a tank that is not full, ore aboard. Nothing below moves when one comes.
func _draw_calm(d: Dictionary) -> void:
	calm_said = []
	var x: float = d.x
	var e: Array = d.e
	# On foot aboard a ship the rooms are what matters: it waits for Tab.
	if d.ship != null and str(d.me.get("seat", "")) == "" and not d.lost:
		Clarity.top_reserved = 0.0
		return
	var below := []   # rows of their own: seldom, and each wants something done
	if d.waits != "":
		below.append([d.waits, {}, d.lost])
	inks_now["waits"] = d.lost
	if d.docked and e.size() > 13:
		var bill: Array = Economy.load_words(e[13])
		if not bill.is_empty() and bill[2]:
			below.append(bill)
	for l: String in d.made:
		below.append([l, {}, false])
	below.append_array(d.war)
	var told: bool = econ().arena.controller._pilot_hud.says_docked()   # DOCKED · [Y] shipyard stands in the pilot's own row
	var key_row: bool = d.docked and not told or (d.at_shop or told) and _short_of(d)
	var rows: int = (2 if key_row else 1) + below.size()
	var plate := Rect2(x - 12, 4, STORE_W, 8 + rows * 19)
	draw_rect(plate, Color(0.03, 0.04, 0.07, 0.7))
	Clarity.add_block(plate)
	Clarity.store_plate = Rect2(global_position + plate.position, plate.size)
	Clarity.store_frame = Engine.get_process_frames()
	Clarity.top_reserved = 12.0 + maxi(rows, 2 if told else 1) * 19.0   # at the dock the globe keeps its place when a line comes here
	var y := 20.0
	var xe := _row(x, y, "TEAM STORE", d.ref, d.raw)
	if econ().arena.get("galaxy") != null:
		_scrip_icon(Vector2(xe + 6, y - 5), 12)
		xe += 30.0 + _text(Vector2(xe + 16, y), scrip_text(d.scrip, false), TEXT, 14)
	if d.full:
		_text(Vector2(xe, y), d.fill, WARN if d.lost else DIM, 13)
		calm_said.append(d.fill)
	shop_shown = d.shop
	if key_row:
		y += 19
		var way: String = "[Y] trade" if d.shop else "[Y] %s" % ("add to this post" if _post.post() != null else "shipyard")
		var xs := x
		if d.docked and not told:
			_caps(Vector2(x, y), way, DIM, 13)
			calm_said.append(way)
			xs += 120.0 if not way.ends_with("post") else 160.0
		var s: Node = d.ship
		if not e.is_empty() and s != null:
			if d.armed and e[6] > 0 and e[5] * 2 <= e[6]:
				var t := "AMMO %d/%d" % [e[5], e[6]]
				xs += _text(Vector2(xs, y), t, WARN if e[5] == 0 else TEXT, 13) + 14
				calm_said.append(t)
			if econ().arena.get("galaxy") != null and e.size() > 9 and e[9] < EconDefs.START_JUMPS and not _slow_jump(s):
				var jumps := int(e[9])   # the tank alone counts
				var gate: bool = jumps <= 0 and _at_gate(s)
				var t := "JUMP TANK EMPTY" if jumps <= 0 else fuel_words(jumps)
				xs += _text(Vector2(xs, y), t, WARN if gate else TEXT, 13) + 14
				inks_now["fuel"] = gate
				calm_said.append(t)
			var cargo := float(e[0]) + float(e[1]) + float(e[2]) + float(e[3])
			if cargo >= 1.0 and e[4] > 0 and Storage.current != null:
				var rooms := hold_rooms(Storage.current.squares(s, Storage.current.view(s.ship_id)))
				_hold(Vector2(xs, y - 12), rooms)
				calm_said.append("CARGO")
	for l: Array in below:
		y += 19
		var xw := x + _caps(Vector2(x, y), l[0], WARN if l[2] else (TEXT if not l[1].is_empty() else DIM), 13) + 12
		for m in l[1]:
			_icon(Vector2(xw, y - 5), m, 10.0)
			xw += 9 + _text(Vector2(xw + 9, y), "%d" % roundi(l[1][m]), TEXT, 13) + 12
		calm_said.append(l[0])
	if not d.war_card.is_empty():
		_caps(Vector2(x + 330.0, y), "[HOLD TAB] about it", DIM, 13)


## Something of the ship's own to say in the calm plate: rounds down to half, a tank
## that is not full, ore aboard. At an Exchange the row stands only for that.
func _short_of(d: Dictionary) -> bool:
	var e: Array = d.e
	if e.is_empty() or d.ship == null:
		return false
	return d.armed and e[6] > 0 and e[5] * 2 <= e[6] \
			or econ().arena.get("galaxy") != null and e.size() > 9 and e[9] < EconDefs.START_JUMPS and not _slow_jump(d.ship) \
			or float(e[0]) + float(e[1]) + float(e[2]) + float(e[3]) >= 1.0 and e[4] > 0 and Storage.current != null


## Near enough to a gate to jump there next: now the missing fuel costs a minute.
func _at_gate(s: Node) -> bool:
	var g = econ().arena.galaxy
	return float(g.nearest_jump(s.global_position, g.ship_system(s))[1]) <= 3000.0


var brief := false   # the plate is down to its first line (guard)
const PRINT_SIZE := 15
## The store plate: its widest row is the cargo boxes (8 of 13 px from x + 335,
## then "+N"), 12 px margin on both sides (audit 23 Dec: they stuck out).
const STORE_W := 12.0 + 335.0 + 8 * 13.0 + 2.0 + 24.0 + 12.0


const READY := " ready at your "   # an addition or a kit is done

## Amber warns: good news (home, a find, a contract done) reads in the plain tone.
static func notice_col(t: String) -> Color:
	return TEXT if t.begins_with("HOME:") or t.begins_with(Economy.UNLOADED) or t.begins_with(Roof.RAIDERS) or t.begins_with("FOUND in") or t.begins_with("CONTRACT DONE") or t.begins_with(GunCut.PILOT_LINE) or t.contains(READY) else WARN


## The one line about what finds no room: income that is lost. Start money that
## only waits is said in the yard alone, where it is spent (vision, 29 Dec: it
## was the first line a newcomer read).
static func waiting_words(snap: Dictionary, team: int) -> String:
	var lost: Dictionary = snap.get("lost_income", {})
	if lost.has(team):
		return "STORE FULL: income is lost until you spend" if lost[team] == "" else "%s FULL: its income is lost until you spend" % Items.label(lost[team]).to_upper()
	return ""


## The line by the keys says it while such a jump charges: once is enough.
static func _slow_jump(s: Node) -> bool:
	return s != null and s.jump_charge > 0.0 and str(s.jump_note).containsn("jump tank empty")


static func filled_words(jumps: int) -> String:
	return "%s loaded for" % fuel_words(jumps)


## At the dock, whose store cannot pay for the rest of the tank.
static func unfilled_words(jumps: int, lack: float) -> String:
	return Economy.unfilled_words(jumps, lack)


## How many jumps the ship has fuel for; without any it still jumps, slowly.
static func fuel_words(jumps: int) -> String:
	if jumps <= 0:
		return "JUMP TANK EMPTY: a jump takes %d s, your dock fills it" % roundi(Defs.JUMP_CHARGE_NO_FUEL)
	return "JUMP FUEL: %d jump%s" % [jumps, "" if jumps == 1 else "s"]   # the dock fills the tank: nothing is free any more


## What comes in by itself, and from whom: ["+145 a minute:  +110 team, +35 Mara
## at home", warning?]. Names while they fit in w px, else how many are home.
static func income_words(team_rate: float, home: Array, each: float, w: float, font: Font) -> Array:
	if team_rate <= 0.0:
		return ["+0 a minute:  your base has no working dock", true]
	var extra := int(each) * home.size()
	var t := "+%d a minute" % (int(team_rate) + extra)
	if home.is_empty():
		return [t, false]
	t += ":  +%d team, +%d " % [int(team_rate), extra]
	var who := "%s at home" % " and ".join(home)
	if home.size() > 2 or font.get_string_size(t + who, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > w:
		who = "for %d at home" % home.size()
	return [t + who, false]


## The coin says it in play; holding Tab adds the word the yard uses.
static func scrip_text(scrip: float, tab: bool) -> String:
	return "%s Scrip" % Items.num(scrip) if tab else Items.num(scrip)


## In a fight a print's progress goes: it lay across the locked target (a raid
## filmed on 25 Dec). It is back when the fight is over, and with Tab. It makes
## room for "2 PIRATES CLOSING" too: that lay half over it and the target window.
static func print_hushed(yard_open: bool) -> bool:
	return (Clarity.fight_now or Clarity.walk_fight or Clarity.suit_fight or not Closing.shown.is_empty()) and not (Clarity.informed or yard_open)


## An order that has not begun and lacks nothing: whose turn it is, as the yard's page says it.
static func queued_words(ship: String, yard: bool, first: bool) -> String:
	return ship + (" waits for a working yard" if not yard else " starts" if first else " comes next")


var calm := CalmSeat.new()   # am I the one with nothing to do?
var job_said: Array[String] = []   # guard: the orders' plates of this frame

func _draw_jobs_and_notices(snap: Dictionary, team: int) -> void:
	# Prints in progress for my team.
	var py := Clarity.under_globe_next  # under the globe and galaxy status
	var jobs: Array = snap.get("jobs", [])
	if "--shot-print" in OS.get_cmdline_user_args():   # dev still: one print under way
		jobs = jobs + [[team, "Carrier Test", 0, false, 16.0, 38.0, true, 19, false]]
	if print_hushed(Clarity.map_open or _panel.visible):
		jobs = []
	var ahead := 0
	for j in jobs:
		if j[0] != team:
			continue
		var label: String
		var key := false   # [Y] helps now, and you are free to press it
		if j[3]:
			continue
		ahead += 1
		var change: Array = j[13] if j.size() > 13 else []   # a change to a ship at the dock (RefitYard)
		if not change.is_empty():
			label = "Change: %s  ·  %s" % [j[1], change[1]] if str(change[1]) != "" else (queued_words("Change: %s" % j[1], true, ahead == 1) if not j[6]
				else "Changing %s  %d %%  ·  %s" % [j[1], int(100.0 * (1.0 - j[4] / maxf(j[5], 0.01))), "%d s left" % ceili(j[4]) if str(j[10]) == "" else "waits for %s" % Items.label(j[10])])
		elif str(j[10] if j.size() > 10 else "") != "" and (j[6] or econ().yard_of(team) != null):
			# The clock stands while the yard has nothing to print with (24 Dec: "6 s left" for two minutes).
			# An order that has not begun names its material as well (28 Dec).
			var gap := float(j[12].get(j[10], 0.0)) if j.size() > 12 else 0.0
			label = "Printing %s  %d %%  ·  waits" % [j[1], int(100.0 * (1.0 - j[4] / maxf(j[5], 0.01)))] if j[6] else "%s waits" % j[1]
			label += " for %s%s" % [Items.num(gap) + " " if gap > 0.0 else "", Items.label(j[10])]
			var offer := HomeMarket.offer_words(str(j[10]), gap, float(snap.get("merchants", {}).get("scrip", {}).get(team, 0.0)), snap.get("home", {}).get(team, []))
			label += offer
			key = offer != "" and calm.idle and not (Clarity.map_open or panel_open())
		elif j[6]:
			label = "Printing %s  %d %%  about %d s of work left, %d parts to go%s" % [j[1], int(100.0 * (1.0 - j[4] / maxf(j[5], 0.01))), ceili(j[4]), j[7], "  (launching)" if j[8] else ""]
		else:
			label = queued_words(str(j[1]), econ().yard_of(team) != null, ahead == 1)
		job_said.append(label)
		# The weight of the other lines about your own side (the Core chip):
		# a dark plate with your team's stripe, light text (QA r16: small grey
		# text was weak for the ship you are waiting for).
		var lw := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, PRINT_SIZE).x
		# Whole on the screen: on foot it stands at the right and ran off the edge at 1280.
		var kw := 32.0 if key else 0.0
		var px := minf(Clarity.under_globe_x, get_viewport_rect().size.x - lw - kw - 22.0)
		var plate := Rect2(px - 6.0, py - PRINT_SIZE - 2.0, lw + kw + 18.0, PRINT_SIZE + 10.0)
		draw_rect(plate, Color(0.02, 0.03, 0.06, 0.78))
		draw_rect(Rect2(plate.position, Vector2(4.0, plate.size.y)), Clarity.glow(team))
		_text(Vector2(px + 4.0, py + 2.0), label, Clarity.glow(team).lerp(Color.WHITE, 0.45) if j[6] else TEXT, PRINT_SIZE)
		if key:
			var cap := Rect2(px + 4.0 + lw + 10.0, plate.position.y + 2.0, 22.0, plate.size.y - 4.0)
			draw_rect(cap, Color(0.02, 0.03, 0.06, 0.9))
			draw_rect(cap, Color.WHITE, false, 1.5)
			Clarity.key_string(self, _font, Vector2(cap.get_center().x - _font.get_string_size("Y", HORIZONTAL_ALIGNMENT_LEFT, -1, PRINT_SIZE).x * 0.5, py + 2.0), "Y", PRINT_SIZE, Color.WHITE)
			job_said[-1] += " [Y]"
		Clarity.add_block(Rect2(global_position + plate.position, plate.size))
		py += plate.size.y + 4.0
	_draw_notices()


## What a rock is, for who points at it with TAB (vision, 28 Dec): a fact, no order.
## Nothing stands there until then (G: information only on pointing).
var rock_said := ""        # guard
var rock_word_box := Rect2()   # its plate; no ore's name lies under it
var _point_rock := -1
const CUT_BY := "cut by a mining laser or a gunner's gun"
const PURE_IS := "comes aboard refined: four times as much fits"   # (vision, 29 Dec)
const ROCK_SEEN := 3000.0  # m: as far as a ship sees others
func _draw_rock_word() -> void:
	rock_said = ""
	rock_word_box = Rect2()
	_point_rock = -1
	var arena: Node = econ().arena
	var ship: Node = arena.ships.get(int(_me().get("ship", 0)))
	var at := get_viewport().get_mouse_position()
	if ship == null or not Clarity.informed or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Clarity.map_open or Clarity.dialog_open() or Clarity.under_hud(Rect2(at - Vector2(2, 2), Vector2(4, 4))):
		return
	var split: Control = arena.controller._split
	var cam: Camera3D = get_viewport().get_camera_3d()
	var local := at
	if arena.controller._split_on():
		cam = split._cams[0]
		local = (at - split._rects[0].position) * (Vector2(split._subs[0].size) / split._rects[0].size)
	if cam == null:
		return
	var from := cam.project_ray_origin(local)
	var to := from + cam.project_ray_normal(local) * (ROCK_SEEN + 200.0)
	var best := -1
	var near := INF
	for i in mini(econ().rock_info.size(), arena.rocks.size()):
		var r: Array = arena.rocks[i]
		var d := from.distance_to(r[0])
		if d < near and ship.global_position.distance_to(r[0]) - float(r[1]) < ROCK_SEEN and Geometry3D.segment_intersects_sphere(from, to, r[0], r[1]).size() > 0:
			best = i
			near = d
	if best < 0:
		return
	_point_rock = best
	if GunCut._ore(econ(), ship, best):
		var info: Dictionary = econ().rock_info[best]
		var m := str(info.material)
		rock_said = "%s · %s" % [EconDefs.rock_holds(info).to_upper(), PURE_IS] if EconDefs.is_pure(info) else ("RARE · " if Items.is_rare(m) else "") + "%s ORE · %s" % [str(EconDefs.ore_info(m).name).to_upper(), CUT_BY]
	else:
		rock_said = "ROCK · no ore in it"
	var w := _font.get_string_size(rock_said, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 20.0
	var box := Rect2(at + Vector2(20.0, -34.0), Vector2(w, 26.0))
	box.position.x = minf(box.position.x, get_viewport_rect().size.x - w - 8.0)
	for _k in 8:
		if not Clarity.under_hud(box):
			break
		box.position.y += 30.0
	rock_word_box = box
	draw_rect(Rect2(box.position - global_position, box.size), Color(0.02, 0.03, 0.06, 0.95))
	draw_rect(Rect2(box.position - global_position, box.size), Color.WHITE, false, 1.5)
	_text(box.position - global_position + Vector2(10.0, 18.0), rock_said, Color.WHITE, 15)


var _home_waits := []   # HOME: lines held back by a fight
func _draw_notices() -> void:
	_draw_rock_word()
	var now := _clock
	_notices = _notices.filter(func(n): return n[1] > now)
	if Clarity.fight_seen:   # good news from home waits for the end of the fight (vision, 29 Dec)
		_home_waits.append_array(_notices.filter(func(n): return str(n[0]).begins_with("HOME:")))
		_notices = _notices.filter(func(n): return not str(n[0]).begins_with("HOME:"))
	elif not _home_waits.is_empty():
		_home_waits.map(func(n): n[1] = now + 6.0)
		_notices.append_array(_home_waits)
		_home_waits = []
	if Clarity.map_open:
		_notice_rects = []
		Clarity.side_notices = []
		return
	if Clarity.fight_now:
		# In a fight one plate stands at the top, by rank: these go there.
		for n in _notices:
			econ().arena.controller._show_notice(str(n[0]))
		_notices = []
	elif not _notices.is_empty() and (econ().arena.controller.plates.core_out or Clarity.informed):
		# While a Core is out or TAB is held small news waits, with what waits for the big plate.
		for n in _notices.filter(func(m): return TopPlates.rank_of(str(m[0])) == TopPlates.NEWS):
			econ().arena.controller._show_notice(str(n[0]))
			_notices.erase(n)
	# They queue at the top, under your own plate and the big notice, never in
	# the middle of the view, where you steer (vision 24 Dec).
	var ny := maxf(60.0, Clarity.top_reserved + 36.0)
	# Over an open panel there is less room: from the top of the screen, and what
	# would run behind the panel waits until it is closed (vision, 24 Dec).
	var modal := PageWarn.over(Clarity.modal_rect)
	if modal.has_area():
		ny = 25.0
	var rects: Array = []
	var vw := get_viewport_rect().size.x
	for ni in _notices.size():
		var n: Array = _notices[ni]
		# Wider than half the screen: two whole lines at its first sentence
		# end (never cut mid-thought), so it fits between the globe and the
		# target window.
		var said: String = str(n[0]) + ("  (%d of them)" % n[2] if n[2] > 1 else "")
		var lines: Array = [said]
		var cut := str(n[0]).find(". ")
		if _font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x > vw * 0.5 and cut > 0:
			lines = [said.substr(0, cut + 1), said.substr(cut + 2)]
		var tw := 0.0
		for l in lines:
			tw = maxf(tw, _font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x)
		# On a plate cut to the text, stepping below other HUD lines, and a
		# HUD block so world labels step clear of it (QA r16: the yard's
		# refusal printed over STAR and LAVA WORLD).
		# Under the big notice, which steps aside for a target window; so do they.
		var big := Clarity.notice_now()
		var mid := big.get_center().x - global_position.x if big.size.x > 0.0 else vw * 0.5
		for w: Rect2 in Clarity.all_blocks():   # target windows, and on foot your ship's own
			if not w in _notice_rects and w.position.y < global_position.y + ny + 60.0 and w.end.y > global_position.y + ny - 19.0 \
					and w.position.x > vw * 0.6 and w.get_center().x > vw * 0.5:
				mid = minf(mid, w.position.x - global_position.x - 18.0 - tw * 0.5)
		var x := mid - tw * 0.5
		if modal.has_area():   # the one strip above it has the store bar at its left
			for b: Rect2 in Clarity.all_blocks():
				if not b in _notice_rects and b.position.y < modal.position.y and b.get_center().x < vw * 0.5 and not b.intersects(modal) and b.end.x + 16.0 + tw + 16.0 < vw:
					mid = maxf(mid, b.end.x + 24.0 - global_position.x + tw * 0.5)
			x = mid - tw * 0.5
		var box := Rect2(global_position + Vector2(x - 8.0, ny - 19.0), Vector2(tw + 16.0, 24.0 * lines.size() + 2.0))
		var mine: Rect2 = _notice_rects[ni] if ni < _notice_rects.size() else Rect2()
		for _i in 40:
			if not Clarity.under_hud_but(box, mine) and not Clarity.notice_now().intersects(box):
				break
			box.position.y += 8.0
		# Behind a panel, or in the middle of the view: it waits for room.
		if box.intersects(modal) or box.end.y > get_viewport_rect().size.y * 0.36:
			for w in _notices.slice(ni):
				w[1] += get_process_delta_time()
			break
		ny = box.position.y - global_position.y + 19.0
		draw_rect(Rect2(box.position - global_position, box.size), Color(0.02, 0.03, 0.06, 0.82))
		for l in lines:
			var lw := _font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			_text(Vector2(mid - lw * 0.5, ny), l, notice_col(str(n[0])), 18)
			ny += 24
		Clarity.add_block(box)
		rects.append(box)
		ny += 6
	_notice_rects = rects
	Clarity.side_notices = rects


# --- Shipyard panel ------------------------------------------------------------------

const PANEL_W := 960.0
const PANEL_H := 560.0

func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.custom_minimum_size = Vector2(PANEL_W, PANEL_H)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09)   # solid: nothing shows through
	sb.border_color = Color("5e7b8c")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", sb)
	# Its own layer above every other HUD (like the shipyard).
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	layer.add_child(_panel)
	_panel.add_to_group("mouse_page")
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(PANEL_W - 36.0, PANEL_H - 36.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)


## A label that wraps inside the panel instead of running past its edge.
func _wrap_label(text: String, col := Color.WHITE, size := 15) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", size)
	return l


func _refresh_panel() -> void:
	var vp := get_viewport_rect().size
	_panel.size = Vector2(minf(PANEL_W, vp.x - 40.0), minf(PANEL_H, vp.y - 40.0))
	_panel.position = ((vp - _panel.size) * 0.5).floor()
	for c in _list.get_children():
		c.queue_free()
	var me := _me()
	if me.is_empty():
		return
	var my_ship = econ().arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	var station := _docked_station(my_ship)
	if not station.is_empty():
		_merchant_panel(me, my_ship, station)
		return
	var head := Label.new()
	head.text = "SHIPYARD  (Y closes)\nParts are paid from team storage as the frame grows. Lost ships are not refunded."
	_list.add_child(head)
	var spare := 0
	for id in view.snap.get("parked", []):
		var ps = econ().arena.ships.get(id)
		if ps and ps.team == me.team:
			spare += 1
	var sp := Label.new()
	sp.text = "\nTAKE A SHIP  (spares parked at base: %d, or join a teammate's crew)" % spare
	sp.add_theme_color_override("font_color", DIM)
	_list.add_child(sp)
	var arena: Node = econ().arena
	var ids: Array = arena.ships.keys()
	ids.sort()
	for id in ids:
		var s = arena.ships[id]
		if not s.alive or s.team != me.team or econ().is_base(s):
			continue
		var free_seat := ""
		for seat in s.seats():
			if not arena.seat_taken(id, seat):
				free_seat = seat
				break
		if me.get("ship", 0) == id or me.get("walk", 0) == id:
			continue
		var parked: bool = id in view.snap.get("parked", [])
		if free_seat == "":
			if parked:
				continue
			# Every seat taken: come aboard as crew on foot (G: an extra
			# player is never a downside).
			free_seat = "crew"
		var b := Button.new()
		b.text = ("Take spare %s (pilot)" if parked else ("Join %s as crew on foot (repair, carry, board, scavenge)" if free_seat == "crew" else "Join %s as %s")) % ([s.design.name] if parked else ([s.design.name] if free_seat == "crew" else [s.design.name, DesignLib.SEAT_NAMES.get(free_seat, free_seat)]))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var seat_to := free_seat
		var may := Respawn.change(arena, multiplayer.get_unique_id(), s)
		var why := Respawn.change_word(may)
		if why == "" or may.st == "walk":
			b.text += "" if why == "" else "  ·  " + why
			b.pressed.connect(func(): arena.request_seat.rpc_id(1, id, seat_to))
		else:   # not now: words without a frame
			b.text += "  ·  " + why
			b.flat = true
		_list.add_child(b)
	var paid_title := Label.new()
	paid_title.text = "\nPRINT  (value · time · cost · storage now)  Parts are paid as the frame grows."
	paid_title.add_theme_color_override("font_color", DIM)
	_list.add_child(paid_title)
	for n in DesignLib.names():
		if n == "Outpost":
			continue
		var q: Dictionary = econ().quote(me.team, n)
		var b := Button.new()
		var cost: Dictionary = q.cost
		var state := "ready" if q.full else ("%d ghost parts" % q.ghosts if q.ok else "not enough")
		b.text = "%s  ·  %d  ·  %d s  ·  Ferrite %d  Volatiles %d  ·  %s" % [n, int(q.value), int(q.time), int(cost.get("ferrite", 0)), int(cost.get("volatiles", 0)), state]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = AsDesigned.note_of(DesignLib.get_design(n))
		if not q.ok:
			b.modulate = Color(0.75, 0.75, 0.75)
		b.pressed.connect(func(): econ().ask_print(n))
		_list.add_child(b)
	var jobs: Array = view.snap.get("jobs", [])
	for k in jobs.size():
		var j: Array = jobs[k]
		if j[0] != me.team or j[3]:
			continue
		var idx := k
		if not j[6]:
			var c := Button.new()
			c.text = "Cancel queued %s (nothing built yet)" % j[1]
			c.pressed.connect(func(): econ().cancel_print.rpc_id(1, idx))
			_list.add_child(c)
		elif j[9] and not j[8]:
			var l := Button.new()
			l.text = "Launch %s now: %d unbuilt parts fly as ghosts, filled in at a dock" % [j[1], j[7]]
			l.pressed.connect(func(): econ().launch_print.rpc_id(1, idx))
			_list.add_child(l)

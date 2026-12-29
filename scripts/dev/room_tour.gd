class_name RoomTour
extends Node
## Dev: walks through the ship's rooms and takes one still of each from the
## crew's own view, all in one run (room look rounds):
##   --offline --bots=0 --scenario=1 --test-mode --no-loading --all-parts --calm --my-ship=X
##   --room-tour=PREFIX:reactor,medbay,saw@broken
## A name is a part type; @STATE: off, broken, damaged, fire, breach, air0.
## @shell:23 (any storable kind): that is all the ship has in its hold.
## @out: the bay's drone is started. @battery, @hold-ferrite: in my hands.
## @run: a saw turns. @forming-20: somebody is coming back since 20 s. --tour-film=N: N pictures in a row instead of one.
## @seen: people in the four nearest rooms, no air in the fifth; measures whether they stand out (STANDS OUT PASS). @pair: friend and foe side by side. @foe, @mate: one alone next door, @foe-far: small. @gasp: no air in the nearest.
## --tour-round: as QA stands (vision's rule, 24 Dec): from the first step inside
## and from the middle, looking four ways: eight stills, _d0.._d3 and _m0.._m3.
## --tour-shift=X,Z: metres off the room's middle. --tour-secs=N: wait per room.

const PERF_FRAMES := 12   # the frame time is only worth reading with nothing else running

var arena: Node
var prefix := ""
var rooms: PackedStringArray = []
var wait := 1.6
var film := 0
var cost := 0
var round := false
var shift := Vector3.ZERO


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--room-tour="):
			prefix = a.trim_prefix("--room-tour=").get_slice(":", 0)
			rooms = a.trim_prefix("--room-tour=" + prefix + ":").split(",")
		elif a.begins_with("--tour-secs="):
			wait = float(a.trim_prefix("--tour-secs="))
		elif a == "--tour-round":
			round = true
		elif a.begins_with("--tour-cost="):
			cost = int(a.trim_prefix("--tour-cost="))
		elif a.begins_with("--tour-film="):
			film = int(a.trim_prefix("--tour-film="))
		elif a.begins_with("--tour-shift="):
			var v := a.trim_prefix("--tour-shift=").split(",")
			shift = Vector3(float(v[0]), 0, float(v[1]))
	var tree := get_tree()
	await tree.create_timer(3.0).timeout
	var me: int = multiplayer.get_unique_id()
	var s: Node = arena.ships[arena.crew[me].ship]
	if Array(rooms).any(func(r): return r.ends_with("@lay")):   # with the pilot's own key, from the seat; the film then shows the rack reload in play
		wait = 0.3
		for down in [true, false]:
			var e := InputEventKey.new()
			e.physical_keycode = KEY_C
			e.keycode = KEY_C
			e.pressed = down
			Input.parse_input_event(e)
			await tree.create_timer(0.2).timeout
		print("ROOM TOUR: laid, %d out" % Mines.out_of(arena, s).size())
	arena.request_stand()
	for r in rooms:
		var type := r.get_slice("@", 0)
		var state := r.get_slice("@", 1) if "@" in r else ""
		var i: int = s.types.find(type)
		if i < 0:
			print("ROOM TOUR: no ", type)
			continue
		var undo := _set_state(s, i, state)
		if round:
			await _look_round(s, i, me, "%s%s" % [prefix, r.replace("@", "_").replace(":", "_")])
			if state != "":
				undo.call()
			continue
		var up := Vector3.UP * (ShipInterior.tile_center(s.cells_of(i)[0] + Vector3i.UP).y - ShipInterior.tile_center(s.cells_of(i)[0]).y) if state == "up" else Vector3.ZERO
		arena._put_on_foot(me, s.ship_id, spot(s, i) + up)   # @up: the upper deck of a high part
		arena._sync_crew(arena.crew)
		if state.begins_with("line"):
			_line(s, i, state)
		await tree.create_timer(wait).timeout
		if cost > 0:   # --tour-cost=N: the middle of N frames, walking to and fro; run it alone
			var took := []
			var at: Vector3 = spot(s, i)
			for k in cost:
				arena._put_on_foot(me, s.ship_id, at + Vector3(0.4 * sin(k * 0.3), 0, 0))
				var f0 := Time.get_ticks_usec()
				await tree.process_frame
				took.append((Time.get_ticks_usec() - f0) / 1000.0)
			took.sort()
			print("ROOM TOUR cost %s middle %.1f ms of %d, a quarter each way %.1f to %.1f" % [r, took[cost / 2], cost, took[cost / 4], took[cost * 3 / 4]])
		var t0 := Time.get_ticks_usec()
		for k in PERF_FRAMES:
			await tree.process_frame
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / PERF_FRAMES
		get_viewport().get_texture().get_image().save_png("%s%s.png" % [prefix, r.replace("@", "_").replace(":", "_")])
		if state == "seen":
			await _stands_out(r)
		for k in film:
			if state == "run":
				_set_state(s, i, state)
			await tree.process_frame
			if state == "lay" and k % 30 == 0:
				print("ROOM TOUR film %d: next mine in %.1f s" % [k, Mines.ready_in(s, i)])
			if state == "armed12" and "--tour-spent" in OS.get_cmdline_user_args() and s.seed_part < 0:
				FabGear.set_seedless(s, i, true)   # as after a real one: gone, not fizzled
			get_viewport().get_texture().get_image().save_jpg("%s%s_%03d.jpg" % [prefix, r.replace("@", "_").replace(":", "_"), k])
		print("ROOM TOUR %s draws %d ms %.1f" % [r, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			ms])
		if state != "":
			undo.call()
	if _judged > 0:
		print("STANDS OUT %s (%d figures)" % ["PASS" if _pale == 0 else "FAIL: %d of them" % _pale, _judged])
		print("WORDS %s (%d words)" % ["PASS" if _unnamed == 0 else "FAIL: %d of them" % _unnamed, _words])
	tree.quit(0)


## Vision, 29 Dec: a person is at least 20 grey steps (of 255) from the floor they
## stand on, whatever room they are in. @seen measures it: one picture with the
## figure, one without; its middle grey against the floor under its lower half.
const STAND_OUT := 20.0
var _seen := []   # [figure, the room it stands in]
var _judged := 0
var _pale := 0
var _words := 0
var _unnamed := 0   # an enemy to be seen without a word, or a word over nobody to be seen

func _stands_out(from: String) -> void:
	var cam := get_viewport().get_camera_3d()
	var named := FoeWords.said.filter(func(w): return w[3]).map(func(w): return w[0])
	FoeWords.quiet = true
	for q: Array in _seen:
		var f: Node3D = q[0]
		var at: Vector3 = f.global_position
		if cam.is_position_behind(at):
			continue
		var mid := cam.unproject_position(at)
		var far := cam.unproject_position(at + cam.global_basis.y * f.global_basis.y.length() * 0.8).distance_to(mid)
		var size := get_viewport().get_visible_rect().size
		var pic: Array[Image] = []
		for show in [true, false]:
			f.visible = show
			for k in 3:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			pic.append(get_viewport().get_texture().get_image())
		f.visible = true
		var scale := pic[0].get_width() / size.x
		var on := []
		var under := []
		for y in range(maxi(0, int((mid.y - far) * scale)), mini(pic[0].get_height(), int((mid.y + far) * scale))):
			for x in range(maxi(0, int((mid.x - far) * scale)), mini(pic[0].get_width(), int((mid.x + far) * scale))):
				var a := pic[0].get_pixel(x, y)
				var b := pic[1].get_pixel(x, y)
				if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.06:
					continue
				on.append((a.r * 0.299 + a.g * 0.587 + a.b * 0.114) * 255.0)
				if y > mid.y * scale:
					under.append((b.r * 0.299 + b.g * 0.587 + b.b * 0.114) * 255.0)
		var foe: bool = FoeWords.dolls.any(func(d): return d[0] == f)
		if foe and on.size() >= 300 and not f in named or on.size() < 20 and f in named or not foe and f in named:
			_unnamed += 1
			print("STANDS OUT %s: %s in %s, %d pixels to be seen, word: %s" % [from, q[2], q[1], on.size(), f in named])
		_words += 1 if f in named else 0
		if on.size() < 300 or under.size() < 60:
			continue   # hidden by a wall or a plate
		on.sort()
		under.sort()
		# Its middle grey, or the line round it (the lightest tenth), whichever stands off.
		var floor_grey: float = under[under.size() / 2]
		var gap: float = maxf(absf(on[on.size() / 2] - floor_grey), absf(on[on.size() * 9 / 10] - floor_grey))
		_judged += 1
		if absf(gap) < STAND_OUT:
			_pale += 1
		print("STANDS OUT %s: %s in %s is %.0f, its line %.0f, its floor %.0f, %s" % [from, q[2], q[1], on[on.size() / 2], on[on.size() * 9 / 10], floor_grey, "ok" if absf(gap) >= STAND_OUT else "TOO CLOSE"])
	FoeWords.quiet = false


func _look_round(s: Node, i: int, me: int, name: String) -> void:
	var tree := get_tree()
	if "--tour-spots" in OS.get_cmdline_user_args():   # a person in each of the nine squares of one cell
		for k in 9:
			arena._put_on_foot(me, s.ship_id, ShipInterior.tile_center(s.cells_of(i)[0]) + Vector3(k % 3 - 1, 0, k / 3 - 1) * 0.62)
			arena._sync_crew(arena.crew)
			await tree.create_timer(wait if k == 0 else 0.9).timeout
			get_viewport().get_texture().get_image().save_png("%s_s%d.png" % [name, k])
		return
	var places := [["d", door_step(s, i)], ["m", spot(s, i)]]
	if s.cells_of(i).size() == 1:
		places.remove_at(0)   # one tile: the same place
	for place in places:
		arena._put_on_foot(me, s.ship_id, place[1])
		arena._sync_crew(arena.crew)
		for k in 4:
			arena.controller._walk_yaw = k * PI / 2.0
			await tree.create_timer(wait if k == 0 else 0.9).timeout
			get_viewport().get_texture().get_image().save_png("%s_%s%d.png" % [name, place[0], k])
	arena.controller._walk_yaw = 0.0
	print("ROOM TOUR round ", name)


## The first step inside: the room's tile beside a door, or its middle.
func door_step(s: Node, i: int) -> Vector3:
	var own: Array = s.cells_of(i)
	for c: Vector3i in own:
		for d in [Vector3i(0, 0, 1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, -1)]:
			if not c + d in own and ShipInterior.connected(s, c, c + d):
				return ShipInterior.tile_center(c)
	return spot(s, i)


## The walkable place nearest the room's middle.
func spot(s: Node, i: int) -> Vector3:
	var mid := Vector3.ZERO
	var cs: Array = s.cells_of(i)
	for c: Vector3i in cs:
		mid += Vector3(c)
	mid /= maxf(1.0, cs.size())
	var t := ShipInterior.nearest_walkable(s, Vector3i(roundi(mid.x), roundi(mid.y), roundi(mid.z)))
	return ShipInterior.open_spot(s, t, ShipInterior.tile_center(t)) + shift


## In my hands: a battery, or an armful of a storable kind.
func _hands(what: String) -> void:
	var c: Dictionary = arena.crew[multiplayer.get_unique_id()]
	c["carry"] = 1 if what == "battery" else 0
	if what != "battery":
		c["item"] = {"kind": what, "n": Items.per_hand(what)}


func _set_state(s: Node, i: int, state: String) -> Callable:
	var hp: float = s.hp[i]
	var air: Dictionary = s.air.duplicate()
	if state.begins_with("hold-"):
		_hands(state.trim_prefix("hold-"))
		return func(): arena.crew[multiplayer.get_unique_id()].item = {}
	if state.begins_with("forming-"):   # a crewmate died and comes back here: so many seconds of it have passed in the picture
		var c: Dictionary = arena.crew[multiplayer.get_unique_id()].duplicate(true)
		c.merge({"name": "Tom", "ship": 0, "seat": "", "walk": 0, "dead": 60.0, "cool": 1.0, "pick": s.ship_id, "last_ship": s.ship_id, "carry": 0, "item": {}}, true)
		arena.crew[99] = c
		var fight := func(): s.set_meta("foe_hit_t", Defs.game_time())   # in a fight: the line's own clock runs
		get_tree().physics_frame.connect(fight)
		var was := wait
		wait = float(state.trim_prefix("forming-"))
		return func():
			get_tree().physics_frame.disconnect(fight)
			arena.crew.erase(99)
			wait = was
	if ":" in state:
		var hold: Dictionary = Storage.current.store(s.ship_id)
		var was := hold.duplicate()
		hold.clear()
		hold[state.get_slice(":", 0)] = float(state.get_slice(":", 1))
		return func(): hold.assign(was)
	if state.begins_with("wait-"):   # its next mine or probe is this far on, in per cent, when the picture is taken; "-3" = and so many mines lie out there
		var bits := state.split("-")
		var kind: String = s.types[i]
		var whole: float = Mines.COOLDOWN if kind == "mines" else float(Defs.WEAPONS[Defs.MODULES[kind].weapon].charge)
		s.cooldown[i] = wait + whole * (1.0 - float(bits[1]) / 100.0)
		for k in int(bits[2]) if bits.size() > 2 else 0:
			arena.mine_add(9000 + k, s.global_position + Vector3(300 + 40 * k, 0, 0), Vector3.ZERO, int(s.system), s.team, s.ship_id, 0.0)
		return func(): s.cooldown[i] = 0.0
	if state.begins_with("fab-"):
		var j := Fabricator._state_rw(s, i)
		var was := j.duplicate()
		j.merge({"work": {"kind": "neutronium", "rare": 2, "ferrite": 0, "left": wait + 12.0}, "strange": {"kind": "strange_matter", "rare": 3, "ferrite": 0},
			"ready": {"kind": "neutronium", "out": 3}}[state.trim_prefix("fab-")], true)
		return func(): j.assign(was)
	if state == "fight":   # the lamps of a ship in a fight
		var at_it := func(): s.set_meta("foe_hit_t", Defs.game_time())
		get_tree().physics_frame.connect(at_it)
		return func(): get_tree().physics_frame.disconnect(at_it)
	if state in ["air60", "air45", "air25"]:   # thin air, held there
		var hold := func():
			for c in s.cells_of(i):
				s.air[c] = float(state.trim_prefix("air"))
		get_tree().physics_frame.connect(hold)
		return func():
			get_tree().physics_frame.disconnect(hold)
			s.air = air
	match state:
		"out":        # its drone is out: started as by a person
			print("ROOM TOUR drone started: ", BayDrones.start(arena, s, i), " ", s.house_drones.keys(), " ", BayDrones._off(s, i))
		"battery":
			_hands(state)
		"broken":
			s.set_module_hp(i, 0.0)
		"run":
			s.saws = PackedInt32Array([i, 0, -1]) if s.saws is PackedInt32Array else [i, 0, -1]
		"damaged":
			s.set_module_hp(i, s.max_hp[i] * 0.3)
		"part":            # a gun charged to four tenths when the picture is taken
			s.cooldown[i] = wait + 0.6 * float(Defs.WEAPONS[Defs.MODULES[s.types[i]].weapon].charge)
		"warhead":   # an antimatter warhead in a large launcher
			Warhead.load_one(s, i)
		"refill":     # a bomb ward that stopped a bomb: 60 % of the way back
			s.cooldown[i] = wait + 0.4 * Defs.WARD_RECHARGE
			return func(): s.cooldown[i] = 0.0
		"unloaded", "loaded", "flown":   # the pod bay: no battery, one in it, its pod just gone
			var had: Array = [s.pod_loaded, s.get_meta("pod_left_%d" % i, -INF)]
			s.pod_loaded = state == "loaded"
			s.set_meta("pod_was_%d" % i, s.pod_loaded)
			s.set_meta("pod_left_%d" % i, arena._time if state == "flown" else -INF)
			return func():
				s.pod_loaded = had[0]
				s.set_meta("pod_left_%d" % i, had[1])
		"armed4", "armed12", "armed17":   # a seed that goes off in 16, 8, 3 s
			s.seed_part = i
			s.seed_t = 20.0 - float(state.trim_prefix("armed")) + wait
			return func(): s.seed_part = -1
		"spent":      # a seeder whose seed is gone
			FabGear.set_seedless(s, i, true)
			return func(): FabGear.set_seedless(s, i, false)
		"empty", "full":   # a gun's own store
			var was: float = s.store[i]
			s.store[i] = 0.0 if state == "empty" else s.store_max[i]
			return func(): s.store[i] = was
		"off":
			ShipSystems.ion(s, i, 120.0)
		"fire":
			s.fires[s.cells[i]] = 1.0
		"breach":
			s.breaches[s.cells[i]] = 0.15
		"seen", "pair", "gasp", "foe", "mate", "foe-far", "mate-far":   # in the four nearest rooms: a teammate, a boarder, a hired crewmate and a watch drone of the enemy; a fifth without air
			var rooms_by := {}
			for t: Vector3i in ShipInterior.tiles(s):
				var q: int = ShipInterior.tiles(s)[t][0]
				if t.y == s.cells[i].y and q != i and not ShipInterior.is_structure(s.types[q]) and ShipInterior.walkable(s, t):
					var d := ShipInterior.tile_center(t).distance_to(spot(s, i))
					if not rooms_by.has(q) or d < rooms_by[q][0]:
						rooms_by[q] = [d, t]
			var near := rooms_by.keys()
			if state == "gasp":   # only: no air next door, as long as I look
				near.sort_custom(func(a, b): return rooms_by[a][0] < rooms_by[b][0])
				var t := Timer.new()
				t.wait_time = 0.05
				t.autostart = true
				t.timeout.connect(func():
					for c in s.cells_of(near[0]):
						s.air[c] = 0.0)
				add_child(t)
				return t.queue_free
			near.sort_custom(func(a, b): return rooms_by[a][0] < rooms_by[b][0])
			var figs := []
			if state.get_slice("-", 0) in ["foe", "mate"]:   # one alone next door, "-far": 60 pixels tall
				var ours: bool = state.begins_with("mate")
				var f := RoomArt.crew_figure(s.team if ours else 1 - s.team, "mate" if ours else "human")
				var dk: Node3D = s.interior._deck(s.cells[i].y)
				dk.add_child(f)
				f.position = dk.transform.affine_inverse() * ShipInterior.tile_center(rooms_by[near[1 if near.size() > 1 else 0]][1])
				f.rotation.y = 2.4
				(FoeWords.friends if ours else FoeWords.dolls).append([f, "CREWMATE" if ours else "BOARDER", s.team if ours else 1 - s.team])
				var zoom: float = arena.controller._zoom
				if state.ends_with("far"):
					arena.controller._zoom = zoom * 2.2
				return func():
					arena.controller._zoom = zoom
					f.queue_free()
			if state == "pair":   # a teammate and a boarder side by side in each: who is who, in grey?
				var twos := []
				for k in mini(4, near.size()):
					for e in 2:
						var ours: bool = (e == 0) == (k in [1, 2])
						var kind: String = ["human", "mate", "human", "mate"][k]
						var f := RoomArt.crew_figure(s.team if ours else 1 - s.team, kind)
						var dk: Node3D = s.interior._deck(s.cells[i].y)
						dk.add_child(f)
						f.position = dk.transform.affine_inverse() * (ShipInterior.tile_center(rooms_by[near[k]][1]) + Vector3(e * 1.1 - 0.55, 0, 0.1))
						f.rotation.y = 2.4 + e * 1.2
						twos.append(f)
						if not ours:
							FoeWords.dolls.append([f, "BOARDER", 1 - s.team])
						print("ROOM TOUR pair: ", s.types[near[k]], " ", ["left", "right"][e], " ", "ours" if ours else "theirs")
				return func(): twos.map(func(g): g.queue_free())
			var twos := []
			for k in mini(4, near.size()):
				var f: Node3D = [RoomArt.crew_figure.bind(s.team, "human"), RoomArt.crew_figure.bind(1 - s.team, "human"), RoomArt.crew_figure.bind(s.team, "mate"), WalkerArt.figure.bind(1 - s.team, "watch")][k].call()
				s.interior._deck(rooms_by[near[k]][1].y).add_child(f)
				f.position = s.interior._deck(rooms_by[near[k]][1].y).transform.affine_inverse() * ShipInterior.tile_center(rooms_by[near[k]][1])
				f.rotation.y = 2.4
				figs.append(f)
				if k in [1, 3]:
					FoeWords.dolls.append([f, "WATCH DRONE" if k == 3 else "BOARDER", 1 - s.team])
				_seen.append([f, s.types[near[k]], ["teammate", "boarder", "crewmate", "watch drone"][k]])
				print("ROOM TOUR seen: ", s.types[near[k]])
			var hall := []   # and a boarder in the nearest corridor and in this very room
			for t: Vector3i in ShipInterior.tiles(s):
				if t.y == s.cells[i].y and ShipInterior.is_structure(s.types[ShipInterior.tiles(s)[t][0]]) and ShipInterior.walkable(s, t):
					hall.append(t)
			hall.sort_custom(func(a, b): return ShipInterior.tile_center(a).distance_to(spot(s, i)) < ShipInterior.tile_center(b).distance_to(spot(s, i)))
			for q in [["corridor", ShipInterior.tile_center(hall[0]) if not hall.is_empty() else Vector3.INF], ["own room", spot(s, i) + Vector3(0.75, 0, 0.5)]]:
				if q[1] != Vector3.INF:
					var f := RoomArt.crew_figure(1 - s.team, "human")
					var dk: Node3D = s.interior._deck(s.cells[i].y)
					dk.add_child(f)
					f.position = dk.transform.affine_inverse() * q[1]
					f.rotation.y = 2.4
					figs.append(f)
					FoeWords.dolls.append([f, "BOARDER", 1 - s.team])
					_seen.append([f, q[0], "boarder"])
			if near.size() > 4:
				for c in s.cells_of(near[4]):
					s.air[c] = 0.0
			return func():
				_seen.clear()
				for f in figs:
					f.queue_free()
		"air0":
			for c in s.cells_of(i):
				s.air[c] = 0.0
	return func() -> void:
		s.set_module_hp(i, hp)
		if i < s.ion_t.size():
			s.ion_t[i] = 0.0
		s.fires.erase(s.cells[i])
		s.breaches.erase(s.cells[i])
		s.air = air


## Dev picture: figures side by side in the room, as a person aboard sees them.
func _line(s: Node, i: int, state: String) -> void:
	var into: Node3D = s.interior._deck(s.cells[i].y)
	var from: Vector3 = spot(s, i)
	var row: Array = [["mate", 1.0], ["watch", 3.6], ["mend", 4.75]]
	if state.ends_with("old"):
		row = [["machine", 1.0], ["watch", 3.0], ["mend", 4.3]]
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		c.visible = false
	if state.ends_with("blind"):
		row = []
		var dice := RandomNumberGenerator.new()
		dice.seed = 29
		var key := ""
		for k in 12:
			var small := dice.randf() < 0.5
			key += "crewmate " if small else "player "
			var b := RoomArt.crew_figure(s.team, "mate" if small else "human")
			into.add_child(b)
			b.visible = k > 0   # the first is the player who looks on
			b.position = from + (Vector3([0.0, 0.9, 1.75, 3.7, 4.55][k], 0, 0) if k < 5 else Vector3(-0.5 + 0.86 * (k - 5) - (2.9 if k == 11 else 0.0), 0, 1.25 + (0.75 if k == 11 else 0.0)))   # not behind the ladder
			b.rotation.y = dice.randf() * TAU
			RoomArt.crew_pose(b, ["idle", "walk", "work", "carry"][dice.randi() % 4], 2.0, dice.randf())
		print("BLIND KEY ", key)
	elif state.ends_with("drones"):   # six to count: watch or mending, turned every way
		row = []
		var key := ""
		for k in 6:
			var kind := "watch" if k in [1, 2, 5] else "mend"
			key += kind + " "
			var d := WalkerArt.figure(s.team, kind)
			into.add_child(d)
			d.position = from + (Vector3([1.2, 3.5, 5.3][k], 0, 0.1) if k < 3 else Vector3(0.2 + 1.7 * (k - 3), 0, 1.5))
			d.rotation.y = [0.0, 0.2, 2.6, 1.3, -2.0, -1.2][k]
		print("DRONE KEY ", key)
	elif not state.ends_with("old"):   # what it does: carries, mends, walks, sits, lies
		var k := 0
		for pose: String in ["carry", "work", "walk", "sit", "lie"]:
			var f := RoomArt.crew_figure(Sides.PIRATE if pose == "walk" else s.team, "mate")
			into.add_child(f)
			f.position = from + Vector3(1.0 * k, 0, 1.2)
			f.rotation.y = [2.6, 0.6, -0.9, 2.6, 1.2][k]
			k += 1
			if pose == "lie":
				RoomArt.crew_pose(f, "idle", 0.0, 0.0)
				f.position.x += 0.9
				RoomArt.crew_fall(f, f.position.y - 0.9)
				continue
			RoomArt.crew_pose(f, pose, 3.0, 0.12)
			if pose == "sit":
				f.position.y -= 0.32
			if pose == "carry":
				RoomArt.crew_hold(f, CrewProps.make_stack("cell", 1), "carry")
			if pose == "work":
				RoomArt.crew_hold(f, CrewProps.make_stack("repair_tool", 1), "hand_r")
	for r: Array in row:
		var kind: String = r[0]
		var f: Node3D
		if kind.begins_with("mate"):
			f = RoomArt.crew_figure(s.team, "mate")
			f.rotation.y = 0.0 if kind == "mate_back" else 2.6
		elif kind.begins_with("machine"):
			f = RoomArt.drone_figure(s.team)
			f.rotation.y = 0.0 if kind == "machine_back" else 2.6
		elif kind.begins_with("roll"):
			f = RoomArt.crew_figure(s.team, kind)
			f.rotation.y = 2.4
		else:
			f = WalkerArt.figure(s.team, kind)
			f.rotation.y = 2.4
		into.add_child(f)
		f.position = from + Vector3(float(r[1]), 0, 0)
		if kind.begins_with("mate"):
			RoomArt.crew_pose(f, "idle", 0.0, 0.0)

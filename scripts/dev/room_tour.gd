class_name RoomTour
extends Node
## Dev: walks through the ship's rooms and takes one still of each from the
## crew's own view, all in one run (room look rounds):
##   --offline --bots=0 --scenario=1 --test-mode --no-loading --all-parts --calm --my-ship=X
##   --room-tour=PREFIX:reactor,medbay,saw@broken
## A name is a part type; @STATE: off, broken, damaged, fire, breach, air0.
## @shell:23 (any storable kind): that is all the ship has in its hold.
## @out: the bay's drone is started. @battery, @hold-ferrite: in my hands.
## @run: a saw turns. --tour-film=N: N pictures in a row instead of one.
## --tour-shift=X,Z: metres off the room's middle. --tour-secs=N: wait per room.

const PERF_FRAMES := 12   # the frame time is only worth reading with nothing else running

var arena: Node
var prefix := ""
var rooms: PackedStringArray = []
var wait := 1.6
var film := 0
var shift := Vector3.ZERO


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--room-tour="):
			prefix = a.trim_prefix("--room-tour=").get_slice(":", 0)
			rooms = a.trim_prefix("--room-tour=" + prefix + ":").split(",")
		elif a.begins_with("--tour-secs="):
			wait = float(a.trim_prefix("--tour-secs="))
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
		arena._put_on_foot(me, s.ship_id, spot(s, i))
		arena._sync_crew(arena.crew)
		await tree.create_timer(wait).timeout
		var t0 := Time.get_ticks_usec()
		for k in PERF_FRAMES:
			await tree.process_frame
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / PERF_FRAMES
		get_viewport().get_texture().get_image().save_png("%s%s.png" % [prefix, r.replace("@", "_").replace(":", "_")])
		for k in film:
			if state == "run":
				_set_state(s, i, state)
			await tree.process_frame
			if state == "lay" and k % 30 == 0:
				print("ROOM TOUR film %d: next mine in %.1f s" % [k, Mines.ready_in(s, i)])
			get_viewport().get_texture().get_image().save_jpg("%s%s_%03d.jpg" % [prefix, r.replace("@", "_").replace(":", "_"), k])
		print("ROOM TOUR %s draws %d ms %.1f" % [r, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			ms])
		if state != "":
			undo.call()
	tree.quit(0)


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
	match state:
		"out":        # its drone is out: started as by a person
			BayDrones.start(arena, s, i)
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

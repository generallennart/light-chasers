extends "res://scripts/dev/lock_shots.gd"
## On foot: ONE arrow, to the job most worth doing, by name; it leads out of a
## room without air; NOBODY FLIES and BOARDER DOWN stand when they should; HEALTH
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
	for p in arena.last_input:   # nobody presses a key here: after a minute all would count as away
		arena.last_input[p] = arena._time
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
	var part_only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--foot-size="):
			only = int(a.trim_prefix("--foot-size="))
		elif a.begins_with("--foot-part="):   # one case alone: _way_out
			part_only = a.trim_prefix("--foot-part=")
		elif a.begins_with("--foot-pairs="):
			pairs_at = int(a.trim_prefix("--foot-pairs=").get_slice("/", 0))
			pairs_of = maxi(int(a.get_slice("/", 1)), 1)
	for size: Vector2i in SIZES:
		if only != 0 and size.x != only:
			continue
		_size = size
		get_window().size = size
		await _wait(0.3)
		for part: Callable in [_dead_ends, _do_ends, _weak, _to_bridge, _on_the_floor, _one_name, _wake_no_air, _plate_at_once, _arrows, _over_tip, _way_out, _stays_chosen, _airless_helm, _never_deadly, _way_shut, _fetch_stands, _fetch_rounds, _nobody_flies, _one_order, _two_orders, _one_goal, _shares, _mend_now, _idle_gun, _sits_again, _boarder_down, _boarder_breaks, _ahead, _below, _health_line, _hunted, _rows, _free_gun, _true_ways]:   # the last breaks the ship
			if part_only != "" and not String(part.get_method()) in part_only.split(",") or part_only == "" and part == _dead_ends:
				continue
			if bad == "":
				bad = await part.call()
	print("FOOT GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


## While a gun of the seat can hit somebody only what ends the fight or the ship
## calls its gunner away (MendNow; vision, 29 Dec): each case, and what is none.
func _mend_now() -> String:
	if _size.x != 1280:
		return ""
	arena._put_in_seat(1, _me.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	_foe.set_meta("dev_people", ["helm"])
	var put := func(far: float) -> void:
		_me.global_basis = Basis.IDENTITY
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_foe.velocity = Vector3.ZERO
		_foe.global_position = _me.global_position + Vector3(0, 0, -far)
	var part := func(fams: Array, mine: bool) -> int:
		for i in _me.types.size():
			if Defs.family(_me.types[i]) in fams and (not mine or _me.seat_of[i] == "gun1"):
				return i
		return -1
	put.call(200.0)
	await _wait(1.0)
	put.call(200.0)
	_me.fires.clear()
	_me.breaches.clear()
	_me.oxygen = 100.0
	var bad := ""
	var ask := func(what: String, want: String) -> void:
		MendNow._was.clear()
		var got: String = MendNow.look(arena, _me, "gun1")
		print("[mend] %s: '%s'" % [what, got])
		if bad == "" and got != want:
			bad = "%s: the gunner is called for '%s', not '%s'" % [what, got, want]
	ask.call("nothing broken, a target ahead", "")
	var broken := func(what: String, i: int, want: String) -> void:
		if i < 0:
			print("[mend] no %s aboard" % what)
			return
		var hp: float = _me.hp[i]
		_me.hp[i] = 0.0
		ask.call(what + " broken", want)
		_me.hp[i] = hp
	broken.call("a thruster", part.call(["thruster"], false), "")
	broken.call("a shield, the hull holds", part.call(["shield"], false), "")
	broken.call("my gun", part.call(["cannon", "laser", "rocket"], true), "gun")
	var brain := NearEnd.last_of(_me, "brain")
	if brain >= 0:
		var hp: float = _me.hp[brain]
		_me.hp[brain] = _me.max_hp[brain] * 0.5
		var safe = _me.get_meta("tutorial_safe")
		_me.remove_meta("tutorial_safe")
		NearEnd._memo.clear()
		ask.call("the only bridge at half", "bridge")
		_me.hp[brain] = hp
		_me.set_meta("tutorial_safe", safe)
		NearEnd._memo.clear()
	var tile: Vector3i = ShipInterior.tiles(_me).keys()[0]
	_me.fires[tile] = 1.0
	ask.call("a fire", "fire")
	_me.fires.clear()
	_me.breaches[tile] = 0.0
	ask.call("a breach", "breach")
	_me.breaches.clear()
	_me.oxygen = 10.0
	ask.call("bad air", "air")
	_me.oxygen = 100.0
	# The shield while the hull falls: 5 % lost since a moment ago.
	var sh: int = part.call(["shield"], false)
	if sh >= 0:
		var hp: float = _me.hp[sh]
		_me.hp[sh] = 0.0
		MendNow._was[_me.ship_id] = [[Defs.game_time() - 5.0, _me.rest_fraction() + 0.05]]
		var got: String = MendNow.look(arena, _me, "gun1")
		print("[mend] a shield broken, the hull falls: '%s'" % got)
		if bad == "" and got != "shield":
			bad = "a shield while the hull falls calls for '%s'" % got
		_me.hp[sh] = hp
	# No shot: anything broken is worth it.
	_foe.global_position = _me.global_position + Vector3(0, 0, 9000)
	ask.call("nobody to shoot at", "idle")
	MendNow._was.clear()
	_foe.remove_meta("dev_people")   # else a bot sits down in every helm a person leaves in the parts after this (_hunted)
	return bad


## A room has one name (vision, 24 Dec): the header, your chip and a boarder's in
## the same room say the same, and no room is called like a machine.
func _one_name() -> String:
	var seen := {}
	arena.crew[RAIDER] = {"team": _foe.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var bad := ""
	for t: Vector3i in ShipInterior.tiles(_me):
		var here := ShipInterior.tile_center(t)
		var room: String = ShipInterior.room_here(_me, here)
		if bad != "" or seen.has(room) or not ShipInterior.walkable(_me, t):
			continue
		seen[room] = true
		arena._put_on_foot(1, _me.ship_id, here)
		arena._sync_crew.rpc(arena.crew)
		_raider = here
		ctl._walk_pos = here
		await _wait(0.4)
		var chips := {}
		for e: Dictionary in ctl.ship_bar._crew:
			chips[e.foe] = ctl.ship_bar.short_room(e.where)
		if ctl.walk_hud.room_drawn != room or chips.get(false) != ctl.ship_bar.short_room(room) or chips.get(true) != chips.get(false):
			bad = "one room has several names: header %s, chips %s, room %s" % [ctl.walk_hud.room_drawn, chips, room]
		elif not ShipInterior.is_place(room):
			bad = "the header calls a room %s" % room
	arena.crew.erase(RAIDER)
	arena.avatar_pos.erase(RAIDER)
	_raider = null
	if bad == "" and seen.size() < 4:
		bad = "only %s were walked for their names" % [seen.keys()]
	return bad


## A spot far from the cockpit and everything on `off`.
## Weak: to the medbay until you are well; in a fight an empty helm first; never to what a
## crewmate holds; in the medbay no arrow, the tag says HEALING (vision, 30 Dec).
func _weak() -> String:
	var here := _far_spot()
	var bays: Array = range(_me.types.size()).filter(func(i): return float(Defs.MODULES[_me.types[i]].get("heal", 0.0)) > 0.0)
	if bays.is_empty():
		return "no medbay in the test ship"
	var bay: int = bays[0]
	var in_bay := here
	for t: Vector3i in ShipInterior.tiles(_me):
		if ShipInterior.walkable(_me, t) and arena._medbay_heal_at(_me, ShipInterior.tile_center(t)) > 0.0:
			in_bay = t
	var full: float = _me.hp[bay]
	var was: Vector3 = _foe.global_position
	var out := ""
	for c: Array in [   # what, where, health, all seats held, fight, medbay works, the arrow has, has not
			["well, seats held", here, 1.0, true, false, true, "COCKPIT", "MEDBAY"],
			["weak, no fight, helm empty", here, 0.3, false, false, true, "TO THE MEDBAY: heal", "COCKPIT"],
			["better, not well", here, 0.7, true, false, true, "TO THE MEDBAY: heal", "CREWMATE"],
			["weak, fight, helm empty", here, 0.3, false, true, true, "fly the ship", "MEDBAY"],
			["weak, fight, helm held", here, 0.3, true, true, true, "TO THE MEDBAY: heal", "CREWMATE"],
			["in the medbay", in_bay, 0.3, true, false, true, "", "TO "],
			["weak, medbay broken", here, 0.3, true, false, false, "BROKEN · MEDBAY", "CREWMATE"],
			["well again", here, 1.0, true, false, true, "COCKPIT", "MEDBAY"]]:
		arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(c[1]))
		arena._sync_crew.rpc(arena.crew)
		over._job_at = []
		for k in 50:
			_me.set_meta("dev_people", _me.seats() if c[3] else [])
			_foe.global_position = _me.global_position + Vector3(0, 0, -300.0 if c[4] else -9000.0)
			_me.battle_left = 5.0 if c[4] else 0.0
			_me.set_meta("foe_hit_t", Defs.game_time() if c[4] else -100.0)
			_me.last_hit = Defs.game_time() if c[4] else -100.0
			_me.hp[bay] = full if c[5] else 0.0
			arena.crew[1].hp = Skill.top_hp(arena.crew[1]) * float(c[2])
			await _wait(0.05)
		var said: String = over.job_said
		await _snap("weak_" + str(c[0]).replace(" ", "_").replace(",", ""))
		print("[weak] %s: '%s', the way %.1f m" % [c[0], said, over.way_metres])
		var want: String = "GUN" if c[6] == "COCKPIT" and said.begins_with("TO GUN") and c[3] else c[6]   # a big ship: the nearest seat is a gun
		if out == "" and (said != "" if want == "" else not want in said or c[7] in said):
			out = "%s: the arrow says '%s'" % [c[0], said]
	_me.hp[bay] = full
	arena.crew[1].hp = Skill.top_hp(arena.crew[1])
	_me.remove_meta("dev_people")
	_foe.global_position = was
	return out


## Three moments that said nothing, or sent you to a seat without power (vision, 30 Dec):
## each line is done here as it stands, and it has to work: a battery nothing wants, a
## fire on the only way to the empty cockpit while you are weak, and no battery anywhere.
func _do_ends() -> String:
	# The farthest place on the reactor's own deck: a ladder on the way leaves only the deck's name.
	var core: Vector3i = _me.cells[range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "reactor")[0]]
	var helm_at := ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm"))
	var on_deck: Array = ShipInterior.tiles(_me).keys().filter(func(q): return q.y == core.y and ShipInterior.walkable(_me, q) and ShipInterior.can_stand(_me, ShipInterior.tile_center(q)))
	on_deck.sort_custom(func(a, b): return ShipInterior.tile_center(a).distance_squared_to(helm_at) > ShipInterior.tile_center(b).distance_squared_to(helm_at))
	var here: Vector3i = on_deck[0]
	var use := Keybinds.key("use")
	var fix := Keybinds.key("fix")
	var was: Vector3 = _foe.global_position
	var hp: PackedFloat32Array = _me.hp.duplicate()
	var full: PackedFloat32Array = _me.store_max.duplicate()
	var fight := [false]
	var held := [true]
	var fill := [true]
	var out := ""
	var step := func(secs: float) -> void:
		for k in ceili(secs / 0.05):
			_me.set_meta("dev_people", _me.seats() if held[0] else [])
			_foe.global_position = _me.global_position + Vector3(0, 0, -300.0 if fight[0] else -9000.0)
			_me.battle_left = 5.0 if fight[0] else 0.0
			if fill[0]:   # nothing is used while you walk
				_me.store = full.duplicate()
			_me.set_meta("foe_hit_t", Defs.game_time() if fight[0] else -100.0)
			_me.last_hit = Defs.game_time() if fight[0] else -100.0
			await _wait(0.05)
	var stand := func(at: Vector3) -> void:
		arena._put_on_foot(1, _me.ship_id, at)
		arena._sync_crew.rpc(arena.crew)
		over._job_at = []
	var end_of_way := func() -> Vector3:
		var w := WayLine.look(_me, ctl._walk_pos, over.pointed, over.pointed_part, Time.get_ticks_usec() / 1.0e6 + 5000.0, over._bars(_me, over.pointed))
		return w[-1] if w.size() > 1 else ctl._walk_pos
	ctl.bot_drive = true
	# 1. A battery nothing wants: back into the reactor.
	if "pod" in _me.types:
		_me.load_pods()
	_me.store = full.duplicate()
	_me.fires.clear()
	_me.reactor_store = 1.5
	stand.call(ShipInterior.tile_center(here))
	arena.crew[1].carry = 1
	arena._sync_crew.rpc(arena.crew)
	await step.call(1.5)
	var row: String = ShipInterior.use_action(_me, ctl._walk_pos, arena.crew[1], arena.crew, 1).get("text", "")
	print("[ends] still wanting: %s" % [range(_me.types.size()).filter(func(i): return _me.cell_sink_wants(i)).map(func(i): return [_me.types[i], _me.cells[i], over._can_reach(_me, i, {}), _me.store[i], _me.store_max[i]])])
	print("[ends] battery, nothing wants it: arrow '%s', row '%s'" % [over.job_said, row])
	await _snap("ends_1_battery")
	if not "put it back" in over.job_said or not "NOTHING NEEDS A BATTERY" in row:
		out = "a battery nothing wants: '%s', '%s'" % [over.job_said, row]
	stand.call(end_of_way.call())
	arena.crew[1].carry = 1
	await step.call(0.8)
	await _snap("ends_1_at_reactor")
	var pool: float = _me.reactor_store
	print("[ends] at the end of the way: '%s'" % over.job_said)
	ctl._use_first = true   # a tap
	ctl.bot_keys[use] = true
	await step.call(0.4)
	ctl.bot_keys.erase(use)
	await step.call(0.3)
	print("[ends] carries %d, the reactor had %.1f, has %.1f" % [arena.crew[1].carry, pool, _me.reactor_store])
	if out == "" and (int(arena.crew[1].carry) != 0 or _me.reactor_store < pool + 0.9):
		out = "the battery did not go back"
	fill[0] = false
	# ... in a fight it is kept, for the part that empties next.
	fight[0] = true
	stand.call(ShipInterior.tile_center(here))
	arena.crew[1].carry = 1
	await step.call(1.0)
	await _snap("ends_1_fight")
	print("[ends] in a fight: '%s'" % over.job_said)
	if out == "" and not "needs a battery next" in over.job_said and over.job_said != "PLUG IN HERE" and not "DECK" in over.job_said:   # (a gun has fired: it wants one now)
		out = "a battery in a fight: '%s'" % over.job_said
	arena.crew[1].carry = 0
	# 2. Weak, nobody flies, fire on every way: the first fire, put out from the next room.
	held[0] = false
	stand.call(ShipInterior.tile_center(here))
	var ring := []
	for t: Vector3i in ShipInterior.tiles(_me):
		if ShipInterior.walkable(_me, t) and not Hazards.same_room(_me, here, t) and ShipInterior.FLAT.any(func(d): return Hazards.same_room(_me, here, t + d) and ShipInterior.connected(_me, t, t + d)):
			ring.append(t)
	for t in ring:
		_me.fires[t] = 1.0
	await step.call(0.4)
	arena.crew[1].hp = Skill.top_hp(arena.crew[1]) * 0.25
	await step.call(1.5)
	await _snap("ends_2_fire")
	print("[ends] weak, fire on %d of %d ways: '%s' to %s, plate '%s'" % [ring.size(), ring.size(), over.job_said, over.pointed, ctl.plates.now.get("text", "")])
	if out == "" and "stand in the MEDBAY" in ctl.plates.now.get("text", ""):
		out = "sent to the fire, the plate says '%s'" % ctl.plates.now.text
	var own_room: bool = Hazards.same_room(_me, ShipInterior.tile_of(ctl._walk_pos), over.pointed)   # it has spread to you: that one first, by its usual name
	print("[ends] the fire is in my own room: %s, way_fire %d, job %d, jobs %s, health %s, at %s, fires %s, clear %d" % [own_room, over.way_fire, over.job_part, over.jobs, ctl.walk_hud._health(), ShipInterior.tile_of(ctl._walk_pos), _me.fires, over._clear.size()])
	if out == "" and not own_room and not "blocks the way" in over.job_said and not over.job_said.begins_with("FIRE: hold"):
		out = "fire on the way: '%s'" % over.job_said
	var fire = over.pointed
	stand.call(end_of_way.call())
	arena.crew[1].hp = Skill.top_hp(arena.crew[1]) * 0.25
	await step.call(0.8)
	await _snap("ends_2_at_fire")
	var before: float = arena.crew[1].hp
	var at := ShipInterior.tile_of(ctl._walk_pos)
	ctl.bot_keys[fix] = true
	var secs := 0.0
	var began := Defs.game_time()
	while _me.fires.has(fire) and secs < 12.0:
		await step.call(0.25)
		secs = Defs.game_time() - began
	ctl.bot_keys.erase(fix)
	print("[ends] from %s the fire at %s: %s after %.1f s, health %.1f, was %.1f" % [at, fire, "burns" if _me.fires.has(fire) else "out", secs, arena.crew[1].hp, before])
	if out == "" and (_me.fires.has(fire) or arena.crew[1].hp < before - 0.5):
		out = "the fire on the way was not put out unharmed"
	_me.fires.clear()
	arena.crew[1].hp = Skill.top_hp(arena.crew[1])
	# 3. No battery anywhere, the reactor makes one.
	for h in [true, false]:
		held[0] = h
		stand.call(ShipInterior.tile_center(here))
		_me.reactor_store = 0.0
		for i in _me.store.size():
			_me.store[i] = 0.0
		fight[0] = false
		await step.call(1.0)
		await _snap("ends_3_dry_" + ("held" if h else "empty"))
		print("[ends] dry, seats %s: '%s'" % ["held" if h else "empty", over.job_said])
		if out == "" and not (" a battery in " in over.job_said and "first" in over.job_said):
			out = "no battery anywhere: '%s'" % over.job_said
	stand.call(end_of_way.call())
	await step.call(0.5)
	var line: String = over.job_said
	secs = 0.0
	began = Defs.game_time()
	while _me.reactor_store < 1.0 and secs < 30.0:
		await step.call(0.1)
		secs = Defs.game_time() - began
	await step.call(0.3)
	print("[ends] '%s', one was ready after %.1f s, then '%s'" % [line, secs, over.job_said])
	await _snap("ends_3_ready")
	var n := RegEx.create_from_string("in (\\d+) s").search(line)
	if out == "" and (n == null or absf(n.get_string(1).to_float() - secs) > 2.0 or not "TAKE A BATTERY" in over.job_said):
		out = "waiting for the battery: '%s', %.1f s, then '%s'" % [line, secs, over.job_said]
	arena.crew[1].carry = 1
	arena._sync_crew.rpc(arena.crew)
	await step.call(0.5)
	print("[ends] with it in hand: '%s'" % over.job_said)
	if out == "" and not (SeatSwap.place(_me, "helm") in over.job_said or over.job_said == "PLUG IN HERE"):
		out = "the first battery goes elsewhere: '%s'" % over.job_said
	ctl.bot_drive = false
	arena.crew[1].carry = 0
	_me.store = full.duplicate()
	_me.hp = hp
	_me.remove_meta("dev_people")
	_foe.global_position = was
	return out


## Aboard an enemy the way to the bridge, from the first step, the same words with its
## crew alive and with nobody left; at the bridge none.
func _to_bridge() -> String:
	var helm := ShipInterior.tile_center(ShipInterior.seat_tile(_foe, "helm"))
	var spots: Array = ShipInterior.tiles(_foe).keys().filter(func(t): return ShipInterior.walkable(_foe, t) and ShipInterior.can_stand(_foe, ShipInterior.tile_center(t)))
	spots.sort_custom(func(a, b): return ShipInterior.tile_center(a).distance_squared_to(helm) < ShipInterior.tile_center(b).distance_squared_to(helm))
	var said := []
	for c: Array in [["alive", spots[-1], false], ["nobody", spots[-1], true], ["at_it", spots[0], true]]:
		_foe.set_meta("dev_people", [] if c[2] else _foe.seats())
		arena._put_on_foot(1, _foe.ship_id, ShipInterior.tile_center(c[1]))
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.2)
		said.append(over.job_said)
		await _snap("bridge_" + c[0])
	_foe.remove_meta("dev_people")
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(_far_spot()))
	await _wait(0.3)
	print("[bridge] %s" % [said])
	return "" if said[0] == said[1] and "a ship is taken from there" in said[0] and said[2] == "" else "aboard an enemy the arrow says %s" % [said]


## The way on the floor: each mark on ground you can stand on, none longer than 8 m, never
## through a wall, and gone in the frame the order is.
func _on_the_floor() -> String:
	var tried := 0
	var out := ""
	for t: Vector3i in ShipInterior.tiles(_me):
		var c := ShipInterior.tile_center(t)
		if not ShipInterior.walkable(_me, t) or not ShipInterior.can_stand(_me, c):
			continue
		for i in _me.types.size():
			if _me.cells[i].y != t.y or Defs.family(_me.types[i]) in ["hull", "armor"] or ShipInterior.is_structure(_me.types[i]):
				continue
			var way := WayLine.look(_me, c, _me.cells[i], i, Time.get_ticks_usec() / 1.0e6 + 1000.0 * tried)
			if way.is_empty():
				continue
			tried += 1
			var m := WayLine.marks(way)
			if out == "" and m.size() > ceili(WayLine.AHEAD / WayLine.STEP):
				out = "%d marks from %s to part %d" % [m.size(), t, i]
			for k in range(1, way.size()):
				if out == "" and way[k - 1].distance_to(way[k]) > FloorPlan.SPOT + 0.05 and not ShipInterior.line_of_sight(_me, way[k - 1], way[k]):   # (one step of the crew's own way may lead through a shut door)
					out = "the way from %s to part %d goes through a wall at %s" % [t, i, way[k]]
			if out == "" and not ShipInterior.in_reach(_me, way[-1], i):
				out = "the way from %s ends short of part %d" % [t, i]
	print("[floor] %d ways looked at" % tried)
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(_far_spot()))
	arena._sync_crew.rpc(arena.crew)
	_me.remove_meta("dev_people")
	await _wait(1.0)
	var there: float = over.way_metres
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(_beside(ShipInterior.seat_tile(_me, "helm"))))
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	if out == "" and (there < WayLine.LEAST or over.way_drawn):
		out = "to the cockpit %.1f m are drawn, and at it still something: %s" % [there, over.way_drawn]
	return out if out != "" or tried > 50 else "only %d ways to test with" % tried


## Moments on foot where the way on may be missing: what the screen says, and a picture.
func _dead_ends() -> String:
	var here := _far_spot()
	var helm := ShipInterior.seat_tile(_me, "helm")
	var tiles: Dictionary = ShipInterior.tiles(_me)
	var fam := func(f: String) -> Array: return range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == f and not _me.ghost[i])
	var hp: PackedFloat32Array = _me.hp.duplicate()
	var store: PackedFloat32Array = _me.store.duplicate()
	var air: Dictionary = _me.air.duplicate()
	var doors: Dictionary = _me.doors.duplicate()
	var pool: float = _me.reactor_store
	var nil := func() -> void: pass
	var all_full := func() -> void: _me.set_meta("dev_people", _me.seats())
	var between := func() -> Array:   # the rooms next to mine
		var out := []
		for t: Vector3i in tiles:
			if t.y == here.y and ShipInterior.walkable(_me, t) and not Hazards.same_room(_me, here, t) and ShipInterior.tile_center(t).distance_to(ShipInterior.tile_center(here)) < 4.5:
				out.append(t)
		return out
	var near: Array = between.call()
	var near_part := func(family: String) -> Vector3i:
		var l: Array = fam.call(family)
		return here if l.is_empty() else _stand_at(l[0])
	print("[dead] ship %s, decks %s, rooms %s" % [_me.design.get("name", "?"), ShipInterior.deck_range(_me), range(_me.types.size()).map(func(i): return _me.types[i])])
	var cases := [   # name, where I stand, set every 0.05 s, fight?
		["01 stood up, all fine, alone", _beside(helm), nil, false],
		["02 all fine, every seat taken", here, all_full, false],
		["03 fight, every seat taken", here, all_full, true],
		["04 fight, every seat taken, by the helm", _beside(helm), all_full, true],
		["05 fire next door on every side, helm empty", here, func(): for t in near: _me.fires[t] = 1.0, true],
		["06 fire next door, I am weak", here, func():
			arena.crew[1].hp = Defs.CREW_HP * 0.25
			for t in near: _me.fires[t] = 1.0, true],
		["07 no air next door, seats empty", here, func(): for t in near: _me.air[t] = 0.0, false],
		["08 batteries low, reactor empty", here, func():
			all_full.call()
			_me.reactor_store = 0.0
			for i in _me.store.size(): _me.store[i] = 0.0, true],
		["09 batteries low, reactor broken", here, func():
			all_full.call()
			for i in fam.call("reactor"): _me.hp[i] = 0.0
			for i in _me.store.size(): _me.store[i] = 0.0, true],
		["10 weak, nothing wrong, seats taken", here, func():
			all_full.call()
			arena.crew[1].hp = Defs.CREW_HP * 0.25, false],
		["11 weak, medbay broken", here, func():
			all_full.call()
			for i in fam.call("medbay"): _me.hp[i] = 0.0
			arena.crew[1].hp = Defs.CREW_HP * 0.25, true],
		["12 battery in hand, all full", here, func():
			all_full.call()
			arena.crew[1].carry = 1, false],
		["13 extinguisher in hand, no fire", here, func():
			all_full.call()
			arena.crew[1].item = {"kind": "ext", "left": 1.0}, false],
		["14 cockpit broken, by it", _beside(helm), func(): _me.hp[ShipInterior.seat_part(_me, "helm")] = 0.0, true],
		["15 cockpit broken, far away", here, func(): _me.hp[ShipInterior.seat_part(_me, "helm")] = 0.0, true],
		["16 everything broken but the hull", here, func(): for i in _me.hp.size(): if not Defs.family(_me.types[i]) in ["hull", "armor", "corridor"] and not _me.types[i] in Defs.BRAINS: _me.hp[i] = 0.0, true],
	]
	var foe_at: Vector3 = _foe.global_position
	for c: Array in cases:
		_me.hp = hp.duplicate()
		_me.store = store.duplicate()
		_me.air = air.duplicate()
		_me.doors = doors.duplicate()
		_me.reactor_store = pool
		_me.fires.clear()
		_me.breaches.clear()
		_me.remove_meta("dev_people")
		arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(c[1]))
		arena.crew[1].hp = Defs.CREW_HP
		arena.crew[1].carry = 0
		arena.crew[1].item = {}
		arena._sync_crew.rpc(arena.crew)
		over._job_at = []
		for k in 60:
			_foe.global_position = _me.global_position + Vector3(0, 0, -300.0 if c[3] else -9000.0)
			_me.battle_left = 5.0 if c[3] else 0.0
			c[2].call()
			await _wait(0.05)
		await _snap("dead_" + str(c[0]).replace(" ", "_").replace(",", ""))
		print("[dead] %-46s arrow '%s' (%d)  plate '%s'  rows %s" % [c[0], over.job_said, over.arrows_drawn, ctl.plates.now.get("text", ""), over.keys])
	_foe.global_position = foe_at
	return ""


func _stand_at(i: int) -> Vector3i:
	for t: Vector3i in ShipInterior.tiles(_me):
		if ShipInterior.walkable(_me, t) and ShipInterior.in_reach(_me, ShipInterior.tile_center(t), i):
			return t
	return _far_spot()


func _beside(t: Vector3i) -> Vector3i:
	return ShipInterior.tile_of(ShipInterior.open_spot(_me, t, ShipInterior.tile_center(t)))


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
	ctl.walk_hud._i_flew = _me.ship_id   # the plate that nobody flies has its own test
	var bad := ""
	# [holes, fires, a boarder, what the arrow must stand for, its words]
	for c: Array in [[{hole: 0.0}, {}, false, ["HULL BREACH", "COCKPIT"], ""], [{hole: 0.0}, {fire: 0.4}, false, ["FIRE"], ""], [{hole: 0.0}, {}, true, ["BOARDER", "HULL BREACH"], ""], [{}, {}, false, ["BROKEN"], ""]]:   # who stood up mends what the fight needs first
		_me.breaches = c[0]
		_me.fires = c[1]
		_raider = null
		for q in [RAIDER, 89]:
			arena.crew.erase(q)
			arena.avatar_pos.erase(q)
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
		var first := str(over.troubles_said[0]) if not over.troubles_said.is_empty() else ""
		if not first in c[3] or over.troubles_said.size() < c[0].size() + c[1].size() + int(c[2]) + broken.size():
			bad = "the arrow stands for %s, wanted %s first" % [over.troubles_said, c[3]]
		elif over.arrows_drawn != 1:
			bad = "%d arrows on the screen for %s" % [over.arrows_drawn, c[3]]
		elif not over.job_said.begins_with(c[4] if c[4] != "" else "TO THE %s: " % SeatSwap.place(_me, "helm") if first == "COCKPIT" else first + " · ") and not over.job_said.begins_with("EXTINGUISHER: "):
			bad = "the arrow to %s says '%s'" % [first, over.job_said]
		if bad != "":
			break
	if bad == "":
		bad = await _door_first(hole, fire)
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


## A boarder at the cockpit's or reactor's door goes before a hole and a fire in
## another room, seen or not; when he leaves off, the usual order is back. A door
## to any other room is left to the ship bar.
func _door_first(hole: Vector3i, fire: Vector3i) -> String:
	for q in [RAIDER, 89]:
		arena.crew.erase(q)
		arena.avatar_pos.erase(q)
	_raider = null
	var tried := 0
	var plain := false
	for k: Vector4i in ShipInterior.door_edges(_me):
		var into: int = over.vital_behind(_me, k)
		if into < 0 and plain:
			continue
		plain = plain or into < 0
		_me.breaches = {hole: 0.0}
		_me.fires = {fire: 0.4}
		_me.door_work = {k: [40.0, 1.0]}
		await _wait(0.3)
		var said: String = over.job_said
		var want := "BOARDER · %s DOOR" % ShipInterior.place_name(_me.types[maxi(into, 0)])
		if into >= 0:
			tried += 1
			await _snap("arrow_door_%d" % tried)
			# Fire or bad air all round it: nobody is sent there.
			var way: Dictionary = over._clear
			over._clear = {Vector3i(99, 0, 99): true}
			var sent: Array = over._vital_door(_me)
			over._clear = way
			if not sent.is_empty():
				return "the arrow leads through fire to the door %s" % k
		if said.begins_with(want) != (into >= 0) or into < 0 and over.door_job != 0:
			return "a boarder at the door %s (behind it %d): the arrow says '%s'" % [k, into, said]
		if tried == 1 and into >= 0:   # he pauses: the arrow waits a second for him, no longer
			var was_shut: Dictionary = _me.doors.duplicate()
			var shut := was_shut.duplicate()
			shut[k] = ShipInterior.DOOR_CLOSED
			_me.doors = shut
			arena.crew[RAIDER] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			_me.door_work = {}
			await _wait(0.4)
			var pause: String = over.job_said
			await _wait(1.2)
			var over_now: String = over.job_said
			arena.crew.erase(RAIDER)
			_me.doors = was_shut
			if not pause.begins_with(want) or over_now.begins_with(want):
				return "he pauses at the door: the arrow says '%s', later '%s'" % [pause, over_now]
		_me.door_work = {}
		await _wait(0.3)
		if over.job_said.begins_with("BOARDER") or over.door_job != 0:
			return "he left the door, the arrow still says '%s'" % over.job_said
	return "" if tried > 0 else "no door to a cockpit or a reactor was tried"


## A hole beside the reactor's battery sign, seen from around it: the arrow's words
## stand over the arrow, never beside it in another room, never on your figure
## (vision, 28 Dec: they lay over the pilot's head in the cockpit).
func _over_tip() -> String:
	var mate := 90
	for seat: String in _me.seats():   # somebody sits everywhere, so that their signs are in the way
		arena.crew[mate] = {"team": _me.team, "ship": _me.ship_id, "seat": seat, "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		Net.players[mate] = "Mate%d" % mate
		mate += 1
	var walk: Array = ShipInterior.tiles(_me).keys().filter(func(t): return ShipInterior.walkable(_me, t))
	var bad := await _round(ShipInterior.nearest_walkable(_me, _me.cells[_me.types.find("reactor")]), walk)
	if bad == "":
		bad = await _sign_goes()
	for q in range(90, mate):
		arena.crew.erase(q)
		Net.players.erase(q)
	return bad


## A hole there, looked at from the tiles around it to all four sides.
func _round(hole: Vector3i, walk: Array) -> String:
	var there := ShipInterior.tile_center(hole)
	var bad := ""
	var seen := 0
	var gone := 0
	for t: Vector3i in walk:
		var d := ShipInterior.tile_center(t).distance_to(there)
		if t.y != hole.y or d < 1.5 or d > 8.0:
			continue
		for yaw: float in [0.0, PI * 0.5, PI, PI * 1.5]:
			ctl._walk_yaw = yaw
			arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
			_me.breaches = {hole: 0.0}
			await _wait(0.2)
			if over.arrow_words.is_empty() or not str(over.arrow_words[0]).begins_with("HULL BREACH"):
				continue
			seen += 1
			var r: Rect2 = over.arrow_words[1]
			var tip: Vector2 = over.arrow_words[2]
			var you: Rect2 = over.arrow_words[3]
			var from := "a hole at %s from %s, %d: " % [hole, t, roundi(rad_to_deg(yaw))]
			if not r.has_area():
				gone += 1
				print("[foot] no room: hole at %s from %s, %d, tip %s, you %s, windows %s" % [hole, t, roundi(rad_to_deg(yaw)), tip, you, Clarity.card_windows])
				await _snap("over_tip_no_room")
			elif tip.x < r.position.x or tip.x > r.end.x or absf(r.get_center().y - tip.y) > 190.0:
				bad = from + "the words stand at %s, their arrow at %s" % [r, tip]
			elif you.intersects(r):
				bad = from + "the words lie on your own figure"
			if bad != "" or seen in [1, 5, 9]:
				await _snap("over_tip_%d" % seen)
			if bad != "":
				_me.breaches = {}
				return bad
	_me.breaches = {}
	print("[foot] a hole at %s: %d views with the arrow, %d without room for its words" % [hole, seen, gone])
	return "" if gone == 0 and seen >= 4 else "a hole at %s: the arrow showed in %d views, in %d without room" % [hole, seen, gone]


## A crew sign put right where the words will stand is gone from their third picture on,
## through their whole first second (vision, 28 Dec).
func _sign_goes() -> String:
	var hole: Vector3i = ShipInterior.nearest_walkable(_me, _me.cells[_me.types.find("reactor")])
	var cam := get_viewport().get_camera_3d()
	for t: Vector3i in ShipInterior.tiles(_me):
		var d := ShipInterior.tile_center(t).distance_to(ShipInterior.tile_center(hole))
		if t.y != hole.y or d < 2.5 or d > 8.0 or not ShipInterior.walkable(_me, t):
			continue
		arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
		_me.breaches = {hole: 0.0}
		await _wait(0.8)
		var tags: Array = _me.interior.find_children("Tag", "Label3D", true, false).filter(func(l): return l.text != "" and l.is_visible_in_tree())
		if tags.is_empty() or over.arrow_words.is_empty() or not (over.arrow_words[1] as Rect2).has_area():
			continue
		var l: Label3D = tags[0]
		var was: Vector3 = l.position
		l.global_position = cam.project_position((over.arrow_words[1] as Rect2).get_center(), 6.0)
		_me.breaches = {}
		await _wait(0.4)
		var shown := l.is_visible_in_tree()   # nothing in its way: it stands there
		_me.breaches = {hole: 0.0}
		var frames := 0
		var lay := 0
		var from := Time.get_ticks_msec()
		while frames < 10 and Time.get_ticks_msec() - from < 6000:
			await get_tree().process_frame
			if not over.arrow_words.is_empty() and (over.arrow_words[1] as Rect2).has_area():
				frames += 1
				lay += int(l.is_visible_in_tree())
		await _snap("sign_goes")
		var text := l.text
		l.position = was
		_me.breaches = {}
		print("[foot] the sign %s where the words come: stood %s, then under them in %d of %d pictures" % [text, shown, lay, frames])
		return "" if shown and frames >= 5 and lay <= 2 else "the sign %s lay under the words of an arrow in %d of %d pictures (stood before: %s)" % [text, lay, frames, shown]
	return "no place where a crew sign and an arrow are in one picture"


## No air in the room: the plate names no key, the one arrow leads to a room
## with air, and going there ends it.
func _way_out() -> String:
	var t := _far_spot()
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
	arena._sync_crew.rpc(arena.crew)
	var air: Dictionary = _me.air.duplicate()
	var hole := t
	for q: Vector3i in ShipInterior.tiles(_me):
		if ShipInterior.walkable(_me, q) and not Hazards.same_room(_me, t, q) and Doorways.key(t, q) in ShipInterior.links(_me):
			hole = q
	var doors: Dictionary = _me.doors.duplicate()
	var stand := func() -> void:
		if _me.doors.has(Doorways.key(t, hole)):
			_me.doors[Doorways.key(t, hole)] = ShipInterior.DOOR_OPEN
		_me.breaches = {hole: 0.0}
		for q: Vector3i in ShipInterior.tiles(_me):
			_me.air[q] = 3.0 if Hazards.same_room(_me, t, q) or Hazards.same_room(_me, hole, q) else 100.0
	for k in 12:
		stand.call()
		await _wait(0.05)
	var hud: Control = ctl.walk_hud
	var fit: Array = [hud.air_drawn, over.job_said]   # sent there while you could breathe: go on and end it
	for k in 6:
		stand.call()
		arena.crew[1].hp = Defs.CREW_HP * 0.35   # no longer fit for it: out
		await _wait(0.05)
	var said: Array = [hud.air_drawn, over.job_said, over.arrows_drawn]
	await _snap("way_out")
	# The same while you take a ship: both plates can be read (QA, 28 Dec).
	arena.crew[1].capture = {"ship": _me.ship_id, "need": Defs.CAPTURE_HOLD}
	for k in 6:
		stand.call()
		await _wait(0.05)
	var both: Array = [ctl._cap_hud.plates, hud.air_drawn[2] if hud.air_drawn.size() > 2 else Rect2()]
	await _snap("way_out_taking")
	arena.crew[1].erase("capture")
	ctl._cap_hud._seen.clear()
	arena.crew[1].hp = Defs.CREW_HP
	var to = Hazards.refuge(_me, ShipInterior.tile_center(t))
	_me.breaches = {}
	_me.doors = doors
	_me.air = air
	if hole == t:
		return "no neighbour room to test with"
	if fit[0].size() != 4 or fit[0][1] != ["", hud.MEND_HOLE] or not str(fit[1]).begins_with("HULL BREACH"):
		return "a hole next door and you are fit: %s %s %s %s %s" % [fit, hud._health(), over.cure(_me, t), over._reach.size(), Hazards.breath(_me, t, arena.crew[1])]
	if not both[0].has_area() or not both[1].has_area() or both[0].intersects(both[1]):
		return "taking a ship in a room without air: the plates at %s" % [both]
	if said[0].size() != 4 or not str(said[0][0]).begins_with("THIS ROOM: ") or said[0][1] != ["", hud.LEAVE]:
		return "a room without air says %s" % [said[0]]
	if not str(said[1]).begins_with("AIR") or said[2] != 1 or to == null:
		return "a room without air: arrow '%s', %d of them, to %s" % [said[1], said[2], to]
	return ""


## Which arrow stands does not depend on the last step (QA r54: AIR and AIR ·
## CORRIDOR in turns, FIRE and EXTINGUISHER in turns).
func _stays_chosen() -> String:
	var t := _far_spot()
	var air: Dictionary = _me.air.duplicate()
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
	arena._sync_crew.rpc(arena.crew)
	# Good air on every tile but this room: the nearest one changes as you walk.
	var room: Array = ShipInterior.tiles(_me).keys().filter(func(q): return ShipInterior.walkable(_me, q) and (Hazards.same_room(_me, t, q) or q.distance_to(t) < 2.5) and q.y == t.y)
	var said := {}
	for k in 16:
		_me.breaches = {}
		for q: Vector3i in room:
			_me.breaches[q] = 0.0   # every room drains, whatever its doors do
		for q: Vector3i in ShipInterior.tiles(_me):
			_me.air[q] = 3.0
		for q: Vector3i in ShipInterior.tiles(_me):
			if not q in room:
				_me.air[q] = 100.0
		arena.crew[1].hp = Defs.CREW_HP * 0.2   # dying: out
		ctl._walk_pos = ShipInterior.tile_center(room[k % room.size()])
		await _wait(0.1)
		if k > 2 and over.job_said.begins_with("AIR"):
			said[over.job_said + str(over._out_to[0])] = 1 + int(said.get(over.job_said + str(over._out_to[0]), 0))
	arena.crew[1].hp = Defs.CREW_HP
	_me.breaches = {}
	_me.air = air
	if said.size() != 1 or said.values()[0] < 8:
		return "the way out of a room without air was %s" % [said]
	# A fire about as far as the extinguisher, walked to and fro.
	var cab: int = _me.types.find("extinguisher")
	if cab < 0:
		return ""
	var c: Vector3i = _me.cells[cab]
	var floor_: Array = ShipInterior.tiles(_me).keys().filter(func(q): return q.y == c.y and ShipInterior.walkable(_me, q))
	var fires: Array = floor_.filter(func(q): return q.distance_to(c) > 2.5 and not Hazards.same_room(_me, q, c))
	if fires.is_empty():
		return ""
	var f: Vector3i = fires[0]
	var spots: Array = floor_.filter(func(q): return not Hazards.same_room(_me, q, f) and not Hazards.same_room(_me, q, c))
	spots.sort_custom(func(a, b): return absf(a.distance_to(f) - a.distance_to(c)) < absf(b.distance_to(f) - b.distance_to(c)))
	var words := {}
	for k in 12:
		for q: Vector3i in _me.air:   # a fire dies without air, and the part before had let it out
			_me.air[q] = 100.0
		_me.fires = {f: 0.6}
		ctl._walk_pos = ShipInterior.tile_center(spots[k % mini(3, spots.size())])
		await _wait(0.1)
		if k > 1:
			words[over.job_said.get_slice(":", 0).get_slice(" ", 0)] = over.job_said
	_me.fires = {}
	return "" if words.size() == 1 else "fire or extinguisher, step by step: %s" % [words]


## A cockpit without air in a fight: the order outside is one the plate inside
## does not take back (QA r54: in and out nine times until the ship was dead).
## Awake in a room without air: to air first, however fit you are; none anywhere:
## said, with what brings it back, and the arrow leads there (vision, 29 Dec).
func _wake_no_air() -> String:
	var air: Dictionary = _me.air.duplicate()
	var hp: Array = _me.hp.duplicate()
	var bad := ""
	for case: Array in [["air_near", "", LEAVES], ["no_power", "reactor", "no room has air. "], ["no_o2", "o2", "no room has air. "], ["hole", "", "no room has air: seal the hull breach"]]:
		var here := _far_spot()
		arena.crew[1].dead = 1.0
		await _wait(0.3)
		arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(here))
		arena.crew[1].dead = 0.0
		arena.crew[1].hp = Defs.CREW_HP
		arena._sync_crew.rpc(arena.crew)
		var stand := func(secs: float) -> void:
			for k in ceili(secs / 0.05):
				for i in _me.types.size():
					_me.hp[i] = 0.0 if case[1] != "" and Defs.family(_me.types[i]) == case[1] else hp[i]
				_me.breaches = {here: 0.0} if case[1] == "" else {}
				for q: Vector3i in ShipInterior.tiles(_me):
					_me.air[q] = 3.0 if case[0] != "air_near" or Hazards.same_room(_me, here, q) else 100.0
				await _wait(0.05)
		await stand.call(0.8)
		await _snap("wake_" + case[0])
		var said: Array = ctl.walk_hud.air_drawn
		print("[wake] %s: %s | arrow '%s'" % [case[0], said, over.job_said])
		if bad == "" and (said.size() != 4 or not str(said[0]).begins_with("NO AIR HERE: you last ") or not str(said[1][1]).begins_with(case[2])):
			bad = "awake without air, %s: the plate says %s" % [case[0], said]
		if bad == "" and over.job_said.begins_with("AIR") != (case[0] == "air_near"):
			bad = "awake without air, %s: the arrow says '%s'" % [case[0], over.job_said]
		for i in _me.types.size():
			_me.hp[i] = hp[i]
		_me.breaches = {}
		_me.air = air.duplicate()
		await _wait(0.2)
		if bad == "" and ctl.walk_hud.woke:
			bad = "in good air again it still counts as just awake"
	return bad


const LEAVES := "leave by the arrow, or seal the breach here"   # the hole is in this very room

func _airless_helm() -> String:
	var hud: Control = ctl.walk_hud
	hud._i_flew = 0
	var helm: Vector3i = ShipInterior.seat_tile(_me, "helm")
	var far := _far_spot()
	var air: Dictionary = _me.air.duplicate()
	var hole := helm
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	var hold := func(holed: bool, secs: float) -> void:
		for k in ceili(secs / 0.05):
			_me.breaches = {hole: 0.0} if holed else {}
			for q: Vector3i in ShipInterior.tiles(_me):
				_me.air[q] = 3.0 if Hazards.same_room(_me, helm, q) else 100.0
			arena.crew[1].hp = Defs.CREW_HP
			await _wait(0.05)
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(far))
	arena._sync_crew.rpc(arena.crew)
	await hold.call(true, hud.NOBODY_AFTER + 0.6)
	await _snap("airless_helm_far")
	var out: Array = [hud.air_drawn, over.job_said]
	# A boarder at that cockpit's door as well: he goes first, and the arrow leads
	# to a place you can reach without walking into the bad air.
	var bad_door := "the cockpit has no door"
	for k: Vector4i in ShipInterior.door_edges(_me):
		var into: int = over.vital_behind(_me, k)
		if into < 0 or not _me.types[into] in Defs.BRAINS:
			continue
		_me.door_work = {k: [40.0, 1.0]}
		await hold.call(true, 0.5)
		await _snap("airless_helm_door")
		var said: String = over.job_said
		var to = over.pointed
		var plate_door: Array = hud.air_drawn
		_me.door_work = {}
		await hold.call(true, 0.5)
		bad_door = "" if said.begins_with("BOARDER · ") and to is Vector3i and (ShipInterior.door_tiles(k).any(func(t): return over._clear.has(t)) or over._clear.has(to)) \
				and over.job_said.begins_with("HULL BREACH") else "a boarder at the door of a cockpit without air: the arrow says '%s' to %s, after him '%s'" % [said, to, over.job_said]
		if bad_door == "" and (plate_door.size() != 4 or not str(plate_door[1][1]).contains("stop them first")):
			bad_door = "the arrow leads to the boarder's door, the plate says %s" % [plate_door]
		break
	if bad_door != "":
		return bad_door
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(helm))
	arena._sync_crew.rpc(arena.crew)
	await hold.call(true, 0.5)
	await _snap("airless_helm_in")
	var inside: Array = [hud.air_drawn, over.job_said, hud.leaving]
	var offers := func() -> bool: return hud.rows_drawn.any(func(r): return str(r[0]).begins_with("fly the ship")) or not hud.air_drawn.is_empty() and hud.air_drawn[1][1] == "fly the ship"
	var sat := [offers.call()]
	# The same with a fire there; and well again, the seat is offered.
	_me.breaches = {}
	_me.air = air
	for q: Vector3i in ShipInterior.tiles(_me):
		_me.air[q] = 100.0
	for k in 10:
		_me.fires = {helm: 0.8}
		arena.crew[1].hp = Defs.CREW_HP
		await _wait(0.05)
	sat.append(offers.call())
	await _snap("burning_helm_in")
	_me.fires = {}
	await _wait(0.6)
	sat.append(offers.call())
	if sat != [false, false, true]:
		return "the seat of a cockpit without air, on fire and well again is offered: %s, rows %s, plate %s" % [sat, hud.rows_drawn, hud.air_drawn]
	if out[0].size() != 4 or out[0][0] != hud.NOBODY or not str(out[0][1][1]).contains("seal the hull breach") or not str(out[1]).begins_with("HULL BREACH"):
		return "a cockpit without air, seen from outside: %s" % [out]
	if inside[2] or inside[0].size() != 4 or not str(inside[0][1][1]).contains("hull breach"):
		return "sent in to seal the cockpit, the plate says %s" % [inside]
	return ""


## No arrow into a room that kills (vision, 24 Dec; QA r76: a tenth of their
## health left, FIRE · MEDBAY, dead). And a broken O2 generator goes before a
## nearer hatch.
func _never_deadly() -> String:
	var far := _far_spot()
	var helm: Vector3i = ShipInterior.seat_tile(_me, "helm")
	var air: Dictionary = _me.air.duplicate()
	var was: Vector3 = _foe.global_position
	_foe.global_position = _me.global_position + Vector3(0, 0, -9000)
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(far))
	arena._sync_crew.rpc(arena.crew)
	var burn: Vector3i = ShipInterior.tiles(_me).keys().filter(func(q): return ShipInterior.walkable(_me, q) and q.distance_to(far) > 3.0 and not Hazards.same_room(_me, q, far))[0]
	var got := []
	var back := false   # its air is on the way: then nobody dies in there (the Ranger of 29 Dec has a second door to its cockpit)
	for k in 4:   # a fire while well and while weak, a cockpit without air while weak, and with nothing to mend it by
		var said := {}
		for i in 20:
			_me.fires = {burn: 1.0} if k < 2 else {}
			_me.breaches = {helm: 0.0} if k == 2 else {}
			for q: Vector3i in ShipInterior.tiles(_me):
				_me.air[q] = 3.0 if k >= 2 and Hazards.same_room(_me, helm, q) else 100.0
			arena.crew[1].hp = Defs.CREW_HP * (1.0 if k in [0, 3] else 0.3)
			await _wait(0.05)
			back = back or k == 3 and Hazards.breath(_me, helm).back
			if i > 6:
				said[over.job_said] = true
		await _snap("never_deadly_%d" % k)
		got.append(said.keys())
	arena.crew[1].hp = Defs.CREW_HP
	_me.fires = {}
	_me.breaches = {}
	_me.air = air
	if not got[0].any(func(w): return "FIRE" in w or "EXTINGUISHER" in w):
		return "a fire and a healthy crew, and the arrow says %s" % [got[0]]
	if got[1].any(func(w): return "FIRE" in w or "EXTINGUISHER" in w) or got[2].any(func(w): return "BREACH" in w or "fly the ship" in w) or not back and got[3].any(func(w): return "fly the ship" in w):
		return "an arrow leads into a room that kills: %s" % [got]
	# Dying where it burns: an arrow out of that room, or no word of one.
	_me.fires = {burn: 1.0}
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(burn))
	arena._sync_crew.rpc(arena.crew)
	for i in 12:
		_me.fires = {burn: 1.0}
		arena.crew[1].hp = Defs.CREW_HP * 0.14
		await _wait(0.05)
	await _snap("dying_in_a_fire")
	var way: Array = [ctl.walk_hud.air_drawn, over.job_said, over._out_to]
	arena.crew[1].hp = Defs.CREW_HP
	_me.fires = {}
	if way[0].size() != 4 or way[0][1] != ["", ctl.walk_hud.DYING_OUT] or not str(way[1]).begins_with("AIR · ") or Hazards.same_room(_me, burn, way[2][0]):
		return "dying in a burning room: %s" % [way]
	var o2: int = _me.types.find("o2")
	var hatch: int = _me.types.find("hatch")
	if o2 >= 0 and hatch >= 0:
		var hp: Array = [_me.hp[o2], _me.hp[hatch]]
		arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(_me.cells[hatch]))
		arena._sync_crew.rpc(arena.crew)
		for i in 12:
			_me.hp[o2] = 0.0
			_me.hp[hatch] = 0.0
			await _wait(0.05)
		await _snap("o2_first")
		var first: String = over.job_said
		_me.hp[o2] = hp[0]
		_me.hp[hatch] = hp[1]
		if not "O2" in first:
			return "the O2 generator and the hatch are broken, and the arrow says %s" % first
	_foe.global_position = was
	return ""


## A system that hovers round its half and a reactor that has a battery one
## moment and none the next: the order to fetch one does not come and go.
func _fetch_stands() -> String:
	var store: PackedFloat32Array = _me.store.duplicate()
	var pool: float = _me.reactor_store
	var was: Vector3 = _foe.global_position
	_foe.global_position = _me.global_position + Vector3(0, 0, -9000)
	var low := range(_me.types.size()).filter(func(i): return Supply.kind(_me.types[i]) == "energy" and _me.store_max[i] > 0.0 and _me.hp[i] > 0.0)
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(_far_spot()))
	arena._sync_crew.rpc(arena.crew)
	var said := []
	var words := {}
	for k in 60:
		for i: int in low:
			_me.store[i] = _me.store_max[i] * ((0.45 if k % 10 < 5 else 0.55) if k < 40 else 1.0)
		_me.reactor_store = 1.0 if k % 14 < 7 else 0.0
		await _wait(0.05)
		said.append("battery" in over.job_said.to_lower())
		words[[over.job_said, over.troubles_said]] = true
	_me.store = store
	_me.reactor_store = pool
	_foe.global_position = was
	if said.slice(5, 40).has(false):
		return "the order to fetch a battery comes and goes: %s" % [words]
	return "all systems are full and the order to fetch a battery stands" if said.slice(45).has(true) else ""


## Good air at the goal, none on the way there: no arrow through it, neither to
## a station nor, once you are weak, to a fire (QA r76: ten turns in 40 s).
func _way_shut() -> String:
	var air: Dictionary = _me.air.duplicate()
	var was: Vector3 = _foe.global_position
	_foe.global_position = _me.global_position + Vector3(0, 0, -9000)
	var floor_: Array = ShipInterior.tiles(_me).keys().filter(func(q): return ShipInterior.walkable(_me, q))
	var parts: Array = range(_me.types.size()).filter(func(i): return _me.hp[i] > 0.0 and (_me.types[i] in Defs.BRAINS or _me.seat_of[i] != ""))
	var got := []   # [from, room between, part behind it]
	for from: Vector3i in floor_:
		for mid: Vector3i in floor_:
			if Hazards.same_room(_me, from, mid) or not got.is_empty():
				continue
			var way: Dictionary = ShipInterior.reachable(_me, from, func(a, b): return not Hazards.same_room(_me, mid, a) or Hazards.same_room(_me, a, b))
			for i in parts:
				if not way.has(_me.cells[i]) and not over._can_reach(_me, i, way) and not Hazards.same_room(_me, mid, _me.cells[i]):
					got = [from, mid, i]
	if got.is_empty():
		return "no room lies on the way to a station of this ship"
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(got[0]))
	arena._sync_crew.rpc(arena.crew)
	var bad := ""
	for burns in [false, true]:
		var said := {}
		for k in 24:
			for q: Vector3i in ShipInterior.tiles(_me):
				_me.air[q] = 3.0 if Hazards.same_room(_me, got[1], q) else 100.0
			_me.breaches = {got[1]: 0.0}
			_me.fires = {_me.cells[got[2]]: 1.0} if burns else {}
			arena.crew[1].hp = Defs.CREW_HP * (0.6 if burns else 1.0)
			await _wait(0.05)
			if k > 8:
				said[[over.job_said, over.job_part >= 0 and over.way_shut(_me, over.job_part)]] = true
				if not over.way_shut(_me, got[2]):
					bad = "the way through a room without air counts as open"
		await _snap("way_shut_%s" % ("fire" if burns else "calm"))
		if said.keys().any(func(w): return w[1]):
			bad = "an arrow leads through a room without air: %s" % [said.keys()]
	_me.fires = {}
	_me.breaches = {}
	_me.air = air
	arena.crew[1].hp = Defs.CREW_HP
	_foe.global_position = was
	return bad


## The bot at the helm is gone in a fight: said large until somebody sits there.
func _nobody_flies() -> String:
	var hud: Control = ctl.walk_hud
	hud._i_flew = 0
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(_far_spot()))
	arena._sync_crew.rpc(arena.crew)
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	await _wait(hud.NOBODY_AFTER + 0.6)
	await _snap("nobody_flies")
	var far: Array = [hud.air_drawn, over.job_said, over.arrows_drawn, ctl._danger_now()]
	for q: Array in Clarity._pointers:
		if hud.air_drawn.size() == 4 and (q[1] as Rect2).intersects((hud.air_drawn[2] as Rect2).grow(2.0)):
			return "the arrow %s touches the plate NOBODY FLIES %s" % [q[1], hud.air_drawn[2]]
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm")))
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	await _snap("nobody_flies_at_helm")
	var near: Array = hud.air_drawn
	if hud.rows_drawn.any(func(r): return str(r[0]).begins_with("fly the ship")):
		return "the plate and a key row both offer to fly the ship"
	arena.crew[89] = {"team": _me.team, "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await _wait(0.2)
	var manned: Array = hud.air_drawn
	arena.crew.erase(89)
	hud._i_flew = _me.ship_id
	if far[0].size() != 4 or far[0][0] != hud.NOBODY or far[0][1][0] != "" or not str(far[0][1][1]).begins_with("go to the ") or not str(far[1]).begins_with("TO THE ") or far[2] != 1 or not far[3]:
		return "nobody flies: plate, arrow, arrows, danger = %s" % [far]
	if near.size() != 4 or near[1] != [Keybinds.fmt("{man}").to_upper(), "fly the ship"]:
		return "nobody flies, and at the helm you read %s" % [near]
	return "" if manned.is_empty() else "a friend flies and the plate says %s" % [manned]


var pairs_at := 0   # --foot-pairs=0/3: a third of the pairs, so three runs share them
var pairs_of := 1


## The job a big plate gives, in the arrow's words, "" = it gives none.
static func plate_job(act: String) -> String:
	for w: Array in [["stop them first", "BOARDER"], ["seal the hull breach", "HULL BREACH"], ["put out the fire", "FIRE"], ["put it out first", "FIRE"], ["repair the ", "BROKEN"], ["fly the ship", "COCKPIT"], ["go to the ", "COCKPIT"]]:
		if act.contains(w[0]):
			return w[1]
	return ""


## Whatever two dangers meet, plate and arrow give one job (vision, 28 Dec: the arrow
## led to the boarder at the cockpit's door, the plate said "seal the hull breach").
func _one_order() -> String:
	if _size.x != 1280:
		return ""   # words, not places: once is enough
	var hud: Control = ctl.walk_hud
	var tiles := ShipInterior.tiles(_me)
	var helm: Vector3i = ShipInterior.seat_tile(_me, "helm")
	var far := _far_spot()
	var walk: Array = tiles.keys().filter(func(t): return ShipInterior.walkable(_me, t) and not Hazards.same_room(_me, t, far) and not Hazards.same_room(_me, t, helm))
	var o2: Array = range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "o2")
	var doors := {}
	for k: Vector4i in ShipInterior.door_edges(_me):
		var into: int = over.vital_behind(_me, k)
		if into >= 0:
			doors["helm door" if _me.types[into] in Defs.BRAINS else "reactor door"] = k
	var all := ["fire", "fire here", "hole", "hole here", "helm hole", "helm fire", "helm door", "reactor door", "o2 broken", "reactor fire", "fire by helm"]
	var burn: Vector3i = _me.cells[range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "reactor")[0]]
	var beside: Vector3i = tiles.keys().filter(func(t): return ShipInterior.walkable(_me, t) and JobShare.fire_first(_me, t) == "beside the cockpit")[0]
	var was_air: Dictionary = _me.air.duplicate()
	var was_hp: Array = o2.map(func(i): return _me.hp[i])
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(far))
	arena._sync_crew.rpc(arena.crew)
	var bad := []
	var agreed := 0
	var nth := -1
	for a in all.size():
		for b in range(a, all.size()):
			nth += 1
			if nth % pairs_of != pairs_at:
				continue
			var both := [all[a], all[b]]
			var fires := {}
			var holes := {}
			var work := {}
			for d: String in both:
				match d:
					"fire": fires[walk[0]] = 0.6
					"fire here": fires[far] = 0.6
					"hole": holes[walk[-1]] = 0.0
					"hole here": holes[far] = 0.0
					"helm hole": holes[helm] = 0.0
					"helm fire": fires[helm] = 0.8
					"reactor fire": fires[burn] = 0.6
					"fire by helm": fires[beside] = 0.6
					"helm door", "reactor door": work[doors[d]] = [40.0, 1.0]
			for k in o2.size():
				_me.hp[o2[k]] = 0.0 if "o2 broken" in both else was_hp[k]
			for _k in 10:
				_me.fires = fires.duplicate()
				_me.breaches = holes.duplicate()
				_me.door_work = work
				_leak(holes)
				arena.crew[1].hp = Defs.CREW_HP
				hud._i_flew = 0
				hud._empty_for = 60.0
				await _wait(0.05)
			var act: String = str(hud.air_drawn[1][1]) if hud.air_drawn.size() == 4 else ""
			var plate := plate_job(act)
			var arrow: String = str(over.troubles_said[0]) if not over.troubles_said.is_empty() else ""
			print("[order] %s: plate '%s' arrow %s '%s'" % [both, act, arrow, over.job_said])
			var waits: bool = both.any(func(q): return q in ["reactor fire", "fire by helm", "helm door", "reactor door"])
			if waits and arrow == "COCKPIT":
				bad.append("%s: flying goes before it" % [both])
			if plate != "" and arrow != "" and plate != arrow:
				bad.append("%s: the plate says '%s', the arrow leads to %s (%s)" % [both, act, arrow, over.job_said])
				await _snap("one_order_%d" % bad.size())
			elif plate != "" and plate == arrow:
				agreed += 1
	_me.fires = {}
	_me.breaches = {}
	_me.door_work = {}
	_me.air = was_air
	for k in o2.size():
		_me.hp[o2[k]] = was_hp[k]
	hud._i_flew = _me.ship_id
	await _wait(0.3)
	if agreed * pairs_of < 10:
		bad.append("only %d pairs had an order on the plate and an arrow" % agreed)
	return "\n".join(bad)


## The same pairs with two people on foot: no two are sent to one job while another
## is open, and nobody's plate names a job their arrow does not (vision, 28 Dec).
func _two_orders() -> String:
	if _size.x != 1280:
		return ""   # words, not places: once is enough
	var hud: Control = ctl.walk_hud
	var tiles := ShipInterior.tiles(_me)
	var helm: Vector3i = ShipInterior.seat_tile(_me, "helm")
	var far := _far_spot()
	var walk: Array = tiles.keys().filter(func(t): return ShipInterior.walkable(_me, t) and not Hazards.same_room(_me, t, far) and not Hazards.same_room(_me, t, helm))
	var o2: Array = range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "o2")
	var doors := {}
	for k: Vector4i in ShipInterior.door_edges(_me):
		var into: int = over.vital_behind(_me, k)
		if into >= 0:
			doors["helm door" if _me.types[into] in Defs.BRAINS else "reactor door"] = k
	var all := ["fire", "fire here", "hole", "hole here", "helm hole", "helm fire", "helm door", "reactor door", "o2 broken", "reactor fire", "fire by helm"]
	var was_air: Dictionary = _me.air.duplicate()
	var was_hp: Array = o2.map(func(i): return _me.hp[i])
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(far))
	arena._sync_crew.rpc(arena.crew)
	var bad := []
	var agreed := 0
	var burn: Vector3i = _me.cells[range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "reactor")[0]]
	var beside: Vector3i = tiles.keys().filter(func(t): return ShipInterior.walkable(_me, t) and JobShare.fire_first(_me, t) == "beside the cockpit")[0]
	var chips := {}   # what the chip of a friend said, right ones counted
	# The friend stands in the middle of the list, or as near to that as leaves some
	# steps to both doors: else their chip has no time to tell.
	var to_door := []
	for k: Vector4i in doors.values():
		for q: Vector3i in ShipInterior.door_tiles(k):
			to_door.append(CrewDoing.steps(_me, q))
	var mid := walk.size() / 2
	var fits := range(walk.size()).filter(func(i: int) -> bool: return to_door.all(func(w: Dictionary) -> bool: return int(w.get(walk[i], 0)) >= 3))
	fits.sort_custom(func(a: int, b: int) -> bool: return absi(a - mid) < absi(b - mid))
	var near: Vector3i = walk[mid if fits.is_empty() else fits[0]]
	print("[two] I stand at %s, my friend at %s, %d of %d places fit" % [far, near, fits.size(), walk.size()])
	arena.crew[89] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[89] = "Mate"
	var nth := -1
	for a in all.size():
		for b in range(a, all.size()):
			nth += 1
			if nth % pairs_of != pairs_at:
				continue
			var both := [all[a], all[b]]
			var fires := {}
			var holes := {}
			var work := {}
			for d: String in both:
				match d:
					"fire": fires[walk[0]] = 0.6
					"fire here": fires[far] = 0.6
					"hole": holes[walk[-1]] = 0.0
					"hole here": holes[far] = 0.0
					"helm hole": holes[helm] = 0.0
					"helm fire": fires[helm] = 0.8
					"reactor fire": fires[burn] = 0.6
					"fire by helm": fires[beside] = 0.6
					"helm door", "reactor door": work[doors[d]] = [40.0, 1.0]
			for k in o2.size():
				_me.hp[o2[k]] = 0.0 if "o2 broken" in both else was_hp[k]
			# My screen from my place, then from the friend's, with them at mine:
			# what each of the two is told.
			var told := []
			for spot: Vector3i in [far, near]:
				arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(spot))
				ctl._walk_pos = ShipInterior.tile_center(spot)
				over.share = JobShare.new()
				over._job_at = []
				for _k in 10:
					arena.avatar_pos[89] = [_me.ship_id, ShipInterior.tile_center(near if spot == far else far), 0.0]
					_me.fires = fires.duplicate()
					_me.breaches = holes.duplicate()
					_me.door_work = work
					_leak(holes)
					arena.crew[1].hp = Defs.CREW_HP
					hud._i_flew = 0
					hud._empty_for = 60.0
					await _wait(0.05)
				var act: String = str(hud.air_drawn[1][1]) if hud.air_drawn.size() == 4 else ""
				var arrow: String = str(over.troubles_said[0]) if not over.troubles_said.is_empty() else ""
				told.append([over.job_part if arrow != "" else 0, arrow, over.job_said, act, over.jobs.size(), over.job_at])
				var plate := plate_job(act)
				if plate != "" and arrow != "" and plate != arrow or act.contains("is nearer to") and arrow == "COCKPIT" \
						or act.begins_with("no air in the cockpit: seal") and not Hazards.same_room(_me, over.job_at, helm):
					bad.append("%s, from %s: the plate says '%s', the arrow leads to %s (%s)" % [both, "my place" if spot == far else "theirs", act, arrow, over.job_said])
					await _snap("two_orders_%d" % bad.size())
			# I stand at the friend's place now: my friend, at mine, walks to the job
			# read there, and their chip here names it.
			var chip := await _chip_of(told[0], far, fires, holes, work)
			if both in [["fire", "reactor door"], ["fire", "helm door"], ["helm hole", "reactor door"]]:   # both screens, the other one on their way
				var still := "two_" + "_".join(both).replace(" ", "-")
				await _snap(still + "_friend")
				arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(far))
				ctl._walk_pos = ShipInterior.tile_center(far)
				over.share = JobShare.new()
				over._job_at = []
				var other := await _chip_of(told[1], near, fires, holes, work)
				if other[0] != other[1] and other[1] != "":
					bad.append("%s: my friend reads '%s', their chip on my screen '%s'" % [both, told[1][2], other[0]])
				elif other[1] != "":
					chips[other[1]] = int(chips.get(other[1], 0)) + 1
				await _snap(still + "_me")
			if chip[1] != "":
				chips[chip[1]] = int(chips.get(chip[1], 0)) + 1
			if chip[0] != chip[1] and chip[1] != "":
				bad.append("%s: on their own screen '%s', their chip here says '%s'" % [both, told[0][2], chip[0]])
				await _snap("two_chip_%d" % bad.size())
			print("[two] %s: me '%s' + '%s' | friend '%s' + '%s'" % [both, told[0][3], told[0][2], told[1][3], told[1][2]])
			if told[0][1] != "" and told[0][0] == told[1][0]:
				if mini(told[0][4], told[1][4]) > 1:
					bad.append("%s: both are led to %s (%s), with %d jobs open" % [both, told[0][1], told[0][2], told[0][4]])
			else:
				agreed += 1
			if both.any(func(q): return q.ends_with(" door")) and not both.has("hole") and not told.any(func(q): return q[1] == "BOARDER"):
				bad.append("%s: nobody goes to the boarder at that door" % [both])
			if both[1] in ["reactor fire", "fire by helm"] and not told.any(func(q): return q[1] == "FIRE" and Hazards.same_room(_me, q[5], burn if both[1] == "reactor fire" else beside)) \
					and told.any(func(q): return q[1] == "COCKPIT"):
				bad.append("%s: somebody flies, and nobody goes to that fire" % [both])
	_me.fires = {}
	_me.breaches = {}
	_me.door_work = {}
	_me.air = was_air
	for k in o2.size():
		_me.hp[o2[k]] = was_hp[k]
	arena.crew.erase(89)
	arena.avatar_pos.erase(89)
	Net.players.erase(89)
	hud._i_flew = _me.ship_id
	await _wait(0.3)
	if agreed * pairs_of < 10:
		bad.append("only %d pairs gave the two people two jobs" % agreed)
	print("[two] chips that named the friend's job: %s" % chips)
	if pairs_of == 1 and not chips.has("TO THE COCKPIT") or pairs_of == 1 and not chips.has("TO THE FIRE") or pairs_of == 1 and not chips.has("TO THE BOARDER"):
		bad.append("only these chips were seen: %s" % chips)
	return "\n".join(bad)


## The air a hole leaves, thin but enough for a fire: below 8 the game puts that out,
## and which of the two was there changed from frame to frame (29 Dec).
func _leak(holes: Dictionary) -> void:
	for t: Vector3i in ShipInterior.tiles(_me):
		_me.air[t] = 12.0 if holes.keys().any(func(h): return Hazards.same_room(_me, h, t)) else 100.0


## The friend walks from `from` toward the job their own screen gave ([part, kind,
## words, ...]): [their chip on my screen, what it has to say, "" = too near to tell].
func _chip_of(job: Array, from: Vector3i, fires: Dictionary, holes: Dictionary, work: Dictionary) -> Array:
	var want: String = {"FIRE": "TO THE FIRE", "HULL BREACH": "TO THE BREACH", "BROKEN": "TO THE REPAIR", "COCKPIT": "TO THE COCKPIT", "BOARDER": "TO THE BOARDER"}.get(job[1], "")
	if want == "":
		return ["", ""]
	var goal: Vector3i = job[5]
	var back := CrewDoing.steps(_me, goal)
	var bar: Control = ctl.ship_bar
	bar._doing.forget(89)
	var ways := func(t: Vector3i) -> int:   # as CrewDoing counts: beside the goal is there, and a door has two sides
		var least := 9999
		for g: Vector3i in [goal] + (ShipInterior.door_tiles(over._door_seen[0]) if job[1] == "BOARDER" and not over._door_seen.is_empty() else []):
			var far := CrewDoing.steps(_me, g)
			for d: Vector3i in [Vector3i.ZERO] + ShipInterior.NEIGHBOURS:
				least = mini(least, int(far.get(t + d, 9999)))
		return least
	if int(back.get(from, 0)) < 3 or ways.call(from) < CrewDoing.STEPS:
		return ["", ""]
	var t := from
	var walks := mini(4, int(back[from]))
	for k in walks:
		arena.avatar_pos[89] = [_me.ship_id, ShipInterior.tile_center(t), 0.0]
		for _k in 6:
			_me.fires = fires.duplicate()
			_me.breaches = holes.duplicate()
			_me.door_work = work   # the boarder keeps at that door while they walk
			_leak(holes)
			await _wait(0.05)
		if k < walks - 1:
			for d: Vector3i in ShipInterior.NEIGHBOURS:
				if back.get(t + d, 9999) < back[t] and ShipInterior.connected(_me, t, t + d):
					t += d
					break
	return [str(bar.chip_low.get(89, "")), want]


## Nobody flies in a fight: the arrow has one goal, at the helm and far from it
## (QA r94: BROKEN there, "fly the ship" here, 26 times until the ship was dead).
func _one_goal() -> String:
	var hud: Control = ctl.walk_hud
	var part := func(fams: Array) -> int: return range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) in fams and _me.hp[i] > 0.0 and over._can_reach(_me, i, {}))[0]
	var hold: int = part.call(["cargo"])
	var drive: int = part.call(["thruster"])
	var was := [_me.hp[hold], _me.hp[drive]]
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	var spots := [ShipInterior.tile_center(_far_spot()), ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm"))]
	var said := []
	for broken: Array in [[hold], [hold, drive]]:
		for spot: Vector3 in spots:
			for i in broken:
				_me.hp[i] = 0.0
			hud._i_flew = _me.ship_id
			hud._empty_for = 0.0
			arena._put_on_foot(1, _me.ship_id, spot)
			arena._sync_crew.rpc(arena.crew)
			await _wait(0.8)
			said.append([over.job_said.get_slice(" ", 0), over.arrows_drawn])
		for i in broken:
			_me.hp[i] = was[broken.find(i)]
	_me.hp[hold] = 0.0
	hud._i_flew = _me.ship_id
	hud._empty_for = hud.LEFT_FOR
	await _wait(0.4)
	await _snap("one_goal")
	var plate: Array = hud.air_drawn.duplicate()
	_me.hp[hold] = was[0]
	if said[0] != ["TO", 1] or said[1] != ["", 0] or said[2] != ["BROKEN", 1] or said[3] != ["BROKEN", 1]:
		return "nobody flies, storage broken and then a drive too; far off and at the helm the arrow says %s" % [said]
	if plate.is_empty() or plate[0] != hud.NOBODY:
		return "12 s after I stood up, no reason left, and no plate: %s" % [plate]
	# I flew again and stand up a second time: the 12 s start anew (QA, long
	# round of v0.20: from the second trip on the plate stood there at once).
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.8)
	arena._put_on_foot(1, _me.ship_id, spots[0])
	arena._sync_crew.rpc(arena.crew)
	await _wait(hud.NOBODY_AFTER + 1.0)
	plate = hud.air_drawn.duplicate()
	return "" if plate.is_empty() or plate[0] != hud.NOBODY else "I flew, stood up again, and the plate stands there at once: %s" % [plate]


## Two people on foot, two jobs (vision, 28 Dec): from every pair of places the
## arrow never stands for the friend's job while another is open, the friend's
## own screen agrees, and with one job left both are led to it.
func _shares() -> String:
	var was: PackedFloat32Array = _me.hp.duplicate()
	var broken: Array = range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) in ["thruster", "cargo", "shield", "o2"] and _me.hp[i] > 0.0 and over._can_reach(_me, i, {}))
	broken = [broken[0], broken[-1]]
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	var tiles: Array = ShipInterior.tiles(_me).keys().filter(func(t): return ShipInterior.walkable(_me, t) and ShipInterior.can_stand(_me, ShipInterior.tile_center(t)))
	var bad := ""
	var led := {}
	for flown: bool in [true, false]:
		if flown:
			arena.crew[90] = {"team": _me.team, "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		else:
			arena.crew.erase(90)
		for k in 10:
			var mine: Vector3 = ShipInterior.tile_center(tiles[(k * 7) % tiles.size()])
			var his: Vector3 = ShipInterior.tile_center(tiles[(k * 11 + 5) % tiles.size()])
			for i in broken:
				_me.hp[i] = 0.0
			arena._put_on_foot(1, _me.ship_id, mine)
			arena.crew[89] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[89] = [_me.ship_id, his, 0.0]
			Net.players[89] = "Mate"
			ctl._walk_pos = mine
			await _wait(0.1)
			over.share = JobShare.new()   # both were carried there: neither had a job yet
			over._job_at = []
			await _wait(0.5)
			var i: int = over.job_part
			var theirs := JobShare.new()
			var found := {}
			for j in over.jobs:   # the same jobs as the friend's screen prices them
				found[j] = over.jobs[j].duplicate()
				var at: Vector3 = ShipInterior.tile_center(found[j][3])
				found[j][0] += _way(his, at) - _way(ctl._walk_pos, at)
			theirs.look(arena, _me, 89, his, found, 0.0, over.DECK_WAY, over.STICK)
			if over.job_said != "" and over.share.whose(i) != 0:
				bad = "my arrow stands for the friend's job: %s" % over.job_said
			elif found.size() > 1 and theirs.whose(i) != 1:
				bad = "my arrow says %s, the friend's screen gives me %s" % [over.job_said, [theirs.given, over.share.given, found, broken]]
			if flown:
				led[broken.find(i)] = true
			if ctl.walk_hud.nobody and (ctl.walk_hud.nearer != 0) == (over.troubles_said[0] == "COCKPIT"):
				bad = "the plate and the arrow disagree on who flies: %s, %s" % [ctl.walk_hud.air_drawn, over.job_said]
			JobShare._helms.clear()
			var flies := JobShare.who_flies(arena, _me, over)
			if bad == "" and flies != (0 if flown else 89 if over.share.whose(ShipInterior.seat_part(_me, "helm")) != 0 else 1):
				bad = "who_flies says %d, my arrow %s, the jobs %s" % [flies, over.job_said, over.jobs]
			if k == 3 and not flown:
				await _snap("shares")
			if bad != "":
				break
			if flown:   # one job left: nobody stands idle
				_me.hp[broken[0]] = was[broken[0]]
				await _wait(0.4)
				if over.job_part != broken[1]:
					bad = "one job left and I am led to %d" % over.job_part
		if bad != "":
			break
	if bad == "":   # nobody on foot: of two gunners the one at the nearer seat, never both
		var seats: Array = range(_me.types.size()).filter(func(i): return str(_me.seat_of[i]) != "").map(func(i): return str(_me.seat_of[i]))
		seats = seats.filter(func(q): return q.begins_with("gun") or q == "control")
		var mine: Dictionary = arena.crew[1]
		arena.crew.erase(1)
		arena.crew[89] = {"team": _me.team, "ship": _me.ship_id, "seat": seats[0], "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		arena.crew[91] = arena.crew[89].duplicate()
		var one := JobShare.who_flies(arena, _me, over)
		arena.crew[89]["dead"] = 5.0
		var other := JobShare.who_flies(arena, _me, over)
		if one != 89 or other != 91:
			bad = "two at one seat: %d goes, with that one dead %d" % [one, other]
		arena.crew.erase(91)
		arena.crew[1] = mine
	for p in [90, 89]:
		arena.crew.erase(p)
		arena.avatar_pos.erase(p)
	_me.hp = was
	return bad if bad != "" or led.size() == 2 else "from ten places I was only ever led to %s" % [led]


## A gunner without a shot reads one job after 4 s and never while the gun
## bears, nothing without work or when a friend on foot has it; up, they are told
## once that the gun bears again and led back after the job in hand.
func _idle_gun() -> String:
	var seat := "gun1"
	var bar: Control = ctl._volley_bar
	var there := func(on: bool) -> bool:   # the enemy where the gun bears, or not
		for d: Vector3 in [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0)]:
			_foe.global_position = _me.global_position + _me.global_basis * d * 150.0
			if IdleGun.bears(arena, _me, seat) == int(on):
				return true
		return false
	_me.set_meta("foe_hit_t", Defs.game_time() + 300.0)
	_me.target_id = _foe.ship_id
	Net.players[90] = "Cleo"
	# Somebody flies: without a pilot the guns go off after 12 s.
	arena.crew[90] = {"team": _me.team, "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_me.fires = {}
	_me.breaches = {}
	arena._put_in_seat(1, _me.ship_id, seat)
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	_me.target_id = _foe.ship_id
	if not there.call(false):
		return "no place where %s has no shot (%d)" % [seat, IdleGun.bears(arena, _me, seat)]
	await _wait(5.0)
	if bar.idle.line != "":
		return "no work aboard, and the gunner reads %s" % bar.idle.line
	var at: Vector3i = ShipInterior.seat_tile(_me, seat)
	var hole: Vector3i = ShipInterior.tiles(_me).keys().filter(func(t): return ShipInterior.walkable(_me, t) and not Hazards.same_room(_me, t, at) and ShipInterior.can_stand(_me, ShipInterior.tile_center(t)))[0]
	_me.breaches = {hole: 0.0}
	await _wait(1.0)
	await _snap("idle_gun")
	var said: String = bar.head_now
	if not said.begins_with("NO SHOT · HULL BREACH in the ") or not said.ends_with("stand up and fix"):
		return "a hole, no shot for 6 s, and the bar says '%s'" % said
	var g: int = ControlLinks.guns_at(_me, seat)[0]
	if float(bar._white[g]) > 0.0 or not str(bar.idle.why(_me, g, _foe)) in ["arc", "blocked"]:
		return "NO SHOT over a tile that is lit (%s)" % bar._white
	if bar.controller._volley_bar.no_shot == false or ctl.ship_bar._keys[0][1] != "stand up and fix":
		return "the key of the ship bar says '%s'" % ctl.ship_bar._keys[0][1]
	arena.crew[89] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[89] = [_me.ship_id, ShipInterior.tile_center(at), 0.0]
	await _wait(0.6)
	if bar.idle.line != "":
		return "a friend on foot has the hole, and the gunner still reads %s" % bar.idle.line
	arena.crew.erase(89)
	arena.avatar_pos.erase(89)
	await _wait(0.6)
	if bar.idle.line == "":
		return "the friend is gone and the line did not come back"
	there.call(true)
	await _wait(0.2)
	if bar.idle.line != "":
		return "the gun bears and the line stands: %s" % bar.idle.line
	there.call(false)
	await _wait(0.5)
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(hole))
	arena._sync_crew.rpc(arena.crew)
	ctl._walk_pos = ShipInterior.tile_center(hole)
	await _wait(1.0)
	if bar.idle.back != "":
		return "up, no shot, and led back to the gun"
	there.call(true)
	await _wait(1.6)
	if bar.idle.back != seat or not ctl.notice_now().contains("BEARS AGAIN"):
		return "the gun bears again (%d): back '%s', notice '%s', %s" % [IdleGun.bears(arena, _me, seat), bar.idle.back, ctl.notice_now(), [bar.idle._seat, bar.idle._good, bar.idle._passed, arena.seat_taken(_me.ship_id, seat), arena.crew[1]]]
	if over.troubles_said.is_empty() or over.troubles_said[0] != "HULL BREACH":
		return "the job in hand is not done and the arrow says %s" % over.job_said
	_me.breaches = {}
	await _wait(0.6)
	await _snap("bears_again")
	await _wait(0.6)
	var word: String = over.job_said
	await _snap("to_the_gun")
	arena.crew.erase(90)
	return "" if word.begins_with("TO GUN 1") else "nothing left to do, and the arrow says '%s'" % word


func _way(a: Vector3, b: Vector3) -> float:
	return a.distance_to(b) + absf(ShipInterior.tile_of(a).y - ShipInterior.tile_of(b).y) * over.DECK_WAY


## No arrow points through a ceiling, a floor or a hole (vision, 25 Dec): from
## all over a ship without its control room, with free hands, with a battery,
## and with a part broken on every deck, it stands on your deck where you can go.
func _true_ways() -> String:
	var control := range(_me.types.size()).find_custom(func(i): return Defs.family(_me.types[i]) == "control")
	_me.remove_meta("tutorial_safe")
	_me.damage_module(control, 99999.0, 0.0, arena)
	_me.damage_module(control, 99999.0, 0.0, arena)
	_me.set_meta("tutorial_safe", true)
	# Somebody flies: the free station is the gun on the other deck.
	arena.crew[89] = {"team": _me.team, "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await _wait(0.5)
	var tiles: Array = ShipInterior.tiles(_me).keys().filter(func(t): return ShipInterior.walkable(_me, t) and ShipInterior.can_stand(_me, ShipInterior.tile_center(t)))
	var guns := range(_me.types.size()).filter(func(i): return Defs.MODULES[_me.types[i]].has("weapon") and not _me.part_gone(i))
	var was := [_me.store.duplicate(), _me.hp.duplicate()]
	var bad := ""
	var seen := 0
	var stairs := 0
	for k in tiles.size():
		if bad != "" or k % 2 == 1 and tiles[k].y == tiles[k - 1].y:
			continue
		for what in ["free", "battery", "broken"]:
			ctl.walk_hud._i_flew = 0
			arena.crew[1].carry = 1 if what == "battery" else 0
			for i in guns:
				_me.store[i] = 0.0 if what == "battery" else was[0][i]
				_me.hp[i] = 0.0 if what == "broken" and i == guns[-1] else was[1][i]
			arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(tiles[k]))
			arena._sync_crew.rpc(arena.crew)
			await _wait(0.25)
			var here: Vector3i = ShipInterior.tile_of(ctl._walk_pos)
			if over.pointed == null:
				continue
			seen += 1
			stairs += int(over.job_said.contains("DECK") or what == "battery" and over.pointed_part < 0)
			var reach := ShipInterior.reachable(_me, here)
			var ok: bool = over._can_reach(_me, over.pointed_part, reach) if over.pointed_part >= 0 else reach.has(over.pointed)
			if over.pointed.y != here.y or not ok:
				bad = "from %s the arrow '%s' (%s) points at %s, where nobody can walk" % [here, over.job_said, what, over.pointed]
	await _snap("true_ways")
	arena.crew.erase(89)
	arena.crew[1].carry = 0
	for i in guns:
		_me.store[i] = was[0][i]
		_me.hp[i] = was[1][i]
	if bad == "" and not _me.part_gone(control):
		bad = "the control room is still there"
	if bad == "" and (seen < 10 or stairs < 2):
		bad = "only %d arrows, %d of them to a ladder" % [seen, stairs]
	print("true ways: %d arrows, %d to a ladder" % [seen, stairs])
	return bad


## Somebody flies and a gun stands empty: from the control room's own door the
## arrow leads to the gun, not to the seat that only locks doors (two people on
## one ship, 28 Dec: the one who woke in the medbay was sent there in a fight).
func _free_gun() -> String:
	var chair := ShipInterior.seat_part(_me, "control")
	if chair < 0 or not ControlLinks.guns_at(_me, "control").is_empty():
		return "this ship has no control room without guns: the case is not tested"
	arena.crew[89] = {"team": _me.team, "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var near: Array = ShipInterior.tiles(_me).keys().filter(func(t): return t.y == _me.cells[chair].y and ShipInterior.walkable(_me, t) and ShipInterior.can_stand(_me, ShipInterior.tile_center(t)))
	near.sort_custom(func(a, b): return (a - _me.cells[chair]).length_squared() < (b - _me.cells[chair]).length_squared())
	var bad := ""
	for t: Vector3i in near.filter(func(q): return not ShipInterior.in_reach(_me, ShipInterior.tile_center(q), chair)).slice(0, 3):
		arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
		arena._sync_crew.rpc(arena.crew)
		await _wait(0.5)
		if not over.job_said.begins_with("TO GUN"):
			bad = "a gun stands empty and at %s the arrow says '%s'" % [t, over.job_said]
	await _snap("free_gun")
	arena.crew.erase(89)
	return bad


## A gun runs dry. Nobody sits at it: the arrow leaves it alone. Somebody does:
## to the hold, then to that gun.
func _fetch_rounds() -> String:
	var st := Supply.storage()
	var gun := range(_foe.types.size()).find_custom(func(i): return Supply.kind(_foe.types[i]) == "ammo" and str(_foe.seat_of[i]).begins_with("gun"))
	var seat: String = _foe.seat_of[gun]
	var team: int = _foe.team
	var mine: Dictionary = arena.crew[1].duplicate(true)
	_foe.team = _me.team
	_foe.set_meta("crew_rule", true)
	arena.crew[1].item = {}
	arena.crew[1].carry = 0
	arena._put_on_foot(1, _foe.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_foe, "helm")))
	st.put(_foe, Supply.ammo_kind(_foe.types[gun]), 10.0)
	_foe.store[gun] = 0.0
	var said := []
	for who in ["", seat]:
		if who != "":
			arena.crew[89] = {"team": _foe.team, "ship": _foe.ship_id, "seat": who, "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		else:
			arena.crew[89] = {"team": _foe.team, "ship": _foe.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		arena._sync_crew.rpc(arena.crew)
		await _wait(0.8)
		said.append(over.job_said)
	await _snap("fetch_rounds")
	arena.crew[1].item = {"kind": Supply.ammo_kind(_foe.types[gun]), "n": 1.0}
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.3)
	arena.crew.erase(89)
	arena.crew[1] = mine
	_foe.team = team
	_foe.remove_meta("crew_rule")
	_foe.store[gun] = _foe.store_max[gun]
	arena._sync_crew.rpc(arena.crew)
	if said[0].contains("STORAGE") or not said[1].begins_with("TO THE STORAGE: take "):
		return "a dry gun with nobody / somebody at it: the arrow says %s" % [said]
	return ""


## The pilot gets up and sits down again: lock, distance and the side shown are
## as they were, with no key pressed; in free flight the nose stays where it is.
func _sits_again() -> String:
	var bare: bool = ctl._lock_on
	var was := [_me.target_id, _foe.global_position, _me.velocity]
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_foe.global_position = _me.global_position + Vector3(0, 0, -260)
	_me.target_id = _foe.ship_id
	await _wait(0.3)
	ctl._lock_on = true
	var sides := await _sides_of_h()
	if sides != "":
		return sides
	ctl.stance_face = 2   # its left side
	await _wait(6.0)
	var left := [ctl.pilot_locked(), _me.target_id, _me.helm_face, roundf(_me.hold_range / 5.0)]
	var spot := ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm"))
	arena._put_on_foot(1, _me.ship_id, spot)
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	var flown := Autopilot.state(_me)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	var back := [ctl.pilot_locked(), _me.target_id, _me.helm_face, roundf(_me.hold_range / 5.0)]
	# Somebody else flew meanwhile: the lock is taken over from the autopilot.
	ctl._pilot_ship = 0
	ctl._lock_on = false
	await _wait(0.5)
	var taken := [ctl.pilot_locked(), _me.target_id, _me.helm_face]
	# Free flight, turned while nobody sat there.
	ctl._lock_on = false
	_me.target_id = 0
	arena._put_on_foot(1, _me.ship_id, spot)
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.3)
	_me.global_basis = _me.global_basis.rotated(Vector3.UP, 1.2)
	_me.net_quat = _me.quaternion
	var nose: Vector3 = -_me.global_basis.z
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	var turned: float = rad_to_deg(nose.angle_to(-_me.global_basis.z))
	ctl.stance_face = 1
	ctl._lock_on = bare
	_me.target_id = was[0]
	_foe.global_position = was[1]
	_me.velocity = was[2]
	if not left[0] or flown != "distance" or back != left or taken != left.slice(0, 3):
		return "up and back at the helm: [lock, target, side, distance] %s, flown by %s, then %s, taken over %s" % [left, flown, back, taken]
	return "" if turned < 5.0 else "back at the helm in free flight the nose swings %.0f degrees" % turned


## H goes through the sides the pilot names, never to one the game picks: BEST
## SIDE showed the bare belly and the ship was lost (vision, 25 Dec).
func _sides_of_h() -> String:
	var said := PackedStringArray()
	var was: Vector3 = _me.helm_face
	ctl.stance_face = -1   # your own pose: the first press is the nose
	for press in 6:
		var e := InputEventKey.new()
		e.keycode = KEY_H
		e.physical_keycode = KEY_H
		e.pressed = true
		ctl._unhandled_input(e)
		said.append(ctl.stance_face_name())
		await _wait(0.2)
		if press > 0 and was.is_equal_approx(_me.helm_face):
			return "H at the helm: %s is named but not shown" % said[-1]
		was = _me.helm_face
	ctl.stance_face = -1
	return "" if " ".join(said) == "NOSE LEFT SIDE RIGHT SIDE TOP BELLY NOSE" else "H at the helm goes through %s" % " > ".join(said)


## A boarder falls: two seconds of small words, on no plate and no key row.
func _boarder_down() -> String:
	var hud: Control = ctl.walk_hud
	var spot := ShipInterior.tile_center(_far_spot())
	arena._put_on_foot(1, _me.ship_id, spot)
	arena.crew[RAIDER] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[RAIDER] = [_me.ship_id, spot, 0.0]
	arena._kill(RAIDER)
	await _wait(0.2)
	await _snap("boarder_down")
	var at: Rect2 = hud.down_drawn
	var on: Array = hud.rows_drawn.filter(func(r): return (r[1] as Rect2).intersects(at))
	await _wait(2.2)
	arena.crew.erase(RAIDER)
	if not at.has_area() or not on.is_empty():
		return "BOARDER DOWN at %s, on %s" % [at, on]
	return "BOARDER DOWN does not go" if hud.down_drawn.has_area() else ""


## A boarder at your controls: the arrow leads there, not to the hole beside
## you, and nothing reads calm though nobody shoots at the ship.
func _boarder_breaks() -> String:
	var at := _far_spot()
	var brain := ShipInterior.seat_tile(_me, "helm")
	var room := func(t: Vector3i) -> int: return ShipInterior.tiles(_me)[t][0]
	var holes: Array = ShipInterior.tiles(_me).keys().filter(func(t): return ShipInterior.walkable(_me, t) and room.call(t) != room.call(at) and room.call(t) != room.call(brain))
	holes.sort_custom(func(a, b): return a.distance_squared_to(at) < b.distance_squared_to(at))
	var foe_at: Vector3 = _foe.global_position
	_foe.global_position = _me.global_position + Vector3(0, 0, -9000)
	_me.target_id = 0
	_me.battle_left = 0.0
	_me.last_hit = -100.0
	_me.set_meta("foe_hit_t", -100.0)   # the case before may have left a fight
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(at))
	ctl.walk_hud._i_flew = 0
	var said := []
	for breaks: String in ["", "sabotage|COCKPIT|0.3"]:
		arena.crew[RAIDER] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		arena._sync_crew.rpc(arena.crew)
		var till := Time.get_ticks_msec() + 2600
		while Time.get_ticks_msec() < till:
			_me.breaches = {holes[0]: 0.0}
			arena.avatar_pos[RAIDER] = [_me.ship_id, ShipInterior.tile_center(brain), 0.0, breaks]
			await get_tree().process_frame
		said.append([over.troubles_said.slice(0, 1), CrewLine.outside_title(arena, _me)[0], CrewLine.state(arena, _me)[0]])
	await _snap("boarder_breaks")
	# Hurt: the words name the cure of now, also once the boarder is dead.
	var hurt := []
	arena.crew[1].hp = 0.3 * Skill.top_hp(arena.crew[1])
	await _wait(0.3)
	hurt.append(ctl.plates.now.get("text", ""))
	arena.crew.erase(RAIDER)
	arena.avatar_pos.erase(RAIDER)
	await _wait(0.3)
	hurt.append(ctl.plates.now.get("text", ""))
	arena.crew[1].hp = Skill.top_hp(arena.crew[1])
	arena.crew.erase(RAIDER)
	arena.avatar_pos.erase(RAIDER)
	_me.breaches = {}
	var calm := CrewLine.boarded(arena, _me)
	_foe.global_position = foe_at
	if said[1] != [["BOARDER"], "YOUR SHIP · FIGHT", "fight"] or said[0].slice(1) != ["YOUR SHIP · FIGHT", "fight"] or calm:
		return "a boarder breaks the cockpit: [arrow, picture, line] = %s, still boarded after = %s" % [said, calm]
	if hurt != ["LOW HEALTH: get away from the boarders", "LOW HEALTH: stand in the MEDBAY to heal"]:
		return "low health with a boarder aboard, then without: %s" % [hurt]
	return ""


## In a fight no row offers to mend a scratch; where batteries are handed out
## the same key does not bolt the door; a crewmate's seat is no free station.
func _rows() -> String:
	_foe.global_position = _me.global_position + Vector3(0, 0, -120)
	var src: int = range(_me.types.size()).filter(func(i): return Defs.MODULES.get(_me.types[i], {}).has("power_out"))[0]
	var spot = null
	for q: Vector3i in ShipInterior.tiles(_me):
		var c := ShipInterior.tile_center(q)
		if spot == null and ShipInterior.walkable(_me, q) and ShipInterior.can_stand(_me, c) and ShipInterior.in_reach(_me, c, src) and not ShipInterior.nearest_door(_me, c, 2.2).is_empty():
			spot = c
	if spot == null:
		return "no door by the reactor to test with"
	arena._put_on_foot(1, _me.ship_id, spot)
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.3)
	var door: Vector4i = ShipInterior.nearest_door(_me, spot, 2.2)[0]
	if ctl._can_lock(_me, door):
		return "the key that takes a battery bolts the door"
	for c: Array in [[0.95, false], [0.5, true]]:
		_me.hp[src] = _me.max_hp[src] * c[0]
		await _wait(0.2)
		if ctl.trifle(_me, src) == c[1]:
			return "a part at %d %% in a fight: offered %s" % [roundi(c[0] * 100), not c[1]]
	_me.hp[src] = _me.max_hp[src]
	# Nobody at any station: the arrow names an empty one. A crewmate at each: it
	# says whose place it is.
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(_far_spot()))
	await _wait(0.5)
	var bare: String = over.job_said
	_me.set_meta("dev_people", Array(_me.seats()))
	await _wait(0.5)
	var word: String = over.job_said
	await _snap("bot_seats")
	_me.remove_meta("dev_people")
	await _wait(0.1)
	if not (bare.contains("free station") or bare.contains("fly the ship")):
		return "nobody at any station, and the arrow says '%s'" % bare
	return "a crewmate at every station, and the arrow says '%s'" % word if word.contains("free station") or word.contains("fly the ship") else ""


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
	if int(arena.crew[1].get("walk", 0)) == 0:   # run alone: at the helm the plate is laid narrower, in two lines
		arena._put_on_foot(1, _me.ship_id, ShipInterior.open_spot(_me, ShipInterior.seat_tile(_me, "helm"), ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm"))))
		await _wait(0.5)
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
		_foe.drones_down.append_array(PackedStringArray(arena.drone_seats(_foe).slice(1)))   # an arrow leads only to the last one (vision, 29 Dec)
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
				await _snap("below_%s_%d_%d" % ["up" if up else "down", int(off * 10), k])
				if DronesLeft.places(arena, _foe).any(func(p: Array) -> bool: return ShipInterior.tile_of(p[0]).y == deck):
					continue   # one has climbed over to my deck: not the case meant here
				tried[up] = int(tried.get(up, 0)) + 1
				if not over.drone_said.ends_with("up" if up else "down"):
					return "a bot %s: the arrow says '%s'" % ["above" if up else "below", over.drone_said]
				# It stands at the ladder, not somewhere beyond it.
				# The new Vanguard has two that lead up side by side: either will do.
				var rp: Array = foot.map(func(t: Vector3i) -> Vector2:
					var rung := RoomSeal.ladder_at(_foe, t, t + Vector3i(0, 1 if up else -1, 0))
					return ctl._range.main_cam().unproject_position(_foe.interior.global_transform * (rung + Vector3(0, 0.9 - ShipInterior.BODY_Y, 0))))
				if off < 1.5 and not Clarity._pointers.is_empty() and Clarity._pointers.all(func(q): return rp.all(func(r: Vector2) -> bool: return r.distance_to(r.clamp(q[1].position, q[1].end)) > 80.0)):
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
	_foe.house_drones = {}   # a watch drone is counted, also here (29 Dec): this case is about people alone
	_foe.set_meta("bots_gone", true)   # nor is a bot to sit down in the seat Cleo leaves
	arena.crew[9610].seat = "gun2"
	ctl._walk_pos = ShipInterior.tile_center(ShipInterior.seat_tile(_foe, "helm"))
	arena.avatar_pos[1] = [_foe.ship_id, ctl._walk_pos, 0.0]
	await _wait(0.4)
	await _snap("enemy_cockpit")
	var said := str(ctl.walk_info)
	if bad == "" and (said.contains("CREW ABOARD") or not said.contains("take this ship")):
		bad = "at an enemy cockpit with people aboard it says %s" % said
	if bad == "" and not arena.capture_block(_foe, arena.crew[1].team).begins_with("NOT YET: somebody of theirs"):
		bad = "no watch drone, people aboard, and the try is told '%s'" % arena.capture_block(_foe, arena.crew[1].team)
	_foe.remove_meta("bots_gone")
	_foe.types[b] = was
	arena.set_physics_process(true)
	for k in 3:
		arena.crew.erase(9610 + k)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	return bad

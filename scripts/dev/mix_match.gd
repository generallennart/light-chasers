extends Node
## Dev: what a galaxy match sounds like (specs/sound-galaxy-mix-plan.md), written
## down by MixProbe for tools/mix_check.py and tools/nag_check.py.
##   -- --offline --galaxy --seed=5 --bots=1 --no-loading --quality=0 --mix-match=long|seat|foot|builder|air [--mix-probe=FILE.jsonl]
## long = an ordinary person's match: DAY, WAR with --mix-day=war or WHOLE, aboard ships their bots fly (needs --ride).
## air = LOW AIR just as a ship blows up beside us.
## seat, foot, builder = the worst minute, at our own base: work, then an attack on the
## base and on us, two alarms, a friend's death, then ours.

const Crew := 901   # flies on while we walk about

## [until minute, where we are]
const DAY := [[9.0, "farmer"], [12.0, "builder"]]
## The other half, --mix-day=war: warships at once, or a bot team has none for ten minutes.
const WAR := [[10.0, "warship"], [12.0, "yard"]]
## --mix-day=whole: a match's own course. --mix-seat=gun1: at a gun once we are on the warship.
const WHOLE := [[4.0, "farmer"], [4.7, "yard"], [16.0, "warship"]]
const PEACE := 270.0       # s of it before the first raid
const RAID_EVERY := 150.0   # s: two of theirs come to our base, and our two lost ones are there again
const RAIDERS := ["Vanguard", "Ranger"]

var arena: Node
var part := "long"
var scale := 1.0   # --mix-scale=0.1: the same day in a tenth of the time
var blind := "--blind" in OS.get_cmdline_user_args()   # sound only, several times as fast
var _t := 0.0
var _where := ""
var _gun := "helm"
var _ship := 0
var _hold := Callable()


func _ready() -> void:
	process_physics_priority = 1000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mix-match="):
			part = a.trim_prefix("--mix-match=")
		if a.begins_with("--mix-seat="):
			_gun = a.trim_prefix("--mix-seat=")
		if a.begins_with("--mix-scale="):
			scale = float(a.trim_prefix("--mix-scale="))
		if a.begins_with("--mix-probe="):
			var probe: Node = load("res://scripts/dev/mix_probe.gd").new()
			probe.path = a.trim_prefix("--mix-probe=")
			add_child(probe)
	if blind:
		RenderingServer.render_loop_enabled = false
		Engine.physics_ticks_per_second = 30
	(_long if part == "long" else _worst).call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _say(t: String) -> void:
	print("MIX MATCH %.1f s  %s" % [_t, t])


func _physics_process(d: float) -> void:
	_t += d
	if blind and Engine.get_physics_frames() % 30 == 0:
		get_viewport().disable_3d = true
		for l in get_tree().root.find_children("*", "CanvasLayer", true, false):
			l.visible = false
		for v in get_tree().root.find_children("*", "SubViewport", true, false):
			v.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _hold.is_valid():
		_hold.call()
	var s = arena.ships.get(_ship)
	if part == "long" and s != null and is_instance_valid(s) and s.alive and str(arena.crew[1].get("seat", "")) != "" and int(arena.crew[1].ship) == _ship:
		var st: String = arena.crew[1].seat
		s.inputs[st] = arena.Bot.think(s, st, arena)   # we sit there, a bot's hands fly


# --- The long match -------------------------------------------------------------

func _long() -> void:
	await _wait(3.0)
	var me: Dictionary = arena.crew[1]
	var said := -1
	var raid := 0.0
	var whole := "--mix-day=whole" in OS.get_cmdline_user_args()
	var war := whole or "--mix-day=war" in OS.get_cmdline_user_args()
	if whole:
		raid = PEACE
	for step in WHOLE if whole else (WAR if war else DAY):
		_say("minute %.1f: %s" % [_t / 60.0, step[1]])
		while _t < step[0] * 60.0 * scale:
			if arena.match_rules != null and arena.match_rules.winner != -2:
				_say("the match is over")
				get_tree().quit()
				return
			if float(me.get("dead", 0.0)) <= 0.0:
				_be(step[1])
			me = arena.crew[1]
			if war and _t >= raid:
				raid += RAID_EVERY
				_raid(int(me.team))
			await _wait(1.0)
			if int(_t) / 30 != said:
				said = int(_t) / 30
				var on = arena.ships.get(_ship)
				if on != null and is_instance_valid(on):
					_say("  %s: %s, %d m/s, %d in the hold" % [on.display_name(), on.get_meta("farm_state", "-"), roundi(on.velocity.length()), roundi(arena.economy.used(_ship))])
		if MatchBuilder.showing():
			MatchBuilder.of(arena).close()
	print("MIX MATCH DONE")
	get_tree().quit()


func _raid(team: int) -> void:
	var b: Node = arena.economy.team_bases(team)[0]
	var side: Vector3 = b.global_basis.x
	for t in [team, 1 - team]:
		for k in RAIDERS.size():
			if arena.ships.values().any(func(o): return o.alive and o.team == t and o.design_name == RAIDERS[k]):
				continue
			var off: float = b.radius + (250.0 if t == team else 1100.0)
			arena.spawn_ship_at(t, RAIDERS[k], DesignLib.get_design(RAIDERS[k]), b.global_position + side * off + Vector3(0, 60.0, 180.0 * k), 0.0, int(b.system))
	_say("a raid on our base")


func _be(where: String) -> void:
	var me: Dictionary = arena.crew[1]
	if where == "builder":
		if not MatchBuilder.showing():
			var no: String = MatchBuilder.of(arena).open()
			if no == "":
				_say("in the builder")
		return
	if MatchBuilder.showing():
		return
	var s = arena.ships.get(_ship)
	if where == _where and s != null and is_instance_valid(s) and s.alive and (int(me.get("ship", 0)) == _ship or int(me.get("walk", 0)) == _ship):
		return
	if where == "yard":
		var base: Node = arena.economy.team_bases(me.team)[0]
		_ship = base.ship_id
		arena._put_on_foot(1, _ship, DockSound._yard_spot(base) + Vector3(0, 0, 3))
	else:
		var best: Node = null
		var any: Node = null   # none of that kind yet: aboard whatever flies
		for id in arena.ships:
			var o = arena.ships[id]
			if not o.alive or o.team != me.team or o.design.get("base", false) or arena.economy.is_parked(id):
				continue
			if any == null or o.cells.size() > any.cells.size():
				any = o
			if Array(o.types).any(func(ty): return Defs.family(ty) == "mining") == (where == "farmer") and (best == null or o.cells.size() > best.cells.size()):
				best = o
		if best == null and where == "farmer" and not arena.economy.team_bases(me.team).is_empty():   # ours prints none while a person is in it
			var base: Node = arena.economy.team_bases(me.team)[0]
			best = arena.ships[arena.spawn_ship_at(me.team, "Gleaner", DesignLib.get_design("Gleaner"), base.global_position + base.global_basis.x * (base.radius + 90.0), 0.0, int(base.system))]
		if best == null:
			if any == null or int(me.get("ship", 0)) == any.ship_id:
				return
			best = any
		_ship = best.ship_id
		arena._put_in_seat(1, _ship, _gun if where == "warship" and _gun in best.seats() else "helm")
	_where = where if where != "farmer" or Array(arena.ships[_ship].types).any(func(ty): return Defs.family(ty) == "mining") else ""
	arena._sync_crew.rpc(arena.crew)
	_say("%s: %s, %s" % [where, arena.ships[_ship].display_name(), arena.crew[1].get("seat", "on foot")])


# --- The worst minute -----------------------------------------------------------

func _tough(s: Node, k: float) -> void:
	for i in s.types.size():
		s.max_hp[i] *= k
		s.hp[i] = s.max_hp[i]


## Beside `at`, nose on it, and still.
func _keep(s: Node, spot: Vector3, at: Vector3) -> void:
	if s == null or not is_instance_valid(s) or not s.alive:
		return
	s.global_position = spot
	s.velocity = Vector3.ZERO
	s.global_basis = Basis.looking_at((at - spot).normalized(), Vector3.UP)


func _worst() -> void:
	await _wait(4.0)
	var econ: Node = arena.economy
	var team: int = arena.crew[1].team
	var base: Node = econ.team_bases(team)[0]
	var sys := int(base.system)
	var yard: Vector3 = base.to_global(DockSound._yard_spot(base))
	var out: Vector3 = (yard - base.global_position).normalized() if yard.distance_to(base.global_position) > 1.0 else base.global_basis.x
	var side := out.cross(Vector3.UP).normalized()
	var gleaner := DesignLib.get_design("Gleaner")
	# At our dock, unloading, while our laser cuts a wreck beside it and the yard prints; a friend lies next to us.
	var heap: Vector3 = base.global_position + out * (base.radius + 125.0)
	econ.add_wreck(heap, 12.0, {"ferrite": 900.0}, -1, null, true, [], Basis.IDENTITY, sys)
	var dock: Vector3 = base.global_position + out * (base.radius + 60.0) - side * 90.0
	var me: Node = arena.ships[arena.spawn_ship_at(team, "Gleaner", gleaner, base.global_position + out * (base.radius + 60.0), 0.0, sys)]
	var friend: Node = arena.ships[arena.spawn_ship_at(team, "Gleaner", gleaner, dock, 0.0, sys)]
	var mine: Vector3 = base.global_position + out * (base.radius + me.radius + 40.0)
	var foes: Array[Node] = []
	var aim := [base]
	await _wait(0.5)
	_tough(me, 60.0)
	_tough(friend, 60.0)
	if part == "foot":
		arena.crew[Crew] = {"team": team, "ship": me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
		arena._put_on_foot(1, base.ship_id, DockSound._yard_spot(base) + Vector3(0, 0, 3))
	else:
		arena._put_in_seat(1, me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	econ.set_materials(base, {"ferrite": 500.0, "volatiles": 500.0, "lumen": 200.0, "biomass": 200.0})
	econ.order_print(team, "Dart")
	econ.store().put(friend, "ferrite_ore", 400.0)
	econ.store().put(me, "ferrite_ore", 400.0)
	_hold = func() -> void:
		_keep(me, mine, heap)
		_keep(friend, dock, base.global_position)
		for k in foes.size():
			var f := foes[k]
			if is_instance_valid(f) and f.alive:
				f.target_id = aim[0].ship_id if is_instance_valid(aim[0]) else base.ship_id
				_keep(f, base.global_position - out * 80.0 + side * (base.radius + 320.0) + Vector3(0, 90.0 * k, 0), aim[0].global_position if is_instance_valid(aim[0]) else base.global_position)
	await _wait(2.0)
	if part == "builder":
		_say("in the builder: '%s'" % MatchBuilder.of(arena).open())
	if part == "air":   # the air goes in the very moment a ship blows up beside us
		_blow(friend)
		await _wait(1.6)
		_say("the air goes in the bang")
		await _air_goes(6.0)
		await _wait(2.0)
		get_tree().quit()
		return
	_say("work: we unload, our laser cuts a wreck, the yard prints")
	await _wait(15.0)
	_say("two ships attack the base")
	for d in ["Vanguard", "Ranger"]:
		var f: Node = arena.ships[arena.spawn_ship_at(1 - team, d, DesignLib.get_design(d), base.global_position - out * 80.0 + side * (base.radius + 320.0) + Vector3(0, 90.0 * foes.size(), 0), 0.0, sys)]
		_tough(f, 60.0)
		foes.append(f)
	await _wait(16.0)
	if part == "builder":
		_say("the base still under fire, the builder %s" % ("open" if MatchBuilder.showing() else "closed"))
		await _wait(20.0)
	else:
		_say("they turn on us")
		aim[0] = me
		await _wait(8.0)
		_say("reactor low and the air going, both at once")
		for i in me.types.size():
			if Defs.family(me.types[i]) == "reactor":
				me.set_module_hp.rpc(i, me.max_hp[i] * 0.25)
		await _air_goes(8.0)
		await _wait(3.0)
	_say("our friend's ship dies")
	_blow(friend)
	await _wait(7.0)
	_say("ours dies")
	aim[0] = base
	_blow(me)
	await _wait(8.0)
	print("MIX MATCH DONE")
	get_tree().quit()


## Its reactor goes and it blows up, crew and all.
func _blow(s: Node) -> void:
	if not is_instance_valid(s) or not s.alive:
		return
	s.alive = false
	s.destroyed.emit(s)
	await _wait(0.1)
	if is_instance_valid(s) and s.wreck >= 0.0:   # it would have stayed as a wreck
		arena._ship_blows(s)


## No air in the room we are in, and it stays out, for `secs`.
func _air_goes(secs: float) -> void:
	var w: Array = Skill.at(arena, 1)
	if w.is_empty():
		return
	var s: Node = arena.ships[w[0]]
	for k in int(secs * 20.0):
		s.breaches = {w[1]: 0.1}
		for q in s.air:
			s.air[q] = 10.0
		await get_tree().process_frame
	s.breaches = {}

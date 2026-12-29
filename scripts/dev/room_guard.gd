extends "res://scripts/dev/lock_shots.gd"
## The ship bar tells which room boarders break into where shots fall and
## who is good at what (specs/hud-doors-shots-hold-xp-plan.md, 1, 2 and 4). Needs a display (xvfb):
##   --offline --bots=0 --scenario=1 --no-loading --my-ship=Ranger --enemy-ship=Vanguard --room-guard[=DIR]

const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080)]
const RAIDER := 88
const DANA := 77

var ctl: Node
var bar: Control
var _me: Node
var _size: Vector2i
var _key = null   # the door being broken
var _hurt := 0.4
var _spot: Vector3
var _air := 100.0
var _thin := -1.0   # the air of my own room, held there
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	BayDrones.SHELVED = []   # its row and chips stay checked
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--room-guard="):
			_dir = a.trim_prefix("--room-guard=")
	add_child(_view)
	_run.call_deferred()


func _physics_process(_d: float) -> void:
	if not is_instance_valid(_me):
		return
	_me.oxygen = _air
	_me.fire_clock = 0.0   # a set fire never creeps on: once in 300 it reached your feet as the far one was looked at
	if _thin >= 0.0:
		_me.air[ShipInterior.seat_tile(_me, "helm")] = _thin
	if arena.crew.has(RAIDER):
		arena.avatar_pos[RAIDER] = [_me.ship_id, _spot, 0.0]
	if _key != null:
		arena._door_hurt[[_me.ship_id, _key]] = _hurt
		arena._door_hit[[_me.ship_id, _key]] = arena._time
		arena._show_door_work(_me, _key)


func _snap(what: String) -> void:
	await _view.still("" if _dir == "" else "%s/%s_%d.png" % [_dir, what, _size.x])


## A door and the two tiles it joins, [key, tile outside, tile behind]:
## into a corridor, or into the room of family `fam`.
func _find(fam: String) -> Array:
	for k: Vector4i in ShipInterior.door_edges(_me):
		if ShipInterior.is_hatch(k):
			continue
		var ts: Array = ShipInterior.door_tiles(k)
		for flip in [0, 1]:
			var on: Array = ShipInterior.tiles(_me).get(ts[1 - flip], [])
			if not on.is_empty() and Defs.family(_me.types[on[0]]) == fam:
				return [k, ts[flip], ts[1 - flip]]
	return []


func _row(key: String) -> Dictionary:
	for g in bar._sys:
		if g.key == key:
			return g
	return {}


func _attack(d: Array) -> void:
	arena._set_door(_me, d[0], ShipInterior.DOOR_CLOSED)
	_me.locked_doors = {d[0]: true}
	arena.crew[RAIDER] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_spot = ShipInterior.tile_center(d[1])
	_hurt = 0.4
	_key = d[0]


func _run() -> void:
	await _wait(2.5)
	ctl = arena.controller
	bar = ctl.ship_bar
	_me = arena.ships[arena.crew[1].ship]
	Net.players[RAIDER] = "Raider"
	for id in arena.ships:
		if arena.ships[id] != _me:
			arena.ships[id].global_position += Vector3(0, 0, -900)
		arena.ships[id].set_meta("tutorial_safe", true)
	# Never more than three swells a second, never dark, never a jump.
	var bad := ""
	var tops := []
	for i in 152:
		var t := i * 0.05
		if absf(RoomAlarm.loud(t + 0.05) - RoomAlarm.loud(t)) > 0.2:
			bad = "the swell jumps at %.2f s" % t
		if RoomAlarm.loud(t) > RoomAlarm.loud(t - 0.05) and RoomAlarm.loud(t) >= RoomAlarm.loud(t + 0.05):
			tops.append(t)
	for i in range(1, tops.size()):
		if tops[i] - tops[i - 1] < 0.34:
			bad = "two swells within %.2f s" % (tops[i] - tops[i - 1])
	for size: Vector2i in SIZES:
		if bad != "":
			break
		_size = size
		get_window().size = size
		await _wait(0.3)
		bad = await _doors()
		if bad == "":
			bad = await _lost_air()
		if bad == "":
			bad = await _shots()
		if bad == "":
			bad = await _skills()
		if bad == "":
			bad = await _drones()
		if bad == "":
			bad = await _seats()
		if bad == "":
			bad = await preload("res://scripts/dev/notice_check.gd").run(self, _me, ["gun1"])
	print("ROOM GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


func _doors() -> String:
	for fam in ["medbay", "hull"]:
		var d := _find(fam)
		if d.is_empty():
			return "no door into a %s" % fam
		# Its row before, so nothing is told too early.
		if _row(fam).get("word", "") != "":
			return "the %s row says '%s' before anything happens" % [fam, _row(fam).word]
		_attack(d)
		await _wait(0.4)
		var g := _row(fam)
		if g.get("word", "") != "DOOR" or not g.has("door") or g.door.k != d[0] or g.door.tile != d[2]:
			return "a door into the %s is being broken, its row is %s" % [fam, g]
		if g.door.secs != RoomAlarm.secs(_me, d[0]) or absi(g.door.secs - 6) > 1:
			return "4 of 10 s are gone, the row says %d s" % g.door.secs
		var hurt: Array = bar._sys.filter(func(o): return o.has("door"))
		if hurt.size() != 1:
			return "one door is attacked, %d rows say so" % hurt.size()
		await _snap("door_" + fam)
		# Nobody has eyes on the raider: the chip says the true room all the same
		# (vision, 24 Dec), the plan no spot. (The pilot sits two rooms away; then
		# the control room's cameras.)
		var chip: Array = bar._crew.filter(func(e): return e.foe)
		if chip.size() != 1 or chip[0].where == "" or chip[0].where != ctl.boarder_room(_me, chip[0].peer) or chip[0].tile != null:
			return "an unseen boarder's chip reads %s" % [chip]
		arena.crew[1].seat = "control"
		await _wait(0.3)
		chip = bar._crew.filter(func(e): return e.foe)
		arena.crew[1].seat = "helm"
		if chip[0].where == "" or chip[0].tile == null:
			return "the cameras see the boarder, the chip says %s" % [chip]
		await _wait(2.2)
		# A fire in the same room: the door keeps the line.
		_me.fires[d[2]] = 1.0
		await _wait(0.3)
		if _row(fam).word != "DOOR":
			return "a fire took the line from the door (%s)" % _row(fam).word
		_me.fires = {}
		# They let go: the row is itself again.
		_key = null
		await _wait(0.9)
		if not _row(fam).is_empty() and _row(fam).word != "":
			return "nobody is at the door, and the row says '%s'" % _row(fam).word
		# Broken: said, still, and over after 4 s.
		_key = d[0]
		await _wait(0.4)
		_key = null
		arena._door_hurt.clear()
		arena._door_hit.clear()
		arena._set_door(_me, d[0], ShipInterior.DOOR_BROKEN)
		_me.door_work = {}
		await _wait(0.4)
		if _row(fam).get("word", "") != "DOOR BROKEN":
			return "the door is through, the %s row says '%s'" % [fam, _row(fam).get("word", "")]
		await _snap("door_broken_" + fam)
		if _size == SIZES[0]:
			await _wait(RoomAlarm.BROKEN_SAYS)
			if _row(fam).get("word", "") != "":
				return "DOOR BROKEN stays"
		bar._doors.clear()
		arena._set_door(_me, d[0], ShipInterior.DOOR_CLOSED)
		_me.locked_doors = {}
	arena.crew.erase(RAIDER)
	arena.avatar_pos.erase(RAIDER)
	return ""


func _tab(down: bool) -> void:
	super(down)
	await _wait(0.5)


## Signs of experience (part 4 of the plan): the best skill, from level 2.
func _skills() -> String:
	var me: Dictionary = arena.crew[1]
	me.skill = {"fix": [1, 0.0], "fight": [1, 0.0], "carry": [1, 0.0]}
	Net.players[DANA] = "Dana"
	arena.crew[DANA] = {"team": _me.team, "ship": _me.ship_id, "seat": "control", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {},
		"skill": {"fix": [1, 50.0], "fight": [3, 0.0], "carry": [2, 0.0], "station": [1, 0.0]}}
	await _wait(0.4)
	if bar.skills_drawn.has(1) or bar.skills_drawn.get(DANA) != [["fight", 3]]:
		return "at 1,1,1 and 1,3,2 the chips show %s" % bar.skills_drawn
	arena.crew[DANA].skill.carry = [3, 0.0]
	await _wait(0.3)
	if bar.skills_drawn.get(DANA) != [["fight", 3]]:
		return "an equal level swapped the sign (%s)" % bar.skills_drawn
	# A long name keeps twelve letters, its level mark gives way first.
	Net.players[DANA] = "Dana the long-named"
	await _wait(0.4)
	await _snap("long_name")
	if not str(bar.names_drawn.get(DANA, "")).begins_with("Dana the lon") or bar.skills_drawn.has(DANA):
		return "a long name reads '%s' beside the marks %s" % [bar.names_drawn.get(DANA, ""), bar.skills_drawn.get(DANA)]
	# I get better on foot, with a fire aboard: said once it is out.
	var spot := Vector3i((_me.cell_pos(_me.types.find("reactor")) / _me.CELL).round()) if "reactor" in _me.types else ShipInterior.seat_tile(_me, "helm")
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(_me, spot)))
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.2)
	_me.fires[spot] = 1.0
	me = arena.crew[1]
	me.skill.fix = [1, 199.0]
	Skill.earn(arena, 1, "fix", 1.0)
	await _wait(0.2)
	if SkillSigns.line(me) != "" and not _me.fires.is_empty():
		return "praise during a fire"
	_me.fires = {}
	await _wait(0.6)
	if SkillSigns.line(me) != "FIX 2: you mend 50 % faster":
		return "a new level is not said ('%s')" % SkillSigns.line(me)
	await _snap("skill_up")
	if bar.skills_drawn.get(1) != [["fix", 2]] or not SkillSigns.fresh("fix"):
		return "my new level is not on my chip (%s)" % bar.skills_drawn
	await _tab(true)
	await _snap("skill_tab")
	var all: Array = bar.skills_drawn.get(DANA, [])
	if not str(bar.names_drawn.get(DANA, "")).begins_with("Dana the lon"):
		return "Tab cuts a name to '%s'" % bar.names_drawn.get(DANA, "")
	await _tab(false)
	if all != [["fix", 1], ["fight", 3], ["carry", 3], ["station", 1]]:
		return "Tab shows %s" % [all]
	if _size == SIZES[0]:
		await _wait(SkillSigns.SAID)
		if SkillSigns.line(me) != "":
			return "the line stays"
	# A lone I in a cap has serifs, no other letter does (weapons, 24 Dec).
	var kf := ThemeDB.fallback_font
	if Clarity.key_serifs(kf, "I", 13).size() != 2 or Clarity.key_serifs(kf, "HOLD I", 13).size() != 2 or not Clarity.key_serifs(kf, "F1", 13).is_empty() or not Clarity.key_serifs(kf, "HOLD SHIFT", 13).is_empty():
		return "the key I has no serifs"
	# A good gunner's extra pip on the gun's load.
	var gun := range(_me.types.size()).filter(func(i): return _me.seat_of[i] == "gun1" and Supply.source_of(_me, i) == i)
	if gun.is_empty():
		return "the test ship has no gun with a load of its own"
	arena.crew[DANA].seat = "gun1"
	arena.crew[DANA].skill["station"] = [2, 0.0]
	_me.shots_saved = {gun[0]: 0.6}
	await _wait(0.4)
	await _snap("gunner_saves")
	if not is_equal_approx(float(bar.saved_drawn.get(gun[0], -1.0)), 0.6):
		return "the gunner saved up 0.6 of a shot, the row shows %s" % bar.saved_drawn
	_me.shots_saved = {}
	arena.crew.erase(DANA)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.6)
	return ""


## No air in the cockpit: a seated pilot is told at the centre, with the key
## that saves them, on no window; sealed, the alarm ends at once.
func _lost_air() -> String:
	var hud: Control = ctl.walk_hud
	var t := ShipInterior.seat_tile(_me, "helm")
	if not hud.air_drawn.is_empty():
		return "good air, and the centre says %s" % [hud.air_drawn]
	_thin = 2.0
	_me.breaches = {t: 0.0}
	await _wait(0.4)
	var got: Array = hud.air_drawn
	await _snap("no_air_seat")
	if got.size() != 4 or not str(got[0]).begins_with("NO AIR HERE IN ") or got[1] != [Keybinds.fmt("{man}").to_upper(), "stand up and seal the hull breach"]:
		return "a seated pilot without air reads %s" % [got]
	await _wait(Hazards.SUFFOCATE_AFTER)   # the count is over: now it hurts
	if hud.air_drawn.size() != 4 or hud.air_drawn[0] != "THIS ROOM: NO AIR":
		return "a pilot out of air reads %s" % [hud.air_drawn]
	var r: Rect2 = got[2]
	if Clarity.card_windows.any(func(c): return c.intersects(r)) or not hud.get_viewport_rect().encloses(r) or absf(r.get_center().x - hud.size.x / 2.0) > hud.size.x * 0.2:
		return "the NO AIR plate at %s lies on a window or off the centre" % r
	_me.breaches = {}
	await _wait(0.4)
	await _snap("air_returning")
	var said := str(_row("helm").word)
	_thin = -1.0
	_me.air[t] = 100.0
	# Fire at the seat: the same plate, over the rest.
	_me.fires = {t: 0.6}
	await _wait(0.3)
	var fire: Array = hud.air_drawn
	await _snap("fire_seat")
	arena.crew[1].hp = Defs.CREW_HP * 0.2
	_me.fires = {t: 0.6}
	await _wait(0.15)
	var dying: Array = hud.air_drawn
	await _snap("dying_seat")
	arena.crew[1].hp = Defs.CREW_HP
	if dying.size() != 4 or dying[1][1] != "stand up: you are dying here" or dying[3] > 0.25 or fire[3] < 0.5:
		return "nearly dead at a burning seat you read %s, before %s" % [dying, fire]
	_me.fires = {}
	await _wait(0.3)
	if fire.size() != 4 or fire[0] != "THIS ROOM: FIRE" or not str(fire[1][1]).begins_with("stand up"):
		return "a pilot whose seat burns reads %s" % [fire]
	# On foot at the hole: its words keep clear of the seat's key cap.
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
	arena._sync_crew.rpc(arena.crew)
	_thin = 2.0
	_me.breaches = {t: 0.0}
	for q in _me.air:
		_me.air[q] = 3.0
	await _wait(1.0)
	var foot: Array = hud.air_drawn
	await _snap("no_air_foot")
	_me.breaches = {}
	_thin = -1.0   # a fire needs air
	for q in _me.air:
		_me.air[q] = 100.0
	_me.fires = {t: 0.8}
	await _wait(0.4)
	var hot: Array = hud.air_drawn
	await _snap("fire_foot")
	var below: Array = hud.rows_drawn.map(func(r): return str(r[0])).filter(func(r): return hud.is_danger_row(r))
	if below.size() != 1 or not below[0].begins_with("FIRE: ") or not below[0].ends_with("3x faster"):
		return "the plate has HOLD R for the fire, and the row under it says it again: %s" % [below]
	# In the same room but out of reach the key does another job: no key then
	# (QA r35, "THIS ROOM: FIRE, HOLD R" while R mended the gun).
	if hot.size() != 4 or hot[1][0] == "":
		return "a fire at your feet, and the plate offers no key: %s" % [hot]
	var far := _fire_out_of_reach()
	if far.is_empty():
		return "no room with a fire out of reach to test with"
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(far[0]))
	for k in 8:
		_me.fires = {far[1]: 0.8}   # it does not creep nearer while we look
		await _wait(0.05)
	var off: Array = hud.air_drawn
	await _snap("fire_far")
	if off.size() != 4 or off[0] != "THIS ROOM: FIRE" or off[1] != ["", "step to the fire"]:
		return "a fire out of reach (%s from %s), and the plate says %s" % [far[1], far[0], off]
	var low: Array = ctl.walk_info.get("acts", []).filter(func(a): return "PUT OUT THE FIRE" in str(a[1]))
	if low.is_empty() or low[0][0] != "":
		return "a fire out of reach, and the bottom row offers a key: %s" % [ctl.walk_info.get("acts", [])]
	# On my way to the extinguisher the arrow gives the order: the plate only says it burns.
	var decks := []
	for i in _me.types.size():
		if _me.types[i] == "extinguisher":
			decks.append(ShipInterior.tile_of(ShipInterior.tile_center(_me.cells[i])).y)
	far = _fire_out_of_reach(decks)
	if far.is_empty():
		return "no room with a fire out of reach on a deck with an extinguisher (%s)" % [decks]
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(far[0]))
	for k in 8:
		_me.fires = {far[1]: 0.8}
		ctl._crew_overlay._cab_first = 1
		ctl._crew_overlay._cab_deck = far[0].y
		await _wait(0.05)
	print("[room] for the extinguisher: arrow '%s', plate %s" % [ctl._crew_overlay.job_said, hud.air_drawn])
	await _snap("fire_far_cabinet")
	if not ctl._crew_overlay.job_said.begins_with("EXTINGUISHER") or hud.air_drawn.is_empty() or hud.air_drawn[0] != "THIS ROOM: FIRE" or hud.air_drawn[1] != ["", ""]:
		return "sent for the extinguisher by '%s', and the plate says %s" % [ctl._crew_overlay.job_said, hud.air_drawn]
	ctl._crew_overlay._cab_first = 0
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
	_me.fires = {t: 0.8}
	await _wait(0.4)
	ctl._shot_incoming = true
	await _wait(0.2)
	await _snap("fire_incoming")
	if ctl._incoming_rect.size.x <= 0.0 or hud.air_drawn.is_empty() or (hud.air_drawn[2] as Rect2).intersects(ctl._incoming_rect):
		return "the fire plate %s lies on INCOMING %s" % [hud.air_drawn, ctl._incoming_rect]
	if ctl._incoming_rect.size.y > 30.0 or "\n" in ctl._incoming.text:
		return "on foot INCOMING is not one small line: '%s', %s" % [ctl._incoming.text, ctl._incoming_rect]
	if not ctl._incoming_back.is_visible_in_tree() or absf(ctl._incoming_back.get_global_rect().position.x - ctl._incoming_rect.position.x) > 1.0:
		return "on foot INCOMING stands without its dark plate"
	var over: Node = ctl._crew_overlay
	var bar_at: Rect2 = over.get_global_transform_with_canvas() * (over.bar_named as Rect2)
	if over.bar_named.size.x <= 0.0 or bar_at.intersects(hud.get_global_transform_with_canvas() * (hud.air_drawn[2] as Rect2)):
		return "the fire plate %s cuts HEALTH over the head %s" % [hud.air_drawn, bar_at]
	ctl._shot_incoming = false
	# R held: healthy the plate waits, nearly dead it stands, alone.
	var held := []
	ctl.bot_keys[Keybinds.key("fix")] = true
	for share: float in [0.9, 0.2]:
		_me.fires = {t: 0.8}
		arena.crew[1].hp = Defs.CREW_HP * share
		await _wait(0.4)
		held.append([str(arena.avatar_job(1).get("kind", "")), hud.air_drawn.duplicate(), hud.rows_drawn.any(func(r): return hud.is_danger_row(str(r[0])) or "SEAL" in str(r[0]).to_upper())])
		await _snap("fire_held_%d" % roundi(share * 100))
		if share == 0.9 and not hud.rows_drawn.any(func(r): return str(r[0]).begins_with("FIRE: ")):
			return "at work on the fire, and no row counts it: %s" % [hud.rows_drawn]
	_me.fires = {}
	_thin = 2.0
	for q in _me.air:
		_me.air[q] = 3.0
	ctl.bot_keys.erase(Keybinds.key("fix"))   # one hold does one job (FixHold)
	await _wait(0.3)
	ctl.bot_keys[Keybinds.key("fix")] = true
	_me.breaches = {t: 0.1}
	arena.crew[1].hp = Defs.CREW_HP * 0.2
	await _wait(0.6)
	held.append([str(arena.avatar_job(1).get("kind", "")), hud.air_drawn.duplicate(), hud.rows_drawn.any(func(r): return hud.is_danger_row(str(r[0])) or "SEAL" in str(r[0]).to_upper())])
	await _snap("breach_held_20")
	ctl.bot_keys.erase(Keybinds.key("fix"))
	_me.breaches = {}
	arena.crew[1].hp = Defs.CREW_HP
	if held[0][0] != "fire" or not held[0][1].is_empty():
		return "putting out a fire in good health: %s" % [held[0]]
	for k in [1, 2]:
		if held[k][0] != ["fire", "breach"][k - 1] or held[k][1].is_empty() or held[k][1][1] != ["", ["you are dying: put out the fire", "you are dying: seal the hull breach"][k - 1] if held[k][1].size() > 1 and held[k][1][1][1] != hud.DYING_OUT else hud.DYING_OUT] or held[k][2] and held[k][1][1][1] == hud.DYING_OUT:
			return "R held and nearly dead: %s" % [held[k]]
	_thin = 2.0
	for q in _me.air:
		_me.air[q] = 3.0
	if hot.size() != 4 or hot[0] != "THIS ROOM: FIRE" or hot[1][1] != "put out the fire":
		return "on foot in a burning room you read %s" % [hot]
	for row: Array in hud.rows_drawn:
		if (row[1] as Rect2).intersects(bar.get_global_rect()):
			return "'%s' runs under the ship bar" % row[0]
	var gen: int = _me.types.find("o2")
	var cause := []
	if gen >= 0:
		var hp: float = _me.hp[gen]
		_me.hp[gen] = 0.0
		await _wait(0.5)
		cause = hud.air_drawn
		await _snap("no_air_made")
		_me.hp[gen] = hp
	_thin = -1.0
	for q in _me.air:
		_me.air[q] = 100.0
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.6)
	if foot.size() != 4 or foot[1][1] != "seal the hull breach":
		return "on foot without air you read %s" % [foot]
	if gen >= 0 and (cause.size() != 4 or not str(cause[1][1]).begins_with("O2 generator is broken: go there")):
		return "the O2 generator is broken and the plate says %s" % [cause]
	if not hud.air_drawn.is_empty() or said != "AIR RETURNING":
		return "sealed: the centre says %s, the cockpit's row %s" % [hud.air_drawn, said]
	return ""


func _shots() -> String:
	var med := _find("medbay")
	var hall := _find("hull")
	for d in [med, hall]:
		var a: Vector3 = ShipInterior.tile_center(d[2])
		arena._hand_shot_fx(_me.ship_id, a, a + Vector3(1, 0, 0), 1)
	_air = 45.0   # the longest line over the rows
	await _wait(0.3)
	if not _row("medbay").has("shot") or _row("medbay").word != "":
		return "a shot in the medbay, its row is %s" % _row("medbay")
	if not bar._loose_shot.begins_with("CORRIDOR") or bar._sys.any(func(g): return g.key == "hull"):
		return "a shot in the corridor: the line says '%s', rows %s" % [bar._loose_shot, bar._sys.map(func(g): return g.key)]
	await _snap("shots")
	if bar.head_rects.size() < 3:
		return "the line over the rows has %d parts" % bar.head_rects.size()
	for i in bar.head_rects.size():
		for j in i:
			if (bar.head_rects[i] as Rect2).intersects(bar.head_rects[j]):
				return "words over the rows overlap: %s" % [bar.head_rects]
		if (bar.head_rects[i] as Rect2).end.x > bar._base.x:
			return "words over the rows leave the bar"
	_air = 100.0
	# A Crystal's wall: the row says the seconds of its doors, calmly.
	var part: int = ShipInterior.tiles(_me)[med[2]][0]
	RoomSeal.start(_me, part)
	await _wait(0.4)
	var w := _row("medbay")
	if w.word != "CRYSTAL WALL" or w.wall != ceili(_me.seal_left[part]) or int(w.state) > 1:
		return "a closed medbay's row is %s" % w
	await _snap("crystal")
	_me.fires[med[2]] = 1.0
	await _wait(0.3)
	if _row("medbay").word != "FIRE":
		return "the wall hides a fire (%s)" % _row("medbay").word
	_me.fires = {}
	_me.seal_left[part] = 0.01
	await _wait(0.4)
	if _row("medbay").word != "" or not _me.seal_left.is_empty():
		return "the wall is gone, its row says '%s'" % _row("medbay").word
	if _size == SIZES[0]:
		await _wait(RoomAlarm.SHOT_SHOWS)
		if _row("medbay").has("shot") or bar._loose_shot != "":
			return "the shot's mark stays"
	arena.room_shots.clear()
	return ""


## A friend on foot: TO THE FIRE only while the way to it gets shorter, the room
## again 3 s after they turned back, AT THE FIRE while they work at it.
func _on_the_way() -> String:
	var c: Dictionary = arena.crew[DANA]
	var from := ShipInterior.seat_tile(_me, "helm")
	var far := CrewDoing.steps(_me, from)
	var goal := from
	for t: Vector3i in far:
		if far[t] > far[goal]:
			goal = t
	var back := CrewDoing.steps(_me, goal)
	var path: Array = [from]
	while path[-1] != goal:
		for d: Vector3i in ShipInterior.NEIGHBOURS:
			if back.get(path[-1] + d, 9999) < back[path[-1]] and ShipInterior.connected(_me, path[-1], path[-1] + d):
				path.append(path[-1] + d)
				break
	if path.size() < 6:
		return "the longest way aboard has %d tiles" % path.size()
	c.merge({"ship": 0, "seat": "", "walk": _me.ship_id}, true)
	var at := func(k: int, job := "") -> void: arena.avatar_pos[DANA] = [_me.ship_id, ShipInterior.tile_center(path[k]), 0.0, job]
	var says := func() -> String: return str(bar.chip_low.get(DANA, ""))
	_me.breaches = {}
	_me.fires = {goal: 0.6}
	at.call(0)
	await _wait(0.6)
	if says.call().contains("FIRE"):
		return "a friend who stands still reads '%s'" % says.call()
	for k in [1, 2, 3]:
		at.call(k)
		await _wait(0.5)
	if says.call() != "TO THE FIRE":
		return "a friend three tiles nearer to the fire reads '%s'" % says.call()
	await _snap("to_the_fire")
	for k in [2, 1, 0]:
		at.call(k)
		await _wait(0.5)
	await _wait(CrewDoing.STAYS)
	if says.call().contains("FIRE"):
		return "a friend who walked away still reads '%s'" % says.call()
	at.call(path.size() - 1, "fire|FIGHTING FIRE|0.4")
	await _wait(0.5)
	if says.call() != "AT THE FIRE":
		return "a friend at work on the fire reads '%s'" % says.call()
	await _snap("at_the_fire")
	_me.fires = {}
	arena.avatar_pos.erase(DANA)
	c.merge({"ship": _me.ship_id, "seat": "gun1", "walk": 0}, true)
	await _wait(0.3)
	return ""


const RACE_SHOW := ["human", "engi", "mantis", "zoltan", "slug", "lanius", "rock", "crystal"]

## Drone bays and what is out of them, and the eight races beside the names
## (specs/hud-drones-races-plan.md). The ship has no bay: two rooms become one.
## A friend's station: AWAY and DESIGNING on their chip, and the row for the
## one who is asked: complete, on nothing else, and after what saves you.
func _seats() -> String:
	Net.players[DANA] = "Dana the long-named"
	var had: Dictionary = arena.crew[1].duplicate(true)
	arena.crew[DANA] = {"team": _me.team, "ship": _me.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena.process_mode = Node.PROCESS_MODE_DISABLED   # no host step takes the marks away
	ctl.process_mode = Node.PROCESS_MODE_ALWAYS
	var bad := ""
	var e := {"peer": DANA, "you": false, "bot": false, "foe": false}
	for t: Array in [["", ""], ["away", "AWAY"], ["designing", "DESIGNING"]]:
		if t[0] != "":
			arena.crew[DANA][t[0]] = true
		await _wait(0.3)
		if bar.gone_word(e) != t[1] or not str(bar.chip_low.get(DANA, "")).ends_with(t[1]):
			bad = "a friend who is '%s' reads '%s'" % [t[0], bar.chip_low.get(DANA, "")]
		if t[0] == "away":
			await _snap("friend_away")
	arena.crew[DANA].erase("away")
	arena.crew[DANA].erase("designing")
	if bad == "":
		bad = await _on_the_way()
	if bad == "":
		arena._put_in_seat(1, _me.ship_id, "helm")
		arena.crew[1]["asked"] = {"by": DANA, "seat": "helm"}
		_me.fires = {}
		_me.breaches = {}
		await _wait(0.5)
		await _snap("asked")
		var hud: Node = ctl.walk_hud
		var got: Array = hud.asked_drawn
		if got.is_empty() or not got[0].begins_with("Dana the long-n") or not got[0].contains("%s give it" % Keybinds.label("man")):
			bad = "asked for my seat I read %s" % [got]
		else:
			for b: Rect2 in Clarity.all_blocks():
				if b != got[1] and b.intersects(got[1]):
					bad = "the asked row %s lies on %s" % [got[1], b]
			if not get_viewport().get_visible_rect().encloses(got[1]):
				bad = "the asked row leaves the window (%s)" % got[1]
		_me.fires = {ShipInterior.seat_tile(_me, "helm"): 0.6}
		await _wait(0.2)
		if not hud.asked_drawn.is_empty() or hud.air_drawn.is_empty():
			bad = "fire at my seat, and still the question"
		_me.fires = {}
	arena.crew[1] = had
	arena.crew.erase(DANA)
	arena.process_mode = Node.PROCESS_MODE_INHERIT
	ctl.process_mode = Node.PROCESS_MODE_INHERIT
	await _wait(0.2)
	return bad


func _drones() -> String:
	var rooms := range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) in ["cargo", "o2", "scanner", "medbay"] and _me.hp[i] > 0.0)
	if rooms.size() < 2:
		return "the test ship has no two rooms for drone bays"
	var was := {}
	for k in 2:
		was[rooms[k]] = _me.types[rooms[k]]
		_me.types[rooms[k]] = ["drones", "drones_watch"][k]
	var a: int = rooms[0]
	var b: int = rooms[1]
	var hall := _find("hull")
	var at: Vector3 = ShipInterior.tile_center(hall[2])
	var mend := func(d: Dictionary) -> Dictionary: return {a: d.merged({"kind": "mend", "hp": 40.0, "at": at, "yaw": 0.0, "job": ""})}
	set_physics_process(false)
	arena.process_mode = Node.PROCESS_MODE_DISABLED   # the drones stand still, the bar goes on
	ctl.process_mode = Node.PROCESS_MODE_ALWAYS
	var bad := ""
	# [racks, drones out, row's word, its chip]
	for c: Array in [[{}, {}, "READY", ""], [{a: 2}, mend.call({}), "OUT", "MEND"], [{a: 2}, mend.call({"job": "fire"}), "OUT", "FIRE"],
			[{a: 0}, mend.call({"job": "breach", "hp": 12.0}), "LAST ONE", "SEALING"], [{a: 1}, mend.call({"home": true}), "OUT", "GOING HOME"], [{a: 0}, {}, "NONE LEFT", ""]]:
		_me.drone_rack = c[0]
		_me.house_drones = c[1]
		await _wait(0.35)
		var g := _row("drones")
		var drawn: Array = bar.bays_drawn.get("drones", ["", 0.0, 0.0])
		if drawn[0] != c[2] or g.bay.left != int(c[0].get(a, BayDrones.BODIES)):
			bad = "a bay with %s: the row says %s, bodies %s" % [c, drawn, g.get("bay")]
		elif drawn[1] > drawn[2]:
			bad = "'%s' runs into the bodies (%s)" % [c[2], drawn]
		elif (c[3] == "") != bar.drones_drawn.is_empty() or (c[3] != "" and not str(bar.drones_drawn[0][0]).begins_with(c[3])):
			bad = "%s out: the chips say %s" % [c[1], bar.drones_drawn]
		if bad != "":
			break
	if bad == "":
		_me.drone_rack = {a: 2, b: 2}
		_me.house_drones = mend.call({"job": "mend"}).merged({b: {"kind": "watch", "hp": 60.0, "at": at, "yaw": 0.0, "job": ""}})
		for k in RACE_SHOW.size() - 1:
			Net.players[200 + k] = ["Ben", "Lena", "Mika", "Tom", "Alexandra", "Jo", "Kai"][k]
			arena.crew[200 + k] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}, "race": RACE_SHOW[k + 1]}
			arena.avatar_pos[200 + k] = [_me.ship_id, at, 0.0]
		for n: int in [7, 3]:
			for k in range(n, 7):
				arena.crew.erase(200 + k)
			await _wait(0.4)
			await _snap("drones_races_%d" % n)
			for d: Array in bar.drones_drawn:
				if d[1] > d[2]:
					bad = "a drone's chip is too narrow: %s" % [d]
			if bar.drones_drawn.size() != (1 if bar._line_chips else 2):
				bad = "two drones are out, the bar shows %s" % [bar.drones_drawn]
			for i in bar._rects.size():
				for j in i:
					if (bar._rects[i][0] as Rect2).intersects(bar._rects[j][0]):
						bad = "two chips overlap: %s, %s" % [bar._rects[i], bar._rects[j]]
				if bar.position.y + (bar._rects[i][0] as Rect2).end.y * bar._scale > _size.y:
					bad = "a chip leaves the window: %s" % [bar._rects[i]]
		if bad == "":
			_me.types[a] = "drones_guard"
			_me.house_drones = {a: {"kind": "guard", "hp": 25.0, "at": Vector3(0, 6, 0), "yaw": 0.0, "job": "guard"}}
			await _wait(0.4)
			await _snap("drones_fly")
			if bar.drones_drawn.is_empty() or bar.drones_drawn[0][0] != "GUARDING · OUTSIDE" or not bar.bays_drawn.has("drones_guard"):
				bad = "a guard drone flies, the bar shows %s, %s" % [bar.drones_drawn, bar.bays_drawn]
			_me.house_drones[a].job = ""   # its name while it has nothing to do: never GUARD, that was taken for the WATCH DRONE (vision)
			await _wait(0.4)
			await _snap("drones_point_def")
			if bad == "" and (bar.drones_drawn.is_empty() or bar.drones_drawn[0][0] != "POINT DEF · OUTSIDE"):
				bad = "a point defence drone with nothing to do, the bar shows %s" % [bar.drones_drawn]
			_me.types[a] = "drones"
			_me.house_drones = mend.call({"job": "mend"})
			await _wait(0.4)
		if bad == "":
			for t: Array in [["drone:0", "drone"], ["crew:1", "race"]]:
				bar._fake = t[0]
				await _wait(0.3)
				await _snap("tip_" + t[1])
				if bar._tip_rect.size.x <= 0.0:
					bad = "pointing at %s shows no plate" % t[0]
			bar._fake = ""
	for k in RACE_SHOW.size():
		arena.crew.erase(200 + k)
		arena.avatar_pos.erase(200 + k)
	_me.house_drones = {}
	_me.drone_rack = {}
	for i in was:
		_me.types[i] = was[i]
	ctl.process_mode = Node.PROCESS_MODE_INHERIT
	arena.process_mode = Node.PROCESS_MODE_INHERIT
	set_physics_process(true)
	return bad


## [where you stand, a fire of the same room the repair key can't reach] or [].
func _fire_out_of_reach(decks := []) -> Array:
	var keep: Dictionary = _me.fires
	for a: Vector3i in ShipInterior.tiles(_me):
		if not ShipInterior.walkable(_me, a) or not decks.is_empty() and not a.y in decks:
			continue
		for b: Vector3i in ShipInterior.tiles(_me):
			_me.fires = {b: 0.8}
			if b.y == a.y and ctl.walk_hud.room_burns(_me, a) and Hazards.at_hand(_me, ShipInterior.tile_center(a)).is_empty():
				_me.fires = keep
				return [a, b]
	_me.fires = keep
	return []

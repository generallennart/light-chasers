extends Control
## The ship bar (G 2026-12-18: "like in FTL where rooms/persons have locations
## on the side or bottom of the screen which you can hover over for info or
## locations; only the ship you're on").
##
## Bottom-left, two strips for the ship you are aboard and no other:
##   CREW     one chip per body aboard: name, health, where they are, what
##            they are doing.
##   SYSTEMS  one chip per station or kind of room: icon, a pip per part
##            (health ramp), trouble badge (fire / breach / broken), who mans it.
## Point at a chip (hold Tab or tap Alt for the cursor): a plate says what it
## is and what to do, and the ship card above marks where it is.
## State reads by shape and brightness, never hue alone (deutan/protan).

const Interior := preload("res://scripts/interior/interior.gd")
const RoomArt := preload("res://scripts/interior/room_art.gd")
const SupplyBars := preload("res://scripts/clarity/supply_bars.gd")

## The bar is as wide as the ship card above it: two columns of each.
const BAR_W := 300.0
const SYS_W := 142.0
const SYS_H := 32.0
const CREW_W := 142.0
const CREW_H := 38.0
const BOT_H := 20.0
const DRONE_H := 24.0
const BAYS := ["drones", "drones_watch", "drones_guard", "drones_fight"]
const FLYERS := ["drones_guard", "drones_fight"]
const DRONE_JOB := {"carry": "CARRYING", "fire": "FIRE", "breach": "SEALING", "mend": "REPAIRING", "aim": "AIMING", "shoot": "SHOOTING", "guard": "GUARDING", "fly": "FLYING"}
const LINE_H := 18.0          # a crew chip of one line, when the bar runs out of room
const ENERGY := Color("8ccbff")
const AMMO := Color("e8d8a0")
## Enemy boarders aboard your ship always get a chip (vision 2026-12-18,
## provisional, noted for G: it rules out sneaking). false = only while a
## crew member of yours shares their room.
const BOARDERS_ALWAYS := true
## More bots than this fold into one "BOTS n" chip.
const BOT_CHIPS := 4
const MINI := 31.0
const GAP := 4.0
## Rows with a name: stations and what keeps the ship flying and alive.
const MAIN := ["helm", "control", "reactor", "core", "core_s", "thruster", "booster", "shield", "helm_guns", "guns", "medbay", "drones", "drones_watch", "drones_guard", "drones_fight"]
const PAD := 6.0
const HEAD_H := 15.0
const REFRESH := 0.12
const OK := Color("8ccbff")
const WARN := Clarity.ACT   # go and do something
const BAD := Color("d55e00")
const ALARM_FILL := Color(0.64, 0.25, 0.0, 0.97)   # a row on fire, a boarder
const ALARM_EDGE := Color("ffb070")
const PALE := Color("fffbe8")
const PLATE := Color(0.02, 0.03, 0.06, 0.84)
const ORDER := ["helm", "bridge", "command", "gun_desk", "control", "reactor", "core", "thruster", "booster", "shield",
	"gun1", "gun2", "gun3", "gun4", "guns", "pd", "medbay", "drones", "drones_watch", "drones_guard", "drones_fight", "o2", "jump", "scanner", "deep_scanner", "storage", "pod"]
const SKIP := PartWear.SKIP

var arena: Node
var controller: Node

var _ship: Node
var _sys: Array = []      # [{key, name, icon, parts, pips, state, by, you, fires, breaches, lines}]
var _bots: Array = []     # bots at seats (compact chips, or one BOTS n chip)
const JOB_WORD := {"breach": "SEALING", "fix": "REPAIRING", "fire": "AT THE FIRE", "defuse": "DEFUSING"}
var _crew: Array = []     # [{peer, name, you, hp, where, tile, job, kind, bot, foe, seat}]
var _doing := CrewDoing.new()   # what the others on foot are on the way to
var _drones: Array = []   # drones out of a bay: [{bay, kind, hp, where, tile, job, home, off}]
var _rects: Array = []    # [[Rect2 (unscaled), "sys"|"crew", index]]
var _hover_kind := ""
var _hover_i := -1
var _clock := 0.0
var _scale := 1.0
var _base := Vector2(320, 100)
var _tip_rect := Rect2()
var _tip_last := Rect2()
var _tipc: Control   # draws the pointing plate above every panel
var _foot := ""
var foot_caps: Array[String] = []   # guard: keys in caps on the foot lines
var _line_chips := false
var _more := 0            # people left out of the one-line chips
var _since: Dictionary = {}   # group key -> when its trouble word last changed
var _words: Dictionary = {}
var _doors: Dictionary = {}   # RoomAlarm.doors' memory
var _doors_of := 0            # ... of this ship
var _loose_shot := ""         # shots in a room without a row: its name and deck
var _nbroke: Dictionary = {}
## Dev screenshots: --bar-hover=sys:2 or crew:0 points at a chip without a mouse.
var _fake := ""
var _tab_test := ""
var _tab_t := 0.0
var _tab_done := false
var _clip := false
var _boarder := false
var _enemy_test := false
var _enemy_t := 0.0
var _clip_t := 0.0
var _clip_step := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tipc = Control.new()
	_tipc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tipc.z_index = 60
	_tipc.draw.connect(_draw_tip)
	add_child(_tipc)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bar-hover="):
			_fake = a.trim_prefix("--bar-hover=")
		if a == "--bar-enemy":
			_enemy_test = true   # dev: put you on foot aboard the nearest enemy ship, for stills
		if a == "--bar-boarder":
			_boarder = true   # dev: an enemy body walking aboard, for stills
		if a == "--bar-clip":
			_clip = true   # dev: the review clip (Tab-point at crew and a system, then hit, fire, breach)
		if a.begins_with("--bar-tab="):
			_tab_test = a.trim_prefix("--bar-tab=")   # dev: really hold Tab and move the mouse there


func _my_ship() -> Node:
	if arena == null or controller == null:
		return null
	var me: Dictionary = controller.my()
	if me.is_empty() or me.get("dead", 0.0) > 0.0:
		return null
	var s = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	if s == null or not is_instance_valid(s) or not s.alive:
		return null
	return s


func _process(delta: float) -> void:
	_ship = _my_ship()
	if arena != null and controller != null:
		var mine: Dictionary = controller.my()
		SkillSigns.watch(mine, delta, SkillSigns.urgent(arena, _ship, mine, controller.eva_air if mine.get("eva", false) else 99.0))
	var show := _ship != null and not Clarity.map_open and Clarity.modal_rect.size.x <= 0.0
	if show and controller.my().get("eva", false):
		show = false
	visible = show
	if not show:
		Clarity.bar_h = 0.0
		_hover_kind = ""
		return
	_clock -= delta
	if _clock <= 0.0:
		_clock = REFRESH
		_collect()
	if _enemy_test:
		_enemy_t += delta
		if _enemy_t > 7.0:
			_enemy_test = false
			var me_id: int = multiplayer.get_unique_id()
			for sid in arena.ships:
				var o = arena.ships[sid]
				if o.alive and o.team != controller.my().get("team", -1) and o.team < 4:
					var st := Interior.nearest_walkable(o, Interior.seat_tile(o, "helm"))
					arena.crew[me_id].ship = 0
					arena.crew[me_id].seat = ""
					arena.crew[me_id].walk = sid
					arena._place_avatar(me_id, sid, Interior.tile_center(st))
					break
	if _boarder and not arena.crew.has(9100) and _ship.team == controller.my().get("team", -1):
		var st := Interior.nearest_walkable(_ship, Interior.seat_tile(_ship, "helm") + Vector3i(1, 0, 2))
		Net.players[9100] = "Raider"
		arena.crew[9100] = {"team": 1 - int(_ship.team), "ship": 0, "seat": "", "walk": _ship.ship_id, "hp": Defs.CREW_HP * 0.7, "dead": 0.0, "carry": 0, "item": {}}
		arena.avatar_pos[9100] = [_ship.ship_id, Interior.tile_center(st), 0.0]
	_layout()
	Clarity.bar_h = size.y + 4.0
	Clarity.add_block(get_global_rect())
	if _clip:
		_run_clip(delta)
	if _tab_test != "":
		_tab_t += delta
		if _tab_t > 3.0 and _tab_t < 3.2:
			var ev := InputEventKey.new()
			ev.keycode = KEY_TAB
			ev.physical_keycode = KEY_TAB
			ev.pressed = true
			Input.parse_input_event(ev)
		elif _tab_t > 3.6:
			var bits := _tab_test.split(":")
			if bits[0] == "bot":
				bits[0] = "bot"
			for r in _rects:
				if r[1] == bits[0] and r[2] == int(bits[1]):
					if not _tab_done and _tab_t > 4.2:
						_tab_done = true
						get_viewport().warp_mouse(position + (r[0] as Rect2).get_center() * _scale)
						print("[bar] warp to ", position + (r[0] as Rect2).get_center() * _scale)
			if Engine.get_process_frames() % 20 == 0:
				print("[bar] mouse mode %d, tab %s, hover %s %d, at %s" % [Input.mouse_mode, Input.is_key_pressed(KEY_TAB), _hover_kind, _hover_i, get_local_mouse_position()])
	_hover()
	queue_redraw()


func _clip_key(down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_TAB
	ev.physical_keycode = KEY_TAB
	ev.pressed = down
	Input.parse_input_event(ev)


func _clip_point(kind: String, key: String) -> void:
	for r in _rects:
		var hit: bool = r[1] == kind and (kind == "crew" or str(_sys[r[2]].key) == key)
		if hit:
			get_viewport().warp_mouse(position + (r[0] as Rect2).get_center() * _scale)
			return


func _clip_part(fam: String) -> int:
	for i in _ship.types.size():
		if Defs.family(_ship.types[i]) == fam and not _ship.ghost[i]:
			return i
	return -1


func _run_clip(delta: float) -> void:
	_clip_t += delta
	var steps := [3.0, 3.6, 6.0, 8.5, 10.0, 12.5, 15.0]
	if _clip_step >= steps.size() or _clip_t < steps[_clip_step]:
		return
	match _clip_step:
		0:
			_clip_key(true)
		1:
			_clip_point("crew", "")
		2:
			_clip_point("sys", "thruster")
		3:
			_clip_key(false)
		4:
			var i := _clip_part("thruster")
			if i >= 0:
				_ship.hp[i] = 0.0
				_ship.hit_time[i] = Time.get_ticks_msec() / 1000.0
		5:
			var i := _clip_part("reactor")
			if i >= 0:
				_ship.fires[_ship.cells[i]] = 1.0
		6:
			var i := _clip_part("shield")
			if i < 0:
				i = _clip_part("laser")
			if i >= 0:
				_ship.breaches[_ship.cells[i]] = 0.5
	_clip_step += 1


# --- Data ------------------------------------------------------------------------

func _group_key(i: int) -> String:
	var t: String = _ship.types[i]
	var f := Defs.family(t)
	if t in Defs.BRAINS:
		return "helm"
	if Defs.MODULES.get(t, {}).has("weapon") and f != "pd":
		var seat: String = _ship.seat_of[i]
		return seat if seat.begins_with("gun") else ("helm_guns" if seat == "helm" else "guns")
	return f


func _group_name(key: String, t: String) -> String:
	if key == "helm":
		return Clarity.brain_word(_ship).replace("COMMAND DECK", "COMMAND")
	if key == "helm_guns":
		return "PILOT GUNS"
	if key.begins_with("gun") and key != "gun_desk":
		return str(DesignLib.SEAT_NAMES.get(key, "GUNS")).replace("GUNNER", "GUN")
	if Defs.family(t) == "reactor":
		# A shuttle's source is its CORE everywhere else on screen (foot
		# line, arrows, tutorial): the row says the same word.
		return preload("res://scripts/clarity/supply_bars.gd").source_name(_ship)
	if key == "vault":
		return VaultWords.part_name(_ship, _ship.types.find(t), arena)   # shut while a frigate raids
	var n := Interior.part_name(Defs.family(t))
	return {"THRUSTER": "THRUSTERS", "SHIELD GEN": "SHIELDS", "MISSILES": "MISSILES"}.get(n, n).trim_suffix(" DRONE BAY") + (" DRONE" if key in BAYS else "")


func _tile_parts(t: Vector3i) -> Array:
	return Interior.tiles(_ship).get(t, [])


func _collect() -> void:
	var s := _ship
	var groups := {}
	var keys := []
	var foreign: bool = s.team != controller.my().get("team", -1)
	for i in s.types.size():
		var t: String = s.types[i]
		var f := Defs.family(t)
		if f in SKIP or Interior.is_structure(t):
			continue
		if s.ghost[i] and not (s.has_method("part_gone") and s.part_gone(i)):
			continue   # planned, never built
		if s.raising.has(i) and RefitYard.unmade(s, i):
			continue   # the yard is at it: no row in red for what nobody broke
		if BayDrones.shelved(t):
			continue   # a room and no more: nothing to do or lose there
		var key := _group_key(i)
		if not groups.has(key):
			groups[key] = {"key": key, "name": _group_name(key, t), "icon": RoomArt.icon_name(t), "parts": [], "pips": [],
				"fires": 0, "breaches": 0, "by": "", "you": false, "off": 0, "zap": 0, "off_s": 0, "off_by": "", "broken": 0, "gone": 0, "types": {}, "supply": [], "kind": "", "why": ""}
			keys.append(key)
		var g: Dictionary = groups[key]
		g.parts.append(i)
		g.types[Clarity.part_name(t)] = int(g.types.get(Clarity.part_name(t), 0)) + 1
		var gone: bool = s.ghost[i]
		var frac: float = 0.0 if gone else clampf(s.hp[i] / maxf(s.max_hp[i], 1.0), 0.0, 1.0)
		g.pips.append(-1.0 if gone else frac)
		if gone:
			g.gone += 1
		elif frac <= 0.0:
			g.broken += 1
		elif not foreign and ShipSystems.probed(s, i):
			g["probes"] = int(g.get("probes", 0)) + 1
		if not gone and frac > 0.0 and not ShipSystems.seen_online(s, i, int(controller.my().get("team", -1))):
			g.off += 1
			var why := _why_off(i) if not ShipSystems.mag_dead(s, i) else "OFF · " + MagField.CAUSE
			if why in ["OFF", "HACKED"]:
				g.zap += 1
				if ShipSystems.off_secs(s, i) >= g.off_s:
					g.why = why
					g.off_s = ShipSystems.off_secs(s, i)
					g.off_by = "" if foreign or why == "HACKED" else ShipSystems.off_cause(s, i)
			elif g.zap == 0:
				g.why = why
		if not foreign and not gone and SupplyBars.has_api():
			var kind: String = SupplyBars._systems.call("supply_kind", s, i)
			if kind != "":
				var v: Vector2i = SupplyBars._systems.call("shots_left", s, i)
				g.supply.append([v.x if frac > 0.0 else -1, v.y, Supply.store_word(t)])
				# A good gunner saves up for a shot that costs nothing.
				if v.y > 0 and s.seat_of[i] != "" and Skill.lasts(s, s.seat_of[i]) > 1.0 and Supply.source_of(s, i) == i:
					var saved := float(s.shots_saved.get(i, 0.0))
					if saved < float(_saved.get(i, 0.0)):
						_free_at[i] = Time.get_ticks_msec() / 1000.0
					_saved[i] = saved
					g.supply[-1].append_array([saved, i])
				g.kind = kind
	# Fires and breaches: to the system whose room they are in, else CORRIDORS.
	_note_fight(groups, foreign)
	var loose := {"key": "hull", "name": "CORRIDORS", "icon": "hatch", "parts": [], "pips": [], "fires": 0, "breaches": 0,
		"by": "", "you": false, "off": 0, "zap": 0, "off_s": 0, "off_by": "", "broken": 0, "gone": 0, "types": {}, "tiles": [], "supply": [], "kind": "", "why": ""}
	if groups.has("hull"):   # a door into a corridor
		loose["door"] = groups.hull.door
		groups.erase("hull")
	for kind in ["fires", "breaches"]:
		var d: Dictionary = s.fires if kind == "fires" else s.breaches
		for t in d:
			var hit := false
			if t is Vector3i:
				for i in _tile_parts(t):
					var key := _group_key(i)
					if groups.has(key) and i in groups[key].parts:
						groups[key][kind] += 1
						hit = true
						break
			if not hit:
				loose[kind] += 1
				if t is Vector3i:
					loose.tiles.append(t)
	# The gun control place does nothing while the command deck stands: no row in
	# peace, unless something is wrong in the room (vision, 29 Dec).
	if not foreign and groups.has("gun_desk") and not HelmLines.no_command(s):
		var desk: Dictionary = groups.gun_desk
		if desk.fires + desk.breaches + desk.broken + desk.gone == 0 and not desk.has("door"):
			groups.erase("gun_desk")
			keys.erase("gun_desk")
	# Who mans what.
	var me_id: int = multiplayer.get_unique_id()
	var me: Dictionary = controller.my()
	for seat in s.seats():
		var key: String = "helm" if seat == "helm" else seat
		if not groups.has(key) or foreign:
			continue
		var who := Clarity.seat_player(arena, s.ship_id, seat)
		if who == "" and (arena.bot_at(s, seat) if CrewDrones.on(s) else arena.has_method("_bots_allowed") and arena._bots_allowed(s.team, s) and not seat in s.drones_down):   # a dead one works nothing
			who = "bot"
		groups[key].by = who
		if who == "bot" and s.bot_out.has(seat):
			groups[key]["away"] = str(s.bot_out[seat].get("job", ""))
		groups[key].you = me.get("ship", 0) == s.ship_id and me.get("seat", "") == seat
		groups[key]["seat"] = seat
		for p in arena.crew:
			var o: Dictionary = arena.crew[p]
			if p != me_id and o.get("ship", 0) == s.ship_id and o.get("seat", "") == seat and SeatSwap.gone(o):
				groups[key]["idle"] = "is designing" if o.get("designing", false) else "is away"
	if not foreign:
		_note_empty(groups)
	# Who waits to respawn here: on the MEDBAY row, or on the COCKPIT row of
	# a ship designed without a medbay (vision, 23 Dec).
	if not foreign and not Respawn.is_base(s):
		var clone: bool = Respawn.clone_cockpit(s)
		var sk := "helm" if clone else "medbay"
		if groups.has(sk):
			groups[sk]["clone"] = clone
			groups[sk]["line"] = station_line(arena, s)
	keys.sort_custom(func(a, b):
		var ia := ORDER.find(a)
		var ib := ORDER.find(b)
		return (ia if ia >= 0 else 99) < (ib if ib >= 0 else 99) if ia != ib else a < b)
	_sys = []
	for k in keys:
		_sys.append(groups[k])
		if k in BAYS and not foreign:
			groups[k]["bay"] = bay_state(s, groups[k].parts)
	if loose.fires + loose.breaches > 0 or loose.has("door"):
		_sys.append(loose)
	# Air as a chip of its own when the ship has no O2 room to carry it.
	# Thin air in a room people work in (crew's words: LOW AIR under 30 %,
	# NO AIR under 5 %; the same as the room chip and the head tag).
	var thin := {}   # part -> lowest air % over its tiles
	if not foreign:
		var tmap: Dictionary = Interior.tiles(s)
		for t in s.air:
			var a: float = float(s.air[t])
			if a < 30.0:
				for i in tmap.get(t, []):
					thin[i] = minf(float(thin.get(i, 100.0)), a)
	for g in _sys:
		if str(g.key) == Fabricator.PART and not foreign:
			g["job"] = Fabricator.bar(s, g.parts)
		g["low"] = SupplyBars.row_low(g.supply) if not g.supply.is_empty() else 0
		g["air"] = 100.0
		if g.has("seat"):
			for i in g.parts:
				g["air"] = minf(float(g.air), float(thin.get(i, 100.0)))
			if g.air < Hazards.AIR_BACK:
				g["air_back"] = Hazards.air_reason(s, Interior.seat_tile(s, g.seat)) == ""
		# A beam array that shut down stays down until somebody cools it by hand.
		g["hot"] = s.array_locked and not foreign and g.parts.any(func(i): return s.types[i] == "aperture" and s.hp[i] > 0.0)
		g["state"] = _state(g)
		g["word"] = _trouble_word(g)
		if g.key == "helm" and not foreign and HelmLines.row(s) != "" and (g.word in ["", "NO PILOT"] or str(g.word).begins_with("LOW ")):
			g["auto"] = HelmLines.row(s)   # its time is that battery's
			g["word"] = ""
		if g.key == "mining" and g.word == "" and not foreign and not g.parts.any(func(i): return ControlLinks.mining_manned(s, i, arena)):
			g["word"] = "NO ONE" if s.helm_manned else "NO PILOT"   # who flies, if they stand near the cockpit, runs them, or somebody in a control room (no automation)
			g["state"] = maxi(int(g.state), 1)
		if g.has("bay") and g.word == "" and not s.has_power():
			g["word"] = "NO POWER"
			g["state"] = maxi(int(g.state), 1)
		# Star heat on a shield arc (weapons' sun shield; clarity's words):
		# the SHIELDS row carries it unless fire, breach or a broken
		# generator has the line. An empty store reads "last charge", so
		# EMPTY gives way to it.
		g["sun"] = 0
		if g.key == "shield" and _ship.team == controller.my().get("team", -1):
			var hs: int = Clarity.sun_heat_state(_ship)
			if hs > 0 and g.fires == 0 and g.breaches == 0 and g.broken == 0 and g.gone == 0:
				g["sun"] = 3 if g.low == 2 else hs
				# The arc is gone: say so (vision r4: "0% FAILING" with no arc
				# drawn was not true), with its reboot countdown.
				if Clarity.sun_heat_arc_frac(_ship) <= 0.005:
					g["sun"] = 4
				g["word"] = ["", "SUN HEAT holding", "SUN HEAT failing", "SUN HEAT last charge", "SUN HEAT down"][g.sun]
				g["state"] = maxi(int(g.state), 1 if g.sun == 1 else 2)
		if g.key == "shield" and g.word == "" and _ship.cloak == Cloak.HIDDEN and not foreign:
			g["word"] = "DOWN, CLOAKED"   # not a fault: they come back when it ends
		elif g.key == "shield" and g.word == "" and not foreign and Cloak.shields_due(_ship) > 0.0:
			g["word"] = "BACK IN %d s" % ceili(Cloak.shields_due(_ship))   # the last of them
		# A Crystal closed the room: a state, white and still, and only while
		# nothing is wrong in it (vision's words, the same as at its doors).
		for i in g.parts:
			if g.word == "" and s.seal_left.has(i):
				g["wall"] = ceili(s.seal_left[i])
				g["word"] = "CRYSTAL WALL"
		# Boarders at its door: the shortest clock of all, so it has the line
		# while they work, over a fire too. Once through, it says so and
		# gives way to fire and breach.
		if g.has("door") and (not g.door.broken or int(g.state) < 3):
			g["sun"] = 0
			g["word"] = "DOOR BROKEN" if g.door.broken else "DOOR"
			g["state"] = 2 if g.door.broken else 3
		else:
			g.erase("door")
		# A new trouble pulses its row once: a new word, or one more part
		# broken under the same word (QA r11: a hit must catch the eye).
		var nb: int = int(g.broken) + int(g.gone)
		var worse: bool = g.word != "" and (str(_words.get(g.key, "")) != str(g.word) or nb > int(_nbroke.get(g.key, 0)))
		_words[g.key] = g.word
		_nbroke[g.key] = nb
		if worse:
			if true:
				_since[g.key] = Time.get_ticks_msec() / 1000.0
	if not foreign and not Clarity.informed:
		_sys = _folded(_sys)
	# Crew aboard: your team's bodies, bots in seats, boarders you can see.
	_crew = []
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.get("dead", 0.0) > 0.0:
			if not foreign:
				var w := waiting_chip(arena, s, p, me)
				if not w.is_empty():
					_crew.append(w)
			continue
		var seated: bool = c.get("ship", 0) == s.ship_id and c.get("seat", "") != ""
		var afoot: bool = c.get("walk", 0) == s.ship_id
		if not seated and not afoot:
			continue
		var foe: bool = c.team != me.get("team", -1)
		if foreign and foe:
			continue   # aboard an enemy ship you see your own people only
		var e := {"peer": p, "name": str(Net.players.get(p, "Crew")), "you": p == me_id, "hp": clampf(float(c.get("hp", Skill.top_hp(c))) / Skill.top_hp(c), 0.0, 1.0),
			"where": "", "tile": null, "job": "", "kind": "", "bot": false, "foe": foe, "seat": "", "carry": int(c.get("carry", 0))}
		if seated and not afoot:
			e.seat = c.seat
			e.where = _seat_room(c.seat)
			e.tile = Interior.seat_tile(s, c.seat)
			e.job = _seat_job(c.seat)
		else:
			var local = controller._walk_pos if p == me_id else (arena.avatar_pos[p][1] if arena.avatar_pos.has(p) else null)
			if local != null:
				e.where = Interior.room_here(s, local)
				e.tile = Interior.tile_of(local)
			var job: Dictionary = arena.avatar_job(p) if arena.has_method("avatar_job") else {}
			if p == me_id and controller.has_method("my_job"):
				job = controller.my_job()
			if job.get("kind", "") == BoarderNeeds.KIND:
				e["way"] = "AT THE POD"
			elif not job.is_empty():
				e.job = str(job.get("label", ""))
				e.kind = str(job.get("kind", ""))
			elif e.carry > 0:
				e.job = "carrying %d" % e.carry
			# A friend on the way to a fire says so: two got up for one fire,
			# or neither did (film, 25 Dec).
			if job.is_empty() and p != me_id and not foe and not foreign and local != null and BotBoard.person(c):
				e["foot"] = e.carry > 0 or s.seats().any(func(q: String) -> bool: return _seat_room(q) == e.where.trim_suffix(" ROOM"))
				e["way"] = _doing.words(p, s, Interior.tile_of(local), e.carry > 0, Defs.game_time(), CrewDoing.told(arena, s, controller._crew_overlay, me, p) if s.team == me.get("team", -1) else [])
		var robot: bool = not BotBoard.person(c)
		if robot:
			e["robot"] = true
			e.name = "CREW"   # yours, aboard their ship
		if foe:
			# An enemy at a glance, never plain BOT: that is your own free crew (vision).
			e.name = "BOARDER" if Hulk.ours(s, int(me.get("team", -1))) or not robot else "ENEMY CREW"
			# Its true room always, seen or not (vision, 18 and 24 Dec); its spot on
			# the plan and what it does only if somebody sees it (PeopleSeen, 23 Dec).
			e.where = controller.boarder_room(s, p)
			if PeopleSeen.level(arena, s, int(me.get("team", -1)), p) == PeopleSeen.NOT:
				e.tile = null
				e.job = ""
				e.kind = ""
		_crew.append(e)
	# Who went out from here (vision, 23 Dec): still your crew, with their air.
	if not foreign:
		for o in Outside.crew_of(arena, s):
			_crew.append({"peer": o.peer, "name": str(Net.players.get(o.peer, "Crew")), "you": false, "hp": clampf(float(arena.crew[o.peer].get("hp", Defs.CREW_HP)) / Defs.CREW_HP, 0.0, 1.0),
				"where": "OUTSIDE  %d s" % ceili(o.air), "tile": null, "job": "", "kind": "", "bot": false, "foe": false, "seat": "", "carry": 0, "air": o.air})
	if not BOARDERS_ALWAYS:
		var seen := {}
		for e in _crew:
			if not e.foe and e.tile != null:
				seen[e.tile] = true
		_crew = _crew.filter(func(e): return not e.foe or seen.has(e.tile))
	# Drones out of a bay, on your own ship (vision, 23 Dec): lower chips
	# after the people. A boarder sees the drone itself, no chip.
	_drones = []
	if not foreign:
		for i: int in s.house_drones:
			var d: Dictionary = s.house_drones[i]
			if d.kind == "crew":
				continue   # a crewmate has its chip among the crew
			var out_ := OutDrones.is_out(d.kind)
			_drones.append({"bay": i, "kind": str(d.kind), "hp": clampf(float(d.hp) / float(BayDrones.HP[d.kind]), 0.0, 1.0), "where": "OUTSIDE" if out_ else Interior.room_here(s, d.at),
				"tile": null if out_ else Interior.tile_of(d.at), "job": str(d.get("job", "")), "home": bool(d.get("home", false)), "off": not BayDrones.running(s, i)})
		_drones.sort_custom(func(a, b): return a.bay < b.bay)
	# Bots at the seats nobody took: compact chips after the players.
	_bots = []
	if not foreign and CrewDrones.on(s):
		for n in s.crew_jobs.size():
			_crew.append(_mate(s, n))
	elif not foreign and arena.has_method("_bots_allowed") and arena._bots_allowed(s.team, s):
		for seat in s.seats():
			# A bot whose station is lost says NO STATION, not its lost room
			# (vision r13; "BOT CONTROL" stood beside "Its bot has no
			# station until it is rebuilt").
			if seat in s.drones_down:
				continue
			if Clarity.seat_player(arena, s.ship_id, seat) == "":
				_bots.append({"peer": 0, "name": CrewDrones.word(s), "you": false, "hp": 1.0, "where": "NO STATION" if _seat_lost(s, seat) else _seat_room(seat), "tile": Interior.seat_tile(s, seat),
					"job": _seat_job(seat), "kind": "", "bot": true, "foe": false, "seat": seat, "carry": 0})
				if s.bot_out.has(seat):   # up and about (BotFix)
					var b: Dictionary = _bots[-1]
					b["away"] = true
					b.job = {"fire": "puts out a fire", "seal": "seals a hull breach", "guard": "fights a boarder"}.get(s.bot_out[seat].get("job", ""), "away from %s" % _seat_room(seat))
					b.kind = str(s.bot_out[seat].get("job", ""))
					b.where = Interior.room_here(s, BotFix.spot(s, seat))
					b.tile = Interior.tile_of(BotFix.spot(s, seat))
	_crew.sort_custom(func(a, b):
		if a.you != b.you:
			return a.you
		if a.foe != b.foe:
			return b.foe
		if a.bot != b.bot:
			return b.bot
		if a.has("mate") or b.has("mate"):   # after the people, in their own order
			return int(a.get("mate", -1)) < int(b.get("mate", -1))
		return str(a.name) < str(b.name))


## Crewmate n (bought): one chip wherever it is.
func _mate(s: Node, n: int) -> Dictionary:
	var job: String = s.crew_jobs[n]
	var told := job.trim_prefix(CrewDrones.GONE)
	var e := {"peer": -100 - n, "name": "CREWMATE" + (" %d" % (n + 1) if s.crew_jobs.size() > 1 else ""), "you": false, "hp": CrewDrones.health(s, n), "where": "", "tile": null,
		"job": "", "kind": "", "bot": false, "foe": false, "seat": "", "carry": 0, "mate": n, "told": told, "does": "CARRIES"}
	if job.begins_with(CrewDrones.GONE):
		e["dead"] = true
		var secs := CrewDrones.back_in(s)
		e.does = "BACK IN %d s" % secs if secs >= 0 and Array(s.crew_jobs).find_custom(func(j): return j.begins_with(CrewDrones.GONE)) == n else "DEAD"
	elif s.house_drones.has(-1 - n):
		var d: Dictionary = s.house_drones[-1 - n]
		e.where = Interior.room_here(s, d.at)
		e.tile = Interior.tile_of(d.at)
		if told != CrewDrones.CARRY:
			e.does = "TO " + _seat_room(told)
	elif told != CrewDrones.CARRY:
		e.does = _seat_room(told)
		e.where = e.does
		e.tile = Interior.seat_tile(s, told)
	return e


# --- A crewmate's job, by a click ---------------------------------------------------------

var _menu := -1              # the crewmate whose jobs are open, -1 = none
var menu_rows: Array = []    # [[Rect2 on screen, job], ...]


func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT \
			or not visible or _ship == null or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	for r: Array in menu_rows:
		if _menu >= 0 and (r[0] as Rect2).has_point(event.position):
			arena.crewmate_job(_ship, _menu, r[1])
			_menu = -1
			get_viewport().set_input_as_handled()
			return
	var was := _menu
	_menu = -1
	var at: Vector2 = (event.position - global_position) / _scale
	for r in _rects:
		if r[1] == "crew" and _crew[r[2]].has("mate") and (r[0] as Rect2).has_point(at):
			var e: Dictionary = _crew[r[2]]
			_menu = int(e.mate) if was != int(e.mate) and not e.get("dead", false) else -1
	if was >= 0 or _menu >= 0:
		get_viewport().set_input_as_handled()


static func job_label(job: String) -> String:
	return "CARRY" if job == CrewDrones.CARRY else str(DesignLib.SEAT_NAMES.get(job, job.to_upper())).replace("GUNNER", "GUN")


## The jobs beside its chip, over every panel; the one it has carries a tick.
func _draw_menu() -> void:
	menu_rows = []
	if _menu < 0:
		return
	var chip := Rect2()
	var e := {}
	for r in _rects:
		if r[1] == "crew" and int(_crew[r[2]].get("mate", -1)) == _menu:
			chip = r[0]
			e = _crew[r[2]]
	if e.is_empty() or e.get("dead", false) or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_menu = -1
		return
	var f := ThemeDB.fallback_font
	var jobs: Array = CrewDrones.choices(arena, _ship)
	var k := maxf(_scale, 0.9)
	var row := Vector2(150.0, 26.0) * k
	var box := Rect2(Vector2(size.x + 8.0, chip.position.y * _scale), Vector2(row.x + 12.0, 26.0 * k + jobs.size() * (row.y + 4.0) + 4.0))
	# Nothing lies on anything (vision, 25 Dec: it cut HOLD SHIFT): above the
	# travel row when that is in its place.
	if Clarity.travel_row_on() and Rect2(box.position + position, box.size).grow(4.0).intersects(Clarity.travel_row_rect):
		box.position.y = Clarity.travel_row_rect.position.y - position.y - 6.0 - box.size.y
	box.position.y = clampf(box.position.y, 8.0 - position.y, size.y - box.size.y)
	var c := _tipc
	c.draw_rect(box, Color(0.02, 0.03, 0.06, 1.0))
	c.draw_rect(box, PALE, false, 1.5)
	c.draw_string(f, box.position + Vector2(8.0, 18.0 * k), "JOB", HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * k), PALE)
	var m := get_local_mouse_position()
	for i in jobs.size():
		var r := Rect2(box.position + Vector2(6.0, 26.0 * k + i * (row.y + 4.0)), row)
		var has: bool = jobs[i] == e.told
		c.draw_rect(r, Color(0.16, 0.2, 0.28) if r.has_point(m) else Color(0.07, 0.09, 0.14))
		c.draw_rect(r, PALE if has or r.has_point(m) else Color(1, 1, 1, 0.45), false, 2.0 if has else 1.0)
		if has:
			c.draw_polyline(PackedVector2Array([r.position + Vector2(8, 13) * k, r.position + Vector2(12, 18) * k, r.position + Vector2(20, 8) * k]), PALE, 2.5)
		c.draw_string(f, r.position + Vector2(28.0, 18.0) * k, job_label(jobs[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(13 * k), Color.WHITE)
		menu_rows.append([Rect2(r.position + global_position, r.size), jobs[i]])
	_tip_rect = Rect2(box.position + position, box.size)
	_tip_last = _tip_rect
	Clarity.add_block(_tip_rect)


## A crewmate's mark: a person with a soft cap, a round face, narrow shoulders
## (G, 29 Dec: people, not to be taken for a drone). No player's sign has a cap.
func _capped_head(r: Rect2, col: Color) -> void:
	var k := r.size.y / 14.0
	var o := r.position + Vector2(r.size.x * 0.5 - 7.0 * k, 0.0)
	# On whole pixels of the screen: ten of them make this head, and half of one bends it.
	var to := get_global_transform_with_canvas()
	o = to.affine_inverse() * (to * o).round()
	draw_circle(o + Vector2(7.0, 4.2) * k, 3.6 * k, col)
	draw_rect(Rect2(o + Vector2(3.0, 2.6) * k, Vector2(9.6, 1.6) * k), col)   # the cap's peak, to one side
	# A gap for the neck: without it the whole reads as an hourglass this small.
	draw_colored_polygon(PackedVector2Array([o + Vector2(1.8, 14.0) * k, o + Vector2(1.8, 11.0) * k, o + Vector2(3.6, 9.2) * k,
		o + Vector2(10.4, 9.2) * k, o + Vector2(12.2, 11.0) * k, o + Vector2(12.2, 14.0) * k]), col)


## The drone bays of one row: bodies on the racks, drones out, bays that can
## still hold one.
static func bay_state(s: Node, parts: Array) -> Dictionary:
	var out := {"left": 0, "out": 0, "n": 0}
	for i: int in parts:
		if s.part_gone(i):
			continue
		out.n += 1
		out.left += BayDrones.bodies(s, i)
		out.out += 1 if s.house_drones.has(i) else 0
	return out


## READY, OUT, LAST ONE (it is out and nothing is left behind it), NONE LEFT.
static func bay_word(b: Dictionary) -> String:
	if b.out > 0:
		if b.left == 0:
			return "LAST ONE" if b.out == 1 else "LAST %d" % b.out
		return "OUT" if b.n == 1 else "%d of %d OUT" % [b.out, b.n]
	return "READY" if b.left > 0 else "NONE LEFT"


## What a drone's chip says, the job first; the kind and the place while it
## has none. `words` must fit w: then the job (or the kind) stands alone.
static func drone_words(d: Dictionary, w: float) -> String:
	if d.off:
		return "NO POWER"
	if d.home and not DRONE_JOB.has(d.job):
		return "GOING HOME"
	var first: String = DRONE_JOB.get(d.job, str(d.kind).to_upper())
	var where: String = str(d.where).replace("COMMAND DECK", "COMMAND")
	var both := "%s · %s" % [first, where]
	return both if where != "" and ThemeDB.fallback_font.get_string_size(both, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x <= w else first


## The door boarders break belongs to the row of the room behind it, a shot to
## the row of the room it was fired in; corridors have no row of their own.
func _note_fight(groups: Dictionary, foreign: bool) -> void:
	_loose_shot = ""
	if _doors_of != _ship.ship_id:
		_doors_of = _ship.ship_id
		_doors.clear()
	if foreign:
		return
	var row := func(t: Vector3i) -> String:
		for i in _tile_parts(t):
			var key := _group_key(i)
			if groups.has(key) and i in groups[key].get("parts", []):
				return key
		return "hull"
	for d in RoomAlarm.doors(arena, _ship, _doors):
		var key: String = row.call(d.tile)
		if key == "hull" and not groups.has(key):
			groups[key] = {}
		var had = groups[key].get("door")
		if had == null or (had.broken and not d.broken) or (had.broken == d.broken and d.secs < had.secs):
			groups[key]["door"] = d
	for t: Vector3i in RoomAlarm.shots(arena, _ship):
		var key: String = row.call(t)
		if groups.has(key) and key != "hull":
			groups[key]["shot"] = true
		elif _loose_shot == "":
			var dk := _deck_word(t)
			_loose_shot = Interior.room_here(_ship, Interior.tile_center(t)) + (", " + dk if dk != "" else "")


func _seat_room(seat: String) -> String:
	if seat == "helm":
		return Clarity.brain_word(_ship)
	return str(DesignLib.SEAT_NAMES.get(seat, seat.to_upper())).replace("GUNNER", "GUN").replace("CONTROL ROOM", "CONTROL")


func _seat_job(seat: String) -> String:
	if seat == "helm":
		return "flying"
	if seat.begins_with("gun"):
		return "on the guns"
	if seat == "control":
		return "at the controls"
	return ""


## 5 gone, 4 fire, 3 breach, 2 broken or supply empty, 1 hurt, low or off, 0 fine.
func _state(g: Dictionary) -> int:
	var n: int = g.parts.size()
	if n > 0 and g.gone == n:
		return 5
	if g.fires > 0:
		return 4
	if g.breaches > 0:
		return 3
	if g.broken > 0 or g.gone > 0 or g.low == 2 or g.get("hot", false) or int(g.get("probes", 0)) > 0:
		return 2
	if float(g.get("air", 100.0)) < 5.0 and not g.get("air_back", false):
		return 2
	if g.off > 0 or g.low == 1 or float(g.get("air", 100.0)) < 30.0:
		return 1
	for f in g.pips:
		if f >= 0.0 and PartWear.of_share(f) != PartWear.FINE:
			return 1
	return 0


## Every part of that seat broke off: nothing left to stand at.
func _seat_lost(s: Node, seat: String) -> bool:
	var any := false
	for i in s.types.size():
		if s.seat_of[i] == seat:
			any = true
			if not (s.ghost[i] and s.part_gone(i)):
				return false
	return any


## The row's word for parts a hit switched off: "OFF 4 s · EMP", or "1 of 8
## OFF 3 s" when only some are (the plate then has the cause: a row of numbers
## and words was too much, vision). The cause is for your own ship only: it
## tells the crew that repair does not help.
static func off_row(word: String, k: int, n: int, secs: int, by: String) -> String:
	var t := ("%d of %d %s" % [k, n, word]) if k < n else word
	if secs <= 0:
		return t
	return "%s %d s%s" % [t, secs, "" if by == "" or k < n else " · " + by]


## The bomb ward's line on the pointing plate, from ShipSystems.ward_state.
static func ward_words(ws: Array) -> String:
	if ws[1] == 0:
		return ""
	if ws[0] == 0:
		return "BACK IN %d s" % ws[2]
	var more := "" if ws[0] == ws[1] else ", the next one back in %d s" % ws[2]
	return ("READY" if ws[1] == 1 else "%d of %d READY" % [ws[0], ws[1]]) + more + ": stops a fire or breach bomb"


## The same, in a sentence, on the pointing plate.
static func off_plate(k: int, n: int, secs: int, by: String) -> String:
	return "%sOFF for %d s%s: back by itself, nothing to repair" % ["%d of %d " % [k, n] if n > 1 else "", secs, "" if by == "" else " (%s)" % by]


## Why a working part is switched off, in a word or two.
func _why_off(i: int) -> String:
	if ShipSystems.mag_dead(_ship, i):
		return "OFF · " + MagField.CAUSE
	if ShipSystems.disabled(_ship, i):
		return ShipSystems.off_word(_ship, i)
	if HelmLines.no_command(_ship):
		return "NO COMMAND"
	# A pilot flies; a gun has a gunner and a shield nobody (vision, 23 Dec):
	# only the pilot's own station is short of a pilot. Why a crewless ship's
	# other rooms stand still is on the pointing plate.
	if _ship.types[i] in Defs.BRAINS and not _ship.helm_manned:
		return "NO PILOT"
	# NO CREW only where nobody is: a boarder took it for "no drones left"
	# (QA r30). With somebody there the ship is short of Command Points.
	var seat: String = _ship.seat_of[i]
	if seat == "helm" and not _ship.helm_manned and CrewDrones.on(_ship):
		return "NO PILOT"
	var bots: Array = arena.drone_seats(_ship)
	if _ship.team == controller.my().get("team", -1):
		seat = ""   # an empty gun of ours says NO ONE by itself (_note_empty)
	var there: bool = seat in bots or arena.seat_taken(_ship.ship_id, seat) if seat != "" else not bots.is_empty() or arena.crew_aboard_of(_ship) > 0
	if there and SeatFirst.why_dark(_ship, i) != "":
		return SeatFirst.why_dark(_ship, i)
	if there and SeatFirst.taken(_ship, i) != "":
		return SeatFirst.taken(_ship, i)
	if there and _ship.lost_brain() >= 0:
		return "NO " + ShipInterior.module_label(_ship.types[_ship.lost_brain()])   # no crew can stand in for it
	return HelmLines.short_of(_ship, i) if there else "NO CREW"


## What is wrong at part m of the ship shown here, one word, the first in the
## row's own order: for its name beside your ship (vision, 28 Dec: POWER CORE
## stood there while it burned). "" = only damaged.
func part_word(ship: Node, m: int) -> String:
	if ship != _ship:
		return ""
	for g: Dictionary in _sys:
		if m in g.parts:
			match int(g.state):
				4:
					return "FIRE"
				3:
					return "BREACH"
			break
	return "BROKEN" if not ship.ghost[m] and ship.hp[m] <= 0.0 else ""


## One form for every kind of trouble, in front of the name: "FIRE: BRIDGE",
## "BREACH: CORRIDORS", "BROKEN: GUN 2", "EMPTY: THRUSTERS", "NO CREW: GUN 4".
func _trouble_word(g: Dictionary) -> String:
	var n: int = g.parts.size()
	match int(g.state):
		5:
			return "LOST"
		4:
			return "FIRE"
		3:
			return "BREACH"
	if g.broken > 0:
		return "BROKEN"   # fixable by hand right now: it leads
	if g.gone > 0:
		return "LOST"
	if float(g.get("air", 100.0)) < Hazards.AIR_BACK and g.get("air_back", false):
		return "AIR RETURNING"   # sealed: it refills and harms nobody
	if float(g.get("air", 100.0)) < 5.0:
		return "NO AIR"
	if g.get("hot", false):
		return "OVERHEATED"
	if g.low == 2:
		return _empty_word(g)
	if float(g.get("air", 100.0)) < 30.0:
		return "LOW AIR"
	if g.why == "NO PILOT" and g.zap == 0 and Clarity.docked_now:
		pass   # nobody has to fly at a dock (vision, 29 Dec)
	elif g.off > 0 and g.off == n - g.broken - g.gone:
		return g.why
	if g.zap > 0:
		return g.why   # one of several: the row adds how many
	if g.off > 0 and (g.why in ["TOO FEW CREW", "NO COMMAND"] or SeatFirst.is_reason(g.why) or g.why == "NO PILOT" and not Clarity.docked_now):
		return g.why   # some of them: the row says how many
	if int(g.get("probes", 0)) > 0:
		return "PROBE"   # it works now, and goes off again until somebody tears it off
	if g.low == 1:
		# LOW what (vision r12): the same noun as the NO ... word.
		for p in g.supply:
			if p[0] > 0 and p[1] > 1 and p[0] <= maxi(1, p[1] / 5):
				return "LOW " + str(p[2]).to_upper()
		return "LOW"
	return ""


## Whole seconds until the sun-heated shield arc reboots (0 = none running).
func _sun_reboot() -> int:
	var ha = _ship.get("shield_heat_arc")
	if ha == null or int(ha) < 0 or not _ship.has_method("shield_reboot_left"):
		return 0
	return ceili(_ship.shield_reboot_left(int(ha)))


## The title is the name alone, always: a row never changes width or place
## when trouble starts. The trouble word leads the line under it.
func _row_text(g: Dictionary) -> String:
	return str(g.name)


# --- Empty seats (specs/no-automation-screen-plan.md, vision 24 Dec) ------------------
# NO ONE = here a person could do something. What works alone has no tag at all.

const FOLD := 4   # that many empty gun stations share one row, until Tab


var empty_guns: Array = []   # names of the gun seats whose rows say NO ONE, one source for every line that counts them


## A gun nobody sits at has one cause, the one you can change: NO ONE, never TOO
## FEW CREW as well. Guns the control room fires carry the mark of who is in it.
func _note_empty(groups: Dictionary) -> void:
	var room: Dictionary = groups.get("control", {})
	var runs := 0
	var idle := 0
	var could := []
	for key: String in groups:
		var g: Dictionary = groups[key]
		if not key.begins_with("gun") or not g.has("seat"):
			continue
		var linked: Array = g.parts.filter(func(i): return not _ship.ghost[i] and _ship.hp[i] > 0.0 and ControlLinks.gun_seat(_ship, i, true) == "control")
		if g.by == "" and _ship.control_guns and not room.is_empty() and str(room.by) != "" and not linked.is_empty():
			g.by = room.by
			g["linked"] = linked.size()
			if room.you:
				g["yours"] = true   # you fire it from the control room: YOU, never your own initials
			# Only those that are on (QA, 25 Dec: "runs 2 guns", and both were off).
			var on: int = linked.filter(func(i): return _ship.is_online(i)).size()
			runs += on
			idle += linked.size() - on
		elif g.by == "":
			g["empty"] = true
			if g.why == "NO COMMAND":
				continue   # hands would not help the guns that are off
			if SeatFirst.dark(_ship, g.seat):   # nor these: P keeps the points for the shields (HUD, 29 Dec)
				g["dark"] = true
				g.off = g.parts.filter(func(i): return _ship.hp[i] > 0.0 and not _ship.ghost[i]).size()
				g.why = StaysOn.name_of(_ship)
				continue
			g.off = g.zap
			if g.zap == 0:
				g.why = ""
		if not linked.is_empty():
			could.append(str(g.name).trim_prefix("GUN "))
	empty_guns = groups.values().filter(func(g): return g.has("empty") and _row_tag(g) == "NO ONE").map(func(g): return str(g.name))
	if room.is_empty():
		return
	room["runs"] = runs
	room["idle"] = idle
	room["could"] = could
	room["gunroom"] = room.parts.any(func(i): return "guns" in Defs.MODULES[_ship.types[i]].get("controls", []))


## The control room's second line: the guns it fires now; with none on, that
## (the guns' own rows say why).
static func room_line(runs: int, idle: int) -> String:
	var n := runs if runs > 0 else idle
	return ("runs %d gun%s" if runs > 0 else "%d gun%s OFF") % [n, "" if n == 1 else "s"]


## Four and more empty gun stations without any trouble: "GUNS 2 TO 5: NO ONE".
func _folded(rows: Array) -> Array:
	var quiet := rows.filter(func(g): return g.has("empty") and g.word == "" and int(g.state) <= 1)
	if quiet.is_empty() or rows.filter(func(g): return g.has("empty")).size() < FOLD:
		return rows
	for g: Dictionary in rows:
		if g.has("empty") and not g in quiet:
			g["risen"] = true   # its trouble stands with the alarms, the rows stay as they are
	var one: Dictionary = quiet[0].duplicate()
	one["fold"] = quiet.map(func(g): return g.name)
	one.name = "GUNS " + numbers(one.fold)
	one.parts = []
	one.pips = []
	one.supply = []
	one.types = {}
	for g: Dictionary in quiet:
		one.parts += g.parts
		one.pips += g.pips
		for t in g.types:
			one.types[t] = int(one.types.get(t, 0)) + int(g.types[t])
	var out := []
	for g: Dictionary in rows:
		if g == quiet[0]:
			out.append(one)
		elif not g in quiet:
			out.append(g)
	return out


## ["GUN 2", "GUN 3", "GUN 4"] -> "2 TO 4"; with a gap in it "1, 3 AND 4".
static func numbers(names: Array) -> String:
	var n: Array = names.map(func(s): return int(str(s).trim_prefix("GUN ")))
	n.sort()
	if n.size() > 2 and n[-1] - n[0] == n.size() - 1:
		return "%d TO %d" % [n[0], n[-1]]
	return ", ".join(n.slice(0, -1).map(func(k): return str(k))) + " AND %d" % n[-1] if n.size() > 1 else str(n[0])


## Teammates headed for ship s: {n, secs (-1 = nothing counts), frac,
## fight (a real line, one at a time)}.
static func station_line(a: Node, s: Node) -> Dictionary:
	var st: Dictionary = Respawn.station_state(a, s)
	var fight := false
	for p in a.crew:
		var r: Dictionary = a.crew[p].get("rs", {})
		if int(r.get("to", 0)) == s.ship_id and int(r.get("n", 0)) > 0:
			fight = true
	return {"n": int(st.waiting), "secs": maxi(1, ceili(st.left)) if st.left >= 0.0 and st.why == "" else -1, "frac": float(st.progress), "fight": fight}


## The station's words on its row, short and the same every time: "2 IN LINE
## 14 s", "1 BACK IN 6 s", "2 IN LINE" while nothing counts. A clone cockpit
## always names itself, since its battery always falls: "CLONE COCKPIT" alone,
## "CLONE" in front of a line.
static func station_words(line: Dictionary, clone: bool) -> String:
	if int(line.n) == 0:
		return "CLONE COCKPIT" if clone else ""
	var t := "%d IN LINE" % line.n if line.fight or line.secs < 0 else "%d BACK" % line.n
	if line.secs >= 0:
		t += ("  %d s" if line.fight else " IN %d s") % line.secs
	return ("CLONE  " if clone else "") + t


func _is_core(g: Dictionary) -> bool:
	return not g.has("risen") and (g.has("seat") or g.key in MAIN or str(g.key).begins_with("gun"))


func _row_tag(g: Dictionary) -> String:
	if g.you or g.has("yours"):
		return "YOU"
	if g.parts.size() > 0 and g.gone == g.parts.size():
		return ""   # a lost station has nobody at it (its bot chip says NO STATION)
	if g.by == "bot":
		return "AWAY" if g.has("away") else CrewDrones.word(_ship)   # nobody works it meanwhile
	if g.by != "":
		return Clarity.initials(g.by)
	if g.has("auto"):
		return ""   # nobody's seat is empty for nothing: line 2 says who flies, and it is no person
	if g.key == "control" and not g.get("gunroom", true):
		return ""   # the small one fires no guns: the ship fights without anybody in it
	return "NO ONE" if g.has("seat") and not g.has("dark") else ""


func _badge(g: Dictionary) -> String:
	match int(g.state):
		4:
			return "flame"
		3:
			return "crack"
		5:
			return ""
	return "wrench" if g.broken > 0 else ""   # LOST alone keeps its icon under a white X: no hand can fix it


## Width a named row needs so that nothing on it is cut.
func _row_need(g: Dictionary) -> float:
	var f := ThemeDB.fallback_font
	var w := 30.0 + f.get_string_size(_row_text(g), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 6.0
	var tag := _row_tag(g)
	if tag != "":
		w += f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9 if tag == "AWAY" else 10).x + 9.0
	return w


func _is_main(g: Dictionary) -> bool:
	return _is_core(g) or g.word != "" or str(g.get("job", {}).get("word", "")) != ""   # a running job shows its seconds


# --- Layout ----------------------------------------------------------------------

func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	_scale = Clarity.panel_scale()
	_layout_in(vs)


## The bar never touches the globe above it (vision, 23 Dec): when the full
## chips would reach it, the crew go to one line each, name and place, before
## any system row gives way; people beyond the room fold into "+N".
func _layout_in(vs: Vector2) -> void:
	_foot = _foot_line()
	_keys = _key_row()
	_ask = _ask_rows()
	_call()
	_line_chips = false
	_more = 0
	_tight = false
	var room := bar_room(vs, _scale)
	_alarm_places()
	var h := _place(0)
	if h > room:
		_tight = true
		h = _place(0)
	if h > room and _crew.size() + _bots.size() + _drones.size() > 0:
		_line_chips = true
		var none := _place(-1)
		h = _place(maxi(1, floori((room - none) / (LINE_H + 2.0))))
	_base = Vector2(BAR_W, h)
	size = _base * _scale
	position = Vector2(16.0, vs.y - size.y - 12.0)


## What already stands never moves for an alarm (vision, 28 Dec: the whole bar went
## up, 3.1 % of the picture in one frame). The bar stands on the screen's lower edge,
## so alarms come on top of it, two to a line, and each keeps its place while it
## lasts. The system's small icon stays in its line too. Only where the bar would
## reach the globe that way (_tight) all rows stand packed, alarms after the others.
var _tight := false
var _places := {}        # key -> its place among the alarms, from below
var _places_of := 0      # the ship they belong to
var _wide := {}          # core rows that once needed the whole width keep it
var _top := PAD          # where the bar's own first line starts, under the alarms

func _alarm_places() -> void:
	if _places_of != _ship.get_instance_id():
		_places_of = _ship.get_instance_id()
		_places.clear()
		_wide.clear()
	var now := {}
	for g: Dictionary in _sys:
		if _is_main(g) and not _is_core(g):
			now[g.key] = _row_need(g) > SYS_W or bool(g.get("clone", false))
	for k in _places.keys():
		if not now.has(k):
			_places.erase(k)
	var taken := {}
	for k in _places:
		taken[_places[k]] = true
		if now[k]:
			taken[_places[k] + 1] = true
	for k in now:
		if _places.has(k):
			continue
		var at := 0
		while taken.has(at) or now[k] and (at % 2 == 1 or taken.has(at + 1)):
			at += 1
		_places[k] = at
		taken[at] = true
		if now[k]:
			taken[at + 1] = true


## Height the bar may take, in its own pixels.
static func bar_room(vs: Vector2, scale: float) -> float:
	return (vs.y - 12.0 - (12.0 + Clarity.top_reserved + Globe.small_diameter(vs.y, scale) + 6.0)) / maxf(scale, 0.1)


## Who gets a one-line chip when only n fit: you, then boarders, then your
## crew in the bar's order; the last chip then counts the rest.
static func line_order(crew: Array, n: int) -> Array:
	var all := range(crew.size())
	if all.size() <= n:
		return all
	var first := all.filter(func(i): return crew[i].you) + all.filter(func(i): return crew[i].foe and not crew[i].you) \
		+ all.filter(func(i): return not crew[i].foe and not crew[i].you)
	var keep: Array = first.slice(0, maxi(0, n - 1))
	keep.sort()
	return keep


## The crew's line (CrewLine) has its place over the ship's name in every match
## with bases, words or not: the rows never jump when it changes.
const LINE_ROW := 21.0
var _line_y := -1.0
var line_drawn: Array = []   # guard: [words, width, room for them]
var line_caps: Array = []    # guard: the keys in caps on it

func line_shown() -> bool:
	return _ship != null and controller.arena.economy != null and _ship.team == controller.my().get("team", -1) and not _ship.design.get("base", false) and _ship.wreck < 0.0


func _line_rect() -> Rect2:
	return Rect2(PAD, _line_y, BAR_W - PAD * 2.0, LINE_ROW - 4.0)


## The line says that the hold is full: pointed at, it says where to empty it.
func _full_line() -> bool:
	return _line_y >= 0.0 and str(controller.crew_line().text) in [CrewLine.HOLD_FULL, CrewLine.HOLD_FULL_CREW]


func _draw_line() -> void:
	line_drawn = []
	if _line_y < 0.0:
		return
	var said: Dictionary = controller.crew_line()
	var l := [said.text, said.warn]
	if l[0] == "":
		return
	var r := _line_rect()
	# Something is wrong: the words as bright as the calm ones, on amber, behind the
	# triangle of the amber plates; amber words were the dimmer ones in grey (vision, 29 Dec).
	draw_rect(r, Color(Clarity.AMBER, 0.38) if l[1] else Color(1, 1, 1, 0.1))
	draw_rect(Rect2(r.position, Vector2(3.0, r.size.y)), Clarity.AMBER if l[1] else Color.WHITE)
	var f := MenuLook.face(650)
	var fs := 13
	var x := 9.0
	if l[1]:
		var c := r.position + Vector2(13.5, r.size.y * 0.5)
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6.5), c + Vector2(7, 5.5), c + Vector2(-7, 5.5)]), Color.WHITE)
		draw_line(c + Vector2(0, -3), c + Vector2(0, 1.6), Color.BLACK, 1.8)
		draw_line(c + Vector2(0, 3), c + Vector2(0, 4.6), Color.BLACK, 1.8)
		x = 25.0
	# A system named by hand can have 24 letters: the key counts more than the name,
	# which hangs beside the station too (lessons, 29 Dec).
	if l[0].ends_with(CrewLine.TRADE) and controller.cap_line_w(f, l[0], 10) > r.size.x - x - 5.0:
		l[0] = "AT THE EXCHANGE" + CrewLine.TRADE
	while fs > 10 and controller.cap_line_w(f, l[0], fs) > r.size.x - x - 5.0:
		fs -= 1
	line_drawn = [l[0], controller.cap_line_w(f, l[0], fs), r.size.x - x - 5.0]
	line_caps.clear()
	var at := r.position + Vector2(x, 13.0)
	for run: Array in controller.cap_runs(l[0]):   # a key in it has its cap (AT VASNI EXCHANGE · [Y] trade)
		var w := f.get_string_size(run[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if run[1]:
			var cap := Rect2(at.x + 1.0, r.position.y + 1.5, w + 10.0, r.size.y - 3.0)
			draw_rect(cap, Color(0.05, 0.07, 0.12, 0.95))
			draw_rect(cap, Color(1, 1, 1, 0.85), false, 1.0)
			Clarity.key_string(self, f, at + Vector2(6.0, 0.0), run[0], fs, Color.WHITE)
			line_caps.append(run[0])
			at.x += w + 14.0
		else:
			_txt(at, run[0], fs, Color.WHITE)
			at.x += w


## Lays out every chip and row; rows of one-line chips allowed (0 = full
## chips, -1 = none, to measure the rest). Returns the height.
func _place(line_rows: int) -> float:
	_rects = []
	var full := BAR_W - PAD * 2.0
	var y := PAD
	if _foot != "":
		y += 16.0 * _foot.split("\n").size()
	var lines := 0
	for k in _places if not _tight else []:
		lines = maxi(lines, _places[k] / 2 + 1)
	for i in _sys.size():
		if not _tight and _places.has(_sys[i].key) and _is_main(_sys[i]) and not _is_core(_sys[i]):
			var at: int = _places[_sys[i].key]
			var need: bool = _row_need(_sys[i]) > SYS_W or bool(_sys[i].get("clone", false))
			_rects.append([Rect2(PAD + (at % 2) * (SYS_W + GAP), y + (lines - 1 - at / 2) * (SYS_H + GAP), full if need else SYS_W, SYS_H), "sys", i, "alarm"])
	y += lines * (SYS_H + GAP)
	_top = y
	# The keys that are always yours here, as caps on the bar's top line
	# (they were a floating seat line mid-left; vision batch 3 B).
	if not _keys.is_empty():
		y += KEYS_H
	var anyone: bool = _crew.size() + _bots.size() + _drones.size() > 0
	if line_rows != 0 and anyone:
		y += _head_h() + 4.0
		if line_rows > 0:
			var slots := line_rows * 2
			var bots := mini(1, _bots.size())
			# The drones share one, once there is room beside the people (their
			# bay's row says OUT all the same).
			var dr := 1 if not _drones.is_empty() and (slots >= 4 or _crew.size() + bots < slots) else 0
			var show := line_order(_crew, slots - bots - dr)
			_more = _crew.size() - show.size()
			var chips := []
			for i in show:
				chips.append(["crew", i])
			if _more > 0:
				chips.append(["more", 0])
			if dr > 0:
				chips.append(["drones", 0])
			if bots > 0:
				chips.append(["bots", 0])
			for k in chips.size():
				_rects.append([Rect2(PAD + (k % 2) * (CREW_W + GAP), y + (k / 2) * (LINE_H + 2.0), CREW_W, LINE_H), chips[k][0], chips[k][1]])
			y += ceilf(chips.size() / 2.0) * (LINE_H + 2.0)
		y += 4.0
	elif line_rows == 0 and anyone:
		var x := PAD
		y += _head_h()
		for i in _crew.size():
			if x + CREW_W > BAR_W - PAD + 1.0 and x > PAD:
				x = PAD
				y += CREW_H + GAP
			_rects.append([Rect2(x, y, CREW_W, CREW_H), "crew", i])
			x += CREW_W + GAP
		if not _crew.is_empty():
			y += CREW_H + GAP
		x = PAD
		for i in _drones.size():
			if x + CREW_W > BAR_W - PAD + 1.0 and x > PAD:
				x = PAD
				y += DRONE_H + GAP
			_rects.append([Rect2(x, y, CREW_W, DRONE_H), "drone", i])
			x += CREW_W + GAP
		if not _drones.is_empty():
			y += DRONE_H + GAP
		x = PAD
		if _bots.size() > BOT_CHIPS:
			_rects.append([Rect2(x, y, CREW_W, BOT_H), "bots", 0])
			y += BOT_H + GAP
		elif not _bots.is_empty():
			for i in _bots.size():
				if x + CREW_W > BAR_W - PAD + 1.0 and x > PAD:
					x = PAD
					y += BOT_H + GAP
				_rects.append([Rect2(x, y, CREW_W, BOT_H), "bot", i])
				x += CREW_W + GAP
			y += BOT_H + GAP
		y += 2.0
	_line_y = -1.0
	if line_shown():
		_line_y = y
		y += LINE_ROW
	if not _sys.is_empty():
		var x := PAD
		y += HEAD_H
		# Named rows first; the quiet rest as small icons on one line (FTL's
		# subsystems). Anything in trouble gets a named row until it is fixed.
		# A row whose words do not fit half the bar takes the whole width:
		# nothing is ever cut.
		var minis := []
		var open := false
		var order := []
		for i in _sys.size():
			if _is_core(_sys[i]):
				order.append(i)
		for i in _sys.size():
			if _is_core(_sys[i]):
				continue
			if _tight and _is_main(_sys[i]):
				order.append(i)
			elif not _is_main(_sys[i]) or not _sys[i].has("door") and not _sys[i].has("risen") and str(_sys[i].get("icon", "")) != "":
				minis.append(i)
		for i in order:
			var g: Dictionary = _sys[i]
			# A clone cockpit has two things to say on one line, always.
			var wide: bool = _row_need(g) > SYS_W or bool(g.get("clone", false)) or _wide.has(g.key)
			if wide:
				_wide[g.key] = true
			if open and (wide or x + SYS_W > BAR_W - PAD + 1.0):
				x = PAD
				y += SYS_H + GAP
				open = false
			_rects.append([Rect2(x, y, full if wide else SYS_W, SYS_H), "sys", i])
			open = true
			if wide:
				x = PAD
				y += SYS_H + GAP
				open = false
			else:
				x += SYS_W + GAP
		if open:
			y += SYS_H + GAP
		x = PAD
		for i in minis:
			if x + MINI > BAR_W - PAD + 1.0 and x > PAD:
				x = PAD
				y += MINI + GAP
			_rects.append([Rect2(x, y, MINI, MINI), "sys", i])
			x += MINI + GAP
		if not minis.is_empty():
			y += MINI + GAP
	return y + PAD - GAP


## Where batteries come from, said once under the rows while a supply is low.
const KEYS_H := 21.0
var _keys: Array = []   # [[CAP, words], ...]

## Key caps of the bar's top line: leaving your seat, the gun view switch,
## the control room's doors, pointing, help.
func _key_row() -> Array:
	var me: Dictionary = controller.my()
	var out: Array = []
	var seat: String = me.get("seat", "")
	if seat != "" and me.get("walk", 0) == 0:
		# One F: what is on fire or broken gives it its words (clutter plan, 17, 18).
		out.append([Keybinds.fmt("{man}").to_upper(), "give it" if me.has("asked") else "stand up and fix" if _needs_hands() else "stand up"])   # one key, one meaning: a friend asked
		if seat != "helm" and seat != "control":
			out.append(["Z", "window" if Clarity.gun_pov else "gun view"])
		if seat == "control" and _ship.has_method("control_manned") and _ship.control_manned("doors"):
			out.append([Keybinds.fmt("{lockdown}").to_upper(), "doors"])
	out.append(["HOLD TAB", "point"])
	out.append(["F1", "help"])   # it never goes because a neighbour got longer (vision, 29 Dec): the row closes up
	return out


## Seated with a fire, a hole or a broken system aboard: the one thing to do
## about it. The rows say what and where. Behind a gun that can hit somebody only for
## what ends the fight or the ship (MendNow, vision, 29 Dec); the rest keeps its mark.
func _needs_hands() -> bool:
	var me: Dictionary = controller.my()
	return me.get("seat", "") != "" and me.get("walk", 0) == 0 and _ship.team == me.get("team", -1) \
		and controller.walk_hud.air_drawn.is_empty() and _sys.any(func(g): return g.fires > 0 or g.breaches > 0 or g.broken > 0) \
		and MendNow.why(controller.arena, _ship, me.seat) != ""


## [room inside a key, after it, after its word]: the loose row, or closed up.
const KEY_GAPS := [[10.0, 4.0, 7.0], [6.0, 3.0, 4.0]]

func _keys_wide(gaps: Array) -> float:
	var f := ThemeDB.fallback_font
	var w := -float(gaps[2])
	for kc in _keys:
		w += maxf(16.0, f.get_string_size(kc[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + gaps[0]) + gaps[1] + f.get_string_size(kc[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + gaps[2]
	return w


var keys_end := 0.0   # guard: the row's right end, in the bar's own px

func _draw_keys() -> void:
	var f := ThemeDB.fallback_font
	var x := PAD
	var gaps: Array = KEY_GAPS[0] if PAD + _keys_wide(KEY_GAPS[0]) <= size.x / _scale - PAD else KEY_GAPS[1]
	var y := _top
	for kc in _keys:
		var cw: float = maxf(16.0, f.get_string_size(kc[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + gaps[0])
		var cr := Rect2(x, y, cw, 14.0)
		draw_rect(cr, Color(0.05, 0.07, 0.12, 0.95))
		draw_rect(cr, Color(1, 1, 1, 0.85), false, 1.0)
		Clarity.key_string(self, f, Vector2(x + (cw - f.get_string_size(kc[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x) * 0.5, y + 10.5), kc[0], 9, Color.WHITE)
		x += cw + gaps[1]
		_txt(Vector2(x, y + 11.0), kc[1], 10, Clarity.ACT if kc[1] == "stand up and fix" else Color(1, 1, 1, 0.85))
		x += f.get_string_size(kc[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + gaps[2]
	keys_end = x - gaps[2]


## "Ben brings a battery" and the like, "" = nobody does (BatteryRun).
var _run := BatteryRun.new()
func _friend_fetches() -> String:
	var dry: Array = range(_ship.types.size()).filter(func(i): return _ship.store_max[i] > 0.0 and _ship.store[i] < 1.0 and Supply.kind(_ship.types[i]) == "energy")
	return _run.line(controller.arena, _ship, controller.multiplayer.get_unique_id(), dry, controller._crew_overlay)


func _foot_line() -> String:
	if _ship.team != controller.my().get("team", -1):
		return ""
	var out := PackedStringArray()
	var low := 0
	for g in _sys:
		low = maxi(low, int(g.low))
	if low > 0:
		var ready = _ship.get("reactor_store")
		var batt := false
		var rounds := ""
		for g in _sys:
			if int(g.low) > 0:
				for p in g.supply:
					if p[0] >= 0 and p[0] * 5 <= maxi(p[1], 5):
						if str(p[2]) == "battery":
							batt = true
						elif rounds == "":
							rounds = str(p[2])
		var bar: Control = controller._volley_bar
		if (batt or rounds == "") and bar != null and bar.is_visible_in_tree() and (bar.head_now.begins_with("NO BATTERY: ") or bar.head_now.begins_with("CUT OFF")):
			pass   # said once, over the guns (vision, 25 Dec)
		elif (batt or rounds == "") and _friend_fetches() != "":
			out.append(_friend_fetches())   # a pilot without guns has no such line over them
		elif (batt or rounds == "") and (NearEnd.no_battery_way(_ship, str(controller.my().get("seat", ""))) or Clarity.walking and not WayRound.cut(_ship, ShipInterior.tile_of(controller._walk_pos)).is_empty()):
			out.append("No way to the %s from this room" % SupplyBars.source_name(_ship))
		elif batt or rounds == "":
			# No order to fetch what is not there (vision, 24 Dec).
			out.append("Fetch a battery at the %s%s" % [SupplyBars.source_name(_ship), ("  (%d ready)" % int(ready)) if ready != null else ""] if ready == null or float(ready) >= 1.0
				else "No battery ready yet: the %s is making one" % SupplyBars.source_name(_ship))
		else:
			out.append("Carry %s from a storage room" % rounds if not _no_spares(rounds) else "NO SPARE %s: %s" % [rounds.to_upper(), _spares_hint()])
	return "\n".join(out)


func _hover() -> void:
	var was := "%s%d" % [_hover_kind, _hover_i]
	_hover_kind = ""
	_hover_i = -1
	if _fake != "":
		var bits := _fake.split(":")
		if bits.size() == 2:
			var n := int(bits[1])
			if (bits[0] == "sys" and n < _sys.size()) or (bits[0] == "crew" and n < _crew.size()) or (bits[0] == "bot" and n < _bots.size()) or bits[0] == "bots" or (bits[0] == "drone" and n < _drones.size()):
				_hover_kind = bits[0]
				_hover_i = n
	elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		var m := get_local_mouse_position() / _scale
		for r in _rects:
			if r[1] != "more" and (r[0] as Rect2).grow(GAP * 0.5).has_point(m):
				_hover_kind = r[1]
				_hover_i = r[2]
				break
		if _hover_kind == "" and _full_line() and _line_rect().has_point(m):
			_hover_kind = "line"
			_hover_i = 0
			return   # nothing in the rooms to point out
	# What the ship card and the 3D rooms should point out this frame.
	if _hover_kind == "":
		return
	var tiles: Array = []
	var parts: Array = []
	if _hover_kind == "sys":
		var g: Dictionary = _sys[_hover_i]
		if g.has("door"):
			tiles = Interior.door_tiles(g.door.k)   # the door itself, not the room's middle
		else:
			parts = g.parts
			for i in g.parts:
				for c in _ship.cells_of(i):
					tiles.append(c)
		for t in g.get("tiles", []):
			tiles.append(t)
	elif _hover_kind in ["drone", "drones"]:
		for i in _drones.size():
			if (_hover_kind == "drones" or i == _hover_i) and _drones[i].tile != null:
				tiles.append(_drones[i].tile)
	elif _hover_kind == "bots":
		for e in _bots:
			if e.tile != null:
				tiles.append(e.tile)
	else:
		var e: Dictionary = _crew[_hover_i] if _hover_kind == "crew" else _bots[_hover_i]
		if e.tile != null:
			tiles.append(e.tile)
	Clarity.point_at(_ship.ship_id, parts, tiles, _hover_kind != "sys")


# --- Drawing ---------------------------------------------------------------------

func _ramp(f: float) -> Color:
	if f <= 0.0:
		return Color(0.15, 0.12, 0.12)
	return Clarity.wear(f)


func _txt(p: Vector2, s: String, sz: int, col: Color, w := -1.0) -> void:
	var f := ThemeDB.fallback_font
	draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, w, sz, 3, Color(0, 0, 0, 0.9))
	draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, w, sz, Clarity.ink(col))


## The room a name needs at least: twelve letters of it (vision). Marks beside
## it give way first.
const NAME_KEEP := 12

func _name_w(s: String, sz: int) -> float:
	var t := s if s.length() <= NAME_KEEP else s.left(NAME_KEEP) + "…"
	return ThemeDB.fallback_font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x


func _fit(s: String, sz: int, w: float) -> String:
	var f := ThemeDB.fallback_font
	if f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x <= w:
		return s
	while s.length() > 2 and f.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > w:
		s = s.left(s.length() - 1)
	return s.strip_edges() + "…"


## CREW ABOARD, or while somebody waits at the pod for what your seat can do: their
## name, the pod's sign and the request, over their chip (BoarderNeeds), as large as
## the chip's own name. Whose ship it is about, if not your target, has its own row.
const ASK_SIZE := 14
const ASK_ROW := 17.0
var asked_drawn := ""   # guard: the request as it stands there
var _ask := []          # its rows, [] = none
func _ask_rows() -> Array:
	var me: Dictionary = controller.my()
	if _ship.team != me.get("team", -1) or int(me.get("ship", 0)) != _ship.ship_id:
		return []
	var id: int = controller.multiplayer.get_unique_id()
	var what := BoarderNeeds.words(arena, _ship, str(me.get("seat", "")), id)
	if what == "":
		return []
	var a := BoarderNeeds.asked(arena, _ship, id)
	var rows := ["%s · %s" % [_fit(str(Net.players.get(a.peer, "Crew")).to_upper(), ASK_SIZE, 62.0), what]]
	if a.foe.ship_id != _ship.target_id:
		rows.append("on " + Sides.named(a.foe))
	return rows


## The request calls once, with its words: not again for the same one within CALL_AGAIN,
## and after an alarm, never over it (vision, 29 Dec).
const CALL_AGAIN := 20.0
var calls := 0        # guard
var _called := {}     # who|what -> game time it last stood there
func _call() -> void:
	if _ask.is_empty():
		return
	var now := Defs.game_time()
	if now - float(_called.get(_ask[0], -INF)) < CALL_AGAIN or Sfx.crew_call():
		calls += int(now - float(_called.get(_ask[0], -INF)) >= CALL_AGAIN)
		_called[_ask[0]] = now


func _head_h() -> float:
	return HEAD_H if _ask.is_empty() else ASK_ROW * _ask.size() + 5.0


func _crew_head(y: float) -> void:
	asked_drawn = ", ".join(_ask)
	if _ask.is_empty():
		_txt(Vector2(PAD, y - 4.0), "CREW ABOARD", 10, Color(1, 1, 1, 0.8))
		return
	var top := y - ASK_ROW * _ask.size() - 1.0
	var sign_mid := Vector2(PAD + 8.0, top + ASK_ROW * 0.5 - 1.0)
	if BoarderNeeds.SHOOT in _ask[0]:   # the sign the parts themselves wear
		BoarderNeeds.shoot_at(self, sign_mid, 2.5, 6.5)
	else:
		BoarderNeeds.sign_at(self, sign_mid, 7.0)
	for k in _ask.size():
		_txt(Vector2(PAD + 21.0, top + 13.0 + ASK_ROW * k), _fit(_ask[k], ASK_SIZE, _base.x - PAD * 2.0 - 21.0), ASK_SIZE, Color.WHITE)


func _icon(name: String, r: Rect2, col: Color) -> void:
	# Room glyphs ringless at bar size (vision r5); status marks keep icon_.
	var tx: Texture2D = RoomArt.tex("bare_" + name)
	if tx == null:
		tx = RoomArt.tex("icon_" + name)
	if tx != null:
		draw_texture_rect(tx, r, false, col)


func _draw() -> void:
	_tipc.queue_redraw()
	if _ship == null:
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * _scale)
	var now := Time.get_ticks_msec() / 1000.0
	var pulse := 0.5 + 0.5 * sin(now * 6.0)
	# Dark enough to read over a lit room or a sun.
	MenuLook.ground(self, Rect2(Vector2.ZERO, _base), 0.9)
	var me: Dictionary = controller.my()
	var foreign: bool = _ship.team != me.get("team", -1)
	var crew_y := -1.0
	var sys_y := -1.0
	head_rects.clear()
	drones_drawn.clear()
	saved_drawn.clear()
	bays_drawn.clear()
	for r in _rects:
		if r[1] != "sys" and crew_y < 0.0:
			crew_y = (r[0] as Rect2).position.y
		if r[1] == "sys" and sys_y < 0.0 and r.size() == 3:
			sys_y = (r[0] as Rect2).position.y
	var f := ThemeDB.fallback_font
	if crew_y >= 0.0:
		_crew_head(crew_y)
	if sys_y >= 0.0:
		if foreign:
			# Not yours: said at once, in the enemy's colour.
			_txt(Vector2(PAD, sys_y - 4.0), ("ABANDONED SHIP  " if Sides.is_free(_ship) else "ENEMY " if _ship.design.get("base", false) else "ENEMY SHIP  ") + _ship.design.name.to_upper(), 11, Clarity.ship_glow(_ship))
		else:
			_head(PAD, sys_y, _ship.design.name.to_upper(), Color(1, 1, 1, 0.8))
		if _ship.oxygen < 99.5 and not foreign:
			# Air for the whole ship, said once, on the systems line.
			var a := "SHIP AIR %d %%" % roundi(_ship.oxygen)
			var ac := Clarity.AMBER if _ship.oxygen < 50.0 else Color(1, 1, 1, 0.8)
			var aw := f.get_string_size(a, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			_head(_base.x - PAD - aw, sys_y, a, ac)
		if _loose_shot != "":
			var lx: float = PAD + f.get_string_size(_ship.design.name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 16.0
			RoomAlarm.burst(self, Vector2(lx, sys_y - 8.0), 5.5)
			_head(lx + 9.0, sys_y, _loose_shot, Color.WHITE)
	for r in _rects:
		var hot: bool = r[1] == _hover_kind and r[2] == _hover_i
		match str(r[1]):
			"crew":
				if _line_chips:
					_draw_crew_line(r[0], _crew[r[2]], hot, pulse)
				else:
					_draw_crew(r[0], _crew[r[2]], hot, pulse)
			"more":
				draw_rect(r[0], Color(0.05, 0.07, 0.11, 0.92))
				_txt((r[0] as Rect2).position + Vector2(6, 13), "+%d more" % _more, 11, Color(1, 1, 1, 0.85))
			"bot":
				_draw_bot(r[0], CrewDrones.word(_ship), bot_words(_bots[r[2]]), hot)
			"drone":
				_draw_drone(r[0], _drones[r[2]], hot, pulse)
			"drones":
				_draw_drones(r[0], hot, pulse)
			"bots":
				_draw_bot(r[0], CrewDrones.several(CrewDrones.word(_ship)), bots_words(_bots), hot)
			_:
				_draw_sys(r[0], _sys[r[2]], hot, pulse, foreign)
	# A new trouble: one soft pulse of its row, once (a pale ring that opens
	# and fades over the neighbours; small and slow, it passes the flash check).
	for r in _rects:
		if str(r[1]) == "sys" and (r[0] as Rect2).size.x >= SYS_W:
			var g: Dictionary = _sys[r[2]]
			var age: float = now - float(_since.get(g.key, -100.0))
			if age < 1.4 and int(g.state) >= 2:
				var fa := 1.0 - age / 1.4
				var ease := fa * fa
				var rr: Rect2 = r[0]
				draw_rect(rr.grow(2.0 + 9.0 * (1.0 - fa)), Color(1, 1, 1, 0.75 * ease), false, 2.0 + 3.0 * fa)
				draw_rect(rr, Color(1, 1, 1, 0.16 * ease))
	# A dense shell came through whole armour: said on the room that took it, over
	# its name for a moment. Its icon and what is left of it stay readable.
	for r in _rects:
		if str(r[1]) == "sys" and (r[0] as Rect2).size.x >= SYS_W and FabGear.shows_through(_ship, _sys[r[2]].parts):
			var rr: Rect2 = r[0]
			var tw := f.get_string_size(FabGear.THROUGH, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			var tag := Rect2(rr.position.x + 26.0, rr.position.y + 1.0, tw + 8.0, 15.0)
			draw_rect(tag, Color.WHITE)
			draw_string(f, tag.position + Vector2(4, 12), FabGear.THROUGH, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.03, 0.04, 0.07))
	_draw_line()
	if _foot != "":
		var hush: bool = controller.supply_bars != null and controller.supply_bars.has_method("hushed") and controller.supply_bars.hushed()
		var fl := _foot.split("\n")
		foot_caps.clear()
		for k in fl.size():
			# A thing to do has its key in a cap (vision, 24 Dec).
			var fx := PAD
			var fy: float = PAD + 11.0 + 16.0 * k
			for r: Array in controller.cap_runs(fl[k]):
				var rw := ThemeDB.fallback_font.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				if r[1]:
					foot_caps.append(r[0])
					draw_rect(Rect2(fx, fy - 11.0, rw + 10.0, 14.0), Color(0.05, 0.07, 0.12, 0.95))
					draw_rect(Rect2(fx, fy - 11.0, rw + 10.0, 14.0), Color(1, 1, 1, 0.85), false, 1.0)
					fx += 5.0
				if r[1]:
					Clarity.key_string(self, ThemeDB.fallback_font, Vector2(fx, fy), r[0], 11, Color.WHITE)
				else:
					_txt(Vector2(fx, fy), r[0], 11, Color(WARN, 0.4 if hush else 0.8 + 0.2 * pulse))
				fx += rw + (5.0 if r[1] else 0.0)
	if not _keys.is_empty():
		_draw_keys()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


var _saved := {}      # gun -> what its gunner has saved up, as last seen
var _free_at := {}    # gun -> when its last free shot went out
var saved_drawn := {} # guard: gun -> share drawn in its extra pip
var drones_drawn: Array = []   # guard: [words, width, room for them]
var bays_drawn := {}           # guard: row -> [word, words end at x, bodies start at x]
var head_rects: Array = []   # guard: the words on the line over the rows

const TILE := Color(0.13, 0.165, 0.24, 0.85)   # a room or a person at rest: a lighter field, no frame

## A frame means it can be pressed (MenuLook): the rows have one while TAB lets you point.
func _edge(r: Rect2) -> void:
	if Clarity.informed:
		draw_rect(r, MenuLook.EDGE, false, 1.0)


func _head(x: float, y: float, words: String, col: Color) -> void:
	var hf := MenuLook.face(700, 1)
	draw_string_outline(hf, Vector2(x, y - 4.0), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(0, 0, 0, 0.9))
	draw_string(hf, Vector2(x, y - 4.0), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Clarity.ink(col))
	head_rects.append(Rect2(x, y - 14.0, ThemeDB.fallback_font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x, 12.0))


## What skill at a station has saved up towards a shot that costs nothing: one
## line for all guns of the row, [[gun, share]] ("" = none). The pilot's guns
## have no gunner (QA, 24 Dec).
static func free_words(ship: Node, guns: Array) -> String:
	if guns.is_empty():
		return ""
	var who := "pilot" if ship.seat_of[guns[0][0]] == "helm" else "gunner"
	if guns.size() == 1:
		return "FREE SHOT: %d %% saved up by the %s's skill" % [roundi(guns[0][1] * 100.0), who]
	return "FREE SHOTS saved up by the %s's skill: %s" % [who, ", ".join(guns.map(func(g): return "%d %%" % roundi(g[1] * 100.0)))]


## A chip has the short name of a room, for a boarder as for your crew.
static func short_room(room: String) -> String:
	return room if room.begins_with("GUN ") else room.trim_suffix(" ROOM")


## A bot's chip: its room; away from its station the job stands first.
static func bot_words(e: Dictionary) -> String:
	var job: String = {"fire": "FIRE", "seal": "SEALING"}.get(e.kind, "")
	var where := short_room(str(e.where))
	return "%s · %s" % [job, where] if job != "" and where != "" else (job if job != "" else where)


static func bots_words(bots: Array) -> String:
	var away := bots.filter(func(e): return e.has("away")).size()
	return "%d at their stations" % bots.size() if away == 0 else "%d, %d away" % [bots.size() - away, away]


func _draw_bot(r: Rect2, tag: String, words: String, hot: bool) -> void:
	var f := ThemeDB.fallback_font
	draw_rect(r, Color(0.05, 0.07, 0.11, 0.92))
	draw_rect(r, Color(1, 1, 1, 0.22), false, 1.0)
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	var tw := f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 6.0
	var br := Rect2(r.position + Vector2(4, 3.5), Vector2(tw, 13))
	draw_rect(br, Color(0.1, 0.1, 0.12))
	draw_rect(br, Color(1, 1, 1, 0.6), false, 1.0)
	draw_string(f, br.position + Vector2(3.0, 10.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.9))
	var tx := br.end.x + 5.0
	_txt(Vector2(tx, r.position.y + 14.0), _fit(words, 11, r.end.x - 4.0 - tx), 11, Color(0.75, 0.86, 1.0))


## One drone that is out: its bay's sign, what it does and where, its health.
func _draw_drone(r: Rect2, d: Dictionary, hot: bool, pulse: float) -> void:
	draw_rect(r, Color(0.05, 0.07, 0.11, 0.92))
	if d.hp < 0.4:
		draw_rect(r.grow(1.0), Color(BAD, 0.55 + 0.45 * pulse), false, 2.5)
	else:
		draw_rect(r, Color(1, 1, 1, 0.3), false, 1.0)
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	_body(Rect2(r.position + Vector2(6.0, 2.0), Vector2(15.0, 16.0)), Color(0.6, 0.6, 0.65) if d.off else OK, OutDrones.is_out(d.kind))
	var hr := Rect2(r.position + Vector2(4.0, 19.5), Vector2(19.0, 2.5))
	draw_rect(hr.grow(0.5), Color(0, 0, 0, 0.9))
	draw_rect(Rect2(hr.position, Vector2(hr.size.x * d.hp, hr.size.y)), _ramp(d.hp))
	var tx := r.position.x + 28.0
	var w := r.end.x - 4.0 - tx
	var words := drone_words(d, w)
	var fs := 11 if ThemeDB.fallback_font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x <= w else 10
	_txt(Vector2(tx, r.position.y + 16.0), words, fs, Color.WHITE if d.off or DRONE_JOB.has(d.job) else Color(0.75, 0.86, 1.0))
	drones_drawn.append([words, ThemeDB.fallback_font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, w])


## All of them on one line, when the bar runs out of room.
func _draw_drones(r: Rect2, hot: bool, pulse: float) -> void:
	var hurt := _drones.any(func(d): return d.hp < 0.4)
	draw_rect(r, Color(0.05, 0.07, 0.11, 0.92))
	draw_rect(r, Color(BAD, 0.55 + 0.45 * pulse) if hurt else Color(1, 1, 1, 0.3), false, 2.5 if hurt else 1.0)
	if hot:
		draw_rect(r.grow(1.0), PALE, false, 2.0)
	var words := "1 DRONE OUT" if _drones.size() == 1 else "%d DRONES OUT" % _drones.size()
	_txt(r.position + Vector2(5.0, 12.5), words, 11, Color(0.75, 0.86, 1.0))
	drones_drawn.append([words, 0.0, r.size.x])


## The bodies on a bay's racks, right end at x: one small drone each, an
## empty square for each that is missing. Several bays: one and a number.
func _draw_bodies(x: float, y: float, b: Dictionary, flies := false) -> float:
	if b.n > 1:
		var n := "x %d" % b.left
		var nw := ThemeDB.fallback_font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		_txt(Vector2(x - nw, y + 9.0), n, 10, Color.WHITE)
		_body(Rect2(x - nw - 11.0, y, 8.0, 9.0), OK, flies)
		return x - nw - 11.0
	for k in BayDrones.BODIES:
		var r := Rect2(x - 11.0 * (BayDrones.BODIES - k) + 2.0, y, 8.0, 9.0)
		if k < b.left:
			_body(r, OK, flies)
		else:
			draw_rect(Rect2(r.position + Vector2(0.5, 1.0), Vector2(7.0, 7.0)), Color(1, 1, 1, 0.5), false, 1.0)
	return x - 11.0 * BayDrones.BODIES


## A drone, drawn for 8 x 9 px: a box with one round eye, on two wheels; one
## that flies outside has two swept wings instead.
func _body(r: Rect2, col := OK, flies := false) -> void:
	var k := r.size.x / 8.0
	if flies:
		var o := r.position
		draw_rect(Rect2(o + Vector2(2.0, 0.5) * k, Vector2(4.0, 6.0) * k), col)
		draw_circle(o + Vector2(4.0, 3.0) * k, 1.3 * k, Color(0.05, 0.07, 0.11))
		draw_colored_polygon(PackedVector2Array([o + Vector2(2.0, 2.5) * k, o + Vector2(2.0, 6.0) * k, o + Vector2(-0.6, 8.8) * k]), col)
		draw_colored_polygon(PackedVector2Array([o + Vector2(6.0, 2.5) * k, o + Vector2(6.0, 6.0) * k, o + Vector2(8.6, 8.8) * k]), col)
		return
	draw_rect(Rect2(r.position, Vector2(8.0, 6.0) * k), col)
	draw_circle(r.position + Vector2(4.0, 3.0) * k, 1.5 * k, Color(0.05, 0.07, 0.11))
	# Wheels, never legs: only a person stands on two feet (vision, 29 Dec).
	draw_circle(r.position + Vector2(1.8, 7.9) * k, 1.4 * k, col)
	draw_circle(r.position + Vector2(6.2, 7.9) * k, 1.4 * k, col)


func _draw_mini(r: Rect2, g: Dictionary, hot: bool) -> void:
	var worst := 1.0
	for f in g.pips:
		worst = minf(worst, maxf(f, 0.0))
	var col := OK if g.state == 0 else _ramp(worst)
	var fill := maxf(worst, 0.08)
	if g.key == "ward":
		# Its line is how ready it is, not its health (damage that matters
		# gives it a named row): full = stops the next bomb, a dim icon over a
		# line that fills = coming back (vision, 23 Dec).
		var ws := ShipSystems.ward_state(_ship)
		if ws[1] > 0 and ws[0] == 0:
			fill = maxf(ws[3], 0.04)
			col = Color(col, 0.45)
	draw_rect(r, TILE)
	_edge(r)
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	_icon(g.icon, Rect2(r.position + Vector2(5.5, 3.0), Vector2(20, 20)), col)
	if str(g.name).ends_with(" · SHUT"):
		VaultWords.bars(self, Rect2(r.position + Vector2(5.5, 3.0), Vector2(20, 20)))
	if g.has("shot"):
		RoomAlarm.burst(self, r.position + Vector2(23.0, 9.0), 6.0)
	var br := Rect2(r.position.x + 4.0, r.end.y - 6.0, r.size.x - 8.0, 3.0)
	draw_rect(br, Color(0, 0, 0, 0.9))
	draw_rect(Rect2(br.position, Vector2(br.size.x * fill, 3.0)), Color(col, 1.0))


func _draw_sys(r: Rect2, g: Dictionary, hot: bool, pulse: float, foreign := false) -> void:
	if r.size.x < SYS_W:
		_draw_mini(r, g, hot)
		return
	var st: int = g.state
	var n: int = g.parts.size()
	var worst := 1.0
	for fr in g.pips:
		worst = minf(worst, maxf(fr, 0.0))
	var dead: bool = st == 5 or (n > 0 and g.broken + g.gone == n)
	var live := 1.0   # the weakest part still working
	for fr in g.pips:
		if fr > 0.0:
			live = minf(live, fr)
	var col := OK if live >= 0.6 else _ramp(live)
	if dead:
		col = Color(0.6, 0.6, 0.65)
	# A row lost outright is the worst state and reads at least as loud as
	# 1 of 2 LOST (QA r13: the grey LOST chip looked calmest).
	var loud := st >= 2
	# Urgency reads by fill and shape, not hue alone (QA r11, vision):
	# 3 = fire / breach: the whole row filled, thick frame;
	# 2 = broken: thick frame and a filled icon cell;
	# 1 = empty, off, sun heat: a thin dashed frame, no fill.
	var urg := 0
	if loud:
		urg = 3 if (st == 3 or st == 4) else (2 if (g.broken > 0 or g.gone > 0) else 1)
	var breaking: bool = g.has("door") and not g.door.broken
	# At a door the frame swells with the blows you hear; the rest stands still.
	var glow: float = RoomAlarm.swell(arena, g.door.k) if breaking else 0.8 + 0.2 * pulse
	if g.has("door") and not breaking:
		urg = 2
	if breaking:
		pulse = 0.0
	if urg == 3:
		draw_rect(r, ALARM_FILL)
	else:
		draw_rect(r, TILE if st != 5 else Color(0, 0, 0, 0.92))
	if loud:
		if urg == 3:
			draw_rect(r.grow(1.0), Color(ALARM_EDGE, glow), false, 3.5)
		elif urg == 2 and str(g.word) == "LOST":
			# LOST: louder than BROKEN and a shape of its own (vision r13):
			# a heavier frame, and the icon cell black with a white X (the
			# health ramp's "dead" mark), so it is never BROKEN in grey.
			var cell := Rect2(r.position, Vector2(30.0, r.size.y))
			draw_rect(cell, Color(0, 0, 0, 1.0))
			draw_rect(r.grow(1.5), Color(BAD.lightened(0.15), 0.85 + 0.15 * pulse), false, 4.0)
		elif urg == 2:
			draw_rect(Rect2(r.position, Vector2(30.0, r.size.y)), Color(0.42, 0.16, 0.0, 0.96))
			draw_rect(r.grow(1.0), Color(BAD, 0.75 + 0.25 * pulse), false, 2.5)
		else:
			_dashed(r.grow(1.0), Color(WARN, 0.85))
	elif g.you:
		draw_rect(r, PALE, false, 1.5)
	else:
		_edge(r)
	var ending := NearEnd.shown(_ship)
	var ends: bool = int(ending.get("part", -1)) in g.parts
	if ends:   # the row that ends the ship stands out from every other trouble
		draw_rect(r.grow(1.5), Color(NearEnd.colour(ending), 0.8 + 0.2 * pulse), false, 4.0)
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	var ir := Rect2(r.position + Vector2(4.0, 4.0), Vector2(22, 22))
	var badge := _badge(g)
	var all_off: bool = g.off > 0 and g.off == n - g.broken - g.gone
	var right := r.end.x - 4.0
	var f := ThemeDB.fallback_font
	if g.has("door"):
		draw_circle(ir.get_center(), 11.5, Color(0, 0, 0, 0.95))
		DoorMark.draw(self, ir.get_center(), Vector2(7.0, 0.0), Interior.DOOR_BROKEN if g.door.broken else Interior.DOOR_CLOSED, _ship.door_locked(g.door.k),
			[_ship.door_work.get(g.door.k, [0, false])[0], false])
	elif badge != "":
		# While trouble lasts its mark takes the icon's place: flame, crack
		# or wrench on a dark disc (the name beside it says which system).
		var bc := ir.get_center()
		draw_circle(bc, 10.5 + pulse * 0.8, Color(0, 0, 0, 0.95))
		draw_arc(bc, 10.5 + pulse * 0.8, 0, TAU, 20, WARN if st != 4 else BAD.lightened(0.25), 1.5)
		_icon(badge, Rect2(bc - Vector2(8, 8), Vector2(16, 16)), Color.WHITE)
	else:
		_icon(g.icon, ir, col)
		if str(g.name).ends_with(" · SHUT"):
			VaultWords.bars(self, ir)
		if all_off:
			# Switched off: hatched, like the ship card.
			for o in [5.0, 11.0, 17.0]:
				draw_line(ir.position + Vector2(o - 5.0, 22.0), ir.position + Vector2(o + 5.0, 0.0), Color(0.8, 0.82, 0.88, 0.85), 1.5)
		if dead or str(g.word) == "LOST":
			draw_line(ir.position + Vector2(2, 2), ir.end - Vector2(2, 2), Color.WHITE, 3.0)
			draw_line(Vector2(ir.position.x + 2, ir.end.y - 2), Vector2(ir.end.x - 2, ir.position.y + 2), Color.WHITE, 3.0)
	if g.has("shot"):
		RoomAlarm.burst(self, ir.position + Vector2(16.0, 18.0), 6.5)
	var tag := _row_tag(g)
	var none := tag in ["NO ONE", "AWAY"]
	var line2_right := r.end.x - 5.0
	if ends:   # at the end of line 2, whatever else the row says
		var es := NearEnd.share(ending)
		var ew := f.get_string_size(es, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 8.0
		var er := Rect2(line2_right - ew + 2.0, r.position.y + 17.0, ew, 13.0)
		draw_rect(er, NearEnd.colour(ending))
		draw_string(f, er.position + Vector2(4.0, 11.0), es, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.BLACK)
		line2_right = er.position.x - 3.0
	if tag != "":
		var ts := 9 if tag == "AWAY" else 10
		var tw := f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x + 6.0
		var tr := Rect2(right - tw, r.position.y + 3.0, tw, 13.0)
		draw_rect(tr, PALE if g.you else Color(0.05, 0.06, 0.09))
		draw_rect(tr, Color(1, 1, 1, 0.45) if none else Color.WHITE, false, 1.0)
		draw_string(f, tr.position + Vector2(3.0, 10.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, Color.BLACK if g.you else (Color(1, 1, 1, 0.85) if none else Color.WHITE))
	var tx := r.position.x + 30.0
	_txt(Vector2(tx, r.position.y + 13.0), _row_text(g), 11, Color.WHITE if not dead else Color(1, 1, 1, 0.7))
	# Line 2: health first (a pip per part; hollow = broken, faint = gone;
	# many parts = one small gauge), then the supply blocks.
	var py := r.position.y + 19.0
	var hx := tx
	if g.word != "":
		# Trouble, always in this spot and this form: FIRE, BREACH, BROKEN,
		# LOST, NO MISSILES / NO SHELLS / NO BATTERY, LOW, NO CREW, NO PILOT, OFF 4 s · EMP, HACKED.
		var word: String = g.word
		var waits: bool = g.has("line") and int(g.line.n) > 0 and g.broken + g.gone == n
		if breaking:
			word = "DOOR  %d s" % g.door.secs
		elif word == "CRYSTAL WALL":
			word = "CRYSTAL WALL  %d s" % g.wall
		elif waits:
			pass   # all of them: the room goes to the people it keeps waiting
		elif word == "BROKEN" and n > 1:
			word = "BROKEN" if g.broken == n else "%d of %d BROKEN" % [g.broken, n]
		elif word == "LOST" and n > 1 and g.gone < n:
			word = "%d of %d LOST" % [g.gone, n]
		elif word == "PROBE":
			word = Keybinds.fmt("PROBE: hold {fix}")
		elif (word in ["TOO FEW CREW", "NO PILOT", "NO COMMAND"] or SeatFirst.is_reason(word)) and g.off > 0 and g.off < n - g.broken - g.gone:
			word = "%d of %d OFF" % [g.off, n]
		elif word in ["OFF", "HACKED"]:
			word = off_row(word, g.zap, n, g.off_s, g.off_by)
		var wc := Color.WHITE
		if int(g.get("sun", 0)) > 0:
			# The arc's own strength, then how it fares: one fixed short form
			# in the row's own voice (the row never grows); the whole
			# sentence is on the pointing plate.
			word = "SUN %d %% %s" % [roundi(Clarity.sun_heat_arc_frac(_ship) * 100.0), ["", "HOLDING", "FAILING", "LAST CHARGE", ""][g.sun]]
			if g.sun == 4:
				word = "SUN: ARC DOWN"   # short, so the battery gauge stays beside it; the countdown is on the plate
			wc = Color("f0c080") if g.sun == 1 else Color(Color("ff8a3d"), 0.8 + 0.2 * pulse)
		var wfs := 10 if f.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x <= line2_right - hx - 2.0 else 9
		_txt(Vector2(hx, py + 9.0), word, wfs, wc)
		hx += f.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, wfs).x + 4.0
	elif g.has("bay"):
		var bw := bay_word(g.bay)
		_txt(Vector2(hx, py + 9.0), bw, 10, Color.WHITE)
		hx += f.get_string_size(bw, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 4.0
	elif g.has("auto"):
		_txt(Vector2(hx, py + 9.0), g.auto, 10, WARN if HelmLines.soon(_ship) else Color.WHITE)
		hx += f.get_string_size(g.auto, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 4.0
	elif int(g.get("runs", 0)) + int(g.get("idle", 0)) > 0:
		var rw := room_line(g.runs, g.idle)
		_txt(Vector2(hx, py + 9.0), rw, 10, Color.WHITE)
		hx += f.get_string_size(rw, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 4.0
	elif str(g.get("job", {}).get("word", "")) != "":
		# The fabricator: seconds and a filling bar, then READY on a pale
		# plate, so somebody comes back for what lies there.
		var jw: String = g.job.word
		var jr := Rect2(hx, py - 2.0, line2_right - hx - 2.0, 12.0)
		if jw == "READY":
			draw_rect(jr, PALE)
			draw_string(f, jr.position + Vector2(4.0, 10.0), jw, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.BLACK)
		else:
			_txt(Vector2(hx, py + 8.0), jw, 10, Color.WHITE)
			var jb := Rect2(hx + 28.0, py, maxf(10.0, line2_right - hx - 30.0), 8.0)
			draw_rect(jb, Color(0, 0, 0, 0.9))
			draw_rect(Rect2(jb.position, Vector2(jb.size.x * float(g.job.frac), jb.size.y)), OK)
			draw_rect(jb, Color(1, 1, 1, 0.5), false, 1.0)
	elif n > 0 and n <= 4:
		for k in n:
			var pr := Rect2(hx, py, 9.0, 8.0)   # a block, like the supply blocks
			draw_rect(pr, Color(0, 0, 0, 0.9))
			draw_rect(pr, _ramp(g.pips[k]))
			hx += 11.0
	elif n > 4:
		var br := Rect2(hx, py, 30.0, 8.0)
		draw_rect(br, Color(0, 0, 0, 0.9))
		draw_rect(br, _ramp(live))
		draw_rect(br, Color(1, 1, 1, 0.5), false, 1.0)
		hx = br.end.x + 2.0
	if g.has("bay") and st != 5:
		var need := 26.0 if g.bay.n > 1 else 11.0 * BayDrones.BODIES
		if hx + need <= line2_right:
			bays_drawn[g.key] = [bay_word(g.bay) if g.word == "" else str(g.word), hx - 4.0, _draw_bodies(line2_right, py, g.bay, g.key in FLYERS)]
	if g.has("line"):
		var sw := station_words(g.line, g.clone)
		var sww := f.get_string_size(sw, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var keep := 60.0 if not g.supply.is_empty() else 0.0   # the battery stays
		if sw != "" and hx + 4.0 + sww <= line2_right - keep:
			_txt(Vector2(hx + 4.0, py + 9.0), sw, 10, Color.WHITE if int(g.line.n) > 0 else Color(0.75, 0.86, 1.0))
			hx += 4.0 + sww + 4.0
		if int(g.line.n) > 0 and g.line.secs >= 0:
			var lr := Rect2(r.position.x + 1.0, r.end.y - 2.0, r.size.x - 2.0, 2.0)
			draw_rect(lr, Color(0.13, 0.16, 0.23))
			draw_rect(Rect2(lr.position, Vector2(lr.size.x * g.line.frac, lr.size.y)), OK)
	if not g.supply.is_empty() and line2_right - hx > 30.0:
		_draw_supply(Rect2(hx + 5.0, py - 1.0, line2_right - hx - 5.0, 10.0), g, pulse)
	elif not g.supply.is_empty() and (int(g.get("sun", 0)) > 0 or g.off_s > 0) and _row_tag(g) == "":
		# Sun heat fills line 2: the battery gauge moves up beside the name
		# instead of vanishing (vision r4), it is what keeps the arc alive.
		var nw: float = f.get_string_size(_row_text(g), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var gx: float = maxf(tx + nw + 8.0, r.end.x - 60.0)
		if r.end.x - 5.0 - gx > 30.0:
			_draw_supply(Rect2(gx, r.position.y + 4.0, r.end.x - 5.0 - gx, 10.0), g, pulse)


## The extra pip behind a gun's shots: it fills from below while its gunner
## (STATION) saves up, and a full one is a shot that costs nothing: it flares
## once and the row stays as it was.
func _draw_saved(b: Rect2, saved: float, gun: int) -> void:
	var age := Time.get_ticks_msec() / 1000.0 - float(_free_at.get(gun, -9.0))
	draw_rect(b, Color(0.05, 0.06, 0.1))
	var h := roundf(b.size.y * clampf(saved, 0.0, 1.0))
	draw_rect(Rect2(b.position.x, b.end.y - h, b.size.x, h), PALE)
	if age < 1.2:
		draw_rect(b.grow(1.0 + 2.0 * age), Color(PALE, 1.0 - age / 1.2))
	draw_rect(b, PALE, false, 1.0)
	saved_drawn[gun] = saved


func _draw_supply(r: Rect2, g: Dictionary, pulse: float) -> void:
	var col := ENERGY if g.kind == "energy" else AMMO
	var m := r.position + Vector2(3.0, r.size.y * 0.5)
	if g.kind == "energy":
		draw_polyline(PackedVector2Array([m + Vector2(2, -5), m + Vector2(-2, 0), m + Vector2(2, 0), m + Vector2(-2, 5)]), col, 1.5)
	else:
		draw_rect(Rect2(m + Vector2(-2, -1), Vector2(5, 6)), col)
		draw_colored_polygon(PackedVector2Array([m + Vector2(-2, -1), m + Vector2(3, -1), m + Vector2(0.5, -5)]), col)
	var x0 := r.position.x + 10.0
	var left := 0
	var total := 0
	for p in g.supply:
		total += maxi(p[1], 1) + (1 if p.size() > 3 else 0)
		left += maxi(p[0], 0)
	var avail := r.end.x - x0
	var bw := floorf((avail - 3.0 * (g.supply.size() - 1)) / maxf(total, 1.0)) - 1.0
	var x := x0
	if bw >= 3.0:
		bw = minf(bw, 9.0)
		for p in g.supply:
			for k in maxi(p[1], 1):
				var b := Rect2(x, r.position.y + 1.0, bw, r.size.y - 2.0)
				if p[0] < 0:
					draw_rect(b, Color(0.1, 0.1, 0.1))
					draw_line(b.position, b.end, Color(1, 1, 1, 0.8), 1.0)
				elif k < p[0]:
					draw_rect(b, col)
				else:
					draw_rect(b, Color(0.12, 0.14, 0.2))
					draw_rect(b, Color(col, 0.4), false, 1.0)
				x += bw + 1.0
			if p.size() > 3:
				_draw_saved(Rect2(x + 1.0, r.position.y + 1.0, bw, r.size.y - 2.0), p[3], p[4])
				x += bw + 2.0
			x += 3.0
	else:
		# Too many shots for blocks: one gauge (the plate has the number).
		var br := Rect2(x0, r.position.y + 1.0, minf(avail, 60.0), r.size.y - 2.0)
		draw_rect(br, Color(0.12, 0.14, 0.2))
		draw_rect(Rect2(br.position, Vector2(br.size.x * float(left) / maxf(total, 1.0), br.size.y)), col)
		draw_rect(br, Color(col, 0.5), false, 1.0)
		x = br.end.x
	if g.low > 0:
		draw_rect(Rect2(x0 - 2.0, r.position.y - 1.0, x - x0 + 2.0, r.size.y + 2.0), Color(1, 1, 1, 0.4 + 0.6 * pulse), false, 1.5)


## Read when drawn, never cached: it clears the moment the builder closes.
## DESIGNING, AWAY (60 s without a key or the mouse, SeatSwap) or "".
func gone_word(e: Dictionary) -> String:
	if e.bot or e.foe or e.get("dead", false):
		return ""
	var c: Dictionary = arena.crew.get(e.peer, {})
	if controller.designing if e.you else bool(c.get("designing", false)):
		return "DESIGNING"
	return "AWAY" if c.get("away", false) and not e.you else ""


var foe_chip := Rect2()   # guard: where the last boarder's chip was drawn


func _draw_crew(r: Rect2, e: Dictionary, hot: bool, pulse: float) -> void:
	var team_col: Color = Clarity.glow(_ship.team if not e.foe else (1 - _ship.team if _ship.team < 2 else 0))
	var gone: bool = e.get("dead", false)
	var hurt: bool = e.hp < 0.4 and not gone
	draw_rect(r, TILE if not e.foe else ALARM_FILL)
	if e.foe:
		foe_chip = Rect2(global_position + r.position * _scale, r.size * _scale)
		# Boarder: filled like a row on fire, for it carries the alarm once the
		# plate has gone (clutter plan); dashed = enemy everywhere in this HUD.
		_dashed(r, ALARM_EDGE)
	elif hurt:
		draw_rect(r.grow(1.0), Color(BAD.r, BAD.g, BAD.b, 0.55 + 0.45 * pulse), false, 2.5)
	elif float(e.get("air", 99.0)) <= Outside.LOW:
		draw_rect(r.grow(1.0), Color(Outside.AMBER, 0.55 + 0.45 * pulse), false, 2.5)
	else:
		_edge(r)   # the one pale frame on the screen is on the room you are in; here YOU stands on the badge
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	# Badge: initials on the team colour; YOU pale.
	var br := Rect2(r.position + Vector2(4, 4), Vector2(26, 20))
	var robot: bool = e.has("robot")
	var mate: bool = e.has("mate")
	draw_rect(br, PALE if e.you else (Color(0.1, 0.1, 0.12) if e.bot or mate or gone or e.foe else team_col.darkened(0.35)))
	draw_rect(br, Color.WHITE if not e.bot else Color(1, 1, 1, 0.5), false, 1.0)
	var tag: String = "YOU" if e.you else ("CREW" if e.bot or robot else Clarity.initials(e.name))
	var f := ThemeDB.fallback_font
	var tw := f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	if e.foe:   # whose it is, a person or a bot: the word tells them apart (vision)
		TeamSign.draw(self, br.get_center(), TeamSign.LEAST / _scale, int(arena.crew.get(e.peer, {}).get("team", -1)))
	elif mate:
		_capped_head(Rect2(br.position + Vector2(6.0, 3.0), Vector2(14.0, 14.0)), Color(1, 1, 1, 0.5) if gone else Color.WHITE)
	else:
		draw_string(f, br.position + Vector2((26.0 - tw) * 0.5, 14.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.BLACK if e.you else Color.WHITE)
	# Health under the badge: the clarity ramp with a dark edge.
	var hr := Rect2(r.position + Vector2(4, 28), Vector2(26, 5))
	if mate and gone:
		pass
	elif not e.bot:
		draw_rect(hr.grow(1.0), Color(0, 0, 0, 0.9))
		draw_rect(Rect2(hr.position, Vector2(26.0 * e.hp, 5.0)), _ramp(e.hp))
	else:
		draw_rect(hr.grow(1.0), Color(0, 0, 0, 0.9))
		draw_rect(hr, Color(1, 1, 1, 0.25))
	var tx := r.position.x + 35.0
	var tw2 := r.size.x - 39.0
	var top: String = e.name if not e.you else str(Net.players.get(e.peer, "You"))
	var end := r.end.x - 5.0
	if e.has("air"):
		Outside.helmet(self, Vector2(r.end.x - 13.0, r.position.y + 9.0), 4.5)
		end -= 18.0
	# On Tab all three skills take the second line; the room is on the plan
	# then. A name is never cut to a stump for them (vision).
	var all: bool = Clarity.informed and not e.foe and not e.bot and not mate and not gone and not e.has("air") and arena.crew.get(e.peer, {}).has("skill")
	# The race beside the name; a boarder's only while somebody sees them.
	var nx := tx
	if not e.bot and not robot and not (e.foe and e.tile == null) and arena.crew.has(e.peer):
		RaceSigns.draw(self, Rect2(tx - 1.0, r.position.y + 3.0, RaceSigns.SIZE, RaceSigns.SIZE), RaceSigns.of(arena.crew[e.peer]), Color(1, 1, 1, 0.5) if gone else Color.WHITE, _scale)
		nx += RaceSigns.SIZE + 2.0
	if not all:
		if _name_w(top, 12) <= end - SkillSigns.NUMBER_W - 3.0 - nx:
			end = _draw_skills(e, end, r.position.y + 10.0)
		else:
			skills_drawn.erase(e.peer)   # pointing at the chip shows them all
	var sz := 12
	while sz > 10 and _name_w(top, sz) > end - nx:
		sz -= 1
	names_drawn[e.peer] = _fit(top, sz, end - nx)
	_txt(Vector2(nx, r.position.y + 14.0), names_drawn[e.peer], sz, Color.WHITE if not e.bot else Color(1, 1, 1, 0.65))
	if all:
		_draw_skills(e, tx + 4.0, r.position.y + 26.0)
		return
	var where: String = short_room(e.where) if e.where != "" else ("AT BASE" if _ship.design.get("base", false) else "ABOARD")
	var low: String = where
	var lc := Color(0.75, 0.86, 1.0) if float(e.get("air", 99.0)) > Outside.LOW else Outside.AMBER
	if e.foe:
		lc = Color.WHITE
	var loaded: bool = e.get("foot", false) and e.carry > 0 and not e.kind in ["fire", "breach", "repair", "fix"]
	if e.job != "" and e.seat == "" and not loaded:
		# R jobs say one short word (vision: nothing cut at 1280x720).
		var word: String = job_word(e.kind, e.job, e.job.to_lower())
		low = "%s · %s" % [where, word]
		# Never an ellipsis ("COCKPIT · carryin…"): when both do not fit,
		# your own chip keeps the job (the top line says where you are),
		# a crewmate's keeps the place (pointing gives the rest).
		if f.get_string_size(low, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x > tw2:
			low = word if e.you else where
		if e.kind == "fire" and not e.foe:
			low = word   # the fire stands in its own row: the job alone
		lc = WARN if e.kind in ["fire", "breach", "repair", "fix"] else lc
	# On foot in a room with a seat a friend read like the one who sits there.
	elif e.get("foot", false):
		low = "HAS A BATTERY" if loaded else "%s · on foot" % where.trim_suffix(" ROOM")
		if f.get_string_size(low, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x > tw2:
			low = "on foot"
	if e.get("way", "") != "":
		low = str(e.way).replace("COMMAND DECK", "COMMAND")   # as on the small chip: whole, never cut
		lc = Color.WHITE
	if mate:
		low = e.does
	var off := gone_word(e) if not mate else ""
	if off != "":
		# Aboard, but not at the controls: F at their station takes it.
		low = "%s · %s" % [where, off]
		if f.get_string_size(low, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x > tw2:
			low = off
		lc = Color.WHITE
	chip_low[e.peer] = low
	var fits := _fit(low, 11, tw2)
	if fits != low:
		low_cut[low] = fits
	_txt(Vector2(tx, r.position.y + 30.0), fits, 11, lc)
	if e.get("stuck", false):
		_cross(Vector2(tx + f.get_string_size(low, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12.0, r.position.y + 26.0), 3.5)


## What this person is good at: the best alone, left of `end`; returns where
## the words must stop. On Tab all three, from `end` on (SkillSigns).
var chip_low := {}       # guard: peer -> the second line
var low_cut := {}        # guard: second lines that did not fit -> as cut
var names_drawn := {}    # guard: peer -> the name as cut
var skills_drawn := {}   # guard: peer -> [[what, level], ...]

func _draw_skills(e: Dictionary, end: float, y: float, short := false) -> float:
	skills_drawn.erase(e.peer)
	var c: Dictionary = arena.crew.get(e.peer, {})
	if e.foe or e.bot or e.get("dead", false) or not c.has("skill"):
		return end
	var show := []
	if Clarity.informed and not short and not e.has("air"):
		for w: String in Skill.WHAT:
			show.append([w, Skill.level(c, w)])
		for k in show.size():
			SkillSigns.draw_number(self, end - 2.0 + k * 25.0, y, show[k][0], show[k][1], e.you and SkillSigns.fresh(show[k][0]))
	else:
		var b := SkillSigns.best(e.peer, c)
		if b.is_empty():
			return end
		show = [b]
		end -= SkillSigns.NUMBER_W
		SkillSigns.draw_number(self, end + 2.0, y, b[0], b[1], e.you and not short and SkillSigns.fresh(b[0]))
		end -= 3.0
	skills_drawn[e.peer] = show
	return end


## In place of seconds: they wait, and nothing counts.
func _cross(c: Vector2, k: float) -> void:
	for d in [Vector2(k, k), Vector2(k, -k)]:
		draw_line(c - d, c + d, Color.BLACK, 4.5)
	for d in [Vector2(k, k), Vector2(k, -k)]:
		draw_line(c - d, c + d, Color.WHITE, 2.0)


## A chip's word for work held with R: the verb of the line over the head
## itself (REPAIRING, BUILDING, MENDING, BREAKING), so both always say the
## same. `other` = what it says for work without a word.
static func job_word(kind: String, label: String, other := "") -> String:
	if kind == "repair":
		var verb := label.get_slice(" ", 0)
		return "BREAKING A DOOR" if verb == "BREAKING" and label.ends_with("DOOR") else verb
	return JOB_WORD.get(kind, other)


## One line: name left, place right, health as a thin bar under both.
func _draw_crew_line(r: Rect2, e: Dictionary, hot: bool, pulse: float) -> void:
	var f := ThemeDB.fallback_font
	draw_rect(r, TILE if not e.foe else ALARM_FILL)
	var hurt: bool = e.hp < 0.4 and not e.get("dead", false)
	if e.foe:
		_dashed(r, ALARM_EDGE)
	elif hurt:
		draw_rect(r, Color(BAD, 0.55 + 0.45 * pulse), false, 2.5)
	elif float(e.get("air", 99.0)) <= Outside.LOW:
		draw_rect(r, Color(Outside.AMBER, 0.55 + 0.45 * pulse), false, 2.5)
	else:
		_edge(r)
	if hot:
		draw_rect(r.grow(1.0), PALE, false, 2.0)
	var where: String = (short_room(str(e.where)) if e.where != "" else "ABOARD").replace("COMMAND DECK", "COMMAND")
	var word: String = job_word(e.kind, e.job) if e.seat == "" else ""
	var end := r.end.x - 5.0
	if e.get("stuck", false):
		_cross(Vector2(end - 4.0, r.position.y + 8.5), 3.0)
		end -= 13.0
	var off := gone_word(e) if not e.has("mate") else str(e.does)
	var low: String = off if off != "" else (word if word != "" else (e.way if e.get("way", "") != "" else where))
	var ww := f.get_string_size(low, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	var name := "YOU" if e.you else str(e.name)
	if _name_w(name, 11) <= end - SkillSigns.NUMBER_W - 3.0 - ww - 11.0 - r.position.x:
		end = _draw_skills(e, end, r.position.y + 8.5, true)
	else:
		skills_drawn.erase(e.peer)
	_txt(Vector2(end - ww, r.position.y + 12.5), low, 10, Color.WHITE if off != "" or e.foe else WARN if word != "" else Color(0.75, 0.86, 1.0))
	names_drawn[e.peer] = _fit(name, 11, end - ww - 6.0 - r.position.x - 5.0)
	_txt(Vector2(r.position.x + 5.0, r.position.y + 12.5), names_drawn[e.peer], 11, PALE if e.you else Color.WHITE)
	if not e.get("dead", false):
		draw_rect(Rect2(r.position.x + 2.0, r.end.y - 3.0, (r.size.x - 4.0) * e.hp, 2.0), _ramp(e.hp))


## The chip of a teammate who died and comes back on this ship: IN LINE and
## the seconds, or IN LINE and a cross while its station takes nobody: the
## MEDBAY row says IN LINE then too (vision). {} = not coming here.
static func waiting_chip(a: Node, s: Node, p: int, me: Dictionary) -> Dictionary:
	var c: Dictionary = a.crew[p]
	var r: Dictionary = c.get("rs", {})
	if c.team != s.team or c.team != me.get("team", -1) or int(r.get("to", 0)) != s.ship_id:
		return {}
	var word := "IN LINE"
	var stuck := true
	if str(r.get("st", "")) in ["queue", "cool", "ready"]:
		word = "%s  %d s" % ["IN LINE" if r.st == "queue" else "BACK IN", maxi(1, ceili(float(r.get("eta", 0.0))))]
		stuck = false
	var part: int = Respawn.station(s).part
	return {"peer": p, "name": str(Net.players.get(p, "Crew")), "you": false, "hp": 0.0, "where": word, "tile": s.cells[part] if part >= 0 else null,
		"job": "", "kind": "", "bot": false, "foe": false, "seat": "", "carry": 0, "dead": true, "stuck": stuck}


func _dashed(r: Rect2, col: Color) -> void:
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for e in 4:
		var a: Vector2 = pts[e]
		var b: Vector2 = pts[e + 1]
		var n := maxi(2, int(a.distance_to(b) / 5.0))
		for k in n:
			if k % 2 == 0:
				draw_line(a.lerp(b, float(k) / n), a.lerp(b, float(k + 1) / n), col, 1.5)


# --- The plate you get when you point at a chip ----------------------------------

func _deck_word(t) -> String:
	if t == null or not (t is Vector3i):
		return ""
	var r := Interior.deck_range(_ship)
	if r.y <= r.x:
		return ""
	return DesignLib.deck_name(t.y)


## What is empty, by name (vision r12: "EMPTY must say what is empty"):
## NO MISSILES, NO SHELLS, NO BATTERY; with "1 of 6" in front when only some of the
## row's stores of that kind are out. The plate says the same words.
func _empty_word(g: Dictionary) -> String:
	for what: String in ["missiles", "warheads", "bombs", "shells", "battery"]:
		var c := _supply_count(g, what)
		if c[2] > 0:
			var w: String = "NO " + str(what).to_upper()
			return w if c[2] == c[3] else "%d of %d %s" % [c[2], c[3], w]
	return "EMPTY"


## True when no storage room aboard holds a round of this kind ("missiles",
## "shells"): then "carry it from a storage room" would be a false hint.
func _no_spares(what: String) -> bool:
	if what == "battery" or Storage.current == null or _ship == null:
		return false
	if what == "warheads" and Supply.warhead_at_dock:
		return true   # never a hand load: the dock loads it
	return Storage.current.count(_ship, "shell" if what == "shells" else "rocket") < 1.0


## Whether a dock (or the skirmish start) would give this ship such rounds.
func _could_carry(what: String) -> bool:
	if what == "warheads" and Supply.warhead_at_dock:
		return true
	var kind := "shell" if what == "shells" else "rocket"
	var want: Dictionary = Economy.current.spares_for(_ship) if Economy.current != null else Storage.current.stock_targets(_ship)
	return float(want.get(kind, 0.0)) >= 1.0


## What to do about it: a base's dock loads more; without one there is none.
func _spares_hint() -> String:
	return "dock at your base for more" if Economy.current != null else "what is in the guns is all you have"


## [shots left, shots the stores hold, stores empty, stores] of one kind.
func _supply_count(g: Dictionary, what: String) -> Array:
	var out := [0, 0, 0, 0]
	for p in g.supply:
		if str(p[2]) != what or p[0] < 0 or p[1] <= 0:
			continue
		out[0] += p[0]
		out[1] += p[1]
		out[3] += 1
		if p[0] == 0:
			out[2] += 1
	return out


## What a fallen control room takes with it, and what the enemy finds behind it
## (vision, 28 Dec: a note, no plate). Doors: only with no other such room standing.
static func fallen_room(s: Node) -> Array[String]:
	var out: Array[String] = []
	var rooms := range(s.types.size()).filter(func(i: int) -> bool: return "doors" in Defs.MODULES[s.types[i]].get("controls", []))
	if rooms.is_empty() or not rooms.any(func(i: int) -> bool: return s.hp[i] <= 0.0):
		return out
	if rooms.all(func(i: int) -> bool: return s.hp[i] <= 0.0):
		out.append("Doors can no longer be locked from afar")
	for i: int in rooms:
		if s.hp[i] <= 0.0 and brain_behind(s, i):
			out.append("The %s is next behind it" % Clarity.brain_word(s).to_lower())
			break
	return out


## Going aft from part i, is the first part that still stands the cockpit?
static func brain_behind(s: Node, i: int) -> bool:
	var at := {}
	var stern := -999
	for k in s.types.size():
		for c: Vector3i in s.cells_of(k):
			stern = maxi(stern, c.z)
			if s.hp[k] > 0.0:
				at[c] = k
	for c: Vector3i in s.cells_of(i):
		for z in range(c.z + 1, stern + 1):
			var k: int = at.get(Vector3i(c.x, c.y, z), -1)
			if k >= 0:
				if Defs.family(s.types[k]) in Defs.BRAINS or s.types[k] in Defs.BRAINS:
					return true
				break
	return false


## An enemy's system, for a boarder: its state and no more. Nothing to mend here (the
## plate said "BROKEN: go there, hold R"), and nothing of who is at it (vision, 29 Dec).
func _theirs(g: Dictionary, n: int) -> Array:
	var out := []
	var of := func(k: int, word: String) -> String: return "%d of %d %s" % [k, n, word] if n > 1 else word
	if g.fires > 0:
		out.append(["FIRE", BAD.lightened(0.3)])
	if g.breaches > 0:
		out.append(["HULL BREACH", WARN])
	if g.gone > 0:
		out.append([of.call(g.gone, "LOST"), Color(1, 1, 1, 0.85)])
	if g.broken > 0:
		out.append([of.call(g.broken, "BROKEN"), Color(1, 1, 1, 0.85)])
	if g.off > 0 and g.off_s > 0:
		out.append(["%s for %d s" % [of.call(g.zap, "OFF"), g.off_s], Color(1, 1, 1, 0.85)])
	if out.is_empty() and not g.pips.is_empty():
		var worst: float = g.pips.min()
		out.append(["Working" if worst >= 0.6 else "Damaged, still working (%d %%)" % roundi(worst * 100), Color(1, 1, 1, 0.85)])
	return out


func _sys_lines(g: Dictionary) -> Array:
	var out := []   # [text, colour]
	var n: int = g.parts.size()
	var names := []
	for k in g.types:
		names.append("%d x %s" % [g.types[k], k] if g.types[k] > 1 else str(k))
	if not names.is_empty() and not (names.size() == 1 and str(names[0]).to_upper() == str(g.name)):
		out.append([", ".join(names), Color(1, 1, 1, 0.8)])
	if n > 0:
		var dk := _deck_word(_ship.cells[g.parts[0]])
		var same := true
		for i in g.parts:
			if _ship.cells[i].y != _ship.cells[g.parts[0]].y:
				same = false
		if dk != "":
			out.append([dk if same else "on several decks", Color(1, 1, 1, 0.8)])
	if _ship.team != int(controller.my().get("team", -1)) and _ship.team != Finds.TEAM and _ship.wreck < 0.0:
		out.append_array(_theirs(g, n))
		return out
	if g.has("seat"):
		if g.you:
			out.append(["You are at this station", PALE])
		elif n > 0 and g.gone == n:
			# Nothing left to stand at (QA r12: a lost room said "a bot is
			# at this station").
			if g.by != "":
				out.append(["Its %s has no station until it is rebuilt" % CrewDrones.word(_ship).to_lower() if g.by == "bot" else "%s has no station here now" % g.by, Color(1, 1, 1, 0.8)])
		elif g.has("away"):
			out.append(["Its %s left it: %s" % [CrewDrones.word(_ship).to_lower(), {"fire": "puts out a fire", "seal": "seals a hull breach", "guard": "fights a boarder"}.get(g.away, "on its way to air, a hole or back here")], WARN])
		elif g.by == "bot":
			out.append(["A crewmate is at this station" if CrewDrones.on(_ship) else "Its %s is at this station" % CrewDrones.word(_ship).to_lower(), Color(1, 1, 1, 0.8)])
			if CrewDrones.on(_ship):
				out.append([_sentence(CrewDrones.line(arena, _ship)), PALE])
		elif g.has("auto"):
			for l: Array in HelmLines.lines(arena, _ship, false):
				out.append([l[0], WARN if l[1] else PALE])
		elif g.has("linked"):
			var which: String = "it" if g.linked == n else "%d of %d" % [g.linked, n]
			out.append([("You fire %s from the control room" % which) if g.has("yours") else "%s fires %s from the control room" % [g.by, which], Color(1, 1, 1, 0.8)])
		elif g.has("fold"):
			out.append([Keybinds.fmt("NO ONE at %d gun stations: walk to one, {man} to man it") % g.fold.size(), WARN])
		elif g.key == "control" and g.by == "" and not g.get("gunroom", true):
			out.append(["It works doors and cameras, no guns", Color(1, 1, 1, 0.8)])
		elif g.by != "":
			if g.has("idle"):
				out.append([Keybinds.fmt("%s %s: walk to it, {man} takes it") % [g.by, g.idle], WARN])
			else:
				out.append(["%s is at this station" % g.by, Color(1, 1, 1, 0.8)])
		elif g.broken > 0 and g.broken + g.gone >= n:
			pass   # one order: BROKEN, below, says where to go and what to hold
		else:
			out.append([Keybinds.fmt("NO ONE here: walk to it, {man} to man it"), WARN])
			if g.key == "control" and not g.get("could", []).is_empty():
				out.append(["One person here fires GUN%s %s" % ["S" if g.could.size() > 1 else "", numbers(g.could)], Color(1, 1, 1, 0.8)])
			var hire := CrewDrones.empty_line(_ship, str(g.get("seat", "")))
			if hire != "":
				out.append([hire, Color(1, 1, 1, 0.8)])
	if g.has("line"):
		if g.clone:
			out.append(["CLONE COCKPIT: crew respawn here, it always drains this battery", Color(0.75, 0.86, 1.0)])
			if g.low == 2:
				out.append(["No respawn aboard until it has a battery", BAD.lightened(0.3)])
		else:
			out.append(["Crew respawn here", Color(1, 1, 1, 0.8)])
		if int(g.line.n) > 0:
			out.append(["%d waiting to respawn%s" % [g.line.n, (", the next in %d s" % g.line.secs) if g.line.secs >= 0 else ""], PALE])
	var fix := Keybinds.fmt("{fix}").to_upper()
	if g.gone > 0:
		# Vision's one rebuild line (18 Dec): the same words as the prompt at
		# the hole, with its calm countdown while the fight still counts.
		var fixk := Keybinds.fmt("{fix}").to_upper()
		var calm: float = float(_ship.get("battle_left")) if _ship.get("battle_left") != null else 0.0
		var how: String = ("rebuild after the fight (calm in %d s)" % ceili(calm)) if calm > 0.0 else ("hold %s to rebuild after the fight (costs parts), or dock at your base" % fixk)
		# Economy's read-only check: the hold (or the base, when docked) can
		# pay the recipe of every lost part of this row.
		if Economy.current != null and Economy.current.has_method("can_rebuild"):
			for i in g.parts:
				if _ship.part_gone(i) and not Economy.current.can_rebuild(_ship, i, int(controller.my().get("team", -1))):
					how = "not enough parts to rebuild"
					break
		out.append([("%d of %d LOST: %s" % [g.gone, n, how]) if n > 1 else "LOST: " + how, BAD.lightened(0.3)])
	if g.has("door"):
		out.append(["Boarders broke this door" if g.door.broken else "BOARDERS ARE BREAKING THIS DOOR: %d s" % g.door.secs, BAD.lightened(0.3)])
	if g.has("wall"):
		out.append(["CRYSTAL WALL: nobody gets in for %d s, those inside can leave" % g.wall, PALE])
	if g.has("shot"):
		out.append(["SHOTS FIRED HERE", PALE])
	if g.fires > 0:
		out.append(["FIRE: go there, hold %s" % fix, BAD.lightened(0.3)])
	if g.breaches > 0:
		out.append(["HULL BREACH: go there, hold %s" % fix, WARN])
	if g.broken > 0:
		out.append(["%d of %d BROKEN: go there, hold %s" % [g.broken, n, fix] if n > 1 else "BROKEN: go there, hold %s" % fix, WARN])
	if g.get("key", "") == "control":
		for l in fallen_room(_ship):
			out.append([l, WARN if l.begins_with("The") else Color(1, 1, 1, 0.8)])
	if int(g.get("probes", 0)) > 0:
		out.append(["ENEMY PROBE on it: go there, hold %s to tear it off" % fix, WARN])
	if g.get("hot", false):
		out.append(["OVERHEATED: go to the beam array, hold %s for %d s" % [fix, ceili(_ship.array_heat / Defs.ARRAY_VENT_RATE)], WARN])
	if int(g.get("sun", 0)) > 0:
		var spct: int = roundi(Clarity.sun_heat_arc_frac(_ship) * 100.0)
		if g.sun == 4:
			var srb := _sun_reboot()
			out.append(["SUN HEAT: arc down, hull burning" + ((", back in %d s" % srb) if srb > 0 else ""), Color("ff8a3d")])
		else:
			out.append(["SUN HEAT: arc at %d %%, %s" % [spct, ["", "holding", "failing", "last charge"][g.sun]],
				Color("f0c080") if g.sun == 1 else Color("ff8a3d")])
	if g.off > g.zap and HelmLines.no_command(_ship):
		out.append_array(no_command_lines(_ship))
		if g.has("seat") and HelmLines.fires_by_hand(_ship, g.seat) != "":
			out.append(["Sit at it: " + ("it fires" if n == 1 else "all its guns fire") + " while you are there", PALE])
	elif g.off > 0:
		var cure: String = {"NO PILOT": "nobody in the %s" % Clarity.brain_word(_ship)}.get("NO PILOT" if not _ship.helm_manned else g.why, "not enough crew aboard (Command Points)")
		var brain: int = _ship.lost_brain() if _ship.helm_manned else -1
		if brain >= 0:
			cure = "the %s is %s" % [ShipInterior.module_label(_ship.types[brain]), "LOST" if _ship.part_gone(brain) else "BROKEN"]
		if g.parts.any(func(i): return SeatFirst.taken(_ship, i) == g.why):
			cure = "somebody sits at a gun, that one comes first"
		var rest: int = g.off - (g.zap if g.off_s > 0 else 0)
		if g.off_s > 0 and g.why == "HACKED":
			out.append(["%sHACKED for %d s, again and again until the probe is off" % ["%d of %d " % [g.zap, n] if n > 1 else "", g.off_s], WARN])
		elif g.off_s > 0:
			out.append([off_plate(g.zap, n, g.off_s, g.off_by), WARN])
		if g.has("bay") and rest > 0:
			for i in g.parts:
				if not _ship.ghost[i] and _ship.hp[i] > 0.0 and not _ship.is_online(i) and not ShipSystems.disabled(_ship, i):
					cure = BayDrones._off(_ship, i)
					break
		if rest > 0:
			out.append([("%d switched off: %s" % [rest, cure]) if n > 1 else "Switched off: %s" % cure, Color(0.8, 0.82, 0.88)])
	if g.key == "ward":
		var ww := ward_words(ShipSystems.ward_state(_ship))
		if ww != "":
			out.append([ww, OK if ww.contains("READY") else WARN])
	if g.has("bay") and g.gone < n:
		out.append_array(_bay_lines(g))
	if g.key == "helm" and _ship.cp_needed() > 0 and _ship.team == controller.my().get("team", -1):
		out.append(["Short of crew: %s (the pilot's P changes it)" % StaysOn.name_of(_ship), PALE])
	if g.state <= 1 and g.off == 0:
		if g.has("bay") and (g.word != "" or g.pips.all(func(p): return p >= 0.6)):
			return out
		var worst := 1.0
		for f in g.pips:
			worst = minf(worst, maxf(f, 0.0))
		if g.key == "ward" and worst >= 0.6:
			return out   # READY / BACK IN says it
		out.append(["Working" if worst >= 0.6 else "Damaged, still working (%d %%)" % roundi(worst * 100), OK if worst >= 0.6 else WARN])
	var free := free_words(_ship, g.supply.filter(func(p): return p.size() > 3 and p[3] >= 0.005).map(func(p): return [p[4], p[3]]))
	if free != "":
		out.append([free, PALE])
	# One line per kind of store, in the row's own words: what the chip says
	# (NO MISSILES, LOW) is what the plate says.
	var src := SupplyBars.source_name(_ship)
	for what: String in ["battery", "missiles", "warheads", "bombs", "shells"]:
		var c := _supply_count(g, what)
		if c[3] == 0:
			continue
		var fetch: String = ("fetch a battery at the %s" % src) if what == "battery" else ("carry %s from a storage room" % what)
		var spare: bool = not _no_spares(what)
		if not spare:
			fetch = "none aboard" + (", dock at your base" if Economy.current != null else "")
		var noun: String = "Batteries" if what == "battery" else what.capitalize()
		if c[2] == c[3]:
			out.append(["NO %s: %s" % [what.to_upper(), fetch], BAD.lightened(0.3)])
		elif c[2] > 0:
			out.append(["NO %s in %d of %d (%d shots left): %s" % [what.to_upper(), c[2], c[3], c[0], fetch], BAD.lightened(0.3)])
		else:
			var low: bool = g.low > 0 and c[0] * 3 <= c[1]
			out.append(["%s: %d of %d shots%s" % [noun, c[0], c[1], (", low: " + fetch) if low and spare else ""], WARN if low else Color(1, 1, 1, 0.8)])
			if not spare:
				if _could_carry(what):
					out.append(["NO SPARE %s: %s" % [what.to_upper(), _spares_hint()], WARN])
				else:
					out.append(["No spare %s: %s" % [what, "hold kept for ore" if "mining" in _ship.types else "no storage room for them"], Color(1, 1, 1, 0.8)])
	return out


## Why a room of an Outpost without its command deck is off, and what still runs.
static func no_command_lines(s: Node) -> Array:
	var broken := HelmLines.command_state(s) == "BROKEN"
	var out := [["Off: the COMMAND DECK is %s." % HelmLines.command_state(s) + (Keybinds.fmt(" Go there, hold {fix}.") if broken else ""), WARN if broken else PALE]]
	var stay := HelmLines.staying(s)
	if stay != "":
		out.append(["GUN CONTROL still runs %s" % stay.trim_suffix(" stays").trim_suffix(" stay"), PALE])
	return out


## A drone bay: how to start one, call it back, get new bodies.
func _bay_lines(g: Dictionary) -> Array:
	var out := []
	var b: Dictionary = g.bay
	var use := Keybinds.fmt("{use}").to_upper()
	if g.word == "NO POWER":
		out.append(["The ship has NO POWER: a drone stops where it stands", WARN])
	if b.out > 0:
		out.append(["%s out. Hold %s at the bay to call it back" % ["One is" if b.out == 1 else "%d are" % b.out, use], Color(1, 1, 1, 0.85)])
	if b.left > 0:
		out.append(["%d of %d on the racks" % [b.left, b.n * BayDrones.BODIES], Color(1, 1, 1, 0.85)])
		if b.out < b.n and g.word == "":
			out.append(["To start one: bring a battery, hold %s for %d s" % [use, roundi(BayDrones.START)], PALE])
	if b.left < b.n * BayDrones.BODIES:
		out.append(["New bodies: at a dock", Color(1, 1, 1, 0.85)])
	return out


func _drone_lines(d: Dictionary) -> Array:
	var flies := OutDrones.is_out(d.kind)
	var out := [["Outside your ship" if flies else "In the %s" % d.where if d.where != "" else "Aboard", Color(1, 1, 1, 0.85)]]
	if d.kind == "crew":
		out.append(["Carries a battery or rounds" if d.job == "carry" else "No gun free: it carries batteries and rounds", PALE])
	elif d.off:
		out.append(["Stands still: %s" % BayDrones._off(_ship, d.bay) if _ship.hp[d.bay] > 0.0 else "Stands still: its bay is BROKEN", WARN])
	elif d.home and not DRONE_JOB.has(d.job):
		out.append(["On its way back to its bay", Color(1, 1, 1, 0.85)])
	elif d.kind == "fight":
		out.append([_sentence(OutDrones.line(arena, _ship)), PALE])
	elif d.kind == "guard":
		out.append([{"guard": "Flies to the side a missile or pod comes from", "shoot": "Shoots at a missile, pod or drone"}.get(d.job, "Circles your ship, shoots down missiles and pods"), PALE if d.job != "" else Color(1, 1, 1, 0.85)])
	elif DRONE_JOB.has(d.job):
		out.append([{"fire": "Puts out a fire", "breach": "Seals a hull breach", "mend": "Repairs a part", "aim": "Takes aim at a boarder", "shoot": "Shoots at a boarder"}[d.job], PALE])
	else:
		out.append(["Mends on its own: fire, then breaches, then parts" if d.kind == "mend" else "Rolls to boarders on its own and shoots them", Color(1, 1, 1, 0.85)])
	out.append(["Health %d %%" % roundi(d.hp * 100.0), OK if d.hp >= 0.6 else (Clarity.WORN if d.hp >= 0.4 else BAD.lightened(0.3))])
	return out


## "FIGHTING DRONE: flies to X" -> "Flies to X".
func _sentence(line: String) -> String:
	var t := line.get_slice(": ", 1)
	return t.left(1).to_upper() + t.substr(1)


func _crew_lines(e: Dictionary) -> Array:
	var out := []
	if e.has("mate"):
		if e.get("dead", false):
			return [["Dead: a working medbay brings them back after the fight", Color(1, 1, 1, 0.85)]]
		if e.where != "":
			out.append(["In the %s%s" % [e.where, "  " + _deck_word(e.tile)], Color(1, 1, 1, 0.85)])
		if e.seat == "" and e.told != CrewDrones.CARRY and CrewDrones.line(arena, _ship) != "" and e.does == _seat_room(e.told):
			out.append([_sentence(CrewDrones.line(arena, _ship)), PALE])
		out.append(["Health %d %%" % roundi(e.hp * 100), OK if e.hp >= 0.6 else WARN])
		out.append([CrewDrones.CARD, Color(1, 1, 1, 0.85)])
		out.append(["CLICK gives them another job", WARN])
		return out
	var where: String = e.where if e.where != "" else "somewhere aboard"
	if e.foe and e.tile == null:
		return [["In the %s, but nobody sees them" % where if e.where != "" else "Somewhere aboard", Color(1, 1, 1, 0.85)], ["ENEMY aboard: shoot them or lock the doors", BAD.lightened(0.3)]]
	var dk := _deck_word(e.tile)
	if e.get("dead", false):
		out.append(["Dead, in line: this ship's station takes nobody now" if e.get("stuck", false) else "Dead, respawns here: %s" % where.to_lower(), Color(1, 1, 1, 0.85)])
		return out
	if e.has("air"):
		out.append(["Outside in a suit, %d s of air left" % ceili(e.air), Color(1, 1, 1, 0.85) if e.air > Outside.LOW else Outside.AMBER])
	elif e.seat != "":
		out.append(["%s, %s" % [str(DesignLib.SEAT_NAMES.get(e.seat, e.seat.to_upper())), e.job], Color(1, 1, 1, 0.85)])
	else:
		out.append(["In the %s%s" % [where, ("  " + dk) if dk != "" else ""], Color(1, 1, 1, 0.85)])
		if e.job != "":
			out.append([e.job, WARN])
	if e.has("away"):
		out.append(["Back at its station when it is done", Color(1, 1, 1, 0.7)])
	elif e.bot:
		out.append(["It keeps this seat until a player takes it", Color(1, 1, 1, 0.7)])
	elif e.foe:
		out.append(["ENEMY aboard: shoot them or lock the doors", BAD.lightened(0.3)])
	else:
		var hc := OK if e.hp >= 0.6 else (Clarity.WORN if e.hp >= 0.3 else BAD.lightened(0.3))
		out.append(["Health %d %%%s" % [roundi(e.hp * 100), "" if e.hp >= 0.6 else ": the MEDBAY heals"], hc])
		var c: Dictionary = arena.crew.get(e.peer, {})
		if c.has("skill"):
			for w: String in Skill.WHAT:
				var t := Skill.words(c, w)
				if not e.you:
					t = t.replace("you mend", "mends").replace("you hit", "hits").replace("you carry", "carries").replace("your station", "their station")
				elif Skill.level(c, w) < Skill.TOP:
					t += "   (%d %% of the way to %d)" % [floori(Skill.way(c, w) * 100.0), Skill.level(c, w) + 1]
				out.append([t, Color(1, 1, 1, 0.85)])
	return out


const OWN_GAP := 12.0     # px a note keeps from your own ship
var _tip_of := ""         # the row whose note this is
var _tip_wrap := 0.0      # px its lines break at, 0 = as long as they are
var tip_said := []        # guard: the note's lines


func _seated() -> bool:
	var me: Dictionary = controller.my()
	return me.get("seat", "") != "" and me.get("walk", 0) == 0 and Clarity.own_ship_rect.size.x > 0.0


const GO_ON := "    "     # a broken line goes on further in: not a new fact

## `text` in lines no wider than `wide`, broken between words.
static func broken_lines(text: String, f: Font, fs: int, wide: float) -> Array[String]:
	var out: Array[String] = []
	var line := ""
	for word in text.split(" ", false):
		var more := word if line == "" else line + " " + word
		if line != "" and f.get_string_size(more, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > wide:
			out.append(line)
			line = GO_ON + word
		else:
			line = more
	out.append(line)
	return out


func _draw_tip() -> void:
	_tip_rect = Rect2()
	if _ship == null or not visible:
		return
	_draw_menu()
	if _menu >= 0 or _hover_kind == "":
		return
	var f := ThemeDB.fallback_font
	var title := ""
	var lines: Array = []
	var chip := Rect2()
	for r in _rects:
		if r[1] == _hover_kind and r[2] == _hover_i:
			chip = r[0]
	if _hover_kind == "line":
		chip = _line_rect()
		title = "HOLD FULL"
		lines = [[CrewLine.HOLD_FULL_NEXT, Color.WHITE]]
	elif _hover_kind == "sys":
		var g: Dictionary = _sys[_hover_i]
		title = g.name
		lines = _sys_lines(g)
	elif _hover_kind == "bots":
		title = CrewDrones.several(CrewDrones.word(_ship))
		for e in _bots:
			lines.append(["%s, %s" % [e.where, e.job], Color(1, 1, 1, 0.85)])
		lines.append(["They keep a seat until a player takes it", Color(1, 1, 1, 0.7)])
	elif _hover_kind == "drone":
		title = BayDrones.NAMES[_drones[_hover_i].kind]
		lines = _drone_lines(_drones[_hover_i])
	elif _hover_kind == "drones":
		title = "DRONES"
		for d in _drones:
			lines.append(["%s: %s" % [BayDrones.NAMES[d.kind], drone_words(d, 999.0)], Color(1, 1, 1, 0.85)])
	else:
		var e: Dictionary = _crew[_hover_i] if _hover_kind == "crew" else _bots[_hover_i]
		title = "%s (you)" % e.name if e.you else str(e.name)
		lines = _crew_lines(e)
	var race := ""
	if _hover_kind == "crew" and not _crew[_hover_i].has("robot") and not (_crew[_hover_i].foe and _crew[_hover_i].tile == null) and arena.crew.has(_crew[_hover_i].peer):
		race = RaceSigns.of(arena.crew[_crew[_hover_i].peer])
		title += "  ·  " + race.to_upper()
		lines.append([RacePanel.LINE[race], Color(1, 1, 1, 0.7)])
	var ts := int(15 * _scale)
	var sign := ts + 9.0 if race != "" else 0.0   # the race's sign, large, before the title
	var ls := int(maxf(12 * _scale, 11.0))
	var w := f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x + (sign + 6.0 if race != "" else 0.0)
	for l in lines:
		w = maxf(w, f.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x)
	# A clear gap to your own ship: where the note would reach it, its lines break.
	var here := "%s%d" % [_hover_kind, _hover_i]
	if here != _tip_of:
		_tip_of = here
		_tip_wrap = 0.0
	var own := Clarity.own_ship_rect if _seated() else Rect2()
	var room := own.position.x - OWN_GAP - 3.0 - (position.x + size.x + 8.0) - 20.0
	if own.size.x <= 0.0 or room < 150.0 * _scale or room > w + 30.0 or _tip_wrap == 0.0 and room >= w:
		_tip_wrap = 0.0
	elif _tip_wrap == 0.0 or _tip_wrap > room or _tip_wrap < room - 40.0:   # (it does not break anew with every sway of the ship)
		_tip_wrap = room - 8.0
	if _tip_wrap > 0.0:
		var cut := []
		for l in lines:
			for part in broken_lines(str(l[0]), f, ls, _tip_wrap):
				cut.append([part, l[1]])
		lines = cut
		w = f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x + (sign + 6.0 if race != "" else 0.0)
		for l in lines:
			w = maxf(w, f.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x)
	tip_said = lines.map(func(l: Array) -> String: return l[0])
	var lh := ls + 5.0
	var low := 9.0 if race != "" else 0.0
	var sz := Vector2(w + 20.0, ts + low + 12.0 + lines.size() * lh + 6.0)
	# Beside the bar, level with the chip, kept on screen. Never under or
	# over another panel (vision r12): where the weapon bar or anything else
	# stands there, the plate steps up to the first free spot. It is drawn by
	# a child above every panel of the layer, on a solid ground, so even
	# with no free spot it is whole and readable.
	var vs := get_viewport().get_visible_rect().size
	var p := Vector2(size.x + 8.0, chip.position.y * _scale + (chip.size.y * _scale - sz.y) * 0.5)
	p.y = clampf(p.y, 8.0 - position.y, size.y - sz.y)
	p.x = minf(p.x, vs.x - position.x - sz.x - 8.0)
	var y0 := p.y
	# The plate's spot, in vision's order (r12): never cut and never under a
	# panel; never over the target's bracket or its TARGET line; then, if
	# possible, not over your own ship. When both cannot be had it covers
	# your own ship, not the target.
	var hard: Array[Rect2] = []
	var soft: Array[Rect2] = []
	if own.size.x > 0.0:
		soft.append(own.grow(OWN_GAP))
	if Clarity.bracket_now().size.x > 0.0:
		hard.append(Clarity.bracket_now().grow(4.0))
	if Engine.get_process_frames() - Clarity.target_frame <= 2 and Clarity.target_label_rect.size.x > 0.0:
		hard.append(Clarity.target_label_rect)
	var found := false
	for pass_i in 3:
		var keep: Array[Rect2] = []
		if pass_i <= 1:
			keep.append_array(hard)
		if pass_i == 0:
			keep.append_array(soft)
		if pass_i > 0 and keep.size() == (hard.size() + soft.size() if pass_i == 1 else -1):
			continue   # nothing dropped since the last pass
		p.y = y0
		while p.y >= 8.0 - position.y:
			var rr := Rect2(p + position, sz).grow(3.0)
			var hit := Clarity.under_hud_but(rr, _tip_last)
			if not hit:
				for k in keep:
					if k.intersects(rr):
						hit = true
			if not hit:
				found = true
				break
			p.y -= 8.0
		if found:
			break
	if not found:
		p.y = y0
	var box := Rect2(p, sz)
	_tip_rect = Rect2(box.position + position, box.size)
	_tip_last = _tip_rect
	var c := _tipc
	c.draw_rect(box, Color(0.02, 0.03, 0.06, 1.0))
	c.draw_rect(box, PALE, false, 1.5)
	if race != "":
		RaceSigns.draw(c, Rect2(p + Vector2(8.0, 3.0), Vector2(sign, sign)), race)
	c.draw_string(f, p + Vector2(10.0 + (sign + 6.0 if race != "" else 0.0), ts + 5.0 + low * 0.5), title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, PALE)
	var y := p.y + ts + low + 10.0 + ls
	for l in lines:
		c.draw_string(f, Vector2(p.x + 10.0, y), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, ls, l[1])
		y += lh
	Clarity.add_block(_tip_rect)

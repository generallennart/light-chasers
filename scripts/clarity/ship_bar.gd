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
const SYS_H := 30.0
const CREW_W := 142.0
const CREW_H := 38.0
const MINI := 31.0
const GAP := 4.0
## Rows with a name: stations and what keeps the ship flying and alive.
const MAIN := ["helm", "control", "reactor", "core", "core_s", "thruster", "booster", "shield"]
const PAD := 6.0
const HEAD_H := 15.0
const REFRESH := 0.12
const OK := Color("8ccbff")
const WARN := Color("f0e442")
const BAD := Color("d55e00")
const PALE := Color("fffbe8")
const PLATE := Color(0.02, 0.03, 0.06, 0.84)
const ORDER := ["helm", "bridge", "command", "control", "reactor", "core", "thruster", "booster", "shield",
	"gun1", "gun2", "gun3", "gun4", "guns", "pd", "medbay", "clone", "o2", "jump", "scanner", "deep_scanner", "storage", "pod"]
## Parts that are furniture or structure, not a system worth a chip.
const SKIP := ["hull", "armor", "hatch", "extinguisher", "door", "wedge", "nose"]

var arena: Node
var controller: Node

var _ship: Node
var _sys: Array = []      # [{key, name, icon, parts, pips, state, by, you, fires, breaches, lines}]
var _crew: Array = []     # [{peer, name, you, hp, where, tile, job, kind, bot, foe, seat}]
var _rects: Array = []    # [[Rect2 (unscaled), "sys"|"crew", index]]
var _hover_kind := ""
var _hover_i := -1
var _clock := 0.0
var _scale := 1.0
var _base := Vector2(320, 100)
var _tip_rect := Rect2()
## Dev screenshots: --bar-hover=sys:2 or crew:0 points at a chip without a mouse.
var _fake := ""
var _tab_test := ""
var _tab_t := 0.0
var _tab_done := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bar-hover="):
			_fake = a.trim_prefix("--bar-hover=")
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
	_layout()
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
	if key.begins_with("gun"):
		return str(DesignLib.SEAT_NAMES.get(key, "GUNS")).replace("GUNNER", "GUN")
	var n := Interior.part_name(Defs.family(t))
	return {"THRUSTER": "THRUSTERS", "SHIELD GEN": "SHIELDS", "MISSILES": "MISSILES"}.get(n, n)


func _tile_parts(t: Vector3i) -> Array:
	return Interior.tiles(_ship).get(t, [])


func _collect() -> void:
	var s := _ship
	var groups := {}
	var keys := []
	for i in s.types.size():
		var t: String = s.types[i]
		var f := Defs.family(t)
		if f in SKIP or Interior.is_structure(t):
			continue
		if s.ghost[i] and not (s.has_method("part_gone") and s.part_gone(i)):
			continue   # planned, never built
		var key := _group_key(i)
		if not groups.has(key):
			groups[key] = {"key": key, "name": _group_name(key, t), "icon": RoomArt.icon_name(t), "parts": [], "pips": [],
				"fires": 0, "breaches": 0, "by": "", "you": false, "off": 0, "broken": 0, "gone": 0, "types": {}}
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
		elif not s.is_online(i):
			g.off += 1
	# Fires and breaches: to the system whose room they are in, else CORRIDORS.
	var loose := {"key": "hull", "name": "CORRIDORS", "icon": "hatch", "parts": [], "pips": [], "fires": 0, "breaches": 0,
		"by": "", "you": false, "off": 0, "broken": 0, "gone": 0, "types": {}, "tiles": []}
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
	# Who mans what.
	var me_id: int = multiplayer.get_unique_id()
	var me: Dictionary = controller.my()
	for seat in s.seats():
		var key: String = "helm" if seat == "helm" else seat
		if not groups.has(key):
			continue
		var who := Clarity.seat_player(arena, s.ship_id, seat)
		if who == "" and arena.has_method("_bots_allowed") and arena._bots_allowed(s.team, s):
			who = "bot"
		groups[key].by = who
		groups[key].you = me.get("ship", 0) == s.ship_id and me.get("seat", "") == seat
		groups[key]["seat"] = seat
	keys.sort_custom(func(a, b):
		var ia := ORDER.find(a)
		var ib := ORDER.find(b)
		return (ia if ia >= 0 else 99) < (ib if ib >= 0 else 99) if ia != ib else a < b)
	_sys = []
	for k in keys:
		_sys.append(groups[k])
	if loose.fires + loose.breaches > 0:
		_sys.append(loose)
	# Air as a chip of its own when the ship has no O2 room to carry it.
	for g in _sys:
		g["state"] = _state(g)
	# Crew aboard: your team's bodies, bots in seats, boarders you can see.
	_crew = []
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.get("dead", 0.0) > 0.0:
			continue
		var seated: bool = c.get("ship", 0) == s.ship_id and c.get("seat", "") != ""
		var afoot: bool = c.get("walk", 0) == s.ship_id
		if not seated and not afoot:
			continue
		var foe: bool = c.team != me.get("team", -1)
		var e := {"peer": p, "name": str(Net.players.get(p, "Crew")), "you": p == me_id, "hp": clampf(float(c.get("hp", Defs.CREW_HP)) / Defs.CREW_HP, 0.0, 1.0),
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
			if not job.is_empty():
				e.job = str(job.get("label", ""))
				e.kind = str(job.get("kind", ""))
			elif e.carry > 0:
				e.job = "carrying %d" % e.carry
		if foe:
			e.name = "BOARDER"
		_crew.append(e)
	# (Bots keep no chip of their own: the station's row says BOT.)
	_crew.sort_custom(func(a, b):
		if a.you != b.you:
			return a.you
		if a.foe != b.foe:
			return b.foe
		if a.bot != b.bot:
			return b.bot
		return str(a.name) < str(b.name))


func _seat_room(seat: String) -> String:
	if seat == "helm":
		return Clarity.brain_word(_ship)
	return str(DesignLib.SEAT_NAMES.get(seat, seat.to_upper())).replace("GUNNER", "GUN")


func _seat_job(seat: String) -> String:
	if seat == "helm":
		return "flying"
	if seat.begins_with("gun"):
		return "on the guns"
	if seat == "control":
		return "at the controls"
	return ""


## 5 gone, 4 fire, 3 breach, 2 broken, 1 hurt or switched off, 0 fine.
func _state(g: Dictionary) -> int:
	var n: int = g.parts.size()
	if n > 0 and g.gone == n:
		return 5
	if g.fires > 0:
		return 4
	if g.breaches > 0:
		return 3
	if g.broken > 0 or g.gone > 0:
		return 2
	if g.off > 0:
		return 1
	for f in g.pips:
		if f >= 0.0 and f < 0.6:
			return 1
	return 0


func _is_main(g: Dictionary) -> bool:
	return g.has("seat") or g.key in MAIN or str(g.key).begins_with("gun") or g.state >= 2 or (g.off > 0 and g.state != 5)


# --- Layout ----------------------------------------------------------------------

func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	_scale = Clarity.panel_scale()
	# Never wider than the free corner: the key rows own the bottom centre.
	var max_w: float = BAR_W
	_rects = []
	var y := PAD
	var w_used := 0.0
	if not _crew.is_empty():
		var x := PAD
		y += HEAD_H
		for i in _crew.size():
			if x + CREW_W > max_w - PAD and x > PAD:
				x = PAD
				y += CREW_H + GAP
			_rects.append([Rect2(x, y, CREW_W, CREW_H), "crew", i])
			x += CREW_W + GAP
			w_used = maxf(w_used, x)
		y += CREW_H + GAP + 2.0
	if not _sys.is_empty():
		var x := PAD
		y += HEAD_H
		# Named rows first; the quiet rest as small icons on one line (FTL's
		# subsystems). Anything in trouble gets a named row until it is fixed.
		var minis := []
		var n_main := 0
		for i in _sys.size():
			var g: Dictionary = _sys[i]
			if not _is_main(g):
				minis.append(i)
				continue
			if x + SYS_W > max_w - PAD and x > PAD:
				x = PAD
				y += SYS_H + GAP
			_rects.append([Rect2(x, y, SYS_W, SYS_H), "sys", i])
			x += SYS_W + GAP
			n_main += 1
		if n_main > 0:
			y += SYS_H + GAP
		x = PAD
		for i in minis:
			if x + MINI > max_w - PAD and x > PAD:
				x = PAD
				y += MINI + GAP
			_rects.append([Rect2(x, y, MINI, MINI), "sys", i])
			x += MINI + GAP
		if not minis.is_empty():
			y += MINI + GAP
	_base = Vector2(BAR_W, y + PAD - GAP)
	size = _base * _scale
	position = Vector2(16.0, vs.y - size.y - 12.0)
	Clarity.bar_h = size.y + 4.0
	Clarity.add_block(get_global_rect())


func _hover() -> void:
	var was := "%s%d" % [_hover_kind, _hover_i]
	_hover_kind = ""
	_hover_i = -1
	if _fake != "":
		var bits := _fake.split(":")
		if bits.size() == 2:
			var n := int(bits[1])
			if (bits[0] == "sys" and n < _sys.size()) or (bits[0] == "crew" and n < _crew.size()):
				_hover_kind = bits[0]
				_hover_i = n
	elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		var m := get_local_mouse_position() / _scale
		for r in _rects:
			if (r[0] as Rect2).grow(GAP * 0.5).has_point(m):
				_hover_kind = r[1]
				_hover_i = r[2]
				break
	# What the ship card and the 3D rooms should point out this frame.
	if _hover_kind == "":
		return
	var tiles: Array = []
	var parts: Array = []
	if _hover_kind == "sys":
		var g: Dictionary = _sys[_hover_i]
		parts = g.parts
		for i in g.parts:
			for c in _ship.cells_of(i):
				tiles.append(c)
		for t in g.get("tiles", []):
			tiles.append(t)
	else:
		var e: Dictionary = _crew[_hover_i]
		if e.tile != null:
			tiles.append(e.tile)
	Clarity.point_at(_ship.ship_id, parts, tiles, _hover_kind == "crew")


# --- Drawing ---------------------------------------------------------------------

func _ramp(f: float) -> Color:
	if f <= 0.0:
		return Color(0.15, 0.12, 0.12)
	var col := OK.lerp(WARN, clampf((1.0 - f) * 2.0, 0.0, 1.0))
	if f < 0.5:
		col = WARN.lerp(BAD, clampf((0.5 - f) * 2.0, 0.0, 1.0))
	return col


func _txt(p: Vector2, s: String, sz: int, col: Color, w := -1.0) -> void:
	var f := ThemeDB.fallback_font
	draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, w, sz, 3, Color(0, 0, 0, 0.9))
	draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, w, sz, col)


func _fit(s: String, sz: int, w: float) -> String:
	var f := ThemeDB.fallback_font
	if f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x <= w:
		return s
	while s.length() > 2 and f.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > w:
		s = s.left(s.length() - 1)
	return s.strip_edges() + "…"


func _icon(name: String, r: Rect2, col: Color) -> void:
	var tx: Texture2D = RoomArt.tex("icon_" + name)
	if tx != null:
		draw_texture_rect(tx, r, false, col)


func _draw() -> void:
	if _ship == null:
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * _scale)
	var now := Time.get_ticks_msec() / 1000.0
	var pulse := 0.5 + 0.5 * sin(now * 6.0)
	draw_rect(Rect2(Vector2.ZERO, _base), Color(0.02, 0.03, 0.06, 0.62))
	var me: Dictionary = controller.my()
	var foreign: bool = _ship.team != me.get("team", -1)
	var crew_y := -1.0
	var sys_y := -1.0
	for r in _rects:
		if r[1] == "crew" and crew_y < 0.0:
			crew_y = (r[0] as Rect2).position.y
		if r[1] == "sys" and sys_y < 0.0:
			sys_y = (r[0] as Rect2).position.y
	if crew_y >= 0.0:
		_txt(Vector2(PAD, crew_y - 4.0), "CREW ABOARD", 10, Color(1, 1, 1, 0.6))
	if sys_y >= 0.0:
		_txt(Vector2(PAD, sys_y - 4.0), ("ENEMY SHIP  " if foreign else "") + _ship.design.name.to_upper(), 10, Color(1, 1, 1, 0.6))
		if _ship.oxygen < 99.5:
			# Air for the whole ship, said once, on the systems line.
			var a := "AIR %d%%" % roundi(_ship.oxygen)
			var ac := WARN if _ship.oxygen < 50.0 else Color(1, 1, 1, 0.75)
			var aw := ThemeDB.fallback_font.get_string_size(a, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			_txt(Vector2(_base.x - PAD - aw, sys_y - 4.0), a, 10, ac)
	for r in _rects:
		var hot: bool = r[1] == _hover_kind and r[2] == _hover_i
		if r[1] == "crew":
			_draw_crew(r[0], _crew[r[2]], hot, pulse)
		else:
			_draw_sys(r[0], _sys[r[2]], hot, pulse)
	# How to get the cursor, said small while it is away.
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and _fake == "" and crew_y >= 0.0:
		var hint := "HOLD TAB  point at these"
		var hw := ThemeDB.fallback_font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		if _base.x - PAD - hw > 90.0:
			_txt(Vector2(_base.x - PAD - hw, crew_y - 4.0), hint, 10, Color(1, 1, 1, 0.42))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_tip_rect = Rect2()
	if _hover_kind != "":
		_draw_tip()


func _draw_mini(r: Rect2, g: Dictionary, hot: bool) -> void:
	var worst := 1.0
	for f in g.pips:
		worst = minf(worst, maxf(f, 0.0))
	var col := OK if g.state == 0 else _ramp(worst)
	if g.state == 5:
		col = Color(0.6, 0.6, 0.65)
	draw_rect(r, Color(0.05, 0.07, 0.11, 0.92))
	draw_rect(r, Color(1, 1, 1, 0.22), false, 1.0)
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	_icon(g.icon, Rect2(r.position + Vector2(5.5, 3.0), Vector2(20, 20)), col)
	var br := Rect2(r.position.x + 4.0, r.end.y - 6.0, r.size.x - 8.0, 3.0)
	draw_rect(br, Color(0, 0, 0, 0.9))
	if g.state == 5:
		draw_line(r.position + Vector2(5, 5), r.end - Vector2(5, 5), Color.WHITE, 2.0)
		draw_line(Vector2(r.position.x + 5, r.end.y - 5), Vector2(r.end.x - 5, r.position.y + 5), Color.WHITE, 2.0)
	else:
		draw_rect(Rect2(br.position, Vector2(br.size.x * maxf(worst, 0.08), 3.0)), col)


func _draw_sys(r: Rect2, g: Dictionary, hot: bool, pulse: float) -> void:
	if r.size.x < SYS_W:
		_draw_mini(r, g, hot)
		return
	var st: int = g.state
	var worst := 1.0
	for f in g.pips:
		worst = minf(worst, maxf(f, 0.0))
	var dead: bool = st == 5 or (g.parts.size() > 0 and g.broken + g.gone == g.parts.size())
	var col := OK if st == 0 else _ramp(worst)
	if dead:
		col = Color(0.6, 0.6, 0.65)
	var loud := st >= 2 and st != 5
	draw_rect(r, Color(0.05, 0.07, 0.11, 0.92) if st != 5 else Color(0, 0, 0, 0.92))
	if loud:
		# Trouble: a bright frame that breathes, so the eye lands here first.
		draw_rect(r.grow(1.0), Color(BAD.r, BAD.g, BAD.b, 0.55 + 0.45 * pulse), false, 2.5)
	elif g.you:
		draw_rect(r, PALE, false, 1.5)
	else:
		draw_rect(r, Color(1, 1, 1, 0.22), false, 1.0)
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	var ir := Rect2(r.position + Vector2(4.0, (r.size.y - 22.0) * 0.5), Vector2(22, 22))
	_icon(g.icon, ir, col)
	var all_off: bool = g.off > 0 and g.off == g.parts.size() - g.broken - g.gone
	if all_off:
		# Switched off (no Command Points): hatched, like the ship card.
		for o in [5.0, 11.0, 17.0]:
			draw_line(ir.position + Vector2(o - 5.0, 22.0), ir.position + Vector2(o + 5.0, 0.0), Color(0.8, 0.82, 0.88, 0.85), 1.5)
	if dead:
		draw_line(ir.position + Vector2(2, 2), ir.end - Vector2(2, 2), Color.WHITE, 2.0)
		draw_line(Vector2(ir.position.x + 2, ir.end.y - 2), Vector2(ir.end.x - 2, ir.position.y + 2), Color.WHITE, 2.0)
	# Right end: the trouble badge (flame, crack, wrench), else who mans it.
	var right := r.end.x - 4.0
	var badge := ""
	if st == 4:
		badge = "flame"
	elif st == 3:
		badge = "crack"
	elif st == 2 or st == 5:
		badge = "wrench"
	var f := ThemeDB.fallback_font
	if badge != "":
		var bc := Vector2(right - 10.0, r.position.y + r.size.y * 0.5)
		draw_circle(bc, 10.0 + pulse, Color(0, 0, 0, 0.95))
		draw_arc(bc, 10.0 + pulse, 0, TAU, 18, WARN if st != 4 else BAD.lightened(0.25), 1.5)
		_icon(badge, Rect2(bc - Vector2(8, 8), Vector2(16, 16)), Color.WHITE)
		right -= 24.0
	elif g.by != "" or g.you:
		var tag: String = "YOU" if g.you else ("BOT" if g.by == "bot" else Clarity.initials(g.by))
		var tw := f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 6.0
		var tr := Rect2(right - tw, r.position.y + 4.0, tw, 13.0)
		draw_rect(tr, PALE if g.you else Color(0.05, 0.06, 0.09))
		draw_rect(tr, Color.WHITE, false, 1.0)
		draw_string(f, tr.position + Vector2(3.0, 10.5), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.BLACK if g.you else Color.WHITE)
		right -= tw + 3.0
	elif g.has("seat"):
		# A station with nobody at it: a hollow badge, as on the ship card.
		var ew := f.get_string_size("EMPTY", HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 6.0
		var tr := Rect2(right - ew, r.position.y + 4.0, ew, 13.0)
		draw_rect(tr, Color(0, 0, 0, 0.7))
		draw_rect(tr, Color(1, 1, 1, 0.45), false, 1.0)
		draw_string(f, tr.position + Vector2(3.0, 10.0), "EMPTY", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.7))
		right -= ew + 3.0
	var tx := r.position.x + 30.0
	var word: String = g.name
	if st == 4:
		word = "FIRE: " + word
	elif all_off:
		word = "OFF: " + word
	_txt(Vector2(tx, r.position.y + 13.0), _fit(word, 11, right - tx), 11, Color.WHITE if not dead else Color(1, 1, 1, 0.6))
	# Pips: one per part; a long row becomes one bar. Shape says the state:
	# filled = working, hollow = broken, faint hollow = gone.
	var py := r.end.y - 10.0
	var n: int = g.pips.size()
	var pw: float = minf(r.end.x - 4.0 - (24.0 if badge != "" else 0.0) - tx, 84.0)
	if n > 0 and n <= 8:
		var w := minf((pw - (n - 1) * 2.0) / n, 16.0)
		for k in n:
			var pr := Rect2(tx + k * (w + 2.0), py, w, 6.0)
			var fr: float = g.pips[k]
			draw_rect(pr, Color(0, 0, 0, 0.9))
			if fr > 0.0:
				draw_rect(pr, _ramp(fr))
			else:
				draw_rect(pr, Color(1, 1, 1, 0.8) if fr == 0.0 else Color(1, 1, 1, 0.3), false, 1.0)
	elif n > 8:
		var alive := 0
		for fr in g.pips:
			if fr > 0.0:
				alive += 1
		var br := Rect2(tx, py, pw - 26.0, 6.0)
		draw_rect(br, Color(0, 0, 0, 0.9))
		draw_rect(Rect2(br.position, Vector2(br.size.x * alive / n, 6.0)), _ramp(worst))
		draw_rect(br, Color(1, 1, 1, 0.5), false, 1.0)
		_txt(Vector2(br.end.x + 4.0, py + 7.0), "%d/%d" % [alive, n], 9, Color(1, 1, 1, 0.8))


func _draw_crew(r: Rect2, e: Dictionary, hot: bool, pulse: float) -> void:
	var team_col: Color = Clarity.glow(_ship.team if not e.foe else (1 - _ship.team if _ship.team < 2 else 0))
	var hurt: bool = e.hp < 0.4
	draw_rect(r, Color(0.05, 0.07, 0.11, 0.92))
	if e.foe:
		# Boarder: dashed frame (enemy = dashed everywhere in this HUD).
		_dashed(r, BAD.lightened(0.2))
	elif hurt:
		draw_rect(r.grow(1.0), Color(BAD.r, BAD.g, BAD.b, 0.55 + 0.45 * pulse), false, 2.5)
	else:
		draw_rect(r, Color(1, 1, 1, 0.3) if not e.you else PALE, false, 1.0 if not e.you else 1.5)
	if hot:
		draw_rect(r.grow(2.0), PALE, false, 2.0)
	# Badge: initials on the team colour; YOU pale.
	var br := Rect2(r.position + Vector2(4, 4), Vector2(26, 20))
	draw_rect(br, PALE if e.you else (Color(0.1, 0.1, 0.12) if e.bot else team_col.darkened(0.35)))
	draw_rect(br, Color.WHITE if not e.bot else Color(1, 1, 1, 0.5), false, 1.0)
	var tag: String = "YOU" if e.you else ("BOT" if e.bot else ("!" if e.foe else Clarity.initials(e.name)))
	var f := ThemeDB.fallback_font
	var tw := f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	draw_string(f, br.position + Vector2((26.0 - tw) * 0.5, 14.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.BLACK if e.you else Color.WHITE)
	# Health under the badge: the clarity ramp with a dark edge.
	var hr := Rect2(r.position + Vector2(4, 28), Vector2(26, 5))
	draw_rect(hr.grow(1.0), Color(0, 0, 0, 0.9))
	if not e.bot:
		draw_rect(Rect2(hr.position, Vector2(26.0 * e.hp, 5.0)), _ramp(e.hp))
	else:
		draw_rect(hr, Color(1, 1, 1, 0.25))
	var tx := r.position.x + 35.0
	var tw2 := r.size.x - 39.0
	var top: String = e.name if not e.you else str(Net.players.get(e.peer, "You"))
	_txt(Vector2(tx, r.position.y + 14.0), _fit(top, 12, tw2), 12, Color.WHITE if not e.bot else Color(1, 1, 1, 0.65))
	var where: String = e.where if e.where != "" else "?"
	var low: String = where
	var lc := Color(0.75, 0.86, 1.0)
	if e.job != "" and e.seat == "":
		low = "%s · %s" % [where, e.job.to_lower()]
		lc = WARN if e.kind in ["fire", "breach", "repair", "fix"] else lc
	_txt(Vector2(tx, r.position.y + 30.0), _fit(low, 11, tw2), 11, lc)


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
	return "DECK %d of %d" % [t.y - r.x + 1, r.y - r.x + 1]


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
	if g.has("seat"):
		if g.you:
			out.append(["You are at this station", PALE])
		elif g.by == "bot":
			out.append(["A bot is at this station", Color(1, 1, 1, 0.8)])
		elif g.by != "":
			out.append(["%s is at this station" % g.by, Color(1, 1, 1, 0.8)])
		else:
			out.append([Keybinds.fmt("Nobody is here: walk to it, {man} to man it"), WARN])
	var fix := Keybinds.fmt("{fix}").to_upper()
	if g.gone > 0:
		out.append(["%d of %d DESTROYED: rebuild at a yard" % [g.gone, n] if n > 1 else "DESTROYED: rebuild at a yard", BAD.lightened(0.3)])
	if g.fires > 0:
		out.append(["FIRE: go there, hold %s" % fix, BAD.lightened(0.3)])
	if g.breaches > 0:
		out.append(["HULL BREACH: go there, hold %s" % fix, WARN])
	if g.broken > 0:
		out.append(["%d of %d BROKEN: go there, hold %s" % [g.broken, n, fix] if n > 1 else "BROKEN: go there, hold %s" % fix, WARN])
	if g.off > 0:
		out.append(["%d switched off: not enough Command Points" % g.off if n > 1 else "Switched off: not enough Command Points", Color(0.8, 0.82, 0.88)])
	if g.state <= 1 and g.off == 0:
		var worst := 1.0
		for f in g.pips:
			worst = minf(worst, maxf(f, 0.0))
		out.append(["Working" if worst >= 0.6 else "Damaged, still working (%d%%)" % roundi(worst * 100), OK if worst >= 0.6 else WARN])
	# Batteries and ammunition, from the same source as the supply bars.
	if SupplyBars.has_api() and n > 0:
		var left := 0
		var cap := 0
		for i in g.parts:
			if _ship.ghost[i] or SupplyBars._systems.call("supply_kind", _ship, i) == "":
				continue
			var v: Vector2i = SupplyBars._systems.call("shots_left", _ship, i)
			left += maxi(v.x, 0)
			cap += v.y
		if cap > 0:
			out.append(["Supply %d of %d%s" % [left, cap, "" if left > 0 else ": EMPTY, bring a battery"], WARN if left * 5 <= cap else Color(1, 1, 1, 0.8)])
	return out


func _crew_lines(e: Dictionary) -> Array:
	var out := []
	var where: String = e.where if e.where != "" else "somewhere aboard"
	var dk := _deck_word(e.tile)
	if e.seat != "":
		out.append(["%s, %s" % [str(DesignLib.SEAT_NAMES.get(e.seat, e.seat.to_upper())), e.job], Color(1, 1, 1, 0.85)])
	else:
		out.append(["In the %s%s" % [where, ("  " + dk) if dk != "" else ""], Color(1, 1, 1, 0.85)])
		if e.job != "":
			out.append([e.job, WARN])
	if e.bot:
		out.append(["A bot: it keeps this seat until a player takes it", Color(1, 1, 1, 0.7)])
	elif e.foe:
		out.append(["ENEMY aboard: shoot (click) or lock the doors", BAD.lightened(0.3)])
	else:
		var hc := OK if e.hp >= 0.6 else (WARN if e.hp >= 0.3 else BAD.lightened(0.3))
		out.append(["Health %d%%%s" % [roundi(e.hp * 100), "" if e.hp >= 0.6 else ": the MEDBAY heals"], hc])
	return out


func _draw_tip() -> void:
	var f := ThemeDB.fallback_font
	var title := ""
	var lines: Array = []
	var chip := Rect2()
	for r in _rects:
		if r[1] == _hover_kind and r[2] == _hover_i:
			chip = r[0]
	if _hover_kind == "sys":
		var g: Dictionary = _sys[_hover_i]
		title = g.name
		lines = _sys_lines(g)
	else:
		var e: Dictionary = _crew[_hover_i]
		title = "%s (you)" % e.name if e.you else str(e.name)
		lines = _crew_lines(e)
	var ts := int(15 * _scale)
	var ls := int(maxf(12 * _scale, 11.0))
	var w := f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
	for l in lines:
		w = maxf(w, f.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x)
	var lh := ls + 5.0
	var sz := Vector2(w + 20.0, ts + 12.0 + lines.size() * lh + 6.0)
	# Beside the bar, level with the chip, kept on screen: the bar and the
	# ship card above it stay readable while you point.
	var vs := get_viewport().get_visible_rect().size
	var p := Vector2(size.x + 8.0, chip.position.y * _scale + (chip.size.y * _scale - sz.y) * 0.5)
	p.y = clampf(p.y, 8.0 - position.y, size.y - sz.y)
	p.x = minf(p.x, vs.x - position.x - sz.x - 8.0)
	var box := Rect2(p, sz)
	_tip_rect = Rect2(box.position + position, box.size)
	draw_rect(box, Color(0.02, 0.03, 0.06, 0.95))
	draw_rect(box, PALE, false, 1.5)
	draw_string(f, p + Vector2(10, ts + 5.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, PALE)
	var y := p.y + ts + 10.0 + ls
	for l in lines:
		draw_string(f, Vector2(p.x + 10.0, y), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, ls, l[1])
		y += lh
	Clarity.add_block(_tip_rect)

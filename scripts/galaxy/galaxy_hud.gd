extends Control
## Galaxy match HUD: compass, match clock and Core status, the system map and
## the galaxy map (M cycles: system map, galaxy map, off), jump hint, and the
## end-of-match screen.
##
## Orientation rule (G): every system has the same compass. North is -Z,
## east is +X, up is +Y; the system plane is y = 0. Maps are seen from above
## with north at the top. Heights show as a tick up (above the plane) or a
## hollow tick down (below).

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ICONS := {"ferrite": "square", "lumen": "diamond", "volatiles": "droplet", "biomass": "hexagon", "exotics": "star"}

var arena: Node
var galaxy: Node
var rules: Node
var map_mode := 0                 # 0 off, 1 system map, 2 galaxy map
var _end: Control
var _font: Font
var _notice_until := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_M:
			map_mode = (map_mode + 1) % 3
			queue_redraw()
		elif e.keycode == KEY_SPACE:
			_try_jump()


## Space at a jump point. When the hyperdrive part (weapons branch) is in,
## it handles Space itself; this is the fallback.
func _try_jump() -> void:
	var me := _me()
	if me.get("seat", "") != "helm":
		return
	var s = arena.ships.get(me.ship)
	if s == null or "jump_charge" in s:
		return
	galaxy.request_jump.rpc_id(1, s.ship_id)


func _me() -> Dictionary:
	return arena.crew.get(multiplayer.get_unique_id(), {})


func _my_team() -> int:
	return int(_me().get("team", 0))


func _my_ship() -> Node:
	var me := _me()
	var id: int = me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0)
	var s = arena.ships.get(id)
	return s if s != null and is_instance_valid(s) else null


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if not galaxy.built:
		return
	var vs := get_viewport_rect().size
	Clarity.map_open = map_mode != 0
	var helping: bool = arena.controller != null and arena.controller.get("_show_help") == true
	if not helping:
		# F1 help draws its own pictures there; status lines would collide.
		_draw_compass(vs)
		_draw_status(vs)
		_draw_goals(vs)
	# Nothing on the target cards: the system map fills that column, so the
	# idle screen still says where to go next (clarity layout pass).
	var split = arena.controller._split if arena.controller else null
	if map_mode == 0 and split and split.visible and split.idle_rect.size.x > 0.0:
		_draw_system_map(vs, galaxy.view_system, split.idle_rect)
	if map_mode == 1:
		_draw_system_map(vs, galaxy.view_system)
	elif map_mode == 2:
		_draw_galaxy_map(vs)


# --- Goals: what to do next (objectives.gd) ----------------------------------------

var _goals: Array = []
var _goal_clock := 0.0
var _last_main := ""
var _banner_until := 0.0


func _draw_goals(vs: Vector2) -> void:
	if not Net.settings.get("objectives", true):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now >= _goal_clock:
		_goal_clock = now + 0.5
		_goals = Objectives.compute(arena, galaxy, rules, _my_team(), _my_ship())
		var main_text: String = _goals[0].text if not _goals.is_empty() else ""
		if main_text.get_slice(":", 0) != _last_main.get_slice(":", 0):
			_banner_until = now + 4.0 if main_text != "" else 0.0
		_last_main = main_text
	if _goals.is_empty():
		return
	# The words are already in the status lines (Core states + NEXT, clarity
	# hud-g1); this adds only a short banner when the cue changes and the
	# marker in space.
	var g0: Dictionary = _goals[0]
	# New main goal: a short banner in the middle.
	if now < _banner_until and map_mode == 0:
		_text_c(Vector2(vs.x * 0.5, vs.y * 0.28), g0.text, 22, g0.col)
	# Waypoint in space for the main goal.
	if g0.pos != null and map_mode == 0:
		_waypoint(vs, g0.pos, g0.kind.to_upper(), g0.col)


## A diamond on the spot, or an arrow at the screen edge pointing to it.
func _waypoint(vs: Vector2, pos: Vector3, label: String, col: Color) -> void:
	# The world is drawn by the split view's own camera when it is on; the
	# root viewport camera then sits unused at the origin.
	var split: Control = arena.controller._split if arena.controller and arena.controller._split_on() else null
	var cam: Camera3D = split._cams[0] if split else get_viewport().get_camera_3d()
	if cam == null:
		return
	var view: Rect2 = split.half_rect(0) if split else Rect2(Vector2.ZERO, vs)
	var s := _my_ship()
	var from: Vector3 = s.global_position if s else cam.global_position
	var dist := from.distance_to(pos)
	var text := "%s  %s" % [label, ("%.1f km" % (dist / 1000.0)) if dist >= 1000.0 else ("%d m" % int(dist))]
	var margin := 40.0
	# Keep clear of the left HUD column (globe, goals, ship card) and the
	# key strip at the bottom.
	var left := maxf(view.position.x + margin, 400.0 if vs.x > 1000.0 else margin)
	var top := maxf(view.position.y + margin, Clarity.top_reserved + margin)
	var area := Rect2(left, top, view.end.x - margin - left, view.end.y - margin - 70.0 - top)
	if area.size.x < 50.0 or area.size.y < 50.0:
		return
	if not cam.is_position_behind(pos):
		var p: Vector2 = split._project(0, pos) if split else cam.unproject_position(pos)
		if area.has_point(p):
			var d := 9.0
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -d), p + Vector2(d, 0), p + Vector2(0, d), p + Vector2(-d, 0)]), Color(col, 0.85))
			draw_arc(p, 14.0, 0, TAU, 24, col, 1.5)
			_text_c(p + Vector2(0, 30), text, 13, col)
			return
	# Off screen: arrow on the edge, toward the goal (camera-local direction,
	# so it also works for points behind you).
	var local: Vector3 = cam.global_transform.affine_inverse() * pos
	var dir := Vector2(local.x, -local.y)
	if dir.length() < 0.001:
		dir = Vector2(0, 1)
	dir = dir.normalized()
	var c := area.get_center()
	var tx: float = (area.size.x * 0.5) / maxf(absf(dir.x), 0.001)
	var ty: float = (area.size.y * 0.5) / maxf(absf(dir.y), 0.001)
	var e := c + dir * minf(tx, ty)
	var side := dir.orthogonal()
	var tri := PackedVector2Array([e + dir * 14.0, e - dir * 8.0 + side * 10.0, e - dir * 8.0 - side * 10.0])
	draw_colored_polygon(tri, col)
	tri.append(tri[0])
	draw_polyline(tri, Color(0, 0, 0, 0.8), 2.0)
	_text_c(e - dir * 40.0 + Vector2(0, 5), text, 13, col)


# --- Compass and status --------------------------------------------------------

func _draw_compass(vs: Vector2) -> void:
	var split: bool = arena.controller != null and arena.controller._split_on()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var f := -cam.global_basis.z
	var heading := rad_to_deg(atan2(f.x, -f.z))
	var pitch := rad_to_deg(asin(clampf(f.y, -1, 1)))
	# Top of the left (own ship) view, right of the sensor globe, clear of
	# the ship title on the right of that view.
	var w := 300.0
	# Chase view: centred at the top, clear of the economy bar on the left.
	var cx := _cx(vs) if split else vs.x * 0.5
	var x0 := cx - w * 0.5
	var y0 := 6.0
	if split:
		# The sensor globe already shows N/E/S/W and your heading there;
		# the strip would only crowd the top of your ship view.
		w = 0.0
	if w > 0.0:
		draw_rect(Rect2(x0, y0, w, 26), Color(0, 0, 0, 0.35))
	for deg in range(-180, 541, 15):
		if w <= 0.0:
			break
		var rel := wrapf(deg - heading, -180.0, 180.0)
		if absf(rel) > 70.0:
			continue
		var x := cx + rel / 70.0 * w * 0.5
		var lbl: String = {0: "N", 90: "E", 180: "S", 270: "W", 360: "N"}.get(posmod(deg, 360), "")
		if lbl != "":
			draw_string(_font, Vector2(x - 5, y0 + 19), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.75, 0.85, 1.0))
		else:
			draw_line(Vector2(x, y0 + 4), Vector2(x, y0 + (10 if posmod(deg, 45) == 0 else 7)), Color(0.6, 0.7, 0.9, 0.7))
	if w > 0.0:
		draw_line(Vector2(cx, y0), Vector2(cx, y0 + 26), Color(1, 1, 1, 0.9), 2.0)
	var s := _my_ship()
	var height := ""
	if s:
		var local: Vector3 = galaxy.local_of(s.global_position)
		height = "   %s plane %d m" % ["above" if local.y >= 0 else "below", absi(roundi(local.y))]
	if (Clarity.simple() and Globe.off_in_simple) or not Clarity.informed:
		return   # focused HUD: heading numbers only on Tab
	_text_l(Vector2(Clarity.under_globe_x, Clarity.under_globe + 20.0), "Heading %03d°  pitch %+d°%s" % [posmod(roundi(heading), 360), roundi(pitch), height], 13, Color(0.75, 0.85, 1.0, 0.9))


func _draw_status(vs: Vector2) -> void:
	var team := _my_team()
	var sys: Dictionary = galaxy.system(galaxy.view_system)
	var mins := int(rules.clock) / 60
	var secs := int(rules.clock) % 60
	var line := "%d:%02d   %s · %s   Survey Data %d   M: map" % [mins, secs, sys.name, galaxy.type_name(sys.id, team),
		int(galaxy.survey_data.get(team, 0))]
	var y0: float = Clarity.under_globe
	var y := y0
	if Clarity.informed:
		_text_l(Vector2(Clarity.under_globe_x, y0), line, 14, Color(0.85, 0.9, 1.0))
		y = y0 + 42.0
	for t in rules.cores:
		var c: Dictionary = rules.cores[t]
		var tn: String = Clarity.TEAM_NAMES[int(t) % 4]
		var txt := ""
		match str(c.state):
			"home":
				if int(t) == team and Clarity.informed:
					txt = "Your Core is safe in its vault"
			"dropped":
				txt = "%s CORE is loose in %s" % [tn, galaxy.system(galaxy.system_of(c.pos)).name]
			"carried":
				var cs = arena.ships.get(c.carrier)
				txt = "%s CORE carried by %s" % [tn, Clarity.TEAM_NAMES[cs.team % 4] if cs else "?"]
			"captured":
				txt = "%s CORE held by %s" % [tn, Clarity.TEAM_NAMES[int(c.holder) % 4]]
			"on_foot":
				txt = "%s CORE taken by a boarder: stop them before they reach a dock" % tn
			"broken":
				txt = "%s CORE broke" % tn
		if c.state in ["dropped", "carried", "captured", "on_foot"] and c.holder >= 0:
			txt += "   breaks in %d:%02d" % [int(c.countdown) / 60, int(c.countdown) % 60]
		if txt != "":
			_text_l(Vector2(Clarity.under_globe_x, y), txt, 14, Clarity.glow(int(t)))
			y += 18
	# Inside a meteor field: say so, and what protects you.
	var ms := _my_ship()
	if ms and not galaxy.storm_at(ms.global_position).is_empty():
		_text_l(Vector2(Clarity.under_globe_x, y), "METEOR FIELD: rocks hit you constantly. Shields and point defence take them.", 14, Color("f0c080"))
		y += 18
	# NEXT: only while a Core is out of its vault (G: no goal panel otherwise).
	var nxt := _next_step(team)
	if arena.get("tutorial") and not arena.tutorial.free_play:
		nxt = ""   # Flight School says what to do; the match's NEXT line waits
	if nxt != "":
		# Wrapped to the screen edge (walking puts this column top right).
		var room: float = get_viewport_rect().size.x - Clarity.under_globe_x - 14.0
		var line_t := ""
		for w in ("NEXT: " + nxt).split(" "):
			var trial: String = (line_t + " " + w).strip_edges()
			if line_t != "" and _font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > room:
				_text_l(Vector2(Clarity.under_globe_x, y), line_t, 14, Color("f0e442"))
				y += 18
				line_t = w
			else:
				line_t = trial
		_text_l(Vector2(Clarity.under_globe_x, y), line_t, 14, Color("f0e442"))
		y += 18
	Clarity.under_globe_next = y + 4.0
	if rules.out.has(team) and rules.winner == -2:
		_text_c(Vector2(vs.x * 0.5, y + 10), "YOUR TEAM IS OUT: %s. Watching the rest." % rules.out[team], 18, Color(1, 0.8, 0.6))
	# Jump hint for the pilot.
	var me := _me()
	var s := _my_ship()
	if s and me.get("seat", "") == "helm" and not ("jump_charge" in s):
		var hint := ""
		var charge: float = galaxy.jump_left.get(s.ship_id, -1.0)
		if charge >= 0.0:
			hint = "JUMP CHARGING  %.0f s" % charge
		else:
			var nj: Array = galaxy.nearest_jump(s.global_position)
			if nj[0] >= 0 and nj[1] <= Galaxy.JUMP_RANGE:
				hint = "SPACE: jump to %s" % galaxy.system(nj[0]).name
			elif nj[0] >= 0 and nj[1] < 2500.0:
				hint = "Jump point to %s: %.1f km" % [galaxy.system(nj[0]).name, nj[1] / 1000.0]
		if hint != "":
			_text_c(Vector2(vs.x * 0.5, vs.y - 150), hint, 18, Color("9fd8ff"))


func _cx(vs: Vector2) -> float:
	return vs.x * 0.30


func _text_l(p: Vector2, t: String, size: int, col: Color) -> void:
	draw_string(_font, p + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.7))
	draw_string(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _text_c(p: Vector2, t: String, size: int, col: Color) -> void:
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(_font, p + Vector2(-w * 0.5 + 1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.7))
	draw_string(_font, p - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


# --- System map ------------------------------------------------------------------

func _draw_system_map(vs: Vector2, sys_id: int, area := Rect2()) -> void:
	var team := _my_team()
	var sys: Dictionary = galaxy.system(sys_id)
	var size := minf(vs.x, vs.y) * 0.82
	var centre := vs * 0.5 + Vector2(0, 20)
	if area.size.x > 0.0:
		size = minf(area.size.x - 40.0, area.size.y - 120.0)
		centre = area.get_center() + Vector2(0, 30)
	var scale := size * 0.5 / (Gen.RADIUS * 1.08)
	draw_rect(Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 30), Vector2(size + 16, size + 46)), Color(0.02, 0.03, 0.06, 0.88))
	var title := "%s · %s   (system map, M: galaxy map)" % [sys.name, galaxy.type_name(sys_id, team)]
	if area.size.x > 0.0:
		title = "NO CONTACTS IN SENSOR RANGE   ·   %s · %s" % [sys.name, galaxy.type_name(sys_id, team)]
	_text_c(centre + Vector2(0, -size * 0.5 - 10), title, 16, Color(0.85, 0.9, 1.0))
	var to_map := func(local: Vector3) -> Vector2:
		return centre + Vector2(local.x, local.z) * scale
	for k in range(1, 7):
		draw_arc(centre, k * 1000.0 * scale, 0, TAU, 64, Color(0.45, 0.6, 1.0, 0.12), 1.0)
	for d in [["N", Vector2(0, -1)], ["E", Vector2(1, 0)], ["S", Vector2(0, 1)], ["W", Vector2(-1, 0)]]:
		_text_c(centre + d[1] * (Gen.RADIUS * 1.04 * scale) + Vector2(0, 6), d[0], 16, Color(0.6, 0.75, 1.0))
	var known: bool = galaxy.is_known(team, sys_id)
	var t: Dictionary = Gen.TYPES[sys.type]
	if known:
		if sys.type == "blackhole":
			draw_circle(centre, maxf(3.0, Galaxy.BLACKHOLE_EDGE * scale), Color(0.9, 0.9, 1.0, 0.25))
			draw_circle(centre, 4.0, Color.BLACK)
		elif t.star_size > 0.0:
			draw_circle(centre, maxf(4.0, t.star_size * scale), t.star)
		for p in sys.planets:
			draw_circle(to_map.call(p[0]), maxf(3.0, p[1] * scale), Color(0.45, 0.45, 0.5, 0.6))
		for g in sys.gas:
			draw_circle(to_map.call(g[0]), maxf(4.0, g[1] * scale), Color(0.48, 0.35, 0.19, 0.25))
		# Meteor fields: dashed ring + hatching, so they read as "danger" in
		# shape, not only in colour.
		for f in sys.get("storms", []):
			var c: Vector2 = to_map.call(f.pos)
			var rr: float = maxf(6.0, f.radius * scale)
			var mc := Color("e0b080")
			for k in 24:
				if k % 2 == 0:
					draw_arc(c, rr, TAU * k / 24.0, TAU * (k + 1) / 24.0, 3, mc, 1.5)
			for k in range(-2, 3):
				var o := Vector2(k * rr * 0.35, 0)
				var hh := sqrt(maxf(0.0, rr * rr - o.x * o.x)) * 0.8
				draw_line(c + o + Vector2(-hh * 0.4, hh), c + o + Vector2(hh * 0.4, -hh), Color(mc, 0.35), 1.0)
			draw_string(_font, c + Vector2(rr + 4, 4), "meteor field", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, mc)
		_draw_pockets(sys, to_map)
		for n in sys.get("nests", []):
			_icon(to_map.call(n), "star", 7.0, Clarity.NPC_GLOW)
			draw_string(_font, to_map.call(n) + Vector2(9, 4), "pirate nest", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Clarity.NPC_GLOW)
		if sys.get("merchant", false) and sys.has("station"):
			draw_circle(to_map.call(sys.station), 6.0, Color("d8d4c8"))
			draw_string(_font, to_map.call(sys.station) + Vector2(9, 4), "merchant", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("d8d4c8"))
	else:
		_text_c(centre, "UNKNOWN: visit or scan to reveal", 18, Color(0.7, 0.7, 0.8))
	for to in sys.links:
		var p: Vector2 = to_map.call(sys.jumps[to])
		draw_arc(p, 8.0, 0, TAU, 16, Color("9fd8ff"), 2.0)
		draw_string(_font, p + Vector2(11, 4), "> %s" % galaxy.system(to).name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("9fd8ff"))
	_draw_ships_on(sys_id, team, to_map, scale)
	_draw_cores_on(sys_id, team, to_map)


func _draw_pockets(sys: Dictionary, to_map: Callable) -> void:
	var seen := {}
	for i in arena.rock_info.size():
		var info: Dictionary = arena.rock_info[i]
		if info.system != sys.id or info.kind != "rock" or info.pocket < 0 or seen.has(info.pocket):
			continue
		seen[info.pocket] = true
		var pk: Dictionary = sys.pockets[info.pocket]
		var left := 0.0
		var total := 0.0
		for j in arena.rock_info.size():
			var o: Dictionary = arena.rock_info[j]
			if o.system == sys.id and o.pocket == info.pocket:
				left += float(o.amount)
				total += float(o.max_amount)
		var col: Color = Galaxy.MAT_TINT.get(pk.material, Color.GRAY)
		if total > 0.0 and left / total < 0.1:
			col = col.darkened(0.6)
		var p: Vector2 = to_map.call(pk.pos)
		_icon(p, ICONS.get(pk.material, "square"), 6.0 if pk.rich else 4.5, col)
		_height_tick(p, pk.pos.y, col)


func _draw_ships_on(sys_id: int, team: int, to_map: Callable, _scale: float) -> void:
	var me := _my_ship()
	var contacts: Array = galaxy.contacts.get(team, [])
	var revealed := {}
	for rt in rules.reveal_pos:
		for e in rules.reveal_pos[rt]:
			revealed[int(e[0])] = true
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or galaxy.system_of(s.global_position) != sys_id:
			continue
		var mine: bool = s.team == team
		if not mine and not (id in contacts) and not revealed.has(id):
			continue
		var local: Vector3 = galaxy.local_of(s.global_position)
		var p: Vector2 = to_map.call(local)
		var col: Color = Clarity.glow(s.team)
		if s.design.get("base", false):
			draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), col, false, 2.0)
			draw_string(_font, p + Vector2(9, -6), s.display_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
			continue
		var f: Vector3 = -s.global_basis.z
		var dir := Vector2(f.x, f.z).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2(0, -1)
		var side := dir.orthogonal()
		var pts := PackedVector2Array([p + dir * 7.0, p - dir * 4.0 + side * 4.0, p - dir * 4.0 - side * 4.0])
		draw_colored_polygon(pts, col)
		if s == me:
			draw_arc(p, 10.0, 0, TAU, 20, Color.WHITE, 1.5)
		_height_tick(p, local.y, col)


func _draw_cores_on(sys_id: int, team: int, to_map: Callable) -> void:
	for t in rules.cores:
		var c: Dictionary = rules.cores[t]
		if c.state == "broken":
			continue
		# Your own Core always; a stolen Core is visible to everyone.
		if int(t) != team and c.state == "home":
			continue
		if galaxy.system_of(c.pos) != sys_id:
			continue
		var p: Vector2 = to_map.call(galaxy.local_of(c.pos))
		_icon(p, "diamond", 9.0, Clarity.glow(int(t)))
		draw_string(_font, p + Vector2(11, 14), "%s CORE" % Clarity.TEAM_NAMES[int(t) % 4], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.glow(int(t)))


func _height_tick(p: Vector2, y: float, col: Color) -> void:
	if absf(y) < 60.0:
		return
	var l := clampf(absf(y) / 1400.0 * 18.0, 3.0, 18.0)
	if y > 0.0:
		draw_line(p, p + Vector2(0, -l), col, 1.5)
	else:
		draw_line(p, p + Vector2(0, l), Color(col, 0.6), 1.0)
		draw_arc(p + Vector2(0, l), 2.0, 0, TAU, 8, Color(col, 0.6), 1.0)


## Material shapes (bible): square, diamond, droplet, hexagon, star. Shape
## always carries the meaning; colour never alone.
func _icon(p: Vector2, shape: String, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	match shape:
		"square":
			pts = PackedVector2Array([p + Vector2(-r, -r), p + Vector2(r, -r), p + Vector2(r, r), p + Vector2(-r, r)])
		"diamond":
			pts = PackedVector2Array([p + Vector2(0, -r * 1.3), p + Vector2(r, 0), p + Vector2(0, r * 1.3), p + Vector2(-r, 0)])
		"droplet":
			for k in 12:
				var a := TAU * k / 12.0
				var rr := r * (1.0 + 0.6 * maxf(0.0, -sin(a)) ** 3)
				pts.append(p + Vector2(cos(a) * r * 0.85, sin(a) * rr))
		"hexagon":
			for k in 6:
				var a := TAU * k / 6.0
				pts.append(p + Vector2(cos(a), sin(a)) * r)
		_:
			for k in 8:
				var a := TAU * k / 8.0 - PI * 0.5
				pts.append(p + Vector2(cos(a), sin(a)) * (r * 1.3 if k % 2 == 0 else r * 0.45))
	draw_colored_polygon(pts, col)


# --- Galaxy map -----------------------------------------------------------------

func _draw_galaxy_map(vs: Vector2) -> void:
	var team := _my_team()
	var size := minf(vs.x, vs.y) * 0.8
	var centre := vs * 0.5 + Vector2(0, 20)
	draw_rect(Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 30), Vector2(size + 16, size + 46)), Color(0.02, 0.03, 0.06, 0.9))
	_text_c(centre + Vector2(0, -size * 0.5 - 10), "GALAXY  (light-years; M: close)", 16, Color(0.85, 0.9, 1.0))
	var span := 1.0
	for s in galaxy.data.systems:
		span = maxf(span, absf(s.ly.x))
		span = maxf(span, absf(s.ly.y))
	var scale := size * 0.40 / span
	var pos := func(s: Dictionary) -> Vector2:
		return centre + Vector2(s.ly.x, -s.ly.y) * scale
	for l in galaxy.data.lanes:
		var a: Vector2 = pos.call(galaxy.system(l[0]))
		var b: Vector2 = pos.call(galaxy.system(l[1]))
		draw_line(a, b, Color(0.6, 0.8, 1.0, 0.5), 2.0)
		_text_c((a + b) * 0.5 + Vector2(0, -4), "%.1f ly" % l[2], 12, Color(0.6, 0.8, 1.0, 0.8))
	var contacts: Array = galaxy.contacts.get(team, [])
	for s in galaxy.data.systems:
		var p: Vector2 = pos.call(s)
		var known: bool = galaxy.is_known(team, s.id)
		var col: Color = Gen.TYPES[s.type].star if known else Color(0.5, 0.5, 0.6)
		draw_circle(p, 20.0, Color(col, 0.25))
		draw_arc(p, 20.0, 0, TAU, 32, col, 2.0)
		if s.id == galaxy.view_system:
			draw_arc(p, 26.0, 0, TAU, 32, Color.WHITE, 1.5)
		_text_c(p + Vector2(0, 38), s.name, 15, Color(0.9, 0.92, 1.0))
		_text_c(p + Vector2(0, 54), galaxy.type_name(s.id, team) if known else "unknown", 12, Color(0.7, 0.75, 0.85))
		if known:
			for h in s.homes:
				draw_rect(Rect2(p + Vector2(-30 + 12 * h, -36), Vector2(10, 10)), Clarity.glow(h))
			if not s.get("nests", []).is_empty():
				_icon(p + Vector2(26, -18), "star", 6.0, Clarity.NPC_GLOW)
			if s.get("merchant", false):
				draw_circle(p + Vector2(-26, -18), 5.0, Color("d8d4c8"))
		# Ships: yours always, enemies your sensors see.
		var mine := 0
		var seen := 0
		for id in arena.ships:
			var sh = arena.ships[id]
			if not sh.alive or sh.design.get("base", false) or galaxy.system_of(sh.global_position) != s.id:
				continue
			if sh.team == team:
				mine += 1
			elif id in contacts:
				seen += 1
		var y := -4.0
		if mine > 0:
			draw_string(_font, p + Vector2(-14, y + 4), "%d" % mine, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Clarity.glow(team))
		if seen > 0:
			draw_string(_font, p + Vector2(4, y + 4), "%d" % seen, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("ff4a1c"))
	for t in rules.cores:
		var c: Dictionary = rules.cores[t]
		if c.state == "broken" or (int(t) != team and c.state == "home"):
			continue
		var p: Vector2 = pos.call(galaxy.system(galaxy.system_of(c.pos)))
		_icon(p + Vector2(-8 + 8 * int(t), 24), "diamond", 6.0, Clarity.glow(int(t)))
	draw_string(_font, centre + Vector2(-size * 0.5, size * 0.5 + 8),
		"Numbers: your ships (team colour), enemies your sensors see. Squares: homes. Diamonds: Cores. Mint star: pirate nest. Disc: merchant.",
		HORIZONTAL_ALIGNMENT_LEFT, size, 11, Color(0.7, 0.75, 0.85))


# --- End of match --------------------------------------------------------------

func show_end() -> void:
	if _end:
		return
	_end = PanelContainer.new()
	_end.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_end.add_child(box)
	var title := Label.new()
	var w: int = rules.winner
	title.text = "DRAW" if w < 0 else "%s WINS" % Clarity.TEAM_NAMES[w % 4]
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color.WHITE if w < 0 else Clarity.glow(w))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := Label.new()
	sub.text = "Match time %d:%02d" % [int(rules.clock) / 60, int(rules.clock) % 60]
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var grid := GridContainer.new()
	grid.columns = 6
	box.add_child(grid)
	for h in ["Team", "Ships lost", "Value lost", "Cores taken", "Cores delivered", "Survey Data"]:
		var l := Label.new()
		l.text = h + "   "
		grid.add_child(l)
	for t in rules.teams:
		var st: Dictionary = rules.stats.get(t, {})
		var row := [Clarity.TEAM_NAMES[t % 4] + (" (out: %s)" % rules.out[t] if rules.out.has(t) else ""),
			st.get("ships_lost", 0), st.get("value_lost", 0), st.get("cores_taken", 0), st.get("cores_delivered", 0),
			galaxy.survey_data.get(t, 0)]
		for k in row.size():
			var l := Label.new()
			l.text = str(row[k])
			if k == 0:
				l.add_theme_color_override("font_color", Clarity.glow(t))
			grid.add_child(l)
	var leave := Button.new()
	leave.text = "Back to the menu"
	leave.pressed.connect(func():
		Net.leave()
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	box.add_child(leave)
	add_child(_end)
	_end.set_anchors_preset(Control.PRESET_CENTER)
	_end.position = get_viewport_rect().size * 0.5 - Vector2(300, 160)
	_end.custom_minimum_size = Vector2(600, 0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _next_step(team: int) -> String:
	# G 2026-12-09 (Q37): no goal panel or step line in matches, "only when
	# the Core is gone". So: one line, only while your own Core is away.
	var c = rules.cores.get(team, rules.cores.get(str(team), null))
	if c == null:
		return ""
	if str(c.state) in ["dropped", "carried", "captured", "on_foot"]:
		var cd: float = float(c.get("countdown", 0.0))
		if c.get("holder", -1) >= 0 and cd > 0.0:
			return "your Core was taken: get it back within %d:%02d" % [int(cd) / 60, int(cd) % 60]
		return "your Core is out of its vault: get it back"
	return ""

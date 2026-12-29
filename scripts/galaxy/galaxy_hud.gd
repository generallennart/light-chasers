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
const STRANGE_COL := Color(1.0, 0.75, 0.87)   # as its wind's name
const ICONS := {"ferrite": "square", "lumen": "diamond", "volatiles": "droplet", "biomass": "hexagon", "exotics": "star", "strange_matter": "star"}

var arena: Node
var galaxy: Node
var rules: Node
var map_mode := 0                 # 0 off, 1 system map, 2 galaxy map
var shot_sys := -1                # dev (--shot-map-sys=NAME): system map of another system
var _end: Control
var _font: Font
var _notice_until := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _input(e: InputEvent) -> void:
	if MatchBuilder.showing():
		return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_M:
			var at := get_viewport().gui_get_focus_owner()
			if at is LineEdit or at is TextEdit:
				return   # a letter of a name
			var shop: Control = arena.economy.view.hud if arena.get("economy") != null and arena.economy.view != null else null
			if shop != null and shop.panel_open():   # it opened behind the yard, and stood there when you closed that (28 Dec)
				shop.close_panels()
				map_mode = 0
			map_mode = (map_mode + 1) % 3
			queue_redraw()
		elif e.physical_keycode == Keybinds.key("jump"):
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


## The team these pages see with: a watcher's is the one they look at.
func _my_team() -> int:
	var t: int = arena.eyes(multiplayer.get_unique_id())
	return t if t >= 0 else int(_me().get("team", 0))


## How a thing of this team is called: YOUR, for a watcher by its name.
func _whose() -> String:
	return "YOUR" if not _watching() else str(Clarity.TEAM_NAMES[_my_team() % 4])


## Your team is out: nothing here is addressed to you.
func _watching() -> bool:
	return arena.controller != null and arena.controller.get("watching") != null and arena.controller.watching.on()


func _my_ship() -> Node:
	var me := _me()
	var id: int = me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0)
	var s = arena.ships.get(id)
	return s if s != null and is_instance_valid(s) else arena.controller.watched() if _watching() else null


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if not galaxy.built:
		return
	if not map_only.is_empty():
		_draw_system_map(map_only[0], map_only[1])
		return
	var vs := get_viewport_rect().size
	Clarity.map_open = map_mode != 0
	calls_said.clear()
	var helping: bool = arena.controller != null and arena.controller.get("_show_help") == true
	if not helping:
		# F1 help draws its own pictures there; status lines would collide.
		# Behind the open yard or trade panel these lines would show as
		# half words round its edge; they come back when it closes.
		if Clarity.modal_rect.size.x <= 0.0:
			if not _watching() or arena.controller.watched() != null:
				_draw_compass(vs)
			_draw_status(vs)
			_draw_goals(vs)
			_draw_home(vs)
			_draw_ore_names(vs)
		if map_mode == 0:
			_draw_survey_marks(vs)
			_draw_post_calls(vs)
			_draw_tangle_beacons(vs)
	# Nothing on the target cards: the system map fills that column, so the
	# idle screen still says where to go next (clarity layout pass).
	var split = arena.controller._split if arena.controller else null
	if map_mode == 0 and split and split.visible and split.idle_rect.size.x > 0.0:
		_draw_system_map(vs, galaxy.view_system, split.idle_rect)
	if map_mode == 1:
		_draw_system_map(vs, galaxy.view_system if shot_sys < 0 else shot_sys)
	elif map_mode == 2:
		_draw_galaxy_map(vs)


# --- Goals: what to do next (objectives.gd) ----------------------------------------

var _goals: Array = []
var _ship_icons: Array[Rect2] = []   # the wreck marks step off them
var _you_at := Vector2.INF   # your ship on the system map this frame
var _goal_clock := 0.0
var _last_main := ""
var _banner_until := 0.0
const GOAL_MARGIN := 8.0      # goal words keep this far from panels, like labels do
var _banner_text := ""        # a new main goal waiting for the notice line to be free
const BANNER_WAIT := 10.0     # s it may wait; after that it is old news (the Core chip still says the state)


## Dev stills (--shot-core=carry-own|carry-enemy|escort-own|escort-enemy|thief):
## the goal line and mark for one carry case, without playing a match to it.
var _shot_core := ""
var _shot_core_read := false
var _shot_rules_node: ShotRules = null
class ShotRules extends Node:
	var winner := -2
	var out := {}
	var cores := {}
	var real: Node
	func home_base(team: int) -> Node:
		return real.home_base(team)
	func cores_for(_team: int) -> Dictionary:
		return cores


func _shot_rules() -> ShotRules:
	if _shot_rules_node == null:
		_shot_rules_node = ShotRules.new()
		add_child(_shot_rules_node)
	var sr := _shot_rules_node
	sr.real = rules
	sr.cores = {}
	var team := _my_team()
	var me := _my_ship()
	var mate: Node = null
	var foe: Node = null
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s == me:
			continue
		if s.team == team and (mate == null or not rules.is_base(s)):
			mate = s
		elif s.team != team and foe == null:
			foe = s
	var other := -1
	var known: Dictionary = rules.cores_for(_my_team())
	for t in known:
		sr.cores[t] = (known[t] as Dictionary).duplicate()
		if int(t) != team and other < 0:
			other = int(t)
	var who: Node = me if _shot_core.begins_with("carry") else (foe if _shot_core == "thief" else mate)
	var which: int = other if _shot_core.ends_with("enemy") else team
	if who != null and sr.cores.has(which):
		sr.cores[which].state = "carried"
		sr.cores[which].carrier = who.ship_id
		sr.cores[which].pos = who.global_position
	return sr


var way_said := ""   # guard: the goal marked in space this frame, "" = none
func _draw_goals(vs: Vector2) -> void:
	way_said = ""
	if not _shot_core_read:
		_shot_core_read = true
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--shot-core="):
				_shot_core = a.trim_prefix("--shot-core=")
	if not Net.settings.get("objectives", true) or _watching():
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now >= _goal_clock:
		_goal_clock = now + 0.5
		_goals = Objectives.compute(arena, galaxy, _shot_rules() if _shot_core != "" else rules, _my_team(), _my_ship())
		var main_text: String = _goals[0].text if not _goals.is_empty() else ""
		if main_text.get_slice(":", 0) != _last_main.get_slice(":", 0):
			_banner_until = now + BANNER_WAIT if main_text != "" else 0.0
			# The news of it has said this already ("YOU HAVE THE RED CORE: bring it ...").
			_banner_text = "" if ["CARRY ", "ESCORT THE ", "HOLD THE ", "STOP THE THIEF", "RETAKE YOUR CORE from"].any(func(w): return main_text.begins_with(w)) else main_text
		_last_main = main_text
	if _goals.is_empty():
		return
	# The words are already in the status lines (Core states + NEXT, clarity
	# hud-g1); this adds only a short banner when the cue changes and the
	# marker in space.
	var g0: Dictionary = _goals[0]
	# New main goal: said once, in the ONE place for big news (the notice
	# line), and only when that line is free. It used to be its own bare
	# banner, printed across the match's own Core notice (QA r15, The Match
	# drill: "RETAKE YOUR CORE..." over "CORE: BLUE CORE is loose..."). Now
	# the news reads first, then what to do about it; never both at once.
	if _shot_core != "" and arena.controller != null and arena.controller.notice_idle():
		arena.controller._show_notice(g0.text)   # dev still: keep the goal words up
	if _banner_text != "" and map_mode == 0:
		var ctl = arena.controller
		if now >= _banner_until or ctl == null:
			_banner_text = ""
		elif ctl.notice_idle():
			ctl._show_notice(_banner_text)
			_banner_text = ""
	# Waypoint in space for the main goal.
	if g0.pos != null and map_mode == 0:
		way_said = str(g0.get("mark", ""))
		var held: Dictionary = rules.cores_for(_my_team()).get(int(g0.core), {})
		if str(held.get("state", "")) == "captured":
			Clarity.core_base = int(held.get("base", 0))
			Clarity.core_base_frame = Engine.get_process_frames()
		elif str(held.get("state", "")) == "carried":
			# The ship that has it: the Core's words lay across its name (29 Dec).
			var on: Node = arena.ships.get(int(held.get("carrier", 0)))
			if on != null and on.global_position.distance_to(g0.pos) < on.radius + 60.0:
				Clarity.core_base = on.ship_id
				Clarity.core_base_frame = Engine.get_process_frames()
		var here: int = galaxy.ship_system(_my_ship()) if _my_ship() else galaxy.view_system
		var there: int = int(g0.get("sys", -1))
		if there >= 0 and here >= 0 and there != here:
			# In another system: point to the gate that leads there instead
			# (its position here means nothing in this system).
			var path: Array = galaxy.route(here, there)
			if not path.is_empty():
				_waypoint(vs, galaxy.jump_point(here, path[0]), "%s via %s · gate" % [str(g0.get("mark", g0.kind.to_upper())), galaxy.system(path[0]).name], g0.col, 0.0, false, int(g0.core))
		else:
			_waypoint(vs, g0.pos, str(g0.get("mark", g0.kind.to_upper())), g0.col, 0.0, false, int(g0.core), str(g0.who))


## The words of a way mark on their plate. A Core's: its own sign and its name in
## its own colour, who has it in white like the distance (vision, 25 Dec).
func _way_text(tr: Rect2, text: String, own: String, col: Color, core: int, sign_w: float) -> void:
	if sign_w > 0.0:
		TeamSign.draw(self, Vector2(tr.position.x + 2.0 + TeamSign.SIDE * 0.5, tr.get_center().y), TeamSign.LEAST, core)
	var at := Vector2(tr.position.x + 6.0 + sign_w, tr.position.y + 15.0)
	if own == "":
		Clarity.name_dist(self, _font, at, text, col, 14, 3, 0.7)
		return
	draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 3, Color(0, 0, 0, 0.7))
	draw_string(_font, at, own, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Clarity.ink(col))
	draw_string(_font, at + Vector2(_font.get_string_size(own, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x, 0), text.substr(own.length()), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Clarity.number_ink(col))


## Your own Outpost carries its name (vision, 24 Dec): small in calm flight, as
## large as a goal with a full hold or empty magazines, at the helm, out of a
## fight and not docked. Only a name on the thing itself: no arrow leads there
## (G, 9 Dec: no waypoints but for a Core), except while Tab is held, and with a
## full hold: then it stands as Tab shows it until something fits again (vision, 29 Dec).
## In a fight it is named only while it matters there (vision, 28 Dec): its plate
## UNDER ATTACK stands, or your ship needs the dock.
var home_said := ""   # guard: the words drawn this frame
var home_rect := Rect2()
var home_big := false

func _draw_home(vs: Vector2) -> void:
	home_said = ""
	home_rect = Rect2()
	var s := _my_ship()
	if s == null or map_mode != 0 or Clarity.walking or str(_me().get("seat", "")) != "helm" or arena.controller.in_lesson():
		return
	if _goals.any(func(g): return str(g.mark) == "YOUR OUTPOST"):
		return   # the goal has the same mark
	var b: Node = rules.home_base(_my_team())
	if b == null or b == s or not b.alive or rules.can_walk_in(s, b):
		return
	var col := Clarity.glow(_my_team())
	if not arena.same_system(s, b):
		var path: Array = galaxy.route(galaxy.ship_system(s), galaxy.ship_system(b)) if (Clarity.informed or _hold_full(s)) and not Clarity.fight_now else []
		if not path.is_empty():
			home_said = "YOUR OUTPOST via %s · gate" % galaxy.system(path[0]).name
			_waypoint(vs, galaxy.jump_point(galaxy.ship_system(s), path[0]), home_said, col, 0.0, true)
		return
	home_said = "YOUR OUTPOST"
	if Clarity.fight_now:
		home_big = false
		var needs := needs_dock(s) and arena.economy != null and arena.economy.docked_base(s) == null
		if not needs and not arena.controller.notice_now().begins_with("YOUR OUTPOST UNDER ATTACK"):
			home_said = ""
			return
		home_rect = _name_own(vs, b, home_said, false, Color.WHITE)
		return
	home_big = _wants_home(s)
	home_rect = _name_own(vs, b, home_said, home_big, Color.TRANSPARENT, _hold_full(s))


## Hurt so that the dock decides the fight: its end is near, or a part is lost.
static func needs_dock(s: Node) -> bool:
	return not NearEnd.of(s).is_empty() or range(s.types.size()).any(func(i): return s.part_gone(i))


var _own_last := {}   # ship id -> its plates of the last frames: no reason to step off itself (with one alone it jumped every frame)

## A place of yours: its name on it while it is in the picture, small or as large
## as a goal; the arrow at the edge only while Tab is held. Returns its plate.
func _name_own(vs: Vector2, b: Node, name: String, big: bool, ink := Color.TRANSPARENT, always := false) -> Rect2:
	var s := _my_ship()
	var col := Clarity.glow(_my_team()) if ink.a == 0.0 else ink
	var split: Control = arena.controller._split if arena.controller._split_on() else null
	var cam: Camera3D = split._cams[0] if split else get_viewport().get_camera_3d()
	if cam == null or s == null:
		return Rect2()
	var at = null if cam.is_position_behind(b.global_position) else split._project(0, b.global_position) if split else cam.unproject_position(b.global_position)
	var view: Rect2 = split.half_rect(0) if split else Rect2(Vector2.ZERO, vs)
	var there: bool = at != null and view.grow(-24.0).has_point(at)
	if Clarity.informed or big and there or always:   # a full hold wants home, wherever that is (vision, 29 Dec): as with Tab
		_waypoint(vs, b.global_position, name, col, 0.0, true)
		return Clarity.goal_rect if Clarity.goal_rect_frame == Engine.get_process_frames() else Rect2()
	if not there:
		return Rect2()
	var half := clampf(vs.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5)) * b.radius * 0.5 / maxf(cam.global_position.distance_to(b.global_position), 1.0), 6.0, 120.0)
	var plate := _name_beside(at, half, "%s  %s" % [name, _far(s.global_position.distance_to(b.global_position))], Color(col, 0.9), b.ship_id, view)
	if plate.has_area():
		Clarity.name_said(name, b.global_position)
	return plate


## The plate about the rock under the pointer, while it stands.
func _rock_word() -> Rect2:
	var econ: Node = arena.economy
	return econ.view.hud.rock_word_box if econ != null and econ.view != null and econ.view.hud != null else Rect2()


## A small name by the thing it names, on the first free place round it; none
## free, no name. key: whose place it was last time (see _own_last).
func _name_beside(p: Vector2, half: float, text: String, col: Color, key: Variant, view: Rect2) -> Rect2:
	var tw := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var ring: Rect2 = Clarity.stick_ring if Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 else Rect2()
	var spots: Array[Vector2] = []
	for y: float in [half + 8.0, -half - 26.0, half + 32.0, -half - 50.0, half + 56.0]:
		spots.append(Vector2(0, y))
	# Flying straight at it, it stands in the aim ring: the name goes beside it.
	var side := maxf(half, ring.size.x * 0.5 if ring.grow(4.0).has_point(p) else 0.0) + tw * 0.5 + 16.0
	for y: float in [-9.0, -33.0, 15.0, -57.0]:
		spots.append(Vector2(side, y))
		spots.append(Vector2(-side, y))
	var wins := _windows()
	for o in spots:
		var r := Rect2(p.x + o.x - tw * 0.5 - 6.0, p.y + o.y, tw + 12.0, 19.0)
		if view.grow(-6.0).encloses(r) and not wins.any(func(w: Rect2) -> bool: return w.grow(4.0).intersects(r)) and not Clarity.notice_now().intersects(r) and not Clarity.under_hud(r.grow(4.0)) and not Clarity.on_marks(r, _own_last.get(key, [])) and not r.grow(8.0).intersects(Clarity.own_ship_now()) and not ring.intersects(r):
			if _rock_word().intersects(r):
				return Rect2()   # you read of the rock you point at: this name waits, it does not hop
			draw_rect(r, Color(0, 0, 0, 0.6))
			_text_c(Vector2(p.x + o.x, r.position.y + 14.0), text, 13, col, true)
			Clarity.add_mark(r)
			_own_last[key] = [r] + _own_last.get(key, []).slice(0, 2)
			return r
	return Rect2()


## The ore your map knows, on the rocks themselves while Tab is held (vision,
## 28 Dec): the nearest rock of a field says the field's ore and how far it is.
## Only what is in the picture, three at most, no arrow (G, 9 Dec: no waypoints)
## and not in a fight. A system you fly in is watched, so what stands there is
## what is there now; an empty field is silent. In a cloud only what one sees
## there has its name (vision, 28 Dec); the map keeps all of it.
const ORE_NAMES := 3
var ore_said := {}     # guard: field -> [words, plate, rock]
var _ore_rock := {}    # field -> the rock that carries its name

func _draw_ore_names(vs: Vector2) -> void:
	ore_said = {}
	var s := _my_ship()
	var econ: Node = arena.economy
	if s == null or econ == null or not Clarity.informed or map_mode != 0 or Clarity.walking or Clarity.fight_now or str(_me().get("seat", "")) != "helm" or arena.controller.in_lesson():
		return
	var split: Control = arena.controller._split if arena.controller._split_on() else null
	var cam: Camera3D = split._cams[0] if split else get_viewport().get_camera_3d()
	if cam == null:
		return
	var view: Rect2 = (split.half_rect(0) if split else Rect2(Vector2.ZERO, vs)).grow(-24.0)
	var sys: int = galaxy.ship_system(s)
	var best := {}   # field -> [metres, rock]
	for i in mini(econ.rock_info.size(), arena.rocks.size()):
		var info: Dictionary = econ.rock_info[i]
		if int(info.system) != sys or int(info.get("pocket", -1)) < 0 or float(info.amount) <= 0.01 or not econ.asteroids.minable(i):
			continue
		var d: float = maxf(s.global_position.distance_to(arena.rocks[i][0]) - float(arena.rocks[i][1]), 0.0)
		# The rock that had the name keeps it until another is clearly nearer.
		var w: float = d * (0.8 if _ore_rock.get(info.pocket, -1) == i else 1.0)
		if w < best.get(info.pocket, [INF])[0]:
			best[info.pocket] = [w, i, d]
	var solids: Array = galaxy._solids()
	var fields: Array = best.keys()
	fields.sort_custom(func(a, b) -> bool: return best[a][0] < best[b][0])
	for f in fields:
		var i: int = best[f][1]
		_ore_rock[f] = i
		var c: Vector3 = arena.rocks[i][0]
		if ore_said.size() >= ORE_NAMES or cam.is_position_behind(c) or best[f][2] > Clarity.fog_limit or econ.view != null and econ.view.hud != null and econ.view.hud._point_rock == i or galaxy.hidden_behind(cam.global_position, c, solids):
			continue   # (the rock under the pointer says more than its name)
		var at = split._project(0, c) if split else cam.unproject_position(c)
		if at == null or not view.has_point(at):
			continue
		var half := clampf(vs.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5)) * float(arena.rocks[i][1]) / maxf(cam.global_position.distance_to(c), 1.0), 6.0, 120.0)
		var text := "%s ORE  %s" % [_mat_names([econ.rock_info[i].material]).to_upper(), _far(best[f][2])]
		var r := _name_beside(at, half, text, Color.WHITE, "ore%d" % f, view.grow(24.0))
		if r.has_area():
			ore_said[f] = [text, r, i]


## Something to bring home: nothing more goes in, or no round is left.
func _wants_home(s: Node) -> bool:
	var e: Array = arena.economy.view.snap.get("ships", {}).get(s.ship_id, []) if arena.economy and arena.economy.view else []
	return _hold_full(s) or e.size() > 6 and e[6] > 0 and e[5] == 0


func _hold_full(s: Node) -> bool:
	var e: Array = arena.economy.view.snap.get("ships", {}).get(s.ship_id, []) if arena.economy and arena.economy.view else []
	return e.size() > 14 and bool(e[14])


static func _far(m: float) -> String:
	return Clarity.metres(m)


var _way_used: Array[Rect2] = []   # edge arrows placed this frame
var _way_frame := -1
const QUIET_IN := 120.0     # px from the edge at which an arrow that may wait still stands
var _way_mine: Array = []   # the arrows' own marks of the last frames: no reason to step off itself

static var _steps: Array[Vector2] = []

## Steps [inward, along the edge] an edge arrow may take, shortest first.
static func _way_steps() -> Array[Vector2]:
	if _steps.is_empty():
		for inward in 13:
			for al in range(-18, 19):
				_steps.append(Vector2(inward, al) * 24.0)
		_steps.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() * 100.0 + a.y * 0.01 < b.length() * 100.0 + b.y * 0.01)
	return _steps


const LOOSE_NEAR := 500.0   # m
var core_said := ""         # guard: the words on a Core's mark

## A diamond on the spot, or an arrow at the screen edge pointing to it.
const LOOSE_SEEN := 5.0   # half its height in pixels
var loose_px := 0.0

func _waypoint(vs: Vector2, pos: Vector3, label: String, col: Color, nudge := 0.0, quiet := false, core := -1, who := "") -> void:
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
	# The way through a gate: the number is the gate's distance, not home's.
	var text := ("%s %s" if label.ends_with(" · gate") else "%s  %s") % [label + (" · " + who if who != "" else ""), Clarity.metres(dist)]
	if who != "" and s != null and Clarity.core_base_frame == Engine.get_process_frames() and s.target_id == Clarity.core_base:
		text = label + " · " + who   # your target's own words have the distance
	# How it is taken, where you could do it now (vision, 28 Dec: a pilot hovered
	# beside a loose Core and nothing told him).
	if who == "loose" and dist < LOOSE_NEAR and s != null and s.alive and not Clarity.walking:
		text += " · fly into it"
	if core >= 0:
		core_said = text
	var sign_w: float = 0.0 if TeamSign.points(core).is_empty() else TeamSign.SIDE + 4.0
	var margin := 40.0
	# Keep clear of the left HUD column (globe, goals, ship card) and the
	# key strip at the bottom.
	var left := maxf(view.position.x + margin, 400.0 if vs.x > 1000.0 and not Clarity.walking else margin)
	var top := maxf(view.position.y + margin, 0.0 if Clarity.walking else Clarity.top_reserved + margin)
	var area := Rect2(left, top, view.end.x - margin - left, view.end.y - margin - 70.0 - top)
	if area.size.x < 50.0 or area.size.y < 50.0:
		return
	if not cam.is_position_behind(pos):
		var p: Vector2 = split._project(0, pos) if split else cam.unproject_position(pos)
		# Under a window the spot cannot be seen: then the arrow at the edge.
		var spot := Rect2(p - Vector2(16, 16), Vector2(32, 32))
		if area.has_point(p) and not Clarity.card_windows.any(func(w: Rect2) -> bool: return w.intersects(spot)):
			var d := 9.0
			# The goal wins its spot (vision, Core clip): text on a plate, kept
			# off the reticle, and claimed as a mark so world labels yield.
			var tw := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + sign_w
			var tp := p + Vector2(0, 30 + nudge)
			var tr := Rect2(tp.x - tw * 0.5 - 6.0, tp.y - 15.0, tw + 12.0, 21.0)
			if nudge == 0.0:
				# Below, above, beside: where they lie neither on your own ship nor on a panel.
				for to: Vector2 in [Vector2(0, 30), Vector2(0, -21), Vector2(tw * 0.5 + 26.0, 5), Vector2(-tw * 0.5 - 26.0, 5)]:
					var at := Rect2(p.x + to.x - tw * 0.5 - 6.0, p.y + to.y - 15.0, tw + 12.0, 21.0)
					if view.grow(-4.0).encloses(at) and not at.intersects(Clarity.own_ship_now()) and not Clarity.under_hud(at) and not Clarity.card_windows.any(func(w: Rect2) -> bool: return w.intersects(at)):
						tp = p + to
						tr = at
						break
			# Off the pilot's stick ring (it sits on the nose, often right on
			# the goal): drop the words under the ring, with a short leader.
			var ring: Rect2 = Clarity.stick_ring
			if Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 and ring.grow(6.0).intersects(tr):
				tp.y = ring.end.y + 24.0
				tr.position.y = tp.y - 15.0
				if tr.position.y > p.y + 14.0:
					draw_line(p + Vector2(0, 14), Vector2(p.x, tr.position.y), Color(col, 0.6), 1.2)
				elif tr.end.y > p.y - 20.0:   # no room under the ring over the mark itself: beside it
					tr.position.x = p.x + 30.0
					tp.x = tr.get_center().x
			# A loose Core is a thing one sees (CoreArt.loose): from where it is a few
			# pixels big the filled mark over it goes, the ring stands round it.
			var wide := 14.0
			if who == "loose":
				var rise: Vector2 = split._project(0, pos + cam.global_basis.y * 3.0) if split else cam.unproject_position(pos + cam.global_basis.y * 3.0)
				loose_px = rise.distance_to(p)
				wide = maxf(wide, loose_px * 1.25)
			if who != "loose" or loose_px < LOOSE_SEEN:
				for piece in Clarity.behind_panels(PackedVector2Array([p + Vector2(0, -d), p + Vector2(d, 0), p + Vector2(0, d), p + Vector2(-d, 0)])):
					draw_colored_polygon(piece, Color(col, 0.85))
			var ring_pts := PackedVector2Array()
			for i in 25:
				ring_pts.append(p + Vector2.from_angle(TAU * i / 24.0) * wide)
			var arcs := Clarity.behind_panels(ring_pts, true)
			for arc in arcs:
				draw_polyline(arc, Color(0, 0, 0, 0.8), 3.5)
			for arc in arcs:
				draw_polyline(arc, col, 1.5)
			if not Clarity.under_hud(tr):
				draw_rect(tr, Color(0.0, 0.0, 0.0, 0.7))
				_way_text(tr, text, label if who != "" else "", col, core, sign_w)
				_way_named(label, pos)
				if label.ends_with(" · gate"):
					Clarity.way_gate = label.get_slice(" via ", 1).trim_suffix(" · gate")
					Clarity.way_gate_frame = Engine.get_process_frames()
			Clarity.add_mark(Rect2(p - Vector2(16, 16), Vector2(32, 32)).merge(tr))
			Clarity.goal_rect = Rect2(p - Vector2(16, 16), Vector2(32, 32)).merge(tr)
			Clarity.goal_rect_frame = Engine.get_process_frames()
			Clarity.add_sight(Clarity.goal_rect)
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
	var e0 := c + dir * minf(tx, ty)
	var side := dir.orthogonal()
	var tw := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + sign_w
	# The arrow and its words are ONE piece (vision, QA r15: the words had
	# stepped above the weapon bar while the arrow stayed under its corner).
	# Together they step inward, away from the edge, until the whole piece
	# keeps the panel margin.
	var step := Vector2(0, -1.0 if dir.y > 0.0 else 1.0) if absf(dir.y) >= absf(dir.x) else Vector2(-signf(dir.x), 0)
	var e := e0
	var tp := Vector2.ZERO
	var tr := Rect2()
	# Straight inward first, then along the edge: with the goal behind and
	# below, the gun bar and your own ship fill the whole way up (label sweep,
	# 23 Dec: "BEACON > Nivasmor" lay across the hull in Tangled space).
	if Engine.get_process_frames() != _way_frame:
		_way_frame = Engine.get_process_frames()
		_way_used.clear()
	var along := Vector2(absf(step.y), absf(step.x))
	# With no free spot at the full margin, one that only just fits; and with none
	# at all the edge itself, not the last place tried (post guard, 24 Dec: words
	# without an arrow). One that may wait (`quiet`) waits.
	var found := false
	var spots := _way_steps()   # nearest to the edge spot first
	if Clarity.walking:
		# On foot the middle of the picture is the room: along the edge only.
		spots = []
		for q: Vector2 in Clarity.edge_slots(area, e0):
			spots.append(q)
		# News and the Core's line can fill the whole top: then the row below the news
		# (the arrow lay across "GRAB THE RED CORE", 30 Dec).
		var news := Clarity.notice_now()
		if news.has_area() and news.end.y + 45.0 < area.get_center().y:
			var low := area
			low.position.y = maxf(area.position.y, news.end.y + 45.0)
			low.end.y = area.end.y
			spots.append_array(Clarity.edge_slots(low, Vector2(e0.x, maxf(e0.y, low.position.y))))
	for tries in spots.size() * 2 + (0 if quiet else 1):
		var sp: Vector2 = spots[tries % spots.size()]
		if quiet and sp.x > QUIET_IN:
			continue   # it belongs to the edge: it waits rather than stand in the picture
		e = sp if Clarity.walking else e0 + step * sp.x + along * sp.y
		if not area.grow(1.0).has_point(e) and tries < 2 * spots.size():
			continue
		# Words inside the screen, clear of the arrow, on a plate (vision, Core
		# clip: "CORE via X 36.5 km" ran off the right edge under the arrow).
		# Right beside the arrow in every direction: the way out of a box is its
		# nearer side (they stood 80 px above a slanted one).
		var gone := minf((tw * 0.5 + 6.0 + 14.0) / maxf(absf(dir.x), 0.001), (10.5 + 14.0) / maxf(absf(dir.y), 0.001))   # 14: the arrow's own half
		tp = e - dir * gone + Vector2(0, 4.5 + nudge)
		tp.x = clampf(tp.x, area.position.x + tw * 0.5 + 6.0, area.end.x - tw * 0.5 - 6.0)
		# Never over the screen's edge (end of a match, 25 Dec: the thief's way
		# home had half its letters).
		var y_was := tp.y
		tp.y = clampf(tp.y, view.position.y + 21.0, view.end.y - 12.0)
		if tp.y != y_was and tries < 2 * spots.size():
			continue
		tr = Rect2(tp.x - tw * 0.5 - 6.0, tp.y - 15.0, tw + 12.0, 21.0)
		var piece := Rect2(e - Vector2(16, 16), Vector2(32, 32)).merge(tr)
		if not Clarity.under_hud(piece.grow(GOAL_MARGIN if tries < spots.size() else 1.0)) and not piece.intersects(Clarity.own_ship_rect) \
				and not (Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 and Clarity.stick_ring.intersects(piece)) \
				and not Clarity.card_windows.any(func(w: Rect2) -> bool: return w.intersects(piece)) \
				and not ((quiet or tries < spots.size()) and Clarity.on_marks(piece.grow(10.0) if quiet else piece, _way_mine)) \
				and not _way_used.any(func(u: Rect2) -> bool: return u.intersects(piece)):
			found = true
			_way_used.append(piece)
			break
	if quiet and not found:
		return
	# Long and notched: with three equal sides nobody could tell the tip.
	var tri := PackedVector2Array([e + dir * 17.0, e - dir * 9.0 + side * 9.0, e - dir * 4.0, e - dir * 9.0 - side * 9.0])
	draw_colored_polygon(tri, col)
	tri.append(tri[0])
	draw_polyline(tri, Color(0, 0, 0, 0.8), 2.0)
	draw_rect(tr, Color(0.0, 0.0, 0.0, 0.7))
	_way_text(tr, text, label if who != "" else "", col, core, sign_w)
	_way_named(label, pos)
	Clarity.add_mark(Rect2(e - Vector2(16, 16), Vector2(32, 32)).merge(tr))
	_way_mine.append(Rect2(e - Vector2(16, 16), Vector2(32, 32)).merge(tr))
	if _way_mine.size() > 24:   # a few arrows, a few frames
		_way_mine = _way_mine.slice(12)
	Clarity.goal_rect = Rect2(e - Vector2(16, 16), Vector2(32, 32)).merge(tr)
	Clarity.goal_rect_frame = Engine.get_process_frames()


# --- Compass and status --------------------------------------------------------

var compass_box := Rect2()   # guard
var heading_now := 0.0       # guard

## Drawn now, name and distance: a lesson's marker there says neither again.
func _way_named(label: String, pos: Vector3) -> void:
	Clarity.name_said(label + (" · JUMP GATE" if label.ends_with(" · gate") else ""), pos)


func _draw_compass(vs: Vector2) -> void:
	var split: bool = arena.controller != null and arena.controller._split_on()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if split:
		cam = arena.controller._split._cams[0]   # the picture you see; the other one stands still behind it: "Heading 000°" all match long
	var f := -cam.global_basis.z
	var heading := rad_to_deg(atan2(f.x, -f.z))
	heading_now = heading
	var pitch := rad_to_deg(asin(clampf(f.y, -1, 1)))
	# Top of the left (own ship) view, right of the sensor globe, clear of
	# the ship title on the right of that view.
	var w := 300.0
	# Chase view: centred at the top, clear of the economy bar on the left.
	var cx := _cx(vs) if split else vs.x * 0.5
	var x0 := cx - w * 0.5
	var y0 := 6.0
	# Never half under the top-left status plate (spacewalk lines reach the
	# middle of a 1280 screen; QA r13: "a stray grey box"): it steps right.
	var hudl = arena.controller.get("_hud") if arena.controller != null else null
	if hudl != null and hudl.is_visible_in_tree() and hudl.modulate.a > 0.05 and str(hudl.text).strip_edges() != "":
		var hr: Rect2 = hudl.get_global_rect()
		if hr.position.y < y0 + 26.0 and hr.end.x + 12.0 > x0:
			x0 = hr.end.x + 12.0
			cx = x0 + w * 0.5
	# Nor under the title on foot: "BOARDING enemy Shuttle Mosquito - SMALL
	# THRUSTER ROOM" reached under the letters (crew, 28 Dec).
	if Clarity.walking and Clarity.top_plate_frame >= Engine.get_process_frames() - 1 and Clarity.top_plate.position.y < y0 + 26.0 and Clarity.top_plate.end.x + 12.0 > x0:
		x0 = Clarity.top_plate.end.x + 12.0
		cx = x0 + w * 0.5
	# Beside a target window, never under its edge (with TAB it is wide).
	for win: Rect2 in _windows():
		if win.position.y < y0 + 30.0 and win.position.x > x0 and win.position.x < x0 + w + 8.0:
			w = win.position.x - 8.0 - x0
			cx = x0 + w * 0.5
	compass_box = Rect2(x0, y0, w, 26)
	if split or not Clarity.fight_now and str(_me().get("seat", "")) not in ["", "helm"]:   # at a gun in peace globe and letter say it (vision, 29 Dec)
		# The sensor globe already shows N/E/S/W and your heading there;
		# the strip would only crowd the top of your ship view.
		w = 0.0
	if w < 120.0:   # too little left between them: north is on the globe, too
		w = 0.0
		compass_box = Rect2()
	if w > 0.0:
		draw_rect(Rect2(x0, y0, w, 26), Color(0, 0, 0, 0.35))
		# World labels (nebula, hazards) step clear of the strip.
		Clarity.add_block(Rect2(x0, y0, w, 30))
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
		height = "   %s plane %s" % ["above" if local.y >= 0 else "below", Clarity.metres(absf(local.y))]
		# Nearing the plane's limit: the height against it (vision 19 Dec).
		var lim: float = GalaxyGen.radius_of(galaxy.system(galaxy.ship_system(s))) * galaxy.PLANE_H
		if not galaxy.system(galaxy.ship_system(s)).has("tangle") and absf(local.y) > lim * 0.75:
			height += " of " + Clarity.metres(lim)
	if (Clarity.simple() and Globe.off_in_simple) or not Clarity.informed:
		return   # focused HUD: heading numbers only on Tab
	var hl := "Heading %03d°  pitch %+d°%s" % [posmod(roundi(heading), 360), roundi(pitch), height]
	if SeenWords.tab_row(s) != "":
		hl += "   " + SeenWords.tab_row(s)
	var hp := Vector2(Clarity.under_globe_x, Clarity.under_globe + 20.0)
	if _on_incoming(Rect2(hp + Vector2(-4, -15), Vector2(_font.get_string_size(hl, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8.0, 20))):
		return
	if Clarity.walking and Engine.get_process_frames() - Clarity.tab_info_frame <= 2:   # a plate as under the lines below: a lit room swallowed both bare lines
		draw_rect(Rect2(hp.x - 6.0, hp.y - 36.0, Clarity.tab_info_rect.size.x + 4.0, 43.0), Color(0.02, 0.03, 0.06, 0.82))
	_text_l(hp, hl, 13, Color(0.75, 0.85, 1.0, 0.9))
	# World labels step clear of it (QA r13: STAR/HEAT BAND overprinted it).
	Clarity.add_block(Rect2(hp + Vector2(-4, -15), Vector2(_font.get_string_size(hl, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8.0, 20)))


## In a fight INCOMING has its place, and Tab does not move it: what is only
## good to know beside the globe gives way (QA, 24 Dec), Core news steps under it.
func _on_incoming(r: Rect2) -> bool:
	var at := Rect2(global_position + r.position, r.size).grow(4.0)
	return at.intersects(Clarity.incoming_keep) or at.intersects(Clarity.incoming_now)


## Would a ship take the Core from the carrier now? The host's own rule: the
## nearest one counts, whoever flies it (vision, 24 Dec).
func _ship_close(b: Node, team: int) -> String:
	var best: Node = null
	var gap := INF
	for s in arena.ships.values():
		if b == null or not s.alive or s.team != team or rules.is_base(s) or not arena.same_system(s, b):
			continue
		var d: float = s.global_position.distance_to(b.global_position) - b.radius - s.radius
		if d < gap:
			gap = d
			best = s
	if best == null:
		return "no ship of your team is here to take it"
	var who: String = "your ship" if best.ship_id == int(_me().get("own", 0)) else "the " + best.mark_name()
	if gap < MatchRules.HANDOFF_RANGE:
		return "%s is close enough" % who
	return "%s is too far: %s, must be within %d m" % [who, _far(gap), int(MatchRules.HANDOFF_RANGE)]


## A Core on foot, in the reader's own words: the carrier, their team, the
## team that is losing it, everyone else.
func _on_foot_line(t: int, team: int, c: Dictionary) -> String:
	var tn: String = Clarity.TEAM_NAMES[t % 4]
	var peer: int = int(c.get("peer", 0))
	if peer == multiplayer.get_unique_id():
		return ("YOU CARRY YOUR CORE" if t == team else "YOU CARRY THE %s CORE" % tn) + ": out through an outer room\n" + _ship_close(arena.ships.get(int(c.get("base", 0))), team)
	var by: int = int(arena.crew.get(peer, {}).get("team", -1))
	if by == team:
		return ("YOUR CORE" if t == team else "%s CORE" % tn) + " is on foot with your crew: cover them, bring a ship close"
	if t == team:
		return "YOUR CORE taken by a boarder: stop them inside the Outpost"
	return "%s CORE taken by a boarder" % tn


func _draw_status(vs: Vector2) -> void:
	var team := _my_team()
	var sys: Dictionary = galaxy.system(galaxy.view_system)
	var mins := int(rules.clock) / 60
	var secs := int(rules.clock) % 60
	var line := "%d:%02d   %s · %s   Survey Data %d   M: map" % [mins, secs, sys.name, galaxy.type_name(sys.id, team),
		rules.survey.data_left(team) if rules.get("survey") else int(galaxy.survey_data.get(team, 0))]
	# Beside an open map the column is a few letters wide (one word a line,
	# 24 Dec): it goes under the globe, as wide as the map leaves.
	var globe: Control = arena.controller._globe if arena.controller else null
	if map_mode != 0 and Clarity.under_globe_x < map_left_edge(vs) and _under_globe_room() < 220.0 and globe != null and globe.is_visible_in_tree():
		Clarity.under_globe_x = 20.0
		Clarity.under_globe = maxf(Clarity.under_globe, globe.get_global_rect().end.y + 26.0)
	var y0: float = Clarity.under_globe
	var y := y0
	if Clarity.informed:
		_text_l(Vector2(Clarity.under_globe_x, y0), line, 14, Color(0.85, 0.9, 1.0))
		y = y0 + 42.0
		# The Tab info lines (this one and the heading line under it) as one
		# rect: the big notice steps below them (QA r14).
		var iw: float = maxf(_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x, 380.0)
		var ih := 22.0 if _on_incoming(Rect2(Clarity.under_globe_x - 4.0, y0 + 6.0, iw + 8.0, 44.0)) else 66.0
		Clarity.tab_info_rect = Rect2(global_position + Vector2(Clarity.under_globe_x - 4.0, y0 - 16.0), Vector2(iw + 8.0, ih))
		Clarity.tab_info_frame = Engine.get_process_frames()
		# And a HUD block, so world labels step clear of the clock line and
		# the Core line too (stills: HEAT BAND lay over "Survey Data").
		Clarity.add_block(Rect2(Clarity.tab_info_rect.position, Vector2(Clarity.tab_info_rect.size.x, ih)))
	var known_cores: Dictionary = rules.cores_for(_my_team())
	goal_drawn = []
	core_drawn = []
	chips_now = []
	var watch := _watching()
	var goal: bool = not watch and Clarity.informed and Objectives.told(rules, team) and not arena.controller.in_lesson()
	if goal:   # the notice with the same words goes meanwhile (_step_goal)
		y += _core_chip(Vector2(Clarity.under_globe_x, y), Objectives.WIN, Color.WHITE, false)
		goal_drawn.append(Objectives.WIN)
	var own := int(_me().get("team", -1))
	if rules.out.has(own) and rules.winner == -2 and not (watch and arena.controller.watched() == null):
		core_drawn.append(CoreWords.out_line(rules.teams, rules.out))
		y += _core_chip(Vector2(Clarity.under_globe_x, y), core_drawn[-1], Clarity.glow(own), true, own)
	for t in known_cores:
		var c: Dictionary = known_cores[t]
		var tn: String = Clarity.TEAM_NAMES[int(t) % 4] if int(t) != team or watch else "YOUR"
		var txt := ""
		match str(c.state):
			"home":
				if int(t) == team and Clarity.informed and not watch:
					txt = "YOUR CORE is safe in its vault"
			"dropped":
				txt = "%s CORE is loose in %s" % [tn, galaxy.system(Galaxy.core_system(galaxy, c)).name]
			"carried":
				var cs = arena.ships.get(c.carrier)
				var aboard: String = "" if cs == null else "your ship" if not watch and (cs == _my_ship() or cs.ship_id == _me().get("own", 0)) else "the " + cs.mark_name()
				if cs and int(t) == team and cs.team == team:
					txt = "%s CORE is aboard %s: hidden from enemies, ship flies slower" % [tn, aboard]
				else:   # a ship's name helps your team to escort it (vision, 24 Dec)
					txt = "%s CORE aboard %s" % [tn, aboard] if cs and cs.team == team else "%s CORE carried by %s" % [tn, Clarity.TEAM_NAMES[cs.team % 4] if cs else "?"]
			"captured":
				txt = "%s CORE held by %s" % [tn, "your team" if int(c.holder) == team and not watch else Clarity.TEAM_NAMES[int(c.holder) % 4]]
			"on_foot":
				txt = _on_foot_line(int(t), team if not watch else -1, c)
			"vault", "hidden":
				# Told only once it is stolen or a deep survey sees it (G, 23 Dec).
				if goal and not rules.out.has(int(t)):
					txt = "%s CORE: not found yet" % tn
					if c.state == "vault" and rules.get("survey") and rules.survey.sees_core(team, int(t)):
						txt = "%s CORE: in its vault in %s" % [tn, galaxy.system(Galaxy.core_system(galaxy, c)).name]
			"broken":
				txt = "" if int(t) == own else "%s CORE broke" % tn   # your own: the line above says what it means
		if map_mode != 0 and c.state == "carried" and arena.ships.has(c.carrier) and arena.ships[c.carrier].team != int(t):
			txt += " · on every map"
		if c.state in ["dropped", "carried", "captured", "on_foot"] and c.holder >= 0 and not CoreWords.on_plate(int(t)):
			var clock := "   breaks in %d:%02d" % [int(c.countdown) / 60, int(c.countdown) % 60]
			txt = txt.replace("\n", clock + "\n") if "\n" in txt else txt + clock
		if txt != "":
			# A Core line is match news, not a caption: draw it on a dark plate
			# with a team-colour stripe so it reads over any planet or star.
			var parts := txt.split("\n")
			# Your own Core aboard, its vault in reach: the order first, then the facts (vision, 30 Dec).
			var back: bool = c.state == "carried" and int(t) == team and c.get("from", 0) != 0 and not c.get("left", false) \
				and arena.ships.has(c.from) and rules.can_walk_in(arena.ships.get(c.carrier), arena.ships[c.from])
			if back:
				y += _core_chip(Vector2(Clarity.under_globe_x, y), Keybinds.fmt("To put it back: hold {use} at the vault"), Clarity.glow(int(t)), true, int(t))
			for k in parts.size():
				y += _core_chip(Vector2(Clarity.under_globe_x, y), parts[k], Clarity.glow(int(t)), not back and not c.state in ["home", "vault", "hidden"], int(t) if k == 0 and not back else -1)
			core_drawn.append(txt)
			if goal:
				goal_drawn.append(txt)
	# Deep survey: charge and result, on the same plates as the Core news.
	if rules.get("survey") and not watch:
		var said: String = arena.controller.notice_now() if arena.controller and arena.controller.has_method("notice_now") else ""
		for l in rules.survey.lines_for(team, map_mode != 0):
			if l[2] != "" and said.begins_with(l[2]):
				continue   # the big notice says it now; this line takes over after it (vision)
			y += _core_chip(Vector2(Clarity.under_globe_x, y), l[0], Clarity.glow(int(l[1])), true, int(l[1]))
	# Inside a meteor field: body_warn's "where you are" plate says so (clarity).
	# NEXT: only while a Core is out of its vault (G: no goal panel otherwise).
	var nxt := _next_step(team) if not watch else ""
	next_drawn = nxt
	if arena.get("tutorial") and not arena.tutorial.free_play:
		nxt = ""   # Flight School says what to do; the match's NEXT line waits
	if nxt != "":
		# Wrapped to the screen edge (walking puts this column top right).
		var room := _under_globe_room()
		var line_t := ""
		for w in ("NEXT: " + nxt).split(" "):
			var trial: String = (line_t + " " + w).strip_edges()
			if line_t != "" and _font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > room:
				_text_l(Vector2(Clarity.under_globe_x, y), line_t, 14, Clarity.ACT)
				Clarity.add_block(Rect2(global_position + Vector2(Clarity.under_globe_x - 2.0, y - 15.0), Vector2(_font.get_string_size(line_t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 4.0, 19.0)))
				y += 18
				line_t = w
			else:
				line_t = trial
		_text_l(Vector2(Clarity.under_globe_x, y), line_t, 14, Clarity.ACT)
		Clarity.add_block(Rect2(global_position + Vector2(Clarity.under_globe_x - 2.0, y - 15.0), Vector2(_font.get_string_size(line_t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 4.0, 19.0)))
		y += 18
	Clarity.under_globe_next = y + 4.0
	if not watch:
		_draw_dark(vs, y + 10.0)
	# Jump hint for the pilot.
	var me := _me()
	var s := _my_ship()
	if s and me.get("seat", "") == "helm" and not ("jump_charge" in s):
		var hint := ""
		var charge: float = galaxy.jump_left.get(s.ship_id, -1.0)
		if charge >= 0.0:
			hint = "JUMP CHARGING  %.0f s" % charge
		else:
			var nj: Array = galaxy.nearest_jump(s.global_position, galaxy.ship_system(s))
			if nj[0] >= 0 and nj[1] <= Galaxy.JUMP_RANGE:
				hint = "%s: jump to %s" % [Keybinds.label("jump").to_upper(), galaxy.system(nj[0]).name]
			elif nj[0] >= 0 and nj[1] < 2500.0:
				hint = "Jump point to %s: %s" % [galaxy.system(nj[0]).name, _far(nj[1])]
		if hint != "":
			_text_c(Vector2(vs.x * 0.5, vs.y - 150), hint, 18, Color("9fd8ff"))
			var hw := _font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			Clarity.add_block(Rect2(vs.x * 0.5 - hw * 0.5, vs.y - 170, hw, 26))


func _cx(vs: Vector2) -> float:
	return vs.x * 0.30


## Map labels (system map): each takes the first free place beside its
## thing (right, left, under, over) so names never lie across each other;
## the faint ring distances come last and only where nothing else stands.
var _ml_used: Array[Rect2] = []
var _ml_marks: Array[Rect2] = []   # the marks alone, before any name lies on the map
var _ml_rings: Array = []


var _ml_q: Array = []
var _ml_first := 0            # how many at the front of the queue are gate names
var _ml_band: Array = []      # a rock belt as drawn: [cells, belt kinds, corner, cell size]
var _ml_frame := Rect2()      # names stay inside the map; no size = anywhere
var _ml_log: Array = []       # [words, room taken, px² on a belt or -1 = may lie there] of this frame, for the guard
var _ml_rings_at: Array = []  # gate rings and the YOU mark of this frame, for the guard
var _ml_beam_at: Array = []   # beam lines of this frame, for the guard
var map_only: Array = []      # [screen size, system(, where YOU are)]: only this map (guard)


## Labels wait until every marker of the map is drawn (and known as taken),
## then take their places: a name never lies on a marker either.
func _ml(anchor: Vector2, off: float, t: String, size: int, col: Color, must := true, low := false) -> void:
	_ml_q.append([anchor, off, t, size, col, must, low])


## A gate's name goes first: it is where you steer, so it keeps the place by
## its ring and every other name steps round it (vision, 23 Dec).
func _ml_gate(anchor: Vector2, off: float, t: String, size: int, col: Color) -> void:
	_ml_q.insert(_ml_first, [anchor, off, t, size, col, true, false])
	_ml_first += 1


## Who gives way where the map is full (specs/map-names-plan.md, vision 28 Dec):
## gates, then bases and ships (they stand before the names go down), then what kills
## or hurts, then what you can fetch, then what a region is. The last two stay away
## when no place breathes; their marks stand and answer when they are pointed at.
const HURTS := 3
const FETCH := 4
const REGION := 5
const CALM_KINDS := ["world_tail", "nebula_emission", "nebula_dark", "nebula_ion", "soot", "dust", "dark_knot", "boson_cloud", "belt", "rings", "lagrange", "rogue_planet"]
const FETCH_KINDS := ["derelict", "dyson_plates", "giant_asteroid"]
const TWICE := 60.0        # px: the same word nearer than this stands once
const BREATH := [3.0, 2.0] # px of air round a name's box, sideways and up (its box has 2 px of its own: 7 px between two words)
var _ml_rank := {"PIRATE NEST": FETCH, "EXCHANGE": FETCH, "SHADE": HURTS, "CACHE": FETCH, StrangeField.NAME: FETCH, "DERELICT": FETCH, "ABANDONED SHIP": FETCH, LandingSites.WORD: FETCH, "OPENING · turns": FETCH}
const CHAIN_WORD := "CHAIN OF WORLDS"
var _ml_alts := {}         # a region's word -> other parts of it where the word may lie
var _ml_names: Array[Rect2] = []
var _ml_away: Array = []   # [words, anchor, rank]: named only when pointed at

static func rank_of_kind(kind: String) -> int:
	return REGION if kind in CALM_KINDS else FETCH if kind in FETCH_KINDS else HURTS


func _ml_flush() -> void:
	_ml_marks = _ml_used.duplicate()
	var order: Array = []
	for k in _ml_q.size():
		var e: Array = _ml_q[k]
		var rank: int = 1 if k < _ml_first else int(_ml_rank.get(e[2], HURTS))
		# The nearer to you first, in steps, so nobody changes places as you fly.
		var far: float = 0.0 if e.size() > 7 or _you_at == Vector2.INF else floorf((e[0] as Vector2).distance_to(_you_at) / 40.0) + 1.0
		order.append([rank, far, k])
	order.sort()
	for o: Array in order:
		var e: Array = _ml_q[o[2]]
		var rank: int = o[0]
		if rank >= HURTS and _ml_log.any(func(l: Array) -> bool: return l[0] == e[2] and (l[3] as Vector2).distance_to(e[0]) < TWICE):
			continue
		if e.size() > 7:
			var c := _beam_spot(e[7], e[2], e[8])
			if c != Vector2.INF:
				_ml_log.append([e[2], _ml_used[-1], -1.0, e[0], rank])
				_ml_names.append(_ml_used[-1])
				_text_l(c, e[2], e[3], e[4])
				continue
		# A gate's name may cross a belt (it stays by its ring), and a region's
		# own word lies on it (off < 0); every other name keeps off.
		var said := false
		for at: Vector2 in [e[0]] + (_ml_alts.get(e[2], []) if float(e[1]) < 0.0 or e[2] == CHAIN_WORD else []):
			said = _ml_place(at, e[1], e[2], e[3], e[4], e[5], rank > 1 and float(e[1]) >= 0.0, e[6], rank)
			if said:
				break
		if not said:
			_ml_away.append([e[2], e[0], rank])
	_ml_q.clear()
	_ml_first = 0


func _ml_place(anchor: Vector2, off: float, t: String, size: int, col: Color, must := true, off_belt := false, low := false, rank := 2) -> bool:
	var c := _ml_spot(anchor, off, t, size, must, off_belt, low, rank)
	if c == Vector2.INF:
		return false
	_ml_log.append([t, _ml_used[-1], _on_belt(_ml_used[-1]) if off_belt else -1.0, anchor, rank])
	_ml_names.append(_ml_used[-1])
	# Its ring breaks where the word stands: the next dash read as a letter ("SUNS SWING HERE!", 29 Dec).
	if t == binary_word(false) or t == binary_word(true):
		draw_rect(_ml_used[-1].grow_individual(7.0, 0.0, 7.0, 0.0), Color(0.08, 0.08, 0.09))
	# A dark edge, so that no cloud's outline runs into the letters.
	draw_string_outline(_font, c, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0.02, 0.03, 0.06, 0.9))
	_text_l(c, t, size, col)
	# A word that found its room only a step away is tied to its mark, or it
	# names whatever lies beside it (LANDING SITE stood over an ore rock).
	var box: Rect2 = _ml_used[-1]
	var near := anchor.clamp(box.position, box.end)
	var gap := anchor.distance_to(near)
	if off >= 0.0 and gap > off + 14.0:
		var from := anchor + (near - anchor) * ((off + 2.0) / gap)
		draw_line(from, near, Color(col, col.a * 0.7), 1.0)
		for k in ceili(from.distance_to(near) / 6.0):   # and no later name across the line
			_ml_used.append(Rect2(from.move_toward(near, k * 6.0) - Vector2(2, 2), Vector2(4, 4)))
	return true


## Has this name's box air round it: from every other name, and from every mark but its own?
func _ml_breathes(r: Rect2, anchor: Vector2) -> bool:
	var air := r.grow_individual(BREATH[0], BREATH[1], BREATH[0], BREATH[1])
	return not _ml_names.any(func(u: Rect2) -> bool: return u.intersects(air)) \
		and not _ml_used.any(func(u: Rect2) -> bool: return u.intersects(air) and not u.grow(4.0).has_point(anchor))


## How much of r (px²) lies on a rock belt as the map draws it.
func _on_belt(r: Rect2) -> float:
	if _ml_band.is_empty():
		return 0.0
	var m: PackedInt32Array = _ml_band[0]
	var step: float = _ml_band[3]
	var sum := 0.0
	var a: Vector2 = (r.position - _ml_band[2]) / step
	var b: Vector2 = (r.end - _ml_band[2]) / step
	for iz in range(maxi(0, floori(a.y)), mini(CLOUD_MAP_GRID, ceili(b.y))):
		for ix in range(maxi(0, floori(a.x)), mini(CLOUD_MAP_GRID, ceili(b.x))):
			if m[iz * CLOUD_MAP_GRID + ix] in _ml_band[1]:
				sum += r.intersection(Rect2(_ml_band[2] + Vector2(ix, iz) * step, Vector2(step, step))).get_area()
	return sum


## Where a map word goes (and takes its room): the first free place round its
## anchor and inside the map, else INF, or for a `must` word a step farther
## out, then the place that covers least.
func _ml_spot(anchor: Vector2, off: float, t: String, size: int, must: bool, off_belt := false, low := false, rank := 2) -> Vector2:
	var may_go := rank >= FETCH   # it stays away rather than crowd: a place that breathes near its mark, or none
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	# low: a ring's word goes under it first, where it reads as the ring's own
	# (beside it ION STORM lay on a nebula, under that one's name).
	var cands: Array = [anchor + Vector2(-w * 0.5, off + size), anchor + Vector2(-w * 0.5, -off - 2.0)] if low else []
	for far in ([0.0, size + 4.0, 2.0 * size + 8.0, 3.0 * size + 12.0, 4.0 * size + 16.0].slice(0, 3 if may_go else 5) if must else [0.0]):
		var o: float = off + far
		cands.append_array([anchor + Vector2(o, 4), anchor + Vector2(-o - w, 4), anchor + Vector2(-w * 0.5, o + size), anchor + Vector2(-w * 0.5, -o - 2.0),
			anchor + Vector2(off, 4 + size + 2 + far), anchor + Vector2(off, 4 - size - 2 - far), anchor + Vector2(-off - w, 4 + size + 2 + far), anchor + Vector2(-off - w, 4 - size - 2 - far),
			anchor + Vector2(-w * 0.75, o + size), anchor + Vector2(-w * 0.25, o + size), anchor + Vector2(-w * 0.75, -o - 2.0), anchor + Vector2(-w * 0.25, -o - 2.0)])
	# Then all the way round, nearest first: between those places there may be
	# a free one (a rogue planet's name at the rim shaved a belt by 5 px²).
	for step in ((3 if may_go else 10) if must else 0):
		for k in 24 if step < 6 else 48:   # the far ones denser: a name shaved a belt by 14 px² (24 Dec)
			var d := Vector2.from_angle(TAU * k / 24.0)
			var half := Vector2(w * 0.5 + 2.0, size * 0.5 + 1.5)
			var out: float = off + step * (size + 4.0) + minf(half.x / maxf(absf(d.x), 0.001), half.y / maxf(absf(d.y), 0.001))
			var c := anchor + d * out + Vector2(-w * 0.5, size * 0.5 - 1.5)
			if _ml_frame.has_area():   # at the map's rim: slid back inside
				c.x = clampf(c.x, _ml_frame.position.x + 2.0, maxf(_ml_frame.position.x + 2.0, _ml_frame.end.x - w - 2.0))
				c.y = clampf(c.y, _ml_frame.position.y + size, _ml_frame.end.y - 3.0)
			cands.append(c)
	var best := Vector2.INF
	var least := INF
	var tight := Vector2.INF    # free, but with no air round it
	var beside := Vector2.INF   # free, but nearer to another mark than to its own: the least so wins
	var most := INF
	for c: Vector2 in cands:
		var r := Rect2(c.x - 2.0, c.y - size, w + 4.0, size + 3.0)
		var bad := 0.0
		if _ml_frame.has_area():
			bad += r.get_area() - r.intersection(_ml_frame).get_area()
		for u in _ml_used:
			if u.intersects(r):
				bad += maxf(u.intersection(r).get_area(), 0.1)
		if off_belt:
			bad += _on_belt(r) * 0.2   # with no free place, rather on a belt than on a name
		if bad < 0.05:
			var amiss := _names_other(r, anchor, off) if must and off >= 0.0 else 0.0
			if amiss > 0.0:
				if amiss < most:
					most = amiss
					beside = c
				continue
			if not _ml_breathes(r, anchor):
				if tight == Vector2.INF:
					tight = c
				continue
			_ml_used.append(r)
			return c
		if bad < least:
			least = bad
			best = c
	if may_go:
		return Vector2.INF
	if tight != Vector2.INF:
		best = tight
	elif beside != Vector2.INF:
		best = beside
	if must or tight != Vector2.INF:
		_ml_used.append(Rect2(best.x - 2.0, best.y - size, w + 4.0, size + 3.0))
		return best
	return Vector2.INF


## A word a step away from its mark that lies nearer to another one reads as
## that one's name (LANDING SITE over an ore rock: vision, 24 Dec).
## 0 = nothing amiss, else by how many px another one is nearer (and 60 for a
## line through a name or a mark).
func _names_other(r: Rect2, anchor: Vector2, off: float) -> float:
	var gap := anchor.distance_to(anchor.clamp(r.position, r.end))
	if gap <= off + 14.0:
		return 0.0
	var other := INF
	for u in _ml_marks:
		var c := u.get_center()
		if not u.grow(4.0).has_point(anchor):
			other = minf(other, c.distance_to(c.clamp(r.position, r.end)))
	# Its line would run through another name: as good as nameless.
	var near := anchor.clamp(r.position, r.end)
	var hit := 0.0
	for k in ceili((gap - off) / 5.0):
		var q := near.move_toward(anchor, k * 5.0 + 2.0)
		if _ml_used.any(func(u: Rect2) -> bool: return u.has_point(q) and not u.grow(4.0).has_point(anchor)):
			hit = 60.0
	return maxf(0.0, gap - other) + hit


func _text_l(p: Vector2, t: String, size: int, col: Color) -> void:
	draw_string(_font, p + Vector2(1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.7))
	draw_string(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## Core status as a plate: dark backing, team stripe, larger text when the
## Core is out of a vault. Returns the height used.
## Room for the lines under the globe: up to the screen's edge, or up to an
## open map (it covers the middle; words must not run behind it).
func _under_globe_room() -> float:
	var vs := get_viewport_rect().size
	var right := vs.x
	var map_left := map_left_edge(vs)
	if map_mode != 0 and Clarity.under_globe_x < map_left:
		right = map_left
	# Nor over a target picture, which grows with Tab.
	for win: Rect2 in _windows():
		if win.position.x > global_position.x + Clarity.under_globe_x + 200.0 and not Clarity.walking:
			right = minf(right, win.position.x - global_position.x)
	return right - Clarity.under_globe_x - 14.0


## The target windows, the one of a gun seat too, which is no card (28 Dec: with
## TAB at a gun the line on how to win ran across it, and the compass under it).
func _windows() -> Array[Rect2]:
	var out: Array[Rect2] = Clarity.card_windows.duplicate()
	var seat_win: Control = arena.controller._target_view if arena.controller != null else null
	if seat_win != null and seat_win.is_visible_in_tree() and seat_win.modulate.a > 0.05:
		out.append(seat_win.get_global_rect())
	return out


## Where an open map (system or galaxy) begins on a screen this big.
static func map_left_edge(vs: Vector2) -> float:
	return vs.x * 0.5 - minf(vs.x, vs.y) * 0.41 - 8.0


var next_drawn := ""         # guard: the NEXT line of this frame
var core_drawn: Array = []   # guard: the Core lines of this frame
var goal_drawn: Array = []   # guard: the goal and the Core lines Tab showed last
var chips_now: Array[String] = []   # guard: the plates under the globe in this frame


## A long line stands on two or three, all of it or none: split first and asked
## line by line, "is then out." stood alone beside INCOMING (controls, 28 Dec).
## `team`: its shape stands at the left in place of the stripe.
func _core_chip(p: Vector2, t: String, col: Color, loud: bool, team := -1) -> float:
	var tm := TeamSign.SIDE if not TeamSign.points(team).is_empty() else 0.0
	var fs := 16 if loud else 14
	var rows: Array[Rect2] = []   # the plates, in my own places
	var lines := _chip_lines(t, _under_globe_room() - 12.0, tm, fs)
	var top := p.y - float(fs) - 2.0
	var y := top
	for k in lines.size():
		var side := tm if k == 0 else 0.0   # the team's sign stands on the first
		var h := maxf(float(fs) + 10.0, side)
		rows.append(Rect2(p.x - 6.0, y, _font.get_string_size(lines[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 18.0 + side, h))
		y += h
	var under := 0.0
	if rows.any(_on_incoming):
		if not loud:
			return 0.0
		under = maxf(Clarity.incoming_keep.end.y, Clarity.incoming_now.end.y) + 8.0 - global_position.y - top
	for k in rows.size():
		var r := Rect2(rows[k].position + Vector2(0, under), rows[k].size)
		var side := tm if k == 0 else 0.0
		draw_rect(r, Color(0.02, 0.03, 0.06, 0.78))
		if side > 0.0:
			TeamSign.draw(self, r.position + Vector2.ONE * tm * 0.5, TeamSign.LEAST, team)
		else:
			draw_rect(Rect2(r.position, Vector2(4.0, r.size.y)), col)
		# A HUD block: world labels step clear of the news (QA r16: DUST CLOUD
		# touched "BLUE CORE is loose").
		var block := Rect2(global_position + r.position, r.size)
		Clarity.add_block(block)
		var now := Engine.get_process_frames()
		Clarity.core_line_rect = Clarity.core_line_rect.merge(block) if Clarity.core_line_frame == now else block
		Clarity.core_line_frame = now
		_text_l(Vector2(p.x + 4.0 + side, r.position.y + float(fs) + 4.0), lines[k], fs, col.lerp(Color.WHITE, 0.45) if loud else col)
		chips_now.append(lines[k])
	return under + y - top + 4.0


## The line as it stands in `room` px, `first` px less on the first one. At its
## colon if that does it: no last word alone on a line.
func _chip_lines(t: String, room: float, first: float, fs: int) -> Array[String]:
	var wide := func(w: String) -> float: return _font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var out: Array[String] = []
	var left := room - first
	while wide.call(t) > left:
		var cut := t.find(": ") + 1
		if cut <= 0 or wide.call(t.left(cut)) > left or wide.call(t.substr(cut + 1)) > left:
			cut = t.find(" ")
			while cut > 0 and t.find(" ", cut + 1) > 0 and wide.call(t.left(t.find(" ", cut + 1))) <= left:
				cut = t.find(" ", cut + 1)
		if cut <= 0:
			break   # one long word
		out.append(t.left(cut))
		t = t.substr(cut + 1)
		left = room
	out.append(t)
	return out


## The clock of a team with no ship and no power, centre top. The dead crew
## sees it too: they are the ones who can act.
func _draw_dark(vs: Vector2, y: float) -> void:
	var d: Array = arena.match_rules.dark_lines(_my_team())
	if d.is_empty():
		return
	var w := maxf(_font.get_string_size(d[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x, _font.get_string_size(d[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x) + 28.0
	var box := Rect2(vs.x * 0.5 - w * 0.5, y - 24.0, w, 56.0)
	draw_rect(box, Color(0.02, 0.03, 0.06, 0.85))
	draw_rect(Rect2(box.position, Vector2(4.0, box.size.y)), Clarity.glow(_my_team()))
	_text_c(Vector2(vs.x * 0.5, y), d[0], 20, Color(1, 0.8, 0.6))
	_text_c(Vector2(vs.x * 0.5, y + 22.0), d[1], 16, Color(0.9, 0.93, 1.0))
	Clarity.add_block(Rect2(global_position + box.position, box.size))


## Centred on p. `way`: a place with its distance, which stands in white.
func _text_c(p: Vector2, t: String, size: int, col: Color, way := false) -> void:
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if way:
		Clarity.name_dist(self, _font, p - Vector2(w * 0.5, 0), t, col, size, 3, 0.7)
		return
	draw_string(_font, p + Vector2(-w * 0.5 + 1, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.7))
	draw_string(_font, p - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


# --- System map ------------------------------------------------------------------

func _draw_system_map(vs: Vector2, sys_id: int, area := Rect2()) -> void:
	var team := _my_team()
	var sys: Dictionary = galaxy.system(sys_id)
	_ml_used.clear()
	_ml_rings.clear()
	_ml_q.clear()
	_ml_first = 0
	_ml_log.clear()
	_ml_names.clear()
	_ml_away.clear()
	_ml_alts.clear()
	_ml_rings_at.clear()
	_ml_band.clear()
	_ml_beam_at.clear()
	_you_at = Vector2.INF
	note_marks.clear()
	_region_notes.clear()
	_sweeps.clear()
	_you_box = Rect2()
	_note_sys = sys_id
	var size := minf(vs.x, vs.y) * 0.82
	var centre := vs * 0.5 + Vector2(0, 20)
	if area.size.x > 0.0:
		size = minf(area.size.x - 40.0, area.size.y - 120.0)
		centre = area.get_center() + Vector2(0, 30)
	var R: float = Gen.radius_of(sys)
	var scale := size * 0.5 / (R * 1.08)
	draw_rect(Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 30), Vector2(size + 16, size + 46)), Color(0.02, 0.03, 0.06, 1.0 if area.size.x <= 0.0 else 0.97))   # no words shine through a map
	if area.size.x <= 0.0 and map_only.is_empty():
		_map_sky(Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 0), Vector2(size + 16, size)))
	PageWarn.page(Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 30), Vector2(size + 16, size + 46)), PageWarn.top(vs))
	var title := "%s · %s   SYSTEM MAP" % [sys.name, galaxy.type_name(sys_id, team)]
	if area.size.x > 0.0:
		title = "NO CONTACTS IN SENSOR RANGE   ·   %s · %s" % [sys.name, galaxy.type_name(sys_id, team)]
	# Small windows: the store panel reaches under a 16 px title's first letters.
	_text_c(centre + Vector2(0, -size * 0.5 - 10), title, 16 if vs.x >= 1500.0 else 14, Color(0.85, 0.9, 1.0))
	_ml_frame = Rect2(centre - Vector2(size, size) * 0.5 - Vector2(6, 6), Vector2(size + 12, size + 20))
	var to_map := func(local: Vector3) -> Vector2:
		return centre + Vector2(local.x, local.z) * scale
	# Range rings (with clarity, vision 18 Dec): at most six, on a round
	# step; no label per ring, one legend in the frame's corner.
	var ring_step := 5000.0
	for st: float in [5000.0, 10000.0, 20000.0, 25000.0, 50000.0, 100000.0, 200000.0, 500000.0]:
		ring_step = st
		if R / st <= 6.0:
			break
	var ring := ring_step
	while ring < R * 1.01:
		draw_arc(centre, ring * scale, 0, TAU, 64, Color(0.45, 0.6, 1.0, 0.12), 1.0)
		ring += ring_step
	var frame := Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 30), Vector2(size + 16, size + 46))
	if area.size.x <= 0.0:
		_text_l(Vector2(frame.position.x + 10.0, frame.end.y - 8.0), "rings %d km apart" % int(ring_step / 1000.0), 12, Color(0.6, 0.7, 0.95, 0.8))
		var mw := _font.get_string_size("M: galaxy map", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		_text_l(Vector2(frame.end.x - 10.0 - mw, frame.end.y - 8.0), "M: galaxy map", 12, Color(0.6, 0.7, 0.95, 0.8))
		_ml_used.append(Rect2(frame.position.x, frame.end.y - 24.0, 150.0, 24.0))
		_ml_used.append(Rect2(frame.end.x - mw - 20.0, frame.end.y - 24.0, mw + 20.0, 24.0))
	for d in [["N", Vector2(0, -1)], ["E", Vector2(1, 0)], ["S", Vector2(0, 1)], ["W", Vector2(-1, 0)]]:
		_text_c(centre + d[1] * (R * 1.04 * scale) + Vector2(0, 6), d[0], 16, Color(0.6, 0.75, 1.0))
		_ml_used.append(Rect2(centre + d[1] * (R * 1.04 * scale) + Vector2(-10, -10), Vector2(20, 20)))
	var known: bool = galaxy.is_known(team, sys_id)
	var t: Dictionary = Gen.TYPES[sys.type]
	var now: float = rules.clock if rules else 0.0
	# The middle and its danger rings: shape and words, never colour alone.
	var ph = galaxy.get("phenomena")
	var centres: Array = ph.stars(sys) if ph else []
	if centres.is_empty() and Gen.star_of(sys).kind != "none":
		centres = [[sys.offset, Gen.star_of(sys)]]
	for sp in centres:
		var st: Dictionary = sp[1]
		var c: Vector2 = to_map.call(sp[0] - sys.offset)
		if st.heat > st.kill and st.kind != "gas":
			# The heat band at its true size, filled like the cloud regions
			# (vision: a hazard reads on the map as plainly as the dust).
			draw_circle(c, st.heat * scale, Color(t.star, 0.22))
			draw_arc(c, st.heat * scale, 0, TAU, 64, Color(t.star, 0.85), 1.5, true)
		if st.kind == "hole":
			draw_arc(c, maxf(3.0, st.kill * scale), 0, TAU, 32, Color(0.95, 0.95, 1.0, 0.8), 1.5)
			draw_circle(c, maxf(3.0, st.r * scale), Color.BLACK)
		else:
			draw_circle(c, maxf(4.0, st.kill * scale), Color(t.star, 0.35))
			draw_circle(c, maxf(3.0, st.r * scale), t.star)
		# Map words keep off the star discs (SUNS SWING HERE sat on a sun).
		var dr: float = maxf(4.0, st.kill * scale) + 2.0
		_ml_used.append(Rect2(c - Vector2(dr, dr), Vector2(dr, dr) * 2.0))
	if centres.size() > 1 and str(sys.type) != "wide_binary" and Gen.star_reach(sys) * scale > 24.0:   # a tight pair reads as one star
		# Two suns swing round each other: the whole ring they sweep is the
		# hazard the routes keep out of (drawn = measured, vision).
		var sr := Gen.star_reach(sys) * scale
		draw_circle(centre, sr, Color(t.star, 0.12))
		for k in 48:
			if k % 2 == 0:
				draw_arc(centre, sr, TAU * k / 48.0, TAU * (k + 1) / 48.0, 4, Color(t.star, 0.85), 1.5, true)
		# Words with a pilot meaning (vision): two holes turning drag their
		# pull round, so the safe side keeps moving.
		var holes := centres.all(func(cp): return str((cp[1] as Dictionary).get("kind", "")) == "hole")
		_ml(centre + Vector2(0, sr * 0.7), 4.0, binary_word(holes), 12, Color(t.star, 0.85))
		_region_notes[binary_word(holes)] = SystemTypes.PLACES["holes" if holes else "suns"].line
	if Gen.GIANT_RAD.has(str(sys.type)):
		# A blue giant's radiation zone at its true size (the region).
		var rz := Gen.giant_zone(sys) * scale
		draw_circle(centre, rz, Color(0.55, 0.75, 1.0, 0.16))
		for k in 64:
			if k % 2 == 0:
				draw_arc(centre, rz, TAU * k / 64.0, TAU * (k + 1) / 64.0, 4, Color(0.6, 0.8, 1.0, 0.9), 1.5, true)
		_ml(centre + Vector2(0, rz * 0.6), 4.0, PhenomenaArt.RAD_ZONE_NAME, 12, Color(0.7, 0.85, 1.0, 0.9))
	if Gen.strange_wind(sys) > 0.0:
		var wz := Gen.strange_wind(sys) * scale
		draw_circle(centre, wz, Color(1.0, 0.5, 0.75, 0.12))
		for k in 64:
			if k % 2 == 0:
				draw_arc(centre, wz, TAU * k / 64.0, TAU * (k + 1) / 64.0, 4, Color(1.0, 0.62, 0.8, 0.9), 1.5, true)
		_ml(centre, wz + 2.0, PhenomenaArt.STRANGE_WIND_NAME, 12, Color(1.0, 0.75, 0.87, 0.95), true, true)
	if ph and ph.star_turned(sys):   # everywhere, so its name stands at the rim
		draw_circle(centre, R * scale, Color(1.0, 0.5, 0.75, 0.12))
		_ml(centre, R * scale + 2.0, PhenomenaArt.STRANGE_WIND_NAME, 12, Color(1.0, 0.75, 0.87, 0.95), true, true)
	if Gen.star_of(sys).heat > 0.0:
		var st0 := Gen.star_of(sys)
		_ml(centre, st0.heat * scale + 4, "HEAT" if st0.kind != "hole" else "DISC", 12, Color(t.star, 0.8))
	_draw_sweeps(sys, to_map, centre, R * scale, ph)
	if true:   # worlds and phenomena are visible from the start (G); pockets need scouting
		for p in sys.planets:
			if p.size() >= 5 and Gen.planet_consumed(p, now):
				continue
			var pc: Vector2 = to_map.call(Gen.planet_pos(p, now))
			var solid: bool = SystemTypes.PLANETS[p[3]].get("solid", true)
			draw_circle(pc, maxf(3.0, p[1] * scale), Color(0.45, 0.45, 0.5, 0.6) if solid else Color(0.6, 0.5, 0.35, 0.35))
			if not solid:
				draw_arc(pc, maxf(3.0, p[1] * scale), 0, TAU, 24, Color(0.8, 0.65, 0.4, 0.7), 1.0)
		_draw_features(sys, to_map, scale, now, known)
	if known:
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
			_ml(c, rr + 4, "METEOR FIELD", 12, mc)
			_region_notes["METEOR FIELD"] = SystemTypes.feature_note("meteor_field")
			if rr < 60.0:
				_note(c, "METEOR FIELD", SystemTypes.feature_note("meteor_field"), mc)
			if rr < 60.0:   # a small field is a mark: no name runs into it
				_ml_used.append(Rect2(c - Vector2(rr + 4, rr + 4), Vector2(rr + 4, rr + 4) * 2.0))
		if sys.has("tangle"):
			# Hollows only: where throats lead cannot be drawn on a flat map.
			for h in sys.tangle.hollows:
				var hc: Vector2 = to_map.call(h.pos)
				draw_circle(hc, float(h.r) * scale, Color(Galaxy.tangle_tint(h), 0.35))
				draw_arc(hc, float(h.r) * scale, 0, TAU, 32, Color(0.85, 0.8, 0.6, 0.5), 1.0)
			_text_c(centre + Vector2(0, size * 0.5 - 6), "Tangled space: the hollows do not touch. Follow the gold beacons.", 13, Color("f0c060"))
		var low := _draw_pockets(sys, to_map)
		if low != "":
			_text_c(centre + Vector2(0, size * 0.5 + 14.0), low, 14, Color("e8c070"))
		for n: Array in galaxy.nests_known(team, sys_id):   # as your team last saw them
			var np: Vector2 = to_map.call((n[1] as Vector3) - (sys.offset as Vector3))
			skull(self, np, 9.0)
			_ml_used.append(Rect2(np - Vector2(10, 10), Vector2(20, 20)))
			_ml(np, 9, "PIRATE NEST", 12, Clarity.NPC_GLOW)
			# Scouted by your home's help: a nest stands there, nothing more. What
			# it holds is known once somebody of yours was there (vision, 25 Dec).
			if n.size() < 3:
				note_marks.append([np, "PIRATE NEST", "not visited: what it holds is unknown", Clarity.NPC_GLOW])
			else:
				note_marks.append([np, "PIRATE NEST", Pir.nest_words(n), Clarity.NPC_GLOW])
		if sys.get("merchant", false) and sys.has("station"):
			draw_circle(to_map.call(sys.station), 6.0, Color("d8d4c8"))
			_ml_used.append(Rect2(to_map.call(sys.station) - Vector2(6, 6), Vector2(12, 12)))   # no name under the dot
			_ml(to_map.call(sys.station), 9, "EXCHANGE", 12, Color("d8d4c8"))
			var shop: Array = galaxy.shop_known(team, sys_id)
			_note(to_map.call(sys.station), "EXCHANGE" if shop.is_empty() else str(shop[0]).to_upper(), shop_words(shop), Color("d8d4c8"), false)
		_draw_finds(sys_id, to_map)
		_draw_sites(sys, to_map)
	else:
		# What a crew knows from afar (vision 19 Dec): the star, its heat, the
		# worlds, the big regions and the gates. Fields, nests, traders, the
		# Outpost and small or unusual things wait for a visit. The line sits
		# at the frame's foot, never over the star or a word.
		var ul := "NOT SCOUTED: visit or scan for ore, nests, traders, finds"
		# Same row as the footer (rings / M: galaxy map), between them; the S
		# letter sits just above it.
		var uy := frame.end.y - 8.0
		_text_c(Vector2(centre.x, uy), ul, 12, Color(0.8, 0.82, 0.9))
		var uw := _font.get_string_size(ul, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		_ml_used.append(Rect2(centre.x - uw * 0.5 - 4.0, uy - 16.0, uw + 8.0, 22.0))
	if known and map_mode == 1:   # how to point
		var pl := "hold TAB and point at a mark for its notes"
		var plw := _font.get_string_size(pl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var plr := Rect2(centre.x - plw * 0.5 - 4.0, frame.end.y - 22.0, plw + 8.0, 20.0)
		draw_rect(plr, Color(0.02, 0.03, 0.06))   # no cloud's edge through the words
		_text_c(Vector2(centre.x, frame.end.y - 8.0), pl, 12, Color(0.75, 0.82, 1.0))
		_ml_used.append(plr)
	_draw_survey_on(sys_id, team, to_map, scale)
	if area.size.x <= 0.0:
		if ShadeWay.active and ShadeWay.sys_id == sys_id:
			if ShadeWay.arrow:   # where to hide from the blast: ring and name, no line
				var sp2: Vector2 = to_map.call(ShadeWay.goal - (sys.offset as Vector3))
				draw_arc(sp2, 7.0, 0, TAU, 20, Color(0, 0, 0, 0.8), 4.0)
				draw_arc(sp2, 7.0, 0, TAU, 20, ClearWay.COL, 2.0)
				_ml(sp2, 10.0, "SHADE", 12, ClearWay.COL)
				_region_notes["SHADE"] = SystemTypes.PLACES.shade.line
		else:
			_draw_clear_way(sys_id, sys, to_map, scale, frame, centres)
	_draw_post_rings(sys_id, team, to_map, scale, frame)
	_draw_ships_on(sys_id, team, to_map, scale)
	if arena.ships.values().any(func(s): return s.alive and s.team == team and galaxy.ship_system(s) == sys_id):
		_draw_void_marks(sys_id, team, to_map)
	_draw_cores_on(sys_id, team, to_map)
	for to in sys.links:
		var p: Vector2 = to_map.call(sys.jumps[to])
		draw_arc(p, 8.0, 0, TAU, 16, Color("9fd8ff"), 2.0)
		_ml_used.append(Rect2(p - Vector2(9, 9), Vector2(18, 18)))
		_ml_rings_at.append(Rect2(p - Vector2(8, 8), Vector2(16, 16)))
		_ml_gate(p, 11, "> %s" % galaxy.system(to).name, 12, Color("9fd8ff"))
		_note(p, "GATE TO %s" % str(galaxy.system(to).name).to_upper(), gate_words(sys, to, team), Color("9fd8ff"))
	if area.size.x <= 0.0 and galaxy.type_known(team, sys_id):
		_draw_info_card(sys_id, Vector2(centre.x + size * 0.5 + 24.0, centre.y - size * 0.5 - 30.0), vs)
	if map_only.size() > 2:
		_you_at = to_map.call(map_only[2])
	if _you_at != Vector2.INF:
		_you_mark(_you_at, 11.0, true)
	_draw_wrecks(sys_id, team, to_map)
	_ml_flush()
	if map_mode == 1:
		_note_names(sys_id, team, known)
		_note_plate(frame)


# --- Notes of the mark you point at (economy's plan, passed by vision 25 Dec) ----------
# Only for who points at them. No list and no other mark: nothing tells people
# where to go. Every mark has one (specs/map-notes-plan.md): gates and landing
# sites always, the rest once the team has scouted the system; a note says
# nothing the long card (CTRL) does not, and both take their words from
# SystemTypes and Galaxy's last_seen.

const Pir := preload("res://scripts/match/pirates.gd")
const NOTE_REACH := 16.0    # px round a mark that count as pointing at it
var note_marks: Array = []  # [[place on the screen, name, words, colour, lasting = no "as last seen", area of a printed name], ...]
var _region_notes := {}     # printed name -> its note: a region answers at its name only
var _you_box := Rect2()     # YOU and its ring: no plate lies on them
var system_marks: Array = []   # guard: [[place, system], ...] on the galaxy map
var card_of := -1           # guard: whose card stands beside it
var note_said := ""         # guard: the words on the plate, "" = none
const SAME_SPOT := 8.0
var note_names: Array = []  # guard: the names on the plate
var note_lines: Array = []   # every line on the plate
var note_old := false       # no ship of yours is there: the plate says so
var _note_sys := -1         # the system on the map
const AS_LAST_SEEN := "as last seen"
var note_box := Rect2()     # guard: where it stands


func _note(p: Vector2, name: String, words: String, col: Color, lasting := true, area := Rect2()) -> void:
	note_marks.append([p, name, words, col, lasting, area])


## The way through a gate: how far, and what the other side's own card says of it.
func gate_words(sys: Dictionary, to: int, team: int) -> String:
	if galaxy.is_lone_hole(to):
		return SystemTypes.LONE_HOLE_LINE
	var far := ""
	for l in galaxy.data.lanes:
		if (l[0] == sys.id and l[1] == to) or (l[1] == sys.id and l[0] == to):
			far = "%.1f ly" % l[2]
	if not galaxy.type_known(team, to):
		return far + ". What lies there is not known yet"
	return "%s. %s, hostility %d" % [far, galaxy.notes(to, team).type_name, _level_of(to, team)]


## shop = Galaxy.shop_known()
static func shop_words(shop: Array) -> String:
	if shop.is_empty():
		return "not visited: what it buys and sells is unknown"
	return "Pays well for %s, sells %s cheap. %s." % [Items.label(shop[1]), Items.label(shop[2]),
		"No contracts" if shop[3] == 0 else "%d contract%s" % [shop[3], "" if shop[3] == 1 else "s"]]


## Once every name has its place: a region answers at its printed name, and a
## mark's own name answers like the mark.
func _note_names(sys_id: int, team: int, known: bool) -> void:
	for h: Array in galaxy.notes(sys_id, team).get("hazards", []):   # what its star does, as the card has it
		var word: String = {"Heat band": "HEAT", "Accretion disc": "DISC", SystemTypes.EFFECTS.jets.name: SweepWarn.NAME.jet}.get(h[0], str(h[0]).to_upper())
		var first := str(h[1]).get_slice(". ", 0)
		if not _region_notes.has(word):
			_region_notes[word] = first if first.ends_with(".") else first + "."
	for a: Array in _ml_away:   # no room for its name: the spot itself answers
		if _region_notes.get(a[0], "") != "" and note_marks.all(func(m): return m[1] != a[0] or a[1].distance_to(m[0]) > 6.0):
			_note(a[1], a[0], _region_notes[a[0]], Color(0.85, 0.87, 0.98))
	var marks := note_marks.duplicate()
	for l: Array in _ml_log:
		var words: String = _region_notes.get(l[0], "")
		if words != "":
			_note((l[1] as Rect2).get_center(), l[0], words, Color(0.85, 0.87, 0.98), true, l[1])
			continue
		for m: Array in marks:
			if (l[3] as Vector2).distance_to(m[0]) < 6.0:
				_note(m[0], m[1], m[2], m[3], m.size() > 4 and m[4], l[1])
				break


## A beam that turns answers along its whole line as well as at its name, and
## for a few seconds more while you keep still: it has moved on before you have
## read a word. Its plate stands where you point.
var _sweeps: Array = []   # [[name, points of the beam], ...]
var _sweep_at := [Vector2.INF, "", -9.0]   # where you pointed, at what, when
var _sweep_box := Rect2()
func _swept(best: Array, at: Vector2) -> Array:
	var now := Time.get_ticks_msec() / 1000.0
	var word := str(best[1]) if not best.is_empty() and _sweeps.any(func(s): return s[0] == best[1]) else ""
	if best.is_empty():
		for s: Array in _sweeps:
			for k in (s[1] as PackedVector2Array).size() - 1:
				if at.distance_to(Geometry2D.get_closest_point_to_segment(at, s[1][k], s[1][k + 1])) < 9.0:
					word = s[0]
		if word == "" and now - _sweep_at[2] < 5.0 and at.distance_to(_sweep_at[0]) < 6.0:
			word = _sweep_at[1]
		elif word != "":
			_sweep_at[2] = now
	elif word != "":
		_sweep_at[2] = now
	if word == "" or not _region_notes.has(word):
		if best.is_empty():
			_sweep_box = Rect2()
		return []
	if at.distance_to(_sweep_at[0]) >= 6.0 or _sweep_at[1] != word:
		_sweep_at = [at, word, now]
		_sweep_box = Rect2()
	# At its name the name is framed: a ring would lie across the word.
	var framed: bool = best.size() > 5 and best[1] == word and (best[5] as Rect2).has_point(at)
	return [_sweep_at[0], word, _region_notes[word], SWEEP_COL, true, best[5] if framed else Rect2()]


func _note_plate(frame: Rect2) -> void:
	note_said = ""
	note_names.clear()
	note_lines.clear()
	note_old = false
	note_box = Rect2()
	var at := pointer()
	var best: Array = []
	var least := INF
	for m: Array in note_marks:   # a mark before a name, the nearer before the farther
		var d := at.distance_to(m[0])
		if m.size() > 5 and (m[5] as Rect2).has_area():
			d = NOTE_REACH if (m[5] as Rect2).grow(2.0).has_point(at) else INF
		if d <= NOTE_REACH and d < least:
			least = d
			best = m
	var turns := _swept(best, at)
	if not turns.is_empty():
		best = turns
	if best.is_empty():
		return
	note_said = best[2]
	# What it explains stays free: the mark in its ring, or a region's name in its frame.
	var is_mark: bool = best.size() < 6 or not _region_notes.has(best[1]) or not (best[5] as Rect2).has_area()
	var own := Rect2(best[0] - Vector2(16.0, 16.0), Vector2(32.0, 32.0))
	if is_mark:
		draw_arc(best[0], 14.0, 0, TAU, 32, Color.WHITE, 1.5, true)
	else:
		own = (best[5] as Rect2).grow(3.0)
		draw_rect(own, Color.WHITE, false, 1.5)
	# Two things on one spot (a cache in an ore field): nobody can point at one of
	# them, so the plate names both.
	var both: Array = [best] + note_marks.filter(func(m: Array) -> bool: return is_mark and m != best and (m[1] != best[1] or str(m[1]).ends_with(" FIELD")) and (m.size() < 6 or not (m[5] as Rect2).has_area()) \
		and (m[0] as Vector2).distance_to(best[0]) < SAME_SPOT)
	# Fields that say the same are one line with their number: a home's five told
	# the same thing five times (29 Dec).
	var same := {}
	for m: Array in both:
		var says := "%s|%s" % [m[1], m[2]]
		same[says] = same.get(says, 0) + 1
	var lines: Array = []
	var away: bool = not galaxy.watched(_my_team(), _note_sys)
	note_old = false
	for m: Array in both:
		var says := "%s|%s" % [m[1], m[2]]
		if not same.has(says):
			continue
		lines.append([m[1] if same[says] == 1 else "%d %sS" % [same[says], m[1]], m[3]])
		same.erase(says)
		for l: String in wrap_words(_font, m[2], 14, 260.0):
			lines.append([l, Color.WHITE])
		note_names.append(m[1])
		# Each says it for itself: once at the foot it read as the last one's only (vision, 28 Dec).
		if away and not (m.size() > 4 and m[4]) and not str(m[2]).contains("not visited"):
			note_old = true
			lines.append([AS_LAST_SEEN, Color(0.75, 0.8, 0.9)])
	var w := 0.0
	for l: Array in lines:
		w = maxf(w, _font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	if turns.is_empty() or not _sweep_box.has_area():
		note_box = _note_spot(own, Vector2(w + 20.0, lines.size() * 19.0 + 12.0), frame)
		_sweep_box = note_box
	else:
		note_box = _sweep_box   # it stays while the names round it move on
	var from := own.get_center().clamp(note_box.position, note_box.end).clamp(own.position, own.end)
	var near := from.clamp(note_box.position, note_box.end)
	if near.distance_to(from) > 8.0:   # not right beside it: a line says whose notes these are
		if is_mark:
			from = (best[0] as Vector2).move_toward(near, 14.0)
		draw_line(from, near, Color(1, 1, 1, 0.7), 1.0, true)
	draw_rect(note_box, Color(0.02, 0.03, 0.06))
	draw_rect(note_box, Color(1, 1, 1, 0.7), false, 1.0)
	note_lines = lines.map(func(l: Array) -> String: return l[0])
	for k in lines.size():
		draw_string(_font, note_box.position + Vector2(10.0, 20.0 + 19.0 * k), lines[k][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, lines[k][1])


## Where the plate opens: all of it on the map, the nearest place to its mark
## that covers no name or mark. With none within NOTE_FAR it covers a mark
## rather than a name.
const NOTE_FAR := 70.0
func _note_spot(own: Rect2, size: Vector2, frame: Rect2) -> Rect2:
	var p := own.get_center()
	var inner := frame.grow(-4.0)
	var spots: Array = []   # [gap to the mark, place]
	var half := own.size * 0.5 - Vector2(16.0, 16.0)   # a name is wider than a mark
	for x in range(int(-NOTE_FAR - size.x - half.x), int(NOTE_FAR + half.x) + 1, 6):
		for y in range(int(-NOTE_FAR - size.y - half.y), int(NOTE_FAR + half.y) + 1, 6):
			var box := Rect2(p + Vector2(x, y), size)
			if inner.encloses(box) and not box.intersects(own) and not box.intersects(_you_box):
				var q := p.clamp(box.position, box.end)
				spots.append([q.distance_to(q.clamp(own.position, own.end)), box])
	spots.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var spot := Rect2(p + Vector2(20.0, -16.0), size)
	var least := INF
	for s: Array in spots:
		var hides := 0.0
		for u: Rect2 in _ml_used + _ship_icons:
			hides += u.intersection(s[1]).get_area()
		for l: Array in _ml_log:
			hides += 20.0 * (l[1] as Rect2).intersection(s[1]).get_area()
		if hides < least:
			least = hides
			spot = s[1]
			if hides <= 0.0:
				break
	return spot


## CLEAR WAY on your system's map (vision 23 Dec, HUD's rules): a warm
## dashed line round the region that holds the cruise, small arrowheads
## showing which way, a ring where it leads. Under every label; it stops
## short of YOU, the star discs and the footer row. Jump routes are not
## drawn here and the goal has no line, so nothing else is dashed + arrowed.
func _draw_clear_way(sys_id: int, sys: Dictionary, to_map: Callable, scale: float, frame: Rect2, centres: Array) -> void:
	if not ClearWay.active or ClearWay.sys_id != sys_id or ClearWay.path.size() < 2:
		return
	var pts: Array = []
	for w: Vector3 in ClearWay.path:
		pts.append(to_map.call(w - (sys.offset as Vector3)))
	var inner := Rect2(frame.position + Vector2(4, 28), frame.size - Vector2(8, 56))
	var discs: Array = []
	for sp in centres:
		var st: Dictionary = sp[1]
		discs.append([to_map.call(sp[0] - sys.offset), maxf(4.0, float(st.kill) * scale) + 4.0])
	var ok := func(q: Vector2) -> bool:
		if not inner.has_point(q) or q.distance_to(pts[0]) < 16.0:
			return false
		for d in discs:
			if q.distance_to(d[0]) < float(d[1]):
				return false
		return true
	var run := 0.0
	var arrow := 34.0
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var L := a.distance_to(b)
		if L < 0.5:
			continue
		var dir := (b - a) / L
		var x := 0.0
		while x < L:
			var x1 := minf(x + 2.0, L)
			var q := a + dir * (x + x1) * 0.5
			if fmod(run + x, 12.0) < 7.0 and ok.call(q):
				draw_line(a + dir * x, a + dir * x1, Color(0, 0, 0, 0.8), 5.0)
				draw_line(a + dir * x, a + dir * x1, ClearWay.COL, 2.5)
			if run + x >= arrow:
				arrow += 60.0
				if ok.call(q):
					var sd := dir.orthogonal()
					var tri := PackedVector2Array([q + dir * 7.0, q - dir * 5.0 + sd * 5.5, q - dir * 5.0 - sd * 5.5])
					draw_colored_polygon(tri, ClearWay.COL)
					tri.append(tri[0])
					draw_polyline(tri, Color(0, 0, 0, 0.85), 1.5)
			x = x1
		run += L
	var e: Vector2 = pts[pts.size() - 1]
	if ClearWay.goal_kind == "out" and ok.call(e):
		draw_arc(e, 7.0, 0, TAU, 20, Color(0, 0, 0, 0.8), 4.0)
		draw_arc(e, 7.0, 0, TAU, 20, ClearWay.COL, 2.0)


## Finds still there (economy's list), only in systems your team has scouted:
## shape by kind and always its word (vision 23 Dec; DERELICT, never WRECK: a
## wreck is a hull you can take).
const FIND_WORDS := {"derelict": "DERELICT", "cache": "CACHE", "half_ship": "ABANDONED SHIP"}
const FIND_COL := Color("f2ead2")

## A team that only heard of the system from home (known 2) sees none: a mark
## there would tell it that somebody else has been.
static func finds_for(k: Array, sys_id: int, list: Array) -> Array:
	if sys_id >= k.size() or int(k[sys_id]) != 1:
		return []
	return list.filter(func(f): return int(f[2]) == sys_id and FIND_WORDS.has(f[0]))


func _draw_finds(sys_id: int, to_map: Callable) -> void:
	for f in finds_for(galaxy.known.get(_my_team(), []), sys_id, galaxy.finds_known(_my_team(), sys_id)):   # as your team last saw them
		var local: Vector3 = galaxy.local_of(f[1])
		var p: Vector2 = to_map.call(local)
		_find_mark(p, f[0])
		_height_tick(p, local.y, FIND_COL)
		_ml_used.append(Rect2(p - Vector2(10, 9), Vector2(20, 18)))
		_ml(p, 11, FIND_WORDS[f[0]], 12, FIND_COL)
		_note(p, FIND_WORDS[f[0]], SystemTypes.PLACES[f[0]].line, FIND_COL, false)


## Where a base can stand on a world (LandingSites): an arrow down onto level
## ground, on every map from the start, like the worlds themselves.
func _draw_sites(sys: Dictionary, to_map: Callable) -> void:
	for si in LandingSites.all(sys):
		if not galaxy.site_known(_my_team(), sys.id, si):
			continue
		var p: Vector2 = to_map.call(si.pos)
		LandingSites.draw_sign(self, p)
		_ml_used.append(Rect2(p - Vector2(10, 14), Vector2(20, 18)))
		_ml(p + Vector2(0, -5), 11, LandingSites.WORD, 12, LandingSites.COL)
		_note(p + Vector2(0, -5), LandingSites.WORD, SystemTypes.PLACES.landing.line, LandingSites.COL)


func _find_mark(p: Vector2, kind: String) -> void:
	var dark := Color(0.02, 0.03, 0.06, 0.9)
	match kind:
		"cache":   # three small crates
			for o in [Vector2(-5, 4), Vector2(5, 4), Vector2(0, -5)]:
				draw_rect(Rect2(p + o - Vector2(4.5, 4.5), Vector2(9, 9)), dark)
				draw_rect(Rect2(p + o - Vector2(3.5, 3.5), Vector2(7, 7)), FIND_COL)
		"half_ship":   # a ship's outline, nobody in it
			var pts := PackedVector2Array([p + Vector2(0, -10), p + Vector2(7, 7), p + Vector2(-7, 7), p + Vector2(0, -10)])
			draw_polyline(pts, dark, 5.0)
			draw_polyline(pts, FIND_COL, 2.0)
		_:   # a hull broken in two
			for part in [[Vector2(-9, 5), Vector2(-6, -5), Vector2(1, -7), Vector2(-2, 0), Vector2(-1, 6)], [Vector2(3, 6), Vector2(2, 0), Vector2(5, -6), Vector2(9, -2), Vector2(9, 5)]]:
				var pp := PackedVector2Array(part.map(func(v): return p + v * 1.35))
				var edge := pp.duplicate()
				edge.append(pp[0])
				draw_polyline(edge, dark, 3.0)
				draw_colored_polygon(pp, FIND_COL)


## Draws the pockets; returns a "home fields running low" line or "".
func _draw_pockets(sys: Dictionary, to_map: Callable) -> String:
	var ore: Dictionary = galaxy.ore_known(_my_team(), sys.id)   # as your team last saw it
	var sum_left := 0.0
	var sum_total := 0.0
	for pi in ore:
		var pk: Dictionary = sys.pockets[pi]
		var total: float = ore[pi][1]
		var unseen: bool = ore[pi][0] < 0.0
		var left: float = total if unseen else ore[pi][0]
		sum_left += left
		sum_total += total
		var col: Color = Galaxy.MAT_TINT.get(pk.material, STRANGE_COL if pk.material == "strange_matter" else Color.GRAY)
		var frac := left / total if total > 0.0 else 0.0
		if frac < 0.1:
			col = col.darkened(0.6)
		var p: Vector2 = to_map.call(pk.pos)
		if pk.rich:   # rich is told by its double outline, not by colour (vision 28 Dec)
			_icon(p, ICONS.get(pk.material, "square"), 8.5, col)
			_icon(p, ICONS.get(pk.material, "square"), 6.8, Color(0.03, 0.04, 0.07))
			_icon(p, ICONS.get(pk.material, "square"), 4.8, col)
		else:
			_icon(p, ICONS.get(pk.material, "square"), 4.0, col)
		_height_tick(p, pk.pos.y, col)
		var turned: Dictionary = galaxy.phenomena.strange_field
		if int(turned.get("sys", -1)) == int(sys.id) and int(turned.get("field", -1)) == pi:   # the one everybody comes for has its name
			_ml(p, 11, StrangeField.NAME, 12, col)
		note_marks.append([p, "%s FIELD" % _mat_names([pk.material]).to_upper(),
			("rich, " if pk.rich else "") + ("not visited: how much is left is unknown" if unseen else "untouched" if frac >= 0.995 else "%d %% left" % roundi(frac * 100.0)) + (", " + StrangeField.CREW if pk.material == "strange_matter" and "strangelets" in galaxy.phenomena.effects(sys) and Phenomena.in_strange_wind(sys, pk.pos) else ""), Color.WHITE])
		# How much is left is in the note, for who points at it; no number stands
		# beside the field (vision, 25 Dec; G, 9 Dec: information on pointing).
	# Home running low: point at the richest field this team knows of.
	if sum_total > 0.0 and sum_left / sum_total < 0.4 and _my_team() in sys.get("homes", []):
		var best := -1
		var best_left := sum_left
		for other in galaxy.data.systems:
			if other.id == sys.id or not galaxy.is_known(_my_team(), other.id) or galaxy.no_entry(other.id):
				continue
			var l := 0.0
			for e in galaxy.ore_known(_my_team(), other.id).values():
				l += float(e[0]) if e[0] >= 0.0 else float(e[1])
			if l > best_left * 1.5:
				best_left = l
				best = other.id
		var line := "Home fields %d %% left" % roundi(sum_left / sum_total * 100.0)
		if best >= 0:
			line += "   richer field: %s" % galaxy.system(best).name
		else:
			line += "   scout other systems for richer fields"
		return line
	return ""


## While you carry a field post kit: dashed rings where it may not unfold.
func _draw_post_rings(sys_id: int, team: int, to_map: Callable, scale: float, frame: Rect2) -> void:
	var me := _my_ship()
	var snap: Dictionary = arena.economy.view.snap if arena.get("economy") != null and arena.economy.get("view") != null else {}
	if me == null or not snap.get("kit_lines", {}).get(me.ship_id, [""])[0] in ["no", "unfold"]:
		return
	var contacts: Array = galaxy.contacts.get(team, [])
	var stations: Array = snap.get("merchants", {}).get("stations", []).map(func(st): return [st[1], st[6]]) if galaxy.is_known(team, sys_id) else []
	var col := Color(1, 1, 1, 0.75)
	for c in FieldPosts.circles(arena, stations, team, sys_id, func(b): return b.ship_id in contacts):
		var p: Vector2 = to_map.call(galaxy.local_of(c[0]))
		var r: float = maxf(c[1] * scale, 11.0)
		draw_circle(p, r, Color(1, 1, 1, 0.06))
		for k in 16:
			draw_arc(p, r, TAU * k / 16.0, TAU * (k + 0.55) / 16.0, 4, col, 1.5, true)
	_text_l(Vector2(frame.position.x + 10.0, frame.position.y + 44.0), "DASHED RINGS: no field post in there", 12, col)


func _draw_ships_on(sys_id: int, team: int, to_map: Callable, _scale: float) -> void:
	var me := _my_ship()
	var contacts: Array = galaxy.contacts.get(team, [])
	var revealed := {}
	for rt in rules.reveal_pos:
		for e in rules.reveal_pos[rt]:
			revealed[int(e[0])] = true
	if rules.get("survey"):
		revealed.merge(rules.survey.exact_for(team))
	_ship_icons.clear()
	var hit := []   # ships of ours that are shot at (vision, 29 Dec): a ring and the line's own words
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or galaxy.ship_system(s) != sys_id:
			continue
		var mine: bool = s.team == team
		if not mine and not (id in contacts) and not revealed.has(id):
			continue
		var local: Vector3 = galaxy.local_of(s.global_position)
		var p: Vector2 = to_map.call(local)
		var col: Color = Clarity.ship_glow(s)
		_ship_icons.append(Rect2(p - Vector2(9, 9), Vector2(18, 18)))
		if s.design.get("base", false):
			draw_rect(Rect2(p - Vector2(6, 6), Vector2(12, 12)), col, false, 2.0)
			# Clear of the parked ships and Core drawn around it (audit 2), on a
			# dark backing.
			# Its team's shape, for both lines at its side.
			var tm := TeamSign.ROOM if not TeamSign.points(s.team).is_empty() else 0.0
			if tm > 0.0:
				TeamSign.draw(self, p + Vector2(20 + TeamSign.SIDE * 0.5, -1), TeamSign.LEAST, s.team)
				_ml_used.append(Rect2(p + Vector2(20, -14), Vector2.ONE * TeamSign.SIDE))
			var bn: String = s.display_name()
			if FieldPost.is_post(s):
				_draw_post_name(s, p, col)
				continue
			var bw: float = _font.get_string_size(bn, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_rect(Rect2(p + Vector2(20 + tm, -17), Vector2(bw + 6, 14)), Color(0.02, 0.03, 0.06, 0.85))
			draw_string(_font, p + Vector2(23 + tm, -6), bn, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.ink(col))
			_ml_used.append(Rect2(p.x + 21.0 + tm, p.y - 18.0, _font.get_string_size(bn, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 4.0, 15.0))
			_ml_names.append(_ml_used[-1])
			if not mine and s.count_alive("vault") > 0:
				# The place, never what is inside it (the Core may be elsewhere).
				var vn: String = "%s VAULT" % Clarity.TEAM_NAMES[s.team % 4]
				var vw: float = _font.get_string_size(vn, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				draw_rect(Rect2(p + Vector2(20 + tm, 2), Vector2(vw + 6, 15)), Color(0.02, 0.03, 0.06, 0.85))
				draw_string(_font, p + Vector2(23 + tm, 14), vn, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.ink(col))
				_ml_used.append(Rect2(p.x + 21.0 + tm, p.y + 2.0, vw + 4.0, 15.0))
				_ml_names.append(_ml_used[-1])
			continue
		var f: Vector3 = -s.global_basis.z
		var dir := Vector2(f.x, f.z).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2(0, -1)
		var side := dir.orthogonal()
		# Tangled space folds the radar: an enemy shows 0-8 times (its hollow's echo).
		var echoes = null if mine else galaxy.contact_echoes(s.global_position, s)
		if echoes != null:
			for w in echoes:
				var q: Vector2 = to_map.call(galaxy.local_of(w))
				draw_colored_polygon(PackedVector2Array([q + dir * 7.0, q - dir * 4.0 + side * 4.0, q - dir * 4.0 - side * 4.0]), col)
			continue
		var pts := PackedVector2Array([p + dir * 7.0, p - dir * 4.0 + side * 4.0, p - dir * 4.0 - side * 4.0])
		draw_colored_polygon(pts, col)
		if s == me:
			_you_at = p   # drawn last, so its chip steps off every name
		_height_tick(p, local.y, col)
		if mine and s != me and s.get_meta("ship_hit", false):
			hit.append([p, s])
	# Over every other ship. Those closer than a ring's width share one, or the rings
	# cover the marks (vision, 29 Dec).
	var rings := []   # [middle, radius, ships]
	for h in hit:
		var into = null
		for r in rings:
			if into == null and r[2].any(func(o): return o[0].distance_to(h[0]) < 2.0 * CALL_RING):
				into = r
		if into == null:
			into = [h[0], CALL_RING, []]
			rings.append(into)
		into[2].append(h)
		var box := Rect2(into[2][0][0], Vector2.ZERO)
		for o in into[2]:
			box = box.expand(o[0])
		into[0] = box.get_center()
		into[1] = box.size.length() * 0.5 + CALL_RING
	rings_drawn = rings.size()
	for r in rings:
		draw_arc(r[0], r[1], 0, TAU, 32, Clarity.AMBER, 2.5, true)
		_ml_used.append(Rect2(r[0] - Vector2.ONE * (r[1] + 1.0), Vector2.ONE * (2.0 * r[1] + 2.0)))
	for r in rings:
		for k in r[2].size():   # the first beside the ring, the others at the one before
			_ml_place(r[0] if k == 0 else _ml_used[-1].get_center(), r[1] + 4.0 if k == 0 else 9.0, "     " + _ship_call(r[2][k][1]), 12, Clarity.AMBER)
			_call_sign(Vector2(_ml_used[-1].position.x + 8.0, _ml_used[-1].get_center().y))
	for l in CloakWords.lost(arena, team):
		if galaxy.ship_system(l[0]) == sys_id:
			var q: Vector2 = to_map.call(galaxy.local_of(l[1]))
			CloakWords.ring(self, q, Vector2(l[2].x, l[2].z), 9.0)
			_ml_used.append(Rect2(q - Vector2(13, 13), Vector2(26, 26)))
			_ml_place(q, 16.0, CloakWords.last(l[0], l[3]), 12, CloakWords.INK)


const CALL_RING := 16.0   # px round a ship that is shot at
var rings_drawn := 0   # guard
var calls_said: Array[int] = []   # guard: ships drawn as shot at, last frame

## "BEN'S GLEANER UNDER FIRE", as in the line at the top.
func _ship_call(s: Node) -> String:
	calls_said.append(s.ship_id)
	return ("%s %s" % [_whose(), s.mark_name().to_upper()] if _watching() else arena.ship_whose(s)) + TopPlates.SHIP_HIT


## The small amber triangle before an amber line (vision, 29 Dec: as every amber line has it).
func _call_sign(c: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(6.5, 5.5), c + Vector2(-6.5, 5.5)]), Clarity.AMBER)
	draw_line(c + Vector2(0, -2.5), c + Vector2(0, 1.8), Color.BLACK, 1.6)
	draw_line(c + Vector2(0, 3.0), c + Vector2(0, 4.6), Color.BLACK, 1.6)


var posts_said: Array[String] = []   # guard: posts of yours under attack, as told
var posts_shown := 0   # guard: names and arrows of quiet posts of yours last frame


## In flight: the way to a post of ours that is hit, if it is in this system.
func _draw_post_calls(vs: Vector2) -> void:
	var me := _my_ship()
	if me == null:
		return
	posts_said.clear()
	for h in arena.ships.values():
		if h != me and h.alive and h.team == me.team and h.get_meta("post_hit", false) and arena.same_system(h, me):
			posts_said.append("%s %s UNDER ATTACK" % [_whose(), h.mark_name().to_upper()])
			_waypoint(vs, h.global_position, posts_said[-1], Clarity.AMBER)
	# Those that stand quietly carry their name; an arrow to them only with Tab
	# (G, 9 Dec: no waypoints but for a Core; vision, 24 Dec).
	posts_shown = 0
	for p in FieldPosts.own_here(arena, me).slice(0, 2):
		if p != me and not p.get_meta("post_hit", false) and p.global_position.distance_to(me.global_position) > me.radius + p.radius + 60.0:
			if _name_own(vs, p, "%s %s" % [_whose(), p.mark_name().to_upper()], false).has_area():
				posts_shown += 1


## A field post's name, a line higher while another base's name is in the way
## (here a few km are a few pixels). One of yours that is hit calls (vision
## 24 Dec): a ring, and UNDER ATTACK behind its name.
func _draw_post_name(s: Node, p: Vector2, col: Color) -> void:
	var hit: bool = s.team == _my_team() and s.get_meta("post_hit", false)
	var name := (_whose() + " " if s.team == _my_team() else "") + str(s.mark_name())
	var w: float = _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var more: float = _font.get_string_size("UNDER ATTACK", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 8.0 if hit else 0.0
	var box := Rect2(p + Vector2(20, -34), Vector2(w + more + 6.0, 15.0))
	while _ml_used.any(func(b): return b.intersects(box)):
		box.position.y -= 16.0
	draw_rect(box, Color(0.02, 0.03, 0.06, 0.85))
	draw_string(_font, box.position + Vector2(3, 12), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.ink(col))
	if hit:
		draw_arc(p, 16.0, 0, TAU, 24, Clarity.AMBER, 2.5, true)
		draw_string(_font, box.position + Vector2(11 + w, 12), "UNDER ATTACK", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.AMBER)
	_ml_used.append(box)


## The starless void's marks (VoidSight): a hollow arrow where a loud ship was
## seen last, fading until it is renewed. Hollow = seen from afar, not sensed.
func _draw_void_marks(sys_id: int, team: int, to_map: Callable) -> void:
	for id in galaxy.void_marks:
		var m: Array = galaxy.void_marks[id]
		if int(m[4]) != sys_id or int(m[3]) == team or id in galaxy.contacts.get(team, []):
			continue
		var age := Defs.game_time() - float(m[2])
		var col := Color(1, 1, 1, clampf(1.0 - age / (VoidSight.MARK + 1.0), 0.0, 1.0) * 0.7 + 0.3)
		var p: Vector2 = to_map.call(galaxy.local_of(m[0]))
		var dir := Vector2(m[1].x, m[1].z)
		if dir.length() < 0.01:
			draw_arc(p, 6.0, 0, TAU, 16, col, 2.0, true)   # a shot: a place, no way
		else:
			dir = dir.normalized()
			var n := dir.orthogonal()
			draw_polyline(PackedVector2Array([p + dir * 9.0, p - dir * 5.0 + n * 6.0, p - dir * 5.0 - n * 6.0, p + dir * 9.0]), col, 2.0, true)
			draw_line(p - dir * 7.0, p - dir * 24.0, Color(col, col.a * 0.6), 2.0, true)
		_ship_icons.append(Rect2(p - Vector2(10, 10), Vector2(20, 20)))


## Third survey: the nearest three found ships here, as marks in space.
func _draw_survey_marks(vs: Vector2) -> void:
	var me := _my_ship()
	if me == null or Clarity.walking or not rules.get("survey"):
		return
	var here: int = galaxy.ship_system(me)
	for r in rules.survey.results:
		if int(r.by) != me.team:
			continue
		var l: Array = r.get("exact", []).filter(func(e): return int(e[2]) == here and not int(e[0]) in galaxy.contacts.get(me.team, []))
		l.sort_custom(func(a, b): return me.global_position.distance_squared_to(a[1]) < me.global_position.distance_squared_to(b[1]))
		for e in l.slice(0, 3):
			_waypoint(vs, e[1], "%s ship%s · survey" % [Clarity.TEAM_NAMES[int(r.on) % 4], _hazard_words(e)], Clarity.glow(int(r.on)))


## Words on a dark plate, so they read over clouds, lanes and rings.
func _survey_plate(p: Vector2, t: String, col: Color) -> void:
	var w: float = _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var box := Rect2(p.x - w * 0.5 - 6.0, p.y - 14.0, w + 12.0, 19.0)
	draw_rect(box, Color(0.02, 0.03, 0.06, 0.9))
	draw_rect(Rect2(box.position, Vector2(3.0, box.size.y)), col)
	draw_string(_font, Vector2(p.x - w * 0.5, p.y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.96, 0.94, 0.9, col.a))
	_ml_used.append(box)


func _hazard_words(e: Array) -> String:
	return ", in the %s" % str(e[3]).to_lower() if e.size() > 3 and str(e[3]) != "" else ""


## Deep survey areas in this system, for both teams: the buyer sees a dashed
## ring in the searched team's colour, the found team one in the searcher's.
func _draw_survey_on(sys_id: int, team: int, to_map: Callable, scale: float) -> void:
	if not rules.get("survey"):
		return
	for r in rules.survey.seen_by(team):
		var fade: float = clampf((float(r.until) - rules.clock) / DeepSurvey.FADE, 0.0, 1.0)
		var found: bool = int(r.on) == team
		var col: Color = Clarity.glow(int(r.by) if found else int(r.on))
		for a in r.areas:
			if int(a.sys) != sys_id:
				continue
			var p: Vector2 = to_map.call(a.c)
			var rad: float = maxf(float(a.r) * scale, 14.0)
			draw_circle(p, rad, Color(col, 0.10 * fade))
			var n := maxi(16, int(rad * TAU / 14.0))
			for k in n:
				draw_arc(p, rad, TAU * k / n, TAU * (k + 0.55) / n, 4, Color(col.lerp(Color.WHITE, 0.4), fade), 3.0)   # pale enough to read in grey
			var what := "SHIPS AND CORE" if a.core and int(a.n) > 0 else ("CORE" if a.core else "SHIPS")
			if found:
				what = what.to_lower().replace("core", "Core")
			var words := "%s SEES THIS · %s %s" % [Clarity.TEAM_NAMES[int(r.by) % 4], "your" if not _watching() else _whose(), what] if found else "%s %s · survey" % [Clarity.TEAM_NAMES[int(r.on) % 4], what]
			# On the ring's top edge; a small ring carries them below, clear of
			# the ship and Outpost names drawn at its middle.
			_survey_plate(p + Vector2(0, 5.0 - rad if rad > 60.0 else rad + 18.0), words, Color(col, maxf(fade, 0.5)))
		for e in r.get("exact", []):
			if int(r.by) == team and int(e[2]) == sys_id and _hazard_words(e) != "":
				_ml(to_map.call(galaxy.local_of(e[1])), 30.0, _hazard_words(e).trim_prefix(", ").to_upper(), 12, col)


## Sensors reach 3 km and that is 6 px here, so a wreck would always lie under
## the ship that sees it: its mark stands beside the icons, a line to its place.
func _draw_wrecks(sys_id: int, team: int, to_map: Callable) -> void:
	for id in galaxy.wrecks_seen.get(team, []):
		var w = arena.ships.get(id)
		if w == null or not Hulk.is_wreck(w) or galaxy.ship_system(w) != sys_id:
			continue
		var p: Vector2 = to_map.call(galaxy.local_of(w.global_position))
		var left := wreck_words(w)
		var tw: float = _font.get_string_size(left, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 6.0
		var q := wreck_spot(p, tw, _ship_icons + _ml_used)
		if q != p:
			var d := (q - p).normalized()
			draw_line(p, q - d * 11.0, Color(0, 0, 0, 0.9), 3.0)
			draw_line(p, q - d * 11.0, Hulk.MARK_COL, 1.0)
		for ink in [[Color(0, 0, 0, 0.9), 5.0], [Hulk.MARK_COL, 2.0]]:
			for half: PackedVector2Array in wreck_halves(q, 8.0):
				draw_polyline(half, ink[0], ink[1], true)
		var box := wreck_box(q, tw, p)
		var at := Vector2(box.position.x + (3.0 if q.x < p.x - 5.0 else 25.0), q.y + 5.0)
		draw_string_outline(_font, at, left, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.9))
		draw_string(_font, at, left, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Hulk.MARK_COL)
		_ml_used.append(box)


## Mark and word; the word stands on the side away from the wreck's place `p`.
static func wreck_box(q: Vector2, tw: float, p: Vector2) -> Rect2:
	return Rect2(q - Vector2(11.0 + (tw if q.x < p.x - 5.0 else 0.0), 11), Vector2(22.0 + tw, 22))


## Its own place when that is free, else the nearest free one round it whose
## line crosses no name (the YOU chip); failing that the nearest free one.
static func wreck_spot(p: Vector2, tw: float, taken: Array) -> Vector2:
	var hit := func(q: Vector2) -> bool: return taken.any(func(t: Rect2) -> bool: return t.intersects(wreck_box(q, tw, p)))
	if not hit.call(p):
		return p
	var names := taken.filter(func(t: Rect2) -> bool: return not t.has_point(p))
	var second := Vector2.INF
	for r: float in [28.0, 40.0, 54.0, 70.0]:
		for a: float in [0.25, 0.75, -0.25, -0.75, 0.0, 1.0, 0.5, -0.5]:
			var q := p + Vector2.from_angle(a * PI) * r
			if hit.call(q):
				continue
			if not range(1, 12).any(func(k: int) -> bool: return names.any(func(t: Rect2) -> bool: return t.has_point(p.lerp(q, k / 12.0)))):
				return q
			if second == Vector2.INF:
				second = q
	return second if second != Vector2.INF else p + Vector2(28, 28)


## A wreck (crew's plan, vision 23 Dec): the outline of a hexagon broken in
## two, grey, no team's colour. Ore is a filled one, so shape tells them apart.
static func wreck_halves(p: Vector2, r: float) -> Array:
	var out := []
	for h in 2:
		var pts := PackedVector2Array()
		var apart := Vector2.from_angle(-PI / 6.0 + PI * h) * 2.5
		for k in 4:
			pts.append(p + apart + Vector2.from_angle(-PI * 2.0 / 3.0 + PI / 3.0 * k + PI * h) * r)
		out.append(pts)
	return out


## The word (a shape alone says nothing to who never saw it, vision 23 Dec) and
## its reactor's clock while hot.
static func wreck_words(w: Node) -> String:
	return "WRECK  %d s" % ceili(w.wreck) if w.wreck > 0.0 else Hulk.word(w)


func _draw_cores_on(sys_id: int, team: int, to_map: Callable) -> void:
	var known_cores: Dictionary = rules.cores_for(_my_team())
	for t in known_cores:
		var c: Dictionary = known_cores[t]
		if c.state in ["broken", "hidden", "vault"]:
			continue
		# Your own Core always; a stolen Core is visible to everyone.
		if int(t) != team and c.state == "home":
			continue
		if Galaxy.core_system(galaxy, c) != sys_id:
			continue
		var p: Vector2 = to_map.call((c.pos - galaxy.system(sys_id).offset))
		var word: String = "%s CORE" % (_whose() if int(t) == team else str(Clarity.TEAM_NAMES[int(t) % 4]))
		# Sign and words take the first free place: a stolen Core lies at an
		# Outpost, or two Cores side by side (guard, 24 Dec).
		var ww := TeamSign.ROOM + _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 4.0
		var spot := Vector2(12, -4)   # its top left corner from p
		var least := INF
		if c.state != "home":
			for q: Vector2 in [Vector2(12, -4), Vector2(12, 24), Vector2(12, -34), Vector2(-12 - ww, -4), Vector2(-12 - ww, 24), Vector2(-12 - ww, -34), Vector2(12, 54), Vector2(-12 - ww, 54), Vector2(12, -64), Vector2(-12 - ww, -64), Vector2(12, 84), Vector2(-12 - ww, 84), Vector2(12, -94), Vector2(-12 - ww, -94)]:
				# None quite free (ore and wrecks all round an Outpost): where it covers
				# least. It took the first then, on the Outpost's own sign (29 Dec).
				var on := 0.0
				for u: Rect2 in _ml_used + _ship_icons:
					on += u.intersection(Rect2(p + q, Vector2(ww, TeamSign.SIDE))).get_area()
				if on < least:
					least = on
					spot = q
				if on <= 0.0:
					break
			if absf(spot.y + 4.0) > 1.0:   # not beside it: a line says whose words they are
				draw_line(p, p + spot + Vector2(0.0 if spot.x > 0.0 else ww, TeamSign.SIDE * 0.5), Clarity.glow(int(t)), 1.0)
		_icon(p, "diamond", 9.0, Clarity.glow(int(t)))
		# At home it sits on the Outpost, whose name is drawn just above:
		# both pushed right of the parked ships, on backings (audit 2).
		if c.state != "home":   # at home the Outpost's sign stands for both
			var box := Rect2(p + spot, Vector2(ww, TeamSign.SIDE))
			draw_rect(box, Color(0.02, 0.03, 0.06, 0.85))
			TeamSign.draw(self, box.position + Vector2.ONE * TeamSign.SIDE * 0.5, TeamSign.LEAST, int(t))
			draw_string(_font, box.position + Vector2(TeamSign.ROOM, 18), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.ink(Clarity.glow(int(t))))
			_ml_used.append(box)
			continue
		var x := TeamSign.ROOM + 23.0
		var cw: float = _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_rect(Rect2(p + Vector2(x - 3.0, 2), Vector2(cw + 6, 15)), Color(0.02, 0.03, 0.06, 0.85))
		draw_string(_font, p + Vector2(x, 14), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.ink(Clarity.glow(int(t))))
		_ml_used.append(Rect2(p.x + x - 2.0, p.y + 2.0, cw + 4.0, 15.0))


func _height_tick(p: Vector2, y: float, col: Color) -> void:
	if absf(y) < 60.0:
		return
	var l := clampf(absf(y) / 1400.0 * 18.0, 3.0, 18.0)
	if y > 0.0:
		draw_line(p, p + Vector2(0, -l), col, 1.5)
		_ml_used.append(Rect2(p + Vector2(-2, -l - 1.0), Vector2(4, l)))   # no name across it (CACHE, 24 Dec)
	else:
		draw_line(p, p + Vector2(0, l), Color(col, 0.6), 1.0)
		draw_arc(p + Vector2(0, l), 2.0, 0, TAU, 8, Color(col, 0.6), 1.0)
		_ml_used.append(Rect2(p + Vector2(-3, 0), Vector2(6, l + 3.0)))


## Pirates and their nests: a skull, in no frame. It was a star, and team red's
## shape is one (vision, 24 Dec).
static func skull(on: CanvasItem, p: Vector2, r: float) -> void:
	var dark := Color(0.02, 0.03, 0.06)
	for ink: Array in [[dark, 1.5], [Clarity.NPC_GLOW, 0.0]]:
		on.draw_circle(p + Vector2(0, -r * 0.18), r * 0.82 + ink[1], ink[0])
		on.draw_rect(Rect2(p + Vector2(-r * 0.46, r * 0.35), Vector2(r * 0.92, r * 0.6)).grow(ink[1]), ink[0])
	for x: float in [-1.0, 1.0]:
		on.draw_circle(p + Vector2(x * r * 0.36, -r * 0.1), r * 0.25, dark)
		on.draw_line(p + Vector2(x * r * 0.16, r * 0.6), p + Vector2(x * r * 0.16, r * 0.98), dark, maxf(1.0, r * 0.13))
	on.draw_colored_polygon(PackedVector2Array([p + Vector2(0, r * 0.16), p + Vector2(r * 0.14, r * 0.42), p + Vector2(-r * 0.14, r * 0.42)]), dark)


## Material shapes (bible): square, diamond, droplet, hexagon, star. Shape
## always carries the meaning; colour never alone.
func _icon(p: Vector2, shape: String, r: float, col: Color) -> void:
	_ml_used.append(Rect2(p - Vector2(r, r * 1.3), Vector2(r * 2.0, r * 2.6)))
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


# --- System notes: TL;DR card, Shift for the full description (League-style) ------

## Hostility 1-5 (G): the word always goes with the colour.
func _level_col(lv: int) -> Color:
	return [Color(0.8, 0.8, 0.85), Color(0.7, 0.92, 0.85), Color(0.78, 0.88, 0.8), Clarity.WORN,
		Color(1.0, 0.62, 0.4), Color(1.0, 0.45, 0.5)][clampi(lv, 0, 5)]


func _mat_names(list: Array) -> String:
	var out: Array = []
	for m in list:
		out.append(str(SystemTypes.RARE_MATTER[m].name) if SystemTypes.RARE_MATTER.has(m) else str(m).capitalize())
	return ", ".join(out) if not out.is_empty() else "-"


func _draw_info_card(sys_id: int, at: Vector2, vs: Vector2) -> void:
	var full := Input.is_key_pressed(KEY_CTRL)   # Shift is cruise now
	var lines := card_lines(sys_id, _my_team(), full)
	if lines.is_empty():
		return
	var w := 380.0 if not full else 460.0
	if at.x + w > vs.x - 10.0:
		at.x = vs.x - w - 10.0
	var gc: Color = lines[1][2]
	_draw_card_lines(lines, at, w, vs, gc)


## The system card's lines ([text, size, colour]) as `team` sees them: one
## source for the card and its guard test (no enemy home shows before a visit).
func _level_of(sys_id: int, team: int) -> int:
	var ph = galaxy.get("phenomena")
	return 5 if galaxy.is_lone_hole(sys_id) or (ph and ph.seed_progress(galaxy.system(sys_id)) >= 1.0) else int(galaxy.notes(sys_id, team).level)


## The long card's lines for what stands on the system map: the same words as
## the notes there. [[name, words], ...], like things counted.
func place_lines(sys_id: int, team: int) -> Array:
	var sys: Dictionary = galaxy.system(sys_id)
	var old := "" if galaxy.watched(team, sys_id) else ", " + AS_LAST_SEEN
	var rows: Array = []
	if galaxy.is_known(team, sys_id):
		if sys.get("merchant", false) and sys.has("station"):
			var shop: Array = galaxy.shop_known(team, sys_id)
			rows.append(["Exchange" if shop.is_empty() else str(shop[0]), shop_words(shop), "" if shop.is_empty() else old])
		for n: Array in galaxy.nests_known(team, sys_id):
			if n.size() >= 3:
				rows.append(["Pirate nest", Pir.nest_words(n), old])
		for f in finds_for(galaxy.known.get(team, []), sys_id, galaxy.finds_known(team, sys_id)):
			rows.append([SystemTypes.PLACES[f[0]].name, SystemTypes.PLACES[f[0]].line, old])
	for si in LandingSites.all(sys):
		if galaxy.site_known(team, sys_id, si):
			rows.append([SystemTypes.PLACES.landing.name, SystemTypes.PLACES.landing.line, ""])
	var out: Array = []
	for r: Array in rows:
		if not out.any(func(o): return o == r):
			out.append(r)
	return out.map(func(o): return [str(o[0]) + (" x%d" % rows.count(o) if rows.count(o) > 1 else "") + o[2], o[1]])


func card_lines(sys_id: int, my_t: int, full := false) -> Array:
	var inf: Dictionary = galaxy.notes(sys_id, my_t)
	if inf.is_empty():
		return []
	var lines: Array = []    # [text, size, colour]
	var ph0 = galaxy.get("phenomena")
	var lvl := _level_of(sys_id, my_t)
	var gc := _level_col(lvl)
	var sysd: Dictionary = galaxy.system(sys_id)
	lines.append(["%s · %s" % [galaxy.system(sys_id).name, inf.type_name], 16, Color(0.92, 0.94, 1.0)])
	lines.append(["HOSTILITY %d · %s\n%s" % [lvl, SystemTypes.LEVEL_WORD[clampi(lvl, 0, 5)], ("The two holes have merged" if ph0 and ph0.merged(sysd) else inf.tldr) if lvl == int(inf.level) else ("Nothing left but the hole" if galaxy.is_lone_hole(sys_id) else "Converted to strange matter")], 14, gc])
	# From afar (vision 19 Dec): name, type, size, hostility, the type's
	# hazards and what it tends to hold. Traders, pirates, homes and finds
	# read "not scouted", the same on every system, until your team goes
	# there (a home must never show through what is missing).
	var seen: bool = galaxy.is_known(my_t, sys_id)       # visited, or scouted by your home's help
	var went: bool = galaxy.visited(my_t, sys_id)        # someone of yours was there
	var own_home: bool = my_t in sysd.homes
	var help: Array = []
	if own_home and float(inf.home_boost) > 0.0:
		help.append("+%d %% starting money" % int(float(inf.home_boost) * 100.0))
	if own_home and int(sysd.get("home_spares", 0)) > 0:
		help.append("+%d spare ship" % int(sysd.home_spares))
	if own_home and sysd.get("home_scout", false):
		help.append("neighbours scouted")
	lines.append(["%s · %d km across%s" % [inf.rarity, int(inf.size_km), ("\nrough home: " + ", ".join(help)) if not help.is_empty() else ""], 12, Color(0.7, 0.75, 0.85)])
	var ph = galaxy.get("phenomena")
	if ph and sysd.has("devour_at"):
		if ph.devoured(sysd):
			lines.append(["EATEN: now a lone black hole. No ship gets out.", 13, _level_col(5)])
		elif galaxy.is_known(my_t, sys_id):
			var left: float = ph.meal_left(sysd)
			var bar := "#".repeat(int(round(left * 20.0))) + "-".repeat(20 - int(round(left * 20.0)))
			lines.append(["Left to eat: %d %%  [%s]" % [int(left * 100.0), bar], 13, _level_col(4)])
		else:
			lines.append(["Left to eat: scout it to know", 12, _level_col(4)])
	if ph and ph.seeds.has(sys_id) and ph.seed_seen.has("%d:%d" % [my_t, sys_id]):
		var sp: float = ph.seed_progress(sysd)
		var till := StrangeWarn.left(ph, sys_id)
		lines.append([StrangeWarn.head(till) if till >= 0.0 else "Turning to STRANGE MATTER: %d %%%s" % [int(sp * 100.0), " (star converted: strangelet wind)" if sp >= 0.6 else ""], 13, _level_col(5)])
		if own_home:
			lines.append(["   " + StrangeWarn.BASE_SAFE, 12, Color(0.75, 0.8, 0.9)])
	if galaxy.is_lone_hole(sys_id):
		lines.append([SystemTypes.LONE_HOLE_LINE, 13, _level_col(5)])
	if not seen:
		lines.append(["Minerals: tends to hold %s" % _mat_names(inf.common), 13, Color(0.85, 0.88, 0.95)])
	else:
		lines.append(["Minerals (%s): %s" % [inf.amount, _mat_names(inf.common)], 13, Color(0.85, 0.88, 0.95)])
	if seen and (not inf.uncommon.is_empty() or not inf.rare.is_empty()):
		var parts: Array = []   # only the lists that have something (clarity audit: no "rare -")
		if not inf.uncommon.is_empty():
			parts.append("uncommon " + _mat_names(inf.uncommon))
		if not inf.rare.is_empty():
			parts.append("rare " + _mat_names(inf.rare))
		lines.append(["   " + " · ".join(parts), 13, Color(0.75, 0.8, 0.9)])
	var home_word := ("your home" if not _watching() else "home of " + _whose()) if own_home else "enemy home"
	var is_home: bool = not sysd.homes.is_empty()
	var tr_line: String = "not scouted"
	if seen:
		if sysd.get("merchant", false):
			tr_line = str(inf.traders)
		elif is_home and (went or own_home):
			tr_line = "none here (%s)" % home_word
		else:
			tr_line = "none here"
	var pi_line: String = "not scouted"
	if went or own_home:
		pi_line = ("raids possible (%s)" % home_word) if is_home else str(inf.pirates).get_slice(" (", 0)
	if went and not is_home:   # after a visit only (vision, 19 Dec): the nests that still stand
		var stand: int = galaxy.nests_known(my_t, sys_id).size()
		if stand > 0:
			pi_line += " (%d nest%s%s)" % [stand, "" if stand == 1 else "s", "" if galaxy.watched(my_t, sys_id) else ", " + AS_LAST_SEEN]
	elif seen and not is_home:   # scouted by your home's help: the skulls its map shows (vision, 25 Dec)
		var stand: int = galaxy.nests_known(my_t, sys_id).size()
		if stand > 0:
			pi_line = "%d nest%s, not visited" % [stand, "" if stand == 1 else "s"]
	lines.append(["Traders: %s" % tr_line, 12, Color(0.85, 0.88, 0.95)])
	lines.append(["Pirates: %s" % pi_line, 12, Color(0.85, 0.88, 0.95)])
	var hz: Array = []
	for h in inf.hazards:
		hz.append(h[0])
	lines.append(["Hazards: %s" % (", ".join(hz) if not hz.is_empty() else "none"), 12, Color(1.0, 0.8, 0.6) if not hz.is_empty() else Color(0.75, 0.9, 0.8)])
	if not full:
		lines.append(["Hold CTRL for details", 11, Color(0.6, 0.65, 0.75)])
	else:
		lines.append(["", 6, Color.WHITE])
		lines.append([str(inf.desc), 12, Color(0.85, 0.88, 0.95)])
		if str(inf.real) != "":
			lines.append(["Real: " + str(inf.real), 11, Color(0.65, 0.72, 0.85)])
		for h in inf.hazards:
			lines.append(["• %s: %s" % [h[0], h[1]], 13, Color(1.0, 0.82, 0.65)])
		for f in (inf.features if seen else []):
			lines.append(["• %s: %s" % [f[0], f[1]], 13, Color(0.8, 0.85, 1.0)])
		for p in place_lines(sys_id, my_t):
			lines.append(["• %s: %s" % [p[0], p[1]], 13, Color(0.8, 0.85, 1.0)])
		if not seen:
			lines.append(["• Finds, traders, pirates: not scouted (visit it)", 13, Color(0.8, 0.85, 1.0)])
		for r in (inf.rare_matter if seen else []):
			lines.append(["• %s: %s" % [r[0], r[1]], 13, Color(0.95, 0.85, 1.0)])
		if not inf.planets.is_empty():
			lines.append(["Worlds: %s" % ", ".join(inf.planets), 12, Color(0.8, 0.82, 0.88)])
	return lines


## A line a little too long for one row breaks into two even ones, never with
## one word alone on the second (vision 23 Dec).
func _two_even(t: String, w: float, size: int) -> String:
	var width := func(x: String) -> float: return _font.get_string_size(x, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var all: float = width.call(t)
	if t.contains("\n") or all <= w or all > w * 1.9:
		return t
	var words := t.split(" ")
	for k in range(1, words.size()):
		var a := " ".join(words.slice(0, k))
		if width.call(a) >= all * 0.5:
			return a.strip_edges() + "\n" + " ".join(words.slice(k)).strip_edges() if width.call(a) <= w else t
	return t


func _draw_card_lines(lines: Array, at: Vector2, w: float, vs: Vector2, gc: Color) -> void:
	# Measure (wrapped) and draw, no wider than its longest line.
	lines = lines.map(func(l): return [str(l[0]) if "\n" in str(l[0]) else _two_even(str(l[0]), w - 20.0, l[1]), l[1], l[2]])
	var longest := 0.0
	for l in lines:
		for part in str(l[0]).split("\n"):
			longest = maxf(longest, _font.get_string_size(part, HORIZONTAL_ALIGNMENT_LEFT, -1, l[1]).x)
	w = minf(w, longest + 26.0)
	var h := 12.0
	var heights: Array = []
	for l in lines:
		var lh: float = _font.get_multiline_string_size(str(l[0]), HORIZONTAL_ALIGNMENT_LEFT, w - 20.0, l[1]).y if str(l[0]) != "" else float(l[1])
		heights.append(lh)
		h += lh + 2.0
	h = minf(h, vs.y - at.y - 10.0)
	draw_rect(Rect2(at, Vector2(w, h)), Color(0.02, 0.03, 0.06, 1.0 if map_mode != 0 else 0.92))
	draw_rect(Rect2(at, Vector2(4, h)), gc)
	_ml_used.append(Rect2(at, Vector2(w, h)))   # map words keep off the card
	var y := at.y + 8.0
	for i in lines.size():
		var l: Array = lines[i]
		if y + heights[i] > at.y + h:
			break
		if str(l[0]) != "":
			draw_multiline_string(_font, Vector2(at.x + 12.0, y + l[1]), str(l[0]), HORIZONTAL_ALIGNMENT_LEFT, w - 20.0, l[1], -1, l[2])
		y += heights[i] + 2.0


## Features on the system map: outline + name, so they read without colour.
## Static clouds (nebulae, dust; the dominant region) are drawn as the
## shape the game measures (GalaxyGen.region_coverage's cell test), filled,
## so the map shows the region where it counts (vision: drawn = measured).
const CLOUD_MAP_GRID := 96
const SWEEP_COL := Color(0.85, 0.9, 1.0)


## Beams that sweep the system: their whole path as a pale region with a
## dashed edge, the beam where it is now, and arrowheads showing which way it
## goes (vision 23 Dec). A jet seen from above fills a wedge on each side; a
## ship near the plane is hit at the wedge's edges, one higher up inside it.
func _draw_sweeps(sys: Dictionary, to_map: Callable, centre: Vector2, r: float, ph) -> void:
	if ph == null:
		return
	var R: float = Gen.radius_of(sys)
	if "jets" in SystemTypes.T[sys.type].effects:
		for k in 2:
			var ends := PackedVector2Array()   # the far end all the way round its cone
			for n in 48:
				ends.append(to_map.call(PhenomenaArt.jet_dir_at(sys, Phenomena.JET_PERIOD * n / 48.0, 1.0, k) * R))
			ends.append(centre)
			var hull := Geometry2D.convex_hull(ends)
			draw_colored_polygon(hull, Color(SWEEP_COL, 0.12))
			for i in hull.size() - 1:
				draw_dashed_line(hull[i], hull[i + 1], Color(SWEEP_COL, 0.8), 1.5, 6.0)
			var pts := PackedVector2Array([centre])
			for n in range(1, 11):
				var fr := n / 10.0
				pts.append(to_map.call(ph.jet_dirs(sys, fr)[k] * R * fr))
			draw_polyline(pts, Color(SWEEP_COL, 0.95), 3.0)
			_ml_keep_line(pts)
			_sweeps.append([SweepWarn.NAME.jet, pts])
			var tip: Vector2 = pts[8]
			_sweep_head(tip, to_map.call(PhenomenaArt.jet_dir_at(sys, ph.clock() + 6.0, 0.8, k) * R * 0.8))
			_ml_beam(pts, SweepWarn.NAME.jet, Color(SWEEP_COL, 0.95))
	elif sys.type == "pulsar":
		var a0: float = TAU * fmod(ph.clock() / Phenomena.PULSAR_PERIOD, 1.0)
		var at := func(ang: float, fr: float) -> Vector2: return to_map.call(Vector3(cos(ang), 0, sin(ang)) * R * fr)
		draw_circle(centre, r, Color(SWEEP_COL, 0.06))
		var fan := atan(Phenomena.PULSAR_WIDE)
		for a: float in [a0, a0 + PI]:   # one beam from each pole
			draw_colored_polygon(PackedVector2Array([centre, at.call(a - fan, 1.0), at.call(a + fan, 1.0)]), Color(SWEEP_COL, 0.6))
			draw_line(centre, at.call(a, 1.0), Color(SWEEP_COL, 0.95), 2.0)
			_ml_keep_line(PackedVector2Array([centre, at.call(a, 1.0)]))
			_sweeps.append([SweepWarn.NAME.pulsar, PackedVector2Array([centre, at.call(a, 1.0)])])
			# Where it will be in the next 6 s: the arc ahead of it.
			var arc := PackedVector2Array()
			for n in 13:
				arc.append(at.call(a + TAU * 6.0 / Phenomena.PULSAR_PERIOD * n / 12.0, 0.8))
			draw_polyline(arc, Color(SWEEP_COL, 0.8), 1.5)
			_sweep_head(arc[11], arc[12], 0.0)
		_ml_beam(PackedVector2Array([centre, at.call(a0, 1.0)]), SweepWarn.NAME.pulsar, Color(SWEEP_COL, 0.95))


## A beam's name goes on its line: its box touches it, clear of every mark and
## name, or it reads as the name of the world beside it (vision, 28 Dec).
var _beam_at := {}      # name + beam -> [how far out, side]: it keeps its place while the beam turns
func _ml_beam(pts: PackedVector2Array, t: String, col: Color) -> void:
	_ml_q.append([pts[pts.size() - 1], 8.0, t, 12, col, true, false, pts, "%s%d" % [t, _sweeps.size()]])


func _beam_spot(pts: PackedVector2Array, t: String, key: String) -> Vector2:
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var half := Vector2(w * 0.5 + 2.0, 7.5)
	var others: Array = _ml_used.filter(func(u: Rect2) -> bool: return not u in _ml_beam_at)
	var tries: Array = [_beam_at[key]] if _beam_at.has(key) else []
	for gap: float in [12.0, 3.0]:   # well clear of the others, else just free
		for fr: float in [0.6, 0.7, 0.5, 0.8, 0.4, 0.88, 0.3]:
			for side: float in [1.0, -1.0]:
				tries.append([fr, side, gap])
	for k in tries.size():
		var x: float = tries[k][0] * (pts.size() - 1)
		var i := mini(int(x), pts.size() - 2)
		var n := (pts[i + 1] - pts[i]).orthogonal().normalized() * float(tries[k][1])
		var c := pts[i].lerp(pts[i + 1], x - i) + n * (absf(n.x) * half.x + absf(n.y) * half.y + 5.0)
		var r := Rect2(c - half, half * 2.0)
		var wide := r.grow(3.0 if k == 0 and _beam_at.has(key) else tries[k][2])
		if _ml_frame.encloses(r) and not others.any(func(u: Rect2) -> bool: return u.intersects(wide)) and not _ml_beam_at.any(func(u: Rect2) -> bool: return u.intersects(r)):
			_beam_at[key] = tries[k]
			_ml_used.append(r)
			return Vector2(c.x - w * 0.5, c.y + 4.5)
	_beam_at.erase(key)
	return Vector2.INF


## No name lies across a beam's line (vision 23 Dec).
func _ml_keep_line(pts: PackedVector2Array) -> void:
	for i in pts.size() - 1:
		var n := maxi(1, ceili(pts[i].distance_to(pts[i + 1]) / 6.0))
		for k in n:
			var r := Rect2(pts[i].lerp(pts[i + 1], (k + 0.5) / n) - Vector2(3, 3), Vector2(6, 6))
			_ml_used.append(r)
			_ml_beam_at.append(r)


## A small arrowhead `off` px beside a point, pointing the way it moves.
func _sweep_head(from: Vector2, to: Vector2, off := 9.0) -> void:
	var d := to - from
	if d.length() < 0.5:
		return
	d = d.normalized()
	var p := from + d * off
	var n := d.orthogonal()
	draw_colored_polygon(PackedVector2Array([p + d * 9.0, p + n * 5.0, p - n * 5.0]), SWEEP_COL)


## The swept ring of a binary centre, on the system map (one source).
static func binary_word(holes: bool) -> String:
	return "THE HOLES TURN · safe side moves" if holes else "SUNS SWING HERE"


const CLOUD_MAP_COL := {"belt": Color(0.62, 0.64, 0.68), "burn": Color(1.0, 0.55, 0.25), "dust": Color(0.78, 0.66, 0.48), "soot": Color(0.72, 0.36, 0.3), "jet_lobe": Color(0.62, 0.52, 1.0), "boson_cloud": Color(0.45, 0.85, 0.7), "nebula_emission": Color(0.95, 0.55, 0.75), "nebula_dark": Color(0.62, 0.55, 0.78), "nebula_ion": Color(0.45, 0.85, 1.0)}
var _mask_at := {}
var _cloud_masks := {}   # system id -> [PackedInt32Array cell kinds (-1 none), kinds Array]

func _cloud_mask(sys: Dictionary) -> Array:
	var key := int(sys.id)
	if sys.get("turns", false) and Time.get_ticks_msec() - int(_mask_at.get(key, 0)) > 20000:
		_mask_at[key] = Time.get_ticks_msec()   # a dust arm turns: drawn anew, a degree every 4 s
		_cloud_masks.erase(key)
		_anchor_cache.clear()
	if not _cloud_masks.has(key):
		_cloud_masks[key] = Gen.region_mask(sys, CLOUD_MAP_GRID)
	return _cloud_masks[key]



## The centre of the drawn map cell of `kind` nearest `near` (system-local),
## so a map label sits on its region, never in a hole or a shell's core.
var _anchor_cache := {}
## Other places well inside a region, apart from each other: where its word may lie
## when its deepest spot is taken.
var _parts_cache := {}
func _region_parts(sys: Dictionary, kind: String) -> Array:
	var ck := "%d:%s" % [int(sys.id), kind]
	if _parts_cache.has(ck):
		return _parts_cache[ck]
	var mk: Array = _cloud_mask(sys)
	var k: int = (mk[1] as Array).find(kind)
	var m: PackedInt32Array = mk[0]
	var G := CLOUD_MAP_GRID
	var R := Gen.radius_of(sys)
	var cells: Array = []
	for iz in range(3, G - 3):
		for ix in range(4, G - 4):
			if k < 0 or m[iz * G + ix] != k:
				continue
			var deep := 0
			for dz in range(-3, 4):
				for dx in range(-4, 5):
					deep += int(m[(iz + dz) * G + ix + dx] == k)
			if deep >= 40:   # of 63: the word lies on it
				cells.append([-deep, Vector3((ix + 0.5) / float(G) * 2.0 - 1.0, 0.0, (iz + 0.5) / float(G) * 2.0 - 1.0) * R * 1.1])
	cells.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out: Array = []
	for c: Array in cells:
		if out.size() < 12 and out.all(func(q: Vector3) -> bool: return q.distance_to(c[1]) > R * 0.12):
			out.append(c[1])
	_parts_cache[ck] = out
	return out


func _region_anchor(sys: Dictionary, kind: String, near: Vector3) -> Vector3:
	var ck := "%d:%s:%d:%d" % [int(sys.id), kind, roundi(near.x), roundi(near.z)]
	if _anchor_cache.has(ck):
		return _anchor_cache[ck]
	var mk: Array = _cloud_mask(sys)
	var k: int = (mk[1] as Array).find(kind)
	if k < 0:
		return near
	var m: PackedInt32Array = mk[0]
	var G := CLOUD_MAP_GRID
	var R := Gen.radius_of(sys)
	# Deep inside the region (most of its own cells around, so the word
	# has room on the band), nearest the biggest piece among the deepest.
	var best := near
	var bs := -INF
	for iz in G:
		for ix in G:
			if m[iz * G + ix] != k:
				continue
			var deep := 0
			for dz in range(-3, 4):
				for dx in range(-4, 5):
					var jx := ix + dx
					var jz := iz + dz
					if jx >= 0 and jz >= 0 and jx < G and jz < G and m[jz * G + jx] == k:
						deep += 1
			var p := Vector3((ix + 0.5) / float(G) * 2.0 - 1.0, 0.0, (iz + 0.5) / float(G) * 2.0 - 1.0) * R * 1.1
			var sc := float(deep) - Vector2(p.x - near.x, p.z - near.z).length() / (R * 0.05)
			if sc > bs:
				bs = sc
				best = p
	_anchor_cache[ck] = best
	return best


func _draw_cloud_regions(sys: Dictionary, to_map: Callable) -> void:
	var mk: Array = _cloud_mask(sys)
	var m: PackedInt32Array = mk[0]
	var kinds: Array = mk[1]
	if kinds.is_empty():
		return
	var G := CLOUD_MAP_GRID
	var R := Gen.radius_of(sys)
	var step := 2.2 * R / float(G)
	var o: Vector2 = to_map.call(Vector3(-1.1 * R, 0, -1.1 * R))
	var ox: Vector2 = to_map.call(Vector3(-1.1 * R + step, 0, -1.1 * R)) - o
	var oz: Vector2 = to_map.call(Vector3(-1.1 * R, 0, -1.1 * R + step)) - o
	var rock := [kinds.find("belt"), kinds.find("burn")].filter(func(i): return i >= 0)
	if not rock.is_empty():
		_ml_band = [m, rock, o, ox.x]
	# Drawn as one piece, built when the map or the clouds change (it was thousands of
	# small ones, worked out anew for every picture: a third of a picture's time).
	var key := [int(sys.id), int(_mask_at.get(int(sys.id), 0)), o, ox, oz]
	if _cloud_piece.is_empty() or _cloud_piece[0] != key:
		_cloud_piece = [key] + _build_cloud_piece(m, kinds, o, ox, oz)
	if not (_cloud_piece[1] as PackedInt32Array).is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _cloud_piece[1], _cloud_piece[2], _cloud_piece[3])


var _cloud_piece := []   # [key, indices, points, colours]


## Marching squares over the cell centres: smooth filled shape + outline.
static func _build_cloud_piece(m: PackedInt32Array, kinds: Array, o: Vector2, ox: Vector2, oz: Vector2) -> Array:
	var G := CLOUD_MAP_GRID
	var idx := PackedInt32Array()
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var fan := func(shape: PackedVector2Array, tint: PackedColorArray) -> void:
		var at := pts.size()
		pts.append_array(shape)
		cols.append_array(tint)
		for q in range(1, shape.size() - 1):
			idx.append_array(PackedInt32Array([at, at + q, at + q + 1]))
	for iz in G - 1:
		for ix in G - 1:
			var v := [m[iz * G + ix], m[iz * G + ix + 1], m[(iz + 1) * G + ix + 1], m[(iz + 1) * G + ix]]
			var code := 0
			var k := -1
			for c in 4:
				if v[c] >= 0:
					code |= 1 << c
					k = v[c]
			if code == 0:
				continue
			var col: Color = CLOUD_MAP_COL.get(kinds[k], Color(0.8, 0.8, 0.9))
			var corners := []
			var edges := []   # edge i lies between corner i and i+1
			for d: Vector2 in [Vector2(0.5, 0.5), Vector2(1.5, 0.5), Vector2(1.5, 1.5), Vector2(0.5, 1.5)]:
				corners.append(o + ox * (float(ix) + d.x) + oz * (float(iz) + d.y))
			for d: Vector2 in [Vector2(1.0, 0.5), Vector2(1.5, 1.0), Vector2(1.0, 1.5), Vector2(0.5, 1.0)]:
				edges.append(o + ox * (float(ix) + d.x) + oz * (float(iz) + d.y))
			# Corners inside, walking round the square with edge points between.
			var poly := PackedVector2Array()
			var lines: Array = []
			for c in 4:
				var inside: bool = (code >> c) & 1 == 1
				var nxt: bool = (code >> ((c + 1) % 4)) & 1 == 1
				if inside:
					poly.append(corners[c])
				if inside != nxt:
					poly.append(edges[c])
					lines.append(edges[c])
			var fill := PackedColorArray()
			fill.resize(poly.size())
			fill.fill(Color(col, 0.3))
			fan.call(poly, fill)
			for li in range(0, lines.size() - 1, 2):
				_soft_line(fan, lines[li], lines[li + 1], Color(col, 0.85), 1.5)
	return [idx, pts, cols]


## The shapes the engine's draw_line() makes of a thin smooth line (up to 2.5 px):
## the line at half its width and a soft rim round it (canvas_item_add_line, 4.7).
static func _soft_line(fan: Callable, from: Vector2, to: Vector2, col: Color, wide: float) -> void:
	var width := wide * 0.5
	var rim := 1.25 * minf(width, 1.0)
	var along := (from - to).normalized()
	var across := (from - to).orthogonal().normalized()
	var t := across * width * 0.5
	var bl := from + t
	var br := from - t
	var el := to + t
	var er := to - t
	var b := across * rim
	var b2 := along * rim
	var none := Color(col, 0.0)
	fan.call(PackedVector2Array([bl, br, er, el]), PackedColorArray([col, col, col, col]))
	fan.call(PackedVector2Array([bl, bl + b, el + b, el]), PackedColorArray([col, none, none, col]))
	fan.call(PackedVector2Array([br, br - b, er - b, er]), PackedColorArray([col, none, none, col]))
	fan.call(PackedVector2Array([bl, bl + b2, br + b2, br]), PackedColorArray([col, none, none, col]))
	fan.call(PackedVector2Array([el, el - b2, er - b2, er]), PackedColorArray([col, none, none, col]))
	fan.call(PackedVector2Array([bl, bl + b, bl + b + b2, bl + b2]), PackedColorArray([col, none, none, none]))
	fan.call(PackedVector2Array([br, br - b, br - b + b2, br + b2]), PackedColorArray([col, none, none, none]))
	fan.call(PackedVector2Array([el, el + b, el + b - b2, el - b2]), PackedColorArray([col, none, none, none]))
	fan.call(PackedVector2Array([er, er - b, er - b - b2, er - b2]), PackedColorArray([col, none, none, none]))


## Dev (MAP_ROUTE=1): the measured clear route first gate -> Outpost and
## the star keep-out the measure uses, drawn on a home's system map.
var _route_dbg := {}
func _draw_route_debug(sys: Dictionary, to_map: Callable, scale: float) -> void:
	if sys.homes.is_empty() or not sys.has("lane") or sys.get("links", []).is_empty():
		return
	var R := Gen.radius_of(sys)
	if not _route_dbg.has(int(sys.id)):
		var turn := Basis(Vector3.UP, float(sys.get("_turn", 0.0)))
		var al: Dictionary = sys.duplicate()
		al.features = sys.features.map(func(f):
			var c: Dictionary = f.duplicate()
			if c.has("pos"):
				c.pos = turn.inverse() * (c.pos as Vector3)
			return c)
		var g0: Vector3 = turn.inverse() * (sys.jumps[sys.links[0]] as Vector3)
		var op: Vector3 = turn.inverse() * (sys.outposts[sys.homes[0]] as Vector3)
		var arr: Vector3 = g0 - g0.normalized() * 850.0
		var lo_f := float(sys.get("_home_lo", 0.0))
		var pw: Array = []
		var pwo: Array = []
		var w: float = Gen.route_len(al, arr, op, true, lo_f, 0.012 * R, pw)
		var wo: float = Gen.route_len(al, arr, op, false, lo_f, 0.012 * R, pwo)
		_route_dbg[int(sys.id)] = [pw.map(func(v): return turn * v), pwo.map(func(v): return turn * v), w / R, wo / R, lo_f]
	var d: Array = _route_dbg[int(sys.id)]
	for pair in [[d[1], Color(1, 0.9, 0.2)], [d[0], Color(0.2, 1, 1)]]:
		var pts := PackedVector2Array()
		for v in pair[0]:
			pts.append(to_map.call(v))
		if pts.size() >= 2:
			draw_polyline(pts, pair[1], 2.0, true)
	var c0: Vector2 = to_map.call(Vector3.ZERO)
	for k in 36:
		if k % 2 == 0:
			draw_arc(c0, float(d[4]) * R * scale, TAU * k / 36.0, TAU * (k + 1) / 36.0, 4, Color(1, 0.35, 0.3), 1.5)
	_ml(c0 + Vector2(0, float(d[4]) * R * scale), 4, "MEASURE KEEP-OUT", 11, Color(1, 0.5, 0.45))
	_text_c(c0 + Vector2(0, R * scale * 1.12), "cyan %.2f R round the region   yellow %.2f R without it" % [d[2], d[3]], 13, Color(0.9, 0.95, 1.0))


const OPENING_TURNS := "OPENING · turns"

## A dust ring's openings that move: an arrow along the band shows which way,
## a word says so (the ones that stay are simply holes in the drawing).
func _draw_turning(a: Dictionary, to_map: Callable, now: float) -> void:
	var col := Color(0.75, 0.95, 1.0, 0.95)
	var holes := WindArm.holes_at(a, now)
	for k in range(a.holes.size(), holes.size()):
		var ang := atan2(float(holes[k].y), float(holes[k].x))
		var pts := PackedVector2Array()
		for i in 9:
			var b := ang + lerpf(-0.13, 0.16, i / 8.0)
			pts.append(to_map.call(Vector3(cos(b), 0, sin(b)) * float(a.ring)))
		draw_polyline(pts, col, 2.0, true)
		var along := (pts[8] - pts[7]).normalized()
		var side := along.orthogonal()
		draw_colored_polygon(PackedVector2Array([pts[8] + along * 8.0, pts[8] + side * 5.0, pts[8] - side * 5.0]), col)
		var w := OPENING_TURNS
		var at: Vector2 = to_map.call(Vector3(cos(ang), 0, sin(ang)) * (float(a.ring) + float(a.w0) * 1.25))
		_ml(at, -_font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x * 0.5, w, 11, col)


## A wide binary's two discs, told apart without colour as on the sky: two winding
## arms round the first sun, broken rings round the second.
## A way through, straight and open: a dashed line with an arrow at both ends. Its
## name comes only to who points at it, like a dust ring's openings (not at its
## tips: a gate may lie there).
func _draw_opening(from: Vector2, to: Vector2, wide: float) -> void:
	var along := (to - from).normalized()
	draw_dashed_line(from, to, Color(0.95, 0.98, 1.0), 2.0, 6.0)
	for tip: Array in [[from, -along], [to, along]]:
		var d: Vector2 = tip[1]
		draw_polyline(PackedVector2Array([tip[0] - d * 7.0 + d.orthogonal() * 6.0, tip[0], tip[0] - d * 7.0 - d.orthogonal() * 6.0]), Color(0.95, 0.98, 1.0), 2.0, true)
	for k: float in [0.2, 0.5, 0.8]:
		_note(from.lerp(to, k), "OPENING", "%d km wide" % roundi(wide / 1000.0), Color("9fd8ff"))


func _draw_twin(a: Dictionary, to_map: Callable, scale: float) -> void:
	for k in 2:
		var pts := PackedVector2Array()
		for i in 25:
			var u := i / 24.0
			var rho := lerpf(float(a.disc[0]) * 1.12, float(a.disc[1]) * 0.94, u)
			pts.append(to_map.call(Vector3.RIGHT.rotated(Vector3.UP, PI * k - float(a.phase) + log(rho / float(a.disc[1])) * 2.5) * rho))
		draw_polyline(pts, Color(1.0, 0.82, 0.66, 0.85), 3.0, true)
	var c: Vector2 = to_map.call(Vector3(a.second.x, 0.0, a.second.y))
	for ring in 3:
		var rr := lerpf(a.second.z, a.second.w, (ring + 0.55) / 3.0) * scale
		for k in 2:
			var from := 1.1 + ring * 2.3 + PI * k + 0.3
			draw_arc(c, rr, from, from + PI - 0.6, 20, Color(0.74, 0.92, 1.0, 0.85), 2.0, true)
	# The opening between the two. Its name is printed: the card speaks of it.
	var second := Vector3(a.second.x, 0.0, a.second.y)
	var out := second.normalized()
	var wide: float = second.length() - float(a.second.w) - float(a.disc[1])
	var mid := out * (float(a.disc[1]) + wide * 0.5)
	var side := out.cross(Vector3.UP) * float(a.disc[1]) * 1.1
	var ends: Array = [to_map.call(mid - side), to_map.call(mid + side)]
	_draw_opening(ends[0], ends[1], wide)
	_ml_keep_line(PackedVector2Array(ends))
	_ml_rank["OPENING"] = FETCH
	_ml(ends[0] if ends[0].x > ends[1].x else ends[1], 12.0, "OPENING", 12, Color("9fd8ff"))


## A flare star's ash front: its true crescent, an arrow outward and its name; the
## star itself tells which gate the next one takes (vision, 29 Dec).
func _draw_ash(sys: Dictionary, to_map: Callable, now: float) -> void:
	if not AshFront.here(sys):
		return
	_note(to_map.call(Vector3.ZERO), "FLARE STAR", "the ash of the next flare rolls to the gate to %s" % galaxy.system(AshFront.next_gate(sys)).name, Color(AshFront.COL))
	var f := AshFront.at_time(sys, now)
	if f.is_empty():
		return
	var pts := PackedVector2Array()
	var back := PackedVector2Array()
	for i in 33:
		var off := deg_to_rad(AshFront.WIDE) * (i / 32.0 - 0.5)
		var way := Vector3(cos(float(f.ang) + off), 0.0, sin(float(f.ang) + off))
		var w := AshFront.half_at(f, absf(off))
		pts.append(to_map.call(way * (float(f.r) + w)))
		back.append(to_map.call(way * (float(f.r) - w)))
	back.reverse()
	pts.append_array(back.slice(1, -1))
	draw_colored_polygon(pts, Color(AshFront.COL, 0.3))
	pts.append(pts[0])
	draw_polyline(pts, Color(AshFront.COL, 0.95), 1.5, true)
	var out := Vector3(cos(float(f.ang)), 0.0, sin(float(f.ang)))
	var tip: Vector2 = to_map.call(out * (float(f.r) + float(f.half) + 9000.0))
	var foot: Vector2 = to_map.call(out * (float(f.r) + float(f.half) + 1500.0))
	var d := (tip - foot).normalized()
	draw_line(foot, tip, AshFront.COL, 2.0, true)
	for sd in [2.5, -2.5]:
		draw_line(tip, tip + d.rotated(sd) * 6.0, AshFront.COL, 2.0, true)
	var words := "hides ships, at the gate to %s in %d s" % [galaxy.system(int(f.gate)).name, ceili(f.left)] if float(f.left) > 0.0 else "hides ships, at the gate to %s now" % galaxy.system(int(f.gate)).name
	_region_notes[AshFront.NAME] = words
	_ml(to_map.call(out * float(f.r)), 8.0, AshFront.NAME, 12, AshFront.COL)


## A woken star: a white fact, its light as wide as it is (vision, 29 Dec).
func _draw_woken(sys: Dictionary, to_map: Callable, scale: float, now: float) -> void:
	for w in sys.get("wake", []):
		var r := WakeStar.reach(w, now)
		if r <= 0.0:   # (its count is told near it alone: the system hears of it when it shines)
			continue
		var p: Vector2 = to_map.call(w.at)
		draw_circle(p, 3.5, Color.WHITE)
		draw_circle(p, r * scale, Color(1, 1, 1, 0.12))
		draw_arc(p, r * scale, 0, TAU, 64, Color(1, 1, 1, 0.9), 1.5, true)
		_region_notes["STARLIGHT"] = "a star was woken: ore in its light is cut %s, all see who is there" % WakeStar.times()
		# Under the light's own ring: beside the star it ran on from a gate's name (vision, 29 Dec).
		_ml(p + Vector2(0, r * scale), 8.0, "STARLIGHT " + WakeStar.left(w, now), 12, Color.WHITE, true, true)


func _draw_features(sys: Dictionary, to_map: Callable, scale: float, now: float, known := true) -> void:
	var seen := {}
	_draw_cloud_regions(sys, to_map)
	if LightEcho.here(sys):
		var er := LightEcho.front(sys, now)
		if er < Gen.radius_of(sys):   # the ring of light, on its way out
			draw_arc(to_map.call(Vector3.ZERO), er * scale, 0, TAU, 96, Color(LightEcho.COL, 0.9), 2.5, true)
	_draw_ash(sys, to_map, now)
	_draw_woken(sys, to_map, scale, now)
	for fr in RockRing.fronts(sys, now) if known else []:   # thrown rock on its way out, its gaps open
		var gs: Array = RockRing.gaps(sys, fr[0])
		for k in gs.size():
			var a0: float = float(gs[k]) + RockRing.GAP
			draw_arc(to_map.call(Vector3.ZERO), float(fr[1]) * scale, a0, a0 + fposmod(float(gs[(k + 1) % gs.size()]) - RockRing.GAP - a0, TAU), 48, Color(RockRing.COL, 0.9), 2.5, true)
	if OS.has_environment("MAP_ROUTE"):
		_draw_route_debug(sys, to_map, scale)
	for f in sys.features:
		if f.kind in ["rings", "gas_flash", "consumed", "lagrange"]:
			continue
		if f.has("arm") and f.arm.has("disc"):
			_draw_twin(f.arm, to_map, scale)
		if f.has("arm") and f.arm.has("ring"):
			_draw_turning(f.arm, to_map, now)
			var stay: int = f.arm.holes.size()
			var holes := WindArm.holes_at(f.arm, now)
			for k in holes.size():   # one that stays is a hole in the drawing: it says so only to who points at it
				var ang := atan2(holes[k].y, holes[k].x)
				var wide := "%d km wide" % roundi(holes[k].z * 2.0 / 1000.0)
				if k >= stay:
					_region_notes[OPENING_TURNS] = wide
				_note(to_map.call(Vector3(cos(ang), 0.0, sin(ang)) * float(f.arm.ring)), OPENING_TURNS if k >= stay else "OPENING", wide, Color("9fd8ff"))
		if Gen.static_cloud(f) or f.has("arm"):
			# Drawn as its measured shape above; one label per kind, at the biggest.
			var fd0: Dictionary = SystemTypes.FEATURES.get(f.kind, {})
			var nm: String = fd0.get("name", f.kind)
			if not seen.has(nm):
				var big: Dictionary = f
				for g2 in sys.features:
					if Gen.static_cloud(g2) and str(g2.kind) == str(f.kind) and float(g2.radius) > float(big.radius):
						big = g2
				seen[nm] = true
				# The world's word for it (one name, vision), on the region itself:
				# the drawn cell of this kind nearest its biggest piece (a shell's
				# centre is empty space).
				var word: String = PhenomenaArt.region_name(str(f.kind), str(sys.type), big.get("shell", false))
				if word == "":
					word = nm.to_upper()
				if f.has("arm") and f.arm.has("disc"):
					word = PhenomenaArt.TWIN_WORD
				if known:   # from afar the card is silent about it, too
					_region_notes[word] = SystemTypes.feature_note(str(f.kind))
				# Centred on its deepest spot, so the word lies on the band.
				var ww := _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				_ml_rank[word] = rank_of_kind(str(f.kind))
				_ml_alts[word] = _region_parts(sys, str(f.kind)).map(func(q: Vector3) -> Vector2: return to_map.call(q))
				_ml(to_map.call(_region_anchor(sys, str(f.kind), big.pos)), -ww * 0.5, word, 12, Color(0.85, 0.87, 0.98, 0.9))
			continue
		if not known and not str(f.kind) in ["companion", "world_tail"]:
			continue   # small or unusual things wait for a visit (a companion star is seen from afar)
		var fd: Dictionary = SystemTypes.FEATURES.get(f.kind, {})
		var c: Vector2 = to_map.call(Gen.feature_pos(f, now))
		var rr: float = maxf(5.0, float(f.get("radius", 300.0)) * scale)
		var col := Color(0.85, 0.85, 0.95, 0.7)
		match f.kind:
			"cosmic_string":
				draw_line(to_map.call(f.a), to_map.call(f.b), Color(1.0, 0.95, 0.85, 0.9), 1.5)
			"dyson_plates":
				for pl in f.plates:
					var pw := 5.0 if pl.get("live", false) else 2.0
					draw_rect(Rect2(to_map.call(pl.pos) - Vector2(pw, pw), Vector2(pw, pw) * 2.0), Color(1.0, 0.75, 0.35) if pw > 2.0 else Color(0.7, 0.68, 0.62))
				continue
			"companion":
				draw_circle(c, maxf(3.0, f.radius * scale), Color("ffb070"))
				if not f.get("wide", false):   # its gas streams over
					draw_line(c, to_map.call(Vector3.ZERO), Color(1.0, 0.7, 0.45, 0.5), 1.0)
			"radiation_belt":
				# Its measured shape (vision 19 Dec): the torus's footprint round
				# its world, filled like every other region, edges drawn.
				var ri := float(f.get("inner", float(f.radius) * 0.5)) * scale
				var ro := float(f.radius) * scale
				draw_arc(c, (ri + ro) * 0.5, 0, TAU, 40, Color(Clarity.AMBER, 0.24), maxf(ro - ri, 1.0))
				draw_arc(c, ro, 0, TAU, 40, Color(Clarity.AMBER, 0.8), 1.0)
				draw_arc(c, ri, 0, TAU, 40, Color(Clarity.AMBER, 0.5), 1.0)
			"mag_field":
				draw_circle(c, rr, Color(MagField.COL, 0.12))
				draw_arc(c, rr, 0, TAU, 96, Color(MagField.COL, 0.8), 1.5)
				# Under its own rim: inside, the name stood at whatever small ring lay there.
				if known:
					_region_notes[MagField.WORD] = SystemTypes.feature_note("mag_field")
				_ml(c, rr + 2.0, MagField.WORD, 12, Color(MagField.COL.lerp(Color.WHITE, 0.4), 0.95), true, true)
				continue
			"charged_belt":
				var qi := float(f.inner) * scale
				var qo := float(f.radius) * scale
				draw_arc(c, (qi + qo) * 0.5, 0, TAU, 72, Color(0.45, 0.8, 1.0, 0.16), maxf(qo - qi, 1.0))
				draw_arc(c, qo, 0, TAU, 72, Color(0.55, 0.88, 1.0, 0.7), 1.0)
				draw_arc(c, qi, 0, TAU, 72, Color(0.55, 0.88, 1.0, 0.45), 1.0)
				var cw := "CHARGED BELT"
				if known:
					_region_notes[cw] = SystemTypes.feature_note("charged_belt")
				_ml(c + Vector2(0, (qi + qo) * 0.5), -_font.get_string_size(cw, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x * 0.5, cw, 12, Color(0.8, 0.94, 1.0, 0.95))
				continue
			GiantAsteroid.KIND:   # its own outline: two lumps
				var gx := (GiantAsteroid.at(f).basis.x * Vector3(1, 0, 1)).normalized()
				var way := Vector2(gx.x, gx.z)
				for lump in [[way * -3.0, 5.0], [way * 4.0, 3.2]]:
					draw_circle(c + lump[0], lump[1] + 1.0, Color.BLACK)
				for lump in [[way * -3.0, 5.0], [way * 4.0, 3.2]]:
					draw_circle(c + lump[0], lump[1], Color(0.78, 0.71, 0.62))
			"rogue_planet":
				draw_circle(c, maxf(4.0, float(f.radius) * scale), Color(0.45, 0.5, 0.6))
				draw_arc(c, maxf(4.0, float(f.radius) * scale), 0, TAU, 16, Color(0.85, 0.9, 1.0), 1.0)
			"world_tail":   # a wedge behind its world, open at the far end
				var back := Gen.comet_back(f, Gen.feature_pos(f, now))
				var across := back.cross(Vector3.UP).normalized()
				var at: Vector3 = Gen.feature_pos(f, now)
				var root := across * Gen.comet_tail_r(f, 0.0)
				var tip := across * Gen.comet_tail_r(f, 1.0)
				var end := at + back * float(f.tail)
				draw_colored_polygon(PackedVector2Array([to_map.call(at + root), to_map.call(end + tip), to_map.call(end - tip), to_map.call(at - root)]), Color(0.7, 0.85, 1.0, 0.28))
				draw_line(to_map.call(at + root), to_map.call(end + tip), Color(0.8, 0.92, 1.0, 0.85), 1.5, true)
				draw_line(to_map.call(at - root), to_map.call(end - tip), Color(0.8, 0.92, 1.0, 0.85), 1.5, true)
				for k in 7:   # no name lies on a wedge (vision, 29 Dec)
					var wide := maxf(Gen.comet_tail_r(f, k / 6.0) * scale, 2.0) * 0.8
					_ml_used.append(Rect2(to_map.call(at.lerp(end, k / 6.0)) - Vector2(wide, wide), Vector2(wide, wide) * 2.0))
			"primordial_bh", "wandering_bh", "antimatter":
				draw_circle(c, 3.5, Color.BLACK)
				draw_arc(c, maxf(5.0, float(f.get("kill", 60.0)) * scale), 0, TAU, 16, Color(0.95, 0.9, 1.0), 1.5)
				draw_arc(c, rr, 0, TAU, 32, Color(0.85, 0.85, 1.0, 0.35), 1.0)
			"belt" when f.has("trio"):   # its three clusters, ringed and named
				for at: Vector3 in BeltField.trio_spots(f):
					draw_arc(to_map.call(at), float(f.trio.r) * scale, 0, TAU, 48, Color(0.9, 0.9, 0.86, 0.9), 2.0, true)
					_ml(to_map.call(at), float(f.trio.r) * scale + 2.0, PhenomenaArt.ORE_NAME, 12, Color(0.92, 0.92, 0.88), true, true)
					_note(to_map.call(at), PhenomenaArt.ORE_NAME, PhenomenaArt.ORE_LINE.get_slice(" · ", 1), Color(0.92, 0.92, 0.88))
			"belt" when f.has("split"):   # a broken planet's two halves, the way between them open
				var sp: Dictionary = f.split
				for e: float in [-1.0, 1.0]:
					var half := PackedVector2Array()
					for k in 13:
						var u := PI * k / 12.0
						half.append(to_map.call((sp.at as Vector3) + sp.side * e * (float(sp.open) + sin(u) * float(sp.body)) + sp.dir * cos(u) * float(sp.body)))
					draw_colored_polygon(half, Color(0.72, 0.6, 0.5))
					draw_line(half[0], half[12], Color(1.0, 0.62, 0.3), 2.0)
				# The way through: a dashed line across the rock with an arrow at both ends.
				var far: float = float(f.width) * 0.5 + 9000.0
				var from: Vector2 = to_map.call((sp.at as Vector3) - sp.dir * far)
				var to: Vector2 = to_map.call((sp.at as Vector3) + sp.dir * far)
				_draw_opening(from, to, float(sp.open) * 2.0)
			_:
				# Dotted outline for soft volumes (nebulae, storms, radiation).
				# (Standing belts are filled at their true shape already.)
				for k in (0 if BeltField.is_wall(f) else 20):
					if k % 2 == 0:
						draw_arc(c, rr, TAU * k / 20.0, TAU * (k + 1) / 20.0, 3, col, 1.0)
		var name: String = fd.get("name", f.kind)
		# A belt's map word is its world name (ROCK RING, SHATTERED BELT).
		if str(f.kind) in ["belt", "burn_ring"]:
			name = PhenomenaArt.belt_name(f)
		if f.get("wide", false):
			name = "Second sun"
		if known:
			_region_notes[name.to_upper()] = SystemTypes.feature_note(str(f.kind)) if not f.get("wide", false) else "Burns you close by and kills on touch."
		_ml_rank[name.to_upper()] = rank_of_kind(str(f.kind))
		if f.has("trio"):   # by the middle of one of its bands
			var turn: float = float(f.trio.turn) + PI / 3.0
			c = to_map.call(Vector3(cos(turn), 0, sin(turn)) * float(f.trio.dip[0]))
			rr = float(f.trio.band) * scale
		if f.has("split"):   # by its two halves, not round the star
			c = to_map.call(f.split.at)
			rr = 12.0
		if str(f.kind) == "world_tail":
			if int(f.link) != int(Gen.CHAIN_WORLDS / 2):
				continue   # the chain's name stands at its middle, or by the next tail with room
			var tails: Array = sys.features.filter(func(x): return x.kind == "world_tail")
			tails.sort_custom(func(x, y): return absi(int(x.link) - int(f.link)) < absi(int(y.link) - int(f.link)))
			var marks: Array = tails.map(func(x): return to_map.call(Phenomena.tail_mark(x, now)))
			c = marks[0]
			_ml_alts[CHAIN_WORD] = marks.slice(1)
			rr = 10.0
		if not seen.has(name):
			seen[name] = true
			# (A string's radius is half its length: the word belongs on the line.)
			_ml(c, 8.0 if str(f.kind) == "cosmic_string" else rr + 4, name.to_upper(), 12, Color(0.85, 0.87, 0.98, 0.9), true, true)
		elif rr > 20.0 and str(f.kind) == "ion_storm":   # the second storm says its name too, where there is room
			_ml(c, rr + 4, name.to_upper(), 12, Color(0.85, 0.87, 0.98, 0.9), false, true)
	# Wormholes, when open.
	var ws: Array = galaxy.data.get("wormholes", [])
	for w in ws:
		var forming: bool = now >= float(w.get("warn", w.open)) and now < float(w.open)
		if not forming and (now < float(w.open) or now >= float(w.close)):
			continue
		for end in [["a", "pos_a", "b"], ["b", "pos_b", "a"]]:
			if int(w[end[0]]) == sys.id and w.has(end[1]):
				var c2: Vector2 = to_map.call(w[end[1]])
				var wc := Color(0.9, 0.85, 1.0, 0.5 if forming else 1.0)
				if forming:
					for k in 8:
						if k % 2 == 0:
							draw_arc(c2, 7.0, TAU * k / 8.0, TAU * (k + 1) / 8.0, 4, wc, 2.0)
				else:
					draw_arc(c2, 7.0, 0, TAU, 16, wc, 2.0)
					draw_arc(c2, 3.0, 0, TAU, 8, wc, 1.0)
				var dest: String = "far side" if w.a == w.b else galaxy.system(int(w[end[2]])).name
				var label := ("wormhole forming (%d s)" % int(float(w.open) - now)) if forming else "wormhole > " + dest
				_ml(c2, 10, label.to_upper(), 12, wc)
				_note(c2, "WORMHOLE TO %s" % dest.to_upper(), "Open all match." if w.get("kind", "") == "permanent" else SystemTypes.feature_note("wormhole"), Color(0.9, 0.85, 1.0))


# --- Galaxy map -----------------------------------------------------------------

const MAP_FOOTER := "Hold TAB and point at a system for its notes (with CTRL: full detail)."
## What the marks on the galaxy map mean, each beside its own drawing.
const LEGEND := [["ships", "your ships"], ["home", "a team's home"], ["seen", "ships in sight"], ["core", "a Core"],
	["dash", "not visited yet"], ["fire", "yours under fire"], ["nest", "pirate nest"], ["shop", "Exchange"]]
const LEGEND_ROW := 24.0
var _map_x := Vector2.ZERO   # left and right end of the galaxy map's words


## Where you point on an open map; far away while the mouse still steers.
func pointer() -> Vector2:
	return get_viewport().get_mouse_position() if map_mode != 0 and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED else Vector2(-1e6, -1e6)


## Where the freed pointer starts: between the marks, on none of them.
func map_middle() -> Vector2:
	return get_viewport_rect().size * 0.5 + Vector2(0, 20)


## [map side, height under it for the footer]: the panel holds every footer line
## and ends on the screen (audit 23 Dec: the third line hung out at 1280x720).
static func map_fit(font: Font, vs: Vector2) -> Vector2:
	var side := minf(vs.x, vs.y) * 0.8
	var foot := 0.0
	for k in 40:
		foot = 8.0 + font.get_multiline_string_size(MAP_FOOTER, HORIZONTAL_ALIGNMENT_LEFT, side, 12).y + 6.0 + LEGEND_ROW * 2.0
		if vs.y * 0.5 + 20.0 + side * 0.5 + foot <= vs.y - 6.0:
			break
		side -= 8.0
	return Vector2(side, foot)


## The words in lines no wider than `w`.
static func wrap_words(font: Font, text: String, size: int, w: float) -> Array[String]:
	var out: Array[String] = [""]
	for word in text.split(" ", false):
		var trial := (out[-1] + " " + word).strip_edges()
		if out[-1] != "" and font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > w:
			out.append(word)
		else:
			out[-1] = trial
	return out


## Centred words slid sideways so they end inside the map.
static func inside_x(x: float, w: float, ends: Vector2) -> float:
	return clampf(x, ends.x + w * 0.5, maxf(ends.x + w * 0.5, ends.y - w * 0.5))


func _text_map(p: Vector2, text: String, size: int, col: Color) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := Vector2(inside_x(p.x, w, _map_x), p.y)
	_text_c(at, text, size, col)
	_gm_words.append(Rect2(at.x - w * 0.5, at.y - size, w, size + 3.0))


var _gm_words: Array[Rect2] = []   # words and marks of the galaxy map, this frame
var gm_far: Array = []             # guard: [distance, its box] as printed

## How far it is along each lane: on its line, as near its middle as nothing
## else stands, or not at all (the gate's own note has it, too).
func _lane_words(pos: Callable) -> void:
	gm_far.clear()
	for l in galaxy.data.lanes:
		var a: Vector2 = pos.call(galaxy.system(l[0]))
		var b: Vector2 = pos.call(galaxy.system(l[1]))
		var t := "%.1f ly" % l[2]
		var half := Vector2(_font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x * 0.5 + 2.0, 7.5)
		var n := (b - a).orthogonal().normalized()
		if n.y > 0.0:
			n = -n
		var beside := absf(n.x) * half.x + absf(n.y) * half.y + 3.0
		for k in 26:
			var fr := 0.5 + 0.05 * ceili((k / 2) * 0.5) * (1 if (k / 2) % 2 == 0 else -1)
			var c := a.lerp(b, fr) + n * beside * (1.0 if k % 2 == 0 else -1.0)
			var r := Rect2(c - half, half * 2.0)
			if c.x - half.x < _map_x.x or c.x + half.x > _map_x.y or _gm_words.any(func(u: Rect2) -> bool: return u.grow(4.0).intersects(r)):
				continue
			_text_c(c + Vector2(0, 4.5), t, 12, Color(0.6, 0.8, 1.0, 0.8))
			_gm_words.append(r)
			gm_far.append([t, r])
			break


func _draw_galaxy_map(vs: Vector2) -> void:
	var team := _my_team()
	var centre := vs * 0.5 + Vector2(0, 20)
	var fit := map_fit(_font, vs)
	var size := fit.x
	draw_rect(Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 30), Vector2(size + 16, 30 + size + fit.y)), Color(0.02, 0.03, 0.06))
	PageWarn.page(Rect2(centre - Vector2(size, size) * 0.5 - Vector2(8, 30), Vector2(size + 16, 30 + size + fit.y)), PageWarn.top(vs))
	_map_x = Vector2(centre.x - size * 0.5 - 2.0, centre.x + size * 0.5 + 2.0)
	_text_c(centre + Vector2(0, -size * 0.5 - 10), "GALAXY  (light-years; M: close)", 16, Color(0.85, 0.9, 1.0))
	var span := 1.0
	for s in galaxy.data.systems:
		span = maxf(span, absf(s.ly.x))
		span = maxf(span, absf(s.ly.y))
	var scale := size * 0.40 / span
	# Every system's words (name, type, tl;dr, SOMETHING UNUSUAL: ~110 px
	# under its disc) end above the footer, and its marks (homes, YOU) stay
	# under the title (vision 19 Dec: Vetiril's tl;dr ran into the footer).
	for s0 in galaxy.data.systems:
		if s0.ly.y < 0.0:
			scale = minf(scale, (size * 0.5 - 112.0) / -float(s0.ly.y))
		elif s0.ly.y > 0.0:
			scale = minf(scale, (size * 0.5 - 50.0) / float(s0.ly.y))
	var pos := func(s: Dictionary) -> Vector2:
		return centre + Vector2(s.ly.x, -s.ly.y) * scale
	for l in galaxy.data.lanes:
		var a: Vector2 = pos.call(galaxy.system(l[0]))
		var b: Vector2 = pos.call(galaxy.system(l[1]))
		draw_line(a, b, Color(0.6, 0.8, 1.0, 0.5), 2.0)
	_gm_words.clear()
	var contacts: Array = galaxy.contacts.get(team, [])
	var mouse := pointer()
	var card_sys: int = galaxy.view_system
	system_marks.clear()
	for s in galaxy.data.systems:
		system_marks.append([pos.call(s), int(s.id)])
		if mouse.distance_to(pos.call(s)) < 30.0:
			card_sys = s.id
	card_of = card_sys
	for s in galaxy.data.systems:
		var p: Vector2 = pos.call(s)
		var known: bool = galaxy.is_known(team, s.id)
		_map_star(p, s, known, galaxy.type_known(team, s.id), galaxy.visited(team, s.id))
		if s.id == galaxy.view_system:
			_you_corners(p, 29.0)
		var tk: bool = galaxy.type_known(team, s.id)
		# One ground under all of a system's words: a lane's line stops at them.
		var says: Array = [[s.name, 15], [galaxy.type_name(s.id, team), 12]]
		for l in wrap_words(_font, str(galaxy.notes(s.id, team).get("tldr", "")), 12, 150.0) if tk else []:
			says.append([l, 12])
		if s.has("cool") and not galaxy.visited(team, s.id):
			says.append(["SOMETHING UNUSUAL", 12])
		var top := p.y + 32.0
		for l: Array in says:   # each line as wide as its words, none between them left out
			var wide: float = _font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, l[1]).x
			var tall := 20.0 if l[1] == 15 else 14.5
			draw_rect(Rect2(inside_x(p.x, wide, _map_x) - wide * 0.5 - 4.0, top, wide + 8.0, tall + 1.0), Color(0.02, 0.03, 0.06))
			top += tall
		_text_map(p + Vector2(0, 47), s.name, 15, Color(0.9, 0.92, 1.0))
		var low := 77.0
		_text_map(p + Vector2(0, 63), galaxy.type_name(s.id, team), 12, Color(0.7, 0.75, 0.85))
		if tk:
			low = 77.0
			# Wrapped: two systems side by side wrote into each other.
			for l in wrap_words(_font, str(galaxy.notes(s.id, team).get("tldr", "")), 12, 150.0):
				_text_map(p + Vector2(0, low), l, 12, _level_col(int(galaxy.info(s.id).get("level", 0))))
				low += 14.0
		# The standout is hinted, never named, until someone of yours goes
		# there (the scouting line names it).
		if s.has("cool") and not galaxy.visited(team, s.id):
			_text_map(p + Vector2(0, low), "SOMETHING UNUSUAL", 12, Clarity.ACT)
		if rules.get("survey"):
			for r in rules.survey.seen_by(team):
				if r.areas.any(func(a): return int(a.sys) == int(s.id)):
					var found: bool = int(r.on) == team
					var sc: Color = Clarity.glow(int(r.by) if found else int(r.on))
					for k in 12:
						draw_arc(p, 36.0, TAU * k / 12.0, TAU * (k + 0.55) / 12.0, 4, sc.lerp(Color.WHITE, 0.4), 3.0)
					_survey_plate(p + Vector2(0, -44), "%s SEES %s" % [Clarity.TEAM_NAMES[int(r.by) % 4], "YOU" if not _watching() else _whose()] if found else "SURVEY", sc)
					break
		if s.id == card_sys:
			draw_circle(p, 30.0, Color(1, 1, 1, 0.09))   # pointed at: a light ground, no ring
		if galaxy.visited(team, s.id):   # homes only where you have been (vision 19 Dec)
			for h in s.homes:
				TeamSign.draw(self, p + Vector2(-52, -14 - 29 * s.homes.find(h)), TeamSign.LEAST, h)
		if known:
			if not galaxy.nests_known(_my_team(), s.id).is_empty():
				skull(self, p + Vector2(-52, -14 - 29 * s.homes.size()), 9.0)   # where homes stand; no home has one
			if s.get("merchant", false):
				draw_circle(p + Vector2(-26, -18), 5.0, Color("d8d4c8"))
		# Ships: yours always, enemies your sensors see.
		var mine := 0
		var seen := {}   # team -> ships seen
		for id in arena.ships:
			var sh = arena.ships[id]
			if not sh.alive or sh.design.get("base", false) or galaxy.ship_system(sh) != s.id:
				continue
			if sh.team == team:
				mine += 1
			elif id in contacts and int(sh.team) != Finds.TEAM:   # an abandoned ship is no pirate
				var st := int(sh.team)
				seen[st] = int(seen.get(st, 0)) + 1
		var y := -4.0
		if mine > 0:
			_ship_count(p, mine, team)
		# Others by their shape, not in red: with four teams that says nothing.
		var row := 0
		for st: int in seen:
			var at := p + Vector2(-52, 15 + 29 * row)
			if st < 4 or st == Sides.TRADER:
				TeamSign.draw(self, at, TeamSign.LEAST, st)
			else:
				skull(self, at, 9.0)
			draw_string(_font, at + Vector2(16, 5), "%d" % seen[st], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
			row += 1
		_gm_words.append(Rect2(p - Vector2(30, 30), Vector2(60, 60)))
		if s.homes.size() + int(not seen.is_empty()) > 0:
			_gm_words.append(Rect2(p - Vector2(68, 30), Vector2(40, 60)))
	_lane_words(pos)
	var calls := {}   # system -> lines over it
	for h in arena.ships.values():
		if h.alive and h.team == team and h != _my_ship() and (h.get_meta("post_hit", false) or h.get_meta("ship_hit", false)):
			var hp: Vector2 = pos.call(galaxy.system(galaxy.ship_system(h)))
			# White: from a jump or two away nobody can put it right now, and amber says they can (vision, 29 Dec).
			draw_arc(hp, 33.0, 0, TAU, 32, Color.WHITE, 2.5, true)
			var call := "%s %s UNDER ATTACK" % [_whose(), h.mark_name().to_upper()] if FieldPost.is_post(h) else _ship_call(h)
			var up: int = calls.get(galaxy.ship_system(h), 0)
			calls[galaxy.ship_system(h)] = up + 1
			var half: float = _font.get_string_size(call, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x * 0.5 + 10.0
			var at_x: float = clampf(hp.x, _map_x.x + half, _map_x.y - half)
			if up == 0:   # tied to its system: two of them may be under fire
				draw_line(hp - Vector2(0, 33), hp - Vector2(0, 45), Color.WHITE, 2.0)
			_survey_plate(Vector2(at_x, hp.y - 50.0 - 21.0 * up), call, Color.WHITE)
	var known_cores: Dictionary = rules.cores_for(_my_team())
	var there := {}   # system -> Cores drawn at it
	for t in known_cores:
		var c: Dictionary = known_cores[t]
		if c.state in ["broken", "hidden", "vault"] or (int(t) != team and c.state == "home"):
			continue
		# Whose Core, by shape too: small diamonds told it by colour alone.
		var at_sys: int = Galaxy.core_system(galaxy, c)
		var p: Vector2 = pos.call(galaxy.system(at_sys)) + Vector2(42, 4 + 29 * int(there.get(at_sys, 0)))
		there[at_sys] = int(there.get(at_sys, 0)) + 1
		_icon(p, "diamond", 7.0, Clarity.glow(int(t)))
		TeamSign.draw(self, p + Vector2(24, 0), TeamSign.LEAST, int(t))
	if galaxy.type_known(team, card_sys):
		_draw_info_card(card_sys, Vector2(centre.x + size * 0.5 + 24.0, centre.y - size * 0.5 - 30.0), vs)
	# As many lines as it takes: map_fit makes room for them (audit 2, 29 Dec).
	draw_multiline_string(_font, centre + Vector2(-size * 0.5, size * 0.5 + 8),
		MAP_FOOTER,
		HORIZONTAL_ALIGNMENT_LEFT, size, 12, -1, Color(0.75, 0.8, 0.9))
	_draw_legend(Rect2(centre + Vector2(-size * 0.5, size * 0.5 + fit.y - LEGEND_ROW * 2.0 - 4.0), Vector2(size, LEGEND_ROW * 2.0)), team)


## Stars behind the galaxy map: few and faint, always the same ones.
func _map_sky(r: Rect2) -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = 11
	for k in 120:
		var big := dice.randf()
		draw_circle(r.position + Vector2(dice.randf(), dice.randf()) * r.size, 0.5 + 0.6 * big * big, Color(0.8, 0.88, 1.0, 0.08 + 0.26 * big))


## A system as its star looks from afar: its light, its kind. Grey while nobody
## knows it, a broken ring until one of yours has been there.
func _map_star(p: Vector2, s: Dictionary, known: bool, told: bool, been: bool) -> void:
	draw_circle(p, 24.0, Color(0.02, 0.03, 0.06, 0.8))
	var col: Color = Gen.TYPES[s.type].star if known or told else Color(0.5, 0.5, 0.6)
	var st: Dictionary = Gen.star_of(s) if known or told else {}
	if st.get("kind", "") == "hole":
		GalaxiesPanel.shine(self, p, 26.0, Color(col, 0.5))
		draw_circle(p, 9.0, Color.BLACK)
		draw_arc(p, 9.0, 0, TAU, 32, Color(1.0, 0.95, 0.85), 1.5, true)
	else:
		GalaxiesPanel.shine(self, p, 46.0 if been else 36.0, col)
		draw_circle(p, 8.0 if been else 6.0, col)
		draw_circle(p, 5.0 if been else 3.0, col.lerp(Color.WHITE, 0.6))
	if been:
		draw_arc(p, 20.0, 0, TAU, 40, Color(col, 0.9), 1.5, true)
	else:
		_dashes(p, 20.0)


func _dashes(p: Vector2, r: float) -> void:
	for k in 8:
		draw_arc(p, r, TAU * k / 8.0, TAU * (k + 0.5) / 8.0, 5, Color(0.7, 0.76, 0.86, 0.8), 1.5, true)


## How many of your ships are there: a dark plate, so that no star outshines it.
func _ship_count(p: Vector2, n: int, team: int) -> void:
	draw_circle(p, 10.0, Color(0.02, 0.03, 0.06, 0.92))
	draw_arc(p, 10.0, 0, TAU, 24, Clarity.glow(team), 1.5, true)
	draw_string(_font, p + Vector2(-10, 5), "%d" % n, HORIZONTAL_ALIGNMENT_CENTER, 20, 14, Color.WHITE)


## Where any team's sign may stand: its plain box.
func _any_sign(p: Vector2) -> void:
	var box := Rect2(p - Vector2.ONE * TeamSign.LEAST, Vector2.ONE * TeamSign.LEAST * 2.0)
	draw_rect(box, Color(0.1, 0.12, 0.17))
	draw_rect(box, Color(0.7, 0.76, 0.86), false, 1.5)


func _draw_legend(r: Rect2, team: int) -> void:
	for k in LEGEND.size():
		var p := r.position + Vector2(r.size.x * [0.0, 0.25, 0.52, 0.8][k % 4] + 14.0, LEGEND_ROW * (k / 4 + 0.5))
		var wide := 18.0
		match LEGEND[k][0]:
			"ships":
				_ship_count(p, 2, team)
			"home":
				_any_sign(p)
			"seen":
				_any_sign(p)
				draw_string(_font, p + Vector2(17, 5), "3", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
				wide = 30.0
			"core":
				_icon(p, "diamond", 7.0, Color(0.8, 0.85, 0.92))
			"dash":
				_dashes(p, 9.0)
			"fire":
				draw_arc(p, 9.0, 0, TAU, 24, Color.WHITE, 2.5, true)
			"nest":
				skull(self, p, 9.0)
			"shop":
				draw_circle(p, 5.0, Color("d8d4c8"))
		var says: String = LEGEND[k][1]
		if _watching():
			says = says.replace("yours", "one").replace("your ships", "their ships")
		draw_string(_font, p + Vector2(wide, 5), says, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.82, 0.87, 0.95))


# --- End of match --------------------------------------------------------------

var end_said: Array = []   # guard: the end page's words above the table

static func end_title(winner: int, mine: int, is_out: bool) -> String:
	if winner < 0:
		return "DRAW"
	if is_out:
		return "YOUR TEAM IS OUT"
	return "YOUR TEAM WINS" if winner == mine else "%s WINS" % Clarity.TEAM_NAMES[winner % 4]


func show_end() -> void:
	if _end:
		return
	# The flight is over: a picture over the whole display behind the board, so no
	# label sticks out from under it cut in half (vision 23 Dec 2026).
	var over := CanvasLayer.new()
	over.layer = 80   # over the store's panel, under the Esc menu
	add_child(over)
	var page := EndPage.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.add_child(page)
	var mine: int = int(_me().get("team", -1))   # -1: a watcher
	var w: int = rules.winner
	var is_out: bool = rules.out.has(mine)
	end_said = [end_title(w, mine, is_out)]
	if w >= 0:
		# Why, and for a team that is out who won.
		end_said.append_array([CoreWords.cause(mine, str(rules.out[mine]), mine), "%s WINS" % Clarity.TEAM_NAMES[w % 4]] if is_out else rules.out.keys().map(func(t: int) -> String: return CoreWords.cause(t, str(rules.out[t]), mine)))
	var lesson: bool = arena.controller.in_lesson()
	var leave := MenuLook.choice("Close this page" if lesson else "Back to the menu", "", true, 46)
	leave.name = "Leave"
	leave.custom_minimum_size.x = 280
	(leave.get_child(0).get_child(0) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	leave.pressed.connect(func():
		if lesson:   # its own last page comes then: one page at a time (vision, 29 Dec)
			over.hide()
			_end.hide()
			return
		Net.leave()
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	_end = page.build(self, end_said, w, mine, null if lesson else _keep_row(), leave)   # FIRST MATCH's galaxy is nothing to keep
	if lesson:
		leave.grab_focus.call_deferred()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Keep the map you just played. Only here: during a match the file would show
## you every home and system your team has not found.
func _keep_row() -> Control:
	var row := HBoxContainer.new()
	row.name = "Keep"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	var said := Label.new()
	said.name = "Said"
	var title := str(galaxy.recipe.get("title", ""))
	if title != "" and title in GalaxyLib.names():
		said.text = "Galaxy: %s (in your galaxies)" % title
		row.add_child(said)
		return row
	var edit := LineEdit.new()
	edit.name = "Name"
	edit.max_length = GalaxyLib.TITLE_MAX
	edit.custom_minimum_size = Vector2(260, 36)
	edit.text = title if title != "" else "Galaxy of %s" % galaxy.data.systems[0].name
	var save := Button.new()
	save.name = "Save"
	save.text = "Save this galaxy"
	save.pressed.connect(func():
		var name := edit.text.strip_edges()
		var why := ("you already have a galaxy with this name" if name in GalaxyLib.names() else GalaxyLib.save(galaxy.recipe, name))
		said.text = "Saved: play it again with Galaxy in the menu" if why == "" else "Not saved: " + why
		edit.visible = why != ""
		save.visible = why != "")
	for n in [edit, save, said]:
		row.add_child(n)
	return row


func _next_step(team: int) -> String:
	# G 2026-12-09 (Q37): no goal panel or step line in matches, "only when
	# the Core is gone". So: one line, only while your own Core is away.
	var c = rules.cores_for(team).get(team, null)
	if c == null:
		return ""
	if str(c.state) in ["dropped", "carried", "captured", "on_foot"]:
		var cd: float = float(c.get("countdown", 0.0))
		if c.get("holder", -1) >= 0 and cd > 0.0:
			return ""   # the Core's own line has the clock (vision, 24 Dec: 4:56 stood twice)
		if c.state == "carried" and arena.ships.has(c.carrier) and arena.ships[c.carrier].team == team:
			return "" if c.get("from", 0) != 0 else "bring your Core home to its vault"
		if c.state == "carried":
			return ""   # its line, its mark and the notice say who has it
		return "your Core is out of its vault: get it back"
	return ""

## Tangled space: the gold-lit way out. One marker per throat (or gate) on
## the shortest way to each linked system, named by where it leads.
func _draw_tangle_beacons(vs: Vector2) -> void:
	var s := _my_ship()
	if s == null or Clarity.walking:   # they stood between the rooms as if they named one (QA round 78)
		return
	var merged := {}
	for b in galaxy.tangle_beacons(s.global_position, galaxy.ship_system(s)):
		var k := "%d,%d,%d" % [roundi(b[0].x), roundi(b[0].y), roundi(b[0].z)]
		var nm: String = galaxy.system(b[1]).name
		if merged.has(k):
			merged[k][1] += " / " + nm
		else:
			merged[k] = [b[0], ("JUMP GATE > " if b[2] else "BEACON > ") + nm]
	var row := 0.0
	for k in merged:
		_waypoint(vs, merged[k][0], merged[k][1], Color("f0c060"), row)
		row -= 18.0   # arrows behind you share a screen edge: stack the names


## The YOU chip's place on the system map: up left, else the first corner that
## touches no name; the names placed after it keep off the chip and ring.
func _you_spot(p: Vector2, r: float, tw: float) -> Rect2:
	var d := r * 0.72 + 2.0
	var sz := Vector2(tw + 8.0, 17.0)
	var tries := [Vector2(-d - sz.x, -d - 15.0), Vector2(-d - sz.x, d - 2.0), Vector2(d, -d - 15.0), Vector2(d, d - 2.0),
		Vector2(-sz.x * 0.5, -r - 21.0), Vector2(-sz.x * 0.5, r + 4.0)]
	var best := Rect2(p + tries[0], sz)
	for o: Vector2 in tries:
		var c := Rect2(p + o, sz)
		if not _ml_used.any(func(u: Rect2): return u.intersects(c.grow(1.0))):
			best = c
			break
	_ml_used.append(best.grow(2.0))
	_ml_used.append(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0))
	_ml_rings_at.append_array([best, _ml_used[-1]])
	_you_box = best.merge(_ml_used[-1])
	return best


## The same YOU mark the ship card uses: a white ring with a dark edge and a
## "YOU" chip, the brightest thing on the map (vision, audit 2).
func _you_mark(p: Vector2, r: float, left := false) -> void:
	_you_ring(p, r)
	_you_chip(p, r, left)


## On the galaxy map a white ring says "under fire": there YOU stands at four corners.
func _you_corners(p: Vector2, r: float) -> void:
	for dark: bool in [true, false]:
		for k in 4:
			var d := Vector2(1 if k % 2 == 0 else -1, 1 if k < 2 else -1)
			var c := p + d * r
			draw_polyline([c - Vector2(d.x * 10.0, 0), c, c - Vector2(0, d.y * 10.0)], Color(0, 0, 0, 0.9) if dark else Color("fffbe8"), 5.0 if dark else 2.5)
	_you_chip(p, r)


func _you_ring(p: Vector2, r: float) -> void:
	draw_arc(p, r + 1.0, 0, TAU, 32, Color(0, 0, 0, 0.9), 5.0)
	draw_arc(p, r + 1.0, 0, TAU, 32, Color("fffbe8"), 2.5)


func _you_chip(p: Vector2, r: float, left := false) -> void:
	var you: String = "YOU" if not _watching() or _my_ship() == null else str(_my_ship().mark_name()).to_upper()
	var tw: float = _font.get_string_size(you, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var chip := Rect2(p + Vector2(r * 0.72 + 2.0, -r * 0.72 - 17.0), Vector2(tw + 8.0, 17.0))
	if left:   # system map: a corner of the ring free of names
		chip = _you_spot(p, r, tw)
	draw_rect(chip.grow(1.0), Color(0, 0, 0, 0.9))
	draw_rect(chip, Color("fffbe8"))
	draw_string(_font, chip.position + Vector2(4, 13), you, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.BLACK)

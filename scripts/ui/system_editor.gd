class_name SystemEditor
extends Control
## Inside one star system of the Galaxies screen (plan
## specs/galaxy-designer-plan.md, depth 2): take, move and size what is there,
## with the ship builder's hands (drag, wheel, right-click removes, Ctrl+Z) and
## its marks with Fix. A cloud region is one shape with handles; the real
## clouds come from the generator, in a worker, when the mouse is let go.
## Every change goes through GalaxiesPanel.change(), so Undo is one list.

signal closed

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Hud := preload("res://scripts/galaxy/galaxy_hud.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")
const BLUE := Color("8ccbff")
const PALE := Color("fffbe8")   # chosen, or look here (yellow is a team)
const STOP := Color("ff7a4d")
const DIM := Color(0.62, 0.7, 0.85)
const GRAB := 12.0            # px round a small piece that still take it
const MASK := 144
const ORE_COL := [Color(0.55, 0.6, 0.68), Color(0.86, 0.9, 0.96)]   # plain, rich
const DO := {"dust": "Slows you, and its grit hurts.", "nebula_ion": "Shields recharge slower.", "belt": "Cruise crawls in it. The gaps are the fast way."}
## The tray: id -> [name, what it does to a ship]. Keys 1 to 6.
const TRAY := {"cloud": ["Cloud", "Hides ships, slows them or holds back their shields: you pick what it is made of."],
	"belt": ["Rock ring", "Cruise crawls in it. Its gaps are the fast way."],
	"world": ["World", "Shots and ships can't pass it. You pick what kind."],
	"ore": ["Ore field", "Rocks to mine."],
	"station": ["Exchange", "Buys and sells. One in a system, never in a home."],
	"nest": ["Pirate nest", "Pirates live here and raid. Never in a home."]}
const NESTS_MAX := 3
const NESTS_APART := 0.09   # system radii: their signs and names side by side
const RIM := 1.12   # so far out a cloud in hand still snaps inside
const HINT := "Drag a piece to move it, turn the wheel to size it. You never set a height: clouds fill it from top to bottom."

static var _hinted := false

var panel: GalaxiesPanel
var index := 0
var map: Control
var buttons := {}             # id -> Button, for the scripted test
var held: Array = []          # the piece in hand: [kind, id], [] = none
var shapes: Array = []        # the regions, in the system's own frame
var places := {}              # recipe.systems[index].places, as being changed
var s := {}                   # the real system, from the generator
var marks: Array = []
var _bases := {}   # SystemEdit.bases of the picture
var status := ""

var name_boxes: Array[Rect2] = []   # the names on the map (test)
var draw_ms := 0.0            # the slowest drawing of the map so far (test)
var _steps := 0               # changes made in here: Undo goes no further back
var _redos := 0
var _tex: ImageTexture
var _fresh := false           # s, marks and the picture show this very recipe
var _task := -1
var _again := false
var _known := {}              # a Fix's {recipe, look}, so nobody looks twice
var _fixing := -1             # the mark a Fix is being looked for
var _over: Array = []         # the piece under the mouse
var _carry := ""              # a new piece on its way from the tray to the map
var _part := ""               # its handle: "from", "to", "gap0", ...
var _card := Rect2()          # the words beside the mouse, as drawn last
var _drag := {}               # {at, part, shapes, spot, moved}
var _pan_from: Variant = null
var _wheel_left := 0.0        # wheel turns become one Undo step
var _mouse := Vector2(-999, -999)
var _zoom := 1.0
var _pan := Vector2.ZERO
var _flash: Array = []
var _flash_left := 0.0
var _mark_hits: Array = []
var _mark_at := -1            # the mark clicked in the list
var _font: Font
var _head: Label
var _say_l: Label
var _hand: VBoxContainer
var _checks: VBoxContainer


func _init(p: GalaxiesPanel, i: int) -> void:
	panel = p
	index = i
	name = "SystemEditor"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	_font = get_theme_default_font()
	_build()
	if not _hinted:
		_hinted = true
		status = HINT
	_reread()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _process(dt: float) -> void:
	if _late and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_refresh()
	if _wheel_left > 0.0:
		_wheel_left -= dt
		if _wheel_left <= 0.0:
			_commit("Sized")
	if _flash_left > 0.0:
		_flash_left -= dt
		map.queue_redraw()


# --- The recipe and the real system -------------------------------------------------

func recipe() -> Dictionary:
	return panel.recipe


## The recipe changed: what the hands hold follows at once, the real system
## a moment later.
func _reread() -> void:
	_fresh = false
	places = recipe().systems[index].get("places", {}).duplicate(true)
	if not s.is_empty():
		var hand: Variant = SystemEdit.hand_shapes(recipe(), index, s)
		if hand != null:
			shapes = hand
	if not held.is_empty() and ((held[0] == "region" and held[1] >= shapes.size()) or held[0] != "region" and not held in pieces()):
		held = []   # it may be gone
	_look_under()
	_look()
	_refresh()


func _look() -> void:
	if _task >= 0:
		_again = true
		return
	_again = false
	var r := recipe().duplicate(true)
	var known := _known
	_known = {}
	_task = WorkerThreadPool.add_task(func():
		GalaxyLib.work.lock()
		# (a Fix has looked at its own result already)
		var got: Dictionary = known.look if not known.is_empty() and var_to_str(known.recipe) == var_to_str(r) else SystemEdit.look(r, index)
		var mk: Array = Gen.region_mask(got.s, MASK)
		var im := Image.create(MASK, MASK, false, Image.FORMAT_RGBA8)
		for k in mk[0].size():
			if mk[0][k] >= 0:
				im.set_pixel(k % MASK, k / MASK, Color(Hud.CLOUD_MAP_COL.get(mk[1][mk[0][k]], Color(0.8, 0.8, 0.9)), 0.5 * GalaxiesPanel.rim(k, MASK)))
		im.fix_alpha_edges()
		im.resize(MASK * 2 / 3, MASK * 2 / 3, Image.INTERPOLATE_LANCZOS)   # round edges, not steps
		im.resize(MASK * 4, MASK * 4, Image.INTERPOLATE_CUBIC)
		GalaxyLib.work.unlock()
		_seen.call_deferred(r, got, im), false, "system picture")


func _seen(r: Dictionary, got: Dictionary, im: Image) -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _again or var_to_str(r) != var_to_str(recipe()):
		s = got.s if s.is_empty() else s
		_look()
		return
	s = got.s
	marks = got.marks
	_bases = got.bases
	_tex = ImageTexture.create_from_image(im)
	_fresh = true
	if _drag.is_empty() and _wheel_left <= 0.0:
		shapes = SystemEdit.shapes(r, index, s)
		if not held.is_empty() and held[0] == "region" and held[1] >= shapes.size():
			held = []
		_look_under()
	_mark_at = -1
	_refresh()


func ready_now() -> bool:
	return _fresh and _fixing < 0 and _task < 0


func _change(r: Dictionary, said: String) -> void:
	_steps += 1
	_redos = 0
	status = said
	panel.change(r, said)
	_reread()


## What the hands did becomes one change.
func _commit(verb: String) -> void:
	_wheel_left = 0.0
	if held.is_empty():
		return
	var said := "%s: %s" % [title(held), verb.to_lower()]
	if verb == "Now this":
		said = "It is now: %s" % title(held).to_lower()
	if held[0] == "region":
		var was: Variant = SystemEdit.hand_shapes(recipe(), index, s)
		if was == null and not SystemEdit.closed(shapes[held[1]]) and verb != "Added":
			said += ". It is an even band now"
		_change(SystemEdit.with_shapes(recipe(), index, s, shapes), said + _together())
	else:
		var r := recipe().duplicate(true)
		r.systems[index]["places"] = GalaxyLib.clean_places(places, r.systems.size())[0]
		_change(r, said)


func _together() -> String:
	return ". Every home follows" if SystemEdit.shared(recipe(), index) else ""


func undo() -> void:
	_flush()
	if _steps > 0 and not panel._undo.is_empty():
		_steps -= 1
		_redos += 1
		panel.undo()
		status = "Undone"
		_reread()


func redo() -> void:
	_flush()
	if _redos > 0 and not panel._redo.is_empty():
		_steps += 1
		_redos -= 1
		panel.redo()
		status = "Done again"
		_reread()


func _flush() -> void:
	if _wheel_left > 0.0:
		_commit("Sized")


## FLY HERE at the spot under the mouse, else at the first gate.
func fly(by_mouse := false) -> void:
	_flush()
	var q := _off_map(_mouse)
	panel.fly_off([q.x, q.y] if by_mouse and _mouse.x > -900.0 and q.length() < 0.97 else null)


## What a flight must not lose, and back again.
func keep() -> Dictionary:
	return {"steps": _steps, "redos": _redos, "zoom": _zoom, "pan": _pan}


func take_back(k: Dictionary) -> void:
	_steps = k.steps
	_redos = k.redos
	_zoom = k.zoom
	_pan = k.pan
	_say("Back from your flight.")


func leave() -> void:
	_flush()
	closed.emit()
	queue_free()


# --- Pieces --------------------------------------------------------------------------

## Where a piece stands: x and z in system radii.
func spot(p: Array) -> Vector2:
	var R := Gen.radius_of(s)
	var flat := func(v: Vector3) -> Vector2: return Vector2(v.x, v.z) / R
	var by_hand := func(k: String) -> Variant: return places.get(k, {}).get(str(p[1]))
	match p[0]:
		"world":
			var h: Variant = by_hand.call("worlds")
			return Vector2(h[0], h[1]) if h != null else flat.call(s.planets[_world_ids().find(p[1])][0])
		"ore":
			var h: Variant = by_hand.call("ore")
			return Vector2(h[0], h[1]) if h != null else flat.call(s.pockets[_ore_ids().find(p[1])].pos)
		"more_world", "more_ore":
			var h: Array = places[p[0] + ("s" if p[0] == "more_world" else "")][p[1]]
			return Vector2(h[0], h[1])
		"gate":
			var h: Variant = by_hand.call("gates")
			var at: Vector2 = flat.call(s.jumps[p[1]])
			return Vector2.from_angle(float(h)) * at.length() if h != null else at
		"station":
			return Vector2(places.station[0], places.station[1]) if places.has("station") else flat.call(s.station)
		"nest":
			return Vector2(places.nests[p[1]][0], places.nests[p[1]][1]) if places.has("nests") else flat.call(s.nests[p[1]])
		"home":
			return flat.call(s.outposts[p[1]])
		"site":
			var w := int(s.sites[p[1]].world)
			var on := _site_world(p[1])
			if on.is_empty():
				return flat.call(s.planets[w][0])
			return spot(on) + flat.call(s.planets[w][0] - s.planets[_planet(on)][0])   # it goes along while its world is dragged
	return Vector2.ZERO


func pieces() -> Array:
	var out: Array = []
	if s.is_empty():
		return out
	if places.get("site", "") != LandingSites.NONE or SystemEdit.is_home(recipe(), index):
		for k in s.get("sites", []).size():
			out.append(["site", k])
	for g in s.jumps:
		out.append(["gate", g])
	if recipe().systems[index].get("trader", false) and (s.has("station") or places.has("station")) and not SystemEdit.is_home(recipe(), index):
		out.append(["station", 0])
	for k in (places.nests if places.has("nests") else s.get("nests", [])).size():
		out.append(["nest", k])
	for t in s.get("outposts", {}):
		out.append(["home", t])
	out.append_array(pieces_of_worlds())
	for id in _ore_ids():
		if not id in places.get("no_ore", []):
			out.append(["ore", id])
	for k in places.get("more_ore", []).size():
		out.append(["more_ore", k])
	return out


## Which rolled world (or ore field) each of s.planets (s.pockets) is; the
## ones added by hand come after them.
func _world_ids() -> Array:
	return s.get("world_ids", range(s.planets.size()))


func _ore_ids() -> Array:
	return s.get("ore_ids", range(s.pockets.size()))


## Which of s.planets a world on the map is.
func _planet(p: Array) -> int:
	return _world_ids().find(p[1]) if p[0] == "world" else _world_ids().size() + int(p[1])


## The world on the map that landing site k belongs to (its own, or its moon's);
## [] = the moon or dwarf planet the game put there for it.
func _site_world(k: int) -> Array:
	var w := int(s.sites[k].world)
	while w > 0 and w < _world_ids().size() and str(s.planets[w][3]) == "moon":
		w -= 1
	var on := ["world", _world_ids()[w]] if w < _world_ids().size() else ["more_world", w - _world_ids().size()]
	return on if on in pieces_of_worlds() else []


func pieces_of_worlds() -> Array:
	var out: Array = []
	var ids := _world_ids()
	for k in ids.size():
		if str(s.planets[k][3]) != "moon" and not ids[k] in places.get("no_worlds", []):
			out.append(["world", ids[k]])
	for k in places.get("more_worlds", []).size():
		out.append(["more_world", k])
	return out


## Can a base stand on this world? [line for its card, may the button move the
## site here], [] = nothing to say (sites are off, or this is a home).
func base_words(p: Array) -> Array:
	if not p[0] in ["world", "more_world"] or not _bases.has(_planet(p)):
		return []
	var on: Array = _bases[_planet(p)]
	if on[0] < 0:
		return ["No base here: %s." % on[1], false]
	var moon: bool = on[0] != _planet(p)
	if ["site", 0] in pieces() and int(s.sites[0].world) == on[0]:
		return ["The landing site is %s." % ("on its moon" if moon else "here"), false]
	return ["A base can stand %s." % ("on its moon" if moon else "here"), true]


## This world, not the one the game picked, has the system's landing site.
func site_here() -> void:
	if held.is_empty() or base_words(held).is_empty():
		return
	places["site"] = ("+" if held[0] == "more_world" else "") + str(held[1])
	_change(SystemEdit.with_place(recipe(), index, "site", "", places.site), "%s: the landing site is here now" % title(held))


func site_by_game() -> void:
	places.erase("site")
	_change(SystemEdit.with_place(recipe(), index, "site", "", ""), "The game picks the landing site")


func world_kind(p: Array) -> String:
	return str(places.more_worlds[p[1]][3]) if p[0] == "more_world" else str(s.planets[_world_ids().find(p[1])][3])


## [material, rich]
func ore_kind(p: Array) -> Array:
	if p[0] == "more_ore":
		return [str(places.more_ore[p[1]][2]), bool(places.more_ore[p[1]][3])]
	var o: Dictionary = s.pockets[_ore_ids().find(p[1])]
	return [str(o.material), bool(o.rich)]


func world_size(p: Array) -> float:
	if p[0] == "more_world":
		return float(places.more_worlds[p[1]][2])
	var h: Variant = places.get("worlds", {}).get(str(p[1]))
	return float(h[2]) if h != null else 1.0


## A world's radius in system radii, as the hands have it right now.
func _world_r(p: Array) -> float:
	var was: Variant
	var k: int
	if p[0] == "more_world":
		k = _world_ids().size() + int(p[1])
		var now: Array = recipe().systems[index].get("places", {}).get("more_worlds", [])
		if k >= s.planets.size() or p[1] >= now.size():
			return 0.015   # just added: its real size comes with the picture
		was = now[p[1]]
	else:
		k = _world_ids().find(p[1])
		was = recipe().systems[index].get("places", {}).get("worlds", {}).get(str(p[1]))
	return float(s.planets[k][1]) / Gen.radius_of(s) * world_size(p) / (float(was[2]) if was != null else 1.0)


func title(p: Array) -> String:
	match p[0]:
		"region":
			var kind := str(shapes[p[1]].kind)
			return "ROCK RING" if kind == "belt" else kind_name(kind)
		"world", "more_world":
			return _world_name(world_kind(p)).to_upper()
		"gate": return "GATE to %s" % recipe().systems[p[1]].name
		"ore", "more_ore": return "%s ORE" % ore_kind(p)[0].to_upper()
		"station": return "EXCHANGE"
		"nest": return "PIRATE NEST"
		"site": return "LANDING SITE"
		"home": return "%s OUTPOST" % str(Clarity.TEAM_NAMES[p[1]]).to_upper()
	return ""


static func _world_name(kind: String) -> String:
	return str({"gas": "Gas giant", "ice_giant": "Ice giant"}.get(kind, "%s world" % kind.capitalize()))


func kind_name(kind: String) -> String:
	return "ROCK" if kind == "belt" else PhenomenaArt.region_name(seen_kind(kind), str(recipe().systems[index].type))


## Dust laid under a carbon star, or in a shed shell, is soot (GalaxyGen._dust_to_soot).
func seen_kind(kind: String) -> String:
	return "soot" if kind == "dust" and Gen.is_soot(s) else kind


func kind_does(kind: String) -> String:
	match kind:
		"nebula_emission": return "Nobody sees past %d m." % roundi(Phenomena.EMISSION_SIGHT)
		"nebula_dark": return "Nobody sees past %d m." % roundi(Phenomena.DARK_SIGHT)
		"dust" when Gen.is_soot(s): return "Slow, harmless. Nobody sees past %d m." % roundi(Phenomena.SOOT_SIGHT)
	return str(DO.get(kind, ""))


## What it does to a ship, then what you can do with it.
func does(p: Array) -> String:
	match p[0]:
		"region":
			return kind_does(str(shapes[p[1]].kind))
		"world", "more_world": return "Shots and ships can't pass it. Its ore moves with it."
		"gate":
			return "The way to the next system. It slides along the rim." + (" The Outpost moves too: it keeps away from the gates." if SystemEdit.is_home(recipe(), index) else "")
		"ore", "more_ore": return "A rich field to mine." if ore_kind(p)[1] else "A field to mine."
		"station": return "Buys and sells. No fighting pays here."
		"nest": return "Pirates live here and raid."
		"site":
			if int(s.sites[p[1]].team) >= 0:
				return "This team's landing site. Every home has the same one, so it stays where the game puts it."
			if str(s.planets[s.sites[p[1]].world][3]) == "dwarf":
				return "On a dwarf planet. No world outside the homes can carry a base, so the game put one here."
			return "Marked ground where a team can set up a base. One in a system."
		"home": return "This team's base. It stays where the game puts it."
	return ""


# --- Map geometry ----------------------------------------------------------------------

func _unit() -> float:   # px per system radius
	return (minf(map.size.x, map.size.y) * 0.5 - 40.0) * _zoom


func on_map(p: Vector2) -> Vector2:
	return map.size * 0.5 + _pan + p * _unit()


func _off_map(p: Vector2) -> Vector2:
	return (p - map.size * 0.5 - _pan) / _unit()


## The handles of a region: name -> place (system radii).
func handles(k: int) -> Dictionary:
	var sh: Dictionary = shapes[k]
	var r := float(sh.r)
	var out := {}
	if not SystemEdit.closed(sh):
		out["from"] = Vector2.from_angle(float(sh.from)) * r
		out["to"] = Vector2.from_angle(float(sh.to)) * r
	for g in sh.gaps.size():
		out["gap%d" % g] = Vector2.from_angle(float(sh.gaps[g][0])) * r
	return out


func _in_shape(sh: Dictionary, p: Vector2) -> bool:
	return absf(p.length() - float(sh.r)) < float(sh.w) and Gen.shape_runs(sh).any(func(u): return fposmod(p.angle() - float(u[0]), TAU) < float(u[1]) - float(u[0]))


## The piece under a point of the map, and its handle.
func _hit(at: Vector2) -> Array:
	if s.is_empty():
		return [[], ""]
	if not held.is_empty() and held[0] == "region":
		var hs := handles(held[1])
		for h in hs:
			if on_map(hs[h]).distance_to(at) < GRAB:
				return [held, h]
	var best: Array = []
	var near := INF
	for p in pieces():
		var need := maxf(GRAB, _world_r(p) * _unit()) if p[0] in ["world", "more_world"] else (GRAB if not p[0] in ["ore", "more_ore"] else 8.0)
		var d := (on_map(spot(p)) if p[0] != "site" else _sign_at(p[1]) + Vector2(0, -6)).distance_to(at)
		if d < need and d < near:
			near = d
			best = p
	if not best.is_empty():
		return [best, ""]
	var q := _off_map(at)
	for k in shapes.size():
		if _in_shape(shapes[k], q):
			return [["region", k], ""]
	return [[], ""]


## What lies under the resting mouse may have changed or gone.
func _look_under() -> void:
	var h := _hit(_mouse)
	_over = h[0]
	_part = h[1]


# --- Hands -------------------------------------------------------------------------------

func _map_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_mouse = e.position
		if _pan_from != null:
			_pan += e.position - _pan_from
			_pan_from = e.position
		elif not _drag.is_empty():
			_dragged()
		else:
			var h := _hit(_mouse)
			_over = h[0]
			_part = h[1]
		map.queue_redraw()
	elif e is InputEventMouseButton:
		_mouse = e.position
		if _carry != "" and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if e.button_index == MOUSE_BUTTON_LEFT:
				_put_down()
			else:
				carry("")
			return
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				if e.pressed:
					_take()
				else:
					_let_go()
			MOUSE_BUTTON_RIGHT:
				if e.pressed and _drag.is_empty():
					var h := _hit(_mouse)
					remove(h[0], h[1])
			MOUSE_BUTTON_MIDDLE:
				_pan_from = e.position if e.pressed else null
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if e.pressed and _drag.is_empty():
					_wheel(1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)


func _take() -> void:
	for m in _mark_hits:
		if (m[0] as Rect2).has_point(_mouse):
			_mark_at = m[1]
			_refresh()
			return
	var h := _hit(_mouse)
	if _wheel_left > 0.0 and h[0] != held:
		_flush()
	held = h[0]
	_over = held
	if not held.is_empty() and not held[0] in ["home", "site"]:
		_drag = {"at": _mouse, "part": h[1], "shapes": shapes.duplicate(true), "places": places.duplicate(true),
			"spot": spot(held), "moved": false}
	status = ""
	_refresh()


func _dragged() -> void:
	if not _drag.moved and _mouse.distance_to(_drag.at) < 4.0:
		return
	_drag.moved = true
	var was := _off_map(_drag.at)
	var now := _off_map(_mouse)
	if held[0] == "region":
		var sh: Dictionary = _drag.shapes[held[1]].duplicate(true)
		var part: String = _drag.part
		if part == "":
			var turn := angle_difference(was.angle(), now.angle())
			sh.r = float(sh.r) + now.length() - was.length()
			SystemEdit.keep_in(sh)
			sh.from = float(sh.from) + turn
			sh.to = float(sh.to) + turn
			for g in sh.gaps:
				g[0] = float(g[0]) + turn
		elif part.begins_with("gap"):
			sh.gaps[int(part.trim_prefix("gap"))][0] = now.angle()
		else:
			var long: float = float(sh.to) - float(sh.from) + angle_difference(was.angle(), now.angle()) * (1.0 if part == "to" else -1.0)
			if long > TAU - 0.2:
				long = TAU   # the ends meet: a ring
			long = maxf(long, 0.2)
			if part == "to":
				sh.to = float(sh.from) + long
			else:
				sh.from = float(sh.to) - long
		shapes[held[1]] = sh
	else:
		var to: Vector2 = (_drag.spot + now - was).limit_length(0.95)
		var id := str(held[1])
		match held[0]:
			"gate":
				_put("gates", id, now.angle())
			"more_world":
				places.more_worlds[held[1]][0] = to.x
				places.more_worlds[held[1]][1] = to.y
			"more_ore":
				places.more_ore[held[1]][0] = to.x
				places.more_ore[held[1]][1] = to.y
			"world":
				_put("worlds", id, [to.x, to.y, world_size(held)])
			"ore":
				_put("ore", id, [to.x, to.y])
			"station":
				places["station"] = [to.x, to.y]
			"nest":
				_own_nests()
				var others: Array = places.nests.duplicate()
				others.remove_at(held[1])
				to = _beside(to, others)
				places.nests[held[1]] = [to.x, to.y]


func _put(kind: String, id: String, v: Variant) -> void:
	if not places.has(kind):
		places[kind] = {}
	places[kind][id] = v


func _own_nests() -> void:
	if not places.has("nests"):
		places["nests"] = s.get("nests", []).map(func(n): return [n.x / Gen.radius_of(s), n.z / Gen.radius_of(s)])


func _let_go() -> void:
	if _drag.is_empty():
		return
	var moved: bool = _drag.moved
	var part: String = _drag.part
	_drag = {}
	map.queue_redraw()
	if moved:
		_commit("Moved" if part == "" else ("Gap moved" if part.begins_with("gap") else "New length"))


## Wheel: thicker or thinner, a gap or a world larger or smaller; over
## nothing it brings the map nearer.
func _wheel(by: float) -> void:
	var h := _hit(_mouse)
	if h[0].is_empty() or h[0][0] in ["home", "gate", "ore", "more_ore", "station", "nest", "site"] or _carry != "":
		var q := _off_map(_mouse)
		_zoom = clampf(_zoom * (1.15 if by > 0.0 else 1.0 / 1.15), 1.0, 5.0)
		_pan = _mouse - map.size * 0.5 - q * _unit() if _zoom > 1.0 else Vector2.ZERO
		map.queue_redraw()
		return
	if h[0] != held:
		_flush()
		held = h[0]
	size_by(by, h[1])


func size_by(by: float, part := "") -> void:
	if held.is_empty():
		return
	if held[0] == "region":
		var sh: Dictionary = shapes[held[1]]
		if part.begins_with("gap"):
			var g: Array = sh.gaps[int(part.trim_prefix("gap"))]
			g[1] = clampf(float(g[1]) + by * 0.03, 0.05, 1.2)
		else:
			sh.w = clampf(float(sh.w) + by * 0.02, Gen.HAND_W[0] if sh.kind == "belt" else Gen.HAND_W_CLOUD, Gen.HAND_W[1])
			SystemEdit.keep_in(sh)
	elif held[0] == "more_world":
		places.more_worlds[held[1]][2] = clampf(world_size(held) + by * 0.1, 0.5, 2.0)
	elif held[0] == "world":
		var at := spot(held)
		_put("worlds", str(held[1]), [at.x, at.y, clampf(world_size(held) + by * 0.1, 0.5, 2.0)])
	else:
		return
	_wheel_left = 0.5
	_refresh()


func remove(p: Array, part := "") -> void:
	_flush()
	if p.is_empty():
		return
	held = p
	match p[0]:
		"region":
			var what := title(p)
			if part.begins_with("gap"):
				shapes[p[1]].gaps.remove_at(int(part.trim_prefix("gap")))
				_commit("Gap closed")
				return
			shapes.remove_at(p[1])
			held = []
			_change(SystemEdit.with_shapes(recipe(), index, s, shapes), "%s removed%s" % [what, _together()])
		"nest":
			_own_nests()
			places.nests.remove_at(p[1])
			held = []
			_change(SystemEdit.with_place(recipe(), index, "nests", "", places.nests), "Pirate nest removed")
		"site":
			if int(s.sites[p[1]].team) >= 0:
				_say("Every home has the same landing site: it stays.")
				return
			places["site"] = LandingSites.NONE
			held = []
			_change(SystemEdit.with_place(recipe(), index, "site", "", LandingSites.NONE), "Landing site removed")
		"world", "ore", "more_world", "more_ore", "station":
			var what := title(p)
			held = []
			match p[0]:
				"world", "ore":
					var gone := "no_worlds" if p[0] == "world" else "no_ore"
					var moved := "worlds" if p[0] == "world" else "ore"
					places[gone] = places.get(gone, []) + [p[1]]
					if places.has(moved):
						places[moved].erase(str(p[1]))
					if p[0] == "world" and places.get("site", "") == str(p[1]):
						places.erase("site")
				"more_world":
					places.more_worlds.remove_at(p[1])
					var on := str(places.get("site", ""))
					if on.begins_with("+") and int(on.trim_prefix("+")) >= p[1]:   # the ones after it move up
						places.erase("site")
						if int(on.trim_prefix("+")) > p[1]:
							places["site"] = "+%d" % (int(on.trim_prefix("+")) - 1)
				"more_ore": places.more_ore.remove_at(p[1])
				"station": places.erase("station")
			_change(_with_places(p[0] != "station" and recipe().systems[index].get("trader", false)), "%s removed" % what)
		_:
			_say("%s can be moved, not removed: change the lanes for that." % title(p) if p[0] != "home" else "The Outpost stays: a team starts there.")


func _with_places(trader: bool) -> Dictionary:
	var r := recipe().duplicate(true)
	r.systems[index]["places"] = GalaxyLib.clean_places(places, r.systems.size())[0]
	r.systems[index]["trader"] = trader
	return r


## Why a tray piece can't be had here, "" = it can.
func no_more(id: String) -> String:
	var home := SystemEdit.is_home(recipe(), index)
	match id:
		"cloud", "belt": return "%d clouds and rings are the most one system can have." % GalaxyLib.SHAPES_MAX if shapes.size() >= GalaxyLib.SHAPES_MAX else ""
		"world": return "%d new worlds are the most one system can have." % GalaxyLib.MORE_MAX if places.get("more_worlds", []).size() >= GalaxyLib.MORE_MAX else ""
		"ore": return "%d new ore fields are the most one system can have." % GalaxyLib.MORE_MAX if places.get("more_ore", []).size() >= GalaxyLib.MORE_MAX else ""
		"station": return "A home has no exchange: its Outpost trades." if home else ("There is one already." if ["station", 0] in pieces() else "")
		"nest": return "No pirates nest in a home." if home else ("%d nests are the most one system can have." % NESTS_MAX if pieces().filter(func(p): return p[0] == "nest").size() >= NESTS_MAX else "")
	return ""


## Takes a new piece from the tray; "" puts it back.
func carry(id: String) -> void:
	_flush()
	if id != "" and no_more(id) != "":
		_say(no_more(id))
		return
	_carry = id
	held = []
	_over = []
	_say("" if id == "" else "Click where it goes. Right-click puts it back.")


## The region in hand, as it would lie under the mouse.
func _carried_shape() -> Dictionary:
	var q := _off_map(_mouse)
	var ring := _carry == "belt"
	var a := q.angle()
	var sh := {"kind": "belt" if ring else "nebula_emission", "r": q.length(), "w": 0.07 if ring else 0.18, "from": a - (PI if ring else 0.8), "to": a + (PI if ring else 0.8),
		"gaps": [[a, SystemEdit.GAP], [a + PI, SystemEdit.GAP]] if ring else []}
	SystemEdit.keep_in(sh)
	return sh


func _put_down() -> void:
	var q := _off_map(_mouse)
	# A cloud is drawn inside the rim wherever the mouse is: it is laid where it is drawn.
	if q.length() > (RIM if _carry in ["cloud", "belt"] else 1.0) or s.is_empty():
		_say("Inside the circle, please.")
		return
	q = q.limit_length(0.95)
	var id := _carry
	_carry = ""
	match id:
		"cloud", "belt":
			shapes.append(_carried_shape() if id == "cloud" else _ring_here())
			held = ["region", shapes.size() - 1]
			_commit("Added")
			return
		"world":
			places["more_worlds"] = places.get("more_worlds", []) + [[q.x, q.y, 1.0, "rock"]]
			held = ["more_world", places.more_worlds.size() - 1]
		"ore":
			places["more_ore"] = places.get("more_ore", []) + [[q.x, q.y, GalaxyLib.ORE_KINDS[0], false]]
			held = ["more_ore", places.more_ore.size() - 1]
		"station":
			places["station"] = [q.x, q.y]
			held = ["station", 0]
			_change(_with_places(true), "EXCHANGE: added")
			return
		"nest":
			_own_nests()
			q = _beside(q, places.nests)
			places.nests.append([q.x, q.y])
			_change(_with_places(recipe().systems[index].get("trader", false)), "PIRATE NEST: added")
			return
	_commit("Added")


## The nearest spot round the star that is clear of the other nests.
static func _beside(q: Vector2, others: Array) -> Vector2:
	for k in 60:
		var by := 0.03 * ceili(k * 0.5) * (1.0 if k % 2 == 0 else -1.0)
		var to := q.rotated(by / maxf(q.length(), 0.2))
		if not others.any(func(o): return Vector2(o[0], o[1]).distance_to(to) < NESTS_APART):
			return to
	return q


func _ring_here() -> Dictionary:
	_carry = "belt"
	var sh := _carried_shape()
	_carry = ""
	return sh


func set_world_kind(kind: String) -> void:
	_flush()
	places.more_worlds[held[1]][3] = kind
	_commit("Now this")


func set_ore(material: String, rich: bool) -> void:
	_flush()
	places.more_ore[held[1]][2] = material
	places.more_ore[held[1]][3] = rich
	_commit("Now this")


func set_long(turns: float) -> void:
	_flush()
	var sh: Dictionary = shapes[held[1]]
	var mid := SystemEdit.middle(sh)
	sh.from = mid - PI * turns
	sh.to = mid + PI * turns
	if turns < 1.0:   # gaps past the new ends are gone
		sh.gaps = sh.gaps.filter(func(g): return absf(angle_difference(g[0], mid)) < PI * turns)
	_commit("New length")


func set_kind(kind: String) -> void:
	_flush()
	var sh: Dictionary = shapes[held[1]]
	if str(sh.kind) == kind:
		return
	sh.kind = kind
	if kind != "belt":
		sh.w = maxf(float(sh.w), Gen.HAND_W_CLOUD)
	_commit("Now this")


## In the middle of the longest stretch without one.
func open_gap() -> void:
	_flush()
	var sh: Dictionary = shapes[held[1]]
	if sh.gaps.size() >= GalaxyLib.GAPS_MAX:
		_say("%d gaps are the most one region can have." % GalaxyLib.GAPS_MAX)
		return
	var runs := Gen.shape_runs(sh)
	if runs.is_empty():
		return
	var long: Array = runs.reduce(func(a, b): return a if a[1] - a[0] >= b[1] - b[0] else b)
	sh.gaps.append([(float(long[0]) + float(long[1])) * 0.5, SystemEdit.GAP])
	_commit("New gap")


func fix(k: int) -> void:
	_flush()
	if not ready_now() or k >= marks.size():
		return
	_fixing = k
	_say("Looking for the smallest change...")
	var r := recipe().duplicate(true)
	var m: Dictionary = marks[k]
	var now := s
	var was := marks
	_task = WorkerThreadPool.add_task(func(): _fixed.call_deferred(GalaxyLib.in_turn(SystemEdit.fix.bind(r, index, now, was, m))), false, "system fix")


func _fixed(got: Dictionary) -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_fixing = -1
	if got.is_empty():
		_say("No small change helps here. Move or remove a piece by hand.")
		if _again:
			_look()
		return
	held = got.flash[0] if not got.flash.is_empty() else []
	_flash = got.flash
	_flash_left = 1.6
	_known = {"recipe": got.recipe, "look": got.look}
	_change(got.recipe, "%s%s. Ctrl+Z takes it back." % [got.said, _together() if not held.is_empty() and held[0] == "region" else ""])


func _say(t: String) -> void:
	status = t
	_refresh()


func _unhandled_key_input(e: InputEvent) -> void:
	if not e.pressed:
		return
	if e.keycode == KEY_ESCAPE and _carry != "":
		carry("")
	elif e.keycode == KEY_ESCAPE:
		leave()
	elif e.keycode >= KEY_1 and e.keycode <= KEY_6:
		carry(TRAY.keys()[e.keycode - KEY_1])
	elif e.keycode == KEY_Z and e.ctrl_pressed and not e.shift_pressed:
		undo()
	elif e.ctrl_pressed and (e.keycode == KEY_Y or e.keycode == KEY_Z):
		redo()
	elif e.keycode == KEY_T and not e.echo and not e.ctrl_pressed:
		fly(true)
	elif e.keycode in [KEY_DELETE, KEY_BACKSPACE]:
		remove(held)
	else:
		return
	get_viewport().set_input_as_handled()


# --- Drawing -------------------------------------------------------------------------------

func _band(u: Array, lo: float, hi: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := maxi(2, int((float(u[1]) - float(u[0])) / 0.05))
	for k in n + 1:
		pts.append(on_map(Vector2.from_angle(lerpf(u[0], u[1], float(k) / n)) * hi))
	for k in n + 1:
		pts.append(on_map(Vector2.from_angle(lerpf(u[1], u[0], float(k) / n)) * lo))
	return pts


func _draw_region(k: int) -> void:
	var sh: Dictionary = shapes[k]
	var col: Color = Hud.CLOUD_MAP_COL.get(seen_kind(str(sh.kind)), Color.WHITE)
	var lo := maxf(float(sh.r) - float(sh.w), 0.01)
	var hi := float(sh.r) + float(sh.w)
	var mine: bool = held == ["region", k]
	var hot: bool = _over == ["region", k] and _drag.is_empty()
	var lit: bool = ["region", k] in _flash and _flash_left > 0.0 and fmod(_flash_left, 0.8) > 0.4
	for u in Gen.shape_runs(sh):
		var full: bool = float(u[1]) - float(u[0]) > TAU - 0.02
		for half in ([[u[0], (u[0] + u[1]) * 0.5], [(u[0] + u[1]) * 0.5, u[1]]] if full else [u]):
			if not _fresh or lit or (not _drag.is_empty() and _drag.moved and mine) or _wheel_left > 0.0 and mine:
				map.draw_colored_polygon(_band(half, lo, hi), Color(Color.WHITE if lit else col, 0.4))
		if mine or hot:
			var line := Color.WHITE if mine else Color(1, 1, 1, 0.55)
			if full:
				for r in [lo, hi]:
					map.draw_arc(on_map(Vector2.ZERO), r * _unit(), 0, TAU, 96, line, 2.0 if mine else 1.5, true)
			else:
				var pts := _band(u, lo, hi)
				pts.append(pts[0])
				map.draw_polyline(pts, line, 2.0 if mine else 1.5, true)


## A region's name on its body, clear of the gaps.
func _name_at(sh: Dictionary) -> Vector2:
	var runs := Gen.shape_runs(sh)
	if runs.is_empty():
		return Vector2.ZERO
	var best: Array = runs.reduce(func(a, b): return a if a[1] - a[0] >= b[1] - b[0] else b)
	return Vector2.from_angle((float(best[0]) + float(best[1])) * 0.5) * minf(float(sh.r), 0.86)


func _words(at: Vector2, t: String, size := 13, col := Color.WHITE) -> Rect2:
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := Vector2(clampf(at.x - w * 0.5, 4.0, map.size.x - w - 4.0), at.y)
	if _card.intersects(Rect2(p - Vector2(0, size), Vector2(w, size + 4))):
		return Rect2(p - Vector2(0, size), Vector2(w, size + 4))   # the card covers a name whole, never cuts it
	map.draw_string_outline(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0.01, 0.015, 0.03))
	map.draw_string(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return Rect2(p - Vector2(0, size), Vector2(w, size + 4))


func _word_box(at: Vector2, t: String) -> Rect2:   # where _words puts it
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	return Rect2(clampf(at.x - w * 0.5, 4.0, map.size.x - w - 4.0), at.y - 13.0, w, 17.0)


## A sign's name under it, else over it, right, left, or a line further off.
func _name_beside(at: Vector2, r: float, word: String, taken: Array[Rect2]) -> Rect2:
	var half := _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x * 0.5
	var spots := [Vector2(0, r + 16), Vector2(0, -r - 6), Vector2(half + r + 6, 5), Vector2(-half - r - 6, 5), Vector2(0, r + 33), Vector2(0, -r - 23)]
	var best: Vector2 = spots[0]
	for q: Vector2 in spots:
		var box := _word_box(at + q, word)
		if not taken.any(func(o): return o.intersects(box)):
			best = q
			break
	return _words(at + best, word, 13, Color(0.86, 0.92, 1.0))


## A region's name on its body where nothing else is written.
func _free_name_spot(sh: Dictionary, word: String, taken: Array[Rect2]) -> Vector2:
	var first := on_map(_name_at(sh))
	var spots := [first]
	for run in Gen.shape_runs(sh):
		for k in [0.5, 0.35, 0.65, 0.2, 0.8]:
			spots.append(on_map(Vector2.from_angle(lerpf(run[0], run[1], k)) * minf(float(sh.r), 0.86)))
	for q: Vector2 in spots:
		var box := _word_box(q, word)
		if not taken.any(func(o): return o.intersects(box)):
			return q
	return first


func _diamond(c: Vector2, r: float, col: Color) -> void:
	map.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 1.4, 0), c + Vector2(0, r), c + Vector2(-r * 1.4, 0), c + Vector2(0, -r)]), col)


func _draw_map() -> void:
	map.draw_rect(Rect2(Vector2.ZERO, map.size), Color(0.015, 0.022, 0.045))
	var c := on_map(Vector2.ZERO)
	var u := _unit()
	map.draw_circle(c, u, Color(0.035, 0.05, 0.09))
	if s.is_empty():
		_words(map.size * 0.5, "...", 20)
		return
	if _fresh:
		map.draw_texture_rect(_tex, Rect2(c - Vector2(u, u) * 1.1, Vector2(u, u) * 2.2), false, Color.WHITE)
	for k in shapes.size():
		_draw_region(k)
	for r in [1.0 / 3.0, 2.0 / 3.0]:
		map.draw_arc(c, u * r, 0, TAU, 96, Color(0.6, 0.8, 1.0, 0.1), 1.0, true)
	map.draw_arc(c, u, 0, TAU, 128, Color(0.6, 0.8, 1.0, 0.6), 1.5, true)
	var R := Gen.radius_of(s)
	var st := Gen.star_of(s)
	var t: Dictionary = Gen.TYPES[s.type]
	var reach := Gen.star_reach(s) / R
	if st.kind != "none":
		map.draw_circle(c, reach * u, Color(t.star, 0.16))
		map.draw_circle(c, maxf(float(st.r) / R * u, 6.0), Color.BLACK if st.kind == "hole" else t.star)
		if st.kind == "hole":
			map.draw_arc(c, maxf(float(st.r) / R * u, 6.0), 0, TAU, 32, Color.WHITE, 2.0, true)
	if _fresh and marks.any(func(m): return str(m.kind).begins_with("region_")):
		var ring := (float(s._home_io) if not s.homes.is_empty() and s.has("_home_io") else Gen.inner_orbit(s) / R) * u
		for q in 90:
			map.draw_circle(c + Vector2.from_angle(TAU * q / 90.0) * ring, 1.5, Color(0.8, 0.9, 1.0, 0.8))
	# The ways the checks talk about.
	for k in marks.size():
		if _fresh and marks[k].path.size() > 1:
			var pts: Array = marks[k].path.map(func(v): return on_map(Vector2(v.x, v.z) / R))
			for q in pts.size() - 1:
				map.draw_dashed_line(pts[q], pts[q + 1], Marks.ADVICE_COLOR, 2.0, 6.0)
	var taken: Array[Rect2] = []   # what no tag may cover
	var names: Array = []          # [place, its sign's radius, word]
	var sorted := pieces()
	sorted.reverse()   # small and many first, gates on top
	for p in sorted:
		var at := on_map(spot(p))
		var on: bool = p == held or p == _over
		var lit: bool = p in _flash and _flash_left > 0.0 and fmod(_flash_left, 0.8) > 0.4
		var r := 7.0
		match p[0]:
			"ore", "more_ore":
				r = 3.5
				map.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), ORE_COL[1] if ore_kind(p)[1] else ORE_COL[0])
				map.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), Color(0, 0, 0, 0.8), false, 1.0)
			"world", "more_world":
				r = _disc_r(p)
				map.draw_circle(at, r + 1.5, Color(0, 0, 0, 0.8))
				map.draw_circle(at, r, Color(0.72, 0.72, 0.78))
				map.draw_circle(at + Vector2(-r, -r) * 0.25, r * 0.55, Color(0.9, 0.9, 0.95))
			"site":
				if _site_world(p[1]).is_empty() or int(s.sites[p[1]].world) != _planet(_site_world(p[1])):   # its moon or dwarf planet is no piece
					map.draw_circle(at, 5.5, Color(0, 0, 0, 0.8))
					map.draw_circle(at, 4.0, Color(0.72, 0.72, 0.78))
				LandingSites.draw_sign(map, _sign_at(p[1]))
				at = _sign_at(p[1]) + Vector2(0, -6)
				r = 9.0
			"gate":
				_diamond(at, 9.0, Color(0, 0, 0, 0.8))
				_diamond(at, 7.0, BLUE)
			"station":
				map.draw_rect(Rect2(at - Vector2(7, 7), Vector2(14, 14)), Color(0, 0, 0, 0.8))
				map.draw_rect(Rect2(at - Vector2(5.5, 5.5), Vector2(11, 11)), Color.WHITE)
			"nest":
				for q in 3:
					map.draw_line(at, at + Vector2.from_angle(-PI * 0.5 + TAU * q / 3.0) * 9.0, Color(0, 0, 0, 0.8), 6.0)
				for q in 3:
					map.draw_line(at, at + Vector2.from_angle(-PI * 0.5 + TAU * q / 3.0) * 8.0, STOP, 3.0)
			"home":
				map.draw_rect(Rect2(at - Vector2(9, 9), Vector2(18, 18)), Clarity.TEAM_GLOW[p[1]].darkened(0.5))
				map.draw_rect(Rect2(at - Vector2(9, 9), Vector2(18, 18)), Clarity.TEAM_GLOW[p[1]], false, 2.0)
		if on or lit:
			map.draw_arc(at, r + (8.0 if lit else 5.0), 0, TAU, 32, Color.WHITE, 2.0, true)
		if not p[0] in ["ore", "more_ore"]:
			taken.append(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0).grow(2.0))
		if p[0] in ["gate", "station", "nest", "home", "site"]:
			names.append([at, r, title(p) if p[0] != "gate" else str(recipe().systems[p[1]].name)])
	# Every sign is known now, so no name lies on one, or on another name.
	var card := _card_lines(reach)
	_card = _card_box(card)
	names.reverse()   # gates choose first
	name_boxes.clear()
	for n in names:
		name_boxes.append(_name_beside(n[0], n[1], n[2], taken))
		taken.append(name_boxes[-1])
	for k in shapes.size():
		taken.append(_words(_free_name_spot(shapes[k], title(["region", k]), taken), title(["region", k]), 13, Color(Hud.CLOUD_MAP_COL.get(seen_kind(str(shapes[k].kind)), Color.WHITE)).lightened(0.45)))
		name_boxes.append(taken[-1])
	if not held.is_empty() and held[0] == "region":
		var hs := handles(held[1])
		for h: String in hs:
			var at := on_map(hs[h])
			var big := 9.0 if h == _part and _over == held or not _drag.is_empty() and _drag.part == h else 7.0
			if h.begins_with("gap"):
				map.draw_circle(at, big + 2.0, Color.WHITE)
				map.draw_circle(at, big, Color("17324d"))
			else:
				map.draw_rect(Rect2(at - Vector2(big, big) - Vector2(2, 2), Vector2(big + 2, big + 2) * 2.0), Color.WHITE)
				map.draw_rect(Rect2(at - Vector2(big, big), Vector2(big, big) * 2.0), Color("17324d"))
			taken.append(Rect2(at - Vector2(9, 9), Vector2(18, 18)))
	if _carry != "" and _off_map(_mouse).length() < (RIM if _carry in ["cloud", "belt"] else 1.0):
		_draw_carried(u)
	# Marks: the same badges as in the ship builder.
	_mark_hits = []
	if _fresh and _drag.is_empty():
		var homes: Array[Vector2] = []
		var list: Array = []
		for k in marks.size():
			var stop: bool = marks[k].stop
			homes.append(on_map(Vector2(marks[k].at.x, marks[k].at.z) / R) + Vector2(0, -26))
			list.append({"i": k, "stop": stop, "br": 11.0, "tag": SystemEdit.TITLES.get(marks[k].kind, ""), "col": Marks.STOP_COLOR.lightened(0.3) if stop else Marks.ADVICE_COLOR})
		_mark_hits = Marks.draw(map, homes, list, 4.0, taken, 60.0, [] as Array[Rect2], taken, map.size.x * 0.5, 30.0)
		if _mark_at >= 0 and _mark_at < homes.size():
			map.draw_arc(homes[_mark_at], 19.0, 0, TAU, 32, Color.WHITE, 2.5, true)
	_draw_card(card, _card)


## A new piece on its way: the band it would be, or its sign, half clear.
func _draw_carried(u: float) -> void:
	if _carry in ["cloud", "belt"]:
		var sh := _carried_shape()
		for run in Gen.shape_runs(sh):
			var pts := _band(run, maxf(float(sh.r) - float(sh.w), 0.01), float(sh.r) + float(sh.w))
			map.draw_colored_polygon(pts, Color(Hud.CLOUD_MAP_COL[seen_kind(str(sh.kind))], 0.35))
			pts.append(pts[0])
			map.draw_polyline(pts, Color.WHITE, 1.5, true)
	else:
		map.draw_circle(_mouse, 8.0, Color(1, 1, 1, 0.5))
		map.draw_arc(_mouse, 12.0, 0, TAU, 24, Color.WHITE, 2.0, true)
	_words(_mouse + Vector2(0, -20), TRAY[_carry][0].to_upper(), 14)


## In one row along the foot of the map, off the piece and its handles (hand
## play 2026-12-23); only a warning stands at the mouse: what it is, what it does to a ship, what the hands can do.
func _disc_r(p: Array) -> float:
	return maxf(_world_r(p) * _unit(), 7.0 * sqrt(world_size(p)))


## Where the sign of landing site k comes down: on top of its world.
func _sign_at(k: int) -> Vector2:
	var on := _site_world(k)
	var r := _disc_r(on) if not on.is_empty() and int(s.sites[k].world) == _planet(on) else 4.0
	var at := on_map(spot(["site", k]))
	if ["station", 0] in pieces() and on_map(spot(["station", 0])).distance_to(at) < 14.0:
		r = maxf(r, 9.0)   # over the exchange's sign, which stands on the same world
	return at - Vector2(0, r + 3.0)


func _card_lines(reach: float) -> Array:
	var lines: Array = []   # [text, size, colour]
	if not _drag.is_empty() and _drag.moved:
		if held[0] in ["world", "more_world", "station"] and spot(held).length() < reach + (_world_r(held) if held[0] != "station" else 0.0):
			map.draw_arc(on_map(Vector2.ZERO), reach * _unit(), 0, TAU, 64, STOP, 2.0, true)
			lines = [["Too close to the star: it burns here", 14, STOP]]
	elif not _over.is_empty() and _pan_from == null and _carry == "":
		var can: String = {"region": "drag to move · wheel: thicker, thinner · right-click removes", "world": "drag to move · wheel: size · right-click removes", "gate": "drag along the rim",
			"ore": "drag to move · right-click removes", "station": "drag to move · right-click removes", "nest": "drag to move · right-click removes",
			"site": "right-click removes" if _over[0] == "site" and int(s.sites[_over[1]].team) < 0 else ""}.get(str(_over[0]).trim_prefix("more_"), "")
		if _part.begins_with("gap"):
			lines = [["GAP", 14, Color.WHITE], ["The open way through.", 13, Color(0.86, 0.9, 1.0)], ["drag to move · wheel: wider, narrower · right-click closes", 12, DIM]]
		elif _part != "":
			lines = [["END", 14, Color.WHITE], ["drag: longer, shorter", 12, DIM]]
		else:
			lines = [[can, 12, Color(0.86, 0.9, 1.0)]]
			if _over != held:   # (what is in hand stands on the left already)
				lines = [[title(_over), 14, Color.WHITE], [does(_over), 13, Color(0.86, 0.9, 1.0)], [can, 12, DIM]]
				var base := base_words(_over)
				if not base.is_empty():
					lines.insert(2, [base[0], 13, Color(0.86, 0.9, 1.0)])
	return lines.filter(func(l): return l[0] != "")


func _card_box(lines: Array) -> Rect2:
	if lines.is_empty():
		return Rect2()
	var size := Vector2(0.0, 6.0)
	for row in _card_rows(lines):
		var w := 20.0 - ROW_GAP
		for l in row:
			w += _font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, l[1]).x + ROW_GAP
		size = Vector2(maxf(size.x, w), size.y + 20.0)
	if not _drag.is_empty():   # the warning
		var at := _mouse + Vector2(18, 18)
		if at.x + size.x > map.size.x - 4.0:
			at.x = maxf(4.0, _mouse.x - 18.0 - size.x)
		if at.y + size.y > map.size.y - 4.0:
			at.y = _mouse.y - 18.0 - size.y
		return Rect2(at, size)
	var foot := Rect2(Vector2(6.0, map.size.y - size.y - 6.0), size)
	return Rect2(Vector2(6.0, 6.0), size) if foot.grow(14.0).has_point(_mouse) else foot


const ROW_GAP := 16.0


## As many to a row as fit.
func _card_rows(lines: Array) -> Array:
	var rows: Array = [[]]
	var x := 20.0
	for l in lines:
		var w := _font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, l[1]).x + ROW_GAP
		if x + w > map.size.x - 12.0 and not rows[-1].is_empty():
			rows.append([])
			x = 20.0
		rows[-1].append(l)
		x += w
	return rows


func _draw_card(lines: Array, box: Rect2) -> void:
	if lines.is_empty():
		return
	map.draw_rect(box, Color(0.02, 0.035, 0.07, 0.95))
	map.draw_rect(box, Color(0.35, 0.5, 0.7), false, 1.0)
	var y := box.position.y + 18.0
	for row in _card_rows(lines):
		var x := box.position.x + 10.0
		for l in row:
			map.draw_string(_font, Vector2(x, y), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, l[1], l[2])
			x += _font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, l[1]).x + ROW_GAP
		y += 20.0


# --- Panels -----------------------------------------------------------------------------------

func _button(parent: Control, id: String, text: String, does_it: Callable, tip := "", col := BLUE, font := 15) -> Button:
	var b := panel._button(parent, "", text, does_it, tip, col, font)
	buttons[id] = b
	return b


func _wrap(l: Label, wide: float) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = wide
	return l


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color("0a0f1b")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	var top := panel._row(v)
	_head = panel._label(top, "", 22, Color.WHITE)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(top, "undo", "Undo", undo, "Ctrl+Z")
	_button(top, "redo", "Redo", redo, "Ctrl+Y")
	_button(top, "fly", "FLY HERE (T)", fly, "Try this system in your own ship, alone. Esc brings you back.\nT with the mouse on the map: you start at that spot.", PALE, 17)
	_button(top, "back", "Back to the galaxy (Esc)", leave, "", Color("4fd18b"))
	var mid := panel._row(v, 10)
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand = VBoxContainer.new()
	_hand.custom_minimum_size.x = 232
	mid.add_child(_hand)
	var cen := VBoxContainer.new()
	cen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(cen)
	map = Control.new()
	map.clip_contents = true
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	map.draw.connect(func():
		var t0 := Time.get_ticks_usec()
		_draw_map()
		draw_ms = maxf(draw_ms, (Time.get_ticks_usec() - t0) / 1000.0))
	map.gui_input.connect(_map_input)
	map.resized.connect(map.queue_redraw)
	map.mouse_exited.connect(func():
		_mouse = Vector2(-999, -999)
		if _drag.is_empty():
			_over = []
		map.queue_redraw())
	cen.add_child(map)
	_say_l = _wrap(panel._label(cen, "", 15), 200)
	_say_l.custom_minimum_size.y = 52   # two lines, so the map never jumps
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.x = 290
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mid.add_child(sc)
	_checks = VBoxContainer.new()
	_checks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_checks)


func _empty(box: Control) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _choice(parent: Control, id: String, text: String, on: bool, does_it: Callable, tip := "") -> void:
	var b := _button(parent, id, text, does_it, tip, BLUE, 14)
	b.toggle_mode = true
	b.set_pressed_no_signal(on)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _refresh() -> void:
	if map == null:
		return
	var sys: Dictionary = recipe().systems[index]
	_head.text = "%s   %s · %s" % [str(sys.name).to_upper(), Gen.TYPES[sys.type].name, ST.level_words(str(sys.type))]
	_say_l.text = status if status != "" else "Click a piece to take it. Wheel over empty space: nearer. Middle-drag: move the view."
	buttons.undo.disabled = _steps <= 0
	buttons.redo.disabled = _redos <= 0
	map.queue_redraw()
	# A picture or a check that gets ready while a button is held down must not
	# take that button away: the click would be lost. The lists wait for it.
	_late = _clicking()
	if not _late:
		_fill_hand()
		_fill_checks()


var _late := false   # the lists wait for the mouse button


func _clicking() -> bool:
	var c := get_viewport().gui_get_hovered_control()
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and c is BaseButton and (_hand.is_ancestor_of(c) or _checks.is_ancestor_of(c))


func _fill_hand() -> void:
	_empty(_hand)
	if s.is_empty():
		return
	panel._label(_hand, "IN YOUR HAND", 13, DIM)
	if held.is_empty():
		_wrap(panel._label(_hand, "Nothing. Click something on the map." if _carry == "" else "A new %s, on its way." % str(TRAY[_carry][0]).to_lower(), 14), 225)
	else:
		panel._label(_hand, title(held), 18, Color.WHITE)
		_wrap(panel._label(_hand, does(held), 14), 225)
	if not held.is_empty() and held[0] == "region":
		var sh: Dictionary = shapes[held[1]]
		var long := (float(sh.to) - float(sh.from)) / TAU
		panel._label(_hand, "HOW LONG", 13, DIM)
		var h := panel._row(_hand, 5)
		_choice(h, "ring", "Ring", SystemEdit.closed(sh), func(): set_long(1.0), "All the way round the star.")
		_choice(h, "half", "Half", absf(long - 0.5) < 0.02, func(): set_long(0.5), "Half way round. Drag an end for any length.")
		_choice(h, "arc", "Quarter", absf(long - 0.25) < 0.02, func(): set_long(0.25), "A quarter. Drag an end for any length.")
		panel._label(_hand, "HOW THICK", 13, DIM)
		h = panel._row(_hand, 5)
		_button(h, "thin", "Thinner", func(): size_by(-2.0), "Wheel down over it.", BLUE, 14)
		_button(h, "thick", "Thicker", func(): size_by(2.0), "Wheel up over it.", BLUE, 14)
		panel._label(_hand, "MADE OF", 13, DIM)
		var g := VBoxContainer.new()
		g.add_theme_constant_override("separation", 3)
		_hand.add_child(g)
		for kind in Gen.HAND_KINDS:
			_choice(g, "kind_" + kind, kind_name(kind).capitalize(), kind == str(sh.kind), func(): set_kind(kind), kind_does(kind))
		panel._label(_hand, "", 6)
		_button(_hand, "gap", "Open a gap", open_gap, "A clear way through. Drag its round handle.", BLUE, 14)
		_button(_hand, "remove", "Remove it", func(): remove(held), "Right-click or Delete.", STOP, 14)
	elif not held.is_empty() and held[0] in ["world", "more_world"]:
		panel._label(_hand, "HOW BIG: %.1fx" % world_size(held), 13, DIM)
		var h := panel._row(_hand, 5)
		_button(h, "small", "Smaller", func(): size_by(-1.0), "Wheel down over it.", BLUE, 14)
		_button(h, "large", "Larger", func(): size_by(1.0), "Wheel up over it.", BLUE, 14)
		var base := base_words(held)
		if not base.is_empty():
			panel._label(_hand, "LANDING SITE", 13, DIM)
			_wrap(panel._label(_hand, base[0], 14), 225)
			if base[1]:
				_button(_hand, "site_here", "Landing site here", site_here, "One in a system: it moves here.", BLUE, 14)
		if held[0] == "more_world":
			panel._label(_hand, "WHAT KIND", 13, DIM)
			var g := GridContainer.new()
			g.columns = 2
			_hand.add_child(g)
			for kind in GalaxyLib.WORLD_KINDS:
				_choice(g, "world_" + kind, kind.capitalize(), kind == world_kind(held), func(): set_world_kind(kind))
	elif not held.is_empty() and held[0] == "more_ore":
		var now := ore_kind(held)
		panel._label(_hand, "WHAT IS IN IT", 13, DIM)
		var h := panel._row(_hand, 5)
		for m in GalaxyLib.ORE_KINDS:
			_choice(h, "ore_" + m, m.capitalize(), now[0] == m, func(): set_ore(m, now[1]))
		h = panel._row(_hand, 5)
		_choice(h, "plain", "Plain", not now[1], func(): set_ore(now[0], false))
		_choice(h, "rich", "Rich", now[1], func(): set_ore(now[0], true))
	if not held.is_empty() and not held[0] in ["region", "gate", "home"] and not (held[0] == "site" and not s.homes.is_empty()):
		panel._label(_hand, "", 6)
		_button(_hand, "remove", "Remove it", func(): remove(held), "Right-click or Delete.", STOP, 14)
	if held.is_empty():
		panel._label(_hand, "", 6)
		panel._label(_hand, "ADD A PIECE  (keys 1 to 6)", 13, DIM)
		for id: String in TRAY:
			var b := _button(_hand, "add_" + id, "%d  %s" % [TRAY.keys().find(id) + 1, TRAY[id][0]], func(): carry("" if _carry == id else id), no_more(id) if no_more(id) != "" else TRAY[id][1], BLUE, 14)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.toggle_mode = true
			b.set_pressed_no_signal(_carry == id)
			b.disabled = no_more(id) != ""
	if SystemEdit.is_home(recipe(), index):
		panel._label(_hand, "", 6)
		panel._label(_hand, "THIS IS A HOME", 13, DIM)
		_wrap(panel._label(_hand, "All homes share their clouds: change one and every home follows." if SystemEdit.shared(recipe(), index) else "Its clouds are its own. The other homes don't follow.", 14), 225)


## A check's line without the title that stands over it already.
static func _plain(t: String) -> String:
	for head in ["NO WAY OUT: ", "HOMES NOT EQUAL: "]:
		t = t.trim_prefix(head)
	return t.left(1).to_upper() + t.substr(1)


func _fill_checks() -> void:
	_empty(_checks)
	panel._label(_checks, "CHECKS", 13, DIM)
	if not _fresh:
		panel._label(_checks, "Looking..." if _fixing < 0 else "Fixing...", 15)
		return
	if marks.is_empty():
		var ok := panel._label(_checks, "✓ Every way is open, nothing burns.", 15, Color("8fe0b0"))
		_wrap(ok, 280)
	for k in marks.size():
		var m: Dictionary = marks[k]
		var h := panel._row(_checks, 6)
		var badge := Control.new()
		badge.custom_minimum_size = Vector2(26, 26)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.draw.connect(func(): Marks.badge(badge, Vector2(13, 13), m.stop, k + 1, 9.5))
		h.add_child(badge)
		var b := _button(h, "mark%d" % k, SystemEdit.TITLES.get(m.kind, ""), func():
			_mark_at = k
			_refresh(), "Show it on the map.", STOP if m.stop else PALE, 14)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if not m.kind in SystemEdit.NO_FIX:
			_button(h, "fix%d" % k, "Fix", func(): fix(k), "Ctrl+Z takes it back.").disabled = _fixing >= 0
		_wrap(panel._label(_checks, _plain(str(m.text)), 14), 280)
	panel._label(_checks, "", 6)
	panel._label(_checks, "THIS SYSTEM", 13, DIM)
	if s.has("lane"):
		var cov := Gen.region_coverage(s, 48, float(s.get("_home_io", -1.0)) if not s.homes.is_empty() else -1.0)
		var good := "  (good: %d to %d)" % [roundi(SystemCheck.COVER[0] * 100.0), roundi(SystemCheck.COVER[1] * 100.0)]
		panel._label(_checks, "Clouds and rock cover %d %%%s" % [roundi(cov * 100.0), good if not s.homes.is_empty() or s.lane.get("rolled", true) else ""], 14)
	var worlds := pieces().filter(func(p): return p[0] in ["world", "more_world"]).size()
	panel._label(_checks, "%d world%s, %d gate%s" % [worlds, "" if worlds == 1 else "s", s.jumps.size(), "" if s.jumps.size() == 1 else "s"], 14)
	var nests := pieces().filter(func(p): return p[0] == "nest").size()
	if nests > 0:
		panel._label(_checks, "%d pirate nest%s" % [nests, "" if nests == 1 else "s"], 14)
	if places.has("site") and s.has("sites") and not s.has("site_lost"):
		panel._label(_checks, "No landing site: you took it away" if places.site == LandingSites.NONE else "Landing site: your choice", 14)
		_button(_checks, "site_by_game", "Let the game pick one", site_by_game, "", BLUE, 14)
	var ore := {}
	for p in s.pockets:
		ore[str(p.material)] = int(ore.get(str(p.material), 0)) + 1
	var by := ore.keys()
	by.sort_custom(func(a, b): return ore[a] > ore[b])
	if not by.is_empty():
		var rich: int = s.pockets.filter(func(p): return p.rich).size()
		for row in [[ORE_COL[0], s.pockets.size() - rich, "ore field"], [ORE_COL[1], rich, "rich ore field"]]:
			var h := panel._row(_checks, 6)
			var key := Control.new()   # the very square of the map
			key.custom_minimum_size = Vector2(12, 12)
			key.draw.connect(func(): key.draw_rect(Rect2(1, key.size.y * 0.5 - 4, 8, 8), row[0]))
			h.add_child(key)
			panel._label(h, "%d %s%s" % [row[1], row[2], "" if row[1] == 1 else "s"], 14)
		_wrap(panel._label(_checks, "In them: " + ", ".join(by.map(func(o): return "%s %d" % [str(o).capitalize(), ore[o]])), 14), 280)

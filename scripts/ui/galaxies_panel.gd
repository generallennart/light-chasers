class_name GalaxiesPanel
extends Control
## The Galaxies screen (G 16 Dec: "generate random galaxies/systems ..., save
## them, play on them"; plan specs/galaxy-designer-plan.md, depth 1). Left the
## saved galaxies, in the middle the galaxy as a map you change by hand, right
## the picked system. Every change is a new recipe (GalaxyLib), so Undo is a
## list of recipes; the pictures come from the real generator in a worker.

signal closed
signal play(recipe: Dictionary)
signal fly(recipe: Dictionary, sys: int, at: Variant)   # FLY HERE in the editor

static var flown := {}         # what this screen and its editor held when you flew off

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Hud := preload("res://scripts/galaxy/galaxy_hud.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")
const BLUE := Color("8ccbff")
const PALE := Color("fffbe8")   # chosen, or look here (yellow is a team)
const STOP := Color("ff7a4d")
const DISC := 58.0            # a system's picture on the map, px radius
const UNDO_MAX := 60
const KEY := ["gate", "outpost", "exchange", "nest", "world"]
const KEY_WORD := {"gate": "Jump gate", "outpost": "Home base", "exchange": "Exchange", "nest": "Pirate nest", "world": "World"}

var recipe := {}
var picked := 0
var kept := {}                # system index -> true: ROLL SYSTEMS leaves it alone
var pics := []                # per system {tex, R, star, heat, col, worlds, gates, outposts, cool}
var pic_keys := []            # what each picture shows (a changed system's old one is not drawn)
var status := ""
var _sign: Control
var _fact_l: Label
var _empty_l: Label
var _then := Callable()   # what waits for the galaxy to have a name
var map: Control
var ask: AskBox
var inside: SystemEditor       # open over this screen: one system from within
var name_edit: LineEdit
var buttons := {}             # id -> Button, for the scripted test
var type_rows := {}           # type -> Button

var _undo: Array = []
var _redo: Array = []
var _replace := false         # yes, the other one of that name may go
var _worked := false          # changed by hand since the last save
var _busy := false            # the worker is making pictures
var _again := false
var _task := -1
var _list: VBoxContainer
var _status_l: Label
var _key_row: VBoxContainer   # what stands on this map, told by its form
var _key_now: Array = []
var _lit := ""                 # the entry of the key under the mouse
var _here: Label               # START HERE under ROLL, until the first roll
static var _rolled := false
var _fix: Button
var _sys_name: LineEdit
var _sys_line: Label
var _sys_note: Label
var _sys_pic: Control
var _starts: HBoxContainer
var _type_head: Label
var _drag_from := -1
var _mouse := Vector2.ZERO
var _font: Font


func _init() -> void:
	name = "Galaxies"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	get_viewport().disable_3d = true   # the menu's backdrop is hidden behind this screen
	_font = get_theme_default_font()
	_build()
	if not flown.is_empty():
		_land()
	if recipe.is_empty():
		recipe = GalaxyLib.fresh(_dice(), 4, 2)
	# The menu hands over what is chosen there: is it one of yours, unchanged?
	var own := GalaxyLib.taken(str(recipe.get("title", "")))
	if own != "" and not recipe.has("from") and var_to_str(GalaxyLib.load_named(own)[0]) == var_to_str(GalaxyLib.clean(recipe)[0]):
		recipe["from"] = own
		name_edit.text = own
	_changed()


func _exit_tree() -> void:
	get_viewport().disable_3d = false
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _dice() -> int:
	return randi() & 0x3FFFFFFF


# --- Changes ------------------------------------------------------------------

## FLY HERE: the match takes the screen, _land() brings all of this back.
func fly_off(at: Variant) -> void:
	var got := GalaxyLib.clean(recipe)
	if problem() != "" and not GalaxyLib.cut_off(recipe)[0].is_empty():
		inside._say("Can't fly yet. " + problem())
		return
	if got[1] != "":
		inside._say("Can't fly yet: %s." % got[1])
		return
	flown = {"recipe": recipe, "undo": _undo, "redo": _redo, "worked": _worked, "kept": kept, "picked": picked, "title": name_edit.text, "inside": inside.keep()}
	fly.emit(got[0], picked, at)


func _land() -> void:
	recipe = flown.recipe
	_undo = flown.undo
	_redo = flown.redo
	_worked = flown.worked
	kept = flown.kept
	picked = flown.picked
	name_edit.text = flown.title
	_open_editor()
	inside.take_back(flown.inside)
	flown = {}


## Every change by hand goes through here.
func change(r: Dictionary, said := "") -> void:
	_undo.append(recipe)
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_redo.clear()
	recipe = r
	_worked = true
	status = said
	_changed()


## Another galaxy altogether (new, loaded, pasted): Undo still brings the last one back.
func open(r: Dictionary, said := "") -> void:
	kept.clear()
	picked = 0
	change(r, said)
	_worked = false


func undo() -> void:
	_step(_undo, _redo, "Undone")


func redo() -> void:
	_step(_redo, _undo, "Done again")


## One system from within: its regions, worlds, gates and ore.
func open_inside() -> void:
	if not ready_pics() or is_instance_valid(inside) or str(recipe.systems[picked].type) == "tangle":
		return
	_open_editor()


func _open_editor() -> void:
	inside = SystemEditor.new(self, picked)
	inside.closed.connect(func():
		status = ""
		if inside._steps > 0 and not kept.has(picked):   # hours of handwork must not go with one ROLL SYSTEMS
			kept[picked] = true
			status = "%s is kept now: ROLL SYSTEMS leaves it alone. Its lock frees it." % recipe.systems[picked].name
		inside = null
		_changed())
	add_child(inside)


func _step(from: Array, to: Array, said: String) -> void:
	if from.is_empty():
		return
	to.append(recipe)
	recipe = from.pop_back()
	_worked = true
	status = said
	_changed()


func roll_all() -> void:
	var which: Array = range(recipe.systems.size()).filter(func(i): return not kept.has(i))
	if which.is_empty():
		_say("Every system is kept. Click a lock to free one.")
		return
	_rolled = true
	change(GalaxyLib.reroll(recipe, which, _dice()), "Rolled %s" % ("a new galaxy" if kept.is_empty() else "all but %d kept" % kept.size()))


func roll_one(i: int) -> void:
	kept.erase(i)
	var r := GalaxyLib.reroll(recipe, [i], _dice())
	change(r, "%s rolled again: %s%s" % [r.systems[i].name, Gen.TYPES[r.systems[i].type].name, _homes_too([i])])


func set_type(t: String) -> void:
	if t != str(recipe.systems[picked].type):
		change(GalaxyLib.set_type(recipe, picked, t), "%s is now: %s%s" % [recipe.systems[picked].name, Gen.TYPES[t].name, _homes_too([picked])])


## A system you kept or changed by hand that is a home now: said, with what
## became of its clouds.
func _now_homes(was: Dictionary, r: Dictionary, back := "") -> String:
	var out := ""
	for t in r.homes.size():
		var i := int(r.homes[t])
		if i >= was.systems.size() or SystemEdit.is_home(was, i):
			continue
		var s: Dictionary = r.systems[i]
		var by_hand: bool = kept.has(i) or s.has("places") or s.has("regions")
		if by_hand and str(s.type) != str(was.systems[i].type):
			out += ". %s is %s's home now and a %s: a %s is too deadly for a home. Undo brings it back" % [s.name, Clarity.TEAM_NAMES[t],
				str(Gen.TYPES[s.type].name).to_lower(), str(Gen.TYPES[was.systems[i].type].name).to_lower()]
		elif s.has("regions"):
			out += ". %s is %s's home now and keeps your clouds" % [s.name, Clarity.TEAM_NAMES[t]]
		elif by_hand:
			out += ". %s is %s's home now: all homes have the same clouds%s" % [s.name, Clarity.TEAM_NAMES[t], back]
	return out


## Homes share their clouds: a change at one shows at all of them, so say it.
func _homes_too(at_systems: Array) -> String:
	if recipe.has("home_regions") or not at_systems.any(func(i): return SystemEdit.shared(recipe, i)):
		return ""
	return ". All homes got new clouds, the same for each"


func set_home(t: int) -> void:
	var s: Dictionary = recipe.systems[picked]
	if not ST.home_ok(str(s.type)):
		_say("Too deadly for a home: %s." % Gen.TYPES[s.type].name)
	elif int(recipe.homes[t]) != picked:
		var r := GalaxyLib.set_home(recipe, t, picked)
		change(r, "%s starts at %s%s" % [Clarity.TEAM_NAMES[t], s.name, _now_homes(recipe, r)])


func toggle_lane(a: int, b: int) -> void:
	var had: bool = _has_lane(a, b)
	change(GalaxyLib.toggle_lane(recipe, a, b), "Lane %s - %s %s%s" % [recipe.systems[a].name, recipe.systems[b].name, "removed" if had else "added", _homes_too([a, b])])


func resize_to(systems: int, teams: int) -> void:
	if systems == recipe.systems.size() and teams == recipe.homes.size():
		_refresh()   # it is so already; the button stays down
		return
	var r := GalaxyLib.resize(recipe, systems, teams, _dice())
	for i in kept.keys():
		if i >= r.systems.size():
			kept.erase(i)
	change(r, "%d systems, %d teams%s" % [r.systems.size(), teams, _now_homes(recipe, r, ". With fewer teams its own come back")])


func save() -> bool:
	var other := GalaxyLib.taken(name_edit.text)
	if other != "" and other != str(recipe.get("from", "")) and not _replace:
		_ask_replace(other)
		return false
	_replace = false
	var why := GalaxyLib.save(recipe, name_edit.text)
	if why != "":
		_say("Not saved: %s%s." % [why, ". Type it and press Enter, then it goes on" if _then.is_valid() else ""])
		if name_edit.text.strip_edges() == "":
			name_edit.grab_focus()
		return false
	recipe["title"] = name_edit.text.strip_edges()
	recipe["from"] = GalaxyLib.taken(name_edit.text)
	GalaxyLib.remove(recipe.from, GalaxyLib.played_dir())   # saved by hand now
	_worked = false
	_fill_list()
	_say("Saved. The menu's Galaxy list has it too.")
	if _then.is_valid():   # PLAY (or whatever asked) waited for the name
		var go := _then
		_then = Callable()
		go.call()
	return true


## Another galaxy of yours has this name.
func _ask_replace(other: String) -> void:
	ask.ask("REPLACE %s?" % other.to_upper(), "You have another galaxy of this name. It would be gone for good.", [["back", "Choose another name"], ["yes", "Replace it"]], "back")
	if await ask.answered == "yes":
		_replace = true
		save()
	else:
		name_edit.grab_focus()
		name_edit.select_all()


## STOP: a match that can't work. "" = fine.
func problem() -> String:
	var off: Array = GalaxyLib.cut_off(recipe)[0]
	if off.is_empty():
		for i in recipe.systems.size():
			if _pic(i).get("stop", false):
				return "STOP: nobody can leave the home %s. Pick it, then CHANGE INSIDE." % recipe.systems[i].name
		return ""
	return "STOP: no lane leads to %s. Drag from one system to another." % ", ".join(off.map(func(i): return str(recipe.systems[i].name)))


func _has_lane(a: int, b: int) -> bool:
	return recipe.lanes.any(func(l): return (int(l[0]) == a and int(l[1]) == b) or (int(l[0]) == b and int(l[1]) == a))


## Before something throws away unsaved work.
func _sure(then: Callable) -> void:
	if not _worked:
		then.call()
		return
	ask.ask("SAVE THIS GALAXY?", "You changed it since the last save.", [["save", "Save"], ["drop", "Don't save"], ["back", "Go on here"]], "back")
	var a: String = await ask.answered
	if a == "drop":
		then.call()
	elif a == "save":
		_then = then   # save() calls it, now or once there is a name
		save()


func leave() -> void:
	_sure(func():
		closed.emit()
		queue_free())


func _on_play() -> void:
	if problem() != "":
		_say(problem())
		return
	var got := GalaxyLib.clean(recipe)
	if got[1] != "":
		_say("Can't be played: %s." % got[1])
		return
	# PLAY plays and asks nothing: what isn't saved keeps itself under "Played".
	if _worked or str(recipe.get("from", "")) == "":
		var name := GalaxyLib.keep_played(got[0], _own_name())
		if name != "":
			got[0]["title"] = name
	play.emit(got[0])


## A name for a galaxy nobody named: the systems its teams start from.
func _own_name() -> String:
	if name_edit.text.strip_edges() != "":
		return name_edit.text
	return "%s and %s" % [recipe.systems[int(recipe.homes[0])].name, recipe.systems[int(recipe.homes[1])].name]


# --- Pictures (worker) ----------------------------------------------------------

func _key(i: int) -> String:
	var s: Dictionary = recipe.systems[i]
	var home := func(k: int) -> bool: return recipe.homes.any(func(h): return int(h) == k)
	var out := "%s|%d|%s|%s|%s" % [s.type, s.seed, s.get("regions", ""), s.get("places", ""), recipe.lanes.filter(func(l): return i in [int(l[0]), int(l[1])])]
	if home.call(i):   # the homes share one region, laid for all of them
		for k in recipe.systems.size():
			if home.call(k):
				out += "|%d %s %d" % [k, recipe.systems[k].type, recipe.systems[k].seed]
		out += "|%s|%d|%s" % [recipe.lanes, recipe.home_seed, recipe.get("home_regions", "")]
	return out


func _changed() -> void:
	_then = Callable()   # you went on here
	picked = clampi(picked, 0, recipe.systems.size() - 1)
	_refresh()
	if not is_inside_tree() or is_instance_valid(inside):
		return   # (the editor draws its own; the pictures follow when it closes)
	if _busy:
		_again = true
		return
	_busy = true
	_again = false
	var r := recipe.duplicate(true)
	var keys: Array = range(r.systems.size()).map(func(i): return _key(i))
	_task = WorkerThreadPool.add_task(func(): _paint.call_deferred(r, keys, GalaxyLib.in_turn(_make.bind(r))), false, "galaxy pictures")


## Clouds may reach past the system's edge: on a picture (1.1 radii half
## wide, n x n) they fade out there instead of ending at the frame.
## In the worker: the real galaxy, and what its picture needs.
static func _make(r: Dictionary) -> Array:
	# A galaxy cut in two can't be generated for play; its pictures can.
	var g := Gen.generate(0, {"recipe": r}, 2)
	var out: Array = []
	var uneven := SystemEdit.homes_apart(g)
	for s in g.systems:
		var cl := SystemLook.clouds(s, 72, 256)
		var R := Gen.radius_of(s)
		var st := Gen.star_of(s)
		var flat := func(p: Vector3) -> Vector2: return Vector2(p.x, p.z) / R
		out.append({"image": cl.image, "by": cl.by, "type": str(s.type), "uneven": "" if uneven.is_empty() or s.homes.is_empty() else str(uneven[0].text), "stop": not s.homes.is_empty() and SystemCheck.marks(s).any(func(m): return m.stop), "extra": str(s.get("cool_extra", "")), "cool": str(s.get("cool", "")), "kind": str(st.kind),
			"star": float(st.r) / R, "heat": float(st.heat) / R,
			"worlds": s.planets.map(func(p): return [flat.call(Gen.planet_pos(p, 0.0)), float(p[1]) / R]),
			"gates": s.jumps.values().map(flat), "outposts": s.get("outposts", {}).keys().map(func(t): return [int(t), flat.call(s.outposts[t])]),
			"exchange": [flat.call(s.station)] if s.get("trader", false) and s.has("station") and s.homes.is_empty() else [], "nests": s.get("nests", []).map(flat)})
	return out


func _paint(r: Dictionary, keys: Array, made: Array) -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_busy = false
	for p in made:
		p["tex"] = ImageTexture.create_from_image(p.image)
		for k in p.by:   # what the key lights up
			p.by[k] = ImageTexture.create_from_image(p.by[k])
	pics = made
	pic_keys = keys
	# The standout the generator gave it belongs to the galaxy from now on.
	if var_to_str(r) == var_to_str(recipe):
		for i in made.size():
			if made[i].extra != "":
				recipe.systems[i]["extra"] = made[i].extra
	if _again:
		_changed()
	else:
		_refresh()


func ready_pics() -> bool:
	return not _busy and pics.size() == recipe.systems.size()


func _pic(i: int) -> Dictionary:
	return pics[i] if i < pics.size() and pic_keys[i] == _key(i) else {}


# --- Drawing ------------------------------------------------------------------

func _picture(ci: Control, c: Vector2, r: float, i: int) -> void:
	var t: Dictionary = Gen.TYPES[recipe.systems[i].type]
	var p := _pic(i)
	ci.draw_circle(c, r, SystemLook.SPACE)
	if p.is_empty():
		SystemLook.star(ci, c, r * 0.06, 0.0, t.star, "star")
		ci.draw_string(_font, c + Vector2(-r, r * 0.45), "...", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 16, Color(0.7, 0.75, 0.85))
		return
	var all := Rect2(c - Vector2(r, r) * SystemLook.REACH, Vector2(r, r) * SystemLook.REACH * 2.0)
	ci.draw_texture_rect(p.tex, all, false)
	if p.by.has(_lit):
		ci.draw_texture_rect(p.by[_lit], all, false, Color(PALE, 0.75))
	SystemLook.star(ci, c, p.star * r, p.heat * r, t.star, p.kind, r * 0.055)
	for w in p.worlds:
		SystemLook.world(ci, c + w[0] * r, maxf(2.2, w[1] * r), c)
	for q in p.gates:
		SystemLook.gate(ci, c + q * r, maxf(4.0, r * 0.06) * (1.7 if _lit == "gate" else 1.0))
	for q in p.nests:
		SystemLook.nest(ci, c + q * r, maxf(5.0, r * 0.07) * (1.6 if _lit == "nest" else 1.0))
	for q in p.exchange:
		SystemLook.exchange(ci, c + q * r, maxf(3.0, r * 0.045) * (1.8 if _lit == "exchange" else 1.0))
	for q in p.outposts:
		SystemLook.outpost(ci, c + q[1] * r, maxf(4.0, r * 0.06) * (1.7 if _lit == "outpost" else 1.0), Clarity.TEAM_GLOW[q[0]])


## What the key names: only what is on this map, in one order.
func _on_map_now() -> Array:
	var out: Array = []
	for i in recipe.systems.size():
		var p := _pic(i)
		if p.is_empty():
			continue
		for k in [["gate", p.gates], ["outpost", p.outposts], ["exchange", p.exchange], ["nest", p.nests], ["world", p.worlds]]:
			if not k[1].is_empty() and not k[0] in out:
				out.append(k[0])
	out.sort_custom(func(a, b): return KEY.find(a) < KEY.find(b))
	for i in recipe.systems.size():
		var p := _pic(i)
		for k in p.get("by", {}):
			if not k in out:
				out.append(k)
	return out


func _draw_sign(on: Control, k: String) -> void:
	var c := Vector2(10, 9)
	match k:
		"gate": SystemLook.gate(on, c, 6.0)
		"outpost": SystemLook.outpost(on, c, 6.0, Color(0.75, 0.8, 0.88))
		"exchange": SystemLook.exchange(on, c, 5.0)
		"nest": SystemLook.nest(on, c, 8.0)
		"world": SystemLook.world(on, c, 4.5, Vector2.ZERO)
		_: on.draw_texture_rect(SystemLook.patch(k), Rect2(0, 2, 20, 14), false)


func _fill_key() -> void:
	if range(recipe.systems.size()).any(func(i): return _pic(i).is_empty()):
		return   # the pictures are on their way: the old key stays till then
	var now := _on_map_now()
	if now == _key_now:
		return
	_key_now = now
	_lit = ""
	for c in _key_row.get_children():
		_key_row.remove_child(c)
		c.queue_free()
	for k: String in now:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 5)
		h.mouse_filter = Control.MOUSE_FILTER_STOP
		h.mouse_entered.connect(func(): _lit = k; map.queue_redraw(); _sys_pic.queue_redraw())
		h.mouse_exited.connect(func(): _lit = "" if _lit == k else _lit; map.queue_redraw(); _sys_pic.queue_redraw())
		var sign := Control.new()
		sign.custom_minimum_size = Vector2(20, 18)
		sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sign.draw.connect(_draw_sign.bind(sign, k))
		h.add_child(sign)
		_label(h, KEY_WORD.get(k, SystemLook.word(k)), 13, Color(0.78, 0.83, 0.92)).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_key_row.add_child(h)


func at(i: int) -> Vector2:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for s in recipe.systems:
		var q := Vector2(s.ly[0], -s.ly[1])
		lo = lo.min(q)
		hi = hi.max(q)
	# Room for the discs and the words under them.
	var room := Rect2(Vector2(DISC + 26, DISC + 30), map.size - Vector2(DISC * 2 + 52, DISC * 2 + 92))
	var span := (hi - lo).max(Vector2(0.1, 0.1))
	var k := minf(room.size.x / span.x, room.size.y / span.y)
	var s: Dictionary = recipe.systems[i]
	return room.get_center() + (Vector2(s.ly[0], -s.ly[1]) - (lo + hi) * 0.5) * k


func dice_at(i: int) -> Rect2:
	return Rect2(at(i) + Vector2(DISC * 0.62, -DISC - 8), Vector2(26, 26))


func lock_at(i: int) -> Rect2:
	return Rect2(at(i) + Vector2(-DISC * 0.62 - 26, -DISC - 8), Vector2(26, 26))


## Whose lock and dice stand there: the picked system's and the one under the
## mouse. On all of them they lay on their neighbours' words (29 Dec).
func _handy(i: int) -> bool:
	if i == picked:
		return true
	var under := _system_under(_mouse)
	return i == under if under >= 0 else dice_at(i).has_point(_mouse) or lock_at(i).has_point(_mouse)


func _system_under(p: Vector2) -> int:
	for i in recipe.systems.size():
		if p.distance_to(at(i)) < DISC:
			return i
	return -1


func _lane_under(p: Vector2) -> int:
	for k in recipe.lanes.size():
		var l: Array = recipe.lanes[k]
		if Geometry2D.get_closest_point_to_segment(p, at(int(l[0])), at(int(l[1]))).distance_to(p) < 9.0:
			return k
	return -1


func _words(c: Vector2, t: String, size: int, col: Color) -> void:
	map.draw_string_outline(_font, c + Vector2(-140, 0), t, HORIZONTAL_ALIGNMENT_CENTER, 280, size, 5, Color(0.01, 0.015, 0.03))
	map.draw_string(_font, c + Vector2(-140, 0), t, HORIZONTAL_ALIGNMENT_CENTER, 280, size, col)


func _line(i: int) -> String:
	var type := str(recipe.systems[i].type)
	return "%s · hostility %d" % [Gen.TYPES[type].name, ST.hostility(type)]


## Where the words under a system stand.
func label_box(i: int, at_side: Vector2) -> Rect2:   # x aside, y 1 = kind and hostility on two lines
	var line := _line(i) if at_side.y == 0.0 else _line(i).get_slice(" · ", 0)
	var wide := maxf(_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, _font.get_string_size(str(recipe.systems[i].name), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 40.0) + 10.0
	return Rect2(at(i) + Vector2(at_side.x - wide * 0.5, DISC + 4), Vector2(wide, (52 if _pic(i).get("cool", "") != "" else 38) + 16.0 * at_side.y))


## What no other system's words may lie on: its disc, and its teams' plates.
func solid(i: int) -> Array:
	var c := at(i)
	var teams: int = recipe.homes.filter(func(h): return int(h) == i).size()
	return [Rect2(c - Vector2(DISC, DISC) * 0.9, Vector2(DISC, DISC) * 1.8), Rect2(c + Vector2(-DISC * 0.5, -DISC), Vector2(DISC, DISC)), Rect2(c + Vector2(-31, -DISC - 4 - 20 * teams), Vector2(62, 20 * teams))]


## How far each system's words step aside so that they lie on nothing (vision, 29 Dec).
func label_sides() -> Array:
	var out: Array = []
	var taken: Array = []
	for i in recipe.systems.size():
		var best := Vector2.ZERO
		var least := INF
		for k in 74:   # aside first, then on two lines
			var by := Vector2(6.0 * ceili((k % 37) * 0.5) * (1.0 if k % 2 == 0 else -1.0), k / 37)
			var box := label_box(i, by)
			var bad := 0.0
			for o in recipe.systems.size():
				if o != i:
					for r: Rect2 in solid(o):
						bad += box.intersection(r).get_area()
			for r: Rect2 in taken:
				bad += box.intersection(r).get_area()
			if box.position.x < 2.0 or box.end.x > map.size.x - 2.0:
				bad += 500.0
			if bad < least - 1.0:
				least = bad
				best = by
			if bad == 0.0:
				break
		out.append(best)
		taken.append(label_box(i, best))
	return out


func _draw_map() -> void:
	SystemLook.sky(map, map.size)
	var over := _system_under(_mouse)
	var lane := _lane_under(_mouse) if over < 0 and _drag_from < 0 and _hit(_mouse)[0] == "" else -1
	for k in recipe.lanes.size():
		var l: Array = recipe.lanes[k]
		var a := at(int(l[0]))
		var b := at(int(l[1]))
		map.draw_line(a, b, STOP if k == lane else Color(0.6, 0.8, 1.0, 0.55), 4.0 if k == lane else 2.5, true)
		if k == lane:
			_words(_mouse + Vector2(0, -14), "click: remove this lane", 14, STOP)
	if _drag_from >= 0 and over != _drag_from:
		map.draw_line(at(_drag_from), at(over) if over >= 0 else _mouse, PALE, 3.0, true)
	var off: Array = GalaxyLib.cut_off(recipe)[0]
	var sides := label_sides()
	for i in recipe.systems.size():
		var c := at(i)
		var s: Dictionary = recipe.systems[i]
		var t: Dictionary = Gen.TYPES[s.type]
		_picture(map, c, DISC, i)
		map.draw_arc(c, DISC, 0, TAU, 48, Color.WHITE if i == picked else (STOP if i in off else Color(t.star, 0.75)), 3.0 if i == picked else 1.5, true)
		# Who starts here: the team's colour and its name.
		var n := 0
		for h in recipe.homes.size():
			if int(recipe.homes[h]) == i:
				var w := 62.0
				var q := c + Vector2(-w * 0.5, -DISC - 24 - 20 * n)
				map.draw_rect(Rect2(q, Vector2(w, 18)), Clarity.TEAM_GLOW[h].darkened(0.55))
				map.draw_rect(Rect2(q, Vector2(w, 18)), Clarity.TEAM_GLOW[h], false, 1.5)
				map.draw_string(_font, q + Vector2(0, 14), Clarity.TEAM_NAMES[h], HORIZONTAL_ALIGNMENT_CENTER, w, 13, Color.WHITE)
				n += 1
		var w: Vector2 = c + Vector2(sides[i].x, DISC)
		_words(w + Vector2(0, 19), str(s.name), 17, Color.WHITE)
		var y := 36.0
		for line in (Array(_line(i).split(" · ")) if sides[i].y > 0.0 else [_line(i)]):
			var wide := _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 10.0
			map.draw_rect(Rect2(w + Vector2(-wide * 0.5, y - 12.0), Vector2(wide, 16)), Color(0.015, 0.022, 0.045, 0.9))   # no lane through the words
			_words(w + Vector2(0, y), line, 13, Color(0.78, 0.83, 0.92))
			y += 16.0
		var cool: String = _pic(i).get("cool", "")
		if cool != "" and cool != str(t.name):
			_words(w + Vector2(0, y), cool, 13, PALE)
		if kept.has(i) and not _handy(i):   # kept: a small lock before the name
			var x := _font.get_string_size(str(s.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x * 0.5 + 12.0
			_draw_bow(w + Vector2(-x, 14), 0.75, true, PALE)
	for i in recipe.systems.size():   # over everything else
		if _handy(i):
			_draw_dice(dice_at(i))
			_draw_lock(lock_at(i), kept.has(i))


func _draw_dice(r: Rect2) -> void:
	var hot := r.has_point(_mouse)
	map.draw_rect(r, Color(0.16, 0.25, 0.38) if not hot else BLUE.darkened(0.3))
	map.draw_rect(r, BLUE, false, 1.5)
	for q in [Vector2(0.27, 0.27), Vector2(0.73, 0.27), Vector2(0.5, 0.5), Vector2(0.27, 0.73), Vector2(0.73, 0.73)]:
		map.draw_circle(r.position + r.size * q, 2.4, Color.WHITE)


func _draw_lock(r: Rect2, on: bool) -> void:
	var hot := r.has_point(_mouse)
	map.draw_rect(r, PALE.darkened(0.55) if on else (Color(0.16, 0.25, 0.38) if not hot else BLUE.darkened(0.3)))
	map.draw_rect(r, PALE if on else BLUE, false, 1.5)
	var c := r.get_center()
	_draw_bow(c, 1.0, on, Color.WHITE)


## Shut = kept; open bow = free.
func _draw_bow(c: Vector2, k: float, on: bool, col: Color) -> void:
	map.draw_rect(Rect2(c + Vector2(-6, -1) * k, Vector2(12, 8) * k), col)
	map.draw_arc(c + Vector2(0 if on else 4, -2) * k, 4.0 * k, PI, TAU, 10, col, 2.0 * k, true)


# --- Mouse and keys --------------------------------------------------------------

## What lies under the mouse: [kind, index].
func _hit(p: Vector2) -> Array:
	for i in recipe.systems.size():
		if not _handy(i):
			continue
		if dice_at(i).has_point(p):
			return ["dice", i]
		if lock_at(i).has_point(p):
			return ["lock", i]
	var s := _system_under(p)
	if s >= 0:
		return ["system", s]
	return ["", -1]


func _map_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_mouse = e.position
		var h := _hit(_mouse)
		map.tooltip_text = {"dice": "Roll this system again. The others stay.", "lock": "Keep: ROLL SYSTEMS leaves this system alone."}.get(h[0], "")
		map.queue_redraw()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_mouse = e.position
		var h := _hit(_mouse)
		if e.pressed:
			match h[0]:
				"dice": roll_one(h[1])
				"lock":
					if kept.has(h[1]):
						kept.erase(h[1])
					else:
						kept[h[1]] = true
					_say("%s: ROLL SYSTEMS %s" % [recipe.systems[h[1]].name, "leaves it alone" if kept.has(h[1]) else "changes it again"])
				"system":
					picked = h[1]
					if e.double_click:
						open_inside()
						return
					_drag_from = h[1]
					_refresh()
				_:
					var l := _lane_under(_mouse)
					if l >= 0:
						toggle_lane(int(recipe.lanes[l][0]), int(recipe.lanes[l][1]))
		else:
			var from := _drag_from
			_drag_from = -1
			if from >= 0 and h[0] == "system" and h[1] != from:
				if _has_lane(from, h[1]):
					_say("There is a lane already. Click it to remove it.")
				else:
					toggle_lane(from, h[1])
			map.queue_redraw()


func _unhandled_key_input(e: InputEvent) -> void:
	if not e.pressed or ask.visible or is_instance_valid(inside):
		return
	if e.keycode == KEY_ESCAPE:
		leave()
	elif e.keycode == KEY_Z and e.ctrl_pressed and not e.shift_pressed:
		undo()
	elif e.ctrl_pressed and (e.keycode == KEY_Y or e.keycode == KEY_Z):
		redo()
	else:
		return
	get_viewport().set_input_as_handled()


# --- Controls ---------------------------------------------------------------------

func _button(parent: Control, id: String, text: String, does: Callable, tip := "", col := BLUE, font := 15) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.add_theme_font_size_override("font_size", font)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened({"normal": 0.68, "hover": 0.5, "pressed": 0.38, "disabled": 0.85}[st])
		if st == "pressed":
			sb.border_color = Color.WHITE
			sb.set_border_width_all(2)
		sb.set_corner_radius_all(5)
		sb.set_content_margin_all(6)
		sb.content_margin_left = 11
		sb.content_margin_right = 11
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(does)
	parent.add_child(b)
	if id != "":
		buttons[id] = b
	return b


func _label(parent: Control, text: String, size := 15, col := Color(0.86, 0.9, 1.0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l


func _row(parent: Control, gap := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	parent.add_child(h)
	return h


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
	# Top: name, keep it, share it, play it.
	var top := _row(v)
	_label(top, "GALAXIES", 24)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Name this galaxy"
	name_edit.max_length = GalaxyLib.TITLE_MAX
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_submitted.connect(func(_t): save())
	top.add_child(name_edit)
	_button(top, "save", "Save", save)
	_button(top, "copy", "Copy code", func():
		DisplayServer.clipboard_set(GalaxyLib.to_code(recipe))
		_say("Code copied. Paste it to a friend: they press Paste code."), "The whole galaxy as text, to send to a friend.")
	_button(top, "paste", "Paste code", func():
		var got := GalaxyLib.from_code(DisplayServer.clipboard_get())
		if got[1] != "":
			_say("Can't paste: %s." % got[1])
		else:
			_sure(func(): open(got[0], "Pasted: %s" % got[0].title)), "Opens a galaxy from a code you copied.")
	_empty_l = _label(top, "", 14, Color.WHITE)
	_button(top, "bots", "Turn them on", func():
		Net.settings.galaxy_bots = true
		_refresh(), "Teams without players are flown by bots, as with Bot teams on the menu's page.")
	_button(top, "play", "PLAY", _on_play, "Start a match in this galaxy. Friends on your network can join.", Color("4fd18b"), 18).custom_minimum_size.x = 110
	_button(top, "back", "Back (Esc)", leave)
	var mid := _row(v, 10)
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Left: the saved ones.
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 218
	mid.add_child(left)
	_button(left, "new", "+ New galaxy", func(): _sure(func(): open(GalaxyLib.fresh(_dice(), recipe.systems.size(), recipe.homes.size()), "A new galaxy")), "A new map with new lanes. ROLL SYSTEMS keeps the lanes and every locked system.")
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(sc)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	_label(left, "ON THIS MAP", 13, Color(0.62, 0.7, 0.85))
	_key_row = VBoxContainer.new()
	_key_row.add_theme_constant_override("separation", 1)
	left.add_child(_key_row)
	# Middle: the map and what changes all of it.
	var cen := VBoxContainer.new()
	cen.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(cen)
	var steps := _row(cen, 6)
	for k in ["Roll until you like it", "Click a system to change it", "PLAY"]:
		var n := steps.get_child_count() / 2 + 1
		_label(steps, str(n) if n == 1 else "   %d" % n, 15, PALE)
		_label(steps, k, 15)
	map = Control.new()
	map.clip_contents = true
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	map.draw.connect(_draw_map)
	map.gui_input.connect(_map_input)
	map.resized.connect(map.queue_redraw)
	map.mouse_exited.connect(func(): _mouse = Vector2(-999, -999); map.queue_redraw())
	cen.add_child(map)
	var say := _row(cen)
	_status_l = _label(say, "", 15)
	_status_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_l.custom_minimum_size.y = 24
	_fix = _button(say, "fix", "Fix: add the shortest lane", func():
		var l: Array = GalaxyLib.cut_off(recipe)[1]
		toggle_lane(l[0], l[1]), "", STOP)
	# Always this high: the map above must not jump when a line comes.
	var facts := _row(cen, 6)
	facts.custom_minimum_size.y = 20
	_sign = Control.new()
	_sign.custom_minimum_size = Vector2(18, 18)
	_sign.draw.connect(func():   # an outline: advice, nothing is in danger
		_sign.draw_polyline(PackedVector2Array([Vector2(9, 2), Vector2(17, 17), Vector2(1, 17), Vector2(9, 2)]), PALE, 1.5, true)
		_sign.draw_line(Vector2(9, 7), Vector2(9, 12), PALE, 1.8)
		_sign.draw_line(Vector2(9, 14), Vector2(9, 15.6), PALE, 1.8))
	facts.add_child(_sign)
	_fact_l = _label(facts, "", 14)
	var bar := _row(cen, 6)
	_label(bar, "Teams")
	for n in [2, 3, 4]:
		_button(bar, "teams%d" % n, str(n), func(): resize_to(recipe.systems.size(), n)).toggle_mode = true
	_label(bar, "  Systems")
	for n in [3, 4, 5]:
		_button(bar, "systems%d" % n, str(n), func(): resize_to(n, recipe.homes.size())).toggle_mode = true
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(gap)
	_button(bar, "undo", "Undo", undo, "Ctrl+Z")
	_button(bar, "redo", "Redo", redo, "Ctrl+Y")
	var roll := VBoxContainer.new()
	roll.add_theme_constant_override("separation", 0)
	bar.add_child(roll)
	_button(roll, "roll", "ROLL SYSTEMS", roll_all, "New systems for all that aren't locked.", PALE, 18)
	_here = _label(roll, "", 13)
	_here.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for c in bar.get_children():   # one row of buttons, the words hang under it
		c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	# Right: the picked system.
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 322   # four teams' names in a row
	mid.add_child(right)
	_sys_name = LineEdit.new()
	_sys_name.max_length = 24
	_sys_name.add_theme_font_size_override("font_size", 18)
	_sys_name.tooltip_text = "The system's name"
	var rename := func(t: String):
		t = t.strip_edges()
		if t != "" and t != str(recipe.systems[picked].name):
			if recipe.systems.any(func(s): return str(s.name) == t):
				_say("Another system has that name.")
				return
			var r := recipe.duplicate(true)
			r.systems[picked].name = t
			change(r, "Renamed to %s" % t)
	_sys_name.text_submitted.connect(func(t): rename.call(t); _sys_name.release_focus())
	_sys_name.focus_exited.connect(func(): rename.call(_sys_name.text))
	right.add_child(_sys_name)
	_sys_pic = Control.new()
	_sys_pic.custom_minimum_size.y = 196
	_sys_pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_sys_pic.draw.connect(func():
		_picture(_sys_pic, _sys_pic.size * 0.5, 94.0, picked)
		_sys_pic.draw_arc(_sys_pic.size * 0.5, 94.0, 0, TAU, 64, Color(0.6, 0.8, 1.0, 0.5), 1.5, true))
	right.add_child(_sys_pic)
	_button(right, "inside", "CHANGE INSIDE", open_inside, "", PALE, 17)
	_sys_line = _label(right, "", 16, Color.WHITE)   # the kind, and under it how deadly: always two lines
	_sys_line.clip_text = true
	_sys_line.custom_minimum_size.x = 300
	_sys_note = _label(right, "", 14)
	_sys_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sys_note.custom_minimum_size.x = 300
	_starts = _row(right, 5)
	_type_head = _label(right, "", 13, Color(0.62, 0.7, 0.85))
	var ts := ScrollContainer.new()
	ts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ts.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(ts)
	var types := VBoxContainer.new()
	types.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	types.add_theme_constant_override("separation", 2)
	ts.add_child(types)
	var all: Array = Gen.TYPES.keys().filter(func(t): return ST.roll_weight(t) > 0.0)
	all.sort_custom(func(a, b): return [ST.hostility(a), str(Gen.TYPES[a].name)] < [ST.hostility(b), str(Gen.TYPES[b].name)])
	for t in all:
		var b := _button(types, "", "%d   %s" % [ST.hostility(t), Gen.TYPES[t].name], func(): set_type(t), "", Color(Gen.TYPES[t].star).lerp(BLUE, 0.55), 14)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		type_rows[t] = b
	ask = AskBox.new()
	add_child(ask)
	_fill_list()


func _fill_list() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var names := GalaxyLib.names()
	_label(_list, "SAVED", 13, Color(0.62, 0.7, 0.85))
	if names.is_empty():
		var l := _label(_list, "None yet. Name the galaxy at the top and press Save.", 14, Color(0.7, 0.76, 0.88))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 200
	for t in names:
		_list_row(t, "")
	var played := GalaxyLib.played()
	if not played.is_empty():
		var l := _label(_list, "PLAYED (the last %d)" % GalaxyLib.PLAYED_MAX, 13, Color(0.62, 0.7, 0.85))
		l.tooltip_text = "Galaxies you played without saving them. Open one and press Save to keep it."
		l.mouse_filter = Control.MOUSE_FILTER_STOP
	for t in played:
		_list_row(t, GalaxyLib.played_dir())


func _list_row(t: String, dir: String) -> void:
	var got := GalaxyLib.load_named(t, dir)
	var h := _row(_list, 4)
	var b := _button(h, ("open " if dir == "" else "open played ") + t, t, func(): _sure(func():
		if got[1] == "":
			open(got[0].duplicate(true), "Opened: %s" % t)
			if dir == "":
				recipe["from"] = t
			name_edit.text = t), t if got[1] == "" else "Can't be opened: %s." % got[1])
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.disabled = got[1] != ""
	b.custom_minimum_size.y = 46
	var small := Control.new()
	small.custom_minimum_size = Vector2(56, 46)
	small.mouse_filter = Control.MOUSE_FILTER_IGNORE
	small.draw.connect(func(): _draw_small(small, got[0]))
	h.add_child(small)
	h.move_child(small, 0)
	if dir != "":
		return   # the oldest goes by itself
	_button(h, "delete " + t, "X", func():
		ask.ask("DELETE %s?" % t.to_upper(), "The saved galaxy is gone for good.", [["no", "Keep it"], ["yes", "Delete"]], "no")
		if await ask.answered == "yes":
			GalaxyLib.remove(t)
			_fill_list()
			_say("%s deleted" % t), "Delete")


## A saved galaxy in the list: its systems and lanes.
func _draw_small(c: Control, r: Dictionary) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.015, 0.022, 0.045))
	if r.is_empty():
		return
	var far := 0.1
	for s in r.systems:
		far = maxf(far, maxf(absf(s.ly[0]) * c.size.y / c.size.x, absf(s.ly[1])))
	var p := func(i: int) -> Vector2: return c.size * 0.5 + Vector2(r.systems[i].ly[0], -r.systems[i].ly[1]) * (c.size.y * 0.5 - 6.0) / far
	for l in r.lanes:
		c.draw_line(p.call(int(l[0])), p.call(int(l[1])), Color(0.6, 0.8, 1.0, 0.6), 1.0, true)
	for i in r.systems.size():
		c.draw_circle(p.call(i), 4.0, Gen.TYPES[r.systems[i].type].star)
	for h in r.homes.size():
		c.draw_arc(p.call(int(r.homes[h])), 5.5, 0, TAU, 16, Clarity.TEAM_GLOW[h], 2.0, true)


func _say(t: String) -> void:
	status = t
	_refresh()


func _refresh() -> void:
	if map == null:
		return
	var s: Dictionary = recipe.systems[picked]
	var t: Dictionary = Gen.TYPES[s.type]
	var stop := problem()
	_status_l.text = stop if stop != "" else (status if status != "" else "Click a system to change it. Drag from one to another for a lane, click a lane to remove it.")
	var uneven := ""   # fair or not is the player's call, but never without being told
	for i in recipe.systems.size():
		uneven = str(_pic(i).get("uneven", "")) if uneven == "" else uneven
	_status_l.add_theme_color_override("font_color", STOP if stop != "" else Color(0.86, 0.9, 1.0))
	# Homes may differ (G, 29 Dec): the gates are a plain fact, a sign only where
	# one home is far better placed.
	var fact := SystemEdit.gates_fact(recipe)
	_sign.visible = uneven != ""
	_fact_l.text = uneven if uneven != "" else fact
	_fact_l.add_theme_color_override("font_color", PALE if uneven != "" else Color.WHITE)
	_fact_l.tooltip_text = fact
	_fix.visible = stop != "" and not GalaxyLib.cut_off(recipe)[0].is_empty()
	buttons.play.disabled = stop != ""
	buttons.play.tooltip_text = stop if stop != "" else "Start a match in this galaxy. Friends on your network can join."
	# A match without an enemy is fine (practice), but never a surprise.
	var alone: bool = not Net.settings.get("galaxy_bots", false) and not Net.settings.get("together", false)
	_empty_l.text = "Bot teams are off: %s" % ("nobody plays RED" if recipe.homes.size() == 2 else "nobody plays the others") if alone else ""
	_empty_l.visible = alone
	buttons.bots.visible = alone
	buttons.undo.disabled = _undo.is_empty()
	buttons.redo.disabled = _redo.is_empty()
	for n in [2, 3, 4]:
		buttons["teams%d" % n].set_pressed_no_signal(recipe.homes.size() == n)
	for n in [3, 4, 5]:
		buttons["systems%d" % n].set_pressed_no_signal(recipe.systems.size() == n)
		buttons["systems%d" % n].disabled = n < recipe.homes.size()
		buttons["systems%d" % n].tooltip_text = "Every team needs its own system." if n < recipe.homes.size() else ""
	if not _sys_name.has_focus():
		_sys_name.text = str(s.name)
	_sys_line.text = "%s\n%s" % [t.name, ST.level_words(str(s.type))]
	_sys_note.text = str(t.tldr)
	var knot := str(s.type) == "tangle"
	buttons.inside.disabled = knot or not ready_pics()
	buttons.inside.tooltip_text = "Knotted space can't be changed inside." if knot else "Move and size its clouds, worlds, gates and ore. Double-click the system does the same."
	var home: bool = recipe.homes.any(func(h): return int(h) == picked)
	_type_head.text = "CHANGE IT TO" + ("  (grey: too deadly for a home)" if home else "")
	# Made anew only for another number of teams: a refresh (the pictures come
	# in from behind) would take a button away between press and release.
	if _starts.get_child_count() != recipe.homes.size() + 1:
		for c in _starts.get_children():
			_starts.remove_child(c)
			c.queue_free()
		_label(_starts, "Starts here:", 14)
		for h in recipe.homes.size():
			var b := _button(_starts, "home%d" % h, Clarity.TEAM_NAMES[h], func(): set_home(h), "%s starts in this system." % Clarity.TEAM_NAMES[h], Clarity.TEAM_GLOW[h], 13)
			b.toggle_mode = true
	for h in recipe.homes.size():
		buttons["home%d" % h].set_pressed_no_signal(int(recipe.homes[h]) == picked)
	for k in type_rows:
		type_rows[k].set_pressed_no_signal(k == str(s.type))
		type_rows[k].disabled = home and not ST.home_ok(k)
		type_rows[k].tooltip_text = "Too deadly for a home." if type_rows[k].disabled else "%s\n%s" % [Gen.TYPES[k].name, Gen.TYPES[k].tldr]
	_here.text = "keeps lanes and locked systems" if _rolled else "START HERE"
	_here.add_theme_color_override("font_color", Color(0.62, 0.7, 0.85) if _rolled else Color("f0e442"))
	_fill_key()
	map.queue_redraw()
	_sys_pic.queue_redraw()

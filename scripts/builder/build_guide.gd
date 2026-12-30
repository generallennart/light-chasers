class_name BuildGuide
extends Control
## Build School: the guided first build inside the builder (G 2026-12-10:
## build mode "very confusing", needs a better tutorial; vision: about
## 3 minutes, real clicks on the real builder, no text boxes, ends in a
## test flight of the ship you built). Flight School's "You're ready" panel
## leads here, the builder starts it the first time it opens, and LEARN
## starts it again.
##
## Each step: one short line, the spot on the grid to click (pulsing), the
## button to press (pulsing outline), a check that moves on by itself.

const DONE_COL := Color("8ccbff")
const CARD_COL := Color(0.035, 0.05, 0.085, 0.96)
const MARK := Color("f0e442")
const SEEN_FILE := "user://builder.cfg"

var b: Node                      # the ship builder
var steps: Array = []
var index := -1
var autoplay := false
var _card: PanelContainer
var _head: Label
var _text: RichTextLabel
var _flash := 0.0
var _hover_held := 0.0
var _t := 0.0
## "school" = Build School (a new ship from a cockpit to its first flight), "more" =
## its second half (doors, a second deck, a gunner, tips), "fix" = Fix this ship
## (a broken Ranger: read the checks list, Fix, right-click, refit, fly).
## Ten steps in one took a careful reader 160 s to the first flight, and half of
## them were no part of a first ship (measured 29 Dec, --coldrun-school).
const HEADS := {"school": "BUILD SCHOOL", "more": "DOORS, DECKS, GUNNERS", "fix": "FIX THIS SHIP", "offer": "BUILD SCHOOL"}
## The thruster's only way in: without it nobody walks there.
static var DOOR := Doorways.key(Vector3i(-2, 0, 1), Vector3i(-2, 0, 2))
static var flown := ""           # the school's ship that has just taken off
static var offering := ""        # the ship whose offer has no answer yet
var _on_btn: Button              # "Go on", only on the offer after the flight
var _skip_btn: Button
var lesson := "school"
var _ex_blocks: Array = []     # fix lesson: blocks behind the back thrusters
var _line_blocks: Array = []   # fix lesson: armour in front of the pilot lasers
var _rev_spots: Array = []
var _side_h := 0.0             # card height the side slot was last laid out for     # fix lesson: where the reverse thrusters were


## Has this player been through Build School (or skipped it)?
static func seen() -> bool:
	var cf := ConfigFile.new()
	return cf.load(SEEN_FILE) == OK and cf.get_value("builder", "guided", false)


static func mark_seen() -> void:
	var cf := ConfigFile.new()
	cf.load(SEEN_FILE)
	cf.set_value("builder", "guided", true)
	cf.save(SEEN_FILE)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card = PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = CARD_COL
	st.border_color = MARK
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.set_content_margin_all(10)
	_card.add_theme_stylebox_override("panel", st)
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_card.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	_head = Label.new()
	_head.add_theme_font_size_override("font_size", 13)
	_head.add_theme_color_override("font_color", MARK)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_head)
	_on_btn = Button.new()
	_on_btn.text = "Go on"
	_on_btn.focus_mode = Control.FOCUS_NONE
	_on_btn.visible = false
	_on_btn.pressed.connect(func():
		_answered()
		lesson = "more"
		begin())
	row.add_child(_on_btn)
	var skip := Button.new()
	_skip_btn = skip
	skip.text = "End guide"
	skip.focus_mode = Control.FOCUS_NONE
	for q in [_on_btn, skip]:
		q.add_theme_font_size_override("font_size", 14)
	skip.pressed.connect(stop)
	row.add_child(skip)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.custom_minimum_size = Vector2(460, 0)
	_text.add_theme_font_size_override("normal_font_size", 16)
	_text.add_theme_font_size_override("bold_font_size", 16)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_text)


## Starts from a fresh frame: a cockpit and a corridor, nothing else.
func begin() -> void:
	if lesson == "fix":
		_begin_fix()
		return
	if lesson == "more":
		_begin_more()
		return
	if lesson == "offer":
		offering = b.design_name   # until it is answered: one more flight must not swallow it (30 Dec)
		_open([{"does": "offer", "text": _offer_text(), "check": func(): return false}])
		return
	mark_seen()
	_frame()
	_open(_steps())
	_say_opening()


## After the first flight: what the ship is good for, that it is kept, and whether
## it can leave the star system.
func _offer_text() -> String:
	var job := AsDesigned.note_of(b._design()).get_slice(". Weakness", 0).trim_prefix("Job: ").trim_suffix(".")
	return "[b]%s[/b] is saved: a shipyard prints it in a match.%s %s\nNext, 2 minutes: doors, a second deck, a gun for a friend." % [b.design_name,
		"" if job == "" else " Its job: %s." % job,
		_jump_said()]


## True of the ship a shipyard would print of this one, in a match with star systems.
func _jump_said() -> String:
	var d: Dictionary = b._design()
	if load("res://scripts/economy/shipyard_panel.gd").jump_note(d) != "":
		return "It [b]can't leave its star system[/b]."
	return "It jumps between star systems." if load("res://scripts/economy/shipyard_panel.gd").jump_fit(d) == "" else "The shipyard adds a jump drive."


func _open(list: Array) -> void:
	steps = list
	visible = true
	_on_btn.visible = lesson == "offer"
	_skip_btn.text = "Not now" if lesson == "offer" else "End guide"
	_go(0)


## The second half goes on with the school's ship; any other ship makes place for it.
func _begin_more() -> void:
	if not _school_ship():
		_frame()
		for part in ["reactor", "thruster", "hatch", "gun"]:
			b._refresh_info_now()
			await _solve_part(part)
		b._refresh_info_now()
		b._mark_saved()
	b._parts_mode()
	b._set_layer(0)
	_open(_more_steps())


## Still as the school left it, where the second half works on it?
func _school_ship() -> bool:
	var c: Dictionary = b.cells
	var at := func(p: Vector3i) -> String: return str(c[p][0]) if c.has(p) else ""
	return at.call(Vector3i(0, 0, -2)) == "helm" and at.call(Vector3i(0, 0, -1)) == "hull" and at.call(Vector3i(-1, 0, -2)) == "laser_lite" \
		and _count("thruster") >= 2 and _has("hatch") and not b._owner.keys().any(func(p): return p.y == 1 and c[b._owner[p]][0] != "hatch" and not c[b._owner[p]][0] in ["armor", "hull"]) and _issue("no_door") < 0


## A cockpit and a corridor, nothing else.
func _frame() -> void:
	b._snapshot()
	b.cells.clear()
	b._auto.clear()
	b._suppressed.clear()
	b.doors.clear()
	b._door_off.clear()
	b.cells[Vector3i(0, 0, -2)] = ["helm", "", "", 0, false]
	for z in range(-1, 4):
		b.cells[Vector3i(0, 0, z)] = ["hull", "", "", 0, false]
	for x in [-2, -1, 1, 2]:
		b.cells[Vector3i(x, 0, 1)] = ["hull", "", "", 0, false]
	b.design_name = DesignLib.free_name("My first ship")
	b._home = ""
	b.note = ""
	if b._name_edit:
		b._name_edit.text = b.design_name
	b._unsaved_pick()
	b.auto_doors = true
	b._auto_door_box.set_pressed_no_signal(true)
	b.auto_skin = true
	b._auto_box.set_pressed_no_signal(true)
	b.mirror = true
	b._mirror_box.set_pressed_no_signal(true)
	b.door_mode = false
	b._door_box.set_pressed_no_signal(false)
	if b.view_axis != 0:
		b._set_view(0)
	if b.build3d:
		b._b3_box.button_pressed = false
	b._rebuild_owner()
	b._reskin()
	b._set_layer(0)
	b._fitted = false
	b._rebuild()
	b._mark_saved()   # the bare frame is no work to lose
	b._refresh_info_now()


## The lesson's own status line, said after the builder's open has written its
## "new ship" line, so the status never describes a ship that is not there.
func _say_opening() -> void:
	for f in 2:
		await get_tree().process_frame
	if lesson == "fix":
		b._say("Fix this ship: a Ranger back from a fight, with its damage marked.")
	else:
		b._say("Build School: build \"My first ship\" from a cockpit and a corridor.")


## Go on or Not now: from then on it stands only under Learn (vision, 29 Dec).
func _answered() -> void:
	offering = ""
	b._cfg_set("school_offered", true)


## Does the lesson wait for TEST FLIGHT now?
func at_test() -> bool:
	return active() and steps[index].has("ui") and steps[index].ui.call() == b._test_btn


func stop() -> void:
	index = -1
	b._info_dirty = true
	visible = false
	if lesson == "offer":
		_answered()
		if b._side:
			b._side.visible = true
		b._say("Doors, decks and gunners wait under Learn.")
		return
	if b._side:
		b._side.visible = true
	b._say("Lesson ended. LEARN (top bar) starts it again." if lesson == "fix" else "Guide ended. LEARN (top bar) starts it again.")


func active() -> bool:
	return index >= 0 and index < steps.size()


## True while the step points at a place on the grid.
func points() -> bool:
	return active() and steps[index].has("cells")


## The one door this step is about, null when it is about none.
func one_door():
	if not active() or not steps[index].has("door") or not b.door_mode:
		return null
	var k: Vector4i = steps[index].door.call()
	return k if b.doors.has(k) else null


func _go(i: int) -> void:
	index = i
	_flash = 0.0
	_hover_held = 0.0
	if i >= steps.size():
		stop()
		return
	var st: Dictionary = steps[i]
	# The hatch goes on the roof: without this the next step asked for a click on
	# a block that the deck in view does not show (played as a newcomer, 29 Dec).
	if lesson == "fix" and _other_deck() != b.layer:
		b._set_layer(_other_deck())
	if st.has("enter"):
		st.enter.call()
	elif lesson == "fix":
		# The card's height changes per step and with it the grid: keep the
		# whole ship centred and clear of the key legend at the grid's foot.
		_pan_later(b.cells.keys())
	_head.text = HEADS[lesson] + ("   %d / %d" % [i + 1, steps.size()] if lesson != "offer" else "")
	_text.text = st.text
	b._info_dirty = true   # TEST FLIGHT wears the heavy frame only when it is the next click
	if i > 0:
		b._sfx("build_place")


## The deck of the marked spots, when none of them lies on the deck in view.
func _other_deck() -> int:
	var spots: Array = steps[index].cells.call() if steps[index].has("cells") else []
	return b.layer if spots.is_empty() or spots.any(func(q): return q.y == b.layer) else int(spots[0].y)


## The marked spot is as big as the part it wants: any cell of it means the whole
## spot, else a click in its middle puts the part one cell beside it.
func snap(p: Vector3i, step := -1) -> Vector3i:
	var st: Dictionary = steps[index if step < 0 else step]
	if not active() or not st.has("cells") or b._hand_empty:
		return p
	var spots: Array = st.cells.call()
	if spots.size() < 2 or not p in spots:
		return p
	var lo: Vector3i = spots[0]
	var hi := lo
	for q: Vector3i in spots:
		lo = lo.min(q)
		hi = hi.max(q)
	return lo if hi - lo + Vector3i.ONE == DesignLib.footprint(b.tool, b.rot) else p


## The next click, "" when the step's text says it all.
func _next_click(st: Dictionary) -> String:
	var deck := _other_deck()
	if deck != b.layer:
		return "The marked spot is on %s: press [b]%s[/b]." % [DesignLib.deck_name(deck), "Deck up (E)" if deck > b.layer else "Deck down (Q)"]
	return str(st.next.call()) if st.has("next") else ""


func _plain(t: String) -> String:
	var re := RegEx.new()
	re.compile("\\[[^\\]]*\\]")
	return re.sub(t, "", true)


func _process(delta: float) -> void:
	_t += delta
	if not active():
		return
	var st: Dictionary = steps[index]
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			_go(index + 1)
	elif st.check.call():
		_flash = 0.7
		(_card.get_theme_stylebox("panel") as StyleBoxFlat).border_color = DONE_COL
		_text.text = "[color=#8ccbff]Done.[/color]  " + st.text
	else:
		(_card.get_theme_stylebox("panel") as StyleBoxFlat).border_color = MARK
		# One action at a time: the line under the text names the next click.
		var click := _next_click(st)
		var t: String = st.text + ("\n[color=#f0e442]>  " + click + "[/color]" if click != "" else "")
		if _text.text != t:
			_text.text = t
	if _in_side():
		# Fix this ship: the card takes the side view's place, so the whole
		# ship and its marks keep the grid (vision 2026-12-18).
		var sr: Rect2 = b._side.get_global_rect()
		b._side.visible = false
		_text.custom_minimum_size.x = sr.size.x - 24.0
		_card.size = Vector2(sr.size.x, 0)
		_card.position = Vector2(sr.position.x, sr.end.y - _card.size.y)
		if absf(_card.size.y - _side_h) > 1.0:
			_side_h = _card.size.y
			b._relayout()   # the side slot follows the card's height
	else:
		# The card sits over the top of the grid, centred.
		var ed: Control = b._ed
		var w := minf(560.0, ed.size.x - 40.0)
		_card.size = Vector2(w, 0)
		_card.position = Vector2(ed.global_position.x + (ed.size.x - w) * 0.5, ed.global_position.y + 8.0)
	queue_redraw()


func side_card_height() -> float:
	return _card.size.y if _in_side() else 0.0


func _in_side() -> bool:
	return b._side != null   # both lessons (vision 2026-12-18: grid room at 1280)


## Pulsing outline round the button to press.
func _draw() -> void:
	if not active() or _flash > 0.0:
		return
	var st: Dictionary = steps[index]
	if st.has("ui"):
		var c = st.ui.call()
		if c is Control and c.is_visible_in_tree():
			var r: Rect2 = c.get_global_rect()
			# A long list inside a scroll box: outline only the part on screen.
			var par: Node = c.get_parent()
			while par is Control:
				if par is ScrollContainer:
					r = r.intersection((par as Control).get_global_rect())
				par = par.get_parent()
			r = r.grow(3.0 + 3.0 * (0.5 + 0.5 * sin(_t * 6.0)))
			draw_rect(r, MARK, false, 3.0)
			draw_rect(r.grow(2.0), Color(0, 0, 0, 0.7), false, 1.5)


## Bottom of the card in the grid's own coordinates (the builder draws its
## hover line below it).
func card_bottom() -> float:
	if not active() or _in_side():
		return 0.0
	return _card.position.y + _card.size.y - b._ed.global_position.y


## Called by the builder at the end of its grid drawing: the cells to click.
func draw_grid(ed: Control) -> void:
	if not active() or _flash > 0.0:
		return
	var st: Dictionary = steps[index]
	var at_door = one_door()
	if not st.has("cells") and at_door == null:
		return
	var font := ThemeDB.fallback_font
	var pulse := 0.5 + 0.5 * sin(_t * 6.0)
	var box := Rect2()
	if at_door != null:
		box = b._door_lit_rect(at_door).grow(b._ed_cs * 0.18)
	for q: Vector3i in (st.cells.call() if st.has("cells") else []):
		if q.y != b.layer:
			continue
		var r: Rect2 = b._cell_rect(q)
		box = r if box.size == Vector2.ZERO else box.merge(r)
	if box.size == Vector2.ZERO:
		return
	ed.draw_rect(box, Color(MARK, 0.12 + 0.12 * pulse))
	ed.draw_rect(box.grow(2.0 + 3.0 * pulse), MARK, false, 3.0)
	var label := str(st.get("here", "HERE"))
	# Left of the spot, where the builder's own tags (right of their
	# badges) never are; above it when there is no room.
	var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	# Left of the ship (this deck and the hull shown under it), with a
	# leader to the spot, so the label never sits on hull lines or tags.
	var ship := box
	for q: Vector3i in b._owner:
		if q.y == b.layer or q.y == b._base_deck():
			ship = ship.merge(b._cell_rect(Vector3i(q.x, b.layer, q.z)))
	var p := Vector2(ship.position.x - 12.0 - lw, box.get_center().y + 5.0)
	if p.x >= 4.0:
		ed.draw_dashed_line(Vector2(p.x + lw + 4.0, box.get_center().y), Vector2(box.position.x - 3.0, box.get_center().y), MARK, 1.5, 4.0)
	else:
		p = Vector2(box.position.x - 10.0 - lw, box.get_center().y + 5.0)
		if p.x < 4.0:
			p = box.position + Vector2(0, -8)
	ed.draw_string_outline(font, p, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.95))
	ed.draw_string(font, p, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, MARK)


# --- The steps ---------------------------------------------------------------------------

func _has(t: String, where := Callable()) -> bool:
	for p in b.cells:
		var e: Array = b.cells[p]
		if (e[0] == t or Defs.family(e[0]) == t) and not b._auto.has(p) and (not where.is_valid() or where.call(p, e)):
			return true
	return false


func _count(t: String) -> int:
	var n := 0
	for p in b.cells:
		if Defs.family(b.cells[p][0]) == t and not b._auto.has(p):
			n += 1
	return n


func _issue(kind: String) -> int:
	for i in b._issues.size():
		if b._issues[i].kind == kind:
			return i
	return -1


func _part_button(t: String) -> Control:
	return b._part_buttons.get(t) if b._part_buttons.has(t) and b._part_buttons[t].is_visible_in_tree() else _cat_button(t)


## The category tab that holds a part (when its button is not on screen).
func _cat_button(t: String) -> Control:
	var cats: Array = b._categories()
	for i in cats.size():
		if t in cats[i][1]:
			return b._cat_tabs.get_meta("b%d" % i)
	return null


func _cells(a: Vector3i, sz: Vector3i) -> Array:
	var out := []
	for dx in sz.x:
		for dz in sz.z:
			out.append(a + Vector3i(dx, 0, dz))
	return out


func _steps() -> Array:
	return [
		{"does": "reactor", "text": "This is a [b]cockpit[/b] on a corridor. It needs power: pick the [b]Reactor[/b] and click the yellow spot. Mirror builds the other side too.",
			"ui": func(): return _part_button("reactor"),
			"cells": func(): return _cells(Vector3i(-2, 0, -1), Vector3i(2, 1, 2)), "here": "REACTOR HERE",
			"check": func(): return _has("reactor")},
		{"does": "thruster", "text": "Now it needs to move: pick a [b]Thruster[/b] and click the yellow spot. Its arrow shows which way it pushes.",
			"ui": func(): return _part_button("thruster"),
			"cells": func(): return _cells(Vector3i(-2, 0, 2), Vector3i(1, 1, 2)), "here": "THRUSTER HERE",
			"check": func(): return _count("thruster") >= 2},
		{"does": "hatch", "text": "Marks on the ship and the list on the right say what is missing: [b]NO HATCH[/b], nobody can get on or off. Click [b]Fix[/b] in the list.",
			"ui": func(): return b._checks,
			"check": func(): return _has("hatch")},
		{"does": "gun", "text": "Add a gun: pick the [b]Cheap laser[/b] (Weapons).",
			"next": func(): return "Its card, lower left, says what it costs and needs; [b]P[/b] means the pilot fires it, straight ahead. Now click the marked spot." if b.tool == "laser_lite" and not b._hand_empty else "",
			"ui": func(): return _part_button("laser_lite"),
			"enter": func():
				b._set_seat("helm", false)
				b._empty_hand(),   # else a click on the yellow spot lays the gun you happened to hold
			"cells": func(): return [Vector3i(-1, 0, -2)], "here": "GUN HERE",
			"check": func(): return _has("laser", func(_p, e): return e[1] == "helm")},
		{"does": "fly", "text": "It flies and it shoots. Press [b]TEST FLIGHT[/b]: a target that holds still waits for you.",
			"ui": func(): return b._test_btn,
			"enter": func(): b._mode_pick.select(1),
			"check": func(): return false},
	]


func _more_steps() -> Array:
	return [
		{"does": "doors", "walk": true, "text": "The blue lines are where your crew walk; the orange gaps are [b]doors[/b], added by themselves. Press [b]Doors (D)[/b] and [b]right-click[/b] the orange door of the left thruster.",
			"ui": func(): return b._door_box if not b.door_mode else null,
			"door": func(): return DOOR, "here": "RIGHT-CLICK",
			"check": func(): return _issue("no_door") >= 0},
		{"does": "mend", "text": "Now part of the ship is [b]crossed out[/b]: crew can't walk there. Marks tell you what is missing and where. Click [b]Fix[/b] on it (or left-click the wall), then [b]D[/b] again.",
			"ui": func(): return b._checks if _issue("no_door") >= 0 else b._door_box,
			"check": func(): return _issue("no_door") < 0 and not b.door_mode},
		{"does": "deck", "text": "Ships grow up too. Press [b]Deck up (E)[/b]: the CREW DECK shows through, shaded, so you can build on top of it.",
			"ui": func(): return b._deck_up_btn,
			"check": func(): return b.layer == 1},
		{"does": "turret", "text": "Pick the [b]Laser S[/b], click [b]1[/b] beside WHO FIRES IT (a gunner aims it freely), and place it on the marked spot. A ladder hatch is added by itself.",
			"ui": func(): return _part_button("laser") if b.tool != "laser" else (b._seat_buttons.get("gun1") if b.seat != "gun1" else null),
			"enter": func(): b._empty_hand(),
			"cells": func(): return _cells(Vector3i(0, 1, 0), Vector3i(1, 1, 2)), "here": "TURRET HERE",
			"next": func(): return "This gun is still the pilot's ([b]P[/b]): click [b]1[/b], then click the gun again." if _has("laser", func(p, e): return p.y >= 1 and e[1] == "helm") else "",
			"check": func(): return _has("laser", func(p, e): return p.y >= 1 and e[1] == "gun1")},
		{"does": "tips", "text": "An [b]outlined triangle[/b] is advice: the ship works, but could be better. Click the [b]tips[/b] in the list to open them, then point at one: the ship shows the place it means. Tips never stop you.",
			"ui": func(): return b._checks,
			"enter": func(): b._set_layer(0),
			"check": func(): return _hovered_advice()},
		{"does": "fly2", "text": "Your first real ship. Give it a name (top right) and press [b]TEST FLIGHT[/b].",
			"ui": func(): return b._test_btn,
			"enter": func(): b._mode_pick.select(1),
			"check": func(): return false},
	]


func _hovered_advice() -> bool:
	var i := -1
	if b._hover_ok:
		i = b._issue_at(b._hover)
	if b._focus_t > 0.0 and b._focus_issue >= 0:
		i = b._focus_issue
	if b._tip_hover >= 0:
		i = b._tip_hover
	if i >= 0 and b._issues[i].sev == DesignLib.ADVICE:
		_hover_held += get_process_delta_time()
	return _hover_held > 0.6


# --- Autoplay (tests): every step done through the builder's own handlers ----------------

func run_autoplay() -> void:
	autoplay = true
	var fails := []
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--builder-guide-shots="):
			shots = a.trim_prefix("--builder-guide-shots=")
			DirAccess.make_dir_recursive_absolute(shots)
	while not b._icons_done:
		await get_tree().process_frame   # part thumbnails ready before step 1
	if lesson == "school":   # the second half right after, as if back from the flight
		fails.append_array(await _play_all(shots, ""))
		b._save()
		lesson = "offer"
		begin()
		if shots != "":
			await _shot(shots + "/guide_offer.png")
		var printed: Dictionary = load("res://scripts/match/match_rules.gd").with_jump_drive(b._design())
		if not "adds a jump drive" in _text.text or printed.cells.size() != b._design().cells.size() + 1 or printed.cells[-1][0] != "jump" or printed.cells.size() > int(Defs.MODULES.jump.jump):
			fails.append("the offer says '%s', the yard prints %d parts for %d" % [_plain(_text.text), printed.cells.size(), b._design().cells.size()])
		_on_btn.pressed.emit()
		if lesson != "more" or not active() or not _school_ship():
			fails.append("Go on does not go on with the school's ship")
		fails.append_array(await _play_all(shots, "more_"))
		_frame()   # and from Learn, over any other ship
		await _begin_more()
		if not _school_ship() or b._issues.any(func(x): return x.sev == DesignLib.STOP):
			fails.append("the second half from Learn has no sound ship to start with")
	else:
		fails.append_array(await _play_all(shots, ""))
	print("%s %s %s" % ["FIX LESSON" if lesson == "fix" else "BUILD GUIDE", "PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])
	get_tree().quit(0 if fails.is_empty() else 1)


func _shot(path: String) -> void:
	for f in 4:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)


func _play_all(shots: String, tag: String) -> Array:
	var fails := []
	for i in steps.size():
		if shots != "":
			await _shot("%s/guide_%s%02d.png" % [shots, tag, i + 1])
		if i == steps.size() - 1:
			break
		if lesson == "fix" and steps[i].has("cells"):
			var deck: int = _other_deck()
			if deck != b.layer:
				fails.append("step %d: its spot is on deck %d, the view on deck %d" % [i + 1, deck, b.layer])
			b._set_layer(b.layer + 1)
			if not steps[i].cells.call().is_empty() and not "Deck down" in _next_click(steps[i]):
				fails.append("step %d: on the wrong deck it says '%s'" % [i + 1, _next_click(steps[i])])
			b._set_layer(deck)
		if lesson != "fix":
			fails.append_array(await _still(i))
		var t0 := Time.get_ticks_msec()
		while index == i and Time.get_ticks_msec() - t0 < 6000:
			await _solve(i)
			if steps[i].get("here", "") == "TURRET HERE":   # done as asked it says nothing more
				var said := _next_click(steps[i])
				if said.contains("pilot"):
					fails.append("step %d: the gunner's gun is called the pilot's" % (i + 1))
			if lesson != "fix" and steps[i].has("cells"):
				var spots: Array = steps[i].cells.call()
				if not spots.all(func(q): return snap(q, i) == spots[0]):
					fails.append("step %d: a click on its spot lands at %s" % [i + 1, spots.map(func(q): return snap(q, i))])
			# Give the step time to see it (and its 0.7 s "done" flash).
			var t1 := Time.get_ticks_msec()
			while index == i and Time.get_ticks_msec() - t1 < 2000:
				await get_tree().process_frame
		if index == i:
			fails.append("step %d stuck: %s" % [i + 1, _plain(steps[i].text)])
			break
	return fails


## Picking a part never moves the drawing: the spot one looks at is the spot one
## clicks, in the very next frame and once every card has its size.
func _still(i: int) -> Array:
	var out := []
	var at := func() -> Vector2: return b._ed.global_position + b._ed_screen(Vector3i.ZERO)
	var was: Vector2 = at.call()
	var tool_was: String = b.tool
	var empty: bool = b._hand_empty
	for t in ["laser_lite", "thruster", "laser", "reactor"]:
		b._set_tool(t)
		for f in 6:
			if at.call().distance_to(was) > 0.5:
				out.append("step %d: picking %s moves the drawing by %s" % [i + 1, t, at.call() - was])
				break
			await get_tree().process_frame
	if index == i:
		if empty:
			b._empty_hand()
		else:
			b._set_tool(tool_was)
		await get_tree().process_frame
	return out


func _click_cell(p: Vector3i, button: MouseButton) -> void:
	b._click(b._ed_screen(p), button)
	await get_tree().process_frame
	b._hover_ok = false   # stills: no cursor ghost left where the robot clicked
	b._ed.queue_redraw()


func _solve(i: int) -> void:
	if lesson == "fix":
		await _solve_fix(i)
		return
	await _solve_part(steps[i].does)


func _solve_part(what: String) -> void:
	match what:
		"reactor":
			b._set_tool("reactor")
			await _click_cell(Vector3i(-2, 0, -1), MOUSE_BUTTON_LEFT)
		"thruster":
			b._set_tool("thruster")
			await _click_cell(Vector3i(-2, 0, 2), MOUSE_BUTTON_LEFT)
		"hatch":
			var k := _issue("no_hatch")
			if k >= 0:
				b._on_check_meta("fix:%d" % k)
		"doors":
			if not b.door_mode:
				b._door_box.button_pressed = true
			b._hover_door = DOOR
			b._toggle_door(false)
		"mend":
			var k := _issue("no_door")
			if k >= 0:
				b._on_check_meta("fix:%d" % k)
			b._door_box.button_pressed = false
		"gun":
			b._set_tool("laser_lite")
			b._set_seat("helm")
			await _click_cell(Vector3i(-1, 0, -2), MOUSE_BUTTON_LEFT)
		"deck":
			b._deck_up_btn.pressed.emit()
		"turret":
			b._set_tool("laser")
			b._set_seat("gun1")
			await _click_cell(Vector3i(0, 1, 0), MOUSE_BUTTON_LEFT)
		"tips":
			for j in b._issues.size():
				if b._issues[j].sev == DesignLib.ADVICE:
					b._on_check_meta("go:%d" % j)
					break


# --- Fix this ship: a Ranger back from a fight, five problems ----------------------------
# Vision 2026-12-18: teach the checks list by using it. Every problem is
# solved with what the builder already shows: the list, Fix, right-click,
# the facing row. Ends in a test flight.

## The design-cell form (type, x, y, z, seat, facing, rot, ghost) of a part.
func _dc(p: Vector3i) -> Array:
	var e: Array = b.cells[p]
	return [e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]]


func _begin_fix() -> void:
	steps = _fix_steps()
	b._load("Ranger")
	# 1 no hatch, 2 no reverse thrust: shot off.
	_rev_spots.clear()
	for p in b.cells.keys():
		var e: Array = b.cells[p]
		if e[0] == "hatch":
			b.cells.erase(p)
		elif Defs.family(e[0]) == "thruster" and DesignLib.thruster_push(_dc(p)) == Vector3i(0, 0, 1):
			if p.x < 0:
				_rev_spots = DesignLib.covered(_dc(p))
			b.cells.erase(p)
	b._rebuild_owner()
	# 3 a block behind the back thrusters, 4 armour in front of the pilot lasers.
	_ex_blocks.clear()
	_line_blocks.clear()
	for p in b.cells.keys():
		var e: Array = b.cells[p]
		if Defs.family(e[0]) == "thruster" and DesignLib.thruster_push(_dc(p)) == Vector3i(0, 0, -1):
			for q: Vector3i in DesignLib.exhaust_cells(_dc(p)):
				if not b._owner.has(q):
					_ex_blocks.append(q)
					break
		elif DesignLib.is_weapon(e[0]) and e[1] == "helm" and not b._owner.has(p + Vector3i(0, 0, -1)):
			_line_blocks.append(p + Vector3i(0, 0, -1))
	for q in _ex_blocks + _line_blocks:
		b.cells[q] = ["armor", "", "", 0, false]
	# 5 the doors were blown out and nobody turned auto doors back on.
	b.auto_doors = false
	b._auto_door_box.set_pressed_no_signal(false)
	b.doors.clear()
	b._door_off.clear()
	b.design_name = "Broken Ranger"
	if b._name_edit:
		b._name_edit.text = b.design_name
	b._unsaved_pick()
	b.mirror = true
	b._mirror_box.set_pressed_no_signal(true)
	b.door_mode = false
	b._door_box.set_pressed_no_signal(false)
	if b.view_axis != 0:
		b._set_view(0)
	if b.build3d:
		b._b3_box.button_pressed = false
	b._rebuild_owner()
	b._reskin()
	b._set_layer(0)
	b._fitted = false
	b._rebuild()
	b._refresh_info_now()
	visible = true
	b._say("Fix this ship: a Ranger back from a fight. The checks list on the right names everything that is wrong.")
	_go(0)
	_pan_later(b.cells.keys())


## Centre the grid on these cells (the lesson's marks must be on screen).
func _pan_to(spots: Array) -> void:
	if spots.is_empty():
		return
	var mid := Vector2.ZERO
	for q in spots:
		mid += b._view_xy(q)
	mid /= spots.size()
	# Centre them in the part of the grid the card leaves free.
	b._ed_pan = -mid * b._ed_cs + Vector2(0, (card_bottom() - 66.0) * 0.5)   # 66: legend foot, as _ed_fit
	b._ed.queue_redraw()


func _pan_later(spots: Array) -> void:
	for f in 2:
		await get_tree().process_frame   # the card has its size now
	_pan_to(spots)


func _left(a: Array) -> Array:
	return a.filter(func(q): return q.x < 0)


func _fix_steps() -> Array:
	return [
		{"text": "This Ranger came back from a fight. The [b]CHECKS[/b] list on the right names what is wrong: a [b]filled triangle[/b] means it won't work well, an [b]outlined one[/b] is advice. Click [b]NO HATCH[/b] in the list to see where.",
			"ui": func(): return b._checks,
			"check": func(): return _has("hatch") or (b._focus_t > 0.0 and b._focus_issue >= 0 and b._focus_issue == _issue("no_hatch"))},
		{"text": "Crew can't get on or off. Click [b]Fix[/b] next to NO HATCH: the first hatch is free. Fix puts it on the roof, one deck up, where crew can reach it.",
			"ui": func(): return b._checks,
			"check": func(): return _has("hatch")},
		{"text": "[b]NO DOOR[/b]: the doors were blown out, so crew can't walk to the crossed-out rooms. Click [b]Fix[/b]: it adds the doors of the shortest walk.",
			"enter": func(): _pan_later(b.cells.keys()),
			"ui": func(): return b._checks,
			"check": func(): return _issue("no_door") < 0 and _issue("sealed") < 0},
		{"text": "[b]EXHAUST BLOCKED[/b]: a block sits behind the back thrusters, so they push into it. [b]Right-click[/b] the marked block to take it off. Mirror is on: its twin goes too.",
			"enter": func():
				# Doors are back: from here on new rooms get theirs by themselves.
				b._auto_door_box.button_pressed = true
				_pan_later(b.cells.keys()),
			"cells": func(): return _left(_ex_blocks), "here": "RIGHT-CLICK",
			"check": func(): return _issue("exhaust") < 0},
		{"text": "Outlined triangles next: the ship works, but could be better. [b]LINE BLOCKED[/b] and [b]GUN BLOCKED[/b]: the pilot's lasers fire straight ahead, into armour. Right-click the marked block.",
			"enter": func(): _pan_later(b.cells.keys()),
			"cells": func(): return _left(_line_blocks), "here": "RIGHT-CLICK",
			"check": func(): return _issue("pilot_gun_blocked") < 0 and _issue("gun_into_hull") < 0},
		{"text": "[b]NO REVERSE[/b]: the thrusters that pushed backwards were shot off, so it brakes slowly. Put a new one where they were, pushing back.",
			"next": func(): return _rev_next(),
			"ui": func(): return _part_button("thruster") if b.tool != "thruster" else (b._facing_buttons.get("back") if b.facing != "back" else null),
			"enter": func(): _pan_later(b.cells.keys()),
			"cells": func(): return _rev_spots if b.tool == "thruster" and b.facing == "back" else [], "here": "THRUSTER HERE",
			"check": func(): return _issue("thrust_back") < 0 and not b._issues.any(func(it): return it.sev == DesignLib.STOP)},
		{"text": "No filled triangles left: the ship works again. Press [b]TEST FLIGHT[/b] to fly it against a target that holds still.",
			"ui": func(): return b._test_btn,
			"enter": func(): b._mode_pick.select(1),
			"check": func(): return false},
	]


func _rev_next() -> String:
	if b.tool != "thruster":
		var pb: Control = b._part_buttons.get("thruster")
		if pb == null or not pb.is_visible_in_tree():
			return "Open the [b]Power & drive[/b] tab (outlined)."
		return "Pick [b]Thruster[/b] (outlined)."
	if b.facing != "back":
		return "Click [b]v[/b] (back) beside %s (outlined)." % str(b._facing_title.text).replace("\n", " ").get_slice(" (", 0)   # its heading, whatever it says
	return "Click the marked spot."


func _solve_fix(i: int) -> void:
	match i:
		0:
			var k := _issue("no_hatch")
			if k >= 0:
				b._on_check_meta("go:%d" % k)
		1:
			var k := _issue("no_hatch")
			if k >= 0:
				b._on_check_meta("fix:%d" % k)
		2:
			var k := _issue("no_door")
			if k >= 0:
				b._on_check_meta("fix:%d" % k)
		3:
			for q in _left(_ex_blocks):
				await _click_cell(q, MOUSE_BUTTON_RIGHT)
		4:
			for q in _left(_line_blocks):
				await _click_cell(q, MOUSE_BUTTON_RIGHT)
		5:
			b._set_tool("thruster")
			b._set_facing("back")
			await _click_cell(_rev_spots[0], MOUSE_BUTTON_LEFT)

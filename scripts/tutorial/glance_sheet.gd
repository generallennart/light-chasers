class_name GlanceSheet
extends Control
## AT A GLANCE sheets (G 2026-12-18: "for each aspect also one visual only
## tutorial that is images and texts on one single screen that explains
## all"). One screen per TRAINING course, no scrolling, readable at
## 1280 x 720: up to six real game pictures with one short caption each.
## Same look as the builder's BuildGlance (scripts/builder/build_glance.gd).
##
## The data lives in the course (tutorial.gd COURSES, key "sheet"):
##   {"sub": "...", "cards": [[TITLE, TEXT, PIC], ...]}
## DISRUPT's cards have a fourth word, what stops it, and show the part's tile
## (the course's "needs", in the order of the cards).
## "whole": true = the needed parts make one thing (the beam array), so its
## cards are not one per part. "foot" in the sheet: one line beside Back.
## PIC is a file name in res://assets/guides/<course id>/, shot by the drill
## itself: tools/guides/sheet_shots.sh <course id> (the drill's autoplay with
## --sheet-shots, so the pictures never show an old screen).
## Keys in TEXT are written {W} {RIGHT CLICK} {cruise} ...: bound actions go through
## Keybinds.fmt, the rest show as written, all as key caps.

signal closed
signal play_drill

const HUE := Color("8ccbff")
const CAP := "[bgcolor=#e8eef8][color=#0b0f17][b]%s[/b][/color][/bgcolor]"   # a key, as on the lesson cards

var course: Dictionary = {}
var _with_play := true
var _rows := false                   # few cards: one under the other, words beside the picture
var _parts: Array = []               # the part of each card, on a sheet about parts
static var only_parts: Array = []    # dev: --glance-parts=ion,emp as if only these could be built


static func open(parent: Node, c: Dictionary, with_play := true) -> GlanceSheet:
	var g := GlanceSheet.new()
	g.course = c
	g._with_play = with_play
	var cl := CanvasLayer.new()
	cl.layer = 90
	parent.add_child(cl)
	cl.add_child(g)
	return g


## In a match (vision 19 Dec): the sheets open from the Esc menu and from
## F1 help, on the sheet for what you are doing. No Play button there.
const ROLE_SHEET := {"pilot": "flying", "pilot_lock": "flying", "gunner": "gunnery",
	"window": "gunnery", "control": "crew", "walk": "crew", "board": "take", "eva": "eva", "pod": "eva",
	"dead": "match", "watch": "match", "none": "match"}


static func courses() -> Array:
	return load("res://scripts/tutorial/tutorial.gd").COURSES


static func buildable(part: String) -> bool:
	if part == "field_post":   # no part: a kit from the yard
		return FieldPost.switched_on()
	if part == Fabricator.PART and not Fabricator.on():
		return false
	if part == "lookout":   # hidden from the builder: the Outpost's yard sells it
		return Roof.switched_on()
	if part == "passive_money":   # a match setting
		return HomeMarket.switched_on()
	return not Defs.MODULES[part].get("hidden", false)


## A sheet's cards; one that ends in {"needs": x} waits for x.
static func cards_of(sheet: Dictionary) -> Array:
	return sheet.get("cards", []).filter(func(k): return not k[-1] is Dictionary or buildable(k[-1].needs))


## A course about parts nobody can build yet stays off the lists.
static func listed(c: Dictionary) -> bool:
	if c.get("whole", false):   # its parts are one gun: useless until all of them can be built
		return c.get("needs", []).all(buildable)
	return not c.has("needs") or c.needs.any(buildable)


## The parts whose cards are shown: those that can be built. Opened for a
## still while none can: all of them.
static func shown_parts(c: Dictionary, can := buildable) -> Array:
	var on: Array = c.get("needs", []).filter(can)
	return on if not on.is_empty() else c.get("needs", [])


## A course's closing words. The next drill stands on its own button (next_of).
static func done_words(c: Dictionary) -> String:
	return str(c.get("done", "Well flown. Play it again any time from TRAINING in the menu."))


## The drill after `c` in the TRAINING list, {} after the last: one that can be
## played and whose parts can be built.
static func next_of(c: Dictionary) -> Dictionary:
	var all := courses()
	var at := all.find_custom(func(o): return o.get("id", "") == c.get("id", "-"))
	if at < 0:
		return {}
	for o in all.slice(at + 1):
		if listed(o) and (o.has("acts") or o.has("builder")):
			return o
	return {}


## "mining:stop,laser" = only those cards of that sheet, by their picture (a
## goal of FIRST MATCH shows no more than it needs, QA 29 Dec).
static func course_by_id(id: String) -> Dictionary:
	var want := id.get_slice(":", 1).split(",") if ":" in id else PackedStringArray()
	for c in courses():
		if str(c.get("id", "")) == id.get_slice(":", 0):
			if want.is_empty():
				return c
			var part: Dictionary = c.duplicate()
			part.sheet = c.sheet.duplicate()
			part.sheet.cards = c.sheet.cards.filter(func(k): return str(k[2]) in want)
			return part
	return {}


## The sheet for your job right now (the F1 help's own job reading).
static func id_for(controller: Node) -> String:
	# FIRST MATCH: the sheet that shows how to do the goal you are at.
	var tut = controller.arena.tutorial if controller else null
	if tut != null and not tut.free_play and tut.step().has("glance"):
		return str(tut.step().glance)
	var role: String = KeyWords.role(controller) if controller else "none"
	if role == "walk" and at_machine(controller, Fabricator.PART):
		return "fabricator"
	return str(ROLE_SHEET.get(role, "match"))


## On foot at a machine of this kind.
static func at_machine(controller: Node, part: String) -> bool:
	var ship: Node = controller.arena.ships.get(controller.my().get("walk", 0))
	return ship != null and range(ship.types.size()).any(func(i): return ship.types[i] == part and ship.hp[i] > 0.0 and preload("res://scripts/interior/interior.gd").in_reach(ship, controller._walk_pos, i))


static func any_open(tree: SceneTree) -> bool:
	return not tree.get_nodes_in_group("glance_sheet").is_empty()


## Opens one sheet over a running match; `closed` fires when it goes.
## The builder rows open the builder's own sheet (BuildGlance).
static func open_in_match(parent: Node, id: String) -> Node:
	var c := course_by_id(id)
	var g: Node = null
	if c.has("builder"):
		var path := "res://scripts/builder/build_glance.gd"
		if ResourceLoader.exists(path):
			g = load(path).open(parent, false)
	elif not c.is_empty():
		g = open(parent, c, false)
	if g == null:
		return null
	g.add_to_group("glance_sheet")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return g


## "[?spikes Some words.]" stands only once that part can be built.
static func when_built(t: String) -> String:
	var re := RegEx.create_from_string("\\[\\?(\\w+)( [^\\]]*)\\]")
	for m in re.search_all(t):
		t = t.replace(m.get_string(), m.get_string(2) if buildable(m.get_string(1)) else "")
	return t


## A key is drawn in its own box: round brackets about it only tear the line
## ("( RIGHT CLICK )", the first of them left alone at a line's end).
static func bare_keys(t: String) -> String:
	return RegEx.create_from_string("\\((\\{[^}]+\\}(?:[, ]*\\{[^}]+\\})*)\\)").sub(t, "$1", true)


static var _units: RegEx

## A number and its unit never part at a line's end (vision, 29 Dec: "300 / m").
static func keep_units(t: String) -> String:
	if _units == null:
		_units = RegEx.create_from_string("(\\d) (m/s|km|ly|min|minutes?|seconds?|degrees|m|s|h|%)(?![A-Za-z0-9])")
	return _units.sub(t, "$1\u00a0$2", true)


## {cruise} -> SHIFT, {W} -> W, both as caps ("HOLD" stays a word).
static func caps(t: String) -> String:
	t = bare_keys(keep_units(when_built(t))).replace("{SLIDE}", "{%s}" % preload("res://scripts/tutorial/tutor_hud.gd").cap_text("SLIDE"))
	for a in Keybinds.ACTIONS:
		t = t.replace("{%s}" % a[0], "{%s}" % Keybinds.label(a[0]))
	var re := RegEx.new()
	re.compile("\\{([^}]+)\\}")
	var out := ""
	var at := 0
	for m in re.search_all(t):
		out += t.substr(at, m.get_start() - at)
		out += "\u2009" + CAP % m.get_string(1).to_upper().replace(" ", "\u00a0") + "\u2009"
		at = m.get_end()
	return out + t.substr(at)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.05, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 18)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := Label.new()
	t.text = "%s AT A GLANCE" % str(course.get("title", ""))
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", HUE)
	head.add_child(t)
	var sh: Dictionary = course.get("sheet", {})
	var sub := Label.new()
	sub.text = "   " + str(sh.get("sub", ""))
	sub.add_theme_font_size_override("font_size", 14)
	sub.modulate = Color(1, 1, 1, 0.6)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sub)
	_sub = sub
	var cards := cards_of(sh)
	if course.has("needs") and not course.get("whole", false):
		_parts = shown_parts(course, func(t): return t in only_parts) if only_parts else shown_parts(course)
		cards = _parts.map(func(t): return sh.cards[course.needs.find(t)])
	var grid := GridContainer.new()
	_rows = cards.size() <= 3
	grid.columns = 1 if _rows else (3 if cards.size() > 4 else 2)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	for i in cards.size():
		grid.add_child(_card(i, cards[i]))
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 10)
	v.add_child(foot)
	if sh.has("foot"):
		var fl := RichTextLabel.new()
		fl.bbcode_enabled = true
		fl.fit_content = true
		fl.scroll_active = false
		fl.text = caps(str(sh.foot))
		for size_of in ["normal_font_size", "bold_font_size"]:
			fl.add_theme_font_size_override(size_of, 14)
		fl.modulate = Color(1, 1, 1, 0.75)
		fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot.add_child(fl)
	if _with_play and course.has("acts"):
		var play := Button.new()
		play.name = "PlayDrill"
		play.text = "Play the drill  (%s)" % str(course.get("length", "3 min"))
		play.add_theme_font_size_override("font_size", 15)
		play.pressed.connect(func(): play_drill.emit(); _close())
		foot.add_child(play)
	var back := Button.new()
	back.name = "Back"
	back.text = "Back  (Esc)"
	back.add_theme_font_size_override("font_size", 15)
	back.pressed.connect(_close)
	foot.add_child(back)
	back.grab_focus.call_deferred()


var _sub: Label   # what stands beside the title gives way to what is about to hurt you

func _process(_delta: float) -> void:
	if _sub == null:
		return
	PageWarn.page(get_global_rect(), Rect2(_sub.global_position + Vector2(12.0, 2.0), Vector2(_sub.size.x - 12.0, 28.0)))
	_sub.self_modulate.a = 0.0 if PageWarn.on() else 1.0


func _card(i: int, c: Array) -> Control:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.12)
	sb.border_color = Color(HUE, 0.35)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	p.add_child(v)
	var img := Pic.new()
	var path := "res://assets/guides/%s/%s.png" % [course.get("id", ""), c[2] if c.size() > 2 else str(i + 1)]
	if ResourceLoader.exists(path):
		img.tex = load(path)
	elif FileAccess.file_exists(path):
		img.tex = ImageTexture.create_from_image(Image.load_from_file(path))
	if c.size() > 3 and c[3] is Array and (c[3] as Array).size() == 4:
		img.crop = Rect2(c[3][0], c[3][1], c[3][2], c[3][3])
	if c.size() > 4:
		img.marks = c[4]
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	img.custom_minimum_size = Vector2(0, 150)
	var text_only := img.tex == null
	if text_only:
		# vision: a text-only card never shows an empty picture box; its
		# words sit in the middle, a size up.
		img.free()
		v.alignment = BoxContainer.ALIGNMENT_CENTER
	elif _rows:
		var side := HBoxContainer.new()
		side.add_theme_constant_override("separation", 20)
		p.remove_child(v)
		p.add_child(side)
		img.custom_minimum_size.x = 400
		side.add_child(img)
		side.add_child(v)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.alignment = BoxContainer.ALIGNMENT_CENTER
	else:
		v.add_child(img)
	var h := Label.new()
	h.text = "%d  %s" % [i + 1, c[0]]
	h.add_theme_font_size_override("font_size", 18 if _rows else 15)
	h.add_theme_color_override("font_color", HUE)
	var stops: String = c[3] if c.size() > 3 and c[3] is String else ""
	if stops == "":
		v.add_child(h)
	else:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		v.add_child(row)
		var tile := TextureRect.new()   # the part's own tile, as in the builder
		tile.texture = load("res://assets/guides/%s/tile_%s.png" % [course.id, _parts[i]])
		tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tile.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tile.custom_minimum_size = Vector2(44, 30)
		row.add_child(tile)
		row.add_child(h)
	var tx := RichTextLabel.new()
	tx.bbcode_enabled = true
	tx.fit_content = true
	tx.scroll_active = false
	tx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var fs := 16 if text_only or _rows else 13
	tx.add_theme_font_size_override("normal_font_size", fs)
	tx.add_theme_font_size_override("bold_font_size", fs)
	tx.add_theme_constant_override("text_highlight_h_padding", 2)
	tx.custom_minimum_size = Vector2(200, 0)
	tx.text = caps(str(c[1]))
	v.add_child(tx)
	if stops != "":
		var st := Label.new()
		st.text = stops
		st.add_theme_font_size_override("font_size", 16 if _rows else 14)
		st.add_theme_color_override("font_color", Color("8fe0b0"))
		st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		st.custom_minimum_size = Vector2(200, 0)
		v.add_child(st)
	return p


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_F1]:
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	closed.emit()
	var cl := get_parent()
	if cl is CanvasLayer:
		cl.queue_free()
	else:
		queue_free()


## One card picture: a crop of the still (fractions of the full frame,
## keeps 16:9 when given so), centred, with pale callout rings on what the
## card talks about. marks: [[x, y, r], ...] in fractions of the full frame
## (r of the frame height).
class Pic extends Control:
	var tex: Texture2D
	var crop := Rect2(0, 0, 1, 1)
	var marks: Array = []

	func _draw() -> void:
		if tex == null:
			return
		var ts := tex.get_size()
		var src := Rect2(crop.position * ts, crop.size * ts)
		var k := minf(size.x / src.size.x, size.y / src.size.y)
		var dst := Rect2((size - src.size * k) * 0.5, src.size * k)
		draw_texture_rect_region(tex, dst, src)
		draw_rect(dst, Color(1, 1, 1, 0.12), false, 1.0)
		for m in marks:
			var p := Vector2(float(m[0]), float(m[1])) * ts
			var c := dst.position + (p - src.position) * k
			var r := float(m[2]) * ts.y * k
			if not dst.grow(r).has_point(c):
				continue
			draw_arc(c, r + 2.0, 0.0, TAU, 40, Color(0, 0, 0, 0.8), 5.0)
			draw_arc(c, r, 0.0, TAU, 40, Clarity.ACT, 2.5)

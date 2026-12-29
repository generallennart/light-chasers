class_name MenuLook
## One look for everything outside a match: the start page, its pages, Settings, the
## loading screen (vision, 29 Dec). A display face for titles and buttons; running text
## keeps the text face every plate of a match was measured in.
## Rules: a frame means it can be pressed. What is chosen, dim or dangerous shows by
## shape and brightness, never by colour alone (G is colour-blind).

const FACE_PATH := "res://assets/fonts/Exo2.ttf"   # Exo 2, SIL OFL 1.1 (Exo2-OFL.txt)

const GROUND := Color("05060a")
const PLATE := Color(0.055, 0.07, 0.11, 0.94)       # a page
const KEY := Color(0.09, 0.115, 0.17, 0.92)         # a button at rest
const KEY_OVER := Color(0.16, 0.21, 0.31, 0.98)
const EDGE := Color(0.42, 0.5, 0.63)
const LIT := Color("f3efdc")                        # the one to press: a full pale plate, dark words
const INK := Color("0b0f17")
const WORD := Color("eef4ff")
const SOFT := Color("aab6c9")
const SKY := Color("8ccbff")

static var _faces := {}
static var _theme: Theme = null


## The display face in a weight (400 to 800).
static func face(weight := 600, spread := 0) -> Font:
	var k := Vector2i(weight, spread)
	if not _faces.has(k):
		var f := FontVariation.new()
		f.base_font = load(FACE_PATH)
		# The axis is named by its number: as the word "wght" it is silently left out.
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		f.spacing_glyph = spread
		_faces[k] = f
	return _faces[k]


## Bold words inside running text. The engine makes its own bold by fattening an already half bold
## face until the letters run into each other ("Fix" read as "Flx"): less fat, no joined letters.
static func mend_bold() -> void:
	var t := ThemeDB.get_default_theme()
	for n in ["bold_font", "bold_italics_font"]:
		var v := t.get_font(n, "RichTextLabel") as FontVariation
		if v:
			v = v.duplicate()
			v.variation_embolden = 0.55
			v.opentype_features = {"liga": 0}
			t.set_font(n, "RichTextLabel", v)


## An empty tick box: the engine's own is dark on dark and reads as a hole in the row of buttons.
static func mend_tick_box() -> void:
	var box := DPITexture.create_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect x="1.75" y="1.75" width="12.5" height="12.5" rx="2.5" fill="#0b0f17" stroke="#aab6c9" stroke-width="1.5"/></svg>')
	for k in ["CheckBox", "PopupMenu"]:
		ThemeDB.get_default_theme().set_icon("unchecked", k, box)


static func box(fill: Color, edge := Color.TRANSPARENT, wide := 0, pad := Vector2(14, 8), round := 4) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.set_border_width_all(wide)
	s.set_corner_radius_all(round)
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	return s


static var _grounds := {}

## The ground of a plate in a match: one colour, round corners, an edge fainter than any
## frame on it (vision, 29 Dec: a plate's own edge is only ground).
static func ground(ci: CanvasItem, r: Rect2, solid := 0.82) -> void:
	var k := roundi(solid * 50.0)
	if not _grounds.has(k):
		_grounds[k] = box(Color(PLATE.darkened(0.35), k / 50.0), Color(EDGE, 0.28), 1, Vector2.ZERO, 4)
	ci.draw_style_box(_grounds[k], r)


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.merge_with(Art.ui_theme())   # the tick boxes
	var f := face(600)
	var rest := box(KEY, EDGE, 1)
	var over := box(KEY_OVER, WORD, 2)
	var down := box(Color(0.03, 0.04, 0.06, 1.0), WORD, 2)
	var off := box(Color(0.06, 0.07, 0.09, 0.6), Color(0.3, 0.34, 0.4, 0.5), 1)
	var ring := box(Color.TRANSPARENT, WORD, 2)
	for cls in ["Button", "OptionButton", "MenuButton"]:
		t.set_font("font", cls, f)
		t.set_font_size("font_size", cls, 17)
		t.set_stylebox("normal", cls, rest)
		t.set_stylebox("hover", cls, over)
		t.set_stylebox("pressed", cls, down)
		t.set_stylebox("disabled", cls, off)
		t.set_stylebox("focus", cls, ring)
		t.set_color("font_color", cls, WORD)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, Color(0.6, 0.65, 0.72, 0.7))
	for cls in ["CheckBox", "CheckButton"]:
		t.set_color("font_color", cls, WORD)
	t.set_stylebox("normal", "LineEdit", box(Color(0.02, 0.025, 0.04, 0.95), EDGE, 1, Vector2(12, 7)))
	t.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, WORD, 2, Vector2(12, 7)))
	t.set_stylebox("panel", "PopupMenu", box(Color("0d1322"), EDGE, 1, Vector2(10, 8)))
	t.set_stylebox("hover", "PopupMenu", box(KEY_OVER, WORD, 1, Vector2(6, 2)))
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_stylebox("panel", "TooltipPanel", box(Color("0d1322"), EDGE, 1, Vector2(12, 8)))
	t.set_font_size("font_size", "TooltipLabel", 16)
	var line := StyleBoxLine.new()
	line.color = Color(0.42, 0.5, 0.63, 0.35)
	t.set_stylebox("separator", "HSeparator", line)
	_theme = t
	return t


static func title(text: String, px := 30, col := WORD, spread := 1) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", face(650, spread))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	return l


static func text(words: String, px := 16, col := SOFT, wide := 200.0) -> Label:
	var l := Label.new()
	l.text = words
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(wide, 0)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	return l


## A big choice: a name, and below it one line that says what happens.
static func choice(name: String, says: String, lit := false, high := 62.0) -> Button:
	var b := Button.new()
	b.name = name.capitalize().replace(" ", "")
	b.custom_minimum_size = Vector2(0, high)
	b.tooltip_text = ""
	var ink := INK if lit else WORD
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		var s: StyleBoxFlat
		match st:
			"normal": s = box(LIT if lit else KEY, LIT if lit else EDGE, 1)
			"hover": s = box(Color.WHITE if lit else KEY_OVER, Color.WHITE, 2)
			"pressed": s = box(LIT.darkened(0.25) if lit else Color(0.03, 0.04, 0.06), Color.WHITE, 2)
			"focus": s = box(Color.TRANSPARENT, SKY, 3)
			_: s = box(Color(0.06, 0.07, 0.09, 0.6), Color(0.3, 0.34, 0.4, 0.5), 1)
		if st != "focus":
			s.border_width_left = 6   # a bar at the left: the same shape on every choice
		b.add_theme_stylebox_override(st, s)
	# The words are the button's own (checks and screen readers find them), drawn by labels
	# so that the second line can be smaller.
	b.text = name
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Color.TRANSPARENT)
	b.clip_text = true
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 22
	v.offset_right = -14
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var a := title(name, 23, ink)
	a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(a)
	if says != "":
		var d := Label.new()
		d.name = "Says"
		d.text = says
		d.clip_text = true
		d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		d.add_theme_font_size_override("font_size", 15)
		d.add_theme_color_override("font_color", Color(0.22, 0.24, 0.28) if lit else SOFT)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(d)
	return b

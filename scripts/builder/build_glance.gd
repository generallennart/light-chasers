class_name BuildGlance
extends Control
## BUILDING AT A GLANCE (G 2026-12-18: "for each aspect also one visual only
## tutorial that is images and texts on one single screen that explains
## all"). One screen, no scrolling, readable at 1280 x 720: six real builder
## pictures (tools/guides/building_glance.sh re-shoots them) with one short
## caption each. Open with BuildGlance.open(parent); the builder opens it
## from Learn and F1, the training list can open it the same way.

signal closed
signal play_school   # "Play Build School" pressed (the builder starts the guide)
signal start_here
signal play_more     # its second half
signal play_fix      # "Fix this ship" pressed (the builder starts that lesson)

const PICS := "res://assets/guides/building/%d.png"
const CARDS := [
	["PLACE PARTS", "Pick a part on the left (keys 1-0) and click the grid to place it. Right-click removes, R turns it, Mirror (M) builds both sides at once."],
	["DECKS", "Ships are 3D: you build one deck at a time. Q / E (or the side view) change deck. The deck below shows through, shaded, so decks line up."],
	["ROOMS, DOORS, ROUTES", "Every room shows its icon and colour. Point at one: the blue line is the way your crew walks there. Orange gaps are doors; a room without one can't be reached (Doors, D)."],
	["CHECKS", "Filled triangle: the ship won't work well until you fix it. Outline: advice, it could be better. Click a check to see where; Fix does it for you."],
	["CREW AND COMMAND POINTS", "P guns fire with the pilot, numbered guns need a gunner (Tab picks who). Every crew member aboard adds Command Points; short of them, some systems stay off."],
	["TEST FLIGHT", "TEST FLIGHT (T) flies your ship right now against the ship you pick. Save keeps it, Copy code shares it."],
]
const HUE := Color("8ccbff")


static func open(parent: Node, with_school := true, over_match := false) -> BuildGlance:
	var g := BuildGlance.new()
	g._over_match = over_match
	g._with_school = with_school
	var cl := CanvasLayer.new()
	cl.layer = 90
	parent.add_child(cl)
	cl.add_child(g)
	return g


var _with_school := true
var _over_match := false   # opened over a running match: T prints there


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
	t.text = "BUILDING AT A GLANCE"
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", HUE)
	head.add_child(t)
	var sub := Label.new()
	sub.text = "   everything the builder shows, on one screen"
	sub.add_theme_font_size_override("font_size", 14)
	sub.modulate = Color(1, 1, 1, 0.6)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sub)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	for i in CARDS.size():
		grid.add_child(_card(i))
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 10)
	v.add_child(foot)
	if _with_school:
		var card := Button.new()
		card.text = "Show the START HERE card"
		card.add_theme_font_size_override("font_size", 15)
		card.pressed.connect(func(): start_here.emit(); _close())
		foot.set_meta("card", card)   # after the lessons
		var school := Button.new()
		school.text = "START HERE: Build School  (2 min)"
		var here := StyleBoxFlat.new()
		here.bg_color = Color(0.2, 0.19, 0.06)
		here.border_color = Color("f0e442")
		here.set_border_width_all(2)
		here.set_corner_radius_all(4)
		here.set_content_margin_all(6)
		school.add_theme_stylebox_override("normal", here)
		school.add_theme_font_size_override("font_size", 15)
		school.pressed.connect(func(): play_school.emit(); _close())
		foot.add_child(school)
		var more := Button.new()
		more.text = "Doors, decks, gunners  (2 min)"
		more.add_theme_font_size_override("font_size", 15)
		more.pressed.connect(func(): play_more.emit(); _close())
		foot.add_child(more)
		(func(): more.visible = has_connections("play_more")).call_deferred()   # the menu's sheet leads into the first half
		var fix := Button.new()
		fix.text = "Fix this ship  (3 min)"
		fix.add_theme_font_size_override("font_size", 15)
		fix.pressed.connect(func(): play_fix.emit(); _close())
		foot.add_child(fix)
	if _with_school:
		foot.add_child(foot.get_meta("card"))
	var back := Button.new()
	back.text = "Back  (Esc)"
	back.add_theme_font_size_override("font_size", 15)
	back.pressed.connect(_close)
	foot.add_child(back)


func _card(i: int) -> Control:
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
	var img := TextureRect.new()
	var path := PICS % (i + 1)
	img.texture = load(path) if ResourceLoader.exists(path) else null
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.clip_contents = true
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	img.custom_minimum_size = Vector2(0, 150)
	v.add_child(img)
	var h := Label.new()
	h.text = "%d  %s" % [i + 1, CARDS[i][0]]
	h.add_theme_font_size_override("font_size", 15)
	h.add_theme_color_override("font_color", HUE)
	v.add_child(h)
	var tx := Label.new()
	tx.text = CARDS[i][1]
	if _over_match and i == 5:
		tx.text = "In the main menu's builder T flies your ship at once. Over a match T prints it at your base instead."
	tx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tx.add_theme_font_size_override("font_size", 13)
	tx.custom_minimum_size = Vector2(200, 0)
	v.add_child(tx)
	return p


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode in [KEY_ESCAPE, KEY_F1]:
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	closed.emit()
	var cl := get_parent()
	if cl is CanvasLayer:
		cl.queue_free()
	else:
		queue_free()

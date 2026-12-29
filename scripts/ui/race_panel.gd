class_name RacePanel
extends Control
## The eight races in one row (specs/crew-xp-races-plan.md): name, one line,
## and four bars measured against a Human, straight from Skill.RACES. Opens
## from the button beside your name in the main menu and from Esc in a match,
## where another race is only for your own base and starts your levels again.
## Each card shows its race as it walks through the ship; the one you point at turns.

signal picked(r: String)
signal closed

const LINE := {
	"human": "Good at everything: starts skilled, learns fastest",
	"engi": "Mends twice as fast, hits half as hard. Quick with loads",
	"mantis": "Hits twice as hard, mends half as fast. Quick with empty arms",
	"zoltan": "Its room's system uses half the energy. Bursts when it dies",
	"slug": "Senses the rooms enemies are in. Cannot be stunned",
	"lanius": "Needs no air, and takes it from its room: friends too",
	"rock": "Hard to kill, slow. Fire cannot hurt it",
	"crystal": "Tough, slow. Walls off its room for 8 s",
}
const PATH := "user://race.cfg"
const FULL := Color("8ccbff")

var now := "human"
var block := ""          # why no other race can be taken right now
var in_match := false
var team := 0            # whose colours the figures wear
var _turning := []       # [view, figure] under the mouse
const FIGURE_H := 150.0
const TURNED := 0.45


static func saved() -> String:
	var cf := ConfigFile.new()
	var r := "human"
	if cf.load(PATH) == OK:
		r = str(cf.get_value("race", "pick", "human"))
	return r if Skill.RACES.has(r) else "human"


## The menu's button: your race, click to see all eight.
static func button(menu: Control) -> Button:
	var b := Button.new()
	b.name = "Race"
	b.text = "RACE: %s" % Net.race.to_upper()
	b.pressed.connect(func():
		var p := RacePanel.new()
		p.now = Net.race
		menu.add_child(p)
		p.picked.connect(func(r: String):
			Net.race = r
			b.text = "RACE: %s" % r.to_upper()
			var cf := ConfigFile.new()
			cf.set_value("race", "pick", r)
			cf.save(PATH)))
	return b


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var veil := ColorRect.new()
	veil.color = Color(0.02, 0.03, 0.05)
	veil.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(veil)
	theme = MenuLook.theme()
	var mid := CenterContainer.new()
	mid.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(mid)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	mid.add_child(box)
	var t := MenuLook.title("YOUR RACE", 32)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var note := Label.new()
	note.name = "Note"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.text = "The white mark on each bar is a Human. You can change it later at your own base."
	if in_match:
		note.text = "Changing race: %s" % block if block != "" else "Another race starts your experience again."
		note.add_theme_color_override("font_color", Color("fffbe8"))
	box.add_child(note)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	for r: String in Skill.RACES:
		row.add_child(_card(r))
	var back := Button.new()
	back.text = "Back  (Esc)"
	back.custom_minimum_size = Vector2(160, 40)
	back.size_flags_horizontal = SIZE_SHRINK_CENTER
	back.pressed.connect(close)
	box.add_child(back)


func _card(r: String) -> Control:
	var mine := r == now
	var b := Button.new()
	b.name = r
	b.custom_minimum_size = Vector2(148, 508)
	b.disabled = block != "" and not mine
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.09, 0.12, 0.18) if st != "hover" else Color(0.14, 0.2, 0.3)
		sb.border_color = Color("fffbe8") if mine else (FULL if st == "hover" else Color(0.3, 0.38, 0.5))
		sb.set_border_width_all(4 if mine else 1)
		sb.set_corner_radius_all(6)
		if st != "focus":
			b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(func():
		if not mine:
			picked.emit(r)
		close())
	var m := MarginContainer.new()
	m.set_anchors_preset(PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	m.mouse_filter = MOUSE_FILTER_IGNORE
	b.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	v.mouse_filter = MOUSE_FILTER_IGNORE
	m.add_child(v)
	var n := Label.new()
	n.text = r.to_upper()
	n.add_theme_font_size_override("font_size", 21)
	v.add_child(n)
	v.add_child(_figure(r, b, mine))
	var l := Label.new()
	l.text = LINE[r]
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.add_theme_font_size_override("font_size", 15)
	l.custom_minimum_size = Vector2(0, 124)
	v.add_child(l)
	var c := {"race": r, "skill": Skill.fresh({"race": r})}
	var man := {"race": "human", "skill": Skill.fresh({"race": "human"})}
	for q in [["HEALTH", Skill.top_hp(c) / Skill.top_hp(man)], ["SPEED", maxf(Skill.pace(c), Skill.pace(c.merged({"carry": 1})))],
			["MEND", Skill.rate(c, "fix") / Skill.rate(man, "fix")], ["HIT", Skill.rate(c, "fight") / Skill.rate(man, "fight")],
			["CARRY", Skill.arms(c) * Skill.rate(c, "carry") / (Skill.arms(man) * Skill.rate(man, "carry"))]]:
		v.add_child(_bar(q[0], q[1]))
	return b


## The race itself, whole, a little from the side.
func _figure(r: String, card: Button, mine: bool) -> Control:
	var box := SubViewportContainer.new()
	box.custom_minimum_size = Vector2(126, FIGURE_H)
	box.stretch = true
	box.mouse_filter = MOUSE_FILTER_IGNORE
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	box.add_child(view)
	var body: Dictionary = CrewArt.avatar(maxi(0, team), r)
	var turn := Node3D.new()
	turn.rotation.y = TURNED
	turn.add_child(body.root)
	view.add_child(turn)
	var cam := Camera3D.new()
	cam.fov = 24.0
	cam.position = Vector3(0, 0.47, -4.9)
	cam.rotation = Vector3(-0.09, PI, 0)
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0, 0, 0, 0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.8, 1.0)
	e.ambient_light_energy = 0.55
	cam.environment = e
	view.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, PI + 0.6, 0)
	sun.light_energy = 1.3
	view.add_child(sun)
	card.mouse_entered.connect(func(): _turning = [view, turn])
	card.mouse_exited.connect(func():
		if _turning and _turning[0] == view:
			_turning = [])
	if mine:
		var you := MenuLook.title("YOU", 14, Color("fffbe8"))
		you.position = Vector2(0, 0)
		box.add_child(you)
	return box


func _process(delta: float) -> void:
	if _turning:
		_turning[1].rotation.y += delta * 1.2
		_turning[0].render_target_update_mode = SubViewport.UPDATE_ONCE


## A bar with a mark where a Human stands; the word carries the meaning.
func _bar(word: String, f: float) -> Control:
	var h := Control.new()
	h.custom_minimum_size = Vector2(0, 26)
	h.mouse_filter = MOUSE_FILTER_IGNORE
	h.draw.connect(func():
		var font := ThemeDB.fallback_font
		var wide := h.size.x
		h.draw_string(font, Vector2(0, 11), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.8))
		h.draw_rect(Rect2(0, 15, wide, 8), Color(1, 1, 1, 0.12))
		h.draw_rect(Rect2(0, 15, wide * clampf(f / 2.0, 0.0, 1.0), 8), FULL)
		h.draw_rect(Rect2(wide * 0.5 - 1.0, 13, 2, 12), Color("fffbe8")))
	return h


func close() -> void:
	closed.emit()
	queue_free()


func _unhandled_key_input(e: InputEvent) -> void:
	if not in_match and e.is_pressed() and (e as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()

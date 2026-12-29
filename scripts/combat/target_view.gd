extends PanelContainer
## Top-right target window, FTL/Cosmoteer style: a live camera circling the
## ship your crew has locked, with its name, distance, hull and shield.
## Anyone aboard can lock (T); everyone aboard sees the same target.

const VIEW_SIZE := Vector2i(440, 260)

var arena: Node
var controller: Node
var _sub: SubViewport
var _cam: Camera3D
var _title: Label
var _stats: Label
var _empty: Label
var _marks: Control
var _shown: Node = null
var pod_marks := []   # guard: the parts marked to shoot off for a boarder
var off_drawn := []    # guard: what _draw_marks drew
var _angle := 0.0
var _grow := 0.0
## True while the target itself would sit under the window: it then stands lower right.
var low := false


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.03, 0.06, 0.85)
	style.border_color = Clarity.TARGET
	style.set_border_width_all(2)
	style.set_content_margin_all(6)
	style.content_margin_left = 12   # the pilot's target window has the same edge
	style.content_margin_right = 12
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 16)
	_title.add_theme_color_override("font_color", Clarity.TARGET)
	box.add_child(_title)
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.custom_minimum_size = Vector2(VIEW_SIZE)
	box.add_child(holder)
	_sub = SubViewport.new()
	_sub.size = VIEW_SIZE
	_sub.world_3d = get_viewport().world_3d
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	holder.add_child(_sub)
	_cam = Camera3D.new()
	_cam.fov = 40
	_cam.far = 5000
	_cam.cull_mask = 0xFFFFF & ~Clarity.LAYER_OUTSIDE & ~Clarity.LAYER_FAR
	_sub.add_child(_cam)
	_cam.current = true
	_marks = Control.new()   # signs on parts a hit switched off
	_marks.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	holder.add_child(_marks)
	_empty = Label.new()
	_empty.text = "No target.\nPilot: right click locks on.  Anyone: T locks the nearest enemy."
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(_empty)
	_stats = Label.new()
	_stats.add_theme_font_size_override("font_size", 13)
	box.add_child(_stats)


var deep_words := DeepWords.new()
var shield_words := ShieldWords.new()


func _process(delta: float) -> void:
	# In a fight the window is about half its area; hold Tab for the full one.
	# The full window only where it keeps a clear gap to the target's bracket.
	var vs := get_viewport().get_visible_rect().size
	var fullsz := Vector2(VIEW_SIZE) * Clarity.panel_scale() + Vector2(16, 76)
	var br := Clarity.bracket_now()
	var room: bool = br.size.x <= 0.0 or not Rect2(vs.x - fullsz.x - 16.0, 16.0, fullsz.x, fullsz.y).grow(24.0).intersects(br)
	_grow = move_toward(_grow, 1.0 if (Clarity.informed and room) else 0.0, delta * 6.0)
	var want := (Vector2(VIEW_SIZE) * Clarity.panel_scale() * lerpf(0.7, 1.0, _grow)).round()
	if _sub.get_parent().custom_minimum_size != want:
		_sub.get_parent().custom_minimum_size = want
		reset_size()
	var me: Dictionary = controller.my()
	var mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	var t = null
	if mine and arena.ships.has(mine.target_id) and arena.ships[mine.target_id].alive:
		t = arena.ships[mine.target_id]
	var gone = arena.ships.get(mine.cloak_lock) if mine != null and t == null else null
	if not Cloak.hides(gone, mine.team if mine else -1):
		gone = null
	_empty.visible = t == null and gone == null
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS if t else SubViewport.UPDATE_DISABLED
	_shown = t
	_marks.queue_redraw()
	_sub.get_parent().modulate = Color(0.42, 0.45, 0.5) if gone != null else Color.WHITE
	if gone != null:   # its last picture, dimmed and still, under the words
		_title.text = gone.mark_title()
		_stats.text = CloakWords.window(gone)
		return
	if t == null:
		_title.text = "TARGET"
		_stats.text = ""
		return
	_angle += delta * 0.35
	var r: float = t.radius
	var offset := Vector3(cos(_angle), 0.55, sin(_angle)).normalized() * r * 3.4
	_cam.global_position = t.global_position + t.global_basis * offset
	_cam.look_at(t.global_position, t.global_basis.y)
	# A panel: dark ground, only what is near the target.
	_cam.far = r * 3.4 + maxf(r * 6.0, 300.0)
	_cam.environment = Clarity.panel_env(get_viewport().world_3d)
	var dist := 0.0
	if mine:
		dist = mine.global_position.distance_to(t.global_position)
	_title.text = "%s  %s   %s" % [Clarity.target_word(t), Sides.titled(t), Clarity.metres(dist)]
	var tile := ""
	if mine.target_module >= 0 and mine.target_module < t.types.size():
		tile = "   " + "TARGET PART: " + VaultWords.part_name(t, mine.target_module, mine.arena_node)
		var deep := deep_words.of(t, mine.target_module, mine.global_position) if t.team != mine.team else ""
		if deep == "":
			deep = VaultWords.line(t, mine.target_module, mine.arena_node, mine.team)
		if deep != "":
			tile += "\n" + deep
	# Numbers only on Tab (G: no winning bar; damage reads from the tiles).
	if Clarity.informed and _grow > 0.5:   # the numbers need the full window's width
		_stats.text = "Hull %d %%   Shield %d / %d   Power %s%s\nWorking: %s" % [
			roundi(t.health_fraction() * 100), roundi(t.shield_hp), roundi(t.shield_max),
			"OK" if t.has_power() else "DOWN", tile, t.parts_summary()]
	else:
		_stats.text = tile.strip_edges()
	var off := OffMarks.status(t)
	if off != "":
		_stats.text = preload("res://scripts/clarity/volley_bar.gd").wrap_items(_stats.get_theme_font("font"), off, want.x, 13) + ("" if _stats.text == "" else "\n" + _stats.text)
	elif shield_words.of(mine, t) != "":
		var line := shield_words.said   # on two lines where one would widen the window
		if _stats.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > want.x:
			line = line.replace(": ", ":\n")
		if shield_words.open_said != "":
			line += "\n" + shield_words.open_said
		_stats.text = line + ("" if _stats.text == "" else "\n" + _stats.text)
	var roof := Gunnery.roof_seen_words(t, mine)
	if roof == "" and t.team != mine.team:
		roof = FieldPost.base_words(t)
	if roof == "":
		roof = Gunnery.roof_gun_words(t, mine)
	if roof != "":
		_stats.text = roof + ("" if _stats.text == "" else "\n" + _stats.text)
	# Still under its loading cover (clarity's words): said while true,
	# gone the frame it clears. It takes the line under the picture.
	if t.get("loading_in") == true:
		_stats.text = "LOADING IN: takes no damage, can't fire yet"
	# Your own people are on it: before anything else.
	if t.team != mine.team and TakeWords.friends(arena, t, mine.team) > 0:
		_stats.text = "YOUR CREW ABOARD: " + TakeWords.WARN
	if t.cloak == Cloak.FADING and t.team != mine.team:
		_stats.text = CloakWords.window(t)


## The same signs and names as in the pilot's target window.
func _draw_marks() -> void:
	off_drawn = []
	if _shown == null or not is_instance_valid(_shown):
		return
	var k: Vector2 = _marks.size / Vector2(_sub.size)
	var at := func(m: int):
		var w: Vector3 = _shown.global_transform * _shown.cell_pos(m)
		return null if _cam.is_position_behind(w) else _cam.unproject_position(w) * k
	var mid = _cam.unproject_position(_shown.global_position)
	var h := clampf(mid.distance_to(_cam.unproject_position(_shown.global_position + _cam.global_basis.x * _shown.CELL)) * k.x * 0.42, 6.0, 10.0)
	off_drawn = OffMarks.draw(_marks, ThemeDB.fallback_font, _shown, at, Rect2(Vector2.ZERO, _marks.size).grow(-3.0), h, [])
	var me: Dictionary = arena.controller.my()
	var mine: Node = arena.ships.get(int(me.get("ship", 0)))
	pod_marks = BoarderNeeds.draw_told(_marks, arena, mine, str(me.get("seat", "")), multiplayer.get_unique_id(), _shown, at, Rect2(Vector2.ZERO, _marks.size).grow(-3.0), maxf(h, 8.0), mine.target_module if mine != null else -1)

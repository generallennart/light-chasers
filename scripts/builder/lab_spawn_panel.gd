extends CanvasLayer
## Test Lab: spawn any ship, free (G 2026-12-11: "when in an essentially free
## build mode you should be able to just spawn ships freely"). F12 or the
## SPAWN SHIPS button opens it: pick a preset or one of your saved designs,
## whose side it is on, who crews it and how many, then click in space where
## they go (or "ahead of me"). Free, instant, removable.
##
## Host side: arena.lab_spawn(design, team, crew, pos, yaw) -> ship id and
## arena.lab_remove_spawned() (integration). team: "mine" / "enemy" /
## "nobody"; crew: "empty" / "idle" / "hostile".

const TEAMS := [["Mine", "mine"], ["Enemy", "enemy"], ["Nobody", "nobody"]]
const CREWS := [["Empty", "empty"], ["Bots, idle", "idle"], ["Bots, hostile", "hostile"]]
const ACCENT := Color("8ccbff")
const WARN := Color("f0e442")
const BG := Color(0.035, 0.05, 0.085, 1.0)
const KEY := KEY_F12

var arena: Node
var _panel: PanelContainer
var _list: ItemList
var _note: Label
var _team_btns: Array = []
var _crew_btns: Array = []
var _count: SpinBox
var _status: Label
var _open_btn: Button
var _banner: Label
var _names: Array = []
var team := "enemy"
var crew := "hostile"
var placing := false
var _mouse_before := Input.MOUSE_MODE_CAPTURED
var _last_pick := ""
var spawned: Array = []        # ids this panel made (fallback removal)


func _ready() -> void:
	layer = 61
	_build()
	_panel.visible = false
	_banner.visible = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lab-spawn-test="):
			_self_test.call_deferred(a.trim_prefix("--lab-spawn-test="))


func _build() -> void:
	var th := Theme.new()
	th.default_font_size = 14
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.border_color = Color(ACCENT, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	th.set_stylebox("panel", "PanelContainer", sb)
	var bn := StyleBoxFlat.new()
	bn.bg_color = Color(0.09, 0.12, 0.18, 0.95)
	bn.set_corner_radius_all(4)
	bn.set_content_margin_all(6)
	var bh := bn.duplicate()
	bh.bg_color = Color(0.13, 0.18, 0.27, 0.98)
	var bp := bn.duplicate()
	bp.bg_color = Color(0.12, 0.28, 0.42, 1.0)
	bp.border_color = ACCENT
	bp.set_border_width_all(2)
	th.set_stylebox("normal", "Button", bn)
	th.set_stylebox("hover", "Button", bh)
	th.set_stylebox("pressed", "Button", bp)
	th.set_stylebox("hover_pressed", "Button", bp)
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = th
	add_child(root)
	# Small always-visible button: the lab's spawning is never a hidden key.
	_open_btn = Button.new()
	_open_btn.text = "SPAWN SHIPS (F12)"
	_open_btn.focus_mode = Control.FOCUS_NONE
	_open_btn.add_theme_font_size_override("font_size", 12)
	_open_btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_open_btn.position = Vector2(12, -44)
	_open_btn.anchor_top = 1.0
	_open_btn.anchor_bottom = 1.0
	_open_btn.offset_top = -40
	_open_btn.offset_bottom = -12
	_open_btn.offset_left = 12
	_open_btn.pressed.connect(toggle)
	root.add_child(_open_btn)

	_panel = PanelContainer.new()
	# Left, under the globe (vision r1: on the right it covered the target
	# card, and full height cut off the bottom key hints).
	_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_panel.offset_left = 12
	_panel.offset_right = 12 + 400
	_panel.offset_top = 395
	_panel.offset_bottom = -40
	root.add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	_panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := Label.new()
	t.text = "SPAWN SHIPS  (Test Lab, free)"
	t.add_theme_color_override("font_color", WARN)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := Button.new()
	x.text = "Close (F12)"
	x.focus_mode = Control.FOCUS_NONE
	x.pressed.connect(toggle)
	head.add_child(x)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.custom_minimum_size = Vector2(0, 140)
	_list.item_selected.connect(func(_i): _show_note())
	_list.item_activated.connect(func(_i): _begin_place())
	v.add_child(_list)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(370, 0)
	_note.add_theme_font_size_override("font_size", 12)
	_note.add_theme_color_override("font_color", Color(0.8, 0.86, 0.94))
	v.add_child(_note)
	_team_btns = _choice_row(v, "Whose side", TEAMS, func(k): team = k, team)
	_crew_btns = _choice_row(v, "Crew", CREWS, func(k): crew = k, crew)
	var crow := HBoxContainer.new()
	v.add_child(crow)
	var cl := Label.new()
	cl.text = "How many"
	cl.custom_minimum_size = Vector2(100, 0)
	crow.add_child(cl)
	_count = SpinBox.new()
	_count.min_value = 1
	_count.max_value = 8
	_count.value = 1
	crow.add_child(_count)
	var brow := HBoxContainer.new()
	v.add_child(brow)
	var place := Button.new()
	place.text = "Place with a click"
	place.add_theme_color_override("font_color", WARN)
	place.tooltip_text = "Close this panel and click in space where the ships go (Esc or right-click cancels)."
	place.pressed.connect(_begin_place)
	brow.add_child(place)
	var ahead := Button.new()
	ahead.text = "Ahead of me"
	ahead.tooltip_text = "Put them a few ship lengths in front of your ship."
	ahead.pressed.connect(_spawn_ahead)
	brow.add_child(ahead)
	var rm := Button.new()
	rm.text = "Remove all spawned"
	rm.pressed.connect(_remove_all)
	v.add_child(rm)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(370, 0)
	_status.add_theme_font_size_override("font_size", 13)
	_status.add_theme_color_override("font_color", ACCENT)
	v.add_child(_status)
	for c in [x, place, ahead, rm]:
		c.focus_mode = Control.FOCUS_NONE

	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_top = 90
	_banner.offset_left = -360
	_banner.offset_right = 360
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 18)
	_banner.add_theme_color_override("font_color", WARN)
	_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	_banner.add_theme_constant_override("outline_size", 6)
	root.add_child(_banner)
	_fill()


func _choice_row(v: Control, title: String, items: Array, cb: Callable, start: String) -> Array:
	var row := HBoxContainer.new()
	v.add_child(row)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(100, 0)
	row.add_child(l)
	var btns := []
	for it in items:
		var b := Button.new()
		b.text = it[0]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.button_pressed = it[1] == start
		row.add_child(b)
		btns.append(b)
	for i in btns.size():
		btns[i].pressed.connect(func():
			for j in btns.size():
				btns[j].set_pressed_no_signal(j == i)
			cb.call(items[i][1]))
	return btns


## Presets first, then the player's own designs, each with its class.
func _fill() -> void:
	_list.clear()
	_names.clear()
	var mine := []
	for n in DesignLib.names():
		if DesignLib.is_preset(n):
			_names.append(n)
		else:
			mine.append(n)
	_names.append_array(mine)
	for n in _names:
		var d := DesignLib.get_design(n)
		var cls := DesignLib.class_of(d.get("cells", []))
		_list.add_item("%s   %s%s" % [n, cls, "" if DesignLib.is_preset(n) else "   (yours)"])
	if not _names.is_empty():
		var keep := _names.find(_last_pick)
		_list.select(maxi(0, keep))
		_list.ensure_current_is_visible.call_deferred()
		_show_note()


func _show_note() -> void:
	var n := _picked()
	if n != "":
		_last_pick = n
	_list.ensure_current_is_visible.call_deferred()
	if n == "":
		_note.text = ""
		return
	var d := DesignLib.get_design(n)
	_note.text = str(d.get("note", "")) if str(d.get("note", "")) != "" else "Your design."


func _picked() -> String:
	var s := _list.get_selected_items()
	return _names[s[0]] if not s.is_empty() and s[0] < _names.size() else ""


func toggle() -> void:
	if placing:
		_end_place("Cancelled.")
		return
	_panel.visible = not _panel.visible
	_open_btn.visible = not _panel.visible
	if _panel.visible:
		_mouse_before = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_fill()
		_status.text = "Pick a ship, its side and crew, then place it."
	else:
		Input.mouse_mode = _mouse_before


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY:
		toggle()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not placing:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_end_place("Cancelled.")
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		get_viewport().set_input_as_handled()
		if event.button_index == MOUSE_BUTTON_LEFT:
			var p = _ground_point(event.position)
			if p == null:
				_banner.text = "Click on open space (not the sky above the horizon)."
				return
			_spawn_at(p)
			_end_place("")
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_end_place("Cancelled.")


func _begin_place() -> void:
	if _picked() == "":
		_status.text = "Pick a ship first."
		return
	placing = true
	_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_banner.visible = true
	_banner.text = "Click in space to place %s%s   (Esc or right-click cancels)" % [_picked(), (" x%d" % int(_count.value)) if _count.value > 1 else ""]


func _end_place(msg: String) -> void:
	placing = false
	_banner.visible = false
	_panel.visible = true
	if msg != "":
		_status.text = msg


## Where the mouse ray meets the flat plane through your ship (y = its height).
func _ground_point(mouse: Vector2):
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var me = _my_ship()
	var y: float = me.global_position.y if me else 0.0
	var o := cam.project_ray_origin(mouse)
	var d := cam.project_ray_normal(mouse)
	if absf(d.y) < 0.0001:
		return null
	var t := (y - o.y) / d.y
	if t <= 0.0 or t > 20000.0:
		return null
	return o + d * t


func _my_ship() -> Node:
	if arena == null or not arena.crew.has(1):
		return null
	var sid: int = int(arena.crew[1].get("ship", -1))
	if sid < 0:
		sid = int(arena.crew[1].get("walk", -1))
	return arena.ships.get(sid)


func _spawn_ahead() -> void:
	var me := _my_ship()
	if me == null:
		_status.text = "You have no ship right now: use Place with a click."
		return
	var fwd: Vector3 = -me.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	_spawn_at(me.global_position + fwd * _size_of(_picked()) * 4.0)


## Rough length of a design in metres (for spacing).
func _size_of(n: String) -> float:
	var d := DesignLib.get_design(n)
	var st := DesignLib.stats(d)
	return maxf(20.0, maxf(st.length_m, st.width_m))


func _spawn_at(p: Vector3) -> void:
	var n := _picked()
	if n == "" or arena == null:
		return
	var k := int(_count.value)
	var me := _my_ship()
	var gap := _size_of(n) * 1.6
	# Face your ship (enemies come at you, yours line up beside you).
	var yaw := 0.0
	if me:
		var to: Vector3 = me.global_position - p
		yaw = atan2(-to.x, -to.z) if team != "mine" else me.rotation.y
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	var made := 0
	for i in k:
		var at := p + side * (i - (k - 1) * 0.5) * gap
		var id := _spawn_one(n, at, yaw)
		if id >= 0:
			made += 1
			spawned.append(id)
	_status.text = "Spawned %d x %s (%s side, crew: %s)." % [made, n, team, crew] if made > 0 else "Could not spawn here."


func _spawn_one(n: String, at: Vector3, yaw: float) -> int:
	if arena.has_method("lab_spawn"):
		return int(arena.lab_spawn(n, team, crew, at, yaw))
	# Until the arena's lab_spawn lands: a plain ship on a side, no crew.
	var my_team := 0
	var me := _my_ship()
	if me:
		my_team = me.team
	var t := my_team if team == "mine" else (1 - my_team if team == "enemy" else 9)
	return int(arena.spawn_design(t, n, at, yaw, 0, DesignLib.get_design(n)))


func _remove_all() -> void:
	if not arena.has_method("lab_remove_spawned"):
		_status.text = "Removing needs the arena's lab_remove_spawned (not in this build yet)."
		return
	arena.lab_remove_spawned()
	_status.text = "Removed %d spawned ship(s)." % spawned.size()
	spawned.clear()


## Dev: --offline --lab-seat=helm --lab-spawn-test=NAME[:PNG]: opens the
## panel, spawns NAME x2 ahead (enemy, hostile bots), checks the ships exist,
## optional screenshot, prints LAB SPAWN PASS/FAIL and quits.
func _self_test(arg: String) -> void:
	var parts := arg.split(":", true, 1)
	await get_tree().create_timer(3.0).timeout
	var before: int = arena.ships.size()
	toggle()
	var i := _names.find(parts[0])
	if i >= 0:
		_list.select(i)
		_show_note()
	await get_tree().process_frame
	_count.value = 2
	_spawn_ahead()
	await get_tree().create_timer(1.5).timeout
	# Count the spawned ships themselves: galaxy NPCs come and go meanwhile.
	var made := 0
	for sid in spawned:
		if arena.ships.has(sid):
			made += 1
	var ok: bool = made == 2 and i >= 0
	if parts.size() > 1:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(parts[1])
	# Integration guard: lab ships carry their crew mode, a destroyed one is
	# not rebuilt, and Remove clears the rest.
	var ids: Array = spawned.duplicate()
	for id in ids:
		var s = arena.ships.get(id)
		if s == null or str(s.get_meta("lab_crew", "")) != crew:
			ok = false
			print("LAB SPAWN: ship %s lacks lab crew %s" % [id, crew])
	var rebuilds_before: int = arena._rebuild_queue.size()
	if ids.size() > 0 and arena.ships.has(ids[0]):
		arena.ships[ids[0]].destroyed.emit(arena.ships[ids[0]])
	await get_tree().create_timer(2.5).timeout
	if arena._rebuild_queue.size() != rebuilds_before:
		ok = false
		print("LAB SPAWN: a lab ship was queued for rebuild")
	arena.lab_remove_spawned()
	await get_tree().create_timer(0.5).timeout
	# Count lab ships only: galaxy NPCs come and go on their own meanwhile.
	var left := 0
	for sid in arena.ships:
		if arena.ships[sid].has_meta("lab_crew"):
			left += 1
	if left != 0:
		ok = false
		print("LAB SPAWN: remove left %d lab ships (want 0)" % left)
	print("LAB SPAWN %s: %d -> %d ships (%s)" % ["PASS" if ok else "FAIL", before, arena.ships.size(), _status.text])
	get_tree().quit(0 if ok else 1)

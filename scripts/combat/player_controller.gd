extends Node
## Local player: reads input for the seat you sit in, sends it to the host,
## and places the camera to suit the job (behind the ship when steering,
## behind the turret when gunning).

const MOUSE_TURN := 0.012
const STICK_DECAY := 4.0
const AIM_SENS := 0.0025
const Interior := preload("res://scripts/interior/interior.gd")
const Hazards := preload("res://scripts/interior/hazards.gd")
const GUN_SUM := preload("res://scripts/builder/gun_sum.gd")

var arena: Node
var _camera: Camera3D
var _hud: Label
var _cross: Label
var _notice: Label
var _markers: Control
## Mouse wheel: camera distance. Hold right mouse: close-up.
var _zoom := 1.0
var _fov := 75.0
var _stick := Vector2.ZERO        # helm virtual stick from mouse
var _aim_yaw := 0.0                # gunner view, relative to ship
var _aim_pitch := 0.15
var _headless := DisplayServer.get_name() == "headless"
# On foot (ship-local coordinates).
var _walk_pos := Vector3.ZERO
var _walk_yaw := 0.0
var _look_pitch := -0.2
var _walk_ship := 0
## Volleys: each click adds one; the host fires every charged gun of your seat.
var _volley := 0
var _jump_presses := 0    # jump-key presses at the helm (jump drive)
var _ejump_presses := 0   # emergency jumps asked for (SPACE held, disengage)
## All jumps on SPACE (vision, provisional knob): a tap jumps (or cancels a
## charge), holding SPACE_HOLD s away from a jump point starts the emergency
## jump (in arenas without a galaxy: the same short hop).
static var SPACE_HOLD := 0.6
var _space_down_at := -1.0
var _space_held := 0.0   # seconds held, counted per frame (max 0.1 s a frame: a hitch never turns a tap into a hold)
var _space_hold_fired := false
const TAP_ANSWER := 4.0
var _jump_tap_at := -INF
var _det_hold := 0.0      # seconds K held at the helm
const RamBar := preload("res://scripts/clarity/ram_bar.gd")
var _ram_bar: Control
var walk_hud: Control      # guards read its rows
var ram_now := {}         # what your ram spike is flying at (ShipSystems.ram_ahead)
const CHARGES_ABOARD := "EXPLOSIVE CHARGES ABOARD: go to one and defuse it"
var _charges_off := 0
var _det_blocked := false
var _aboard_told := 0   # the ship whose charges this boarder was told of
var _cut_line: Control   # where a Halberd will cut (cut_line.gd)
var _detonates := 0
var _mine_taps := 0
var _cloak_taps := 0
var _autofire: Dictionary = {}     # seat -> bool (C toggles), FTL-style autofire
var _auto_wait := 0.0
var _volley_label: Label
var vbg: StyleBoxFlat   # the status lines' dark backing (only while there is text)
var _vbg_none := StyleBoxEmpty.new()
var _report: Array = []            # [time, text] results of your own shots
var _tile_box: MeshInstance3D
var _tile_mat: StandardMaterial3D
var _split: Control
var _fx: Node
var _target_view: Control
var _cap_hud: Control
var take_words: TakeWords
var own_panel: Control
var _help_overlay: Control
var _volley_bar: Control
var _show_help := "--shot-help" in OS.get_cmdline_user_args()   # dev: a still of the F1 help
var _place_panels: Callable
var eva_air := 0.0
var eva_frame := -10
var eva_home = null
var eva_home_word := "YOUR HATCH"
var eva_mending := false        # R held outside
var eva_hooked := []            # the plate of somebody on a hook (Grinder.plate)
var eva_working := false        # ... and the host says you are at a plate
var eva_job: Dictionary = {}    # EvaMend.find: the part in reach (markers.gd outlines it)
var _eva_mend_t := 0.0
var eva_home_d := 0.0
var eva_acts := []              # key rows outside (walk_hud.gd)
const GET_BACK := "GET BACK IN!"
var _inside_said := -9.0
var _notice_block := Rect2()
var _freed_once := false
var _tgt_panel: Control
var _globe: Control
var _was_ready := false
var _tick_due := true        # no "volley ready" tick yet for this charge
var _tick_at := -100.0
const TICK_AGAIN := 5.0      # s: a target that dances on the edge of the reach does not tick each time
var _incoming: Label
var _incoming_back: Control   # its dark plate and its two lines
var _sheet: Control
var _notice_plate: StyleBoxFlat
var _incoming_plate: StyleBoxFlat   # nearly solid, with an edge: on black space a plain dark one could not be seen (vision, 24 Dec)
var _range: Node
var _notice_none: StyleBoxEmpty
var _notice_board: StyleBoxFlat
var _hud_plate: StyleBoxFlat
## Pilot: free flight steers toward a heading (mouse aim point, A/D turn);
## lock-on holds a pose toward the target (mouse turns it) while the keys
## move you around the target.
var _lock_on := false
var _lock_was := 0   # the last ship held: one that dies takes itself off target_id
var _head_yaw := 0.0
## Free-flight stick (G 2026-12-11): a mouse drag pulls the ship that way,
## the pull eases off by itself, and moving the mouse back ends it.
## x right, y down, length <= 1.
var stick := Vector2.ZERO
var _stick_guard := Vector2.ZERO   # px still to move past centre before the pull reverses
var _stick_moved := 0.0           # time of the last mouse motion
static var STICK_PX := 260.0       # drag for a full pull
static var STICK_EASE := 0.6       # pull fades by e^-(EASE*t) once the mouse rests: half after ~1.2 s
static var STICK_HOLD := 0.35      # s the pull is held at full while the mouse rests out there
static var STICK_CENTRE_PX := 40.0 # past centre, move this far before it pulls the other way
static var STICK_LEAD := 0.35      # rad the steer point may run ahead of the nose
var _head_pitch := 0.0
var _face_raw := Vector3.ZERO
var _pilot_ship := 0
var _pilot_away := false   # out of the helm since the last tick at it
var _pilot_xform := Transform3D.IDENTITY
var _pilot_hud: Control
const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const FACE_SENS := 0.003
## Pilot stance (G 18:24, Cosmoteer QOL): which side faces the target
## (-1 = your own mouse pose, 1.. = CombatShip.STANCE_FACES index + 1; never
## one the game picks: vision, 25 Dec), which range to hold (0 = where you are) and orbit direction.
var stance_face := 1
## Preferred spot around the locked enemy (CombatShip.spot_of): yaw from its
## heading, elevation, distance. z = 0: not set yet (picked on lock).
var spot := Vector3.ZERO
## Holding N: the mouse moves the spot around the enemy, the wheel sets range.
var spot_edit := false
var _spot_dirty := false
var _spot_for := 0
var _manual_px := 0.0
## FREE ROLL (G 18:34: "needed when we want actual free movement like
## loopings"): U toggles. The mouse turns the ship about its own axes, no
## pitch limit, no auto-level; Z/X roll; the camera rolls with the ship.
var acro := false
var _acro_q := Quaternion.IDENTITY
const RANGE_NAMES := ["HOLD", "CLOSE", "MID", "FAR"]
const FACE_SNAP := 0.2


func teleport(local: Vector3) -> void:
	_walk_pos = local


var _range_hud: Control

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--walk-cam=") and WALK_CAMS.has(a.trim_prefix("--walk-cam=")):
			_walk_cam = a.trim_prefix("--walk-cam=")
	if _headless:
		return
	_camera = Camera3D.new()
	_camera.far = Space.FAR
	_camera.fov = 75
	add_child(_camera)
	_camera.make_current()
	var ear := Ear.new()
	ear.controller = self
	add_child(ear)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(20, 16)
	_hud.add_theme_font_size_override("font_size", 18)
	# Readable on a sun's glare too (v0.15 lab-spawn review).
	_hud.add_theme_constant_override("outline_size", 6)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_hud)
	_cross = Label.new()
	_cross.text = "+"
	_cross.add_theme_font_size_override("font_size", 28)
	_cross.add_theme_constant_override("outline_size", 6)
	_cross.add_theme_color_override("font_outline_color", Color.BLACK)
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	layer.add_child(_cross)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_notice = Label.new()
	_notice.draw.connect(_draw_notice_caps)
	_notice.draw.connect(_draw_notice_small)
	_notice.draw.connect(_draw_core_bar)
	_notice_plate = StyleBoxFlat.new()
	_notice_plate.bg_color = Color(MenuLook.PLATE.darkened(0.35), 0.9)   # holds over a white moon
	_notice_plate.set_content_margin_all(6.0)
	_notice_plate.set_corner_radius_all(4)
	_notice_board = _notice_plate.duplicate()   # boarders: the amber plate of what hurts you
	_notice_board.bg_color = Color(0.42, 0.23, 0.0, 0.94)
	_notice_board.set_border_width_all(2)
	_notice_board.border_color = Clarity.AMBER
	_notice_board.content_margin_left = 36.0
	_incoming_plate = _notice_plate.duplicate()
	_incoming_plate.bg_color.a = 0.95
	_incoming_plate.set_border_width_all(1)
	_incoming_plate.border_color = Color(1, 1, 1, 0.3)
	_notice_none = StyleBoxEmpty.new()
	_hud_plate = StyleBoxFlat.new()
	_hud_plate.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	_hud_plate.content_margin_left = 10
	_hud_plate.content_margin_right = 14   # the outline needs air (QA r13: "wreck" touched the edge)
	_hud_plate.content_margin_top = 2
	_hud_plate.content_margin_bottom = 4
	_hud_plate.set_corner_radius_all(3)
	_notice.add_theme_font_size_override("font_size", 26)
	# Full width and centred, so long notices never run off to one side.
	_notice.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_notice.offset_top = 40
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.add_theme_color_override("font_outline_color", Color.BLACK)
	_notice.add_theme_constant_override("outline_size", 6)
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_notice)
	Net.settings_changed.connect(func(said: String) -> void:
		if said != "":
			_show_notice(said))
	_crew_overlay = preload("res://scripts/interior/crew_overlay.gd").new()
	_crew_overlay.arena = arena
	_crew_overlay.controller = self
	layer.add_child(_crew_overlay)
	var bw := preload("res://scripts/clarity/body_warn.gd").new()
	bw.arena = arena
	bw.controller = self
	_body_warn = bw
	layer.add_child(bw)
	hit_words = preload("res://scripts/clarity/hit_words.gd").new()
	hit_words.arena = arena
	hit_words.controller = self
	hit_words.set_anchors_preset(Control.PRESET_FULL_RECT)
	hit_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hit_words)
	_markers = preload("res://scripts/combat/markers.gd").new()
	_markers.arena = arena
	_markers.controller = self
	layer.add_child(_markers)
	for marks: CanvasItem in [bw, hit_words, _markers]:
		PaneMask.put_on(marks)
	RenderingServer.frame_pre_draw.connect(_lay_mask)
	layer.move_child(_markers, 0)
	_split = preload("res://scripts/clarity/split_view.gd").new()
	_split.arena = arena
	_split.controller = self
	layer.add_child(_split)
	PaneMask.put_on(_split, false)
	layer.move_child(_split, 0)
	var rh := preload("res://scripts/clarity/range_hud.gd").new()
	_range_hud = rh
	rh.arena = arena
	rh.controller = self
	layer.add_child(rh)
	var gs := preload("res://scripts/clarity/gun_sight.gd").new()
	gun_sight = gs
	gs.arena = arena
	gs.controller = self
	gs.name = "GunSight"
	layer.add_child(gs)
	piece_line = preload("res://scripts/clarity/piece_line.gd").new()
	piece_line.arena = arena
	piece_line.controller = self
	layer.add_child(piece_line)
	var wind_line := preload("res://scripts/clarity/wind_line.gd").new()
	wind_line.arena = arena
	wind_line.name = "WindLine"
	arena.add_child.call_deferred(wind_line)
	_cut_line = preload("res://scripts/clarity/cut_line.gd").new()
	_cut_line.arena = arena
	_cut_line.controller = self
	layer.add_child(_cut_line)
	_ram_bar = RamBar.new()
	_ram_bar.controller = self
	layer.add_child(_ram_bar)
	_globe = preload("res://scripts/clarity/globe.gd").new()
	_globe.arena = arena
	_globe.controller = self
	layer.add_child(_globe)
	_fx = preload("res://scripts/clarity/clarity_fx.gd").new()
	_fx.arena = arena
	_fx.controller = self
	add_child(_fx)
	_range = preload("res://scripts/clarity/range_fx.gd").new()
	_range.arena = arena
	_range.controller = self
	add_child(_range)
	# Capture route B: the TAKING THE SHIP / ENEMY TAKING YOUR SHIP plates.
	var cap_hud: Control = preload("res://scripts/interior/capture_hud.gd").new()
	cap_hud.arena = arena
	cap_hud.controller = self
	layer.add_child(cap_hud)
	_cap_hud = cap_hud
	take_words = TakeWords.new()   # the same take, seen from outside by everyone else
	take_words.arena = arena
	take_words.controller = self
	layer.add_child(take_words)
	var own := preload("res://scripts/combat/ship_panel.gd").new()
	own.arena = arena
	own.controller = self
	_sheet = Control.new()   # TAB's one plate, under the plan
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.draw.connect(_draw_sheet)
	layer.add_child(_sheet)
	layer.add_child(own)
	own_panel = own
	own.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	own.position = Vector2(16, get_viewport().get_visible_rect().size.y - 306)
	var view := preload("res://scripts/combat/target_view.gd").new()
	_target_view = view
	view.arena = arena
	view.controller = self
	layer.add_child(view)
	var tgt := preload("res://scripts/combat/ship_panel.gd").new()
	tgt.arena = arena
	tgt.controller = self
	tgt.show_target = true
	_tgt_panel = tgt
	layer.add_child(tgt)
	_pilot_hud = PilotHud.new()
	_pilot_hud.arena = arena
	_pilot_hud.controller = self
	layer.add_child(_pilot_hud)
	var pod_hud := preload("res://scripts/clarity/pod_hud.gd").new()
	pod_hud.arena = arena
	pod_hud.controller = self
	layer.add_child(pod_hud)
	_wake_fade = ColorRect.new()
	_wake_fade.color = Color(0, 0, 0, 0)
	_wake_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wake_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_wake_fade)
	layer.move_child(_wake_fade, 0)   # over the world, under every word
	watching = Watching.new()
	watching.arena = arena
	watching.controller = self
	layer.add_child(watching)
	who_plays = WhoPlays.new()
	who_plays.arena = arena
	who_plays.controller = self
	add_child(who_plays)
	respawn_picker = preload("res://scripts/combat/respawn_picker.gd").new()
	respawn_picker.arena = arena
	respawn_picker.controller = self
	layer.add_child(respawn_picker)
	_place_panels = func():
		var vs := get_viewport().get_visible_rect().size
		own.position = Vector2(16, vs.y - own.size.y * own.fold - 16 - Clarity.bar_h)
		if _split_on():
			tgt.position = Vector2(vs.x - tgt.size.x - 16, vs.y - tgt.size.y - 16)
		else:
			view.position = Vector2(vs.x - view.size.x - 16, 16)
			# The window never sits on the target itself: it then stands lower right.
			var ms = arena.ships.get(_my().get("ship", 0))
			var tg = arena.ships.get(ms.target_id) if ms else null
			var on_it := false
			if view.visible and tg != null and tg.alive and tgt.modulate.a < 0.05 and not _camera.is_position_behind(tg.global_position):
				var sp := _camera.unproject_position(tg.global_position)
				var top_r := Rect2(Vector2(vs.x - view.size.x - 16, 16), view.size)
				on_it = top_r.grow(110.0 if view.low else 40.0).has_point(sp)
				var br := Clarity.bracket_now()
				if br.size.x > 0.0 and top_r.grow(40.0 if view.low else 12.0).intersects(br):
					# Lower right only if that is clear of the bracket; else it stays.
					on_it = on_it or not Rect2(Vector2(top_r.position.x, vs.y - view.size.y - 96.0), view.size).grow(12.0).intersects(br)
			view.low = on_it
			if view.low:
				view.position.y = vs.y - view.size.y - 96.0
			tgt.position = Vector2(vs.x - tgt.size.x - 16, view.position.y + view.size.y + 12)
	_place_panels.call()
	get_viewport().size_changed.connect(_place_panels)
	_help_overlay = preload("res://scripts/clarity/help_overlay.gd").new()
	_help_overlay.controller = self
	_help_overlay.arena = arena
	var wh := preload("res://scripts/clarity/walk_hud.gd").new()
	walk_hud = wh
	wh.controller = self
	wh.arena = arena
	layer.add_child(wh)
	ship_bar = preload("res://scripts/clarity/ship_bar.gd").new()
	ship_bar.controller = self
	ship_bar.arena = arena
	layer.add_child(ship_bar)
	var sb := preload("res://scripts/clarity/supply_bars.gd").new()
	sb.controller = self
	sb.arena = arena
	layer.add_child(sb)
	supply_bars = sb
	var vb := preload("res://scripts/clarity/volley_bar.gd").new()
	vb.controller = self
	vb.arena = arena
	layer.add_child(vb)
	_volley_bar = vb
	jump_plate = JumpPlate.new()
	jump_plate.controller = self
	jump_plate.arena = arena
	layer.add_child(jump_plate)
	first_ore = FirstOre.new()
	first_ore.controller = self
	first_ore.arena = arena
	layer.add_child(first_ore)
	# Over the store and the names of stars and worlds, which are layers of their
	# own: they lay across its boxes (24 Dec).
	var over := CanvasLayer.new()
	over.layer = 60
	over.add_child(_help_overlay)
	add_child(over)
	var page_layer := CanvasLayer.new()
	page_layer.layer = 92   # over every page, the builder's strip too
	page_warn = PageWarn.new()
	page_warn.controller = self
	page_warn.arena = arena
	page_layer.add_child(page_warn)
	add_child(page_layer)
	_volley_label = Label.new()
	_volley_label.add_theme_font_size_override("font_size", 18)
	_volley_label.add_theme_constant_override("outline_size", 6)
	_volley_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_volley_label.draw.connect(func(): _frame_caps(_volley_label))
	_volley_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_volley_label.set_anchors_preset(Control.PRESET_CENTER)
	_volley_label.custom_minimum_size = Vector2(520, 0)
	_volley_label.position = Vector2(-260, 40)
	# Over a white-hot star the status lines (JUMP CHARGING, CRUISING) must
	# still read (vision): a dark backing behind the text.
	vbg = StyleBoxFlat.new()
	vbg.bg_color = Color(MenuLook.PLATE.darkened(0.35), 0.82)   # the weapon bar caption's plate (vision 19 Dec)
	vbg.content_margin_left = 10
	vbg.content_margin_right = 10
	vbg.content_margin_top = 2
	vbg.content_margin_bottom = 4
	layer.add_child(_volley_label)
	_place_volley_label()
	get_viewport().size_changed.connect(_place_volley_label)
	_incoming = Label.new()
	_incoming.add_theme_font_size_override("font_size", 26)
	_incoming.add_theme_constant_override("outline_size", 8)
	_incoming.add_theme_color_override("font_outline_color", Color.BLACK)
	_incoming.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_incoming.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_incoming.custom_minimum_size = Vector2(700, 0)
	_incoming.position = Vector2(-350, 150)
	_incoming.self_modulate.a = 0.0   # it holds the words; the plate draws them, in two sizes
	_incoming_back = Control.new()   # red letters over a lit room could not be read (vision, 24 Dec)
	_incoming_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_incoming_back.draw.connect(_draw_incoming)
	_incoming.add_child(_incoming_back)
	layer.add_child(_incoming)
	# The declared target tile: a pulsing gold box seen through everything,
	# in the main view and in the target window.
	_tile_box = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 1.3
	_tile_box.mesh = bm
	_tile_mat = StandardMaterial3D.new()
	_tile_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tile_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tile_mat.no_depth_test = true
	_tile_mat.render_priority = 5
	_tile_mat.albedo_color = Color(Clarity.TARGET, 0.55)
	_tile_box.material_override = _tile_mat
	_tile_box.visible = false
	add_child(_tile_box)
	_build_window(layer)


## While you walk inside, a window shows your ship from outside, so you still
## see the fight (and the boarding line's target).
var _window: PanelContainer
var _window_cam: Camera3D
const WINDOW_SIZE := Vector2(320, 180)
const SIGHT_SIZE := Vector2(432, 243)   # at a loaded pod you aim by it
var _window_holder: SubViewportContainer
var _window_title: Label
var _window_style: StyleBoxFlat
var _window_said := []      # [title without metres, since]
const TITLE_STAYS := 2.0    # s, so it does not flicker between two shots
const FIGHT_RED := Color("ff4a3d")

func _build_window(layer: CanvasLayer) -> void:
	_window = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(MenuLook.PLATE.darkened(0.35), 0.85)
	style.border_color = Color("4fc3f7")
	style.set_border_width_all(2)
	style.set_content_margin_all(4)
	_window.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	_window.add_child(box)
	_window_title = Label.new()
	_window_title.text = "OUTSIDE"
	_window_title.add_theme_color_override("font_color", Color("4fc3f7"))
	_window_title.clip_text = true
	_window_style = style
	box.add_child(_window_title)
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.custom_minimum_size = WINDOW_SIZE
	_window_holder = holder
	box.add_child(holder)
	var sub := SubViewport.new()
	sub.size = Vector2i(320, 180)
	sub.world_3d = get_viewport().world_3d
	holder.add_child(sub)
	_window_cam = Camera3D.new()
	_window_cam.far = Clarity.far()
	_window_cam.fov = 34
	_window_cam.cull_mask = CloudHalf.other_view(_window_cam.cull_mask) & ~Clarity.LAYER_ROOMS
	sub.add_child(_window_cam)
	_window_cam.current = true
	_window_ring = Control.new()
	_window_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_window_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_window_ring.draw.connect(_draw_window_ring)
	holder.add_child(_window_ring)
	_window.visible = false
	layer.add_child(_window)
	var place := func():
		_window.position = outside_at(get_viewport().get_visible_rect().size)
	place.call()
	get_viewport().size_changed.connect(place)


## On foot in a fight the picture says so: whom we are locked on and how far,
## or that there is a fight, with a red frame (vision, 24 Dec: nothing told it).
func _name_window(ship: Node) -> void:
	if PodSight.on:
		_window_said = []
		_window_title.text = "%s\n%s" % [PodSight.said[0], PodSight.said[1]]
		_window_title.add_theme_color_override("font_color", Color.WHITE if PodSight.lands else PodSight.BAD)
		_window_style.border_color = Color.WHITE if PodSight.lands else PodSight.BAD
		return
	var t: Array = CrewLine.outside_title(arena, ship) if ship.team == _my().get("team", -1) else ["OUTSIDE", ""]
	var now := Time.get_ticks_msec() / 1000.0
	if _window_said.is_empty() or t[0] != _window_said[0] and now - float(_window_said[1]) >= TITLE_STAYS:
		_window_said = [t[0], now]
	elif t[0] != _window_said[0]:
		return
	var hot: bool = " · " in t[0]
	var f := _window_title.get_theme_font("font")
	if not _window_title.has_meta("size"):
		_window_title.set_meta("size", _window_title.get_theme_font_size("font_size"))
	var fit := fit_title(f, t[0], t[1], _window_title.get_meta("size"))
	_window_title.add_theme_font_size_override("font_size", fit[1])
	_window_title.text = fit[0] + t[1]
	_window_title.add_theme_color_override("font_color", Color.WHITE if hot else Color("4fc3f7"))
	_window_style.border_color = FIGHT_RED if hot else Color("4fc3f7")


## The title in one line: [words, letter size]. It gives up YOUR first, then some
## size; the name and the metres stay whole (vision, 29 Dec: "target Mosqui…" named
## nobody). Only a name nobody could fit is cut.
const TITLE_W := 316.0
static func fit_title(f: Font, words: String, tail: String, fs: int) -> Array:
	var wide := func(w: String, size: int) -> float:   # (as wide as the longest metres: no words change while they count down)
		return f.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + (0.0 if tail == "" else maxf(f.get_string_size(tail, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x, f.get_string_size(", 9.9 km", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x))
	if wide.call(words, fs) > TITLE_W and " · " in words:
		words = words.trim_prefix("YOUR ")
	for _k in 3:
		if wide.call(words, fs) > TITLE_W:
			fs -= 1
	while words.length() > 8 and wide.call(words, fs) > TITLE_W:
		words = words.trim_suffix("…").left(-1) + "…"
	return [words, fs]


## The crew's line for the ship bar (CrewLine), "" for none.
func crew_line() -> Dictionary:
	var me := _my()
	var s = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	var l: Array = CrewLine.words(arena, s) if s != null else ["", false]
	if str(l[0]).begins_with("DOCKED") and me.get("seat", "") == "helm" and _pilot_hud != null and _pilot_hud.says_home():
		l = [CrewLine.place(arena, s), false]   # his own row says it, larger, or that the dock still catches the ship
	return {"text": l[0], "warn": l[1]}


## Top right, under the status lines (they can wrap to more lines): the left
## side keeps only your ship panel, the room view keeps the middle.
static func outside_at(vs: Vector2) -> Vector2:
	var y: float = 172.0 + Clarity.top_reserved
	if Clarity.under_globe_x > vs.x * 0.5:
		y = maxf(y, Clarity.under_globe_next + 10.0)
	return Vector2(vs.x - 320.0 - 8.0 - 16.0, y)


func _place_volley_label() -> void:
	_volley_label.visible = not PageWarn.up()   # under a page's edge it stuck out half covered (vision, 29 Dec)
	var vs := get_viewport().get_visible_rect().size
	if _split and _split_on() and Clarity.simple():
		# SIMPLE: centred under your ship, above the one-line pilot hints.
		_volley_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_volley_label.custom_minimum_size = Vector2(640, 0)
		_volley_label.size = Vector2(640, 0)
		var lift := 100.0 if (pilot_locked() or acro) else (64.0 if _my().get("seat", "") == "helm" else 20.0)
		if _volley_bar and _volley_bar.visible and _volley_bar.shows:
			lift += 104.0
		var bottom := vs.y - lift
		if _volley_bar and _volley_bar.visible and _volley_bar.shows:
			# The bar draws its head word ("VOLLEY READY") just above its own
			# rect: stay clear of it (QA r3: SPACE note sat on that line).
			bottom = minf(bottom, _volley_bar.global_position.y - 24.0)
		_volley_label.position = Vector2(vs.x / 2.0 - 320.0, bottom - _volley_label.get_combined_minimum_size().y)
	elif _split and _split_on():
		# Battle/duel view: centred in the free part of your ship view, right
		# of your ship map, wrapped so it never crosses into the cards.
		var left_w: float = _split._rects[0].size.x
		var x0: float = 16.0 + 345.0 * Clarity.panel_scale() / 1.15 + 10.0
		var w: float = maxf(300.0, left_w - x0 - 10.0)
		_volley_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_volley_label.custom_minimum_size = Vector2(w, 0)
		_volley_label.size = Vector2(w, 0)
		_volley_label.position = Vector2(x0, vs.y - 20.0 - _volley_label.get_combined_minimum_size().y)
		if _volley_bar and _volley_bar.visible and _volley_bar.shows:
			# Above the volley bar, never on top of its lines.
			_volley_label.custom_minimum_size = Vector2(_volley_bar.size.x, 0)
			_volley_label.size = Vector2(_volley_bar.size.x, 0)
			_volley_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_volley_label.position = Vector2(_volley_bar.position.x, _volley_bar.position.y - 26.0 - _volley_label.get_combined_minimum_size().y)
		else:
			_volley_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	else:
		_volley_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		_volley_label.custom_minimum_size = Vector2(520, 0)
		_volley_label.position = Vector2(vs.x / 2.0 - 260, vs.y - 110)
		if _volley_bar and _volley_bar.visible and _volley_bar.shows:
			# Above the weapon bar and its head word, never across it (QA
			# r10: "PILOT LOCKED ON ..." covered the bar in the gun seat).
			_volley_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_volley_label.custom_minimum_size = Vector2(_volley_bar.size.x, 0)
			_volley_label.size = Vector2(_volley_bar.size.x, 0)
			_volley_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_volley_label.position = Vector2(_volley_bar.position.x, _volley_bar.position.y - 30.0 - _volley_label.get_combined_minimum_size().y)
	if _split and _split_on() and Clarity.simple() and _volley_label.text.strip_edges() != "":
		# Never on your own ship (vision edge r2): the plate is cut to its
		# text; if it lands on the hull, it goes next to the travel row
		# (under it, else above it), else above the ship.
		var lsz: Vector2 = _volley_label.get_combined_minimum_size()
		var tw := 0.0
		var fnt: Font = _volley_label.get_theme_font("font")
		var fsz: int = _volley_label.get_theme_font_size("font_size")
		for ln in _volley_label.text.split("\n"):
			tw = maxf(tw, fnt.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x)
		var pw: float = minf(tw + 24.0, 640.0)
		var plate := Rect2(Vector2(vs.x / 2.0 - pw / 2.0, _volley_label.position.y), Vector2(pw, lsz.y))
		var sr: Rect2 = Clarity.own_ship_now()
		var hull := sr.grow(preload("res://scripts/clarity/ship_bar.gd").OWN_GAP) if sr.size.x > 0.0 else Rect2()   # the gap every note keeps (vision, 29 Dec: EMERGENCY JUMP touched it)
		var row: Rect2 = Clarity.travel_row_rect if Clarity.travel_row_on() or Engine.get_process_frames() - PilotHud.way_out_frame <= 2 else Rect2()
		# ...nor on the TARGET name line or its bracket (a gunless Bomber's
		# "HOLD K: detonate" lay across "TARGET Corvette Ranger").
		var tl: Rect2 = Clarity.target_label_rect.grow(3.0) if Engine.get_process_frames() - Clarity.target_frame <= 2 else Rect2()
		var tb: Rect2 = Clarity.bracket_now().grow(3.0)
		# Nor on the target pictures, which grow with Tab: left of them.
		for win: Rect2 in Clarity.card_windows:
			if win.position.x > vs.x * 0.5 and win.intersects(plate):
				plate.position.x = minf(plate.position.x, win.position.x - 8.0 - pw)
		var hits := func(r: Rect2) -> bool:
			return (hull.size.x > 0.0 and hull.intersects(r)) or (row.size.x > 0.0 and row.intersects(r)) \
				or (tl.size.x > 0.0 and tl.intersects(r)) or (tb.size.x > 6.0 and tb.intersects(r))
		if hits.call(plate):
			var tries := []
			if row.size.x > 0.0:
				tries.append(row.end.y + 4.0)
				tries.append(row.position.y - 4.0 - lsz.y)
			if hull.size.x > 0.0:
				tries.append(hull.end.y + 1.0)
				tries.append(hull.position.y - 1.0 - lsz.y)
				if row.size.x > 0.0:
					tries.append(minf(hull.position.y, row.position.y) - 6.0 - lsz.y)
			# Any free height: down from where it stood first, then up.
			for st in 12:
				tries.append(plate.position.y + 26.0 * (st + 1))
			for st in 32:
				tries.append(plate.position.y - 26.0 * (st + 1))
			var vb_top: float = _volley_bar.global_position.y - 24.0 if _volley_bar and _volley_bar.visible and _volley_bar.shows else vs.y
			for ty in tries:
				var cand := Rect2(Vector2(plate.position.x, ty), plate.size)
				var blocked := false
				for hb: Rect2 in Clarity.hud_blocks:
					if hb != Clarity.status_block and hb.intersects(cand):
						blocked = true
						break
				if ty > 8.0 and cand.end.y <= vb_top and not blocked and not hits.call(cand):
					_volley_label.position.y = ty
					break
		# Plate cut to the text (a 640 px plate reads as a bar over the ship).
		_volley_label.custom_minimum_size = Vector2(pw, 0)
		_volley_label.size = Vector2(pw, 0)
		_volley_label.position.x = plate.position.x
		_volley_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _split and _split_on():
		# Never onto the ship-name / keys row above your ship map (art r10:
		# a two-line horizon note ran over it): lift above that row.
		if _hud and _hud.visible and _hud.text != "":
			var hr := Rect2(_hud.position, _hud.size)
			var vr := Rect2(_volley_label.position, _volley_label.get_combined_minimum_size().max(_volley_label.size))
			if hr.intersects(vr):
				_volley_label.position.y = hr.position.y - 4.0 - vr.size.y


## Called by the arena when one of YOUR shots lands (or misses).
func on_my_impact(_kind: int, text: String) -> void:
	if text != "":
		_report.append([Time.get_ticks_msec() / 1000.0, text])


## Anyone aboard: declare a tile on a ship (from the target panel).
func declare_tile(target_id: int, module: int) -> void:
	var me := _my()
	var on_ship: int = me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0)
	if on_ship == 0:
		return
	_call("declare_tile", [on_ship, target_id, module])


func show_hit(kind: int) -> void:
	if _markers:
		_markers.show_hit(kind)


## A name on the team's line, or the title of a warning? A title carries a word
## in capitals, also beside a ship's name (YOUR Mosquito IS A WRECK, QA round 45).
static func is_person(who: String) -> bool:
	return who in Net.players.values() or not Array(who.split(" ")).any(func(w): return w.length() > 2 and w == w.to_upper() and w != w.to_lower())


## The line of a mark: "You marked: ...", "Anna marked: ..." (vision, 29 Dec: marked, never "pinged").
static func mark_line(who: String, label: String, mine: bool) -> String:
	return "%s marked: %s" % ["You" if mine else who, label]


func on_ping(who: String, label: String, mine := false) -> void:
	if _notice:
		if in_lesson() and arena.tutorial.holds_back(who):
			return
		# A team warning (all-caps title, e.g. EMERGENCY JUMP) is not a person
		# marking: "EMERGENCY JUMP: charging 25 s ..." (one voice).
		if who == "SCOUTING" and arrival.holds("SCOUTING: " + label, _plate_t, _show_notice):
			return
		_show_notice(who if label == "" else mark_line(who, label, mine) if mine or is_person(who) else "%s: %s" % [who, label])


func send_ping(ship_id: int, local: Vector3, label: String) -> void:
	_call("ping", [ship_id, local, label])


## Ping whatever is under the crosshair: a module, an asteroid or a spot in space.
func _ping_crosshair() -> void:
	var from := _camera.global_position
	var dir := sight_dir()
	var best_t := 400.0
	var hit_ship = null
	for id in arena.ships:
		var s = arena.ships[id]
		if not (s.alive or s.wreck >= 0.0) or not s.visible or not Clarity.here(s):
			continue
		var t: float = _ray_sphere(from, dir, s.global_position, s.radius)
		if t > 0.0 and t < best_t:
			best_t = t
			hit_ship = s
	var hit_rock := false
	for rk in arena.rocks_near(from, arena.galaxy.view_system if arena.galaxy else -1):
		var t: float = _ray_sphere(from, dir, rk[0], rk[1])
		if t > 0.0 and t < best_t:
			best_t = t
			hit_ship = null
			hit_rock = true
	var point := from + dir * (best_t if (hit_ship or hit_rock) else 220.0)
	if hit_ship:
		var local: Vector3 = hit_ship.global_transform.affine_inverse() * point
		var m: int = hit_ship.nearest_module(local + Vector3(0, 0.9, 0), 99.0)
		var verb := "attack" if hit_ship.team != _my().get("team", 0) else "help"
		send_ping(hit_ship.ship_id, hit_ship.cell_pos(m) if m >= 0 else local, "%s %s %s" % [verb, hit_ship.design.name, Clarity.part_name(hit_ship.types[m]).to_upper() if m >= 0 else ""])
	else:
		send_ping(0, point, "asteroid" if hit_rock else "go here")


func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var disc := b * b - (oc.length_squared() - r * r)
	if disc < 0.0:
		return -1.0
	return -b - sqrt(disc)


## Anyone aboard: lock the enemy closest to the crosshair for the whole crew.
func _lock_target() -> void:
	var me := _my()
	var on_ship: int = me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0)
	if on_ship == 0 or not arena.ships.has(on_ship) or arena.ships[on_ship].team != me.team:
		return
	if me.get("walk", 0) != 0:
		# Inside the ship there is no crosshair on space: lock the nearest enemy.
		_call("lock_target", [on_ship, arena._nearest_enemy(me.team, arena.ships[on_ship].global_position, int(arena.ships[on_ship].system))])
		return
	if _split_on():
		# No crosshair in the split view: T steps through enemies, nearest first.
		var list := []
		for id in arena.ships:
			var s = arena.ships[id]
			if Hulk.boardable(s, me.team) and s.visible and arena.same_space(s, arena.ships[on_ship]) and not _own_wreck_waits(arena.ships[on_ship], s):
				list.append([s.global_position.distance_to(arena.ships[on_ship].global_position), id])
		Sides.foes_first(list, arena.ships)
		if list.is_empty():
			return
		var cur: int = arena.ships[on_ship].target_id
		var idx := 0
		for k in list.size():
			if list[k][1] == cur:
				idx = (k + 1) % list.size()
		_call("lock_target", [on_ship, list[idx][1]])
		return
	var fwd := -_camera.global_basis.z
	var best := 0
	var best_dot := 0.94
	for id in arena.ships:
		var s = arena.ships[id]
		if Hulk.boardable(s, me.team) and s.visible and Clarity.here(s) and not _own_wreck_waits(arena.ships[on_ship], s):
			var d: float = (s.global_position - _camera.global_position).normalized().dot(fwd)
			if Sides.harmless(s):
				d = minf(d, 0.94 + (d - 0.94) * 0.01)   # only with no foe near the cross
			if d > best_dot:
				best_dot = d
				best = id
	if best == 0 and arena.ships[on_ship].target_id == 0:
		best = nearest_lockable()   # the row says "nearest": it keeps its word
	_call("lock_target", [on_ship, best])


## The nearest enemy T can lock from here, 0 when there is none: then no row
## names the key (row_truth.gd).
func nearest_lockable() -> int:
	var me := _my()
	var from = arena.ships.get(me.get("ship", 0))
	if from == null:
		return 0
	var best := 0
	var best_d := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if Hulk.boardable(s, me.team) and s.visible and Clarity.here(s) and not _own_wreck_waits(from, s):
			var d: float = s.global_position.distance_squared_to(from.global_position) + (1e12 if Sides.harmless(s) else 0.0)
			if d < best_d:
				best_d = d
				best = id
	return best


## Every settings change is announced to every player.

## Every line said to the player, also while the builder covers the match.
signal said(text: String)
## Designing over the match (MatchBuilder): you keep the seat, but nothing
## you press reaches the ship. The helm holds still, guns wait.
var designing := false


## "(4 ready)" never breaks into two lines: a short bracket keeps its words together.
static func whole_brackets(text: String) -> String:
	var out := text
	var at := out.find("(")
	while at >= 0:
		var end := out.find(")", at)
		if end < 0:
			break
		if end - at <= 16:
			out = out.substr(0, at) + out.substr(at, end - at).replace(" ", "\u00a0") + out.substr(end)
		at = out.find("(", end)
	return out


## A key in a notice stands in square brackets, "[CLICK] the marked one", and
## is drawn as a cap: here it gets its room, _draw_notice_caps the frame.
const CAP_L := "\u00a0\u2060"   # no line breaks inside a cap
const CAP_R := "\u2060\u00a0"


static func cap_text(text: String) -> String:
	return text.replace("[", CAP_L).replace("]", CAP_R)


## How wide the notice is; one with smaller lines under it as wide as its longest.
func _notice_width(font: Font, fs: int) -> float:
	var lines: Array = Array(_notice.text.split("\n")) if not _notice_small.is_empty() else [_notice.text]
	return lines.map(func(l: String) -> float: return font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x).max()


const SMALL := 0.78
var _notice_small: Array = []   # lines of the notice in smaller type, drawn in the room its text leaves

func _draw_notice_small() -> void:
	if _notice_small.is_empty() or not StrangeWarn.two_sizes(_notice.text):
		return
	var font := _notice.get_theme_font("font")
	var fs := _notice.get_theme_font_size("font_size")
	var box := _notice.get_theme_stylebox("normal")
	var row := font.get_height(fs) + _notice.get_theme_constant("line_spacing")
	var small := roundi(fs * SMALL)
	for k in _notice_small.size():
		var y := _notice.size.y - box.get_margin(SIDE_BOTTOM) - row * (_notice_small.size() - k) + font.get_ascent(small) + (row - font.get_height(small)) * 0.35
		_notice.draw_string(font, Vector2(box.get_margin(SIDE_LEFT), y), _notice_small[k], HORIZONTAL_ALIGNMENT_LEFT, -1, small, Color.WHITE)
		var line: String = _notice_small[k]   # the frame round its key, as in the large line
		var from := line.find(CAP_L)
		var to := line.find(CAP_R, from + CAP_L.length()) if from >= 0 else -1
		if to > from:
			var x0 := font.get_string_size(line.substr(0, from + CAP_L.length()), HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
			var x1 := font.get_string_size(line.substr(0, to), HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
			_notice.draw_rect(Rect2(box.get_margin(SIDE_LEFT) + x0 - 4.0, y - font.get_ascent(small) * 0.92, x1 - x0 + 6.0, font.get_ascent(small) * 1.15), Color(1, 1, 1, 0.9), false, 1.5)


var notice_caps: Array[Rect2] = []   # guard: the caps drawn in the notice last


## A team's sign before its name in the lines that say who plays for whom.
const SIGN_GAP := "\u00a0\u00a0\u00a0\u00a0\u00a0\u00a0\u2060"   # its room; the name never breaks away from it
var notice_sign := []   # guard: [team, place] of the sign in the notice

static func sign_text(text: String) -> String:
	var at := TopPlates.team_at(text)
	return text if at < 0 or not text.substr(at).get_slice(" ", 0) in Clarity.TEAM_NAMES else text.insert(at, SIGN_GAP)


func _draw_notice_sign() -> void:
	notice_sign = []
	var at := _notice.text.find(SIGN_GAP)
	if at < 0:
		return
	var team := Clarity.TEAM_NAMES.find(_notice.text.substr(at + SIGN_GAP.length()).get_slice(" ", 0))
	var room := _notice.get_character_bounds(at).merge(_notice.get_character_bounds(at + SIGN_GAP.length() - 3))   # its last space stays free
	if team >= 0 and room.has_area():
		TeamSign.draw(_notice, room.get_center().round(), room.size.x * 0.3, team)
		notice_sign = [team, room]


func _draw_notice_caps() -> void:
	notice_caps.clear()
	_draw_notice_sign()
	if _notice.get_theme_stylebox("normal") == _notice_board:
		var m := Vector2(19.0, _notice.size.y * 0.5 + 1.0)
		_notice.draw_colored_polygon(PackedVector2Array([m + Vector2(0, -11), m + Vector2(12, 9), m + Vector2(-12, 9)]), Clarity.AMBER)
		_notice.draw_line(m + Vector2(0, -4), m + Vector2(0, 3), Color.BLACK, 3.0)
		_notice.draw_circle(m + Vector2(0, 6.2), 1.7, Color.BLACK)
	notice_caps.append_array(_frame_caps(_notice))


## The frames round the keys of a label whose text went through cap_text.
static func _frame_caps(l: Label) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var k := l.get_theme_font_size("font_size") / 26.0
	var at := l.text.find(CAP_L)
	while at >= 0:
		var end := l.text.find(CAP_R, at)
		if end < 0:
			break
		var r := l.get_character_bounds(at + 2)
		r = r.merge(l.get_character_bounds(end - 1)).grow_individual(6.0, -5.0 * k, 6.0, -4.0 * k)
		if r.has_area():
			l.draw_rect(r, Color(1, 1, 1, 0.9), false, 1.5)
			out.append(r)
			# The label draws the letter: a lone I gets only its serifs here.
			var nfs := l.get_theme_font_size("font_size")
			var nf: Font = l.get_theme_font("font")
			var cb := Rect2()
			var name_at := l.text.find("I", at)
			if name_at == at + CAP_L.length() and name_at == end - 1:
				cb = l.get_character_bounds(name_at)
				for bar: Rect2 in Clarity.key_serifs(nf, "I", nfs):
					l.draw_rect(Rect2(cb.position.x + bar.position.x, roundf(cb.position.y + nf.get_ascent(nfs) + bar.position.y), bar.size.x, bar.size.y), Color.WHITE)
		at = l.text.find(CAP_L, end)
	return out


## You switched the shells: the line that told you how has done its work (vision, 29 Dec).
func unsay_shells() -> void:
	for text: String in ([plates.now, plates.aside] + plates.waiting).map(func(e: Dictionary) -> String: return e.get("text", "")):
		if (text.begins_with(FabGear.SITS) or text.begins_with(Warhead.SITS)) and plates.drop(text) and _notice != null:
			_notice.modulate.a = 0.0


func _show_notice(text: String) -> void:
	if text == TopPlates.YARD_TIP and tips_shut():
		_yard_tip = true   # said when the screen is free again
		return
	said.emit(text)
	if _notice == null:
		return
	if text.begins_with("YOUR ") and TopPlates.is_alarm(text) or text.contains(TopPlates.SHIP_HIT + ": "):
		_alarm_of[text] = _hit_one(text)
	if SightCall.is_loud(text):
		Sfx.closing()
		closing.told += 1
	if SightCall.is_loud(text) or text.ends_with(SightCall.NEAR):
		closing.told_by_base(arena, _my())
	_core_clock()   # over in this very moment, it must not send the news of it aside
	if plates.say(text, TopPlates.rank_of(text), _plate_t, Clarity.fight_now, _take_stands()):
		_stand_notice()


var who_plays: WhoPlays
var plates := TopPlates.new()
var _plate_t := 0.0
var arrival := Arrival.new()   # what a new place says, one line at a time

const YardPage := preload("res://scripts/economy/shipyard_panel.gd")
var _ready_told := {}   # the line of a finished ship -> the latest moment it may stand without its ship

## "GLEANER IS READY at your base: [Y] and FLY IT" goes the moment somebody sits in
## that ship, also while it still waits, and is not said again after the yard's
## page has said it (vision, 28 Dec: it came to a pilot who flew the ship already).
func _ready_lines() -> void:
	var view = arena.economy.view if arena.economy != null else null
	var lines: Array = ([plates.now] + plates.waiting).map(func(e): return str(e.get("text", ""))).filter(func(t): return t.ends_with(Economy.READY_LINE) or t.ends_with(Economy.READY_BARE))
	if view == null or lines.is_empty():
		_ready_told.clear()
		return
	var me := multiplayer.get_unique_id()
	var mine := {}   # name -> the ship of that name I would sit in first
	for id in YardPage.ready_ships(arena, view.snap.get("ready", {}), me):
		mine.get_or_add(str(arena.ships[id].design.name).to_upper(), arena.ships[id])
	for t: String in lines:
		var ship_name := t.trim_suffix(Economy.READY_LINE).trim_suffix(Economy.READY_BARE)
		if not _ready_told.has(ship_name):
			_ready_told[ship_name] = _plate_t + 1.5   # it may be here before the news of the ship
		var there: bool = mine.has(ship_name)
		if there:
			_ready_told[ship_name] = _plate_t
		if there and view.hud._yard.visible or not there and _plate_t > _ready_told[ship_name]:
			if plates.drop(t):
				_notice.modulate.a = 0.0
		elif there:   # the key only while it helps: ready, or in a few seconds (vision, 28 Dec)
			var says: String = ship_name + (Economy.READY_LINE if Respawn.change(arena, me, mine[ship_name]).st in ["ready", "cool"] else Economy.READY_BARE)
			if says != t and plates.turn(t, says):
				_stand_notice()


var lone := LoneTarget.new()

func _step_lone() -> void:
	if _headless:
		return
	var shown: Array = []
	if _split_on():
		shown = _split.cards.filter(func(s): return is_instance_valid(s))
	elif _target_view != null and _target_view.is_visible_in_tree() and is_instance_valid(_target_view._shown):
		shown = [_target_view._shown]
	lone.step(arena, shown, _plate_t)


func _step_arrival() -> void:
	_ready_lines()
	Clarity.since_arrival = _plate_t - arrival.at
	if not arrival.say.is_valid():
		arrival.say = func(text: String, secs: float) -> void:
			_show_notice(text)
			if plates.now.get("text", "") == text:
				plates.now.until = _plate_t + secs
		arrival.whisper = func(text: String) -> void: plates.aside = {"text": text, "until": _plate_t + TopPlates.ASIDE_STAY}
	var s = Clarity.me_ship
	var g = arena.get("galaxy")
	if g == null or not g.built or s == null or not is_instance_valid(s) or (in_lesson() and arena.tutorial.quiet("SCOUTING")):
		arrival.step(_plate_t, 0, -1, "", "", false)
		return
	var sys: int = g.ship_system(s)
	arrival.step(_plate_t, s.ship_id, sys, str(g.system(sys).name), g.type_name(sys, s.team), Clarity.fight_now or plates.hush or plates.busy)
	Clarity.since_arrival = _plate_t - arrival.at   # this frame: else all names flash once

## A question, a page or the builder has the screen, or the yard works on my ship:
## no tip of the first match now (vision, 29 Dec: it ran across the builder's bar).
func tips_shut() -> bool:
	return designing or Clarity.dialog_open() or Clarity.map_open or _in_yard()


func _in_yard() -> bool:
	var s = arena.ships.get(int(_my().get("ship", 0)) if int(_my().get("ship", 0)) != 0 else int(_my().get("walk", 0)))
	return s != null and RefitYard.in_yard(s)


var _yard_tip := false   # it waits

func _step_tips() -> void:
	if not tips_shut():
		if _yard_tip and notice_idle() and plates.now.is_empty() and plates.waiting.is_empty() and not Clarity.fight_now:
			_yard_tip = false
			_show_notice(TopPlates.YARD_TIP)
		return
	for e: Dictionary in [plates.now] + plates.waiting:
		var text := str(e.get("text", ""))
		if TopPlates.is_tip(text):   # the goal comes again by itself (_step_goal)
			_yard_tip = _yard_tip or text == TopPlates.YARD_TIP
			if plates.drop(text):
				_notice.text = ""
				_notice.modulate.a = 0.0
	if designing or _in_yard():
		_yard_tip = false   # they are there: nothing to tell any more


## How a match is won, said once at its start (vision, 24 Dec: nothing on the
## screen said it). It waits for cover, news, map and danger; cut off early it
## comes again until it has been read.
const GOAL_STAY := 7.0
const GOAL_AFTER := 0.5   # s the top stands free before it speaks
var _free_at := 0.0
var goal_read := 0.0

func _step_goal() -> void:
	if Clarity.informed and arena.match_rules != null and Objectives.told(arena.match_rules, int(_my().get("team", -1))) and not in_lesson():   # it stands in Tab's list: once is enough
		goal_read += get_process_delta_time()
		plates.drop(Objectives.WIN)
		if _notice.text == Objectives.WIN:
			_notice.text = ""
			_notice.modulate.a = 0.0
		return
	# Cut off it does not queue: let out first, it stood one frame before the news behind it.
	if plates.waiting.any(func(e: Dictionary) -> bool: return e.text == Objectives.WIN):
		plates.waiting = plates.waiting.filter(func(e: Dictionary) -> bool: return e.text != Objectives.WIN)
	if goal_read >= GOAL_STAY - 1.0:
		return
	if plates.now.get("text", "") == Objectives.WIN:
		goal_read += get_process_delta_time()
		return
	var rules = arena.match_rules
	if _plate_t < 2.0 or LoadingScreen.active != null or in_lesson() or rules == null or not Objectives.told(rules, int(_my().get("team", -1))):
		return
	if Clarity.fight_now or tips_shut() or plates.hush or plates.busy or plates.alarm or not plates.now.is_empty() or not plates.waiting.is_empty() or not notice_idle():
		_free_at = _plate_t
		return
	if _plate_t - _free_at < GOAL_AFTER:   # news that waited too comes a frame later and took its place: a flicker (29 Dec)
		return
	_show_notice(Objectives.WIN)
	if plates.now.get("text", "") == Objectives.WIN:
		plates.now.until = _plate_t + GOAL_STAY - goal_read

## Alone at the helm of a ship made for more: said once a ship, after the line on
## how to win (specs/no-automation-screen-plan.md, vision 24 Dec). A state, no step.
const ALONE_STAY := 6.0
var alone_said := {}   # ship id -> true


## "" = nothing to explain: somebody else is aboard, or one person runs it all.
func alone_words(s: Node) -> String:
	if s == null or not s.alive or s.design.get("base", false) or arena.crew_aboard_of(s) != 1 or s.crew_drones > 0:   # who bought crewmates knows
		return ""
	var own := false
	for i in s.types.size():
		own = own or not s.ghost[i] and Defs.MODULES[s.types[i]].has("weapon") and s.seat_of[i] == "helm"
	# Seats, not barrels, and the very ones whose rows say NO ONE (vision, 25 Dec:
	# "4 guns need more people" beside three such rows).
	var empty: Array = ship_bar.empty_guns if ship_bar != null and ship_bar._ship == s else []
	if empty.is_empty():
		return ""
	var need := "%s needs a second person" % empty[0] if empty.size() == 1 else "GUNS %s need more people" % ship_bar.numbers(empty)
	return "ALONE ABOARD: you fly%s. %s" % [", shoot and carry" if own else " and carry", need]


func _step_alone() -> void:
	var s: Node = arena.ships.get(int(_my().get("ship", 0)))
	if str(plates.now.get("text", "")).begins_with("ALONE ABOARD") and plates.now.text != alone_words(s):
		_notice.modulate.a = 0.0   # somebody came, or it is another ship: the line goes with its reason
	if s == null or alone_said.has(s.ship_id) or str(_my().get("seat", "")) != "helm" or in_lesson() or arena.match_rules == null or LoadingScreen.active != null:
		return
	if goal_read < GOAL_STAY - 1.0 and Objectives.told(arena.match_rules, int(_my().get("team", -1))) \
			or Clarity.fight_now or Clarity.map_open or Clarity.informed or Clarity.dialog_open() or plates.hush or plates.busy or plates.alarm or not plates.now.is_empty() or not plates.waiting.is_empty() or not notice_idle():
		return
	var line := alone_words(s)
	if line == "":
		return
	_show_notice(line)
	if plates.now.get("text", "") == line:
		plates.now.until = _plate_t + ALONE_STAY
		alone_said[s.ship_id] = true



const NEWS_IN := 0.2   # s
func _stand_notice() -> void:
	var was := _notice.text
	var stood: bool = was != "" and _notice.modulate.a > 0.05 and _notice.is_visible_in_tree()
	var soft := TopPlates.soft(plates.now.text, plates.now.rank)
	var other: bool = plates.now.text != _stood_text
	_stood_text = plates.now.text
	if soft and other and stood:
		_leave_softly()
	_fight_said = _fight_tail()
	_fact_only = _one_order()
	_notice.text = whole_brackets(cap_text(Keybinds.fmt((TopPlates.fact(plates.now.text) if _fact_only else sign_text(plates.now.text)) + _fight_said)))
	_notice_small = []
	if StrangeWarn.two_sizes(_notice.text):   # what is safe stands smaller under the count (vision, 29 Dec)
		_notice_small = _notice.text.split("\n").slice(1)
		var font := _notice.get_theme_font("font")
		var gap: float = font.get_string_size("\u00a0", HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		_notice.text = _notice.text.get_slice("\n", 0)
		for l: String in _notice_small:   # their room, as wide as they are drawn
			_notice.text += "\n" + "\u00a0".repeat(maxi(1, ceili(font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x * SMALL * 1.08 / gap)))
	_notice.queue_redraw()
	_notice.modulate.a = 1.0
	if soft and (other or not stood) or plates.now.text.begins_with("TARGET DESTROYED"):   # (so much else changes in that frame, art, 29 Dec)
		_notice.self_modulate.a = 0.0
	elif not soft:
		_notice.self_modulate.a = 1.0   # an order: whole at once, also over news that was still coming in
	if _notice.is_inside_tree():
		_lay_notice()


var _stood_text := ""

## The line that makes room for other news goes as softly as that comes.
func _leave_softly() -> void:
	var old: Label = _notice.duplicate(0)
	old.name = "NoticeLeaves"
	_notice.add_sibling(old)
	old.modulate.a = _notice.modulate.a * _notice.self_modulate.a
	old.self_modulate.a = 1.0
	var t := old.create_tween()
	t.tween_property(old, "modulate:a", 0.0, NEWS_LEAVES)
	t.tween_callback(old.queue_free)


var _fact_only := false   # the line stands without its order
var _order_at := -INF     # when NOW last had one

## Has the plate at NOW an order for this seat? What only counts the shots that come,
## or tells the pilot what to do, leaves a gunner's own order standing (QA, 29 Dec: it
## was gone for 4 of 10 s). A ram, a saw, a warhead, a star always come first.
static func orders_seat(text: String, helm: bool) -> bool:
	if not text.begins_with("INCOMING ") or text.begins_with("INCOMING RAM"):
		return text != ""
	var second := text.get_slice("\n", 1) if "\n" in text else ""
	return helm and (second.begins_with("[") or second == "turn a shield to it")


func _at_now_orders() -> bool:
	var me := _my()
	if jump_plate != null and jump_plate.orders():
		return true
	return _incoming != null and orders_seat(_incoming.text, str(me.get("seat", "")) == "helm" and int(me.get("walk", 0)) == 0)


## NOW has an order for your seat (on foot its plate has none), or had one a second ago:
## INCOMING comes and goes with every volley, the line must not change with it.
func _one_order() -> bool:
	if _at_now_orders() and not Clarity.walking:
		_order_at = _plate_t
	return not Clarity.walking and _plate_t - _order_at < 1.0


## The owners' plate (capture_hud) has the notices' place.
func _take_stands() -> bool:
	return _cap_hud != null and Engine.get_process_frames() - int(_cap_hud.stands_frame) <= 1


var _notice_waits := false   # no place clear of the aim and of a Core's mark: hidden until there is

## A plate that says what kills you stands: at NOW, or on foot (walk_hud).
func _danger_now() -> bool:
	return _body_warn != null and _body_warn.now_words() != "" \
		or walk_hud != null and walk_hud.visible and (not walk_hud.air_drawn.is_empty() or walk_hud.run_drawn.has_area())


## Something is wrong aboard your own ship that somebody has to go and end. A part that
## stays broken is no alarm: hints would wait for good.
func _alarm_on() -> bool:
	var s = Clarity.me_ship
	return s != null and is_instance_valid(s) and s.alive and (not s.fires.is_empty() or not s.breaches.is_empty() or arena.boarders_aboard(s) > 0)


## "STRANGE SEED ARMED: in 16 s ...": the same seconds as the plate in its room.
## It goes when the seed is off, and where that plate stands.
const SEED_OFF := "STRANGE SEED: called off"

func _run_seed_line() -> void:
	var secs := Boarding.team_seed(arena, int(_my().get("team", -1)))
	var in_room: bool = walk_hud != null and walk_hud.visible and Clarity.walking and not walk_hud.seed_drawn.is_empty()
	# Never "called off" beside an armed one (vision, 24 Dec).
	if secs >= 0.0 or in_room:
		plates.waiting = plates.waiting.filter(func(w): return w.text != SEED_OFF)
		if plates.aside.get("text", "") == SEED_OFF:
			plates.aside = {}
		if plates.now.get("text", "") == SEED_OFF:
			plates.now.until = _plate_t
			_notice.modulate.a = 0.0
	if not str(plates.now.get("text", "")).begins_with("STRANGE SEED ARMED: "):
		return
	if secs < 0.0 or in_room:
		plates.now.until = _plate_t
		return
	var line := "STRANGE SEED ARMED: " + Boarding.SEED_LINE % maxi(1, ceili(secs))
	if line != plates.now.text:
		plates.now.text = line
		_notice.text = line


## A warning about your base or your Core stands only while it is true and
## something can still be done (vision, 28 Dec).
var _alarm_of := {}   # line -> ship id of the base or post it is about, 0 = not known here

var closing := Closing.new()

var vault_words := VaultWords.new()
var _vault_t := 0.0

## The vault that shuts, once per raid: to who aims at that Outpost or is inside it.
func _step_vault(delta: float) -> void:
	_vault_t -= delta
	if _vault_t > 0.0 or arena.get("galaxy") == null:
		return
	_vault_t = 0.5
	var line := vault_words.news(arena, Closing.mine(arena, _my()))
	if line != "":
		_show_notice(line)


func _step_closing(delta: float) -> void:
	if arena.get("galaxy") == null or in_lesson():
		return
	match closing.step(arena, Closing.mine(arena, _my()), delta):
		"new":   # once per meeting, the call with the line
			if closing.rings():
				Sfx.closing()
			_show_notice(closing.line)
			for e: Dictionary in [plates.now] + plates.waiting:
				if e.get("text", "") == closing.line and e.has("until"):
					e.until = _plate_t + Closing.STAY + 1.0   # it takes itself down
		"turn":
			if plates.turn(closing.was, closing.line):
				_stand_notice()
		"over":
			if plates.drop(closing.was):
				_notice.modulate.a = 0.0
	# INCOMING never moves and is never covered: this line goes for it.
	if closing.line != "" and _incoming_rect.has_area() and plates.now.get("text", "") == closing.line and _incoming_rect.grow(4.0).intersects(_notice.get_global_rect()):
		closing._end()
		plates.drop(closing.was)
		_notice.modulate.a = 0.0


var strange := StrangeWarn.new()
var _eaten_was := ""   # the plate of a ship that strange matter eats, "" = it is whole

## Your system turns to strange matter: the count, large, to everybody in it.
func _step_strange(delta: float) -> void:
	StrangeWarn.large = strange.line != "" and plates.now.get("text", "") == strange.line and _notice.visible
	if arena.get("galaxy") == null or in_lesson():
		return
	var s := StrangeWarn.mine(arena, _my())
	var rules = arena.get("match_rules")
	var base: Node = rules.home_base(int(_my().get("team", -1))) if rules != null and s != null else null
	match strange.step(arena, s, base != null and arena.same_system(base, s), Clarity.fight_now, plates.holds(strange.line), delta):
		"new":
			_show_notice(strange.line)
		"turn":
			if plates.turn(strange.was, strange.line):
				_stand_notice()
		"over":
			if plates.drop(strange.was):
				_notice.modulate.a = 0.0


func _step_alarms() -> void:
	var lines := ([plates.now] + plates.waiting).filter(func(e): return TopPlates.is_alarm(e.get("text", "")) or e.get("text", "").contains(TopPlates.SHIP_HIT + ": "))
	if lines.is_empty():
		_alarm_of.clear()
		return
	var rules = arena.get("match_rules")
	var team := int(_my().get("team", -1))
	var core: String = "" if rules == null else str(rules.cores_for(team).get(team, {}).get("state", ""))
	for e: Dictionary in lines:
		var text: String = e.text
		var over := false
		if text.begins_with("YOUR ") or text.contains(TopPlates.SHIP_HIT + ": "):
			var id := int(_alarm_of.get(text, 0))
			var hit: Node = arena.ships.get(id)
			over = id != 0 and (hit == null or not hit.alive or hit.team != team)
			if not over and hit != null and e != plates.now and text.contains(TopPlates.SHIP_HIT):   # it waits, and we fly on
				var cut := text.find(TopPlates.MORE.left(5))
				var fresh: String = text.get_slice(": ", 0) + ": " + arena.ship_place(hit, multiplayer.get_unique_id()) + ("" if cut < 0 else text.substr(cut))
				_alarm_of.erase(text)
				_alarm_of[fresh] = id
				e.text = fresh
				continue
		elif core != "" and not Closing.calls(text) and _plate_t - float(e.get("since", e.get("t0", _plate_t))) > ALARM_GRACE:
			over = core != "captured" if text.contains(TopPlates.CORE_HELD) else not core in ["carried", "on_foot"]
		if over and plates.drop(text):
			_notice.modulate.a = 0.0

const ALARM_GRACE := 1.5   # s: the news may come before the state it tells of


func _hit_one(text: String) -> int:
	var name := text.trim_prefix("YOUR ").get_slice(" UNDER ATTACK", 0)
	var team := int(_my().get("team", -1))
	if name == "OUTPOST":
		var base: Node = arena.match_rules.home_base(team) if arena.get("match_rules") != null else null
		return base.ship_id if base != null else 0
	for s: Node in arena.ships.values():
		if s.team == team and s.alive and (s.mark_name().to_upper() == name or text.begins_with(arena.ship_whose(s) + TopPlates.SHIP_HIT)):
			return s.ship_id
	return 0


func _step_notice(delta: float) -> void:
	_plate_t += delta
	_step_lone()
	if (_notice_waits or _show_help) and not plates.now.is_empty():   # its seconds wait with it
		plates.now.until += delta
	_run_seed_line()
	plates.hush = _danger_now()
	plates.tab = Clarity.informed
	plates.core_out = _core_out()
	plates.busy = _incoming != null and _incoming.text != ""
	plates.alarm = _alarm_on()
	var hint: bool = plates.now.get("rank", -1) == TopPlates.HINT
	var news: bool = plates.now.get("rank", -1) == TopPlates.NEWS
	if not plates.now.is_empty() and _notice.modulate.a <= 0.05:
		plates.now = {}   # somebody took it down (its reason is gone)
	if WreckWarn.active:
		var stood: bool = not plates.now.is_empty()
		plates.unsay_wreck(WreckWarn.ship.mark_title())
		if stood and plates.now.is_empty():
			_notice.modulate.a = 0.0   # at once: the order is the other one now
	_step_no_lock()
	_step_alarms()
	_step_closing(delta)
	_step_vault(delta)
	_hook_again()
	_step_strange(delta)
	_core_clock()
	plates.my_fight = Clarity.fight_now or Clarity.walk_fight
	if plates.step(_plate_t, Clarity.fight_seen, _take_stands()):
		if not plates.now.is_empty():
			_stand_notice()
		elif _take_stands() or (hint and (plates.busy or plates.hush or plates.alarm or Clarity.fight_now)) or (news and plates.tab):
			_notice.modulate.a = 0.0
	elif _fact_only != _one_order() and not plates.now.is_empty() and TopPlates.fact(plates.now.text) != plates.now.text:
		_stand_notice()
	if plates.now.is_empty():
		# While a star's count runs a plate stands whole or is gone: half faded, the
		# system's name lay over the star's rim (vision, 29 Dec).
		_notice.modulate.a = 0.0 if _body_warn != null and _body_warn.star_counts() else move_toward(_notice.modulate.a, 0.0, delta / NEWS_LEAVES)
	if plates.clock_stands():
		if _core_said != str(plates.clock.text):
			_core_said = plates.clock.text
			_stand_notice()
		_notice.queue_redraw()
		if _notice.is_visible_in_tree() and _notice.modulate.a > 0.5:
			CoreWords.shown = int(plates.clock.t)
			CoreWords.shown_frame = Engine.get_process_frames()
	elif _core_said != "":
		_core_said = ""
		_notice.queue_redraw()
	_boarder_watch(delta)
	_near_end()
	RefusedShot.watch(arena.ships.get(int(_my().get("ship", 0))), str(_my().get("seat", "")))
	var mine = arena.ships.get(int(_my().get("ship", 0)))
	RefusedShot.watch_hold(mine != null and str(_my().get("seat", "")) == "control" and _cutting and cut_held(), mine != null and _pilot_hud._hold_full(mine))
	_lay_answer()


## "THEIR HOOK IS OFF" goes when one holds you again, "YOUR HOOK IS OFF" when yours
## does: it stood beside HOOKED BY WASP (29 Dec).
func _hook_again() -> void:
	for e: Dictionary in [plates.now] + plates.waiting:
		var text := str(e.get("text", ""))
		# (A guest hears the words a moment before the line itself is gone.)
		if not text.contains(" HOOK IS OFF") or _plate_t - float(e.get("since", e.get("t0", _plate_t))) < 0.7:
			continue
		var s: Node = arena.ships.get(int(_my().get("ship", 0)) if int(_my().get("ship", 0)) != 0 else int(_my().get("walk", 0)))
		if s == null:
			return
		var held: bool = s.hook_on != "" if text.begins_with("YOUR") else arena.ships.values().any(func(o: Node) -> bool: return o != s and o.alive and o.hook_on != "" and ShipSystems.hook_target(o, arena) == s)
		if held and plates.drop(text):
			_notice.modulate.a = 0.0


## s in which news goes. Over a second it was a pale line on a pale moon that
## nobody could read (vision, 28 Dec).
const NEWS_LEAVES := 0.2
var _core_said := ""

## A Core you know of is out of its vault.
func _core_out() -> bool:
	var rules = arena.get("match_rules")
	if rules == null or rules.winner != -2 or in_lesson() or _my().is_empty():
		return false
	return rules.cores_for(int(_my().get("team", -1))).values().any(func(c): return str(c.state) in ["dropped", "carried", "captured", "on_foot"])


## The last seconds of a Core of yours or one you hold run on the big plate.
func _core_clock() -> void:
	var rules = arena.get("match_rules")
	if rules == null or rules.winner != -2 or in_lesson() or _my().is_empty() or Clarity.map_open:
		plates.clock = {}
		return
	var team := eyes()
	plates.clock = {} if watching != null and watching.reading() else CoreWords.last_seconds(rules.cores_for(team), rules.out, team, watching != null and watching.on())


## One place for it, seated or on foot, in a fight or at your base: top centre
## (vision, 25 Dec). False when a panel stands there: then where notices find room.
func _lay_core_clock() -> bool:
	var vs := get_viewport().get_visible_rect().size
	var font := _notice.get_theme_font("font")
	var fs := 28 if vs.y >= 800.0 else 22   # on foot it ends before the lines at the right
	var words := str(plates.clock.text)
	var w: float = ceilf(font.get_string_size(words.left(words.rfind(" ")) + " 60", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x) + 24.0   # one width: it does not twitch
	var top := 40.0 if not watching.on() else watching.plate.end.y + 8.0   # beside the store bar, not under it
	var box := Rect2((vs.x - w) * 0.5, top, w, font.get_height(fs) + 21.0)
	var blocks: Array = _stands_blocks() + ([Clarity.top_plate] if Engine.get_process_frames() - Clarity.top_plate_frame <= 2 else [])
	for b: Rect2 in blocks:   # a store bar a little too long pushes it a hand's breadth
		if b.intersects(box) and b.position.x < box.position.x and b.end.x + 8.0 - (vs.x - w) * 0.5 < 48.0:
			box.position.x = maxf(box.position.x, b.end.x + 8.0)
	if blocks.any(func(b: Rect2) -> bool: return b.has_area() and b.intersects(box)):
		return false
	_notice.visible = not Clarity.map_open and not _show_help
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.add_theme_font_size_override("font_size", fs)
	_notice.add_theme_color_override("font_color", Color.WHITE)
	_notice.add_theme_stylebox_override("normal", _notice_plate)
	_notice.autowrap_mode = TextServer.AUTOWRAP_OFF
	_notice.offset_left = box.position.x
	_notice.offset_right = box.end.x - vs.x
	_notice.offset_top = top
	_notice.offset_bottom = top
	if _notice.visible:
		Clarity.notice_rect = box
		Clarity.notice_frame = Engine.get_process_frames()
		Clarity.stands_rect = box
		Clarity.stands_frame = Clarity.notice_frame
	return true


## How much is left, without reading: a bar along the plate's foot that empties
## to its middle, a pale one on a dark track.
func _draw_core_bar() -> void:
	if not plates.clock_stands() or _notice.text == "":
		return
	var part := clampf(float(plates.clock.left) / float(plates.clock.of), 0.0, 1.0)
	var track := Rect2(0.0, _notice.size.y + 1.0, _notice.size.x, 8.0)
	_notice.draw_rect(track, Color(0.02, 0.03, 0.06, 0.95))
	var w := (track.size.x - 4.0) * part
	_notice.draw_rect(Rect2(track.get_center() - Vector2(w * 0.5, 2.5), Vector2(w, 5.0)), Color.WHITE)
	_notice.draw_rect(track, Clarity.glow(int(plates.clock.t)), false, 1.5)


## Your ship is near its end (NearEnd): said once at each step. What ends it
## sooner goes first (vision, 24 Dec); no air does not.
var near_end := NearEnd.new()
var _window_ring: Control
var window_ringed := -1   # guard: the part ringed in the picture of your ship on foot


## Another plate has an order that comes first: a boarder shoots at you, you are
## dying where you sit, or a ram is on its way.
func _worse_order() -> bool:
	return way_out_first or walk_hud != null and (walk_hud.shot_now() or walk_hud.dying_now()) \
		or _at_now_orders() and ("break sideways" in _incoming.text or "turn away" in _incoming.text)


func _draw_window_ring() -> void:
	window_ringed = -1
	if PodSight.on:
		var mid := _window_ring.size * 0.5
		_window_ring.draw_arc(mid, 9.0, 0.0, TAU, 24, Color(0, 0, 0, 0.8), 4.0)
		_window_ring.draw_arc(mid, 9.0, 0.0, TAU, 24, Color.WHITE, 1.5)
		if _pod_hold > 0.0:   # fire it anyway: how long the key is held
			_window_ring.draw_arc(mid, 26.0, 0.0, TAU, 40, Color(0, 0, 0, 0.8), 9.0, true)
			_window_ring.draw_arc(mid, 26.0, -PI / 2.0, -PI / 2.0 + TAU * minf(1.0, _pod_hold / PodSight.HOLD), 40, PodSight.BAD, 5.0, true)
		PodSight.draw(_window_ring, _window_cam, _window_ring.size)
		return
	var s: Node = arena.ships.get(int(_my().get("walk", 0)))
	var e := NearEnd.shown(s)
	if not _window.visible or int(e.get("part", -1)) < 0:
		return
	var at: Vector3 = s.global_transform * s.cell_pos(e.part)
	if _window_cam.is_position_behind(at):
		return
	var p := _window_cam.unproject_position(at)
	if Rect2(Vector2.ZERO, _window_ring.size).has_point(p):
		window_ringed = e.part
		NearEnd.ring(_window_ring, p, 13.0, e, Vector2(-1, -1))

## Dead and waiting: how your ship stands decides where you wake. The fact, white, no
## order and no sound (vision, 29 Dec).
func _near_end_waits(s: Node) -> void:
	plates.waiting = plates.waiting.filter(func(w): return not NearEnd.is_line(w.text))
	var e := NearEnd.of(s) if ShipSystems.in_fight(s, arena) else {}
	plates.standing = NearEnd.line(e) if not e.is_empty() else ""
	plates.standing_red = false
	if NearEnd.is_line(str(plates.now.get("text", ""))) and plates.now.text != plates.standing:
		if plates.standing == "":
			plates.now = {}
			_notice.modulate.a = 0.0
		else:
			plates.now.text = plates.standing
			_stand_notice()


func _near_end() -> void:
	var me := _my()
	var id := int(me.get("ship", 0))
	var s: Node = arena.ships.get(id if id != 0 else int(me.get("walk", 0)))
	NearEnd.ordering = false
	plates.standing = ""
	var waits := waits_at()
	if waits != null:
		_near_end_waits(waits)
		return
	# With a saw in the hull only its plate speaks (QA round 95: tear free above,
	# turn away below).
	var sawn: bool = s != null and not Saws.on_us(s, arena).is_empty()
	var eaten := StrangeWarn.bitten(arena, StrangeWarn.mine(arena, me)) if not in_lesson() else ""
	if eaten != "" and eaten.left(9) != _eaten_was.left(9):   # the count begins, then the bite
		Sfx.alert("alert_end")
	_eaten_was = eaten
	var gone: bool = eaten != "" or sawn or s == null or s.team != me.get("team", -1) or float(me.get("dead", 0.0)) > 0.0
	var seat := str(me.get("seat", ""))
	var shooter: Node = arena.ships.get(_fx.last_shooter) if _fx and Clarity.fight_now and seat == "helm" else null
	if shooter != null and not shooter.alive:
		shooter = null
	var e := {} if gone else NearEnd.of(s)
	var order := ""
	if not gone and Clarity.fight_now:
		order = _end_order(s, seat, e, shooter)
		if e.is_empty():   # sooner in a fight, but only to a seat that can do something about it (vision, 29 Dec)
			e = NearEnd.early(s) if order != "" and not order.ends_with(NearEnd.MENDS) else {}
			if not e.is_empty():
				NearEnd.early_ship = s.ship_id
				NearEnd.early_frame = Engine.get_process_frames()
	# Mended, dead, or another part is nearer: the line goes with what it said.
	plates.waiting = plates.waiting.filter(func(w): return not NearEnd.is_line(w.text) or NearEnd.holds(w.text, e))
	if NearEnd.is_line(_notice.text) and not NearEnd.holds(_notice.text, e):
		if NearEnd.is_line(str(plates.now.get("text", ""))):
			plates.now = {}
		_notice.modulate.a = 0.0
	elif NearEnd.is_line(str(plates.now.get("text", ""))) and (gone or not NearEnd.holds(plates.now.text, NearEnd.of(s))):
		plates.now = {}   # mended or lost in the frame before it came up: there is no share to run along (29 Dec)
	elif NearEnd.is_line(str(plates.now.get("text", ""))):
		# The share runs along, the same as in the ship bar's row.
		var live: String = "%s %s" % [e.word, NearEnd.share(e)] + plates.now.text.substr(plates.now.text.find(":"))
		if _worse_order():   # only one order on the screen, the one that saves you sooner
			live = live.get_slice("\n", 0)
		else:   # its order comes and goes as it is true; once it only stands, one at NOW goes before it
			live = live.get_slice("\n", 0) + ("" if order == "" or plates.now.has("rest") and _one_order() and not order.ends_with(NearEnd.MENDS) else "\n" + order)
		if live != plates.now.text:
			plates.now.text = live
			_stand_notice()
		NearEnd.ordering = live.contains(NearEnd.TURN) and not plates.now.has("rest")
	if _window_ring != null:
		_window_ring.queue_redraw()
	if eaten != "":   # it stands as long as it is true, in a fight or not
		plates.standing = eaten
		plates.standing_red = true
		if plates.now.has("rest") and plates.now.text != eaten:   # a friend came near, or left
			plates.now.text = eaten
			_stand_notice()
	if gone:
		return
	if Clarity.fight_now or Clarity.walk_fight:
		plates.standing = near_end.standing(s, e, "" if _worse_order() or _one_order() and not order.ends_with(NearEnd.MENDS) else order)   # a friend at it is no order
		plates.standing_red = plates.standing != "" and NearEnd.red(e)
	var sooner: bool = WarheadWarn.active or (_body_warn != null and _body_warn.now_words() != "") \
		or str(plates.now.get("text", "")).begins_with("STRANGE SEED ARMED")
	var line := near_end.tell(s, e, "" if _worse_order() else order, sooner)
	if line != "":
		_show_notice(line)
		if not NearEnd.in_hand(line) and (e.kind != "heart" or not NearEnd.red(e)):   # a reactor that far down rings by itself (arena._ship_alerts)
			Sfx.alert("alert_end")


const ORDER_LOOK := 0.5   # s between two looks: a turn must not flicker with every metre
var _end_said := [-1.0, -1, ""]   # [when, part, order]

## What my seat can do about the part that ends the ship next, or will soon.
func _end_order(s: Node, seat: String, e: Dictionary, shooter: Node) -> String:
	var about := e if not e.is_empty() else NearEnd.early(s)
	var part := int(about.get("part", -1)) + (1000 if e.is_empty() else 0)   # another step, another look
	if part != int(_end_said[1]) or absf(_plate_t - float(_end_said[0])) > ORDER_LOOK:
		_end_said = [_plate_t, part, NearEnd.order_for(arena, s, multiplayer.get_unique_id(), seat, about, shooter)]
	return _end_said[2]


## "No enemy in sight" goes the moment one is: in fog a ship that closes in is
## upon you while the line still stands (QA round 58: Dart 135 m under it).
var _no_lock := ""

func _step_no_lock() -> void:
	if _no_lock == "":
		return
	var ship = arena.ships.get(_my().get("ship", 0))
	if not plates.holds(_no_lock):
		_no_lock = ""
	elif ship != null and _pilot_pick(ship) != 0:
		if plates.drop(_no_lock):
			_notice.modulate.a = 0.0
		_no_lock = ""


## An answer to a key while something worse has the top: at the bottom, right
## over the key row, in the first free place upward.
var _answer: Control
var answer_rect := Rect2()   # guard: where it stands, empty = none

func _lay_answer() -> void:
	var was := answer_rect
	answer_rect = Rect2()
	if _answer == null:
		_answer = Control.new()
		_answer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_answer.draw.connect(_draw_answer)
		_notice.get_parent().add_child(_answer)
	_answer.visible = not plates.aside.is_empty() and not Clarity.map_open
	if not _answer.visible:
		return
	var vs := get_viewport().get_visible_rect().size
	var sz := Vector2(cap_line_w(_notice.get_theme_font("font"), Keybinds.fmt(plates.aside.text), 17) + 24.0, 30.0)
	# Near the key row in the middle, then beside it at the right, then higher.
	var mid := (vs.x - sz.x) * 0.5
	for way: Array in [[mid, 0.82], [vs.x - 16.0 - sz.x, 0.74], [mid, 0.45], [vs.x - 16.0 - sz.x, 0.35]]:
		var y := vs.y - 44.0 - sz.y
		while y > vs.y * float(way[1]) and not answer_rect.has_area():
			var r := Rect2(Vector2(way[0], y), sz)
			if not Clarity.under_hud_but(r.grow(3.0), was) and not Clarity.own_ship_now().intersects(r):
				answer_rect = r
			y -= 4.0
	if not answer_rect.has_area():
		answer_rect = Rect2(Vector2((vs.x - sz.x) * 0.5, vs.y * 0.6), sz)
	Clarity.add_block(answer_rect)
	_answer.position = answer_rect.position
	_answer.size = sz
	_answer.queue_redraw()


func _draw_answer() -> void:
	if plates.aside.is_empty():
		return
	# News of a lost ship answers no key: bare, for a frame looks like something to click (vision, 29 Dec).
	_answer.draw_style_box(_notice_plate if plates.aside.has("bare") else _incoming_plate, Rect2(Vector2.ZERO, _answer.size))
	draw_caps(_answer, _notice.get_theme_font("font"), Vector2(12.0, 21.0), Keybinds.fmt(plates.aside.text), 17, Color.WHITE)


## Each room a boarder reaches is said once (vision, 24 Dec), as far as you may
## know it (PeopleSeen); breaking your bridge always. While one is in the room
## where you are, or breaks the bridge, the plate stays.
var _board_rooms := {}    # peer -> [room said last, room now, s in it]
var _board_breaks := {}   # peer -> true while it breaks the bridge
var _broke_at := -INF     # when one last did
var _shot_cut := 0        # the shooter whose room plate went for its own line

var stays_on := StaysOn.new()

var seat_first := SeatFirst.new()

func _boarder_watch(delta: float) -> void:
	var me := _my()
	var chose := stays_on.answer(arena.ships.get(me.get("ship", 0)), str(me.get("seat", "")))
	if chose != "":
		_show_notice(chose)
	var s = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	var pays := seat_first.news(s if s != null and s.team == int(me.get("team", -1)) else null, str(me.get("seat", "")))
	if pays != "":
		_show_notice(pays)
	if not seat_first.gone_dark.is_empty():   # a friend sat down, and the pilot's shield is gone for it
		SelfSound.wind_down(arena, s, seat_first.gone_dark)
	if s == null or not s.alive or s.team != int(me.get("team", -1)) or float(me.get("dead", 0.0)) > 0.0:
		_board_rooms.clear()
		_board_breaks.clear()
		return
	var mine: Vector3i = Interior.tile_of(_walk_pos) if int(me.get("walk", 0)) != 0 else Interior.seat_tile(s, str(me.get("seat", "")))
	var part := func(t: Vector3i) -> int: return int(Interior.tiles(s).get(t, [-1])[0])
	for p in _board_rooms.keys():
		if not arena.crew.has(p) or int(arena.crew[p].get("walk", 0)) != s.ship_id or float(arena.crew[p].get("dead", 0.0)) > 0.0:
			_board_rooms.erase(p)
			_board_breaks.erase(p)
	var up: String = plates.now.get("text", "")
	if _board_rooms.is_empty() and _plate_t - float(plates.now.get("since", 0.0)) > 1.0 and (up.begins_with(TopPlates.ROOMS) or up.begins_with("BOARDER BREAKING")):
		plates.now = {}   # the last one is dead or gone
	elif up.begins_with("BOARDER BREAKING") and _plate_t - maxf(_broke_at, float(plates.now.get("since", 0.0))) > 1.0:
		plates.now = {}   # he has left off: the cockpit is not being broken any more
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team == s.team or int(c.get("walk", 0)) != s.ship_id or float(c.get("dead", 0.0)) > 0.0 or not arena.avatar_pos.has(p):
			continue
		var at: Vector3 = arena.avatar_pos[p][1]
		var room := Interior.alarm_room(s, Interior.tile_of(at))
		var here: int = part.call(Interior.tile_of(at))
		var breaks: bool = here == Hulk.brain(s) and here >= 0 and not arena.avatar_job(p).is_empty() and not c.has("capture")
		if breaks:
			if not _board_breaks.has(p):
				_show_notice("BOARDER BREAKING THE %s" % room)
			plates.hold(_plate_t)
		if breaks:
			_broke_at = _plate_t
			_board_breaks[p] = true
		else:
			_board_breaks.erase(p)
		var known: Array = _board_rooms.get_or_add(p, ["", "", 0.0])
		if room == "":
			continue
		if here == part.call(mine) and here >= 0:
			plates.hold(_plate_t)
		known[2] = known[2] + delta if known[1] == room else 0.0
		known[1] = room
		# Half a second in it: running through a doorway is no news. A corridor
		# leads somewhere, the room it leads to is said.
		if known[0] != room and known[2] >= 0.5 and room != "CORRIDOR" and p != arena.shooter_on_you():
			known[0] = room
			var words := "BOARDERS IN THE %s" % room
			if not breaks and not (plates.now.get("rank", -1) == TopPlates.BOARD and str(plates.now.text).contains(room)):
				_show_notice(words)
	# The plate names the room where they are, as the ship bar's chip does: one
	# that ran on takes the plate along, with the seconds it has left. The one who
	# shoots at you has a line of its own: this one names where the others are, and
	# goes if there are none (vision, 25 Dec).
	var shooter: int = arena.shooter_on_you()
	if shooter == 0 and _shot_cut != 0:
		if _board_rooms.has(_shot_cut):
			_board_rooms[_shot_cut][0] = ""   # it lives and shoots no more: its room is told again
		_shot_cut = 0
	if str(plates.now.get("text", "")).begins_with(TopPlates.ROOMS):
		var others: Array = _board_rooms.keys().filter(func(p): return p != shooter)
		if shooter != 0 and others.is_empty():
			plates.now = {}
			_shot_cut = shooter
		var live: Array = others.map(func(p): return boarder_room(s, p))
		live.erase("")
		if not plates.now.is_empty() and not live.is_empty() and not _plate_room() in live:
			plates.now.text = TopPlates.ROOMS + live[0]
			_stand_notice()


	if not plates.now.is_empty() and _fight_tail() != _fight_said:
		_stand_notice()


## Boarders, and nobody aboard but the pilot can meet them: the plate says so
## (vision, 24 Dec). It names what the empty seat costs, the rule's own seconds.
var _fight_said := ""

func _fight_tail() -> String:
	var up: String = plates.now.get("text", "")
	if not up.begins_with(TopPlates.ROOMS) and not up.begins_with("BOARDER BREAKING"):
		return ""
	var s = arena.ships.get(int(_my().get("ship", 0)))
	if s == null or str(_my().get("seat", "")) != "helm" or not Defs.CP_HOLD_WHEN_HELM_EMPTY or not alone_aboard(s):
		return ""
	return "\n[{man}] stand up and fight: " + _flies_on(s)


## What the empty seat costs: named only if something really goes off.
static func _flies_on(s: Node) -> String:
	var off := HelmLines.off_then(s)
	if off.is_empty():
		return "the autopilot flies on"
	var words := HelmLines.parts(s, off).to_lower()
	return "%s stay%s on for %d s" % [words, "s" if off.size() == 1 else "", roundi(Defs.CP_HOLD_SECONDS)]


## No crew, no gun bot and no watch drone here that could meet a boarder.
func alone_aboard(s: Node) -> bool:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if p != multiplayer.get_unique_id() and c.team == s.team and s.ship_id in [int(c.get("ship", 0)), int(c.get("walk", 0))] and float(c.get("dead", 0.0)) <= 0.0:
			return false
	return not arena.drone_seats(s).any(func(q): return str(q).begins_with("gun")) and preload("res://scripts/interior/bay_drones.gd").guards(s) == 0


func _plate_room() -> String:
	var up: String = plates.now.get("text", "")
	return up.trim_prefix(TopPlates.ROOMS).get_slice(":", 0) if up.begins_with(TopPlates.ROOMS) else ""


## Where a boarder of your ship is: the true room, seen or not (vision, 24 Dec).
## The one place the alarm, the take plate and the ship bar's chip ask.
func boarder_room(s: Node, p: int) -> String:
	return Interior.alarm_room(s, Interior.tile_of(arena.avatar_pos[p][1])) if arena.avatar_pos.has(p) else ""


## The room where you sit or stand is this part of the ship.
func in_part(s: Node, part: int) -> bool:
	var me := _my()
	if part < 0 or s.ship_id != int(me.get("ship", 0)) and s.ship_id != int(me.get("walk", 0)):
		return false
	var at: Vector3i = Interior.tile_of(_walk_pos) if int(me.get("walk", 0)) != 0 else Interior.seat_tile(s, str(me.get("seat", "")))
	return part in Interior.tiles(s).get(at, [])


## In a fight the notice has one place that never moves (vision, 24 Dec): over
## INCOMING, between what stands left and right of it. False = no room there.
var _ring_there := Rect2()   # the aim ring in the notice's band, and till when it counts
var _ring_until := -1.0
var _ring_right := false
func _lay_stands() -> bool:
	var vs := get_viewport().get_visible_rect().size
	var top := TopPlates.STANDS_Y
	var blocks := _stands_blocks()
	# Nose far up: the ring where your guns fire stands in this band. Beside it then, and
	# for a moment longer, so that the words do not swing with it.
	if Clarity.nose_now().intersects(Rect2(0.0, top - 6.0, vs.x, TopPlates.STANDS_END - top + 6.0)):
		_ring_there = Clarity.nose_now()
		if _plate_t >= _ring_until:   # the roomier side, and it stays there
			var room := stands_span(vs, blocks)
			_ring_right = room.y - _ring_there.end.x > _ring_there.position.x - room.x
		_ring_until = _plate_t + 1.0
	if _plate_t < _ring_until:
		blocks.append(Rect2(0.0, 0.0, _ring_there.end.x, 200.0) if _ring_right else Rect2(_ring_there.position.x, 0.0, vs.x, 200.0))
	var span := stands_span(vs, blocks)
	var words := _notice.text
	if span.y - span.x < 200.0:
		# With Tab the store, its lines and the grown target window leave no room
		# there: beside the store at the very top, never on them.
		top = 8.0
		span = stands_span(vs, _stands_blocks(), top)
		if span.y - span.x < 200.0:
			return false
	var board := _board_plate()
	var extra := 48.0 if board else 20.0
	var font := _notice.get_theme_font("font")
	var fs := 20
	var widest := func(size: int) -> float:   # of its longest line: a plate of two lines is no wider than that
		return Array(words.split("\n")).map(func(l): return font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x).max() + extra
	var w: float = widest.call(fs)
	while w > span.y - span.x and fs > 17:
		fs -= 1
		w = widest.call(fs)
	if w > span.y - span.x:
		# On two lines, about even; a very long one in smaller type.
		w = minf(maxf(w * 0.56, 260.0), span.y - span.x)
		while fs > 13 and font.get_multiline_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, w - extra, fs).y > TopPlates.STANDS_END - TopPlates.STANDS_Y - 12.0:
			if w < span.y - span.x:
				w = minf(w + 40.0, span.y - span.x)
			else:
				fs -= 1
	var lo := clampf((vs.x - w) * 0.5, span.x, span.y - w)
	_notice.visible = not Clarity.map_open and not _show_help
	_notice.add_theme_font_size_override("font_size", fs)
	_notice.add_theme_stylebox_override("normal", _notice_none if words == "" else _notice_board if board else _notice_plate)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.offset_left = lo
	_notice.offset_right = lo + w - vs.x
	_notice.offset_top = top
	_notice.offset_bottom = top
	if words != "" and _notice.visible and _notice.modulate.a > 0.05:
		var h: float = font.get_multiline_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, w - extra, fs).y + 12.0
		Clarity.notice_rect = Rect2(lo, top, w, h)
		Clarity.notice_frame = Engine.get_process_frames()
		Clarity.stands_rect = Clarity.notice_rect
		Clarity.stands_frame = Clarity.notice_frame
	return true


var _notice_board_was := false

## Is the notice a warning (boarders, a nearly lost ship, your base or Core): the
## amber plate, its words in white right of the sign, so that it is the stronger
## one in grey too (vision, 28 Dec)?
func _board_plate() -> bool:
	if not plates.now.is_empty():
		_notice_board_was = plates.now.rank == TopPlates.BOARD or NearEnd.is_line(plates.now.text) and not NearEnd.in_hand(plates.now.text) and waits_at() == null or StrangeWarn.amber(plates.now.text) or TopPlates.is_alarm(plates.now.text)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _notice_board_was else HORIZONTAL_ALIGNMENT_CENTER
	return _notice_board_was


var _body_warn: Control


func _stands_blocks() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for c in [own_panel, ship_bar, supply_bars, _tgt_panel, _globe, _target_view, _hud]:
		if c != null and is_instance_valid(c) and c.is_visible_in_tree() and c.modulate.a > 0.05 and (c != _hud or _hud.text.strip_edges() != ""):
			out.append(c.get_global_rect())
	out.append_array(Clarity.card_windows)
	out.append(Clarity.card_rect())
	out.append(Net.quiet_rect())
	if Engine.get_process_frames() - Clarity.store_frame <= 2:   # at your base, and with Tab
		out.append(Clarity.store_plate)
	if Engine.get_process_frames() - Clarity.tab_info_frame <= 2:
		out.append(Clarity.tab_info_rect)
	if Engine.get_process_frames() - Clarity.core_line_frame <= 2:
		out.append(Clarity.core_line_rect)
	return out


## [left, right] free around the middle of the screen in the band of STANDS.
static func stands_span(vs: Vector2, blocks: Array[Rect2], top := TopPlates.STANDS_Y) -> Vector2:
	var span := Vector2(16.0, vs.x - 16.0)
	var band := Rect2(0.0, top, vs.x, TopPlates.STANDS_END - TopPlates.STANDS_Y)
	for b in blocks:
		if b.has_area() and b.intersects(band):
			if b.get_center().x < vs.x * 0.5:
				span.x = maxf(span.x, b.end.x + 10.0)
			else:
				span.y = minf(span.y, b.position.x - 10.0)
	return span


## Every star on screen with a gap round it; not one that fills the view.
func _star_edges(vs: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var g = arena.get("galaxy") if arena else null
	var cam: Camera3D = _split._cams[0] if _split_on() else get_viewport().get_camera_3d()
	if g == null or cam == null:
		return out
	for d: Rect2 in g._star_discs(cam, _split if _split_on() else null):
		if d.size.x < vs.x * 0.35 and d.intersects(Rect2(Vector2.ZERO, vs)):
			out.append(d.grow(d.size.x * 0.12 + 8.0))
	return out


var _news_text := ""   # the line whose place is settled, and the stars it keeps off
var _news_stars: Array[Rect2] = []

## The row of the big notice in peace: under the row of the YOU plate, also while that
## one is empty, so that the line never steps up as it goes (vision, 29 Dec). On foot
## there is no such plate.
static func news_row(h: float) -> float:
	var top := maxf(40.0, Clarity.top_reserved + 16.0)
	return top if Clarity.walking else maxf(top, Clarity.you_row(h).y + 10.0)


var _news_box := Rect2()   # where the line stands (left, top, width): it keeps that while it is free
var _news_box_of := ""

## Where the big notice stands, and its dark plate: every frame, and as soon as
## one is said (its first frame had no plate, vision 24 Dec).
func _lay_notice() -> void:
	_notice_waits = false
	if plates.clock_stands() and _lay_core_clock():
		return
	if Clarity.fight_now and _lay_stands():
		return
	# Clear of the store bar, and of a card in the top band. A card that was
	# dropped lower (tutorial) does not pull notices down onto the
	# crosshair (QA r6).
	var nc := Clarity.card_rect()
	_notice.offset_top = news_row(get_viewport().get_visible_rect().size.y)
	if nc.size.x > 0.0 and nc.position.y < 150.0:
		_notice.offset_top = maxf(_notice.offset_top, nc.end.y + 10.0)
	var nvs := get_viewport().get_visible_rect().size
	var nfs := 26 if nvs.y >= 800.0 else 20
	# Kept in the free span between the panels in its band (supply strip,
	# globe, target cards); long notices wrap there. A span too narrow to read
	# (960 px wide, split view: it was one word wide, art r10) gets a
	# readable width and a dark plate, smaller type, over the panels' edges.
	# add_block marks count too (walk HUD header top left: the notice printed
	# over "BOARDING ..." there, vision r4). A band too narrow between them
	# drops below the blocks in it once before it squeezes.
	var nblocks: Array[Rect2] = []
	nblocks.append_array(Clarity.hud_blocks)
	nblocks.append_array(Clarity.card_windows)
	nblocks.append_array(Clarity.extra_blocks())
	var sights := Clarity.sights()
	var lo := 16.0
	var hi := nvs.x - 16.0
	# The gun seat's target window too (QA r11: a long notice ran out over
	# it and covered "YOU 141 m").
	if _target_view and is_instance_valid(_target_view) and _target_view.is_visible_in_tree() and _target_view.modulate.a > 0.05:
		nblocks.append(_target_view.get_global_rect())
	# The on-foot title plate (QA r13: "_COUTING: Survey ..." ran under the
	# INSIDE title and the AIR bar).
	if Engine.get_process_frames() - Clarity.top_plate_frame <= 2 and Clarity.top_plate.size.x > 0.0:
		nblocks.append(Clarity.top_plate)
	# As high as its words need in the width that is free, not three lines
	# always: the gun's T row right below one line pushed the notice down onto
	# the crosshair (guard, 24 Dec).
	var nfont := _notice.get_theme_font("font")
	var line_h := nfont.get_height(nfs)
	var board := _board_plate()
	var extra := 48.0 if board else 20.0
	var words_w: float = _notice_width(nfont, nfs) + extra
	if _notice.text == "":   # none now: where the next would stand
		words_w = 560.0
	# Never wider than its words: a short one lay on the target window.
	var need := minf(minf(560.0, words_w), nvs.x - 40.0)
	nblocks = nblocks.filter(func(b: Rect2) -> bool: return b.size.x < nvs.x * 0.6 and b != _notice_block and not b in Clarity.side_notices)
	# First where it always is, then right under what stands there, never as low
	# as the middle of the view.
	var tops: Array[float] = [_notice.offset_top]
	for b: Rect2 in nblocks:
		if b.end.y + 10.0 > _notice.offset_top and b.end.y + 10.0 + line_h < nvs.y * 0.34:
			tops.append(b.end.y + 10.0)
	for b: Rect2 in sights:
		if b.end.y + 10.0 > _notice.offset_top and b.end.y < nvs.y * 0.25:   # a ring near the top edge: under it
			tops.append(b.end.y + 10.0)
	# The Tab lines and the Core's: blocks like the rest, so that under them the
	# width is measured anew (24 Dec: it ran out over the big target picture).
	for info: Array in [[Clarity.tab_info_rect, Clarity.tab_info_frame], [Clarity.core_line_rect, Clarity.core_line_frame]]:
		if Engine.get_process_frames() - int(info[1]) <= 2 and info[0].size.x > 0.0 and info[0].end.y < nvs.y * 0.5:
			nblocks.append(info[0].grow(4.0))
			if info[0].end.y + 8.0 > _notice.offset_top:
				tops.append(info[0].end.y + 8.0)
	var held: bool = _notice.text != "" and _news_box_of == _notice.text and _news_box.position.y >= _notice.offset_top
	if held:
		tops.append(_news_box.position.y)
	tops.sort()
	var measure := func(blocks: Array[Rect2]) -> Array: return tops.map(func(top: float) -> Vector2: return notice_span(top, line_h, words_w, nvs.x, blocks, sights))
	var fits := func(all: Array) -> int:
		for k in all.size():
			if all[k].y - all[k].x >= need:
				return k
		return -1
	# A gap to the star's bright edge (vision, 29 Dec: "Ranger printed ..." touched it),
	# where one line still has room. Settled once for each line: with the star in the
	# middle the news went over the globe, and hopped from side to side (29 Dec).
	if _notice.text != _news_text:
		_news_text = _notice.text
		_news_stars.clear()
		if _news_text != "":
			_news_stars.append_array(_star_edges(nvs))
	var spans: Array = measure.call(nblocks + _news_stars)
	var best: int = fits.call(spans)
	if best < 0 and not _news_stars.is_empty():
		_news_stars.clear()
		spans = measure.call(nblocks)
		best = fits.call(spans)
	nblocks.append_array(_news_stars)
	if held and best >= 0:   # what pushed it down has gone: it stays until it leaves (vision, 29 Dec)
		var was := tops.find(_news_box.position.y)
		if spans[was].y - spans[was].x >= need:
			best = was
	if best < 0:   # nowhere on one line: the first place wide enough to wrap in
		for k in tops.size():
			if best < 0 and spans[k].y - spans[k].x >= minf(need, 260.0):
				best = k
	if best >= 0 and _notice.text == "" and not Clarity.walking and not Clarity.map_open:
		var mid0 := clampf(nvs.x * 0.5, spans[best].x + need * 0.5, spans[best].y - need * 0.5)
		Clarity.news_home = Rect2(mid0 - need * 0.5 - 12.0, tops[best] - 6.0, need + 24.0, line_h + 22.0)
	if not Clarity.fight_now and not Clarity.walking and not Clarity.map_open:
		Clarity.news_home_frame = Engine.get_process_frames()   # while one stands its place stays the same
	var plate := false
	if best >= 0:
		_notice.offset_top = tops[best]
		lo = spans[best].x
		hi = spans[best].y
	else:
		var mid := clampf((spans[0].x + spans[0].y) * 0.5, 20.0 + need * 0.5, nvs.x - 20.0 - need * 0.5)
		lo = mid - need * 0.5
		hi = mid + need * 0.5
		nfs = 17
		plate = true
	# Every notice sits on a dark plate cut to its text (a white line over a
	# white-hot star or a lit hull could not be read; first-timer audit).
	if _notice.text != "":
		var tw: float = _notice_width(nfont, nfs) + extra
		if tw > hi - lo and tw - extra < 2.0 * (hi - lo - extra):   # two lines of about the same length, no last word alone
			tw = maxf(tw - extra, 0.0) * 0.58 + extra
		if tw < hi - lo:
			var c := clampf(nvs.x * 0.5, lo + tw * 0.5, hi - tw * 0.5)   # under the YOU plate or whose eyes these are, not beside it (QA, 28 Dec)
			if held and best >= 0 and tops[best] == _news_box.position.y and absf(_news_box.size.x - tw) < 1.0 and _news_box.position.x >= lo and _news_box.end.x <= hi:
				c = _news_box.get_center().x
			lo = c - tw * 0.5
			hi = c + tw * 0.5
		plate = true
	_news_box_of = _notice.text if best >= 0 else ""
	if best >= 0:
		_news_box = Rect2(lo, tops[best], hi - lo, 0.0)
	# The top-left status lines (death banner, seat line) on a light plate:
	# over a star the outline alone was thin (first-timer audit 2).
	if _hud:
		_hud.add_theme_stylebox_override("normal", _hud_plate if _hud.text.strip_edges() != "" else _notice_none)
	# Never across the top-left status lines (seat line, death banner): the
	# notice steps below them instead (QA r10: "...bac GUN 1 BROKEN").
	if _hud and _hud.visible and _hud.modulate.a > 0.05 and _hud.text.strip_edges() != "" and _notice.text != "":
		var hr := _hud.get_global_rect().grow(6.0)
		var nr := Rect2(lo, _notice.offset_top, maxf(1.0, hi - lo), 2.0 * nfs + 12.0)
		if hr.intersects(nr) and hr.end.y < nvs.y * 0.4:
			_notice.offset_top = hr.end.y + 4.0
	# Nor across the Tab info lines (clock and system, heading, Core): the
	# notice steps below them, as world labels do (QA r14: TARGET DESTROYED
	# and THRUSTERS EMPTY were printed over them).
	if _notice.text != "" and Engine.get_process_frames() - Clarity.tab_info_frame <= 2 and Clarity.tab_info_rect.size.x > 0.0:
		var ti: Rect2 = Clarity.tab_info_rect.grow(4.0)
		var nr2 := Rect2(lo, _notice.offset_top, maxf(1.0, hi - lo), 2.0 * nfs + 12.0)
		if ti.intersects(nr2) and ti.end.y < nvs.y * 0.5:
			_notice.offset_top = ti.end.y + 6.0
	if _notice.text != "" and Engine.get_process_frames() - Clarity.core_line_frame <= 2:
		var cl: Rect2 = Clarity.core_line_rect.grow(4.0)
		if cl.intersects(Rect2(lo, _notice.offset_top, maxf(1.0, hi - lo), 2.0 * nfs + 12.0)) and cl.end.y < nvs.y * 0.5:
			_notice.offset_top = cl.end.y + 6.0
	# A window that opens leaves it whole above itself, or it waits: never half
	# (vision, 28 Dec: the Exchange cut the line on how to win).
	var shut_out := false
	if _notice.text != "" and Clarity.modal_rect.has_area():
		var over := notice_over(PageWarn.over(Clarity.modal_rect), Rect2(lo, _notice.offset_top, hi - lo, 0.0), nfont, nfs, _notice.text, extra, nblocks, nvs.x)
		shut_out = not over.has_area()
		if not shut_out:
			_notice.offset_top = over.position.y
			lo = over.position.x
			hi = over.end.x
	# Under an open map a notice shows through as ghost words: it waits.
	_notice.visible = not Clarity.map_open and not _show_help
	# Nor on Net's HOST NOT RESPONDING lines (they are drawn over everything).
	if _notice.text != "":
		_notice.offset_top = notice_below(_notice.offset_top, lo, maxf(1.0, hi - lo), 2.0 * nfs + 12.0, Net.quiet_rect())
		if PageWarn.on():   # F1: under the line that says what hurts you
			_notice.offset_top = notice_below(_notice.offset_top, lo, maxf(1.0, hi - lo), 2.0 * nfs + 12.0, PageWarn.said_rect.grow(6.0))
	if _notice.text != "" and _notice.visible:
		var words := _notice.get_theme_font("font").get_multiline_string_size(_notice.text, HORIZONTAL_ALIGNMENT_LEFT, maxf(1.0, hi - lo - extra), nfs)
		var plate_rect := Rect2(lo, _notice.offset_top, hi - lo, words.y + 12.0)
		_notice_waits = shut_out or sights.any(func(b: Rect2) -> bool: return b.intersects(plate_rect))
		_notice.visible = not _notice_waits
	if _notice.text != "" and _notice.visible and _notice.modulate.a > 0.05:
		# As tall as its lines really are: the YOU plate stood on the second
		# line of FOLDED SPACE and BURNING DISC (label sweep, 23 Dec).
		var nh: float = _notice.get_theme_font("font").get_multiline_string_size(_notice.text, HORIZONTAL_ALIGNMENT_LEFT, maxf(1.0, hi - lo - extra), nfs).y + 22.0
		Clarity.notice_rect = Rect2(lo - 12.0, _notice.offset_top - 6.0, maxf(1.0, hi - lo) + 24.0, maxf(2.0 * nfs + 12.0, nh))
		Clarity.notice_frame = Engine.get_process_frames()
	_notice.add_theme_font_size_override("font_size", nfs)
	# No words, no plate (a squeezed span on Tab left an empty dark band).
	_notice.add_theme_stylebox_override("normal", _notice_none if not plate or _notice.text == "" else _notice_board if board else _notice_plate)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.offset_left = lo
	_notice.offset_right = hi - nvs.x


## The big notice as the player reads it now ("" = none, or fading out).
func notice_now() -> String:
	return _notice.text if _notice != null and _notice.visible and _notice.modulate.a > 0.5 else ""


## The key row at a free pilot's seat. A base does not fly.
static func helm_row(ship: Node) -> String:
	return ("{man}: MAN %s, choose what the guns hit" if ship.design.get("base", false) else "{man}: fly the ship (%s)") % Clarity.brain_word(ship)


const NO_PILOT_GUN_LINE := "NO PILOT GUN: guns here need a person at their seat"
const NO_GUN_REPEAT := 8.0
var _fire_was := false
var _no_gun_said := -100.0


## The ship has guns, but none belongs to the pilot's seat.
static func no_pilot_gun(ship: Node) -> bool:
	var any := false
	for i in ship.types.size():
		if Defs.MODULES.get(ship.types[i], {}).has("weapon") and not ship.ghost[i]:
			if ship.seat_of[i] == "helm":
				return false
			any = true
	return any


var _was_dead := false   # the spectator view you are in began with a death (not a fresh join)


var _aboard_was := 0   # the ship you were in a frame ago

## You sit in another ship than the one you were in, without having walked there.
static func changed_ship(was: int, me: Dictionary) -> bool:
	return was != 0 and int(me.get("ship", 0)) != 0 and int(me.ship) != was


## The line that greets you in a seat: who you are on a first spawn, "back"
## only after a death.
static func spawn_line(after_death: bool, seat_name: String, ship_name: String) -> String:
	return ("BACK IN THE FIGHT: %s of %s" if after_death else "YOU ARE: %s of %s") % [seat_name.to_upper(), ship_name]


var _greeted := ""       # who you are, as last said, and the ship and seat it is true for
var _greeted_at := []

func _greet(me: Dictionary, after_death: bool) -> void:
	_greeted = spawn_line(after_death, DesignLib.SEAT_NAMES.get(me.seat, me.seat), arena.ships[me.ship].display_name())
	_greeted_at = [int(me.ship), me.seat]
	_show_notice(_greeted)


## True when the big notice line shows nothing (a queued line may use it).
func notice_idle() -> bool:
	return _notice != null and (_notice.modulate.a <= 0.05 or _notice.text.strip_edges() == "")


func my() -> Dictionary:
	return _my()


func _my() -> Dictionary:
	return arena.crew.get(multiplayer.get_unique_id(), {})


## Told to the host at most every 5 s: AWAY is 60 s without any of this,
## mouse movement included (vision 24 Dec).
var _here_ms := -100000


func _input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventKey or event is InputEventJoypadButton:
		_i_am_here()


func _i_am_here() -> void:
	var now := Time.get_ticks_msec()
	if now - _here_ms > (300 if _my().get("away", false) else 5000):
		_here_ms = now
		_call("still_here")


## A page you work with the pointer is on the screen: the Esc menu, or anything
## in the group "mouse_page" (shipyard, trade, field post, end of match,
## Flight School's cards). Then a click no button used is not "back to the game".
func _page_up() -> bool:
	var gm := arena.get_node_or_null("GameMenu") as GameMenu
	if gm != null and gm.is_open():
		return true
	for p in get_tree().get_nodes_in_group("mouse_page"):
		if (p as CanvasItem).is_visible_in_tree():
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if _headless or designing:
		return
	if GlanceSheet.any_open(get_tree()):
		return   # an AT A GLANCE sheet is up: it takes its own keys
	if event is InputEventMouseButton and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and _page_up():
		return   # a wheel turned past the end of Settings, or a click beside the shipyard, took the pointer away
	if _show_help and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_show_help = false
		return
	if _show_help and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		# F1 help -> the AT A GLANCE sheet for what you are doing.
		get_viewport().set_input_as_handled()
		_show_help = false
		var g := GlanceSheet.open_in_match(arena, GlanceSheet.id_for(self))
		if g:
			g.closed.connect(func(): Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)
		return
	if event is InputEventKey and _dead_since >= 0.0 and respawn_picker and respawn_picker.key(event):
		get_viewport().set_input_as_handled()
		return
	if _tab_freed and event is InputEventMouseButton:
		return   # pointing at the ship bar: a click never fires, locks or takes the mouse back
	if Defs.PREFERRED_SPOT and event is InputEventKey and event.keycode == KEY_N and not event.echo and _my().get("seat", "") == "helm":
		var was := spot_edit
		spot_edit = event.pressed and pilot_locked()
		if was and not spot_edit:
			_show_notice("Holding this spot: %s" % spot_name())
	elif spot_edit and event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var sh = arena.ships.get(_my().get("ship", 0))
		var k := 0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.9
		spot.z = clampf(spot.z * k, _spot_min(sh), Defs.LOCK_MAX_RANGE)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode >= KEY_F1 and event.keycode <= KEY_F9:
		_clarity_key(event.keycode)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and _globe.click(event.position):
		pass
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and _split_on() and _split.hover_card >= 0 and _split.hover_card < _split.cards.size():
		# Click a target card's title bar: lock that ship for the crew.
		var me := _my()
		var on_ship: int = me.get("ship", 0)
		if on_ship != 0:
			_call("lock_target", [on_ship, _split.cards[_split.hover_card].ship_id])
	elif event is InputEventMouseButton and event.pressed and _cursor_aims():
		if event.button_index == MOUSE_BUTTON_LEFT:
			_volley += 1
		elif event.button_index == MOUSE_BUTTON_RIGHT and _split.hover_ship and _split.hover_ship.team != _my().team:
			declare_tile(_split.hover_ship.ship_id, _split.hover_tile)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = clampf(_zoom * 0.88, 0.35, 3.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = clampf(_zoom / 0.88, 0.35, 3.0)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var seat: String = _my().get("seat", "")
		if _my().get("walk", 0) != 0 or _my().get("eva", false):
			_walk_yaw -= event.relative.x * AIM_SENS
			_look_pitch = clampf(_look_pitch - event.relative.y * AIM_SENS, -1.2, 1.0)
		elif seat == "helm" and at_base_helm(arena.ships.get(_my().get("ship", 0))):
			_base_turn(Vector2(event.relative.x, event.relative.y) * -AIM_SENS * base_lens)
		elif seat == "helm":
			if pilot_locked() and spot_edit:
				spot.x = wrapf(spot.x - event.relative.x * 0.006, -PI, PI)
				spot.y = clampf(spot.y - event.relative.y * 0.005, -1.2, 1.2)
			elif pilot_locked():
				if stance_face >= 0:
					_manual_px += event.relative.length()
					if _manual_px < 40.0:
						return
					stance_face = -1
				_face_raw.y = wrapf(_face_raw.y - event.relative.x * FACE_SENS, -PI, PI)
				_face_raw.x = clampf(_face_raw.x - event.relative.y * FACE_SENS, -PI / 2.0, PI / 2.0)
			elif acro:
				_acro_q = (_acro_q * Quaternion(Vector3.UP, -event.relative.x * AIM_SENS) \
					* Quaternion(Vector3.RIGHT, -event.relative.y * AIM_SENS)).normalized()
			else:
				stick_drag(event.relative)
		elif not room.push(event.relative):
			_gun_turn_t = -1.0   # your hand takes over from the opening turn
			_aim_yaw -= event.relative.x * AIM_SENS
			_aim_pitch = clampf(_aim_pitch - event.relative.y * AIM_SENS, -1.3, 1.3)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Z and _my().get("seat", "") not in ["", "helm"]:
		Clarity.gun_pov = not Clarity.gun_pov
		_show_notice("GUN VIEW: move the mouse to aim, click to fire   (Z: target window)" if Clarity.gun_pov else "TARGET WINDOW: point at the enemy, click to fire   (Z: gun view)")
	elif event is InputEventKey and event.pressed and event.keycode == KEY_B and multiplayer.is_server():
		Net.set_setting("bots", (int(Net.settings.bots) + 1) % Net.BOT_MODES.size())
	elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_Q or event.keycode == KEY_E) and watching != null and watching.on():
		watching.turn(1 if event.keycode == KEY_E else -1)
	elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_Q or event.keycode == KEY_E) and _dead_since >= 0.0:
		# Dead: switch which team ship the camera watches.
		_watch_i += 1 if event.keycode == KEY_E else -1
	elif _is_key(event, "man") and (_my().get("seat", "") != "" or _man_here()):
		# MAN: sit at the station you stand at, or stand up from it. Seats are
		# walked to (G): there is no seat swap by number.
		_call("request_stand" if _my().get("seat", "") != "" else "request_sit")
	elif _is_key(event, "use") and _my().get("eva", false):
		# Outside: in through the nearest hatch or hole, else gather scrap (held).
		if not _eva_entry().is_empty():
			_call("eva_enter")
		else:
			_eva_scrap_t = 0.0
	elif _is_key(event, "use") and _my().get("walk", 0) != 0 and _on_own_hatch():
		# Through the airlock, outside (G: hatches are how you leave the ship).
		_carry_miss("hatch")
		_call("eva_exit")
	elif _is_key(event, "use"):
		if _my().get("walk", 0) != 0 and _on_pod_bay() and _my().get("carry", 0) == 0 and arena.ships[_my().walk].pod_ready(_pod_bay()) \
				and PodSight.shut(arena.ships[_my().walk], _pod_bay()) and not _use_hits_door():   # a door in reach comes first: the row says so
			arena._tile_notice("POD", PodSight.NO_WAY)
			Sfx.ui("dry_click", Sfx.level("dry_click") + 4.0)   # the one sound of a refused press (RefusedShot)
		elif _my().get("walk", 0) != 0 and _on_pod_bay() and _my().get("carry", 0) == 0 and arena.ships[_my().walk].pod_ready(_pod_bay()) \
				and not PodSight.shut(arena.ships[_my().walk], _pod_bay()):
			PodSight.at_pod(arena, self, arena.ships[_my().walk], _pod_bay())
			if PodSight.deadly():
				_pod_hold = 0.0   # it would kill you: only for who means it (_step_pod_sight)
				_pod_tap = PodSight.STEADY if PodSight.lands else 0.0
			else:
				_fire_pod()
		elif _on_boarding_spot():
			_carry_miss("boarding")
			_call("use_boarding")
		elif _my().get("walk", 0) != 0 and _use_hits_door():
			# Nothing to use here but a door in reach: USE works the door
			# (G 20:07: Q mans stations now).
			_carry_miss("door")
			# Tap: open or close (on letting go). Held: lock or unlock.
			_door_key = Interior.use_door(arena.ships[_my().walk], _walk_pos, _face_yaw)[0]
			_door_held = 0.0
		else:
			_use_first = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _kc_at >= 0.0:
		_kc_skip = true   # skip the killcam
	elif _is_key(event, "shells") and (_my().get("seat", "") != "" or _my().get("walk", 0) != 0):
		if not _probe_step():
			_call("switch_shells")
	elif _is_key(event, "lockdown") and _my().get("seat", "") == "control":
		# Doors from anywhere only from a manned control room (G answer 28).
		_call("lockdown", [_my().get("ship", 0)])
	elif _is_key(event, "race") and _my().get("walk", 0) != 0 and Skill.race(_my()).has("seal"):
		if arena.seal_wait > 0.0:
			arena._tile_notice("CRYSTAL", "you can close a room again in %d s" % ceili(arena.seal_wait))
			Sfx.refused()
		else:
			_call("close_room", [])
	elif (_is_key(event, "ladder_up") or _is_key(event, "ladder_down")) and _my().get("walk", 0) != 0:
		var ws = arena.ships.get(_my().walk)
		if ws:
			var before := _walk_pos
			_walk_pos = Interior.climb(ws, _walk_pos, 1 if _is_key(event, "ladder_up") else -1)
			if _walk_pos != before and ws.interior:
				Sfx.play("footstep_metal", ws.interior.global_transform * _walk_pos)
				Sfx.play("footstep_metal", ws.interior.global_transform * before)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		if _my().get("seat", "") == "helm":
			_pilot_next_target()
		else:
			_lock_target()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and _my().get("seat", "") == "helm":
		_pilot_toggle_lock()
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_R, KEY_H, KEY_U] and at_base_helm(arena.ships.get(_my().get("ship", 0))):
		pass   # which side faces it, the nose, the roll: a base does none of it
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R and _my().get("seat", "") == "helm":
		_face_raw = Vector3.ZERO
		stance_face = 1
		_manual_px = 0.0
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H and _my().get("seat", "") == "helm":
		stance_face = next_face(stance_face)
		_manual_px = 0.0
		_show_notice("Facing the target with: " + stance_face_name())
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_U and _my().get("seat", "") == "helm":
		var sh = arena.ships.get(_my().get("ship", 0))
		acro = not acro
		if sh:
			_acro_q = sh.global_basis.get_rotation_quaternion()
			if not acro:
				_set_heading_from(sh)
		_show_notice("FREE ROLL on: loops and rolls" if acro else "Level flight")
	elif _is_key(event, "mine") and _my().get("seat", "") == "helm":
		_mine_taps += 1   # on the press; without a rack nobody counts them (Mines.step_rack)
	elif _is_key(event, "cloak") and _my().get("seat", "") == "helm":
		_cloak_taps += 1   # on the press; without a generator nobody counts them (Cloak.step)
	elif _is_key(event, "jump") and _my().get("seat", "") == "helm":
		var jsh = arena.ships.get(_my().get("ship", 0))
		if jsh and jsh.jump_charge > 0.0:
			_jump_presses += 1   # a tap cancels a running charge
			_space_down_at = -1.0
		else:
			_space_down_at = Time.get_ticks_msec() / 1000.0
			_space_held = 0.0
			_space_hold_fired = false
	elif event is InputEventKey and not event.pressed and event.physical_keycode == Keybinds.key("jump") and _space_down_at >= 0.0:
		if not _space_hold_fired:
			_jump_presses += 1   # tap: the normal jump
			_jump_tap_at = Defs.game_time()
		_space_down_at = -1.0
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P and _my().get("seat", "") == "helm":
		_call("cycle_cp_mode")
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] \
			and at_base_helm(arena.ships.get(_my().get("ship", 0))):
		base_lens = clampf(base_lens * (0.8 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.25), 0.16, 1.0)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom = clampf(_zoom * 0.88, 0.35, 3.0)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom = clampf(_zoom / 0.88, 0.35, 3.0)
	elif (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V) \
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE):
		if _my().get("walk", 0) == 0:
			_ping_crosshair()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ALT:
		# Free / capture the mouse (Tab is now "show info", G 2026-12-09).
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _my().get("walk", 0) != 0:
		_fire_pistol()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and overlooks(arena.ships.get(_my().get("ship", 0)), _my().get("seat", "")):
		_mark_from_control(arena.ships[_my().ship])
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _my().get("seat", "") != "":
		var ship = arena.ships.get(_my().get("ship", 0))
		if at_base_helm(ship):
			_mark_from_deck(ship)
			return
		if ship != null and not click_cuts(ship, _my().seat, 0.0).is_empty():
			RefusedShot.cut(ship, _my().seat, _pilot_hud._hold_full(ship))
			return   # that press cuts, the gun stays still
		if ship != null and ore_too_far(ship, _my().seat):
			RefusedShot._refuse()
			return   # ore too, only out of reach
		_volley += 1
		RefusedShot.press(ship, _my().seat)


func _call(method: String, args: Array = []) -> void:
	if multiplayer.is_server():
		arena.callv(method, args)
	else:
		Callable(arena, "rpc_id").callv([1, method] + args)


func seat_list() -> Array:
	var me := _my()
	var out := []
	if me.is_empty():
		return out
	var ids: Array = arena.ships.keys()
	ids.sort()
	for id in ids:
		var s = arena.ships[id]
		if s.team == me.team and s.alive:
			for seat in s.seats():
				out.append([id, seat])
	return out


func _switch_seat(index: int) -> void:
	var list := seat_list()
	if index < list.size():
		if multiplayer.is_server():
			arena.request_seat(list[index][0], list[index][1])
		else:
			arena.request_seat.rpc_id(1, list[index][0], list[index][1])


var supply_bars: Control
var ship_bar: Control
## Tab held gives the cursor for the ship bar; released, the game takes it back.
var _tab_freed := false
## Walking in a compact view: what walk_hud.gd draws (status + actions).
var walk_info := {}


## Station broken last frame, per seat of the ship you are on (for banners).
var _broken_seen := {}
var _broken_ship := 0


## Nothing here to shoot at: no locked target, no fight, no other team's
## ship in fight range. Fire prompts stay quiet then (QA r10: "VOLLEY READY -
## CLICK TO FIRE" stood there all through a cruise; a line that is not true
## right now is worse than no line).
var _quiet_at := -1.0
var _quiet := false
func nothing_to_shoot(ship: Node) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _quiet_at < 0.25:
		return _quiet
	_quiet_at = now
	_quiet = true
	if ship == null:
		return true
	var t = arena.ships.get(ship.target_id)
	if (t and t.alive) or ShipSystems.in_fight(ship, arena):
		_quiet = false
		return false
	for id in arena.ships:
		var o = arena.ships[id]
		if o != ship and o.alive and o.team != ship.team and arena.same_space(ship, o) and not Cloak.hides(o, ship.team) \
				and o.global_position.distance_to(ship.global_position) < Defs.FIGHT_RANGE:
			_quiet = false
			break
	return _quiet


## Gun view: on sitting down or on a new lock the sight turns to the target
## once, quick and eased, then aim is free (G: free aim; vision batch 3 A:
## the target sat at the screen's bottom edge behind the bars). Any mouse
## movement takes over at once.
const GUN_TURN_S := 0.35
var _gun_turn_key := ""
var _gun_turn_t := -1.0
var _gun_turn_from := Vector2.ZERO
func _gun_turn(delta: float) -> void:
	var me := _my()
	var ship = arena.ships.get(me.get("ship", 0))
	if ship == null or not Clarity.at_gun or not Clarity.gun_pov or me.get("walk", 0) != 0:
		_gun_turn_key = ""
		_gun_turn_t = -1.0
		return
	var tgt = arena.ships.get(ship.target_id)
	var key := "%s/%d" % [me.get("seat", ""), ship.target_id if (tgt and tgt.alive) else 0]
	if key != _gun_turn_key:
		_gun_turn_key = key
		if tgt and tgt.alive:
			_gun_turn_t = 0.0
			_gun_turn_from = Vector2(_aim_yaw, _aim_pitch)
	if _gun_turn_t < 0.0:
		return
	if tgt == null or not tgt.alive:
		_gun_turn_t = -1.0
		return
	var at: Vector3 = tgt.global_position
	if ship.target_module >= 0 and ship.target_module < tgt.cells.size():
		at = tgt.global_transform * tgt.cell_pos(ship.target_module)
	var d: Vector3 = at - _turret_pos(ship, me.get("seat", ""))
	if d.length() < 0.5:
		_gun_turn_t = -1.0
		return
	var ld: Vector3 = (ship.global_basis.inverse() * d).normalized()
	var want := Vector2(atan2(-ld.x, -ld.z), clampf(asin(clampf(ld.y, -1.0, 1.0)), -1.3, 1.3))
	_gun_turn_t = minf(_gun_turn_t + delta / GUN_TURN_S, 1.0)
	var e := 1.0 - pow(1.0 - _gun_turn_t, 3.0)
	_aim_yaw = lerp_angle(_gun_turn_from.x, want.x, e)
	_aim_pitch = lerpf(_gun_turn_from.y, want.y, e)
	if _gun_turn_t >= 1.0:
		_gun_turn_t = -1.0


## Notices that belong to a seat: gone the moment you stand up.
const SEAT_NOTICES := ["No enemy to lock", "Facing the target", "Holding this spot", "FREE ROLL", "Level flight", "GUN VIEW", "TARGET WINDOW", "TARGET DESTROYED", "WRECK BLEW UP", "LOCK LOST:", "THE SHIP DRIFTED:"]


## Broken, and not only planned: the yard builds a new one there (cold run, 29 Dec).
func _station_down(sh: Node, st: String) -> bool:
	return Clarity.station_broken(sh, st) and not Clarity.station_parts(sh, st).all(func(i): return sh.ghost[i] and not sh.part_gone(i))


## Who mans what, when it breaks: one loud line for the whole crew.
func _station_alerts() -> void:
	var on: int = _my().get("ship", 0) if _my().get("ship", 0) != 0 else _my().get("walk", 0)
	var sh = arena.ships.get(on)
	if sh == null or not sh.alive or sh.team != _my().get("team", -1):   # a boarder hears none of it
		return
	if _broken_ship != on:
		_broken_ship = on
		_broken_seen = {}
		for st in sh.seats():
			_broken_seen[st] = _station_down(sh, st)
		return
	_first_break(sh)
	for st in sh.seats():
		var b := _station_down(sh, st)
		if b and not _broken_seen.get(st, false) and _my().get("seat", "") == "helm" and st != "helm" and first_break.covers(st, _plate_t):
			pass   # the line of the first break has it
		elif b and not _broken_seen.get(st, false):
			var mine: bool = _my().get("seat", "") == st and _my().get("ship", 0) == on
			# The broken thing is the station, not the person: "GUN 1", and the
			# pilot room by its own name (matches the volley strip; audit 2).
			var nm: String = _brain_word(sh) if st == "helm" else str(DesignLib.SEAT_NAMES.get(st, st)).replace("GUNNER ", "GUN ")
			# Your own station, to you; the bridge, to all. Everybody else's is in the
			# ship bar only (vision, 29 Dec).
			var gone: bool = Clarity.station_parts(sh, st).all(func(i): return sh.part_gone(i))
			# Why the array is gone is said once; the strip below says the station
			# is broken anyway (QA r21: this line hid the reason from its gunner).
			if (mine or st == "helm") and not notice_now().begins_with(ShipSystems.ARRAY_BLEW):
				_show_notice(station_words(nm, gone, mine, gone and mine and _cut_off(sh)))
		elif b and _my().get("seat", "") == st and _my().get("ship", 0) == on and Clarity.station_parts(sh, st).all(func(i): return sh.part_gone(i)):
			# Broken first, then shot off: "hold R" sent you to a gun that is gone (film, 29 Dec).
			var own_nm: String = _brain_word(sh) if st == "helm" else str(DesignLib.SEAT_NAMES.get(st, st)).replace("GUNNER ", "GUN ")
			var off := _cut_off(sh)
			for was: String in [station_words(own_nm, false, true), station_words(own_nm, true, true)]:
				if was != station_words(own_nm, true, true, off) and plates.turn(was, station_words(own_nm, true, true, off)):
					_stand_notice()
		_broken_seen[st] = b
	_loss_alerts(sh)


var first_break := FirstBreak.new()
var jump_plate: JumpPlate = null   # an emergency jump against a tractor, at the helm
var first_ore: FirstOre   # the first line of a galaxy match, until I have mined once
var _first_wait := -1.0   # since when its line waits behind a graver one

## The first system that breaks in a fight, for the pilot alone.
func _first_break(sh: Node) -> void:
	if _my().get("seat", "") != "helm":
		first_break.ship_id = 0
		return
	if first_break.line != "" and _first_wait >= 0.0:
		if plates.now.get("text", "") == first_break.line:
			_first_wait = -1.0
		elif _plate_t - _first_wait > FirstBreak.WAITS:
			plates.drop(first_break.line)
			_first_wait = -1.0
	var said := first_break.step(sh, ShipSystems.in_fight(sh, arena), _plate_t)
	if said.has("turn") and plates.turn(said.turn[0], said.turn[1]):
		_stand_notice()
	if said.has("sound"):
		arena.first_break_heard(sh, said.sound)
	if said.get("say", "") != "":
		_first_wait = _plate_t
		_show_notice(said.say)


## What you have lost that changes what you do next, said once in the line for
## broken stations (vision, 23 Dec): most urgent first, one after the other.
const LOSSES := ["o2", "reactor", "shield", "jump"]
const LOSS_NAMES := ["O2 GENERATOR ", "REACTOR LOST: ", "REACTOR BROKEN: ", "SHIELDS ", "JUMP DRIVE "]


## The end of a station, as its own seat and the others read it.
## Cut off from the ship there is nobody to help: the fact alone, the bar has the order (QA, 29 Dec).
static func station_words(nm: String, gone: bool, mine: bool, cut := false) -> String:
	if cut:
		return "YOUR STATION IS LOST: " + nm
	if not mine:
		return "%s %s" % [nm, "LOST" if gone else "BROKEN"]
	return ("YOUR STATION IS LOST: %s. Stand up ({man}) and help aboard" if gone else "YOUR STATION IS BROKEN: %s. Stand up ({man}), walk to it, hold {fix}") % nm
const LOSS_WAIT := 2.0      # s it lets the notice before it stand
var _loss_seen := {}        # family -> last state
var _loss_ship := 0
var _loss_queue := []       # families still to say
var _loss_t := 0.0

func _loss_alerts(sh: Node) -> void:
	var fresh: bool = _loss_ship != sh.ship_id
	if fresh:
		_loss_ship = sh.ship_id
		_loss_queue = []
	for fam: String in LOSSES:
		var now := loss_state(sh, fam)
		if not fresh and _loss_mine(fam) and now != "" and now != _loss_seen.get(fam, "") and not fam in _loss_queue:
			if _loss_queue.is_empty():
				_loss_t = 0.0
			_loss_queue.append(fam)
		_loss_seen[fam] = now
	_loss_queue = LOSSES.filter(func(q): return q in _loss_queue and _loss_seen[q] != "")   # mended meanwhile: nothing to say
	if _cut_off(sh):   # "go there" is no order for whoever cannot walk there; their own way out stands alone (vision, 29 Dec)
		_loss_queue = []
		for fam: String in LOSSES:
			if _loss_seen.get(fam, "") != "" and plates.drop(loss_words(fam, _loss_seen[fam])):
				_stand_notice()
	if _loss_queue.is_empty():
		return
	_loss_t += get_process_delta_time()
	if notice_idle() or _loss_t >= LOSS_WAIT:
		_loss_t = 0.0
		var next: String = _loss_queue.pop_front()
		_show_notice(loss_words(next, _loss_seen[next]))


## I am in a room that is shot off from the rest of ship sh.
func _cut_off(sh: Node) -> bool:
	var seat := str(_my().get("seat", ""))
	if seat == "helm" or int(_my().get("ship" if seat != "" else "walk", 0)) != sh.ship_id:
		return false
	return not WayRound.cut(sh, Interior.seat_tile(sh, seat) if seat != "" else Interior.tile_of(_walk_pos)).is_empty()


## The jump drive is the pilot's; the first break has told them of the shields already.
func _loss_mine(fam: String) -> bool:
	var helm: bool = _my().get("seat", "") == "helm"
	return helm if fam == "jump" else not (helm and first_break.has_told(fam, _plate_t))


## "" = one of them works, or the ship never had one; BROKEN = a hand can mend
## it; LOST = every one has broken off.
static func loss_state(sh: Node, fam: String) -> String:
	var n := 0
	var gone := 0
	if fam == "reactor":   # the last one ends the ship: each one before it is told, with how many are left
		var left := 0
		for i in sh.types.size():
			if Defs.family(sh.types[i]) == fam and not (sh.ghost[i] and not sh.part_gone(i)):
				n += int(sh.hp[i] <= 0.0)
				left += int(sh.hp[i] > 0.0)
				gone += int(sh.part_gone(i))
		return "" if n == 0 or left == 0 else "%s %d" % ["LOST" if gone == n else "BROKEN", left]
	for i in sh.types.size():
		if Defs.family(sh.types[i]) != fam or (sh.ghost[i] and not sh.part_gone(i)):
			continue
		if sh.hp[i] > 0.0:
			return ""
		n += 1
		gone += int(sh.part_gone(i))
	return "" if n == 0 else ("LOST" if gone == n else "BROKEN")


static func loss_words(fam: String, state: String) -> String:
	if fam == "o2":
		return "O2 GENERATOR LOST: air runs out, suit up or rebuild" if state == "LOST" else "O2 GENERATOR BROKEN: air runs out, go there and hold {fix}"
	if fam == "reactor":
		return "REACTOR %s: %s left, all systems have less power%s" % [state.get_slice(" ", 0), state.get_slice(" ", 1), "" if state.begins_with("LOST") else ", go there and hold {fix}"]
	if fam == "shield":
		return "SHIELDS LOST: every shot reaches the hull" if state == "LOST" else "SHIELDS BROKEN: every shot reaches the hull, go there and hold {fix}"
	return "JUMP DRIVE LOST: you cannot jump" if state == "LOST" else "JUMP DRIVE BROKEN: you cannot jump, go there and hold {fix}"


func _process(delta: float) -> void:
	if _headless:
		return
	if Input.is_anything_pressed():
		_i_am_here()   # a key held down sends nothing by itself
	if Smooth.on and not _walk_cam_at.is_empty() and Engine.get_physics_frames() - int(_walk_cam_at[3]) <= 2:
		_walk_camera_place()   # on foot: placed on the tick within the last 2 ticks
	elif Smooth.on and not _dead_cam_at.is_empty() and Engine.get_physics_frames() - int(_dead_cam_at[3]) <= 2:
		_dead_camera_place()   # dead, spectating or riding a pod
	elif Smooth.on and _view_ship and _view_ship.get_ref() and _view_seat != "":
		var vs = _view_ship.get_ref()
		var me := _my()
		if vs.alive and me.get("seat", "") == _view_seat and me.get("ship", 0) == vs.ship_id:
			_place_camera(vs, _view_seat, delta)
	_station_alerts()
	_publish_hud_blocks()
	# On an open map TAB only frees the pointer: the ship's plan and the Core
	# lines came up beside the map and lay on each other.
	Clarity.informed = Input.is_key_pressed(KEY_TAB) and not Clarity.map_open or _shot_info   # --shot-info: dev screenshots
	# Hold Tab = the cursor too (G 2026-12-18: point at the ship bar for info);
	# let go and the game has the mouse back. Alt still toggles it for good.
	if Input.is_key_pressed(KEY_TAB) and not _tab_freed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and ship_bar != null and (ship_bar.visible or Clarity.map_open):
		_tab_freed = true
		_stick_px = Vector2.ZERO   # pointing never steers: the stick lets go, the ship holds its course
		stick = Vector2.ZERO
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		# Onto the bar's top edge; an open map has what you point at itself, and
		# says so (it said "point at a system" and nothing freed the cursor).
		get_viewport().warp_mouse(arena.match_rules._hud.map_middle() if Clarity.map_open and arena.match_rules != null and arena.match_rules.get("_hud") != null \
			else ship_bar.get_global_rect().position + Vector2(ship_bar.size.x * 0.5, 10.0))
	elif _tab_freed and not Input.is_key_pressed(KEY_TAB):
		_tab_freed = false
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Clarity.at_gun = _my().get("seat", "") not in ["", "helm"]
	_eye_step()
	_gun_turn(delta)
	if _my().get("seat", "") != "" or _my().get("walk", 0) != 0:
		_kc_record(delta)
	if _my().get("seat", "") != "" and arena.ships.has(_my().get("ship", 0)):
		# Where you looked from, for the breakup hold after a death.
		var vc: Camera3D = _split._cams[0] if (_split and _split_on() and not _split._cams.is_empty()) else get_viewport().get_camera_3d()
		if vc:
			_last_view_xf = vc.global_transform
			_last_view_fov = vc.fov
			_last_ship_id = int(_my().ship)
			_last_ship_at = Defs.game_time()
			_last_ship_pos = arena.ships[_my().ship].global_position
			_last_ship_r = float(arena.ships[_my().ship].radius)
	if _dead_since < 0.0:
		_eye = (_split._cams[0] as Camera3D) if (_split and _split_on() and not _split._cams.is_empty()) else get_viewport().get_camera_3d()
		if _eye != null:
			_eye_xf = _eye.global_transform
			_eye_fov = _eye.fov
	var seat_snd: String = _my().get("seat", "")
	if seat_snd != _seat_sound and seat_snd != "helm" and _notice and _notice.text != "":   # what was said on sitting down stays
		for pre in SEAT_NOTICES:
			if _notice.text.begins_with(pre):
				_notice.text = ""
				_notice.modulate.a = 0.0
				break
	if _camera:
		# Sitting down, standing up, and from helm to helm: always the one sound, not
		# where a match or a new life only puts you.
		var sat := "" if _my().is_empty() or float(_my().get("dead", 0.0)) > 0.0 else "%s@%d" % [seat_snd, int(_my().get("ship", 0)) if seat_snd != "" else 0]
		if sat != _sat and sat != "" and _sat != "":
			Sfx.play("man_station", Ear.at(self), 0.0, 0.0, Ear.node if is_instance_valid(Ear.node) else null)   # it goes along with your ear to the new place
			if seat_snd != "" and not _headless:
				FirstTime.mark("man")   # first-time hints fade (tutorial thread)
		_sat = sat
	_seat_sound = seat_snd
	var fs = arena.ships.get(_my().get("ship", 0))
	Clarity.fight_now = fs != null and fs.alive and _my().get("seat", "") != "" and float(_my().get("dead", 0.0)) <= 0.0 and ShipSystems.in_fight(fs, arena)
	var left: Node = Closing.mine(arena, _my()) if _my().get("eva", false) else null
	Clarity.suit_fight = left != null and ShipSystems.in_fight(left, arena)
	var aboard = fs if fs != null else arena.ships.get(_my().get("walk", 0))
	Clarity.walk_fight = fs == null and aboard != null and aboard.alive and ShipSystems.in_fight(aboard, arena)
	Clarity.docked_now = aboard != null and aboard.alive and not Clarity.fight_now and arena.economy != null and not ShipSystems.in_fight(aboard, arena) \
			and (arena.economy.docked_base(aboard) != null or arena.economy.merchants != null and arena.economy.merchants.docked(aboard) >= 0)
	Clarity.wait_ship = waits_at()
	Clarity.fight_seen = Clarity.fight_now or Clarity.wait_ship != null and ShipSystems.in_fight(Clarity.wait_ship, arena) \
			or _dead_hold and float(_my().get("dead", 0.0)) > 0.0   # my ship went down in it: no names over its end (film, 29 Dec)
	Clarity.names_wait = Clarity.fight_seen or not in_lesson() and (Clarity.docked_now or str(_my().get("seat", "")) not in ["", "helm"])
	_step_arrival()
	_step_tips()
	_step_goal()
	_step_alone()
	_step_notice(delta)
	_notice.self_modulate.a = move_toward(_notice.self_modulate.a, 1.0, get_process_delta_time() / NEWS_IN)
	_lay_notice()
	Clarity.walking = _my().get("walk", 0) != 0 and _my().get("seat", "") == ""
	var me_id: int = _my().get("ship", 0) if _my().get("ship", 0) != 0 else _my().get("walk", 0)
	Clarity.me_ship = arena.ships.get(me_id) if me_id != 0 and float(_my().get("dead", 0.0)) <= 0.0 else null
	var team: int = eyes() if watching.on() else _my().get("team", -1)
	if team >= 0:
		# Out on a spacewalk the hull you left is still yours to mend.
		var home_id := me_id
		if _my().get("eva", false):
			home_id = int(arena.evas.get(multiplayer.get_unique_id(), {}).get("from", 0))
		for id in arena.ships:
			arena.ships[id].set_view_team(team)
			arena.ships[id].set_view_mine(id == home_id)
			# Your own ship's name tag would sit right on your aim point; the
			# compact views name ships in the marker and target window, where a
			# 3D tag is only an unreadable speck.
			if arena.ships[id]._tag:
				arena.ships[id]._tag.visible = id != _my().get("ship", 0) and not Clarity.compact()
	var want := 28.0 if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not _split_on() and _my().get("seat", "") not in ["helm", ""] else 75.0
	if want > 28.0 and Clarity.gun_pov and Clarity.at_gun:
		want = GUN_POV_FOV   # vision r4: the enemy must not be a speck
	if _my().get("seat", "") == "helm" and not _split_on():
		want = pilot_fov(75.0)
	if _my().get("walk", 0) != 0 and _my().get("seat", "") == "":
		want = float(WALK_CAMS[_walk_cam].fov)
	if room.on() or dead_room.on():
		want = _fov
	_fov = lerpf(_fov, want, clampf(delta * 10.0, 0.0, 1.0))
	_camera.fov = _fov
	_camera.near = Clarity.NEAR_OUTSIDE if _my().get("seat", "") == "helm" else 0.05   # on foot walls come close, over a gun the hull
	# The split view draws the world itself; the main camera then only clears.
	_camera.cull_mask = 0 if _split_on() else (0xFFFFF & ~Clarity.LAYER_OUTSIDE)
	_markers.visible = not _split_on() and not Clarity.map_open and _kc_at < 0.0   # no live marks over the replay
	_target_view.visible = not _split_on() and not Clarity.simple() and not Clarity.map_open
	if Clarity.gun_pov and Clarity.at_gun:
		# Gun view: no empty "No target" window (gun_sight says what to do).
		var me_s = arena.ships.get(_my().get("ship", 0))
		var tg = arena.ships.get(me_s.target_id) if me_s else null
		_target_view.visible = _target_view.visible and tg != null and (tg.alive or tg.wreck >= 0.0)
	# The target cards replace the target panel in the split views.
	var tp_off: bool = _split_on() or (Clarity.gun_pov and Clarity.at_gun)   # gun view: the window is enough
	if _tgt_panel.modulate.a <= 0.0 and not tp_off:
		_tgt_panel.queue_redraw()   # not drawn while it was away
	_tgt_panel.modulate.a = 0.0 if tp_off else 1.0
	_tgt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if tp_off else Control.MOUSE_FILTER_STOP
	_cross.visible = _dead_since < 0.0 and not _my().has("pod") and not watching.on() and not _split_on() and (not (Clarity.gun_pov and Clarity.at_gun) or overlooks(arena.ships.get(_my().get("ship", 0)), _my().get("seat", "")))   # gun_sight draws its own
	if _cross.visible:
		_cross.position = (get_viewport().get_visible_rect().size - _cross.size) * 0.5 + cross_at()
	if room.on():
		Clarity.gun_sight_at = get_viewport().get_visible_rect().size * 0.5 + room.cross
	var seat_now: String = _my().get("seat", "")
	if Clarity.split() and seat_now != "" and seat_now != "helm" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not _freed_once:
		# Gunners aim with the cursor in the split view.
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED
		_freed_once = true
	if seat_now == "helm" or seat_now == "":
		_freed_once = false
	_place_panels.call()
	# Sensor globe: top left in the split views; in the chase view next to
	# your ship panel.
	if _split_on() or (Clarity.gun_pov and Clarity.at_gun):
		_globe.position = Vector2(12, 12 + Clarity.top_reserved)
	else:
		_globe.position = Vector2(16 + 300.0 * Clarity.panel_scale() + 12.0, get_viewport().get_visible_rect().size.y - _globe.size.y - 12.0)
	# The ship card takes the globe's place while asked for on a big ship.
	_globe.modulate.a = 1.0 - (own_panel.over_globe() if own_panel != null else 0.0)
	if (_split_on() or (Clarity.gun_pov and Clarity.at_gun)) and _globe.visible:
		Clarity.under_globe = _globe.position.y + _globe.size.y + 10.0
		Clarity.under_globe_x = 20.0
	elif _split_on():
		# SIMPLE without the globe: status lines start at the top left.
		Clarity.under_globe = 12.0 + Clarity.top_reserved
		Clarity.under_globe_x = 20.0
	elif _dead_since >= 0.0:
		# Dead: status lines sit right under the death text, top left.
		Clarity.under_globe = _hud.position.y + _hud.get_minimum_size().y + 22.0
		Clarity.under_globe_x = 20.0
	elif _my().get("eva", false):
		# Outside: under the suit's air, top left; the middle is your own body.
		Clarity.under_globe = 92.0 + Clarity.top_reserved
		Clarity.under_globe_x = 20.0
	elif _my().get("walk", 0) != 0:
		# Walking inside: the room view owns the middle; status lines go to
		# the top right, clear of the deck picture.
		Clarity.under_globe = 44.0 + Clarity.top_reserved
		Clarity.under_globe_x = get_viewport().get_visible_rect().size.x - 430.0
	else:
		# Chase view: the globe sits at the bottom next to your ship map, so
		# the status lines go just above the globe.
		Clarity.under_globe = _globe.position.y - 80.0
		Clarity.under_globe_x = _globe.position.x + 8.0
		if _hud.position.y + _hud.size.y > Clarity.under_globe:
			Clarity.under_globe_x = maxf(Clarity.under_globe_x, _hud.position.x + _hud.size.x + 24.0)
	# Split view: the ship headers own the top of the screen, so the HUD text
	# sits above your ship panel instead.
	var vs := get_viewport().get_visible_rect().size
	var col_layout: bool = _split_on() or (Clarity.gun_pov and Clarity.at_gun)
	if _dead_since >= 0.0:
		col_layout = false   # dead: the death lines always sit top left at full size (QA r15, s_85)
	_hud.position = Vector2(20, own_panel.position.y - 8.0 - _hud.size.y) if col_layout else Vector2(20, 16 + Clarity.top_reserved)
	_hud.add_theme_font_size_override("font_size", 15 if col_layout else 18)
	# Dead with the shipyard open: the one line stands whole in the strip above
	# the panel, never half under it (vision 23 Dec).
	var modal := Clarity.modal_rect
	if _dead_since >= 0.0 and modal.size.x > 0.0 and modal.position.y < 140.0:
		_hud.position = Vector2(20, dead_strip_y(modal.position.y, _hud.get_combined_minimum_size().y))
	# The seat line never lies on the globe (small windows with the ship card
	# up): the ship bar names your ship and seat as well.
	_hud.modulate.a = 0.0 if (col_layout and _globe.visible and _globe.size.x > 40.0 and _globe.size.y > 40.0 and _globe.get_global_rect().grow(-20.0).intersects(_hud.get_global_rect())) else 1.0
	# The tutorial card in the top band: the status text wraps short of it
	# instead of running under it ("F1 help" was hidden, QA r6).
	var hc := Clarity.card_rect()
	if hc.size.x > 0.0 and hc.position.y < _hud.position.y + 40.0 and hc.end.y > _hud.position.y and hc.position.x > _hud.position.x + 120.0:
		# Wrapped only when a line is really too long; the plate stays cut to
		# the text (QA r10: an empty dark box hung under the seat line).
		var lim: float = hc.position.x - _hud.position.x - 14.0
		var hf: Font = _hud.get_theme_font("font")
		var hfs: int = _hud.get_theme_font_size("font_size")
		var hw := 0.0
		for ln in _hud.text.split("\n"):
			hw = maxf(hw, hf.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x)
		if hw + 16.0 > lim:
			_hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_hud.custom_minimum_size.x = lim
			_hud.size = Vector2(lim, 0.0)
		elif _hud.autowrap_mode != TextServer.AUTOWRAP_OFF or _hud.custom_minimum_size.x != 0.0:
			_hud.autowrap_mode = TextServer.AUTOWRAP_OFF
			_hud.custom_minimum_size.x = 0.0
			_hud.size = Vector2.ZERO
	else:
		# The plate shrinks with the text (a shorter text kept the old width).
		if _hud.autowrap_mode != TextServer.AUTOWRAP_OFF:
			_hud.autowrap_mode = TextServer.AUTOWRAP_OFF
			_hud.custom_minimum_size.x = 0.0
		_hud.size = Vector2.ZERO
	_fit_left_column()
	# On Tab the ship plan stands in the globe's place and is wider: the info
	# lines beside it start right of it (audit 23 Dec: "Power Core O|Heading").
	if own_panel != null and own_panel.over_globe() > 0.0:
		var plan := Rect2(Vector2(16.0, 12.0 + Clarity.top_reserved), own_panel.size)
		Clarity.under_globe_x = info_x(Clarity.under_globe_x, Clarity.under_globe, plan)
		if not Clarity.tab_split and Clarity.informed and own_panel.over_globe() > 0.5 and not Clarity.walking and not Clarity.map_open and Engine.get_process_frames() - Clarity.store_frame <= 2:
			Clarity.tab_sheet = Rect2(Clarity.store_plate.position, Vector2(clampf(plan.end.x + 8.0 + Clarity.SHEET_SIDE, Clarity.store_plate.end.x, maxf(Clarity.store_plate.end.x, get_viewport().get_visible_rect().size.x * 0.5 - Clarity.SHEET_CLEAR)) - Clarity.store_plate.position.x, plan.end.y + 6.0 - Clarity.store_plate.position.y))
			Clarity.tab_sheet_frame = Engine.get_process_frames()
			Clarity.under_globe_x = plan.end.x + 8.0
	_sheet.visible = Clarity.sheet_now().has_area()
	_sheet.position = Clarity.tab_sheet.position
	_sheet.size = Clarity.tab_sheet.size
	if _sheet.visible:
		_sheet.queue_redraw()
		for r: Rect2 in sheet_parts():   # the world's names give way to it as to each other
			Clarity.add_block(r)
	_update_tile_box()
	_update_volley_label()
	_place_volley_label()
	var me := _my()
	var inside_ship = arena.ships.get(me.get("walk", 0))
	if not me.has("pod"):   # in flight its view looks (pod_hud)
		_step_pod_sight(delta)
	_window.visible = inside_ship != null and not Clarity.map_open
	if inside_ship:
		_name_window(inside_ship)
		var big := SIGHT_SIZE if PodSight.on else WINDOW_SIZE
		if _window_holder.custom_minimum_size != big:
			_window_holder.custom_minimum_size = big
		_window.reset_size()
		# As the pod's sight it grows down and to the left, its upper right corner stays.
		_window.position = outside_at(get_viewport().get_visible_rect().size)
		if PodSight.on:
			_window.position.x -= SIGHT_SIZE.x - WINDOW_SIZE.x
		var r: float = inside_ship.radius
		var wx: Transform3D = Smooth.xf(inside_ship)
		_window_cam.global_transform = wx.translated_local(Vector3(0, r * 0.8, r * 3.0))
		_window_cam.far = Clarity.far()
		_window_cam.look_at(wx.origin, wx.basis.y)
		_window_cam.fov = 34.0
		if PodSight.on:   # from the pod's nose along your look, close enough to know the ship
			var up: Vector3 = wx.basis.y.normalized()
			_window_cam.global_position = PodSight.from
			_window_cam.look_at(PodSight.from + PodSight.dir * 100.0, up if absf(PodSight.dir.dot(up)) < 0.98 else wx.basis.x.normalized())
			if PodSight.foe != null and is_instance_valid(PodSight.foe):
				_window_cam.fov = clampf(rad_to_deg(2.0 * atan2(PodSight.foe.radius * 1.5, PodSight.foe.global_position.distance_to(PodSight.from))), 5.0, 34.0)


func _update_tile_box() -> void:
	var me := _my()
	var mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	var t = arena.ships.get(mine.target_id) if mine else null
	if t == null or not t.alive or mine.target_module < 0 or mine.target_module >= t.cells.size():
		_tile_box.visible = false
		return
	var now := Time.get_ticks_msec() / 1000.0
	_tile_box.visible = true
	_tile_box.global_transform = t.global_transform.translated_local(t.cell_pos(mine.target_module))
	_tile_box.scale = Vector3.ONE * (1.0 + 0.15 * sin(now * 7.0))
	_tile_mat.albedo_color.a = 0.5 + 0.3 * sin(now * 7.0)


func _update_volley_label() -> void:
	var me := _my()
	ram_now = {}
	var lines := []
	var extra := []   # what the volley bar does not show (compact views)
	var ship = arena.ships.get(me.get("ship", 0))
	var seat: String = me.get("seat", "")
	if ship and seat != "":
		var full: float = ship.seat_full_charge(seat)
		var first: float = ship.seat_charge(seat)
		var bar := ""
		for k in 10:
			bar += "|" if k < floori(full * 10.0) else "."
		if full >= 1.0:
			lines.append("VOLLEY READY  click to fire" if not nothing_to_shoot(ship) else "GUNS READY")
		elif first >= 1.0:
			lines.append("[%s] %d %%   some guns ready" % [bar, roundi(full * 100)])
		else:
			lines.append("[%s] %d %% charging" % [bar, roundi(full * 100)])
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			lines[0] += "   FIRES WHEN CHARGED" if full < 1.0 else "   FIRING"
		var simple := Clarity.compact()
		# Crew-wide strip so the crew can call "fire together".
		var strip := []
		for st in ship.seats():
			var c: float = ship.seat_full_charge(st)
			strip.append("%s %s" % [{"helm": "PILOT", "gun1": "GUN 1", "gun2": "GUN 2", "gun3": "GUN 3", "gun4": "GUN 4"}.get(st, st), "READY" if c >= 1.0 else "%d %%" % roundi(c * 100)])
		if not simple or strip.size() > 1:
			lines.append("   ".join(strip))
		if not simple:
			lines.append(_control_line(ship, seat))
		elif ship.offline_summary() != "":
			lines.append(ship.offline_note(seat))
		elif HelmLines.goes_off(ship) != "":
			lines.append(HelmLines.goes_off(ship))
		var sys_line := _systems_line(ship, seat)
		if sys_line != "":
			lines.append(sys_line)
			extra.append(sys_line)
		# Gunners see what the pilot is doing: their firing arcs depend on it.
		if seat != "helm" and ship.helm_mode == "lock" and ship.helm_manned:   # no pilot, no "PILOT LOCKED ON" (QA r10)
			var lt = arena.ships.get(ship.target_id)
			if lt:
				# Not whom: the bracket and the window say so twice, and the
				# name pushed the half a gunner needs off the plate (25 Dec).
				lines.append("OUR %s FACES IT" % face_name(ship.helm_face))
				extra.append(lines[-1])
		_cross.modulate = Color(0.4, 1.0, 0.5) if full >= 1.0 else Color(1, 1, 1, 0.7)
	var now := Time.get_ticks_msec() / 1000.0
	while not _report.is_empty() and now - _report[0][0] > 3.0:
		_report.pop_front()
	var vt: String = _fx.volley_text()
	if vt != "":
		lines.append(vt)
	_volley_label.text = "\n".join(extra if Clarity.compact() else lines)
	_volley_label.add_theme_stylebox_override("normal", vbg if _volley_label.text.strip_edges() != "" else _vbg_none)
	# Nothing is incoming at a ship that is gone: this runs after the dead
	# view cleared the line and put it back (QA r17, stale "0.0 s").
	# A ram is the bigger blow: it takes the line from the shots.
	var ram: Array = ShipSystems.ram_coming(ship, arena) if ship and ship.alive else []
	_incoming.text = incoming_shown(_dead_since >= 0.0, "INCOMING RAM   %d s
%s" % [maxi(1, ceili(ram[0])), _ram_words(ship, ram)] if not ram.is_empty() else _fx.incoming_text(dodge_words(ship)))
	if ram.is_empty() and jump_plate != null and jump_plate.orders() and not Clarity.walking:
		_incoming.text = _incoming.text.get_slice("\n", 0)   # shots: the fact, the order is to get away
	if _dead_since < 0.0 and _warhead_text(ship) != "":
		_incoming.text = _warhead_text(ship)   # the biggest blow there is
	# A disc in your hull ends the ship, a shot does not (it was hidden behind them).
	var sawn: bool = ship != null and Saws.price(ship, arena) >= 0
	if (_incoming.text == "" or (sawn and ram.is_empty() and _warhead_text(ship) == "")) and _dead_since < 0.0:
		_incoming.text = _saw_text(ship)
	_weigh_life(ship, ram, sawn)
	if _incoming.text == "" and _dead_since < 0.0:
		_incoming.text = _mine_text(ship)
	# The one plate at NOW: what kills on touch first, then what can be dodged;
	# out of air or dying, only the way out (walk_hud's plate has the place).
	if Clarity.fight_now and _dead_since < 0.0 and _body_warn != null:
		var body: String = "" if ship_first else _body_warn.now_words()
		if walk_hud != null and walk_hud.get_out_now():
			_incoming.text = ""
		elif body != "":
			_incoming.text = body
	WreckWarn.at_now = Clarity.fight_now and WreckWarn.active and not ship_first and _incoming.text == "" and not Clarity.walking and not Clarity.map_open
	if WreckWarn.at_now:   # shots kill sooner: under them it is a line of the YOU plate
		_incoming.text = WreckWarn.line()
	if _shot_incoming and _dead_since < 0.0:
		_incoming.text = "INCOMING  1 cheap rocket   1.3 s\n2 lasers S   1 cheap cannon 0.8 s"   # dev still
	# On foot nobody dodges: one small line, the room stays in view.
	if Clarity.walking:
		_incoming.text = _incoming.text.get_slice("\n", 0)
	_place_incoming()
	var ready: bool = lines.size() > 0 and lines[0].begins_with("VOLLEY READY")
	if not ready:
		_tick_due = true   # fired, or charging
	# The tick means "a click hits something" (vision, 28 Dec: it rang at 690 m with a
	# reach of 549 m, and not when the reach was there). The bar knows; nobody fires from the builder.
	var hits: bool = ready and not designing and (_volley_bar.click_hits if _volley_bar != null and _volley_bar.visible and _volley_bar.shows else true)
	var tick_now := Defs.game_time()
	if hits and not _was_ready and (_tick_due or tick_now - _tick_at > TICK_AGAIN):
		Clarity.sound("ui_volley_ready")
		_tick_due = false
		_tick_at = tick_now
	_was_ready = hits
	_volley_label.modulate = Color.WHITE if ready else Color(1, 1, 1, 0.75)   # never blue on an orange star


var _station_told := []   # ["YOUR STATION IS LOST ...", ship, seat]: it goes when you do

func _physics_process(delta: float) -> void:
	var me := _my()
	if not _headless:
		# One ship model: the ship you walk in opens up (cutaway to your deck).
		var walk_id: int = me.get("walk", 0)
		var deck: int = Interior.tile_of(_walk_pos).y
		var scanned := scanned_target()
		for id in arena.ships:
			var sh = arena.ships[id]
			if not is_instance_valid(sh):
				continue
			if id == walk_id:
				sh.set_cutaway(true, deck)
				sh.interior.set_detail(2)
				if sh.interior.has_method("peek"):
					var up := key_down(Keybinds.key("peek_up")) or _dev_peek == "up"
					var down := key_down(Keybinds.key("peek_deck")) or _dev_peek == "down"
					sh.interior.peek(deck if (up or down) else -999, 1 if up else -1)
			elif not scanned.is_empty() and id == scanned[0]:
				sh.set_cutaway(true, 99)
				sh.interior.set_detail(scanned[1])
			else:
				sh.set_cutaway(false)
	var told: String = plates.now.get("text", "")
	if not told.begins_with("YOUR STATION IS "):
		_station_told = []
	elif _station_told.is_empty() or _station_told[0] != told:
		_station_told = [told, me.get("ship", 0), me.get("seat", "")]
	elif me.get("walk", 0) != 0 or _station_told[1] != me.get("ship", 0) or _station_told[2] != me.get("seat", ""):   # up from it, or at another: heard
		if plates.drop(told):
			_notice.modulate.a = 0.0
	if _greeted != "" and _greeted_at != [int(me.get("ship", 0)), me.get("seat", "")]:   # another seat or ship by now
		if plates.drop(_greeted):
			_notice.modulate.a = 0.0
		_greeted = ""
	if me.get("walk", 0) != 0 or me.get("seat", "") != "":
		if _dead_since >= 0.0 and me.get("seat", "") != "" and arena.ships.has(me.get("ship", 0)):
			# Respawned: say where you came back, so the new view makes sense.
			# "BACK" only after a death (QA r16: a friend who had just joined
			# over LAN was greeted with it); a first seat says who you are.
			_greet(me, _was_dead)
			Clarity.hint_t = 0.0   # key hints show again for the new seat
		elif _dead_since < 0.0 and me.get("seat", "") != "" and changed_ship(_aboard_was, me) and arena.ships.has(me.ship):
			# Straight into another ship, from the shipyard: it says which one you have.
			_greet(me, false)
			Clarity.hint_t = 0.0
		elif _dead_since >= 0.0 and arena.ships.has(me.get("walk", 0)):
			var rs = arena.ships[me.walk]
			if rs.design.get("base", false) and arena.economy:
				_show_notice("RESPAWNED at %s. Press Y to %s" % [rs.display_name(), arena.economy.rejoin_hint(int(me.get("team", 0)))])
			else:
				_show_notice(("RESPAWNED at %s. Press Y to take a spare ship or join a teammate" % rs.display_name()) if rs.design.get("base", false) else woke_words(rs))
		if _was_dead and _wake_fade:
			_wake_fade.color.a = 1.0
			create_tween().tween_property(_wake_fade, "color:a", 0.0, WAKE_FADE)
		_dead_since = -1.0
		_was_dead = false
		dead_watch = null
	_aboard_was = int(me.get("ship", 0) if me.get("seat", "") != "" else me.get("walk", 0))
	if me.get("seat", "") != "helm":
		_forget_target = true   # away from the helm, a bot may pick targets there
		_pilot_away = true
		_det_hold = 0.0
	if me.get("walk", 0) != 0 and arena.ships.has(me.walk):
		_walk(arena.ships[me.walk], delta)
		return
	if me.get("eva", false):
		_update_eva(me, delta)
		return
	var ship = arena.ships.get(me.get("ship", 0))
	if ship == null or me.get("seat", "") == "":
		_dead_clock += delta   # game time, never the wall clock (vision r12)
		_update_dead_view(me, delta)
		return
	var seat: String = me.seat
	var input := {}
	if designing:
		input = _idle_input(ship, seat)
		_space_down_at = -1.0
		_det_hold = 0.0
	elif (_headless and not dev_pilot) or not dev_input.is_empty():
		input = dev_input.duplicate()   # dev tools fly a headless run, or pictures (cool_bench); a copy: "by" below must not fill an empty one
	elif seat == "helm":
		input = _pilot_input(ship, delta)
		_step_sits(ship, input, delta)
		# Space: jump (at a jump point). Shift held: cruise. K held: detonate charges.
		if _space_down_at >= 0.0:
			_space_held += minf(delta, 0.1)
		if _space_down_at >= 0.0 and not _space_hold_fired and space_hold_frac() >= 1.0:
			_space_hold_fired = true
			if lesson_blocks_ejump():
				pass   # Flight School: holding SPACE never jumps you out of the lesson
			elif arena.get("galaxy") != null and not gate_takes(ship):
				_ejump_presses += 1
			else:
				_jump_presses += 1
		input["jump"] = _jump_presses
		input["ejump"] = _ejump_presses
		input["cruise"] = Input.is_physical_key_pressed(Keybinds.key("cruise"))
		# "HOLD SHIFT cruise": that alone flies you there. It stood still under the word
		# CRUISING until you found W (28 Dec). Any key of the hand's own wins.
		if input.cruise and ship.cruise_state in [1, 2] and not ship.shift_boost and not pilot_locked() and (input.get("move", Vector3.ONE) as Vector3).is_zero_approx():
			input["move"] = Vector3(0, 0, -1)
		var k_down: bool = Input.is_physical_key_pressed(KEY_K)
		if ship.charges_off != _charges_off or (_det_blocked and not k_down):
			_det_blocked = k_down and ship.charges_off != _charges_off   # a boarder called it off: let go, then hold again
			_charges_off = ship.charges_off
			_det_hold = 0.0
		if ship.stun.get("helm", 0.0) > 0.0:
			_det_blocked = k_down   # the hand came off: the host sets them off or calls it off
			_det_hold = 0.0
		if k_down and not _det_blocked and ship.count_alive("charge") > 0:
			_det_hold = minf(_det_hold + delta, Defs.DETONATE_HOLD)   # full = armed, for as long as K stays down
		else:
			if _det_hold >= Defs.DETONATE_HOLD and ship.count_alive("charge") > 0:
				_detonates += 1   # the host sees the hand come off too; this one a lost packet cannot hide
			_det_hold = 0.0
		# The hold keeps what the press began: begun on ore it cuts from piece to piece,
		# begun on anything else it fires on when ore slides under the ring.
		if not cut_held():
			_cut_press = ""
		elif _cut_press == "":
			_cut_press = "cut" if click_is_cut(ship, seat) else "fire"
		_cutting = _cut_press == "cut" and not pilot_locked() and HandCut.pilot_may.callv([arena, ship] + pilot_sight(ship))
		if _cut_press == "cut" and not _cutting:
			_cut_press = "fire"   # an enemy came: from here on it is a shot
		if _cutting:
			input["cut"] = click_cuts(ship, seat, 0.0)
		input["mine"] = _mine_taps
		input["cloak"] = _cloak_taps
		input["saw"] = Input.is_physical_key_pressed(Keybinds.key("saw")) and ship.count_alive("saw") > 0
		input["detonate"] = _detonates
		input["arming"] = _det_hold   # seconds; the charges' lamps and the HUD follow it
	else:
		input = {"aim": _aim_dir(ship), "volley": _volley}
		if seat == "control":
			input["eye"] = eye_gun(ship, seat)
			input["reach"] = eye_reach(ship, _turret_pos(ship, seat))
			if cut_held():
				# A mining laser by hand. Held on from one piece to the next the button
				# goes on cutting: no volley from the gun in between.
				input["cut"] = click_cuts(ship, seat, 0.0)
				_cutting = not input.cut.is_empty() or ore_too_far(ship, seat) or (_cutting and HandCut.foe(arena, ship, _camera.global_position, _aim_dir(ship)) == 0)
			else:
				_cutting = false
		# Tractor beam: pulls by default, Q held pushes.
		input["tractor"] = 1.0 if Input.is_physical_key_pressed(KEY_Q) else -1.0
		# Grapple hook line: Q pays out, E reels in, otherwise it holds.
		input["reel"] = 1.0 if Input.is_physical_key_pressed(KEY_Q) else (-1.0 if Input.is_physical_key_pressed(KEY_E) else 0.0)
	_auto_wait -= delta
	# G: nothing shoots by itself. Holding the fire button while seated fires
	# each volley the moment it is ready (_autofire is only the dev shot tool).
	var holding := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	# A pilot whose ship has guns, none of them the pilot's: the fire button
	# must not do nothing silently (builder cold run 3, vision). Said on the
	# press, in the builder's CHECKS words, at most once every few seconds.
	var fire_dev: bool = "--shot-fire-press" in OS.get_cmdline_user_args()
	if seat == "helm" and ((holding and not _fire_was and not _cutting and no_pilot_gun(ship) and Defs.game_time() - _no_gun_said > NO_GUN_REPEAT) or (fire_dev and Defs.game_time() - _no_gun_said > 3.0)):
		_no_gun_said = Defs.game_time()
		_show_notice(NO_PILOT_GUN_LINE)
	var pressed_now := holding and not _fire_was
	_fire_was = holding
	if (pressed_now if Cloak.on(ship) else holding or _autofire.get(seat, false)) and not designing and not _cutting and _auto_wait <= 0.0 and seat_charge(ship, seat) >= 1.0:
		_volley += 1
		_auto_wait = 0.6
	if multiplayer.is_server():
		input["by"] = multiplayer.get_unique_id()   # as submit_input does
		ship.inputs[seat] = input
	else:
		arena.submit_input.rpc_id(1, ship.ship_id, seat, input)
	_update_view(ship, seat)


## What your seat sends while you design: hold still, no shot, no jump. The
## counters keep their values: only a change of one means a press.
func _idle_input(ship: Node, seat: String) -> Dictionary:
	if seat == "helm":
		return {"auto": 1, "hold_vel": Vector3.ZERO, "cruise": false, "volley": _volley,
			"jump": _jump_presses, "ejump": _ejump_presses, "detonate": _detonates, "cloak": _cloak_taps}
	return {"aim": _aim_dir(ship), "volley": _volley, "tractor": 0.0, "reel": 0.0}


var _door_key: Variant = null   # door the use key went down at
var _door_held := 0.0
var _pass_key: Variant = null   # LOCKED door you are pushing against
var _pass_t := 0.0
var _pass_idle := 0.0
var _pass_ok: Variant = null   # the door the host lets you through


const DOOR_TAP := 0.35


## The door key: a tap works the door, held it locks or unlocks.
func _step_door_key(ship: Node, delta: float) -> void:
	if _door_key == null:
		return
	var mid := Interior.door_mid(_door_key)
	if not ship.doors.has(_door_key) or Vector2(mid.x - _walk_pos.x, mid.z - _walk_pos.z).length() > 2.2:
		_door_key = null
	elif not key_down(Keybinds.key("use")):
		if _door_held <= DOOR_TAP:
			_call("toggle_door", [ship.ship_id, _door_key])
		_door_key = null
	else:
		_door_held += delta
		if _door_held >= _lock_secs(ship) and _can_lock(ship, _door_key):
			_call("lock_door", [ship.ship_id, _door_key, not ship.door_locked(_door_key)])
			_door_key = null


## Not where batteries are handed out: the same key held takes one there, and a
## moment later it bolted the door on the crew (played aboard, 24 Dec). An own
## LOCKED door opens from anywhere.
func _can_lock(ship: Node, k: Vector4i) -> bool:
	if not ship.door_locked(k) and range(ship.types.size()).any(func(i): return Defs.MODULES.get(ship.types[i], {}).has("power_out") and ship.hp[i] > 0.0 and Interior.in_reach(ship, _walk_pos, i)):
		return false
	return ship.wreck < 0.0 and ship.team == _my().get("team", -1) and not Interior.is_hatch(k) and ship.doors.get(k, 0) != Interior.DOOR_BROKEN


## [door, 0..1, unlocking] for the ring at a door: the key held, or a LOCKED
## door letting you through. [] when neither.
func door_ring(ship: Node) -> Array:
	if _pass_key != null and _pass_t > 0.0:
		return [_pass_key, minf(1.0, _pass_t / Defs.LOCK_PASS)]
	if _door_key != null and _door_held > DOOR_TAP and _can_lock(ship, _door_key):
		return [_door_key, _door_held / _lock_secs(ship)]
	return []


func _lock_secs(ship: Node) -> float:
	return Defs.UNLOCK_HOLD if ship.door_locked(_door_key) else Defs.LOCK_HOLD


## Your own LOCKED door holds you until the host lets you through (it counts
## Defs.LOCK_PASS, arena.ask_pass), then bolts again behind you. No key press.
## _pass_t only draws the ring.
func _through_lock(ship: Node, from: Vector3, to: Vector3, delta: float) -> Vector3:
	var a := Interior.tile_of(from)
	var b := Interior.tile_of(to)
	if a == b or a.y != b.y or not ship.door_locked(Interior.door_key(a, b)):
		_pass_idle += delta
		if _pass_idle > 0.3:
			_pass_key = null
			_pass_ok = null
			_pass_t = 0.0
		return to
	var k := Interior.door_key(a, b)
	if _pass_ok == k:
		_pass_ok = null
		_pass_key = null
		_pass_t = 0.0
		return to
	if _pass_key != k or _pass_t > Defs.LOCK_PASS * 2.0:   # (asked again if the answer never came)
		_pass_key = k
		_pass_t = 0.0
		_call("ask_pass", [ship.ship_id, k])
	_pass_idle = 0.0
	_pass_t += delta
	return from


## The host has counted: the door you lean on lets you through once.
func lock_opens(k: Vector4i) -> void:
	_pass_ok = k


func _walk(ship: Node, delta: float) -> void:
	_first_time_marks(delta)
	_step_door_key(ship, delta)
	if _walk_ship != ship.ship_id:
		_walk_ship = ship.ship_id
		var known = arena.avatar_pos.get(multiplayer.get_unique_id())
		if known != null and known[0] == ship.ship_id:
			_walk_pos = known[1]
	if not _headless or bot_drive:
		var input := Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back"))
		if bot_drive:
			input = bot_move
		if arena.person_stun(multiplayer.get_unique_id()) > 0.0:
			input = Vector2.ZERO   # stunned: frozen where you stand
		if designing:
			input = Vector2.ZERO
		var move := Basis(Vector3.UP, _walk_yaw) * Vector3(input.x, 0, input.y)
		# The body turns toward where it walks (the camera stays on the mouse),
		# so strafing does not slide a figure sideways; idle keeps its facing.
		if move.length() > 0.1:
			_looked = _walk_yaw
		elif (is_nan(_looked) or absf(angle_difference(_looked, _walk_yaw)) > 0.35) and not key_down(Keybinds.key("fix")) and not key_down(Keybinds.key("use")):
			# Standing still and looking round: the body follows, so what you
			# look at is what you face (and what R takes, vision 24 Dec).
			_looked = NAN   # follows until the next step
			_face_yaw = lerp_angle(_face_yaw, _walk_yaw, clampf(delta * 12.0, 0.0, 1.0))
		if move.length() > 0.1:
			_face_yaw = lerp_angle(_face_yaw, atan2(-move.x, -move.z), clampf(delta * 12.0, 0.0, 1.0))
		var was_at := _walk_pos
		_walk_pos = Interior.move(ship, _walk_pos, move.limit_length(1.0) * Interior.walk_speed(ship, _walk_pos) * Skill.pace(_my()) * delta, Hulk.ours(ship, int(_my().get("team", -1))))
		if ship.interior and ship.interior.has_method("push_out"):
			var out: Vector3 = ship.interior.push_out(_walk_pos)
			if Interior.can_stand(ship, out):
				_walk_pos = out   # (never stuck: if out is off the deck, walk through)
		_walk_pos = _through_lock(ship, was_at, _walk_pos, delta)
		_step_out(ship, move, delta)
	_walk_pos.y = Interior.tile_center(Interior.tile_of(_walk_pos)).y
	# Standing on a cell that was just destroyed: the host decides (you fly
	# out or die), so do not slide to safety here.
	if not Interior.can_stand(ship, _walk_pos) and not Interior.severed(ship, Interior.tile_of(_walk_pos)):
		_walk_pos = Interior.tile_center(Interior.nearest_walkable(ship, Interior.tile_of(_walk_pos)))
	var a: Dictionary = _crew_overlay.action if _crew_overlay else {}
	var job := "" if a.is_empty() else "%s|%s|%.2f" % [a.get("kind", ""), a.get("label", ""), float(a.get("frac", 0.0))]
	var asks := BoarderNeeds.job(delta)
	if job == "":
		job = asks
	if multiplayer.is_server():
		arena.avatar_state(ship.ship_id, _walk_pos, _face_yaw, job)
	else:
		arena.avatar_state.rpc_id(1, ship.ship_id, _walk_pos, _face_yaw, job)
		arena.avatar_pos[multiplayer.get_unique_id()] = [ship.ship_id, _walk_pos, _face_yaw, job]
	var target: int = Interior.work_target(ship, _walk_pos, Hulk.ours(ship, int(_my().get("team", -1))), _my().get("carry", 0) > 0, _face_yaw)
	var ours: bool = Hulk.ours(ship, int(_my().get("team", -1)))
	var fixing := key_down(Keybinds.key("fix"))
	if fixing and not _fix_held:
		_fix_no += 1
	_fix_held = fixing
	# What R works on, or would work on: nothing once this hold's job is done.
	fix_now = FixHold.step(_fix_mem, _fix_no, ship, _walk_pos, _face_yaw, ours, target) if fixing else FixHold.job(ship, _walk_pos, _face_yaw, ours, target)
	var fix_over: bool = fixing and _fix_mem.done
	# Working (R) or using (G) turns you to face the machine.
	if (not _headless or bot_drive) and not fix_over and (key_down(Keybinds.key("fix")) or key_down(Keybinds.key("use"))):
		var job_part: int = target if key_down(Keybinds.key("fix")) else (_crew_overlay.keys.get("use", -1) if _crew_overlay else -1)
		var face_at: Variant = null
		if a.has("tile") and key_down(Keybinds.key("fix")):
			face_at = Interior.tile_center(a.tile)   # the fire or breach you work on
		elif a.has("door") and key_down(Keybinds.key("fix")):
			face_at = Interior.door_mid(a.door)
		elif job_part >= 0 and job_part < ship.cells.size():
			# The machine itself: for a multi-cell part its nearest cell on
			# your deck (vision lift 2: the body shows the job the HUD names).
			face_at = Interior.near_cell_point(ship, job_part, _walk_pos)
		if face_at != null:
			var at: Vector3 = face_at - _walk_pos
			if Vector2(at.x, at.z).length() > 0.3:
				_face_yaw = lerp_angle(_face_yaw, atan2(-at.x, -at.z), clampf(delta * 10.0, 0.0, 1.0))
	if (not _headless or bot_drive) and fixing and not fix_over:
		if multiplayer.is_server():
			arena.work(ship.ship_id, target, delta, _fix_no)
		else:
			arena.work.rpc_id(1, ship.ship_id, target, delta, _fix_no)
	if (not _headless or bot_drive) and (key_down(Keybinds.key("use")) or _use_first):
		if multiplayer.is_server():
			arena.use_item(ship.ship_id, delta, _use_first)
		else:
			arena.use_item.rpc_id(1, ship.ship_id, delta, _use_first)
	if not _headless:
		_crew_overlay.action = _crew_action(ship, target, delta)
		_crew_overlay.keys = _key_targets(ship, target)
	_use_first = false
	if _headless:
		return
	# Over-the-shoulder camera inside the ship. It stays below the wall tops
	# and is pulled in when a wall is behind you.
	var inside: Node3D = ship.interior
	if inside == null or not inside.is_inside_tree():
		return
	# Raised three-quarter view: interiors have no ceiling, so you look down
	# into the rooms like a doll's house (Cosmoteer/FTL readability), while
	# the mouse still turns you and tilts the view.
	var cam: Dictionary = WALK_CAMS[_walk_cam]
	var pitch := clampf(_look_pitch + float(cam.pitch), -1.45, -0.3)
	var view := Basis.from_euler(Vector3(pitch, _walk_yaw, 0))
	# The focus glides (ladders, doors, teleports read as movement, not cuts).
	var want_focus := _walk_pos + Vector3(0, float(cam.height), 0) + Basis(Vector3.UP, _walk_yaw) * Vector3(float(cam.side), 0, 0)
	if _cam_focus.distance_to(want_focus) > 8.0:
		_cam_focus = want_focus
	_cam_focus = _cam_focus.lerp(want_focus, 1.0 - exp(-delta * 10.0))
	var focus := _cam_focus
	var cam_local := focus + view * Vector3(0, 0, float(cam.dist) * _zoom)
	# No own shake here (v0.15): hits shake only through CameraShake.
	inside.show_room(Interior.tile_of(_walk_pos), view * Vector3.BACK * Vector3(1, 0, 1))
	_walk_cam_at = [weakref(inside), cam_local, view * Vector3.FORWARD, Engine.get_physics_frames()]
	_walk_camera_place()
	_hud.text = _walk_hud(ship, target)


var fix_now: Array = []      # FixHold.job: what R acts on, lit in the rooms
var _fix_no := 0             # presses of R, so that the host tells them apart
var _fix_held := false
var _fix_mem := {"done": false}
var _use_first := false
## Scripted play (crew playtest): when bot_drive is on, bot_move replaces WASD
## (x right, y back, camera-relative) and bot_keys holds keys down.
var bot_drive := false
var bot_move := Vector2.ZERO
var bot_keys: Dictionary = {}


## Would the man key seat you here (a free station in reach)? Else the
## same key can mean ladder up (both default to F).
## When a ladder up is here too (QA r4: F could never climb next to a
## station), the closer of the two wins: the ladder spot or the seat's tile.
func _man_here() -> bool:
	var ws = arena.ships.get(_my().get("walk", 0))
	if ws == null:
		return false
	var st: String = arena.nearest_free_seat(ws, _walk_pos)
	if st == "":   # a friend's station: F asks for it
		st = SeatSwap.near(arena, multiplayer.get_unique_id(), ws, _walk_pos).get("seat", "")
	if st == "" or ((ws.team != _my().get("team", -1) or ws.wreck >= 0.0) and st != "helm"):
		return false   # on an enemy ship only its cockpit (capture, route B)
	if Interior.climb(ws, _walk_pos, 1) == _walk_pos:
		return true   # no ladder up here
	var here := Interior.tile_of(_walk_pos)
	var sc := Interior.tile_center(Interior.seat_tile(ws, st))
	var d_seat := Vector2(sc.x - _walk_pos.x, sc.z - _walk_pos.z).length()
	var d_ladder := INF
	if ws.interior and ws.interior.has_method("_ladder_spot"):
		var lp: Vector3 = Interior.tile_center(here) + (ws.interior._ladder_spot(here)[0] as Vector3)
		d_ladder = Vector2(lp.x - _walk_pos.x, lp.z - _walk_pos.z).length()
	else:
		d_ladder = 0.0 if Interior.seat_tile(ws, st) != here else INF
	return d_seat < d_ladder


# --- Outside (Eva) -----------------------------------------------------------------

var _eva_steer_t := 0.0
var _eva_scrap_t := 99.0
var _trap_t := 0.0          # s held at an antimatter trap


## USE went somewhere other than the plug while a battery is carried: log
## it for QA (host only; the host's use_item logs the "use" branch).
func _carry_miss(branch: String) -> void:
	if _my().get("carry", 0) <= 0 or not multiplayer.is_server():
		return
	var ws = arena.ships.get(_my().get("walk", 0))
	if ws:
		arena.carry_miss(ws, _walk_pos, branch, Interior.use_action(ws, _walk_pos, _my(), arena.crew, multiplayer.get_unique_id()))


func _shut_to_space(ship: Node, k: Vector4i) -> bool:
	return Hazards.space_ways(ship, Interior.tile_of(_walk_pos)).any(func(w): return w[0] == k and w[2])


## Walking on against the open doorway of a lost room takes you outside. It takes
## a moment, so nobody falls out who only passes by.
const OUT_AFTER := 0.5   # s
var _out_for := 0.0

func _step_out(ship: Node, move: Vector3, delta: float) -> void:
	var way := []
	if move.length() >= 0.5:
		if not Hulk.ours(ship, int(_my().get("team", -1))):
			way = Eva.climb_out(ship, _walk_pos)   # a boarder: out by the hole they came in by
		elif not ship.breaches.is_empty():
			way = Hazards.way_out(ship, _walk_pos)
	if not way.is_empty():
		var on := Interior.tile_center(way[1]) - _walk_pos
		if move.normalized().dot(Vector3(on.x, 0, on.z).normalized()) < 0.7:
			way = []
	_out_for = 0.0 if way.is_empty() else _out_for + delta
	if _out_for >= OUT_AFTER:
		_out_for = -1.0   # asked once a second and a half
		if multiplayer.is_server():
			arena.eva_step_out()
		else:
			arena.eva_step_out.rpc_id(1)


func _on_own_hatch() -> bool:
	var ws = arena.ships.get(_my().get("walk", 0))
	return ws != null and Hulk.ours(ws, int(_my().get("team", -1))) and Eva.hatch_here(ws, _walk_pos) != null


func _eva_pos() -> Variant:
	var v = arena._eva_view.get(multiplayer.get_unique_id())
	return null if v == null else v[0]


## Beside an antimatter trap in a suit: what USE does, or "".
func trap_line(at: Vector3) -> Array:   # [key, words], a row of eva_acts, or []
	var g = arena.get("galaxy")
	if g == null or g.phenomena == null or g.phenomena.traps == null:
		return []
	var t: Array = g.phenomena.traps.near(at, arena.my_outside_system(), Traps.REACH)
	if t.is_empty():
		return []
	var n: int = g.phenomena.traps.left(t[0])
	if n <= 0:
		return ["", "EMPTY TRAP   nothing left, it is harmless"]
	var held: Dictionary = my().get("item", {})
	if not held.is_empty() and (held.get("kind", "") != "antimatter" or float(held.get("n", 0.0)) >= Items.per_hand("antimatter") * Defs.CARRY_LOADS):
		return ["", "ANTIMATTER TRAP   your hands are full"]
	var wait := ceili(Traps.PIECE_TIME - fmod(_trap_t, Traps.PIECE_TIME))
	return ["Hold " + Keybinds.label("use"), "take antimatter, %d s   (%d of %d left%s)" % [wait, n, Traps.PIECES, ", carrying %d" % int(held.n) if held.has("n") else ""]]


func _eva_entry() -> Dictionary:
	var p = _eva_pos()
	if p == null:
		return {}
	var ways: Array = Eva.entries(arena, _my().get("team", -1), p, Eva.ENTER_DIST, arena.my_outside_system())
	return {} if ways.is_empty() else ways[0]


## Floating outside: WASD flies where the camera looks, F/C up and down; the
## suit is slow, its air is short, and any shot close by is death.
func _update_eva(me: Dictionary, delta: float) -> void:
	var p = _eva_pos()
	# Near a ship, the view and the keys turn WITH it (QA r6: a turning ship
	# under autopilot made fixed-world input drift you away from the hatch).
	var fs: Node = Eva.frame_ship(arena, p, arena.my_outside_system()) if p != null else null
	var frame: Basis = fs.global_basis.orthonormalized() if fs != null else Basis.IDENTITY
	var look: Basis = frame * Basis.from_euler(Vector3(_look_pitch, _walk_yaw, 0.0))
	var up: Vector3 = frame.y
	var want := Vector3.ZERO
	if not _headless or bot_drive:
		var mv := Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back"))
		if bot_drive:
			mv = bot_move
		if designing:
			mv = Vector2.ZERO
		want = look * Vector3(mv.x, 0, mv.y)
		if key_down(Keybinds.key("ladder_up")):
			want += up
		if key_down(Keybinds.key("ladder_down")):
			want -= up
	_eva_steer_t -= delta
	if _eva_steer_t <= 0.0:
		_eva_steer_t = 0.05
		_call("eva_steer", [want.limit_length(1.0)])
	eva_mending = key_down(Keybinds.key("fix"))
	eva_hooked = Grinder.plate(arena, arena._eva_view.get(multiplayer.get_unique_id(), []))
	if eva_mending:
		_eva_mend_t -= delta
		if _eva_mend_t <= 0.0:
			_eva_mend_t = 0.1
			_call("eva_mend")
	else:
		_eva_mend_t = 0.0
	# Hold E by a wreck: one armful per second.
	if key_down(Keybinds.key("use")) and _eva_entry().is_empty():
		_eva_scrap_t += delta
		_trap_t += delta
		if _eva_scrap_t >= Eva.SCRAP_TIME:
			_eva_scrap_t = 0.0
			_call("eva_take_scrap")
	else:
		_eva_scrap_t = Eva.SCRAP_TIME   # first armful comes at once
		if _trap_t > 0.0 and _trap_t < 90.0:
			_call("eva_take_scrap", [true])   # let go: an antimatter piece starts over
		_trap_t = 0.0
	if _headless or p == null or _camera == null:
		return
	var at: Vector3 = p
	var back: Vector3 = look * Vector3(0, 0, 1)
	_camera.global_position = at + back * 6.5 + up * 1.6
	_camera.look_at(at + up * 0.6, up)
	var ev: Array = arena._eva_view[multiplayer.get_unique_id()]
	var air: float = float(ev[2])
	var way := _eva_entry()
	var force: float = float(ev[3]) if ev.size() > 3 else -1.0
	var acts := []
	if force >= 0.0:
		acts.append(["", "FORCING THE HATCH %d %%   you cannot fight back, they have been warned" % roundi(force * 100.0)])
	elif not way.is_empty():
		var foe: bool = way.ship.team != me.get("team", -1)
		var via: String = "hatch" if way.hatch else "hole"
		if not foe:
			acts.append([Keybinds.label("use"), "go in (%s)" % via if WayRound.leads_home(way.ship, way.tile) else "back into the room that is cut off"])
		else:
			acts.append([Keybinds.label("use"), "%s (%s of %s)" % ["FORCE the hatch, %d s, helpless meanwhile" % ceili(Eva.FORCE_TIME / Skill.rate(me, "fight")) if way.hatch else "climb in, a horrible idea", via, way.ship.display_name()]])
	elif not Eva.wreck_near(at, arena.my_outside_system()).is_empty():
		var held: Dictionary = me.get("item", {})
		acts.append(["Hold " + Keybinds.label("use"), "gather scrap" + ("   (carrying %d %s)" % [int(held.get("n", 0)), Items.label(held.kind)] if held.has("kind") else "")])
	elif not trap_line(at).is_empty():
		acts.append(trap_line(at))
	if force < 0.0:
		acts.append(["WASD", "fly\t%s\tup\t%s\tdown" % [Keybinds.label("ladder_up"), Keybinds.label("ladder_down")]])
	# A hurt hull in reach (EvaMend): what R does, or why not.
	var doing: Array = ev[5] if ev.size() > 5 else []
	eva_job = EvaMend.find(arena, at, int(me.get("team", -1)), arena.my_outside_system(), doing if not doing.is_empty() else [0, -1])
	eva_working = not doing.is_empty()
	if eva_working and not doing[2] and not eva_job.is_empty():
		eva_job.why = "moving"   # the host knows about boosting
	# A machine is said only when you try it, 3 s (not on every look).
	var inside: bool = eva_job.get("why", "") == "inside"
	if inside and eva_mending:
		_inside_said = Defs.game_time()
	if eva_hooked.is_empty() and air > Outside.LOW and force < 0.0 and (not inside or Defs.game_time() - _inside_said < 3.0) and (eva_job.get("why", "") != "moving" or eva_mending):
		var mend := EvaMend.line(eva_job, eva_working)
		if mend != "":
			var go: bool = eva_job.why == ""
			var n: int = EvaMend.hurt_near(eva_job.ship, at) if go else 0
			acts.push_front(["Hold " + Keybinds.label("fix") if go else "", mend + ("   %d HURT IN REACH" % n if n > 1 else "")])
	eva_acts = acts
	# The way home: your nearest own hatch, distance and which way.
	var home := Eva.entries(arena, me.get("team", -1), at, 400.0, arena.my_outside_system()).filter(func(w): return w.ship.team == me.get("team", -1) and (w.hatch or not Interior.severed_tiles(w.ship).is_empty() and w.pos.distance_to(at) < WayRound.MOST) and WayRound.leads_home(w.ship, w.tile))
	# For markers.gd: the suit-air bar and the mark on your way home.
	eva_air = air
	eva_frame = Engine.get_process_frames()
	var back_in: bool = not way.is_empty() and WayRound.leads_home(way.ship, way.tile)
	eva_home = home[0].pos if (not home.is_empty() and (way.is_empty() or way.ship.team == me.get("team", -1) and not back_in)) else null   # in reach: the USE line says it
	eva_home_d = ((home[0].pos as Vector3) - at).length() if not home.is_empty() else 0.0
	eva_home_word = "YOUR HATCH" if home.is_empty() or home[0].hatch else "IN HERE"
	if home.is_empty() and way.is_empty():
		# No hatch of yours within sight: the view still points to your own
		# ship, at any distance (vision r14: a ship that drifted 2.6 km off
		# left the spacewalker with nothing to fly to).
		var osys: int = arena.my_outside_system()
		var best: Node = null
		for sid in arena.ships:
			var hs2 = arena.ships[sid]
			if not hs2.alive or hs2.team != me.get("team", -1):
				continue
			if arena.get("galaxy") != null and osys >= 0 and int(hs2.system) != osys:
				continue
			var base2: bool = hs2.design.get("base", false)
			if best == null or (int(base2) < int(best.design.get("base", false))) \
					or (base2 == bool(best.design.get("base", false)) and hs2.global_position.distance_squared_to(at) < best.global_position.distance_squared_to(at)):
				best = hs2
		if best != null:
			eva_home = best.global_position
			eva_home_d = best.global_position.distance_to(at)
			eva_home_word = "YOUR SHIP"
	_hud.text = ""   # walk_hud.gd draws the plate and the key rows
	# At the hull there is nothing to fly to.
	if eva_home_word == "YOUR SHIP" and eva_home != null and near_hull(at):
		eva_home = null


const HULL_NEAR := 5.0   # m

## Within 5 m of a hull of yours (the skin, not the ship's middle).
func near_hull(at: Vector3, only: Node = null) -> bool:
	for id in arena.ships:
		var s = arena.ships[id]
		if (only != null and s != only) or s.team != _my().get("team", -1) or s.global_position.distance_to(at) > s.radius + HULL_NEAR + Unit.CELL:
			continue
		var local: Vector3 = s.global_transform.affine_inverse() * at
		for i in s.types.size():
			if not s.ghost[i] and EvaMend._off(s, i, local) <= HULL_NEAR:
				return true
	return false


## A ship named with its side, for the death lines: "pirate Shuttle
## Mosquito", "RED Corvette Ranger", "ally Shuttle Dart" (vision r14).
func _side_name(ship: Node, me: Dictionary) -> String:
	if ship == null:
		return ""
	var side := Sides.word(int(ship.team))
	if int(ship.team) == int(me.get("team", -1)):
		side = "ally"
	return ("%s %s" % [side, ship.mark_title()]).strip_edges()   # four Vanguards: say which


## USE at a door: when nothing else in reach takes USE and a door of your
## own ship is close, the press opens or closes that door.
func _use_hits_door() -> bool:
	var ws = arena.ships.get(_my().get("walk", 0))
	if ws == null or not Hulk.ours(ws, int(_my().get("team", -1))):
		return false
	if Interior.use_door(ws, _walk_pos, _face_yaw).is_empty():
		return false
	if arena.match_rules and arena.match_rules.vault_prompt(ws, _walk_pos, _my().get("team", -1)) != "":
		return false   # at your vault USE is for the Core; own crew pass doors anyway
	var ua: Dictionary = Interior.use_action(ws, _walk_pos, _my(), arena.crew, multiplayer.get_unique_id())
	return ua.get("module", -1) < 0


func key_down(k: int) -> bool:
	return not designing and (bool(bot_keys.get(k, false)) or Input.is_physical_key_pressed(k as Key))


## A key event for a rebindable crew action (Keybinds, physical keys).
## 0..1 while SPACE is held toward an emergency jump (HUD fill), else 0.
## Flight School before its free play: no emergency jumps (vision/tutorial).
func in_lesson() -> bool:
	var t = arena.get("tutorial")
	return t != null and is_instance_valid(t) and not bool(t.get("free_play"))


## The lesson's step asks for a prompt to stay quiet ("quiet": it would say
## what the card says, or teach what comes later).
func lesson_hushes(token: String) -> bool:
	return in_lesson() and token in arena.tutorial.step().get("quiet", [])


## In a lesson that doesn't teach it, holding SPACE never jumps you out.
func lesson_blocks_ejump() -> bool:
	return in_lesson() and not bool(arena.tutorial.get("ejump_ok"))


## Beside a gate SPACE is the gate's jump, however long it is held: the key row
## offers nothing else there, and the emergency jump takes 25 s for the same way.
## Into a hole without return a held key never goes.
func gate_takes(ship: Node) -> bool:
	var g: Node = arena.get("galaxy")
	if g == null or not arena.has_method("jump_allowed") or arena.jump_allowed(ship) != "":
		return false
	var nj: Array = g.nearest_jump(ship.global_position, g.ship_system(ship))
	return nj[0] >= 0 and not g.no_entry(nj[0])


func space_hold_frac() -> float:
	if _space_down_at < 0.0 or _space_hold_fired or lesson_blocks_ejump():
		return 0.0
	return clampf(_space_held / SPACE_HOLD, 0.0, 1.0)


static func _is_key(event: InputEvent, action: String) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	var k := Keybinds.key(action)
	var ek := event as InputEventKey
	return ek.physical_keycode == k or (ek.physical_keycode == KEY_NONE and ek.keycode == k)
var _crew_overlay: Control
var _dev_action: Dictionary = {}   # review shots only (--shot-bar)
var _seat_sound := ""   # last seat
var _sat := ""          # seat and ship as last heard, "" = none or dead
var _dev_peek := _dev_peek_arg()   # review shots: --peek-deck[=up]
static func _dev_peek_arg() -> String:
	for a in OS.get_cmdline_user_args():
		if a == "--peek-deck" or a == "--peek-deck=down":
			return "down"
		if a == "--peek-deck=up":
			return "up"
	return ""
var _ft_walked := 0.0
var _ft_last := Vector3.ZERO
var _ft_fix := 0.0


## First successes on foot (FirstTime, the tutorial thread's store): walked a
## few metres, picked something up, worked R for a moment. Real players only.
func _first_time_marks(delta: float) -> void:
	if _headless or bot_drive:
		return
	_ft_walked += minf(_walk_pos.distance_to(_ft_last), 1.0)
	_ft_last = _walk_pos
	if _ft_walked > 4.0:
		FirstTime.mark("walk")
	var me := _my()
	if int(me.get("carry", 0)) > 0 or not (me.get("item", {}) as Dictionary).is_empty():
		FirstTime.mark("use")
	if key_down(Keybinds.key("fix")) and not _crew_overlay_action().is_empty():
		_ft_fix += delta
		if _ft_fix > 1.0:
			FirstTime.mark("fix")


func _crew_overlay_action() -> Dictionary:
	return _crew_overlay.action if _crew_overlay else {}
var _face_yaw := 0.0
var _looked := 0.0    # where the camera looked at your last step
var _cam_focus := Vector3.ZERO    # where the body faces (walk direction / the job)
var _hold_key := ""
var _hold_t := 0.0

## Walking camera framings (v1 crew camera study; --walk-cam=NAME picks one).
## dist = metres behind the focus, pitch = added to the mouse tilt (rad),
## height = focus above the body centre, side = shoulder offset, fov.
const WALK_CAMS := {
	# 2 m cells (rescale): a bit higher and steeper so walls of the narrower
	# rooms do not fill the view; still over the shoulder (G answer 3).
	"close": {"dist": 4.6, "pitch": -0.8, "height": 0.6, "side": 0.35, "fov": 60.0},
	"raised": {"dist": 6.0, "pitch": -0.95, "height": 0.3, "side": 0.0, "fov": 58.0},
	"room": {"dist": 8.5, "pitch": -0.75, "height": 0.6, "side": 0.0, "fov": 75.0},
}
var _walk_cam := "close"


## What the bar over your head shows: the hold in progress (take, plug in,
## load: client-side mirror of the host's timer) or the job R is doing
## (fire, breach, repair, sabotage). {} when nothing is held.
func _crew_action(ship: Node, target: int, delta: float) -> Dictionary:
	var me := _my()
	# Taking an enemy ship at its cockpit (capture route B): a bar that fills
	# over Defs.CAPTURE_HOLD (the host decides; this only shows it).
	# (Taking a ship shows on the big plate only: capture_hud, vision r2.)
	var friendly: bool = Hulk.ours(ship, int(me.get("team", -1)))
	if key_down(Keybinds.key("use")) and friendly:
		var use: Dictionary = Interior.use_action(ship, _walk_pos, me, arena.crew, multiplayer.get_unique_id())
		var need: float = use.get("time", 0.0)
		if need > 0.0:
			var key := "%s:%d" % [use.do, use.module]
			if key != _hold_key or _use_first:
				_hold_key = key
				_hold_t = 0.0
			_hold_t += delta
			var what: String = Interior.part_name(ship.types[use.module])
			var lbl: String = {"take_cell": "TAKING A BATTERY", "plug": "CHARGING THE " + what, "econ_take": "TAKING", "econ_put": "LOADING THE " + what, "shut_down": "SHUTTING DOWN THE " + Hulk.source(ship), "drone_start": "STARTING THE DRONE", "drone_back": "CALLING IT BACK"}.get(use.do, "USING")
			var kind := "energy" if use.do in ["take_cell", "plug"] else "ammo"
			return {"frac": _hold_t / need, "label": lbl, "kind": kind}
	if key_down(Keybinds.key("use")) and arena.match_rules and (not friendly or Interior.use_action(ship, _walk_pos, me, arena.crew, multiplayer.get_unique_id()).is_empty()) \
			and arena.match_rules.vault_prompt(ship, _walk_pos, me.get("team", -1)) != "":
		if _hold_key != "core" or _use_first:
			_hold_key = "core"
			_hold_t = 0.0
		_hold_t += delta
		return {"frac": minf(_hold_t / MatchRules.CORE_GRAB_TIME, 1.0), "label": "TAKING THE CORE", "kind": "energy"}
	if key_down(Keybinds.key("fix")) and _fix_mem.done:
		return _dev_action
	if key_down(Keybinds.key("fix")) and not friendly and target >= 0 and ship.types[target] == "charge" and ship.hp[target] > 0.0:
		if _hold_key != "defuse:%d" % target:
			_hold_key = "defuse:%d" % target
			_hold_t = 0.0
		_hold_t += delta
		return {"frac": minf(_hold_t / Defs.DEFUSE_TIME, 1.0), "label": "DEFUSING THE CHARGE", "kind": "defuse"}
	_hold_key = ""
	_hold_t = 0.0
	if not key_down(Keybinds.key("fix")):
		return _dev_action
	if friendly:
		var hz := Hazards.at_hand(ship, _walk_pos, _face_yaw)
		if hz.get("kind", "") == "fire":
			return {"frac": 1.0 - float(ship.fires[hz.tile]), "label": "PUTTING OUT THE FIRE", "kind": "fire", "tile": hz.tile}
		if hz.get("kind", "") == "breach":
			return {"frac": float(ship.breaches[hz.tile]), "label": "SEALING THE BREACH", "kind": "breach", "tile": hz.tile}
	# Door or part: what you face (arena.work asks the same).
	var job := Interior.fix_job(ship, _walk_pos, _face_yaw, friendly)
	if job.has("door"):
		var near := [job.door]
		var hurt: float = float(ship.door_work.get(near[0], [0, false])[0]) / 100.0
		if ship.doors.get(near[0], 0) == Interior.DOOR_CLOSED:
			if not friendly:
				return {"frac": hurt, "label": "BREAKING THE LOCKED DOOR" if ship.door_locked(near[0]) else "BREAKING THE DOOR", "kind": "repair",
					"secs": (Defs.LOCK_BREAK if ship.door_locked(near[0]) else Defs.DOOR_HP / Defs.SABOTAGE_RATE) / Skill.rate(me, "fight") * (1.0 - hurt), "door": job.door}
			if hurt > 0.0 and ship.team == me.get("team", -1) and not ship.door_work[near[0]][1]:
				return {"frac": 1.0 - hurt, "label": "MENDING THE DOOR", "kind": "repair", "door": job.door}
	if friendly:
		var work: Array = ShipSystems.work_now(ship, _walk_pos)
		if not work.is_empty():   # what R really does here: the host works on this before any repair
			return {"frac": work[1], "label": work[0], "kind": "repair"}
	if target >= 0 and not (friendly and ship.part_gone(target) and ship.battle_left > 0.0):   # the row says when
		var name: String = Interior.part_name(ship.types[target])
		var f: float = ship.hp[target] / maxf(ship.max_hp[target], 1.0)
		return {"frac": f if friendly else 1.0 - f, "label": (("BUILDING THE " if ship.ghost[target] else "REPAIRING THE ") if friendly else "BREAKING THE ") + name, "kind": "repair"}
	return {}


## What F, G and R would act on where you stand (module index per key).
## A scratch in a fight: R still mends it, but no row offers it while other
## things burn (vision, 24 Dec: "REPAIR the REACTOR (99 %)").
const TRIFLE := 0.9

func trifle(ship: Node, i: int) -> bool:
	return ship.hp[i] > ship.max_hp[i] * TRIFLE and not ship.ghost[i] and not key_down(Keybinds.key("fix")) and ShipSystems.in_fight(ship, arena)


func _key_targets(ship: Node, target: int) -> Dictionary:
	var out := {}
	var me := _my()
	var friendly: bool = Hulk.ours(ship, int(me.get("team", -1)))
	if friendly:
		var st: String = arena.nearest_free_seat(ship, _walk_pos) if ship.wreck < 0.0 else ""
		if st != "":
			var mods: Array = Interior.tiles(ship).get(Interior.seat_tile(ship, st), [])
			if not mods.is_empty():
				out["man"] = mods[0]
		var use: Dictionary = Interior.use_action(ship, _walk_pos, me, arena.crew, multiplayer.get_unique_id())
		if use.get("module", -1) >= 0:
			out["use"] = use.module
	if not fix_now.is_empty() and fix_now[0] in ["part", "charge", "array"]:
		if not friendly or fix_now[0] != "part" or not trifle(ship, fix_now[1]):
			out["fix"] = fix_now[1]
	elif not fix_now.is_empty():
		out["fix_at"] = fix_now   # a door, a fire, a hole, a probe
	return out


func _in_reach(t: Vector3i) -> bool:
	var c := Interior.tile_center(t)
	return Vector2(c.x - _walk_pos.x, c.z - _walk_pos.z).length() <= Interior.REACH


## Standing in a working, loaded pod bay of your own ship (USE launches).
## Standing on your teleporter or docking spike, or at either end of an open
## docking passage (Boarding).
func _on_boarding_spot() -> bool:
	var ws = arena.ships.get(_my().get("walk", 0))
	if ws == null or _my().get("carry", 0) == 1:
		return false
	var tile := Interior.tile_of(_walk_pos)
	for e in arena.docks_view:
		if e[0] == ws.ship_id and Vector3i(e[1]) == tile:
			return true
	var part := Boarding.part_at(ws, tile)
	if part >= 0 and FabGear.takes(ws, part, str(_my().get("item", {}).get("kind", ""))):
		return false   # a seed in your hands goes into the empty seeder (hold)
	return ws.team == _my().get("team", -1) and part >= 0


func _on_pod_bay() -> bool:
	return _pod_bay() >= 0


var _pod_tap := 0.0      # s a tap waits for the pod to land again
var _pod_hold := -1.0   # s the key is held at a pod that would kill you, -1 = not


## Fire the pod where you look; you then steer it with the mouse.
func _fire_pod() -> void:
	_pod_hold = -1.0
	_pod_tap = 0.0
	var aim := PodSight.aim(self, arena.ships[_my().walk])
	_aim_yaw = atan2(-aim.x, -aim.z)
	_aim_pitch = asin(clampf(aim.y, -1.0, 1.0))
	_call("launch_pod", [aim])


## At a loaded pod the window from outside is its sight.
func _step_pod_sight(delta: float) -> void:
	var bay := _pod_bay() if int(_my().get("carry", 0)) == 0 else -1
	PodSight.at_pod(arena, self, arena.ships.get(_my().get("walk", 0)), bay)
	if _pod_tap > 0.0:   # it says that it lands and just this moment it would not: it leaves the moment it does
		_pod_tap -= delta
		if PodSight.on and not PodSight.deadly():
			_fire_pod()
			return
	if _pod_hold < 0.0:
		return
	_pod_hold = _pod_hold + delta if PodSight.on and key_down(Keybinds.key("use")) else -1.0
	if _pod_hold >= PodSight.HOLD:
		_fire_pod()


## The pod bay under your feet aboard your own ship, -1 = none.
func _pod_bay() -> int:
	var ws = arena.ships.get(_my().get("walk", 0))
	if ws == null or ws.team != _my().get("team", -1):
		return -1
	for i in Interior.tiles(ws).get(Interior.tile_of(_walk_pos), []):
		if ws.types[i] == "pod" and ws.hp[i] > 0.0:
			return i
	return -1


## How well a hand shot along `fwd` from `eye` is on a body (its middle at
## `at`): near the line of sight as before, and any line that goes through
## the figure itself counts as on it, so a shot seen to pass through a broad
## shoulder close by never misses (vision, 23 Dec). wide = metres from the
## middle to the shoulder.
static func aim_on(eye: Vector3, fwd: Vector3, at: Vector3, up: Vector3, wide: float, high := 0.9) -> float:
	var to := at - eye
	var dot := to.normalized().dot(fwd)
	var along := to.dot(fwd)
	if along <= 0.0:
		return dot
	var off := fwd * along - to
	var rise := off.dot(up)
	if absf(rise) <= high and (off - up * rise).length() <= wide:
		return maxf(dot, 0.98)
	return dot


## Shoulder of a crew figure from its middle, a hand's width of margin on top.
static func shoulder(race: String) -> float:
	return CrewArt.GIRTH.get(race, CrewArt.GIRTH.human).x + 0.1


func _fire_pistol() -> void:
	var me := _my()
	var best := 0
	var best_dot := 0.97
	var fwd := -_camera.global_basis.z
	for p in arena.crew:
		var c = arena.crew[p]
		if c.team != me.team and c.walk == me.walk and arena.avatar_pos.has(p):
			var ship = arena.ships[me.walk]
			var world: Vector3 = ship.interior.global_transform * (arena.avatar_pos[p][1] as Vector3)
			var d := aim_on(_camera.global_position, fwd, world, ship.interior.global_basis.y.normalized(), shoulder(str(c.get("race", ""))))
			if d > best_dot and Interior.line_of_sight(ship, _walk_pos, arena.avatar_pos[p][1]):
				best_dot = d
				best = p
	# Drones (bot crew bodies) at their seats can be shot the same way.
	var ws = arena.ships.get(me.get("walk", 0))
	var drone := ""
	if ws != null and ws.team != me.get("team", -1) and ws.interior and "_machines" in ws.interior:
		for m in ws.interior._machines:
			if m == null:
				continue
			var fig = m.get("drone")
			if fig != null and fig.visible and m.get("drone_live", false):
				var d2 := aim_on(_camera.global_position, fwd, Interior.place_of(fig) + Vector3(0, 0.8, 0), ws.interior.global_basis.y.normalized(), 0.5)
				var seat_at := Interior.tile_center(Interior.seat_tile(ws, str(m.get("seat", ""))))
				if d2 > best_dot and Interior.line_of_sight(ws, _walk_pos, seat_at):
					best_dot = d2
					drone = str(m.get("seat", ""))
	var bay := -1
	if ws != null and ws.team != me.get("team", -1):
		for i: int in ws.house_drones:
			if OutDrones.is_out(ws.house_drones[i].kind):
				continue
			var at: Vector3 = ws.house_drones[i].at
			var d3 := aim_on(_camera.global_position, fwd, ws.interior.global_transform * at, ws.interior.global_basis.y.normalized(), 0.5)
			if d3 > best_dot and Interior.line_of_sight(ws, _walk_pos, at):
				best_dot = d3
				bay = i
	if bay >= 0:
		_call("shoot_bay_drone", [ws.ship_id, bay])
	elif drone != "":
		_call("shoot_drone", [ws.ship_id, drone])
	elif best != 0:
		_call("shoot_crew", [best])


## What breaking part i does beyond the damage, for a boarder ("" = nothing
## special): the last medbay ends respawns aboard, the last cockpit or reactor the
## ship, and everybody in it (combat_ship._check_destroyed; a base goes on without).
static func sabotage_why(s: Node, i: int) -> String:
	if s.hp[i] <= 0.0 or not s.alive:
		return ""
	var last: bool = s.count_brains() == 1 if s.types[i] in Defs.BRAINS else Defs.family(s.types[i]) == "reactor" and s.count_alive("reactor") == 1
	if last and not s.design.get("base", false):
		return "destroys the ship, and you with it"
	if Defs.family(s.types[i]) in Respawn.STATIONS:
		for k in s.types.size():
			if k != i and s.hp[k] > 0.0 and not s.ghost[k] and Defs.family(s.types[k]) in Respawn.STATIONS:
				return ""   # another one still takes people in
		return "stops respawns aboard"
	return ""


## The room you stand in is switched off: its one cause, in the ship bar's own
## words ("MEDBAY: OFF 14 s · ION", "HALBERD BEAM: TOO FEW CREW").
func _off_line(ship: Node) -> String:
	var col: Array = Interior.tiles(ship).get(Interior.tile_of(_walk_pos), [])
	if ship_bar == null or ship_bar._ship != ship or ship.wreck >= 0.0 or col.is_empty():
		return ""
	var i: int = col[0]
	if ship.hp[i] <= 0.0 or ship.is_online(i) or Interior.is_structure(ship.types[i]):
		return ""
	var why: String = ship_bar._why_off(i)
	if (why == "NO PILOT" or why == "TOO FEW CREW" and not ship.helm_manned) and (ship.types[i] in Defs.BRAINS or ship.seat_of[i] != ""):
		return ""   # the seat's own line offers it: a gun runs as soon as you sit at it, pilot or not
	if SeatFirst.on and not why in ["OFF", "HACKED"] and ship.seat_of[i] not in ["", "helm"] and ship.cp_group(ship.types[i]) == "guns":
		return ""   # the seat's own row says whether it fires
	if why in ["OFF", "HACKED"]:
		why = ship_bar.off_row(why, 1, 1, ShipSystems.off_secs(ship, i), "" if why == "HACKED" else ShipSystems.off_cause(ship, i))
	return "%s: %s" % [Interior.place_name(ship.types[i]), why]


## The fabricator says what it makes, needs and holds while you stand at it.
func _fab_line(ship: Node, me: Dictionary) -> String:
	if ship.count_alive(Fabricator.PART) == 0:
		return ""
	for i in ship.types.size():
		if Fabricator.is_fab(ship, i) and Interior.in_reach(ship, _walk_pos, i):
			return Fabricator.line(ship, i, str(me.get("item", {}).get("kind", "")))
	return ""


## More of it, one line each: strange matter's warning and switch, or an empty
## seeder you stand at.
func _fab_more(ship: Node, me: Dictionary) -> Array:
	var holding := str(me.get("item", {}).get("kind", ""))
	for i in ship.types.size():
		if Fabricator.is_fab(ship, i) and Interior.in_reach(ship, _walk_pos, i):
			return Fabricator.strange_lines(ship, i, holding)
		if FabGear.seedless(ship, i) and ship.hp[i] > 0.0 and holding != FabGear.SEED and Interior.in_reach(ship, _walk_pos, i):
			return ["SEEDER EMPTY: needs a Strange seed"]
		if holding == WarheadDock.ITEM and Warhead.roofed(ship, i) and Interior.in_reach(ship, _walk_pos, i):
			return [WarheadDock.ROOF]
	return []


func _walk_hud(ship: Node, target: int) -> String:
	var me := _my()
	var friendly: bool = Hulk.ours(ship, me.team)
	var hulk: bool = ship.wreck >= 0.0
	# One {fix} row, for what {fix} does now: a boarder's live charge, then a shut
	# door, then the part (combat_arena.work's order).
	var job := Interior.fix_job(ship, _walk_pos, _face_yaw, friendly)
	var shut: Array = [job.door] if job.has("door") and not friendly else []
	var mends: bool = friendly and job.has("door")
	var defuses: bool = not friendly and target >= 0 and ship.types[target] == "charge" and ship.hp[target] > 0.0
	var breaks_door: bool = not defuses and not shut.is_empty() and ship.doors.get(shut[0], 0) == Interior.DOOR_CLOSED
	if breaks_door or mends:
		target = -1
	# SIMPLE: only what you can act on right here; the rest is in F1 help.
	var brief := Clarity.compact()
	var armed: bool = not friendly and ship.team != Finds.TEAM and ship.count_alive("charge") > 0
	if armed and _aboard_told != ship.ship_id and not lesson_hushes("charges_aboard"):
		_show_notice(Keybinds.fmt(CHARGES_ABOARD))
	_aboard_told = ship.ship_id if armed else (0 if friendly else _aboard_told)
	var lines := []
	if brief:
		lines.append("INSIDE  %s %s   health %d   air %d %%%s   F1 help" % ["your" if friendly else "ENEMY SHIP", ship.display_name(), roundi(me.hp),
			roundi(ship.oxygen), "  LOW AIR!" if ship.oxygen < Hazards.O2_DANGER else ""])
	else:
		lines.append("INSIDE  %s %s   Your health %d" % ["your" if friendly else "ENEMY SHIP (boarding)", ship.display_name(), roundi(me.hp)])
	if not brief: lines.append("Hull %d %%   Shield %d   Reactor %s   Oxygen %d %%%s" % [roundi(ship.health_fraction() * 100), roundi(ship.shield_hp), "OK" if ship.has_power() else "DOWN",
		roundi(ship.oxygen), "  LOW AIR!" if ship.oxygen < Hazards.O2_DANGER else ""])
	if me.has("over") and arena.ships.has(int(me.over[0])):   # on the way to another ship at the dock
		lines.append("TO YOUR %s IN %d s: walk away to stay here" % [str(arena.ships[int(me.over[0])].design.name).to_upper(), maxi(1, ceili(float(me.get("hold", 0.0)) - arena.crew_age()))])
	if not ship.fires.is_empty() or not ship.breaches.is_empty():
		lines.append("ALERT: %d fire(s), %d hull breach(es)" % [ship.fires.size(), ship.breaches.size()])
	# One key per kind of job (G): man, use, hold fix (Keybinds).
	var ext: bool = me.get("item", {}).get("kind", "") == "extinguisher"
	var hz: String = Hazards.work_label(ship, _walk_pos, ext, _face_yaw) if friendly else ""
	if hz == "" and friendly:
		hz = ShipSystems.work_label(ship, _walk_pos)
	if hz == "" and friendly and not key_down(Keybinds.key("fix")):
		# A fire or breach on your deck outranks a part repair here (QA r15/16);
		# while R is held the row says what R is really doing.
		# Vision R16: any fire or breach on your deck names the R row; a part
		# job wins only when you are nearer to it than to the hole AND face it.
		var other_d := INF
		var facing := false
		if target >= 0:
			var pt: Vector3 = Interior.near_cell_point(ship, target, _walk_pos)
			var to := pt - _walk_pos
			other_d = Vector2(to.x, to.z).length()
			var nose := Vector3(-sin(_face_yaw), 0, -cos(_face_yaw))
			facing = other_d < 0.5 or nose.dot(Vector3(to.x, 0, to.z).normalized()) > Hazards.FACING_DOT
		hz = Hazards.near_label(ship, _walk_pos, other_d, facing)
	if friendly and not brief:
		lines.append("Gun power %d %%   Shield power %d %%" % [roundi(ship.fuel), roundi(ship.shield_power)])
	if hulk:
		# Aboard a wreck: the one thing between you and the ship (Hulk.needs).
		var tl := Hulk.take_line(ship, int(me.team), _walk_pos)
		if tl != "" and not me.has("capture"):
			var at_helm: bool = arena.nearest_free_seat(ship, _walk_pos) == "helm"
			lines.append("{man}: take the %s (%d s)" % [ship.display_name(), roundi(Defs.CAPTURE_HOLD)] if at_helm and Hulk.needs(ship).is_empty() else tl)
	# "Leave: follow the arrow" stands over you: no key here may say stay (QA r54).
	var out: bool = friendly and not hulk and walk_hud != null and walk_hud.leaving
	var seat_told := false   # the key says how its guns that are off come on
	if friendly and not hulk and not out:
		var st: String = arena.nearest_free_seat(ship, _walk_pos)
		if st != "":
			lines.append(helm_row(ship) if st == "helm" else SeatFirst.row(ship, st))
			seat_told = st != "helm" and HelmLines.fires_by_hand(ship, st) != ""
		else:
			var ask_row := SeatSwap.row(arena, multiplayer.get_unique_id(), ship, _walk_pos)
			if ask_row != "":
				lines.append(ask_row)
	# At a ladder: one row naming where each key takes you (G split F from
	# the ladders; vision: "[SPACE] up to DECK +1   [C] down to DECK -1").
	var lt := Interior.tile_of(_walk_pos)
	var lad := []
	if Interior.has_ladder(ship, lt, 1):
		lad.append(["{ladder_up}", "up to " + DesignLib.deck_name(lt.y + 1)])
	if Interior.has_ladder(ship, lt, -1):
		lad.append(["{ladder_down}", "down to " + DesignLib.deck_name(lt.y - 1)])
	if not lad.is_empty():
		var row: String = lad[0][0] + ": " + lad[0][1]
		if lad.size() > 1:
			row += "\t" + lad[1][0] + "\t" + lad[1][1]
		lines.append(row)
	if ext and (ship.fires.is_empty() or _crew_overlay == null or ship.fires.keys().any(func(f): return not _crew_overlay._kills(ship, f))) \
			and Hazards.at_hand(ship, _walk_pos, _face_yaw).get("kind", "") != "fire":   # else its own row says it
		# {fix} does another job out of the fire's reach (QA r54: it built the armour).
		lines.append("EXTINGUISHER in hand: " + ("go to the fire" if not ship.fires.is_empty() else "{use} at its cabinet puts it back"))
	var use: Dictionary = Interior.use_action(ship, _walk_pos, me, arena.crew, multiplayer.get_unique_id()) if friendly else {}
	# Flight School: a step may hush prompts that would contradict its card.
	# "do@family" hushes it only at that kind of part ("econ_put@cargo").
	if not use.is_empty() and arena.tutorial:
		var q: Array = arena.tutorial.step().get("quiet", [])
		var m: int = int(use.get("module", -1))
		var at: String = str(use.get("do", "")) + "@" + (Defs.family(ship.types[m]) if m >= 0 and m < ship.types.size() else "")
		if str(use.get("do", "")) in q or at in q:
			use = {}
	var vault: String = arena.match_rules.vault_prompt(ship, _walk_pos, me.get("team", -1)) if use.is_empty() and arena.match_rules else ""
	var on_hatch: bool = friendly and use.is_empty() and _on_own_hatch()
	var on_spot: bool = not on_hatch and not _on_pod_bay() and _on_boarding_spot()
	if on_spot:
		use = {}   # {use} works the pad, the spike or the seeder before anything else here
	if vault != "" and _hold_key == "core" and key_down(Keybinds.key("use")) and not "put your Core back" in vault:
		vault = "Hold {use}: keep holding: the Core comes loose"
	if vault != "":
		lines.append(vault)
	var off_line := _off_line(ship) if friendly and not seat_told else ""
	if not use.is_empty() and not (off_line != "" and use.has("bay")):   # the room's cause is said once
		lines.append(use.text)
	if off_line != "":
		lines.append(off_line)
	if on_spot:
		var spot := Boarding.spot_line(arena, ship, Interior.tile_of(_walk_pos), int(me.get("team", -1)))
		if spot != "" and (off_line == "" or spot.begins_with("{use}")):
			lines.append(spot)
	var fab_line := _fab_line(ship, me) if friendly and off_line == "" else ""
	if fab_line.contains("ready: take") and use.get("do", "") == "econ_take":
		fab_line = ""   # the E line above says it
	var fab_more := _fab_more(ship, me) if friendly else []
	if fab_line != "" or not fab_more.is_empty():
		if fab_line != "":
			lines.append(fab_line)
		lines.append_array(fab_more)
	elif on_hatch:
		# The door prompt read here before, but {use} on a hatch takes you
		# outside (AT A GLANCE review: the picture must show what E does).
		lines.append("{use}: step outside (airlock, no air lost)")
	if hz != "":
		lines.append(hz)
	elif mends:
		lines.append("Hold {fix}: MEND %s" % Interior.door_name(ship, job.door, _walk_pos))
	elif target >= 0 and not out and not (hulk and ship.hp[target] >= ship.max_hp[target]):
		var t: String = Defs.family(ship.types[target])
		var doom: float = ship.part_doom(target) if ship.has_method("part_doom") else 0.0
		if friendly and ship.part_gone(target) and ship.battle_left > 0.0:
			# G: lost parts are not rebuilt mid battle.
			# One rule, one wording (vision 18 Dec rebuild-line ruling).
			lines.append("%s LOST: rebuild after the fight (calm in %d s)" % [Interior.part_name(ship.types[target]).to_upper(), ceili(ship.battle_left)])
		elif friendly and ship.part_gone(target) and Economy.current and not Economy.current.can_rebuild(ship, target, int(me.get("team", -1))):
			lines.append("%s LOST: not enough parts to rebuild" % Interior.part_name(ship.types[target]).to_upper())
		elif friendly and ship.part_gone(target):
			lines.append("%s LOST: hold {fix} to rebuild (costs parts)" % Interior.part_name(ship.types[target]).to_upper())
		elif friendly and RefitYard.in_yard(ship) and RefitYard.unmade(ship, target):
			# A person can build it, and the yard is done sooner by it (vision asked, 29 Dec).
			var room: String = Interior.part_name(ship.types[target])
			if ship.hp[target] <= 0.0 and Economy.current and not Economy.current.can_rebuild(ship, target, int(me.get("team", -1))):
				lines.append("%s NOT BUILT YET: the store lacks the goods" % room.to_upper())
			else:
				lines.append("Hold {fix}: BUILD the %s%s, then the yard is done sooner" % [room, "" if key_down(Keybinds.key("fix")) else " (%d %%)" % roundi(100.0 * ship.hp[target] / maxf(ship.max_hp[target], 1.0))])
		elif not friendly and ship.types[target] == "charge" and ship.hp[target] > 0.0:
			lines.append("Hold {fix}: DEFUSE the charge" + (": it calls the blast off" if ship.charge_hold > 0.0 else ""))
		else:
			# One value, said once (QA r11: 2% over the head, 1% here): while
			# the key is held the bar over your head carries the number.
			var pct := "" if key_down(Keybinds.key("fix")) else " (%d %%)" % roundi(100.0 * ship.hp[target] / maxf(ship.max_hp[target], 1.0))
			if not friendly:
				pct = pct.replace(" %)", " % left)")
			var why := sabotage_why(ship, target) if not friendly else ""
			if why != "":
				lines.append("Hold {fix}: break the %s%s: %s" % [Interior.part_name(ship.types[target]), pct, why])
			elif (not friendly and not lesson_hushes("sabotage")) or (friendly and not trifle(ship, target)): lines.append("Hold {fix}: %s the %s%s%s" % ["break" if not friendly else ("BUILD" if ship.ghost[target] else "REPAIR"), Interior.part_name(ship.types[target]), pct,
			("   BREAKING UP: more hits and it is gone" if doom > 0.0 and friendly else "")])
	# A Crystal's closed room, from either side; and the Crystal's own key.
	var sealed: int = RoomSeal.near(ship, _walk_pos)
	var seal_line := ""
	if sealed >= 0:
		var inside: bool = ship.sealed.get(Interior.tile_of(_walk_pos), -1) == sealed
		seal_line = "CRYSTAL WALL · nobody gets in for %d s%s" % [ceili(ship.seal_left.get(sealed, 0.0)), ", you can leave" if inside else ""]
		lines.append(seal_line)
	elif Skill.race(me).has("seal") and arena.seal_wait <= 0.0 and RoomSeal.room_at(ship, Interior.tile_of(_walk_pos)) >= 0:
		lines.append("{race}: close this room for %d s, nobody gets in" % roundi(RoomSeal.SECS))
	if not brief: lines.append("WASD walk  Mouse look  {man} man a station  {use} use / pick up  Hold {fix} fix  {ladder_up}/{ladder_down} ladder up/down  Hold {peek_deck}/{peek_up} deck below/above  {use} at a door opens it  Click pistol  Wheel zoom")
	if friendly:
		var on_pod := false
		for i in Interior.tiles(ship).get(Interior.tile_of(_walk_pos), []):
			if ship.types[i] == "pod" and ship.hp[i] > 0.0:
				on_pod = true
		if on_pod:
			var pod_row := _pod_hint(ship)
			if pod_row != "":
				lines.append(pod_row)
		elif not brief:
			lines.append("To board an enemy: carry a battery ({use}) to the BOARDING POD room, {use} there launches")
		var door: Array = Interior.use_door(ship, _walk_pos, _face_yaw) if use.get("module", -1) < 0 and not on_hatch and not on_spot and seal_line == "" and vault == "" else []
		if not door.is_empty() and ship.has_method("door_locked") and ship.door_locked(door[0]):
			# Lockdown bolt: say at once that our own crew still pass.
			lines.append("LOCKED · you pass in %d s, boarders need %d s" % [roundi(Defs.LOCK_PASS), roundi(Defs.LOCK_BREAK)])
			lines.append("Hold {door}: UNLOCK")
		elif brief:
			if not door.is_empty():
				lines.append("{door}: %s%s" % ["open this door to space" if _shut_to_space(ship, door[0]) else ("open " if ship.doors.get(door[0], 0) == Interior.DOOR_CLOSED else "close ") + Interior.door_words(ship, door[0], _walk_pos), ", hold to LOCK" if _can_lock(ship, door[0]) else ""])
		else:
			if not door.is_empty():
				lines.append("{door}: %s %s%s (closed doors stop boarders, fire and air)" % ["open" if ship.doors.get(door[0], 0) == Interior.DOOR_CLOSED else "close", Interior.door_words(ship, door[0], _walk_pos), ", hold to LOCK" if _can_lock(ship, door[0]) else ""])
	else:
		var taking: bool = me.get("capture") is Dictionary and int(me.capture.get("ship", 0)) == ship.ship_id
		var fix_line := func(l): return str(l).begins_with("Hold {fix}: break the")
		var hauling: bool = arena.match_rules != null and arena.match_rules.carries_core(multiplayer.get_unique_id())
		if taking or (hauling and not breaks_door):
			# One thing to do while you take the ship: stay (capture_hud says it).
			# With their Core in your arms: get out, so no offer to break things but
			# the shut door before you (24 Dec: the way out was behind it, unsaid).
			lines = lines.filter(func(l): return not fix_line.call(l))
		elif breaks_door:
			# R breaks the door first (arena.work order), so it is the only R line.
			lines = lines.filter(func(l): return not fix_line.call(l))
			if key_down(Keybinds.key("fix")):
				lines.append("Hold {fix}: BREAK %s" % Interior.door_name(ship, shut[0], _walk_pos, ship.door_locked(shut[0])))   # the bar over your head counts
			elif ship.door_locked(shut[0]):
				lines.append("Hold {fix}: BREAK %s (%d s)" % [Interior.door_name(ship, shut[0], _walk_pos, true), ceili(Defs.LOCK_BREAK / Skill.rate(me, "fight") * (1.0 - float(ship.door_work.get(shut[0], [0, false])[0]) / 100.0))])
			else:
				lines.append("Hold {fix}: BREAK %s (%d s)" % [Interior.door_name(ship, shut[0], _walk_pos), roundi(Defs.DOOR_HP / Defs.SABOTAGE_RATE / Skill.rate(me, "fight"))])
		var est: String = arena.nearest_free_seat(ship, _walk_pos)
		if est == "helm" and ship.team != Finds.TEAM:
			# Capture route B (vision wording): the cockpit of an enemy ship.
			var cap = me.get("capture")
			if cap is Dictionary and int(cap.get("ship", 0)) == ship.ship_id:
				pass   # the big plate (capture_hud) says it
			elif DronesLeft.row(arena, ship, _walk_pos) != "":
				pass   # the row below says how many and where
			else:
				# Whoever is aboard: that is told only to whoever tries to take it, and
				# never whether it is a player (vision, 24 and 29 Dec; arena.capture_block).
				lines.append("{man}: take this ship (%s)" % Clarity.brain_word(ship))
		if ship.team == Finds.TEAM:
			# Galaxy find: say on the spot what to do with it (vision: a lone
			# newcomer must manage the whole chain).
			lines.append("ABANDONED SHIP: nobody owns it. {man} in its cockpit to claim it for your team")
			lines.append("Then fly it home and finish the see-through (unbuilt) parts at your Outpost's dock")
		elif not taking and not hauling:
			var left := DronesLeft.row(arena, ship, _walk_pos)
			if left != "":
				lines.append(left)
			# A key only in a cap, and only where it works (vision, 24 Dec).
			# Never "shoot crew": it would tell that people are aboard (vision, 24 Dec).
			lines.append("CLICK: shoot" if lesson_hushes("sabotage") or lines.any(func(l): return str(l).begins_with("Hold {fix}")) else "CLICK: shoot, or step to a machine to break it")
	if key_down(Keybinds.key("fix")) and _fix_mem.done:
		lines = lines.filter(func(l): return not (str(l).begins_with("Hold {fix}") or str(l).contains("hold {fix} to") or str(l).begins_with(Keybinds.fmt("Hold {fix}: "))))
		lines.append("DONE: let go of {fix}")
	for k in lines.size():
		lines[k] = Keybinds.fmt(str(lines[k]))
	if brief:
		# Compact views: the walk HUD draws status chips and key caps at the
		# screen edges (clarity/walk_hud.gd); the text block stays empty.
		var acts := []
		for k in range(1, lines.size()):
			var ln: String = lines[k]
			if ln.begins_with("ALERT:"):
				continue
			var c := ln.find(": ")
			if c > 0 and c <= 8 and not ln.begins_with("DONE:") and ln != off_line:   # a cap is a key, nothing else (vision, 24 Dec)
				acts.append([ln.substr(0, c), ln.substr(c + 2)])
			else:
				acts.append(["", ln])
		if friendly and ship.design.get("base", false) and arena.economy:
			# Respawned at base (G: no free ship): the way back into the fight.
			# With nothing wrong here it is what you want: the first row (vision, 28 Dec).
			var ways: String = arena.economy.rejoin_hint(int(me.get("team", 0)))
			var team := int(me.get("team", 0))
			acts.insert(0 if _crew_overlay.calm_base(ship) else acts.size(), ["Y", ways])
			if not me.has("over") and _crew_overlay.troubles_said.is_empty() and BaseRaid.on(arena, ship, team) and BaseRaid.raided(arena, ship) and BaseRaid.reaching(arena, ship).is_empty():
				acts.push_front(["", BaseRaid.NO_GUN])   # why the arrow has gone (vision, 29 Dec)
		walk_info = {"ship": ship.ship_id, "friendly": friendly, "hp": me.get("hp", 100.0), "acts": acts}
		return ""
	walk_info = {}
	return "\n".join(lines).replace("\t", "   ")


## Small screens: if globe + status lines + supply strip do not fit above
## the seat line, the status lines and the supply strip move to a second
## column right of the globe (below the ship header).
var _status_h := 0.0
var _shot_info := "--shot-info" in OS.get_cmdline_user_args()
var _last_ug := 0.0   # where the status lines started last frame

func _fit_left_column() -> void:
	Clarity.supply_at = Vector2(-1, -1)
	if not (_split_on() or (Clarity.gun_pov and Clarity.at_gun)) or not _globe.visible or supply_bars == null:
		_last_ug = Clarity.under_globe
		return
	if arena.galaxy != null:
		_status_h = maxf(0.0, Clarity.under_globe_next - _last_ug)
	else:
		_status_h = 0.0
	var sup_h: float = supply_bars.size.y + 8.0 if supply_bars.visible else 0.0
	var limit: float = _hud.position.y - 6.0
	if Clarity.map_open and arena.galaxy != null:
		# The map takes the room beside the globe and the bars below are away.
		limit = get_viewport().get_visible_rect().size.y - 12.0
	if Clarity.under_globe + _status_h + sup_h <= limit:
		_last_ug = Clarity.under_globe
		return
	var x2: float = _globe.position.x + _globe.size.x + 12.0
	var y2: float = maxf(86.0, _globe.position.y)
	var card := Clarity.card_rect()
	if card.size.x > 0.0 and card.position.x < x2 + 320.0 and card.end.x > x2:
		y2 = maxf(y2, card.end.y + 8.0)   # never under the tutorial card
	if supply_bars.visible:
		Clarity.supply_at = Vector2(x2, y2)
		y2 += supply_bars.size.y + 10.0
	if Clarity.under_globe + _status_h > limit:
		Clarity.under_globe = y2 + 14.0
		Clarity.under_globe_x = x2 + 8.0
	_last_ug = Clarity.under_globe


## What a hurt part of your own ship means, " · no thrust", as the ship bar says it.
func part_trouble(ship: Node, m: int) -> String:
	var word: String = ship_bar.part_word(ship, m) if ship_bar != null else ""
	return " · " + word if word != "" else ""


func _split_on() -> bool:
	return _split != null and _split.visible


func _cursor_aims() -> bool:
	return _split != null and _split.cursor_aims(_my().get("seat", ""))


func _clarity_key(k: int) -> void:
	match k:
		KEY_F1:
			_show_help = not _show_help
			Clarity.hint_t = 0.0   # F1: the key hints come back
			return
		KEY_F2:
			Clarity.view = (Clarity.view + 1) % Clarity.VIEW_NAMES.size() as Clarity.View
			_freed_once = false
			if not Clarity.split():
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_show_notice("View: " + Clarity.VIEW_NAMES[Clarity.view])
		KEY_F3:
			Clarity.damage_fx = not Clarity.damage_fx
			_show_notice("Damage smoke and fire: " + Clarity._on(Clarity.damage_fx))
		KEY_F4:
			Clarity.trails = not Clarity.trails
			_show_notice("Shot trails and hit pins: " + Clarity._on(Clarity.trails))
		KEY_F5:
			Clarity.incoming = not Clarity.incoming
			_show_notice("Incoming volley warning: " + Clarity._on(Clarity.incoming))
		KEY_F8:
			if Clarity.simple():
				# off -> small -> big -> off
				if Globe.off_in_simple:
					Globe.off_in_simple = false
					Globe.big = false
				elif not Globe.big:
					Globe.big = true
				else:
					Globe.off_in_simple = true
			else:
				Globe.big = not Globe.big
		KEY_F9:
			Globe.north_up = not Globe.north_up
			_show_notice("Sensor globe: " + ("north up (same for the whole team)" if Globe.north_up else "turns with your heading"))
		KEY_F7:
			if not multiplayer.is_server():
				_show_notice("Only the host can change shot speed")
				return
			var i := Clarity.SPEEDS.find(float(Net.settings.get("shot_speed", 1.0)))
			Net.set_setting("shot_speed", Clarity.SPEEDS[(i + 1) % Clarity.SPEEDS.size()])
		KEY_F6:
			Clarity.panel_size = (Clarity.panel_size + 1) % 3
			_show_notice("Panel size: " + Clarity.PANEL_NAMES[Clarity.panel_size])
	_place_panels.call()


func _strafe_keys() -> String:
	var a := OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(KEY_Z))
	var b := OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(KEY_X))
	return "%s/%s" % [a, b]


func _aim_dir(ship: Node) -> Vector3:
	if _cursor_aims() and _split.aim_point != null:
		var turret := _turret_pos(ship, _my().get("seat", ""))
		var d: Vector3 = _split.aim_point - turret
		if d.length() > 0.5:
			# Keep the turret view angles in step, for when you switch views.
			var local_d: Vector3 = (ship.global_basis.inverse() * d).normalized()
			_aim_yaw = atan2(-local_d.x, -local_d.z)
			_aim_pitch = asin(clampf(local_d.y, -1.0, 1.0))
			return d.normalized()
	var local := Basis.from_euler(Vector3(_aim_pitch, _aim_yaw, 0.0)) * Vector3.FORWARD
	return (ship.global_basis * local).normalized()


func _update_view(ship: Node, seat: String) -> void:
	if _headless:
		return
	_view_ship = weakref(ship)
	_view_seat = seat
	if not Smooth.on:
		_place_camera(ship, seat, get_physics_process_delta_time())
	_hud.text = _hud_text(ship, seat)


## On foot: [interior weakref, camera in interior space, forward in interior
## space]; placed on the tick and again every drawn frame with Smooth on.
var _walk_cam_at: Array = []


func _walk_camera_place() -> void:
	if _walk_cam_at.is_empty():
		return
	var inside = _walk_cam_at[0].get_ref()
	if inside == null or not inside.is_inside_tree():
		return
	var x: Transform3D = Smooth.xf(inside)
	_camera.global_position = x * _walk_cam_at[1]
	var fwd: Vector3 = x.basis.orthonormalized() * _walk_cam_at[2]
	# Set the basis from the direction itself, never via look_at(position +
	# fwd): far out (galaxy coordinates in the 100 km range) the one metre
	# added is lost in float precision and look_at fails ("origin and target
	# are in the same position", QA r14: 114 errors).
	var up: Vector3 = x.basis.y.normalized()
	if fwd.length_squared() < 1e-8 or absf(fwd.normalized().dot(up)) > 0.999:
		return
	_camera.global_basis = Basis.looking_at(fwd.normalized(), up)


## With Smooth on the camera moves every drawn frame (in _process) on the
## interpolated ship, not on the physics tick.
var _view_ship: WeakRef
var _view_seat := ""


func _place_camera(ship: Node, seat: String, delta: float) -> void:
	if seat == "helm":
		if not _split_on():
			_camera.global_transform = pilot_cam(ship, delta)
	else:
		var turret := _turret_pos(ship, seat, true)
		var dir := _aim_dir(ship)
		var up: Vector3 = Smooth.xf(ship).basis.y
		if overlooks(ship, seat):
			room.place(_camera, ship, delta)
			return
		# From just over the gun (G Q30): your eye sits behind and above the
		# barrel, so the crosshair is where it shoots.
		var u := Unit.CELL / 3.0   # tuned on 3 m cells; follows the grid unit
		var pos := turret - dir * (3.0 if Clarity.gun_pov else 6.0) * u * _zoom + up * (3.2 if Clarity.gun_pov else 1.6) * u * (-1.0 if ControlLinks.hangs(ship, _turret_part(ship, seat)) else 1.0)
		_camera.global_position = pos
		if absf(dir.dot(up)) < 0.99:
			_camera.global_basis = Basis.looking_at(dir, up)   # never look_at(pos + dir): over 100 km out the metre is lost and the view stands still (QA r66)


## The control room's eye: the linked gun it looks from (vision 25 Dec). It stays
## until that gun can no longer bear on the target (with no target: where you
## point), and it never moves twice within EYE_HOLD.
const EYE_HOLD := 3.0
var gun_sight: Control
var piece_line: Control      # the outline of the piece a person cuts by hand
var _room_eye := -1
var _room_eye_ship := 0
var _room_eye_t := -99.0

## A control room that runs no gun and no mining laser sees the whole fight from outside its ship, and
## a click marks what the crew's guns go for (vision, 29 Dec).
const OVER_BACK := 4.7   # radii of the ship behind it
const OVER_UP := 1.1     # and above it

var room := preload("res://scripts/combat/room_view.gd").new(self)
## The same view for somebody who is dead and waits (vision, 29 Dec: the enemy's
## corners and his name lay across our own burning ship).
var dead_room := preload("res://scripts/combat/room_view.gd").new(self)

## The ship of your own team you look at while you wait to wake; null when you have a
## body, a pod, or your team is out (Watching has its own rules).
func waits_at() -> Node:
	var me := _my()
	if dead_watch == null or not is_instance_valid(dead_watch) or not dead_watch.alive or dead_watch.team != int(me.get("team", -1)) \
			or int(me.get("ship", 0)) != 0 or int(me.get("walk", 0)) != 0 or watching.on() or (_kc_rect != null and _kc_rect.visible):
		return null
	return dead_watch

## Where the cross points: in the control room it moves over the picture.
func sight_dir() -> Vector3:
	return _camera.project_ray_normal(get_viewport().get_visible_rect().size * 0.5 + room.cross) if room.on() else -_camera.global_basis.z


## The cross in the picture, px from its middle.
func cross_at() -> Vector2:
	return room.cross if room.on() else Vector2.ZERO


func overlooks(ship: Node, seat: String) -> bool:
	return seat == "control" and ship != null and eye_gun(ship, seat) < 0 and ControlLinks.guns_at(ship, seat).is_empty() and HandCut.lasers(ship).is_empty()


## The part under the sight, or the ship nearest to it when the sight is beside
## one: [ship, part or -1], empty when nobody is near.
const MARK_BESIDE := 0.07   # rad

func under_sight(ship: Node, from := Vector3.INF, dir := Vector3.ZERO) -> Array:
	if dir == Vector3.ZERO:
		from = _camera.global_position
		dir = sight_dir()
	var best: Node = null
	var least := MARK_BESIDE
	for s: Node in arena.ships.values():
		if s.team == ship.team or not Hulk.boardable(s, ship.team) or not s.visible or not Clarity.here(s) or not Clarity.in_sight(ship, s):
			continue
		var to: Vector3 = s.global_position - from
		if to.dot(dir) <= 0.0:
			continue
		var off: float = dir.angle_to(to) - atan2(s.radius, to.length())
		if off < least:
			least = off
			best = s
	if best == null:
		return []
	var part := -1
	var near := Unit.CELL * 2.0
	for i: int in best.types.size() if least <= 0.0 and not BattleStations.no_part(ship, best) else 0:
		if best.part_gone(i):
			continue
		var to: Vector3 = best.global_transform * best.cell_pos(i) - from
		var d := (to - dir * to.dot(dir)).length()
		if Defs.family(best.types[i]) in ["hull", "armor"]:   # a room beside it is what you mean
			d += Unit.CELL
		if d < near:
			near = d
			part = i
	return [best, part]


func _mark_from_control(ship: Node) -> void:
	var hit := under_sight(ship)
	if hit.is_empty():
		_show_notice("Nobody there to mark: put the cross on an enemy")
		return
	_call("declare_tile", [ship.ship_id, hit[0].ship_id, hit[1]])


func eye_gun(ship: Node, seat: String) -> int:
	return _room_eye if seat == "control" and ship.ship_id == _room_eye_ship and _room_eye < ship.types.size() else -1


func eye_reach(ship: Node, from: Vector3) -> float:
	var t = arena.ships.get(ship.target_id)
	return clampf(from.distance_to(t.global_position), 40.0, 2000.0) if t != null and t.alive else 600.0


func _eye_step() -> void:
	var me := _my()
	var ship = arena.ships.get(me.get("ship", 0))
	if ship == null or me.get("seat", "") != "control":
		_room_eye = -1
		return
	var guns := ControlLinks.guns_at(ship, "control")
	var fresh: bool = _room_eye < 0 or _room_eye_ship != ship.ship_id
	if not fresh and _room_eye in guns and (Defs.game_time() - _room_eye_t < EYE_HOLD or _eye_bears(ship, _room_eye)):
		return
	guns.sort_custom(func(a, b): return ship.cell_pos(a).y > ship.cell_pos(b).y)   # the highest sees most
	var best := -1
	for g in guns:
		if _eye_bears(ship, g):
			best = g
			break
	if best < 0:
		if not fresh and _room_eye in guns:
			return   # none can: stay where you are
		best = guns[0] if not guns.is_empty() else -1
	if best == _room_eye and not fresh:
		return
	if not fresh and best >= 0:
		# From the new place at the same point, so the sight stays on it.
		var aim := _aim_dir(ship)
		var d: Vector3 = ship.global_basis.inverse() * ControlLinks.dir_of(ship, best, _room_eye, aim, eye_reach(ship, _turret_pos(ship, "control")))
		_aim_yaw = atan2(-d.x, -d.z)
		_aim_pitch = clampf(asin(clampf(d.y, -1.0, 1.0)), -1.3, 1.3)
	if not fresh and not _headless:
		Sfx.ui("view_moves", Sfx.level("view_moves") + 4.0)   # ui() takes 4 off
	_room_eye = best
	_room_eye_ship = ship.ship_id
	_room_eye_t = Defs.game_time()


## Charge of the volley a click fires now, 1 = ready. The control room waits only for
## those of its guns that could fire at the crosshair (QA 25 Dec): a slow one that
## looks the other way held up the rest.
func seat_charge(ship: Node, seat: String) -> float:
	if seat != "control":
		return ship.seat_full_charge(seat)
	var aim := _aim_dir(ship)
	var reach := eye_reach(ship, _turret_pos(ship, seat))
	var low := 2.0
	for i in ControlLinks.guns_at(ship, seat):
		if ship.hp[i] > 0.0 and ship.is_online(i) and Supply.can_fire(ship, i) and Gunnery.can_bear(ship, i, ControlLinks.dir_of(ship, i, _room_eye, aim, reach)) == "":
			low = minf(low, ship.charges[i] if i < ship.charges.size() else 1.0)
	return low if low <= 1.0 else ship.seat_full_charge(seat)


func _eye_bears(ship: Node, g: int) -> bool:
	if ship.hp[g] <= 0.0:
		return false
	var t = arena.ships.get(ship.target_id)
	var at: Vector3 = (t.global_position - ship.global_transform * ship.cell_pos(g)).normalized() if t != null and t.alive else _aim_dir(ship)
	return Gunnery.can_bear(ship, g, at) == ""


func _turret_pos(ship: Node, seat: String, smooth := false) -> Vector3:
	var x: Transform3D = Smooth.xf(ship) if smooth else ship.global_transform
	var part := _turret_part(ship, seat)
	return x * ship.cell_pos(part) if part >= 0 else x.origin


## A control room that works mining lasers and has a gun, too: while its click cuts,
## or there is nothing to shoot, its seat speaks of cutting, not of the gun (crew,
## 29 Dec: BLOCKED BY OUR HULL stood over a rock its lasers were cutting).
func digs_now(ship: Node, seat: String) -> bool:
	if seat != "control" or HandCut.lasers(ship).is_empty():
		return false
	return click_is_cut(ship, seat) or (nothing_to_shoot(ship) and HandCut.foe(arena, ship, _camera.global_position, _aim_dir(ship)) == 0)


var _cut_press := ""       # what the button now held at the helm began on: "cut" or "fire"
var _cutting := false      # the button now held at the control room cuts
var _cut_at := []          # what a click there cuts, looked up at _cut_then
var _cut_far := false      # ... and ore there that no laser reaches
var _cut_then := -1.0


## What a click at this seat cuts now (HandCut.click), [] = it fires the guns.
## Every word about that button asks here; the button itself asks afresh each tick.
func click_cuts(ship: Node, seat: String, old := 0.1) -> Array:   # (PieceLine and HUD ask it every frame)
	if not seat in HandCut.SEATS or seat == "helm" and pilot_locked():
		return []
	var now := Defs.game_time()
	if now - _cut_then >= old or now < _cut_then:
		_cut_then = now
		var see: Array = pilot_sight(ship) if seat == "helm" else [_camera.global_position, _aim_dir(ship)]
		if seat == "helm" and not HandCut.pilot_may(arena, ship, see[0], see[1]):
			_cut_at = []
			_cut_far = false
			return _cut_at
		_cut_at = HandCut.click(arena, ship, seat, see[0], see[1])
		_cut_far = _cut_at.is_empty() and HandCut.too_far(arena, ship, seat, see[0], see[1])
	return _cut_at


## The pilot's line of sight for cutting: from the eye of the big view through the
## aim ring, which stands on the nose's line as far out as the split view draws it.
## [eye, direction]. (The big view has its own camera, _camera rests meanwhile.)
func pilot_sight(ship: Node) -> Array:
	var cam: Camera3D = _split._cams[0] if _split_on() else _camera
	var t = arena.ships.get(ship.target_id)
	var far: float = ship.global_position.distance_to(t.global_position) if t != null and t.alive else 150.0
	return [cam.global_position, (ship.global_position - ship.global_basis.z * far - cam.global_position).normalized()]


## Ore under the crosshair that no laser reaches: the click does nothing but say so.
func ore_too_far(ship: Node, seat: String) -> bool:
	return seat in HandCut.SEATS and click_cuts(ship, seat).is_empty() and _cut_far


## Whether that button is for cutting: there is something to cut, near or far, or it was
## pressed on something and is still held. The gun is still then.
func click_is_cut(ship: Node, seat: String) -> bool:
	return seat in HandCut.SEATS and (_cutting or not click_cuts(ship, seat).is_empty() or _cut_far)


func _turret_part(ship: Node, seat: String) -> int:
	if eye_gun(ship, seat) >= 0:
		return _room_eye
	if seat == "control":   # no gun of its own: it looks from the mining laser it works by hand
		var cut := HandCut.lasers(ship)
		if not cut.is_empty():
			return cut[0]
	for i in ship.types.size():
		if ship.seat_of[i] == seat:
			return i
	return -1


var _pod_steer_t := 0.0
## Death view: when it started (-1 = alive), which team ship you watch.
var _dead_since := -1.0
var _dead_clock := 0.0   # game seconds spent dead/spectating (physics ticks)
var _last_view_xf := Transform3D()
var _last_view_fov := 70.0
var _last_ship_id := 0
var _last_ship_at := -100.0   # game time you last sat in it (a pod or suit death is not its breakup)
var _dead_hold := false
var _last_ship_pos := Vector3.ZERO
var _last_ship_r := 10.0
## Killcam (G Q32): the last 3 s of the screen, recorded small while you are
## in a fight, played back when you die. Clarity.knob_killcam turns it off.
const KC_SECONDS := 3.0
const KC_FPS := 8.0
const KC_WIDTH := 640
var _kc_frames: Array[Image] = []
var _kc_clock := 0.0
var _kc_at := -1.0          # playback start time (-1 = not playing)
var _kc_rect: TextureRect
var _kc_tex: ImageTexture
var _kc_skip := false
var _kc_vp: SubViewport
var _kc_cam: Camera3D
var _kc_armed := false   # a frame was asked for and can be read back
## The ship the death camera follows (sight radius is measured from it).
var dead_watch: Node = null
var _watch_xf := Transform3D()   # where a watcher's view stood last
var _watch_i := 0
## From dark space into a lit room in one frame is a flash (tools/flash_check.py):
## waking opens your eyes over this long.
const WAKE_FADE := 0.8
var _wake_fade: ColorRect
## Every death takes your view from you: what you saw last fades into the view
## of your ship breaking up, never a hard cut (vision, 24 Dec: a hard cut
## changed the light on 8 % of the screen in one frame).
const DEATH_FADE := 0.4
var _eye: Camera3D            # the camera you look through while alive ...
var _eye_xf := Transform3D()  # ... and where it stood last
var _eye_fov := 70.0
var _death_vp: SubViewport    # one picture from there, only the world, no HUD
var _death_cam: Camera3D
var _death_fade: TextureRect


## The pilot's view closes and the one camera takes over in this very frame,
## before the next tick sets it: without this one frame is black.
func view_closed() -> void:
	_camera.cull_mask = 0xFFFFF & ~Clarity.LAYER_OUTSIDE
	if float(_my().get("dead", 0.0)) > 0.0:
		_fade_from_life()


func _fade_from_life() -> void:
	if _headless or _wake_fade == null or not is_instance_valid(_eye):
		return
	if _death_vp == null:
		_death_vp = SubViewport.new()
		_death_vp.world_3d = get_viewport().world_3d
		_death_cam = Camera3D.new()
		_death_vp.add_child(_death_cam)
		add_child(_death_vp)
		_death_fade = TextureRect.new()
		_death_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_death_fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_death_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_wake_fade.get_parent().add_child(_death_fade)
		_wake_fade.get_parent().move_child(_death_fade, 0)   # over the world, under every word
		_death_fade.texture = _death_vp.get_texture()
	_death_vp.size = Vector2i(get_viewport().get_visible_rect().size)
	_death_cam.global_transform = _eye_xf
	_death_cam.fov = _eye_fov
	_death_cam.near = _eye.near
	_death_cam.far = _eye.far
	_death_cam.cull_mask = CloudHalf.other_view(_eye.cull_mask)
	_death_cam.environment = _eye.environment
	_death_cam.attributes = _eye.attributes
	_death_cam.current = true
	_death_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_death_fade.modulate.a = 1.0
	_death_fade.visible = true
	# Not a tween: the frame in which a ship breaks up is a long one, and half the
	# fade was gone in it, which looks like a cut. No frame counts more than 1/30 s.
	var gone := 0.0
	while gone < DEATH_FADE:
		await get_tree().process_frame
		gone += minf(get_process_delta_time(), 1.0 / 30.0)
		_death_fade.modulate.a = 0.5 + 0.5 * cos(PI * minf(gone / DEATH_FADE, 1.0))
	_death_fade.hide()
var watch_count := 0          # allies Q / E can jump between while dead
var watching: Watching        # the view of a team that is out


## The ship you look from without being aboard: a watcher's, else null.
func watched() -> Node:
	return watching.ship if watching != null and is_instance_valid(watching.ship) else null


## A line that has been read goes, before its time is up.
func news_read(starts: String) -> void:
	if _notice != null and _notice.text.begins_with(starts):
		plates.drop(_notice.text)
		_notice.modulate.a = 0.0


## The team you see with: your own, or the one a watcher looks at.
func eyes() -> int:
	return arena.eyes(multiplayer.get_unique_id())
var respawn_picker: Control   # the death view's list of places to wake (R)


func _update_dead_view(me: Dictionary, delta: float) -> void:
	if _headless:
		return
	if watching.step(me, delta):
		_dead_since = -1.0
		_kc_hide()
		_hud.text = ""
		if _incoming:
			_incoming.text = ""
		dead_watch = watched()
		if _split_on():   # the last place, should this ship go
			_watch_xf = _split._cams[0].global_transform
		if dead_watch != null:
			_dead_cam_at = ["watch", weakref(dead_watch), Vector3.ZERO, Engine.get_physics_frames()]
		elif watching.reading():
			_dead_cam_at = ["hold", weakref(null), Vector3.ZERO, Engine.get_physics_frames()]
		else:
			_dead_cam_at = ["stay", weakref(null), Vector3.ZERO, Engine.get_physics_frames()]
		if not Smooth.on:
			_dead_camera_place()
		return
	# Nothing is incoming at a ship that is gone (QA r11: a stale line).
	if _incoming:
		_incoming.text = ""
	var pod: Node3D = arena.pod_node(multiplayer.get_unique_id())
	if pod and me.has("pod"):
		# Riding a boarding pod: look where you want it to go; it turns that
		# way a little and homes on an enemy hull close ahead.
		var look := Basis.from_euler(Vector3(_aim_pitch, _aim_yaw, 0.0)) * Vector3.FORWARD
		_pod_steer_t -= get_process_delta_time()
		if _pod_steer_t <= 0.0:
			_pod_steer_t = 0.05
			_call("steer_pod", [look])
		# Camera above and behind: the pod sits low on screen, the course and
		# the target stay clear in the middle (pod_hud.gd draws the rest).
		_dead_cam_at = ["pod", weakref(pod), look, Engine.get_physics_frames()]
		if not Smooth.on:
			_dead_camera_place()
		_hud.text = "IN A BOARDING POD"
		return
	# Death (G 2026-12-09, Q32): a killcam replays the last 3 s of how you
	# died; when it ends or you click, you watch allies from their point of
	# view and Q/E jump between them.
	# Game time (vision r12: no game rule on the wall clock). Phases:
	# HOLD on your own ship's breakup, then the killcam, then allies.
	var now := _dead_clock
	if float(me.get("dead", 0.0)) > 0.0:
		_was_dead = true   # a respawn timer runs: this is a death, not a first join
	if _dead_since < 0.0:
		_dead_since = now
		if plates.drop_all(Hulk.OURS):
			_notice.modulate.a = 0.0   # you can shut no reactor down now
		# What your ship lost is over with it (29 Dec: "O2 GENERATOR LOST" stood over its blast).
		_loss_queue = []
		var of_ship := func(e: Dictionary) -> bool: return e.get("rank", -1) in [TopPlates.ENDS, TopPlates.BOARD, TopPlates.LOSS] or LOSS_NAMES.any(func(w): return str(e.get("text", "")).begins_with(w))
		plates.waiting = plates.waiting.filter(func(e): return not of_ship.call(e))
		if of_ship.call(plates.now):
			plates.now = {}
		if _was_dead and not (_death_fade != null and _death_fade.visible):
			_fade_from_life()
		_watch_i = 0
		if str(me.get("cause", "")) == "left" and float(me.get("dead", 0.0)) > 0.0:
			respawn_picker.open = true   # you left your body to hop ships: straight to the list
		# Your ship went (not only you): hold on its breakup first.
		# Only when you were in it as it went: after a death in a boarding pod
		# or a suit the hold showed empty space under one small line (QA r15).
		_dead_hold = _last_ship_id != 0 and not (arena.ships.has(_last_ship_id) and arena.ships[_last_ship_id].alive) \
			and Defs.game_time() - _last_ship_at < DEAD_HOLD_FRESH
		_kc_start(now + (_breakup_secs() if _dead_hold else 0.0))
		# A notice from the moment before ("GUN 1 BROKEN") is no longer true:
		# it lay across the death banner (QA r10). News of a Core stays: it is
		# where the Core went as its carrier fell.
		if _notice and not _notice.text.begins_with("CORE"):
			_notice.text = ""
			_notice.modulate.a = 0.0
	var wait: float = me.get("dead", 0.0)
	var watch: Node = null
	var label := ""
	if _dead_hold and dead_phase(now - _dead_since, _kc_at >= 0.0, _breakup_secs()) == "hold" and _hud:
		if _kc_at >= 0.0:
			_kc_at = _dead_since + _breakup_secs()   # the news of the blast may come a moment later
		# The camera stays where it was, on your own ship, while it breaks
		# up (vision r12); only then the replay and your allies.
		dead_watch = null
		_dead_cam_at = ["hold", weakref(null), Vector3.ZERO, Engine.get_physics_frames()]
		if not Smooth.on:
			_dead_camera_place()
		_kc_hide()
		# The same place and size as every death line (top left), and the
		# next thing that happens, so the 3 s are never one stray line.
		var said := death_head(false, _death_cause(me))
		var next := respawn_lines(me, wait)
		_hud.text = "\n".join([said] + next)
		_dead_strip(said, next)
		return
	if _kc_play(now):
		# The cause is on the head line (always, QA r17), not here too.
		label = "KILLCAM   (click: skip)"
	var team_ships := []
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == me.get("team", -1):
			team_ships.append(s)
	# Crewed team ships first, bases last: the fight is where people are.
	# The ship you wait for leads: that is the fight you were in.
	var last := int(me.get("last_ship", 0))
	team_ships.sort_custom(func(a, b):
		if (a.ship_id == last) != (b.ship_id == last):
			return a.ship_id == last
		var ba := int(a.design.get("base", false))
		var bb := int(b.design.get("base", false))
		return ba < bb or (ba == bb and a.ship_id < b.ship_id))
	if not team_ships.is_empty():
		watch = team_ships[posmod(_watch_i, team_ships.size())]
		if label == "":
			# Whose ship it is, said first (QA r14: killed by a pirate
			# "Shuttle Mosquito", then "WATCHING Shuttle Mosquito" read as
			# watching your killer).
			label = watch_words(watch, Clarity.my_ship(arena, me))
			if not respawn_picker.plate_on(me) and team_ships.size() > 1:
				label += ("   " if label != "" else "") + "(Q / E: other ally)"   # else the keys are under the plate
	dead_watch = watch
	watch_count = team_ships.size()
	_dead_cam_at = ["watch" if watch else "orbit", weakref(watch), Vector3.ZERO, Engine.get_physics_frames()]
	if _dead_hold and _kc_at >= 0.0 and now < _kc_at + REPLAY_FADE:
		_dead_cam_at[0] = "hold"   # the replay still fades in over your own wreck
	if not Smooth.on:
		_dead_camera_place()
	# Only you died (outside, out of air, shot) while your ship flies on:
	# say so, and say you go back to it (QA r5).
	var home: Node = arena.ships.get(int(me.get("last_ship", 0)))
	# Taken by boarders while you waited: the news line says so, and "your
	# other ship flies on" would be beside the point.
	var taken: Node = home if home != null and home.alive and home.team != me.get("team", -1) else null
	home = Clarity.my_ship(arena, me) if taken == null else null
	var ship_lives: bool = home != null
	# With no record and your ship alive the head says only YOU DIED: the
	# last ship that shot at you is a guess (vision 2026-12-23).
	var record := str(me.get("cause", ""))
	var head := death_head(crew_death(record), _death_cause(me))
	if not _was_dead:
		head = JOINING   # nobody has lost anything yet
	elif record == "left":
		head = "RESPAWN ELSEWHERE"   # no death head: you chose it (vision)
	elif ship_lives:
		head = death_head(true, _death_cause(me) if record != "" else "") + "  ·  " + ("your %s flies on" if Clarity.seat_player(arena, home.ship_id, "helm") != "" or arena.bot_at(home, "helm") else "nobody flies your %s") % home.display_name()
	elif me.has("then"):   # it was lost while you waited (vision, 29 Dec: told once how it ended)
		head += "  ·  " + then_words(me.then)
	var lines := respawn_lines(me, wait)
	_hud.text = "\n".join([head] + lines + ([label] if label != "" else []))
	_dead_strip(head, lines)


## A big panel (shipyard) over the screen: one short line in the strip above it
## instead of three lines under it (QA r5), also while you still see your ship break up.
func _dead_strip(head: String, lines: Array) -> void:
	var mr := Clarity.modal_rect
	if mr.size.x > 0.0 and mr.position.y < 140.0 and not lines.is_empty():
		_hud.text = head.get_slice("   ", 0) + "   " + str(lines[0])
		_hud.position = Vector2(20, dead_strip_y(mr.position.y, _hud.get_combined_minimum_size().y))


## `then` = [the ship's name, which part ended it, that part's name] (the host's record).
static func then_words(then: Array) -> String:
	var why := NearEnd.ended(str(then[1]), str(then[2]))
	return "then your %s was destroyed" % then[0] + ((": " + why) if why != "" else "")


## Whose ship a dead player sees: their own is no ally (vision, 25 Dec), and the
## head names it already (HUD, 29 Dec).
static func watch_words(s: Node, own: Node) -> String:
	return "" if s == own else "WATCHING ally: " + s.mark_title()


## Top of the dead player's one line above a panel that starts at `top`.
static func dead_strip_y(top: float, h: float) -> float:
	return maxf(0.0, top - h - 3.0)


const DEAD_HOLD_FRESH := 1.5   # game s since you last sat in the ship for its breakup to be "yours"


## Where you woke. With no station left you came round at the controls, so
## the words never name a medbay that is gone (seen on a LAN client, 23 Dec).
static func woke_words(s: Node) -> String:
	if Respawn.station(s).part < 0:
		return "RESPAWNED at the %s of %s" % [Clarity.brain_word(s).to_lower(), s.display_name()]
	return ("RESPAWNED at the clone cockpit of %s" if Respawn.clone_cockpit(s) else "RESPAWNED in the medbay of %s") % s.display_name()


const JOINING := "JOINING"

## Where and when you come back, one or two lines (Respawn has the rules).
func respawn_lines(me: Dictionary, wait: float) -> Array:
	if respawn_picker.plate_on(me):
		return []   # the plate at the bottom says it
	if me.has("rs"):
		return Respawn.plate(arena, multiplayer.get_unique_id())
	if not _was_dead:
		return ["Looking for your ship"]
	return ["Back in %d s" % ceili(wait) if wait > 0.0 else "Waiting for a free seat..."]


## What killed you, in a few plain words, from the record the game keeps
## (ship meta "last_harm" -> crew "cause"): "sandblasted by dust at 410 m/s",
## "burned up near a star", "killed by pirate Dart". A weapon record
## ("Laser S from Dart") names the shooter; `killer` is the shooter with its
## side word when the view knows it. "" only when nothing is on record.
static func death_cause(cause: String, killer := "") -> String:
	var c := cause.strip_edges()
	if c.begins_with("was "):
		c = c.substr(4)
	if c == "":
		return ("killed by " + killer) if killer != "" else ""
	var at := c.find(" from ")
	if at >= 0:
		return "killed by " + (killer if killer != "" else c.substr(at + 6))
	if c.begins_with("a "):
		return "killed by " + c
	return c


## Vision's words for a death that was only yours (2026-12-23); the keys are
## what arena._kill records. A shot also has a name: "shot:PEER".
const CREW_DEATHS := {
	"air": "ran out of air",
	"fire": "burned in a fire",
	"suit_air": "suit air ran out",
	"outside_hit": "hit outside the ship",
	"blown_hit": "blown out, then hit outside the ship",
	"room_hit": "your room was hit",
	"charge": "a demolition charge went off beside you",
	"charge_ship": "the ship you boarded blew itself up with its charges",
	"grinder": "went into a grinder",
	"radiation": "killed by RADIATION",   # the region's own name (vision 23 Dec)
	"pod_shot": "your boarding pod was shot down",
	"pod_rock": "your boarding pod hit a rock",
	"pod_shield": "your boarding pod hit a shield",
	"pod_missed": "your boarding pod missed and was lost",
}


## A record of your own death, not of your ship's: the head says YOU DIED.
static func crew_death(cause: String) -> bool:
	return CREW_DEATHS.has(cause) or cause.begins_with("shot:")


## `shooter` = side word and name of who shot you, "" when they have left.
static func crew_death_words(cause: String, shooter := "") -> String:
	if cause.begins_with("shot:"):
		return ("shot by " + shooter) if shooter != "" else "shot"
	return str(CREW_DEATHS.get(cause, ""))


## The head line of every death screen: what happened and why.
static func death_head(ship_lives: bool, why: String) -> String:
	var head := "YOU DIED" if ship_lives else "YOUR SHIP WAS DESTROYED"
	return head + ((": " + why) if why != "" else "")


func _death_cause(me: Dictionary) -> String:
	var cause := str(me.get("cause", ""))
	if crew_death(cause):
		return crew_death_words(cause, _shooter_name(cause, me))
	var killer: Node = null
	# The last shooter counts only for a weapon death (or none on record):
	# after a fight, a star must not be blamed on the last pirate.
	if _fx and (cause == "" or cause.contains(" from ")):
		killer = arena.ships.get(_fx.last_shooter)
	var why := death_cause(cause, _side_name(killer, me) if killer else "")
	var ended := NearEnd.ended(str(me.get("ended", "")), str(me.get("ended_part", "")))
	return why if ended == "" or why == "" else why + ": " + ended


## "RED Dana" for the crew member who shot you, "" if they are gone.
func _shooter_name(cause: String, me: Dictionary) -> String:
	var peer := int(cause.get_slice(":", 1))
	if cause.begins_with("shot:") and peer >= BotBoard.FIRST_ID and arena.crew.get(peer, {}).has("bot"):
		return "%s CREW" % Clarity.TEAM_NAMES[int(arena.crew[peer].team) % 4]
	if not cause.begins_with("shot:") or not Net.players.has(peer) or not arena.crew.has(peer):
		return ""
	var t := int(arena.crew[peer].get("team", 0))
	return "%s %s" % ["ally" if t == int(me.get("team", -1)) else str(Clarity.TEAM_NAMES[t % 4]), str(Net.players[peer])]


static func incoming_shown(dead: bool, text: String) -> String:
	return "" if dead else text


## Left edge of the Tab info lines (three rows from top y): right of the ship plan.
## Where TAB's plate steps back: [right edge of the narrow part, foot of the wide one].
func _sheet_step() -> Vector2:
	return Vector2(Clarity.under_globe_x - 4.0 - _sheet.position.x, clampf(Clarity.under_globe_next - 19.0 - _sheet.position.y, 0.0, _sheet.size.y))


## TAB's one plate as two rects, the wide part and the ship's plan under it.
func sheet_parts() -> Array[Rect2]:
	var step := _sheet_step()
	if _sheet.size.y - step.y < 16.0 or step.x <= 0.0:
		return [Rect2(_sheet.position, _sheet.size)]
	return [Rect2(_sheet.position, Vector2(_sheet.size.x, step.y)), Rect2(_sheet.position, Vector2(step.x, _sheet.size.y))]


## TAB's one plate. Under the words beside the plan it ends, so the world's names keep
## that room: a plate with a step, one ground, one edge.
func _draw_sheet() -> void:
	var all := _sheet.size
	var step := _sheet_step()
	if all.y - step.y < 16.0 or step.x <= 0.0:
		MenuLook.ground(_sheet, Rect2(Vector2.ZERO, all), 0.86)
		return
	var pts := PackedVector2Array([Vector2(4, 0), Vector2(all.x - 4, 0), Vector2(all.x, 4), Vector2(all.x, step.y - 4), Vector2(all.x - 4, step.y),
		step, Vector2(step.x, all.y - 4), Vector2(step.x - 4, all.y), Vector2(4, all.y), Vector2(0, all.y - 4), Vector2(0, 4)])
	_sheet.draw_colored_polygon(pts, Color(MenuLook.PLATE.darkened(0.35), 0.86))
	pts.append(pts[0])
	_sheet.draw_polyline(pts, Color(MenuLook.EDGE, 0.28), 1.0)


static func info_x(x: float, y: float, plan: Rect2) -> float:
	return maxf(x, plan.end.x + 14.0) if plan.grow(4.0).intersects(Rect2(x, y - 16.0, 380.0, 66.0)) else x


## [left, right] free for a notice at `top` between the blocks beside it: as high
## as one line where the words fit on one, else as three. Beside a sight (the aim,
## a Core's mark: anywhere in the picture) it takes the wider side.
static func notice_span(top: float, line_h: float, words_w: float, view_w: float, blocks: Array[Rect2], sights: Array[Rect2] = []) -> Vector2:
	var span := Vector2(16.0, view_w - 16.0)
	for lines: float in [1.0, 3.0]:
		span = Vector2(16.0, view_w - 16.0)
		var band := Rect2(0.0, top, view_w, 12.0 + line_h * lines)
		for b in blocks:
			if b.intersects(band):
				if b.get_center().x < view_w * 0.5:
					span.x = maxf(span.x, b.end.x + 10.0)
				else:
					span.y = minf(span.y, b.position.x - 10.0)
		for b in sights:
			if b.intersects(band) and b.end.x > span.x and b.position.x < span.y:
				if b.position.x - span.x > span.y - b.end.x:
					span.y = b.position.x - 10.0
				else:
					span.x = b.end.x + 10.0
		if span.y - span.x >= words_w:
			break
	return span


## Where a notice stands whole while a window is open: where it was, or in the
## strip above the window beside the store bar. No area = nowhere, it waits.
static func notice_over(window: Rect2, was: Rect2, font: Font, fs: int, text: String, extra: float, blocks: Array[Rect2], view_w: float) -> Rect2:
	var tall := func(w: float) -> float:
		return font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, maxf(1.0, w - extra), fs).y + 22.0
	was.size.y = tall.call(was.size.x)
	if not was.intersects(window):
		return was
	var words: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	for w: float in [words + extra, words * 0.58 + extra]:   # one line, or two of about the same length
		var h: float = tall.call(w)
		if 14.0 + h > window.position.y:
			continue
		var x := 16.0
		for b in blocks:
			if b.position.y < 14.0 + h and b.get_center().x < view_w * 0.5:
				x = maxf(x, b.end.x + 16.0)
		var box := Rect2(maxf(x, minf(window.get_center().x - w * 0.5, view_w - 16.0 - w)), 14.0, w, h)
		if box.end.x <= view_w - 16.0 and not blocks.any(func(b: Rect2) -> bool: return b.intersects(box)):
			return box
	return Rect2()


## The notice's top, moved below `block` when it would touch it.
static func notice_below(top: float, x: float, w: float, h: float, block: Rect2) -> float:
	if block.size.x > 0.0 and block.grow(6.0).intersects(Rect2(x, top, w, h)):
		return block.end.y + 8.0
	return top


## An antimatter warhead on its way to us: one order, by whether a shield still
## works. Never "fly away": nobody can (vision, 24 Dec).
func _warhead_text(ship: Node) -> String:
	WarheadWarn.update(arena, ship)
	if ship == null or not ship.alive or not WarheadWarn.active:
		return ""
	var helm: bool = _my().get("seat", "") == "helm" and int(_my().get("walk", 0)) == 0
	return "ANTIMATTER WARHEAD   %s\n%s" % [WarheadWarn.clock(), WarheadWarn.order(ship, helm, "lock" if pilot_locked() else ("acro" if acro else "free"))]


## At the helm of a ship that a disc, a ram or a warhead is about to end, while
## your room has no air: one plate, one order, the ship's first, as long as you
## last GET_OUT s; the air stands under it with the seconds you last and no
## order (vision, 24 Dec; QA r90: who stood up at once lost the ship).
var ship_first := false
var life_left := INF      # s you last in your seat
var _threat_at := -INF    # the blow was last there: a disc that jumps is still in
var way_out_first := false   # you last less than GET_OUT s in your seat, or did STANDS s ago
var _short_at := -INF
var _life_at := -INF       # the way out took the word: not back within STANDS s

func _weigh_life(ship: Node, ram: Array, sawn: bool) -> void:
	var me := _my()
	var now := Defs.game_time()
	var was := ship_first
	ship_first = false
	way_out_first = false
	life_left = INF
	if ship == null or not ship.alive or str(me.get("seat", "")) == "" or int(me.get("walk", 0)) != 0:
		return
	life_left = Hazards.lasts(ship, Interior.tile_center(Interior.seat_tile(ship, me.seat)), me)
	if life_left < Hazards.GET_OUT:
		_short_at = now
	way_out_first = life_left < INF and now - _short_at < WarheadWarn.STANDS
	if me.seat != "helm":
		return
	if sawn or not ram.is_empty() and ram[0] < life_left or WarheadWarn.active and WarheadWarn.left < life_left:
		_threat_at = now
	ship_first = now - _threat_at < 0.5 and life_left >= Hazards.GET_OUT and (was or now - _life_at >= WarheadWarn.STANDS)
	if was and not ship_first and life_left < INF:
		_life_at = now
	if not ship_first and life_left < INF and (sawn or not ram.is_empty() or WarheadWarn.active):
		_incoming.text = ""   # the way out has the plate, alone


## What the pilot's own working guns do in a second, all hits.
func _pilot_dps(ship: Node) -> float:
	var sum := 0.0
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and ship.seat_of[i] == "helm" and ship.is_online(i) and Defs.MODULES[ship.types[i]].has("weapon"):
			sum += GUN_SUM.dps(ship.types[i])
	return sum


## A saw's line or its disc on our ship; "" = neither. While its pilot reels us in
## a boost tears the line, whichever way we push (ShipSystems.SAW_TEAR). With the
## disc in no way out is named until weapons and QA have one that works for a
## person (QA round 46: S + SHIFT freed a Ranger in 0 of 5).
func _saw_text(ship: Node) -> String:
	if ship == null or not ship.alive:
		return ""
	var on := Saws.on_us(ship, arena)
	var pilot: bool = _my().get("seat", "") == "helm" and int(_my().get("walk", 0)) == 0
	# At a gun: that gun's own order while it reaches the part, else the title alone,
	# never the pilot's (vision, 28 Dec).
	var shoot := SawOrder.of(arena, ship, "" if int(_my().get("walk", 0)) != 0 else str(_my().get("seat", "")))
	var mine: String = "" if shoot.is_empty() else shoot[2]
	var boosts: bool = ship.can_boost() and ShipSystems.boost_blocked(ship, arena) == ""
	var lost := Saws.price(ship, arena)
	if lost >= 0 and lost < ship.types.size() and Saws.vital(ship, lost):
		# No count and no "lost": too late to act on, and untrue once (QA round
		# 96, vision). The arm shot off saves it for sure; else the way out, which
		# costs nothing while the teeth only scrape.
		var scrapes := Saws.scrapes(ship, lost, on[1])
		var title := "SAW %s YOUR %s\n" % ["AT" if scrapes else "IN", Clarity.part_name(ship.types[lost]).to_upper()]
		if mine != "":
			return title + mine
		if not pilot:
			return title.strip_edges()
		var free := "get clear" + (", it only scrapes yet" if scrapes else "")
		var k0 := Keybinds.key_name(KEY_S if Saws.back_off(ship, on[1]) else KEY_W)
		return title + ("[%s] + [HOLD %s]  " % [k0, Keybinds.label("cruise").to_upper()] if boosts else "[HOLD %s]  " % k0) + free
	if lost >= 0 and lost < ship.types.size():
		# The key away from the arm: a boost with the bow to it goes into the
		# disc (QA round 50). Without a boost to give, that key alone, held longer.
		# It costs the part the disc is in and the one behind it, if any may go.
		var after := Saws.ends_next(ship, lost, on[1])   # the last moment at which it helps
		var both := " and the part behind" if Saws.price_behind(ship, arena) >= 0 and after < 0 else ""
		var costs := ": you lose it" + both if after < 0 else " now: you lose only it"   # never as if it cost the cockpit (QA round 97)
		var way := mine
		if pilot:
			var key := Keybinds.key_name(KEY_S if Saws.back_off(ship, on[1]) else KEY_W)
			way = ("[%s] + [HOLD %s]  " % [key, Keybinds.label("cruise").to_upper()]) if boosts else "[HOLD %s]  " % key
			way += "tear free" + costs
		var next := ", %s NEXT" % Clarity.part_name(ship.types[after]).to_upper() if after >= 0 else ""
		return ("SAW IN YOUR %s%s\n%s" % [Clarity.part_name(ship.types[lost]).to_upper(), next, way]).strip_edges()
	if Saws.reeled_by(ship, arena) == null:
		return ""
	var out := mine
	if boosts and pilot:
		out = "[HOLD %s]  boost, it tears the line" % Keybinds.label("cruise").to_upper()
	return ("SAW PULLS YOU IN\n" + out).strip_edges()


## An enemy mine in our way (Mines.ahead), for the pilot; "" = none.
func _mine_text(ship: Node) -> String:
	if ship == null or not ship.alive or _my().get("seat", "") != "helm":
		return ""
	var m := Mines.ahead(arena, ship)
	return "" if m.is_empty() else "MINE AHEAD   %d m\nfly round it" % roundi(m[0])


## Where the INCOMING line goes: centred at its usual height; when a window
## or line is there (target window, HOST NOT RESPONDING) it steps left clear
## of it if that keeps it on the middle of the screen, else below it.
## Returns the top-left of the words.
static func incoming_place(w: float, h: float, view_w: float, base_y: float, blocks: Array) -> Vector2:
	var r := Rect2((view_w - w) / 2.0, base_y, w, h)
	for _i in 4:
		var hit := Rect2()
		for b: Rect2 in blocks:
			if b.size.x > 0.0 and b.grow(8.0).intersects(r):
				hit = b
				break
		if hit.size.x <= 0.0:
			break
		var left := hit.position.x - 12.0 - w
		if hit.position.x > view_w * 0.5 and left >= view_w * 0.2 and r.position.y == base_y:
			r.position.x = left
		else:
			r.position.x = (view_w - w) / 2.0
			r.position.y = hit.end.y + 10.0
	return r.position


const INCOMING_Y := 150.0
const INCOMING_FOOT_H := 28.0   # its one small line on foot
var _shot_incoming := "--shot-incoming" in OS.get_cmdline_user_args()

var _incoming_rect := Rect2()
var hit_words: Control   # what effect weapons did, beside the ship
const INCOMING_W := 420.0   # what world labels keep free in a fight, before the first volley
var _incoming_keep := Rect2()   # every place the line had in this fight, together

## The place world labels leave free (Clarity.incoming_keep): from the start of
## a fight to its end, never smaller than the lines shown so far.
static func incoming_keep(fight: bool, keep: Rect2, line: Rect2, view_w: float) -> Rect2:
	if not fight and line.size.x <= 0.0:
		return Rect2()
	if keep.size.x <= 0.0:
		keep = Rect2((view_w - INCOMING_W) / 2.0, INCOMING_Y - 2.0, INCOMING_W, 62.0)
	return keep if line.size.x <= 0.0 else keep.merge(line)


## Puts the label so that its words (w wide) start at `at`; they are centred
## in it and it is at least 700 wide. One long line widens a label and it does
## not shrink by itself: every later line then stood too far right, across the
## target window (QA R19).
static func incoming_put(l: Label, at: Vector2, w: float) -> void:
	l.reset_size()
	l.position = Vector2(at.x + w / 2.0 - l.size.x / 2.0, at.y)


## How to get out of the way of a ram or a bomb, with the keys that do it now
## (vision, 24 Dec): [A] and [D] circle a locked target, else they turn you. A
## key stands in square brackets and is drawn as a cap.
func dodge_words(ship: Node) -> String:
	if _my().get("seat", "") != "helm" or int(_my().get("walk", 0)) != 0:
		return "pilot: break sideways"
	var keys := "[%s] or [%s]  " % [Keybinds.key_name(KEY_A), Keybinds.key_name(KEY_D)]
	return keys + ("break sideways" if ship != null and ship.helm_mode == "lock" else "turn away")


## A ram's one instruction, chosen when the warning comes up and then kept: it
## changes only when the last spike plate breaks (vision, 24 Dec). To turn away
## is wrong for a ship whose plates break the spike.
var _ram_said := {}   # {"by": ship id, "plates": ShipSystems.plates_meet, "at": game time last shown}

func _ram_words(ship: Node, ram: Array) -> String:
	if _ram_said.get("by", -1) != ram[1].ship_id or Defs.game_time() - float(_ram_said.at) > 1.0:
		_ram_said = {"by": ram[1].ship_id, "plates": ShipSystems.plates_meet(ship, ram[1], ram[0])}
	_ram_said.at = Defs.game_time()
	if _ram_said.plates == "" or not range(ship.types.size()).any(func(i): return ship.hp[i] > 0.0 and Defs.MODULES[ship.types[i]].get("spiked", false)):
		_ram_said.plates = ""
		return dodge_words(ship)
	var pilot: bool = _my().get("seat", "") == "helm" and int(_my().get("walk", 0)) == 0
	if _ram_said.plates == "keep":
		return ("" if pilot else "pilot: ") + "keep your plates to it"
	if not pilot:
		return "pilot: turn your plates to it"
	# The one key of the shorter way; locked on, A and D circle instead.
	var key := "" if ship.helm_mode == "lock" or _ram_said.plates == "turn" else "[%s]  " % Keybinds.key_name(KEY_A if _ram_said.plates == "left" else KEY_D)
	return key + "turn your plates to it"


## A line in runs: [text, is it a key].
static func cap_runs(line: String) -> Array:
	var out := []
	for part: String in line.split("["):
		var end := part.find("]")
		if end > 0:
			out.append([part.left(end), true])
			part = part.substr(end + 1)
		if part != "":
			out.append([part, false])
	return out


static func cap_line_w(f: Font, line: String, fs: int) -> float:
	var w := 0.0
	for r: Array in cap_runs(line):
		w += f.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + (14.0 if r[1] else 0.0)
	return w


func _place_incoming() -> void:
	_put_incoming()
	var s = arena.ships.get(my().get("ship", 0)) if arena else null
	_incoming_keep = incoming_keep(s != null and s.alive and ShipSystems.in_fight(s, arena), _incoming_keep, _incoming_rect, _incoming.get_viewport_rect().size.x if _incoming else 1280.0)
	Clarity.incoming_keep = _incoming_keep
	Clarity.incoming_now = _incoming_rect


func _put_incoming() -> void:
	_incoming_rect = Rect2()
	if _incoming_back:
		_incoming_back.visible = false   # no words, no plate
	if _incoming == null or _incoming.text == "" or PageWarn.up():   # a page covers the view: its head says it
		return
	var f: Font = _incoming.get_theme_font("font")
	var vw: float = _incoming.get_viewport_rect().size.x
	var blocks: Array = []
	blocks.append_array(Clarity.card_windows)
	if _target_view and is_instance_valid(_target_view) and _target_view.is_visible_in_tree() and _target_view.modulate.a > 0.05:
		blocks.append(_target_view.get_global_rect())
	blocks.append(Net.quiet_rect())
	# One fixed place: the words shrink to the room beside a window, and only
	# where something stands across the middle does the plate step below it.
	var lines := _incoming.text.split("\n")
	var h := INCOMING_FOOT_H if Clarity.walking else 38.0 if lines.size() < 2 else 62.0
	var room := incoming_room(h, vw, blocks)
	var w := 0.0
	for k in lines.size():
		var fs: int = 17 if Clarity.walking else [26, 18][k]
		while fs > [18, 13][k] and incoming_w(f, lines[k], fs, k) > room:
			fs -= 1
		_incoming_fs[k] = fs
		w = maxf(w, incoming_w(f, lines[k], fs, k))
	var at := incoming_place(w, h, vw, INCOMING_Y, blocks)
	incoming_put(_incoming, at, w)
	_incoming_rect = Rect2(at.x - 10.0, at.y - 2.0, w + 20.0, h)
	_incoming_back.visible = true
	_incoming_back.position = _incoming_rect.position - _incoming.position
	_incoming_back.size = _incoming_rect.size
	_incoming_back.queue_redraw()


var _incoming_fs := [26, 18]
var incoming_sign := Rect2()   # guard: the sign before the first line, on the plate

## A line of INCOMING; the first one has the danger sign before it.
static func incoming_w(f: Font, line: String, fs: int, k: int) -> float:
	return cap_line_w(f, line, fs) + (sign_room(fs) if k == 0 else 0.0)


static func sign_room(fs: int) -> float:
	return fs + 10.0


var page_warn: PageWarn   # what is about to hurt you, over every page

## How wide INCOMING may be, centred, before it meets a window beside it. All of
## the screen's middle when a block stands across it (it steps below then).
static func incoming_room(h: float, view_w: float, blocks: Array) -> float:
	var half := view_w * 0.5 - 24.0
	for b: Rect2 in blocks:
		if b.size.x > 0.0 and b.position.y < INCOMING_Y + h + 8.0 and b.end.y > INCOMING_Y - 8.0:
			var gap := maxf(b.position.x - view_w * 0.5, view_w * 0.5 - b.end.x) - 12.0
			if gap > 120.0:
				half = minf(half, gap)
	return half * 2.0


func _draw_incoming() -> void:
	var c := _incoming_back
	var f: Font = _incoming.get_theme_font("font")
	c.draw_style_box(_incoming_plate, Rect2(Vector2.ZERO, c.size))
	var lines := _incoming.text.split("\n")
	for k in mini(lines.size(), 2):
		var fs: int = _incoming_fs[k]
		var at := Vector2((c.size.x - incoming_w(f, lines[k], fs, k)) * 0.5, 20.0 if Clarity.walking else [28.0, 53.0][k])
		if k == 0:   # red letters were the dimmest on the screen without colour (vision, 29 Dec)
			var r := fs * 0.5
			var mid := Vector2(at.x + r + 1.0, at.y - fs * 0.36)
			DangerSign.octagon(c, f, mid, r)
			incoming_sign = Rect2(mid - Vector2(r, r), Vector2(r, r) * 2.0)
			at.x += sign_room(fs)
		draw_caps(c, f, at, lines[k], fs, Color.WHITE)


## A line with its keys, "[A] turn away", drawn as caps (cap_runs).
static func draw_caps(c: Control, f: Font, at: Vector2, line: String, fs: int, col: Color) -> void:
	for r: Array in cap_runs(line):
		var w := f.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if r[1]:
			var cap := Rect2(at.x + 1.0, at.y - fs + 1.0, w + 12.0, fs + 4.0)
			c.draw_rect(cap, Color(0.06, 0.08, 0.13, 0.95))
			c.draw_rect(cap, Color(1, 1, 1, 0.9), false, 1.5)
			at.x += 7.0
		c.draw_string_outline(f, at, r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color.BLACK)
		if r[1]:
			Clarity.key_string(c, f, at, r[0], fs, col)
		else:
			c.draw_string(f, at, r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		at.x += w + (7.0 if r[1] else 0.0)


## Dev: the seat input a headless run sends (perf_probe's headless cruise).
var dev_input := {}
## Dev: a headless guard flies the real pilot input (lock, hold, fire button)
## instead of dev_input (duel_open_test's passive and lock-fire checks).
var dev_pilot := false
## The ship's remembered target is not offered to the next RMB lock (set on
## letting go and when you take a helm; vision 19 Dec lock-pick ruling).
var _forget_target := true


## The dead / spectator / pod camera, set each tick by _update_dead_view
## and placed here: each drawn frame when Smooth is on (so it follows the
## in-between ship or pod), else on the tick.
var _dead_cam_at: Array = []


func _dead_camera_place() -> void:
	var kind: String = _dead_cam_at[0]
	var node = _dead_cam_at[1].get_ref()
	if kind == "pod" and node:
		var look: Vector3 = _dead_cam_at[2]
		var up := look.cross(Vector3.UP).cross(look).normalized() if absf(look.y) < 0.95 else Vector3.FORWARD
		_camera.global_position = node.global_position - look * 16.0 + up * 4.5
		_camera.look_at(_camera.global_position + look * 100.0, up)
	elif kind == "watch" and node and is_instance_valid(node):
		# The ally's point of view: behind and above their ship, looking the
		# way it points (their pilot's view).
		if waits_at() == node:
			dead_room.first = _fx.fires_most if _fx else 0
			if dead_room.has_foe(node):
				dead_room.place(_camera, node, get_process_delta_time())
				return
			_camera.fov = lerpf(_camera.fov, 75.0, minf(1.0, get_process_delta_time() * 3.0))
		var r: float = node.radius
		var fwd: Vector3 = -node.global_basis.z
		var up: Vector3 = node.global_basis.y
		var want: Vector3 = node.global_position - fwd * (r * 2.6 + 10.0) + up * (r * 0.9 + 3.0)
		_camera.global_position = _camera.global_position.lerp(want, clampf(get_process_delta_time() * 6.0, 0.0, 1.0)) \
			if _camera.global_position.distance_to(want) < r * 6.0 + 60.0 else want
		_camera.look_at(node.global_position + fwd * (r * 6.0 + 60.0), up)
	elif kind == "hold":
		# Exactly the view you had when your ship died: you watch it break up.
		# From the side you looked from, close: the hull fills the middle.
		_camera.current = true
		var from: Vector3 = _last_view_xf.origin - _last_ship_pos
		var b := ArtFx.blast_of(_last_ship_id)
		var at := _last_ship_pos if b.is_empty() else ArtFx.blast_place(b)   # it drifts as it burns
		if from.length() < 1.0:
			from = Vector3(0, 0.4, 1)
		# It steps back while the fire runs through the ship: the great blast
		# then has room, and lights less of the screen at once.
		var back := 1.0 if b.is_empty() else 1.0 + BLAST_BACK * smoothstep(0.0, ArtFx.burn_secs(b), Defs.game_time() - b.since)
		_camera.global_position = at + from.normalized() * (_last_ship_r * 1.5 + 6.0) * back
		_camera.look_at(at, _last_view_xf.basis.y)
		_camera.fov = _last_view_fov
	elif kind == "stay":
		_camera.current = true
		_camera.global_transform = _watch_xf
	elif kind == "orbit":
		var t := Time.get_ticks_msec() / 30000.0   # slow: near rocks that sweep by flicker
		_camera.global_position = Vector3(cos(t) * 260, 90, sin(t) * 260)
		_camera.look_at(Vector3.ZERO, Vector3.UP)


var _kc_spots := []      # beside _kc_frames: {ship id: [place 0..1, radius in heights]}
var _kc_next := {}
var _kc_ring: Control
var kc_ringed := 0       # guard: the ship the replay's ring stands on, 0 = none


## The ship that killed you, ringed and named in the replay.
func _kc_draw_ring() -> void:
	kc_ringed = 0
	var k := clampi(int((Defs.game_time() - _kc_at) * KC_FPS), 0, _kc_spots.size() - 1)
	var id: int = _kc_killer
	if k < 0 or not _kc_spots[k].has(id) or not arena.ships.has(id):
		return
	var vs := _kc_ring.size
	var p: Vector2 = _kc_spots[k][id][0] * vs
	if not Rect2(Vector2.ZERO, vs).has_point(p):
		return
	var r := clampf(float(_kc_spots[k][id][1]) * vs.y, 22.0, vs.y * 0.3)
	kc_ringed = id
	_kc_ring.draw_arc(p, r, 0.0, TAU, 48, Color(0, 0, 0, 0.9), 7.0, true)
	_kc_ring.draw_arc(p, r, 0.0, TAU, 48, Clarity.ACT, 3.0, true)
	var f := ThemeDB.fallback_font
	var t := "KILLED YOU: " + Sides.named(arena.ships[id])
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var at := Vector2(clampf(p.x - w * 0.5, 12.0, vs.x - w - 12.0), p.y + r + 24.0 if p.y + r + 40.0 < vs.y - 150.0 else p.y - r - 12.0)
	_kc_ring.draw_rect(Rect2(at + Vector2(-6, -17), Vector2(w + 12.0, 24.0)), Color(0.02, 0.03, 0.06, 0.86))
	_kc_ring.draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Clarity.ACT)


## Record one small frame of what you see (alive, in a fight).
func _kc_record(delta: float) -> void:
	if not Clarity.knob_killcam or _headless:
		return
	_kc_clock += delta
	if _kc_clock < 1.0 / KC_FPS:
		return
	_kc_clock = 0.0
	if not Clarity.fighting or Clarity.walking:
		# Only fights are worth replaying, and only what you saw of space: a
		# death just after stepping out must not replay the rooms (QA r15).
		_kc_frames.clear()
		_kc_spots.clear()
		_kc_armed = false
		return
	# A small 3D-only view of the same world: the replay must not carry the
	# HUD of the moment baked into it (QA r3). Rendered once per tick, read
	# back on the next one.
	# What the player looks at: the split view's own-ship pane when it is up,
	# otherwise the main camera.
	var cam: Camera3D = _split._cams[0] if (_split and _split_on() and not _split._cams.is_empty()) else get_viewport().get_camera_3d()
	if cam == null:
		return
	if _kc_vp == null:
		_kc_vp = SubViewport.new()
		_kc_vp.world_3d = get_viewport().world_3d
		_kc_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_kc_cam = Camera3D.new()
		_kc_vp.add_child(_kc_cam)
		add_child(_kc_vp)
	elif _kc_armed:   # asked for last tick, rendered since
		var img := _kc_vp.get_texture().get_image()
		if img != null and img.get_width() >= 2:
			_kc_frames.append(img)
			_kc_spots.append(_kc_next)
	var vs := get_viewport().get_visible_rect().size
	_kc_vp.size = Vector2i(KC_WIDTH, maxi(1, int(KC_WIDTH * vs.y / maxf(vs.x, 1.0))))
	_kc_cam.global_transform = cam.global_transform
	_kc_cam.fov = cam.fov
	_kc_cam.near = cam.near
	_kc_cam.far = cam.far
	_kc_cam.cull_mask = CloudHalf.other_view(cam.cull_mask)
	_kc_cam.current = true
	_kc_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_kc_vp.render_target_update_mode = SubViewport.UPDATE_ONCE   # re-arm every tick
	_kc_armed = true
	# Where every other ship stands in that picture, for the ring on the killer.
	_kc_next = {}
	for id in arena.ships:
		var o: Node = arena.ships[id]
		if o.alive and o.team != _my().get("team", -1) and Clarity.here(o) and not cam.is_position_behind(o.global_position):
			var at := cam.unproject_position(o.global_position) / cam.get_viewport().get_visible_rect().size
			var tall := 2.0 * tan(deg_to_rad(cam.fov) * 0.5) * cam.global_position.distance_to(o.global_position)
			_kc_next[id] = [at, o.radius / maxf(tall, 1.0)]
	while _kc_frames.size() > int(KC_SECONDS * KC_FPS):
		_kc_frames.pop_front()
		_kc_spots.pop_front()


## Seconds the camera stays on your own ship as it breaks up, before the
## killcam (vision r12, QA clip-death-no-clicks): these at least, and until its
## great blast is over (vision, 28 Dec: a frigate burns 4.5 s before that). The
## clock that brings you back runs all the while.
const BREAKUP_HOLD := 3.0
const BLAST_LOOK_OWN := 2.0
const BLAST_BACK := 0.15

func _breakup_secs() -> float:
	var b := ArtFx.blast_of(_last_ship_id)
	return BREAKUP_HOLD if b.is_empty() else maxf(BREAKUP_HOLD, ArtFx.burn_secs(b) + BLAST_LOOK_OWN)


## Which part of the death view runs `t` game seconds after death:
## "hold" (own ship breaking up), "replay" (killcam) or "watch" (allies).
static func dead_phase(t: float, has_replay: bool, hold := BREAKUP_HOLD) -> String:
	if t < hold:
		return "hold"
	if has_replay and t < hold + KC_SECONDS:
		return "replay"
	return "watch"


## The ship on record as your killer when you died, 0 for a hazard.
var _kc_killer := 0

func _kc_start(now: float) -> void:
	var cause := str(_my().get("cause", ""))
	_kc_killer = _fx.last_shooter if _fx and not crew_death(cause) and (cause == "" or cause.contains(" from ")) else 0
	_kc_skip = false
	_kc_at = now if not _kc_frames.is_empty() else -1.0


## The replay fades in and out: a hard cut from the lit smoke of your ship to
## dark space changed the light on up to 14 % of the screen in one frame.
const REPLAY_FADE := 0.5
var _kc_out: Tween

## Shows the replay frame for now; false once it is over (or skipped).
func _kc_play(now: float) -> bool:
	if _kc_at < 0.0:
		_kc_hide()
		return false
	if now < _kc_at:
		_kc_hide()   # not started yet (breakup hold)
		return false
	var k := int((now - _kc_at) * KC_FPS)
	if _kc_skip or k >= _kc_frames.size():
		_kc_at = -1.0
		_kc_frames.clear()
		_kc_spots.clear()
		_kc_hide()
		return false
	if _kc_rect == null:
		_kc_rect = TextureRect.new()
		_kc_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_kc_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_kc_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_kc_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_kc_rect.modulate = Color(0.85, 0.85, 0.9)
		_hud.get_parent().add_child(_kc_rect)
		_hud.get_parent().move_child(_kc_rect, 0)
		# Reads as a replay: a red-free warm frame (CVD safe) and a tag.
		var tag := Label.new()
		tag.text = "REPLAY"
		tag.add_theme_font_size_override("font_size", 28)
		tag.add_theme_color_override("font_color", Clarity.ACT)
		tag.add_theme_color_override("font_outline_color", Color.BLACK)
		tag.add_theme_constant_override("outline_size", 8)
		tag.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		tag.offset_left = -170
		tag.offset_top = 20
		_kc_rect.add_child(tag)
		var frame := ReferenceRect.new()
		frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.border_color = Clarity.ACT
		frame.border_width = 4.0
		frame.editor_only = false
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_kc_rect.add_child(frame)
		_kc_ring = Control.new()
		_kc_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_kc_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_kc_ring.draw.connect(_kc_draw_ring)
		_kc_rect.add_child(_kc_ring)
	if _kc_tex == null:
		_kc_tex = ImageTexture.create_from_image(_kc_frames[k])
	else:
		_kc_tex.set_image(_kc_frames[k])
	_kc_rect.texture = _kc_tex
	_kc_rect.visible = true
	if _kc_out:
		_kc_out.kill()
		_kc_out = null
	_kc_rect.modulate.a = clampf((now - _kc_at) / REPLAY_FADE, 0.0, 1.0)
	_kc_ring.queue_redraw()
	Clarity.replay_on = true
	return true


func _kc_hide() -> void:
	Clarity.replay_on = false
	if _kc_rect and _kc_rect.visible and _kc_out == null:
		_kc_out = create_tween()
		_kc_out.tween_property(_kc_rect, "modulate:a", 0.0, REPLAY_FADE)
		_kc_out.tween_callback(func():
			_kc_rect.visible = false
			_kc_out = null)


func _hud_text(ship: Node, seat: String) -> String:
	var lines := []
	lines.append("%s   seat: %s" % [ship.display_name(), DesignLib.SEAT_NAMES.get(seat, seat)])
	lines.append("Hull %d %%   Shield %d / %d   Gun power %d %%   Shield power %d %%   Reactor %s" % [
		roundi(ship.health_fraction() * 100), roundi(ship.shield_hp), roundi(ship.shield_max),
		roundi(ship.fuel), roundi(ship.shield_power), "OK" if ship.has_power() else "DOWN"])
	if ship.fuel < 25.0 or (ship.shield_max > 0.0 and ship.shield_power < 25.0):
		lines.append("LOW POWER: someone must carry batteries from the %s ({man} to stand up, then hold {use} there)" % supply_bars.source_name(ship).to_lower())
	lines.append("Working: " + ship.parts_summary())
	if _split_on():
		# The split view shows hull and parts in its headers: keep this short.
		lines = [lines[0]]
	if not ship.fires.is_empty() or not ship.breaches.is_empty() or ship.oxygen < 60.0:
		lines.append("ALERT inside: %d fire(s), %d hull breach(es), oxygen %d %%  ({man} to stand up and fix)" % [ship.fires.size(), ship.breaches.size(), roundi(ship.oxygen)])
	lines.append("{man}  leave the seat (walk, repair, inside the ship)")
	if seat == "control":
		lines.append(("CONTROL ROOM: {lockdown} lock down / open all doors" if ship.control_manned("doors") else "CONTROL ROOM is offline (broken or no Command Points)"))
	if seat == "helm":
		lines.append("Right click: lock on   click: volley")
	elif Clarity.split():
		lines.append("Point at an enemy tile: click fires, right click makes it the TARGET PART")
	lines.append("F1 controls and clarity options   F2 view: %s" % Clarity.VIEW_NAMES[Clarity.view].get_slice(":", 0))
	lines.append("")
	if Clarity.compact() and (_split_on() or Clarity.gun_pov):
		# The ship bar names ship and seat and carries these keys as caps on
		# its top line: no floating seat line (vision batch 3 B).
		# Under the shipyard or trade panel the bar hides: no seat line either.
		if Clarity.modal_rect.size.x > 0.0 or (Clarity.supply_in_bar and ship_bar and (ship_bar.visible or Clarity.map_open)):
			return ""
		# One line; trouble aboard shows as icon chips (walk_hud.gd).
		return Keybinds.fmt("%s   %s   {man} stand up   %sTab info   F1 help%s" % [ship.display_name(), DesignLib.SEAT_NAMES.get(seat, seat), "" if seat == "helm" else ("Z window   " if Clarity.gun_pov else "Z gun view   "),
			("\n{lockdown} lock down / open all doors" if seat == "control" and ship.control_manned("doors") else "")])
	if _split_on():
		# Seat name, any alert from inside, and the help key; nothing else.
		var short := [lines[0]]
		for l in lines:
			if l.begins_with("ALERT") or l.begins_with("CONTROL ROOM"):
				short.append(l)
		short.append(lines[-2])
		return Keybinds.fmt("\n".join(short))
	lines.append("Seats (press number):")
	var n := 1
	for entry in seat_list():
		var s = arena.ships[entry[0]]
		var who := "bot"
		for p in arena.crew:
			if arena.crew[p].ship == entry[0] and arena.crew[p].seat == entry[1]:
				who = Net.players.get(p, "player")
		lines.append("  %d  %s %s  (%s)" % [n, s.design.name, entry[1], who])
		n += 1
	lines.append("Bots: %s%s" % [Net.BOT_MODES[Net.settings.bots], "   (B to change)" if multiplayer.is_server() else ""])
	if Net.is_offline_session():
		lines.append("Offline practice")
	return Keybinds.fmt("\n".join(lines))


## The key row at the pod; where it would go stands in the window (PodSight).
func _pod_hint(ship: Node) -> String:
	var bay := _pod_bay()
	if bay >= 0 and not ship.is_online(bay):
		if not ship.helm_manned and bay in HelmLines.off_now(ship):
			return ""   # the room's own line says NO PILOT, the arrow leads to the cockpit
		return "the pilot sets BOARDING priority (P), or more crew comes aboard"
	if PodSight.shut(ship, bay):
		return "POD: " + PodSight.NO_WAY
	if not ship.pod_loaded:
		return "POD EMPTY · bring a battery from the %s ({use})" % supply_bars.source_name(ship).to_lower()
	if bay >= 0 and not ship.pod_ready(bay):
		return "THIS POD HAS LEFT · another bay still has one, or bring a battery ({use})"
	if not PodSight.lands:
		return "Hold {use}: fire the pod anyway"
	return "{use}: fire the pod, you ride in it"


## CONTROL line: budget, the pilot's priority and what is switched off.
## Jump drive, cruise, tractor, beam array, ion and hack state for a station.
func _systems_line(ship: Node, seat: String) -> String:
	var out := []
	if seat == "helm":
		if jump_plate != null and jump_plate.stands():
			pass   # said there, once
		elif ship.jump_note.begins_with(JumpPlate.LOST):
			pass   # it was said, big, when it happened: over now, the key row has what works
		elif ship.jump_charge > 0.0:
			# The travel row already says "SPACE cancel the jump".
			# Two whole lines, never one that wraps mid-thought (QA r10 read
			# "...slow charge," as cut): how far and how long, then why.
			var jnote: String = ship.jump_note
			if jnote.begins_with("LEAVING"):
				jnote = ""   # on the top plate only (one place)
			var left := ""
			var cut := jnote.rfind(", ")
			if cut >= 0 and jnote.ends_with("s left"):
				left = "  ·  " + jnote.substr(cut + 2)
				jnote = jnote.substr(0, cut)
			if ship_bar != null and ship_bar.line_shown():   # the crew's line has where to and how long
				if jnote != "":
					out.append(jnote)
			else:
				out.append("JUMP CHARGING %d %%%s%s" % [roundi(ship.jump_charge * 100), left, ("\n" + jnote) if jnote != "" else ""])
		elif ship.cruise:
			# Notes about where SPACE works are on the travel row; dangers stay.
			var jn: String = ship.jump_note
			var keep: bool = jn.begins_with("PAST THE") or jn.begins_with("Emergency") or jn.begins_with("Too deep") or jn.begins_with("Can't jump")
			# The travel row's SHIFT entry already says CRUISING (vision edge
			# r2: once); the word stays here only while the row is hidden.
			var row_on: bool = Clarity.travel_row_on()
			if keep:
				out.append(jn if row_on else "CRUISING   " + jn)
			elif not row_on:
				out.append("CRUISING" if ship.jump_note != ShipSystems.ROCK_NOTE else ShipSystems.ROCK_NOTE)
			# Held to a crawl (rock ring, burning disc, wind): why, and the way.
			if ClearWay.crawl_line() != "":
				out.append(ClearWay.crawl_line())
		elif ship.cruise_state == 1:
			if not Clarity.travel_row_on():
				out.append("CRUISE STARTING: keep holding %s" % Keybinds.label("cruise").to_upper())
		elif ShipSystems.is_dust_note(ship.jump_note):
			# Dust stop: the travel row's SHIFT entry says it; here only while
			# the row is hidden (locked on), in notice voice. Never "SPACE:".
			if not Clarity.travel_row_on():
				out.append(ship.jump_note)
		elif ship.cruise_state == 3:
			# Past the system edge, outward cruise stopped (variety: edge rule).
			if not Clarity.travel_row_on():
				out.append("CRUISE OFF: slowing to normal speed")
		elif ship.jump_note != "":
			# "SPACE:" only where the note is about the jump key, not a
			# danger like the event horizon (art r10).
			var bare: bool = ship.jump_note.begins_with("PAST THE") or ship.jump_note.begins_with("Emergency") or ship.jump_note == "JUMP CANCELLED" \
				or ship.jump_note.begins_with("Too deep") or ship.jump_note.begins_with("Can't jump")
			# A SPACE reason is already on the pilot's travel row (greyed with
			# its reason); repeat it here only while locked on (row hidden).
			# The row now offers the emergency jump there, so a tap far from a
			# gate had no answer at all: say it for a few seconds.
			if (bare or pilot_locked() or seat != "helm" or Defs.game_time() - _jump_tap_at < TAP_ANSWER) and not ship.jump_note.begins_with("LEAVING"):   # LEAVING: on the top plate
				out.append(ship.jump_note if bare else jump_answer(ship.jump_note))
		# In a fight (hit lately), remind the pilot the way out exists, only
		# while the travel row is not showing (it says it already; vision r5).
		# The simple view has it as a key row (PilotHud._draw_way_out).
		if not Clarity.travel_row_on() and _split_on() and not Clarity.simple() and arena.get("galaxy") != null and arena.galaxy.emergency_allowed(ship) == "" and ship.jump_charge <= 0.0 and Defs.game_time() - float(ship.last_hit) < 10.0:
			out.append("HOLD %s: emergency jump %s" % [Keybinds.label("jump").to_upper(), ShipSystems.emergency_words(ship, arena)])
		if ship.count_alive("charge") > 0 and _det_hold <= 0.0 and not lesson_hushes("detonate"):   # while held, the weapon bar's place says it
			var nc: int = ship.count_alive("charge")
			out.append("HOLD K %d s: arm %d charge%s, opens every inner door" % [int(Defs.DETONATE_HOLD), nc, "" if nc == 1 else "s"])
		if not Clarity.travel_row_on() and Mines.line(arena, ship) != "":   # else a key in that row
			out.append(Mines.line(arena, ship))
	var has_array: bool = range(ship.types.size()).any(func(i): return ship.seat_of[i] == seat and ship.hp[i] > 0.0 and ship.types[i] == "aperture")
	if not (_volley_bar and _volley_bar.is_visible_in_tree()) and tool_words(ship, seat) != "":   # else under the weapon bar
		out.append(tool_words(ship, seat))
	if has_array and not (_volley_bar and _volley_bar.is_visible_in_tree()):   # the tile says all of it
		var dps: float = 0.0
		for i in ship.types.size():
			if ship.seat_of[i] == seat and ship.types[i] == "aperture":
				dps = maxf(dps, ShipSystems.array_dps(ship, i))
		var st := Keybinds.fmt("OVERHEATED: hold {fix} at the array") if ship.array_locked else ("BURNING" if ship.array_on else "click to switch on")
		out.append("BEAM ARRAY %d/s  heat %d %%  %s" % [roundi(dps), roundi(ship.array_heat), st])
	if not ship.hacks.is_empty() and Clarity.bar_h <= 0.0:   # else the ship bar's row says it
		var names := []
		for k in ship.hacks:
			names.append("%s%s" % [Clarity.part_name(ship.types[ship.hacks[k][3]]).to_upper(), " (ON)" if ship.hacks[k][6] > 0.0 else ""])
		out.append(Keybinds.fmt("ENEMY PROBE ON: %s (crew: hold {fix} on it)") % ", ".join(names))
	ram_now = ShipSystems.ram_ahead(ship, arena) if seat == "helm" else {}
	if not ram_now.is_empty():
		return RamBar.words(ram_now) + ("\n" + "   ".join(out) if not out.is_empty() else "")
	return "   ".join(out)


## With a grinder aboard the hook is for people too. Nobody outside is marked
## (vision, 24 Dec).
static func hook_bites(ship: Node) -> String:
	return ": bites the tile it hits, or takes hold of a person" if Grinder.grinds(ship) else ""


## Hook and tractor: what a click does with them, under the weapon bar. It lay
## across the middle of the fight (vision, 24 Dec). While the saw turns only
## what holds is told.
static func tool_line(ship: Node, seat: String, offer := true) -> String:
	var out := []
	# Q and E fly the ship up and down in the pilot's seat: they work the line
	# only at a gun (systems.gd), so only there they are offered.
	var pilot := seat == "helm"
	var idle: bool = not Saws.holds(ship) or not pilot
	for w: String in ["hook", "tractor"]:
		if not range(ship.types.size()).any(func(i): return ship.types[i] == w and ship.seat_of[i] == seat and ship.hp[i] > 0.0 and not ship.ghost[i]):
			continue
		if w == "hook" and ship.hook_on != "":
			var man: bool = Grinder.hooked(ship) != 0   # that line pulls by itself
			out.append("HOOK HOLDS%s, %d m line%s   [CLICK] let go" % [" SOMEBODY" if man else "", int(ship.hook_len), "" if pilot or man else "   [E] reel in   [Q] pay out"])
		elif w == "tractor" and ship.tractor_on != "":
			out.append("TRACTOR HOLDS %s%s   [CLICK] let go" % [JumpPlate.caught(ship, ship.arena_node), "" if pilot else "   [Q] push"])
		elif w == "tractor" and ShipSystems.beam_refused(ship, ship.arena_node.ships.get(ship.target_id)) > 0.0:
			# A fact of the seat, white: it sat out a whole hold (vision, 29 Dec).
			out.append("TRACTOR: just held, cannot catch it for %d s" % ceili(ShipSystems.beam_refused(ship, ship.arena_node.ships.get(ship.target_id))))
		elif idle and offer:
			out.append("[CLICK] grab with the tractor, 300 m" if w == "tractor" else "[CLICK] fire the hook, 260 m" + hook_bites(ship))
	if out.size() == 2 and out[0].begins_with("HOOK HOLDS") and out[1].begins_with("TRACTOR HOLDS"):
		# The keys work both at once: one line that still can be read.
		return "HOOK, %d m line, AND TRACTOR HOLD%s   [CLICK] let go" % [int(ship.hook_len), "" if pilot else "   [E] reel in   [Q] pay out and push"]
	return "   ".join(out)


## The row under the weapon bar: while the grinder bites, or a wreck at its mouth
## is still too hot, that comes before what a click would do (QA round 45).
## The key "shells" at a seat with a probe launcher: what the next probe hacks.
func _probe_step() -> bool:
	var ship = arena.ships.get(_my().get("ship", 0))
	var seat: String = _my().get("seat", "")
	if ship == null or seat == "" or not BotAim.has_probe(ship, seat):
		return false
	var foe = arena.ships.get(ship.target_id)
	var m: int = BotAim.hack_next(ship, foe) if foe != null and foe.alive else -1
	if m >= 0:
		_call("declare_tile", [ship.ship_id, foe.ship_id, m, true])
	return true


func _probe_words(ship: Node, seat: String) -> String:
	var foe = arena.ships.get(ship.target_id)
	if foe == null or not foe.alive or not BotAim.has_probe(ship, seat) or not ShipSystems.probe_out(ship, arena).is_empty():
		return ""
	var m: int = ship.target_module
	return Keybinds.fmt("[{shells}] choose what the probe hacks") if m < 0 or m >= foe.types.size() else Keybinds.fmt("PROBE GOES FOR: %s   [{shells}] another" % Clarity.part_name(foe.types[m]).to_upper())


func tool_words(ship: Node, seat: String) -> String:
	var hooks: bool = range(ship.types.size()).any(func(i): return ship.types[i] == "hook" and ship.seat_of[i] == seat and ship.hp[i] > 0.0)
	var meal: String = Grinder.meal_words(ship, arena) if seat == "helm" or hooks else ""
	if meal == "":
		var line: String = tool_line(ship, seat, not (seat == "helm" and _volley_bar and _volley_bar.nose_off))
		return line if line != "" else _probe_words(ship, seat)
	return meal + ("   [CLICK] let go of the hook" if hooks and ship.hook_on != "" else "")


func _control_line(ship: Node, seat: String) -> String:
	var mode: String = Defs.CP_MODES[clampi(ship.cp_mode, 0, Defs.CP_MODES.size() - 1)].name
	var line := "COMMAND POINTS %d / %d   %s" % [ship.cp_used, ship.cp_supply(), mode]
	if seat == "helm":
		line += " (P to change)"
	elif not ship.helm_manned:
		line += "   NO PILOT   " + HelmLines.goes_off(ship)
	var off: String = ship.offline_summary()
	if off != "":
		line += "   " + ship.offline_note()
	return line


# --- Pilot ------------------------------------------------------------------------

## The fire button is held at a seat, not over a page.
func cut_held() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not designing


## Coming home, for the words in the middle of the pilot's screen: [state, metres to the
## middle of the dock's base]. "near" = your own Outpost or field post in the last 300 m,
## "catch" = its dock slows you now (DockCatch), "docked"; "" = none of it, or an enemy
## near. Flying off with the nose away from it is "" too: SHIFT's words.
const HOME_NEAR := 300.0
func homing(ship: Node) -> Array:
	var econ: Node = arena.economy
	if ship == null or not ship.alive or econ == null or econ.is_base(ship) or ShipSystems.shift_fight(ship, arena):
		return ["", 0.0]
	var b: Node = econ.docked_base(ship)
	if b != null:
		var far: float = ship.global_position.distance_to(b.global_position)
		var keys := Vector3(0, 0, -1) if _key_down("move_forward") and not pilot_locked() else Vector3.ZERO
		if DockCatch.acts(ship, keys, arena):
			return ["catch", far]
		if ship.velocity.length() > 2.0 and DockCatch.way_to(ship, b, -ship.global_basis.z) == INF:
			return ["", far]
		return ["docked", far]
	for o in econ.team_bases(ship.team):
		var d: float = o.global_position.distance_to(ship.global_position)
		if d < HOME_NEAR and o.count_alive("dock") > 0 and arena.same_space(o, ship):
			return ["near", d]
	return ["", 0.0]


## True while the pilot holds a lock-on pose (and the target still exists).
func pilot_locked() -> bool:
	if not _lock_on:
		return false
	var ship = arena.ships.get(_my().get("ship", 0))
	return ship != null and _my().get("seat", "") == "helm" and ship.lock_ok(arena)


## The pose offset the pilot holds toward the target, with soft detents on
## the six faces (nose, sides, stern, top, belly).
func pilot_face() -> Vector3:
	var f := _face_raw
	for k in [-PI, -PI / 2.0, 0.0, PI / 2.0, PI]:
		if absf(f.y - k) < FACE_SNAP:
			f.y = k
		if absf(f.x - k) < FACE_SNAP:
			f.x = k
		if absf(f.z - k) < FACE_SNAP:
			f.z = k
	return f


## Which face of your ship points at the target with this pose offset.
static func face_name(face: Vector3) -> String:
	var to_target := Basis.from_euler(face).inverse() * Vector3.FORWARD
	var names := [[Vector3.FORWARD, "NOSE"], [Vector3.BACK, "STERN"], [Vector3.RIGHT, "RIGHT SIDE"],
		[Vector3.LEFT, "LEFT SIDE"], [Vector3.UP, "TOP"], [Vector3.DOWN, "BELLY"]]
	var best := ""
	var bd := -2.0
	for n in names:
		var d: float = to_target.dot(n[0])
		if d > bd:
			bd = d
			best = n[1]
	return best if bd > 0.97 else best + " (angled)"


var _base_seen := 0   # the base whose deck you sit at: its view is set once, when you sit down

func _set_heading_from(ship: Node) -> void:
	stick = Vector2.ZERO
	_stick_px = Vector2.ZERO
	var f: Vector3 = -ship.global_basis.z
	if at_base_helm(ship) and _base_seen == ship.ship_id:
		return   # the view stays where it looked
	_base_seen = ship.ship_id if at_base_helm(ship) else 0
	base_lens = 1.0
	_head_yaw = atan2(-f.x, -f.z)
	_head_pitch = clampf(asin(clampf(f.y, -1.0, 1.0)), -1.35, 1.35)


## At the command deck of a base nothing flies: the mouse looks round, and the lock says whom
## all its guns fire at. The seat showed the pilot's keys, and none of them did anything (30 Dec).
func at_base_helm(ship: Node) -> bool:
	return ship != null and bool(ship.design.get("base", false)) and _my().get("seat", "") == "helm"


## Looking round goes on while the guns are on somebody: the view follows them and your
## hand turns it away from there, so another ship or part can be pointed at.
var _base_off := Vector2.ZERO
var _base_on := 0
var base_lens := 1.0   # the wheel: 1 = all round, less = closer. A frigate at 760 m was 40 px wide, no part of it could be pointed at

func _base_turn(by: Vector2) -> void:
	_base_off += by
	_head_yaw = wrapf(_head_yaw + by.x, -PI, PI)
	_head_pitch = clampf(_head_pitch + by.y, -1.2, 1.2)


func _base_view(ship: Node) -> void:
	var t = arena.ships.get(ship.target_id) if pilot_locked() else null
	if t == null:
		_base_on = 0
		return
	var to: Vector3 = (Smooth.pos(t) - Smooth.pos(ship)).normalized()
	var yaw := atan2(-to.x, -to.z)
	var pitch := asin(clampf(to.y, -1.0, 1.0))
	if _base_on != t.ship_id:
		_base_on = t.ship_id
		_base_off = Vector2.ZERO
	_head_yaw = wrapf(yaw + _base_off.x, -PI, PI)
	_head_pitch = clampf(pitch + _base_off.y, -1.2, 1.2)


## A click at the command deck: all guns on the part you point at, as from the control room.
func _mark_from_deck(ship: Node) -> void:
	# The ring lies in your base's direction of view, as far off as what it is on (SplitView).
	var from: Vector3 = _split._cams[0].global_position if _split_on() else _camera.global_position
	var near = arena.ships.get(_pilot_pick(ship, true))
	var far: float = near.global_position.distance_to(ship.global_position) if near != null else 1000.0
	var hit := under_sight(ship, from, (ship.global_position + pilot_heading() * far - from).normalized())
	if hit.is_empty():
		_show_notice("Nobody there to mark: put the ring on an enemy")
		return
	var at := Vector2(_head_yaw, _head_pitch)
	_call("declare_tile", [ship.ship_id, hit[0].ship_id, hit[1]])
	ship.target_id = hit[0].ship_id
	_forget_target = false
	_lock_on = true
	_base_view(ship)   # the view stays where it is: the next click is meant for the part beside it
	_base_turn(Vector2(wrapf(at.x - _head_yaw, -PI, PI), at.y - _head_pitch))


func pilot_heading() -> Vector3:
	if acro:
		return Basis(_acro_q) * Vector3.FORWARD
	return Basis.from_euler(Vector3(_head_pitch, _head_yaw, 0.0)) * Vector3.FORWARD


## A held key never changes its job (vision, as with SHIFT). When a target dies
## or a lock breaks, "around it" would turn into "turn" under your finger: the
## keys held at that moment do nothing until let go. The key row says so.
const TURN_KEYS := ["move_left", "move_right", "move_down", "move_up", "Z", "X"]
const GO_KEYS := ["move_forward", "move_back", "cruise"]   # same job locked or free: they keep working
var held_keys := {}   # those held since then


func _key_down(k: String) -> bool:
	if k == "Z" and Clarity.docked_now and Keybinds.yard_on_slide():
		return false   # at a dock that key only opens the yard
	if k == "Z" or k == "X":
		return Input.is_physical_key_pressed(KEY_Z if k == "Z" else KEY_X)
	return Input.is_physical_key_pressed(Keybinds.key(k)) if k == "cruise" else Input.is_action_pressed(k)


func _note_held_keys() -> void:
	for k in TURN_KEYS + GO_KEYS:
		if _key_down(k):
			held_keys[k] = true


func _steer_axis(neg: String, pos: String) -> float:
	return (1.0 if _key_down(pos) and not held_keys.has(pos) else 0.0) - (1.0 if _key_down(neg) and not held_keys.has(neg) else 0.0)


## The pilot does something new at the helm: a mouse pull or a fresh key press.
func _steers() -> bool:
	return stick.length() > 0.05 or (TURN_KEYS + GO_KEYS).any(func(k): return _key_down(k) and not held_keys.has(k))


## The held keys among these that wait to be let go, as printed on their caps.
func waiting_keys(of: Array) -> String:
	var out := PackedStringArray()
	for k: String in of:
		if not held_keys.has(k) or pilot_locked():
			continue
		var nm := k
		if InputMap.has_action(k):
			for e in InputMap.action_get_events(k):
				if e is InputEventKey:
					nm = Keybinds.key_name(e.physical_keycode if e.physical_keycode != 0 else e.keycode)
					break
		out.append(nm.to_upper())
	return " ".join(out)


## Under fire and no key for a while: the one large order (SitsStill). HUD draws sits.order.
var sits := SitsStill.new()
var _sits_volley := 0

func _step_sits(ship: Node, input: Dictionary, delta: float) -> void:
	var acts: bool = not (input.get("move", Vector3.ZERO) as Vector3).is_zero_approx() or _volley != _sits_volley \
		or Input.is_physical_key_pressed(Keybinds.key("cruise")) or _space_down_at >= 0.0
	_sits_volley = _volley
	var foes: Array = _fx.firing.keys().map(func(id: int) -> Node: return arena.ships.get(id)).filter(func(o: Node) -> bool: return is_instance_valid(o) and o.alive) if _fx != null else []
	# The last warning, a jump and what holds the ship have their own order in that place.
	var free: bool = not in_lesson() and NearEnd.shown(ship).is_empty() and ship.jump_charge <= 0.0 and not (jump_plate != null and jump_plate.stands()) \
		and not ShipSystems.stunned(ship, "helm")
	sits.step(arena, ship, foes, acts, pilot_locked(), free, delta)


func _pilot_input(ship: Node, delta: float) -> Dictionary:
	if _pilot_ship != ship.ship_id:
		_pilot_ship = ship.ship_id
		_set_heading_from(ship)
		# The autopilot holds a friend's distance to an enemy: you take over that,
		# target and side shown (vision, 24 Dec).
		_lock_on = CrewDrones.on(ship) and ship.helm_mode == "lock" and ship.lock_ok(arena)
		_forget_target = not _lock_on   # a target a bot chose at this helm is not yours
		_face_raw = ship.helm_face if _lock_on else Vector3.ZERO
		if _lock_on:
			stance_face = -1
	var back := ""
	if _pilot_away:
		_pilot_away = false
		back = HelmLines.back(ship)
		if back != "":
			_show_notice(back)
		if not _lock_on:
			_set_heading_from(ship)   # where the nose is now, not where it was
			_acro_q = ship.global_basis.get_rotation_quaternion()
	if _lock_on and not ship.lock_ok(arena):
		_lock_on = false
		_note_held_keys()
		_set_heading_from(ship)
		var gone = arena.ships.get(ship.target_id if ship.target_id != 0 else _lock_was)
		if back != "" or gone != null and gone.wreck >= 0.0:
			pass   # said just now, or the news line names the wreck and its chance
		elif gone == null or not gone.alive:
			_show_notice("WRECK BLEW UP: scrap only" if gone != null and gone._hulk != null else "TARGET DESTROYED   (right click: lock the next one)")
		else:
			var why: String = arena.galaxy.lock_lost_words(ship, gone) if arena.galaxy else ""
			_show_notice(why if why != "" else "Lock lost: back to free flight (right click locks again)")
			Sfx.ui("lock_off", Sfx.level("lock_off") + 4.0)   # ui() takes 4 off
	if _lock_on:
		_lock_was = ship.target_id
	for h in held_keys.keys():
		if pilot_locked() or not _key_down(h):
			held_keys.erase(h)   # let go (or circling again): the key works
	var side := _steer_axis("move_left", "move_right")
	var updown := _steer_axis("move_down", "move_up")
	var fwd := Input.get_axis("move_forward", "move_back")
	var yx := _steer_axis("Z", "X")
	if pilot_locked():
		# Y/X roll the pose about the line to the target.
		_face_raw.z = wrapf(_face_raw.z - yx * 1.6 * delta, -PI, PI)
		_set_heading_from(ship)
		if stance_face >= 0:
			var k := _stance_index()
			var pose: Vector3 = CombatShip.STANCE_FACES[k][2]
			_face_raw = Vector3(pose.x, pose.y, _face_raw.z)
		var t = arena.ships.get(ship.target_id)
		var mv := Vector3(side, updown, fwd)
		if t and (spot.z <= 0.0 or _spot_for != t.ship_id):
			spot = default_spot(ship, t)
			_spot_for = t.ship_id
		if spot_edit:
			mv = Vector3.ZERO
		elif mv.length() > 0.1:
			_spot_dirty = true   # A/D/Q/E/W/S fly by hand; the spot follows
		elif _spot_dirty and t:
			_spot_dirty = false
			spot = CombatShip.spot_of(t, ship.global_position)
		return {"pilot": 1, "lock": true, "face": pilot_face(), "move": mv, "volley": _volley,
			"spot": spot if (Defs.PREFERRED_SPOT and not _spot_dirty) else Vector3.ZERO}
	var lim: Vector2 = ship.turn_limits(ship.turn_thrusters(), float(ship.types.size()))
	if acro:
		# Free roll: A/D yaw and Z/X roll about the ship's own axes.
		var rate := minf(lim.x, 1.2) * delta
		_acro_q = (_acro_q * Quaternion(Vector3.UP, -side * rate) * Quaternion(Vector3.FORWARD, yx * rate * 1.4)).normalized()
		# Don't wind up far ahead of what the ship can follow.
		var cur: Quaternion = ship.global_basis.get_rotation_quaternion()
		if cur.angle_to(_acro_q) > 1.2:
			_acro_q = cur.slerp(_acro_q, 1.2 / cur.angle_to(_acro_q))
		return {"pilot": 1, "lock": false, "acro": _acro_q, "heading": Basis(_acro_q) * Vector3.FORWARD,
			"move": Vector3(0.0, updown, fwd), "volley": _volley}
	# Free flight: the stick (mouse) and A/D turn the heading as fast as the
	# ship can; the steer point never runs far ahead of the nose, so when the
	# pull ends the turn ends.
	if at_base_helm(ship):
		return {"pilot": 1, "lock": false, "heading": -ship.global_basis.z, "move": Vector3.ZERO, "volley": _volley}
	stick_ease(delta)
	_head_yaw = wrapf(_head_yaw - (stick.x * lim.x + side * minf(lim.x, 1.0)) * delta, -PI, PI)
	_head_pitch = clampf(_head_pitch - stick.y * lim.x * delta, -1.35, 1.35)
	var nf: Vector3 = -ship.global_basis.z
	var n_yaw := atan2(-nf.x, -nf.z)
	var n_pitch := asin(clampf(nf.y, -1.0, 1.0))
	_head_yaw = wrapf(n_yaw + clampf(wrapf(_head_yaw - n_yaw, -PI, PI), -STICK_LEAD, STICK_LEAD), -PI, PI)
	_head_pitch = clampf(n_pitch + clampf(_head_pitch - n_pitch, -STICK_LEAD, STICK_LEAD), -1.35, 1.35)
	return {"pilot": 1, "lock": false, "heading": pilot_heading(), "move": Vector3(yx, updown, fwd), "volley": _volley}


## H: NOSE -> LEFT -> RIGHT -> TOP -> BELLY -> NOSE; from your own pose the nose.
static func next_face(now: int) -> int:
	return maxi(now, 0) % CombatShip.STANCE_FACES.size() + 1


func _stance_index() -> int:
	return clampi(stance_face - 1, 0, CombatShip.STANCE_FACES.size() - 1)


func stance_face_name() -> String:
	if stance_face < 0:
		return "YOUR POSE (H: back to presets)"
	return CombatShip.STANCE_FACES[_stance_index()][0]


## Spot picked when locking on: where you are now, pulled in to 75% of your
## gun reach (a newcomer never needs N).
func default_spot(ship: Node, t: Node) -> Vector3:
	var sp := CombatShip.spot_of(t, ship.global_position)
	sp.y = clampf(sp.y, -0.5, 0.5)
	sp.z = clampf(sp.z, _spot_min(ship), maxf(ship.weapon_reach() * 0.75, _spot_min(ship)))
	return sp


func _spot_min(ship) -> float:
	var t = arena.ships.get(ship.target_id) if ship else null
	return (ship.radius + (t.radius if t else 0.0) + 12.0) if ship else 30.0


## "BEHIND IT 320 m, above": the spot in words, from the enemy's view.
func spot_name() -> String:
	var yaw := absf(rad_to_deg(spot.x))
	var where := "AHEAD OF IT" if yaw < 30.0 else ("BEHIND IT" if yaw > 150.0 else ("ITS LEFT" if spot.x > 0.0 else "ITS RIGHT"))
	if yaw >= 30.0 and yaw <= 60.0:
		where = "AHEAD, " + ("LEFT" if spot.x > 0.0 else "RIGHT")
	elif yaw >= 120.0 and yaw <= 150.0:
		where = "BEHIND, " + ("LEFT" if spot.x > 0.0 else "RIGHT")
	var el := ""
	if spot.y > 0.35:
		el = ", above"
	elif spot.y < -0.35:
		el = ", below"
	return "%s %d m%s" % [where, roundi(spot.z), el]


func _pilot_toggle_lock() -> void:
	var ship = arena.ships.get(_my().get("ship", 0))
	if ship == null or _my().get("walk", 0) != 0:
		return
	if pilot_locked():
		_lock_on = false
		_forget_target = true   # letting go: the next lock starts from the nose
		_set_heading_from(ship)
		if at_base_helm(ship):   # its crew chooses again, else all guns stay on what you let go of
			_call("lock_target", [ship.ship_id, 0])
			ship.target_id = 0
		return
	# Vision 19 Dec: RMB locks what the nose points at. A remembered target
	# (one the crew chose) counts only when no enemy is in front, and never
	# one a bot chose at the helm or one you let go of (_forget_target).
	var pick := _pilot_pick(ship, true)
	if pick == 0 and ship.lock_ok(arena) and not _forget_target and not _own_wreck_waits(ship, arena.ships.get(ship.target_id)):
		pick = ship.target_id
	if pick == 0:
		pick = _pilot_pick(ship)
	if pick == 0:
		_no_lock = CloakWords.no_lock(ship, arena)
		_show_notice(_no_lock)
		Sfx.refused()
		return
	if pick != ship.target_id:
		_call("lock_target", [ship.ship_id, pick])
		ship.target_id = pick  # show it at once; the host confirms
	_forget_target = false
	_lock_on = true
	_face_raw = Vector3.ZERO
	spot = Vector3.ZERO


func _pilot_next_target() -> void:
	var ship = arena.ships.get(_my().get("ship", 0))
	if ship == null:
		return
	var list := []
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team != ship.team and s.alive and _seen(s) and arena.same_space(s, ship):
			list.append([s.global_position.distance_to(ship.global_position), id])
	Sides.foes_first(list, arena.ships)
	if list.is_empty():
		return
	var idx := 0
	for k in list.size():
		if list[k][1] == ship.target_id:
			idx = (k + 1) % list.size()
	_call("lock_target", [ship.ship_id, list[idx][1]])
	ship.target_id = list[idx][1]
	_lock_on = true


## A wreck counts as this many degrees further off the nose (knob).
const WRECK_PICK := 40.0


## Your team's own wreck is no target while a living foe is in sight of a fight
## (QA 24 Dec: back from the dead, the wreck lay under the nose and took the lock
## from the enemy who was shooting).
func _own_wreck_waits(ship: Node, t: Node) -> bool:
	if t == null or t.alive or t.team != ship.team:
		return false
	return arena.ships.values().any(func(o): return o.alive and o.visible and ShipSystems.fight_foe(ship, o) and arena.same_space(o, ship) \
		and o.global_position.distance_to(ship.global_position) < Defs.FIGHT_SIGHT)


## In sight, or named by the CLOSING line: that one has its corners and its name
## on the screen from 2 km, and a right click on it did nothing at all (29 Dec).
func _seen(s: Node) -> bool:
	return s.visible or Closing.shown.has(s.ship_id)


## The enemy nearest the middle of the pilot's view; any enemy if none is near.
func _pilot_pick(ship: Node, front_only := false) -> int:
	var fwd := pilot_heading()
	var best := 0
	var best_score := -INF
	for id in arena.ships:
		var s = arena.ships[id]
		if not Hulk.boardable(s, ship.team) or not _seen(s) or not arena.same_space(s, ship) or _own_wreck_waits(ship, s):
			continue
		var to: Vector3 = s.global_position - ship.global_position
		if front_only and to.dot(fwd) <= 0.0:
			continue
		# What the nose points at (vision 19 Dec): the angle decides, distance
		# only breaks near-ties (~1 deg weighs like 100 m).
		var ang := rad_to_deg(acos(clampf(to.normalized().dot(fwd), -1.0, 1.0)))
		var score: float = -ang - to.length() / 100.0
		if not s.alive:
			score -= WRECK_PICK   # a wreck never takes the lock from a living enemy nearby
		elif Sides.harmless(s):
			score -= Sides.TRADER_PICK   # nor does a trader
		if score > best_score:
			best_score = score
			best = id
	return best


## Pilot camera. G (2026-12-08): "a smooth back view". Straight behind your
## ship's nose, a little above, horizon kept level, smoothly damped.
## Locked on there are two views (vision 2026-12-23):
## - FAR: the free-flight view, your ship just as big and low in the middle,
##   but looking along the line to the target instead of along your nose, so
##   the target stays on screen whatever side you show it. Bracket and target
##   window carry the target; the camera never zooms out to fit it.
## - PAIR (close fights): from the side and above, the lens set so the two
##   ships span LOCK_SPAN of the width and you see which tile your shot hit.
##   Used while your own ship stays readable there, and always through the
##   distance bots fight at (BotBrain.preferred_range) plus a margin.
## _tele: 0 = free/far view, 1 = pair view. Provisional knobs. Every change of
## view is one glide (_glide), limited by how fast it turns.
var _tele := 0.0
var _lock_xf := Transform3D()
var _lock_own_at := Vector3.ZERO   # where your ship was when _lock_xf was made
var _lock_fov := 70.0
const GUN_POV_FOV := 50.0  # gun view lens (deg, vertical); hold right = 28
const PilotHud := preload("res://scripts/combat/pilot_hud.gd")
const LOCK_SHIFT := 0.06
const LOCK_SPAN := 0.76    # the two ships together span this much of the width (r5: ships and hits big)
const LOCK_ELEV := 38.0    # degrees above the line between the ships
const LOCK_YAW := 65.0     # degrees round from straight behind your ship (pair lies across the wide screen)
const LOCK_DIST := 1.6     # camera distance from the pair's middle, x their distance
const PAIR_IN := 0.095     # your ship at least this share of the width there: the pair view comes in
const PAIR_OUT := 0.075    # ... narrower than this it goes (Vanguard on a Ranger: 243 m in, 320 m out)
const PAIR_FIGHT := 1.35   # x BotBrain.preferred_range: inside this a fight is on, so the pair view
const PAIR_FIGHT_IN := 0.07    # holds down to these smaller shares (a shuttle against a frigate)
const PAIR_FIGHT_OUT := 0.06
const PAIR_FAR := 270.0        # m: from farther off never the pair view, however long your ship is
const PAIR_FAR_OUT := 324.0    # ... and on beyond this (a Lighthouse had it past 600 m: the enemy a dot, itself small at the edge)
const PAIR_DWELL := 4.0    # s: at least this long between two switches on one target
var _pair := false         # locked on in the pair view
var _pair_hold := false    # ... with the ship that holds us in the frame
var _pair_t := 0.0         # s until the view may switch again
var _pair_id := 0          # the target _pair was decided for


func pilot_fov(base: float) -> float:
	return lerpf(_back_fov, _view_fov(base), smoothstep(0.0, 1.0, _back_k)) if _back else _view_fov(base)


func _view_fov(base: float) -> float:
	if at_base_helm(arena.ships.get(_my().get("ship", 0))):
		return rad_to_deg(2.0 * atan(tan(deg_to_rad(base) * 0.5) * base_lens))
	return _lock_fov if _tele > 0.0 else base


## The ship hooking or tractoring ours, or null.
func _holding_us(ship: Node) -> Node:
	var me := "ship:%d" % ship.ship_id
	for id in arena.ships:
		var o = arena.ships[id]
		if o == ship or not o.alive or not arena.same_space(o, ship):
			continue
		var hk := str(o.get("hook_on"))
		if hk == me or hk.begins_with(me + ":") or str(o.get("tractor_on")) == me:
			return o
	return null


## The pair view of your ship and a target at en: {xf, fov, own (your ship's
## share of the screen width)}.
func _pair_view(ship: Node, en: Vector3, en_r: float, holder: Node) -> Dictionary:
	var own: Vector3 = Smooth.pos(ship)
	var to := en - own
	var d := maxf(to.length(), 1.0)
	var dir := to / d
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else (Smooth.xf(ship).basis.y as Vector3)
	var side := dir.cross(up).normalized()
	var r: float = ship.radius
	# Vision r3: seen from above (decks, tiles and damage read like Cosmoteer),
	# from behind your ship and a little to the side, looking at the middle
	# of the pair; then the lens is set so the two ships span ~LOCK_SPAN of
	# the width. Far back + narrow lens keeps your ship from looming.
	var mid := own.lerp(en, 0.5)
	# A ship holding us (hook or tractor) joins the frame (vision v15).
	var fit: Array = [[own, r], [en, en_r]]
	if holder:
		fit.append([holder.global_position, float(holder.radius)])
		mid = (own + en + holder.global_position) / 3.0
		d = maxf(d, maxf(own.distance_to(holder.global_position), en.distance_to(holder.global_position)))
	var dist := maxf(d * LOCK_DIST, r * 8.0)
	var el := deg_to_rad(LOCK_ELEV)
	var yw := deg_to_rad(LOCK_YAW)
	var flat := -dir * cos(yw) - side * sin(yw)
	var pos := mid + flat * cos(el) * dist + up * sin(el) * dist
	var fwd := (mid - pos).normalized()
	var vs := get_viewport().get_visible_rect().size
	var aspect := vs.x / maxf(vs.y, 1.0)
	var cb := Basis.looking_at(fwd, up)
	var inv := cb.inverse()
	var th := 0.0   # tan of half the horizontal view
	var tv := 0.0   # ... and of the vertical
	for e in fit:
		var q: Vector3 = inv * ((e[0] as Vector3) - pos)
		var z: float = maxf(-q.z, 1.0)
		th = maxf(th, (absf(q.x) + float(e[1])) / z / LOCK_SPAN)
		tv = maxf(tv, (absf(q.y) + float(e[1])) / z / 0.8)
	tv = maxf(tv, th / aspect)
	var want_fov := clampf(rad_to_deg(2.0 * atan(tv)), 10.0, 72.0)
	var th_f := maxf(tan(deg_to_rad(want_fov) * 0.5) * aspect, 0.01)
	# Your ship's width on screen, from its cells' bounds.
	var box := PilotHud.ship_box(ship)
	var sxf := Smooth.xf(ship)
	var lo := INF
	var hi := -INF
	var low := INF   # its lowest point, in half screen heights from the middle
	for k in 8:
		var c: Vector3 = inv * (sxf * box.get_endpoint(k) - pos)
		low = minf(low, c.y / maxf(-c.z, 1.0) / th_f * aspect)
		var x := c.x / maxf(-c.z, 1.0) / th_f * 0.5
		lo = minf(lo, x)
		hi = maxf(hi, x)
	# The ship panel and globe sit on the left: slide the pair LOCK_SHIFT of
	# the width to the right (camera moves, lens and fit stay the same).
	# A very big ship slides on until its left end clears the volley bar.
	var shift := LOCK_SHIFT
	if _volley_bar != null and _volley_bar.visible and _volley_bar.shows:
		var bar := _volley_bar.get_global_rect()
		if low < 1.0 - (bar.position.y - BAR_TITLE) / vs.y * 2.0:
			shift = maxf(shift, minf((bar.end.x + 10.0) / vs.x - 0.5 - lo, 0.48 - hi))
	pos -= cb.x * (shift * 2.0 * th_f * (mid - pos).length())
	return {"xf": Transform3D(cb, pos), "fov": want_fov, "own": hi - lo}


## Does the pair view fit now? Looser when it is already on (hysteresis).
func _pair_fits(ship: Node, t: Node, own: float, on: bool) -> bool:
	var d := Smooth.pos(t).distance_to(Smooth.pos(ship))
	if d > (PAIR_FAR_OUT if on else PAIR_FAR):
		return false
	if own >= (PAIR_OUT if on else PAIR_IN):
		return true
	return d <= BotBrain.preferred_range(t, ship) * PAIR_FIGHT and own >= (PAIR_FIGHT_OUT if on else PAIR_FIGHT_IN)


## Decides pair or far view for a locked target and moves the pair camera.
func _lock_frame(ship: Node, t: Node, delta: float) -> void:
	_pair_t = maxf(0.0, _pair_t - delta)
	var en := Smooth.pos(t)
	var en_r := float(t.radius)
	var id: int = t.ship_id
	var holder := _holding_us(ship)
	var v := _pair_view(ship, en, en_r, null)
	if id != _pair_id:
		# A new target: decide at once, no dwell.
		_pair_id = id
		_pair = _pair_fits(ship, t, v.own, false)
		_pair_t = PAIR_DWELL
	elif _pair_t <= 0.0 and _pair != _pair_fits(ship, t, v.own, _pair):
		_pair = not _pair
		_pair_t = PAIR_DWELL
	if holder and _pair:
		# It joins only while your own ship stays readable; else its marker shows it.
		var vh := _pair_view(ship, en, en_r, holder)
		_pair_hold = float(vh.own) >= (PAIR_FIGHT_OUT if _pair_hold else PAIR_FIGHT_IN)
		if _pair_hold:
			v = vh
	else:
		_pair_hold = false
	_pair_cam(ship, v, delta)


func _pair_cam(ship: Node, v: Dictionary, delta: float) -> void:
	var want: Transform3D = v.xf
	var own := Smooth.pos(ship)
	var k := clampf(delta * 5.0, 0.0, 1.0)
	if _tele <= 0.0 or _chase_snap:
		_lock_xf = want
		_lock_fov = v.fov
	else:
		# Eased is where your ship stands in the picture, not where the camera
		# stands in space: a camera that eases its own place cuts straight through
		# the pair when the enemy passes you (ram), and trails behind fast ships.
		var from := _lock_xf.basis.inverse() * (_lock_xf.origin - _lock_own_at)
		var to := want.basis.inverse() * (want.origin - own)
		var turned := _lock_xf.basis.slerp(want.basis, k).orthonormalized()
		_lock_xf = Transform3D(turned, own + turned * from.lerp(to, k))
		_lock_fov = lerpf(_lock_fov, v.fov, k)
	_lock_own_at = own


## The pilot camera: free/far view, blended into the pair view when close.
## When the locked ship dies the camera stays on its wreck for KILL_HOLD s
## (pair view: framed as before; far view: it keeps facing it), so the kill
## is the picture (G's ship-death clip standard), not a snap away. Steering, a
## new lock or another enemy firing at you ends that at once.
const KILL_HOLD := 3.5       # s at least, and until its great blast is over:
const BLAST_LOOK_FOE := 1.5   # s after that
var _kill_hold := 0.0
var _kill_id := 0
var _kill_age := 0.0
var _kill_at := Vector3.ZERO
var _kill_r := 10.0
var _framed_id := 0
var _look_at = null   # where the locked target (or its fresh wreck) is, or null

## Every change of view (locking on, close view <-> far view, letting go, the
## way back from a wreck) is limited by how fast it TURNS, not by a fixed second
## (vision 23 Dec: up to 9 % of the screen jumped as rocks swept past).
## Knobs; tools/flash_check.py on --playtest=kill_cam decides.
const BACK_TURN := 40.0         # deg/s, also when you lock on
const BACK_TURN_STEER := 60.0   # ... when you steer: you need to see ahead
# Vision 23 Dec: 30, so the close view of a target ahead (~70 deg round) fades too.
# Turning farther than that swept close rocks over 5.6 % of the screen in a frame
# (limit 3): tools/lock_flash.sh measures it, look at its number before raising this.
const FADE_ANGLE := 30.0       # deg: a lock that would turn the view farther than this fades over instead ...
const FADE_TIME := 0.4         # ... in this many seconds (turning that far takes 2 to 4 s)
const BACK_EASE := 80.0         # deg/s2 it picks up speed with
const BACK_MIN := 1.0           # s at least, for the change of place and lens
var _back := false
var _back_steer := false
var _back_k := 0.0       # 0 = the view as it was, 1 = there
var _back_all := 0.0     # deg to turn in all
var _back_speed := 0.0
var _back_fov := 70.0    # the old view's lens ...
var fade_angle := FADE_ANGLE   # (scripted clips compare others)
var _cut := false        # the old view is being copied: the next frame shows the new one
var cut_frame := -10     # when that was (guards)
var _bar_lift := 0.0     # half screen heights your ship is raised by to clear the gun bar on the way
var _back_tele := 0.0
var _back_want := Quaternion.IDENTITY   # last frame's goal
var _back_at := Vector3.ZERO   # ... and where it had your ship on screen
var _chase_in := Vector2i(-1, -1)   # [ship, its system] the view last stood behind
var _arrive_snap := 0.0
var _chase_snap := false       # the new view starts at its goal at once: the glide does the easing
var _out_rot := Quaternion.IDENTITY   # last frame's camera
var _out_at := Vector3.ZERO
var _out_fov := 70.0
var _out_frame := -10


func pilot_cam(ship: Node, delta: float) -> Transform3D:
	var f0 := 70.0 if _split_on() else 75.0
	var fresh := Engine.get_process_frames() - _out_frame > 2
	if fresh:
		_kill_hold = 0.0
	var want := _cam_want(ship, delta)
	if fresh:
		_back = false       # just back at the helm: nothing to come from
		_cut = false
	if _cut:
		_cut = false
		_back = false
		cut_frame = Engine.get_process_frames()
		_split.fade_view(FADE_TIME)
	var own := Smooth.pos(ship)
	var rot := want.basis.get_rotation_quaternion()
	var at := _on_screen(want, _view_fov(f0), own)
	if _back and _back_all <= 0.0 and pilot_locked() and _split_on() and rad_to_deg(_out_rot.angle_to(rot)) > fade_angle:
		_cut = true
		_split.hold_view()
		rot = _out_rot
		at = _back_at
	elif _back:
		var left := rad_to_deg(_out_rot.angle_to(rot))
		# The goal turns too (you steer, or circle the target): keep up with it.
		var turning := rad_to_deg(_back_want.angle_to(rot)) / maxf(delta, 0.001) if _back_all > 0.0 else 0.0
		_back_want = rot
		var top := BACK_TURN_STEER if _back_steer else BACK_TURN
		var go := minf(minf(top, left * 3.0 + 4.0) + turning, maxf(top, turning + 20.0))
		_back_speed = minf(_back_speed + BACK_EASE * delta, go)
		var step := minf(_back_speed * delta, left)
		_back_all = maxf(_back_all, maxf(left, 0.001))
		if left > 0.001:
			rot = _out_rot.slerp(rot, step / left).normalized()
		left -= step
		_back_k = maxf(_back_k, minf(_back_k + delta / BACK_MIN, 1.0 - left / _back_all if _back_all > 1.0 else 1.0))
		at = _back_at.lerp(at, smoothstep(0.0, 1.0, _back_k))
		if left < 0.3 and _back_k > 0.995:
			_back = false
	# On the way your ship crosses the gun bar: it goes over it, never behind it.
	var over_bar := _bar_need(ship, _place_cam(Basis(rot), at, pilot_fov(f0), own), pilot_fov(f0)) if _back and pilot_locked() else 0.0
	_bar_lift = lerpf(_bar_lift, over_bar, clampf(delta * (10.0 if over_bar > _bar_lift else 2.5), 0.0, 1.0))   # up at once, down gently
	at.y += _bar_lift
	_out_rot = rot
	_out_at = at
	_out_fov = pilot_fov(f0)
	_out_frame = Engine.get_process_frames()
	return _place_cam(Basis(rot), at, _out_fov, own)


## A new view: glide there from what is on screen now.
func _glide() -> void:
	_back_tele = pair_blend()
	_back_fov = _out_fov
	_back_at = _out_at
	if not _back:
		_back_speed = 0.0
	_back = true
	_back_steer = false
	_bar_lift = 0.0   # (_out_at has it)
	_back_k = 0.0
	_back_all = 0.0
	_chase_snap = true


## The wreck view is over.
func _leave_wreck() -> void:
	_kill_hold = 0.0
	_pair = false
	_pair_id = 0
	_glide()


## 0 = free/far view, 1 = pair view, in between on the way.
func pair_blend() -> float:
	return lerpf(_back_tele, _tele, smoothstep(0.0, 1.0, _back_k)) if _back else _tele


## An enemy other than the one that just died has a shot on its way to you.
func _under_fire() -> bool:
	for id in _fx.shooters:
		var o = arena.ships.get(id)
		if o != null and o.alive:
			return true
	return false


func _cam_want(ship: Node, delta: float) -> Transform3D:
	var t = arena.ships.get(ship.target_id)
	_look_at = null
	if at_base_helm(ship):
		_base_view(ship)
		_kill_hold = 0.0
		_framed_id = 0
		_pair = false
		_pair_id = 0
		_look_at = Smooth.pos(ship) + pilot_heading() * 20000.0
	elif pilot_locked() and t != null and t.alive:
		if _kill_hold > 0.0:
			_leave_wreck()
		elif _framed_id != t.ship_id:
			_glide()
		_framed_id = t.ship_id
		_kill_at = Smooth.pos(t)
		_kill_r = float(t.radius)
		_kill_hold = 0.0
		_look_at = _kill_at
		_lock_frame(ship, t, delta)
	else:
		if _framed_id != 0:
			var was = arena.ships.get(_framed_id)
			if was == null or not was.alive:
				_kill_hold = KILL_HOLD   # it died while locked: hold on the wreck
				_kill_id = _framed_id
				_kill_age = 0.0
				_note_held_keys()
			else:
				_glide()   # let go of it, or out of sight
			_framed_id = 0
		if _kill_hold > 0.0:
			_kill_age += delta
			var b := ArtFx.blast_of(_kill_id)
			_kill_hold = (KILL_HOLD if b.is_empty() else maxf(KILL_HOLD, ArtFx.burn_secs(b) + BLAST_LOOK_FOE)) - _kill_age
			if not b.is_empty():
				_kill_at = ArtFx.blast_place(b)
			if _kill_hold <= 0.0 or _steers() or _under_fire():
				_leave_wreck()
		if _back and _steers():
			_back_steer = true
		if _kill_hold > 0.0:
			_look_at = _kill_at
			if _pair:
				_pair_cam(ship, _pair_view(ship, _kill_at, _kill_r, null), delta)
		else:
			_pair = false
			_pair_id = 0
	var tele := 1.0 if _pair and not acro else 0.0
	if tele != _tele:
		_glide()
		_tele = tele
	var snap := _chase_snap
	var base := _chase_cam(ship, delta)
	_far_lift = lerpf(_far_lift, _bar_overlap(ship, base) if _look_at != null else 0.0, clampf(delta * 4.0, 0.0, 1.0) if not snap else 1.0)
	base.origin -= base.basis.y * _far_lift
	return _lock_xf if _tele > 0.0 else base


## The camera with this turn and lens that sees `own` at `at` (_on_screen).
func _place_cam(rot: Basis, at: Vector3, fov: float, own: Vector3) -> Transform3D:
	var tn := tan(deg_to_rad(fov) * 0.5)
	var z := exp(-at.z) / tn
	return Transform3D(rot, own - rot * Vector3(at.x * tn * z, at.y * tn * z, -z))


## Far lock: how far (m) the camera must drop so that your ship, drawn that
## much higher, clears the volley bar and its title line.
var _far_lift := 0.0
const BAR_TITLE := 26.0   # px the bar's title line and a gap take above it
const BAR_CLEAR := 40.0   # ... from behind: a gap you see (vision 29 Dec: a Lighthouse's stern stood on CHARGING)

func _bar_overlap(ship: Node, cam: Transform3D) -> float:
	if _volley_bar == null or not _volley_bar.visible or not _volley_bar.shows:
		return 0.0
	var h := get_viewport().get_visible_rect().size.y
	var tn := tan(deg_to_rad(70.0 if _split_on() else 75.0) * 0.5)
	var floor_y := 1.0 - (_volley_bar.global_position.y - BAR_CLEAR) / h * 2.0   # -1 bottom, 1 top
	var inv := cam.affine_inverse() * Smooth.xf(ship)
	var box := PilotHud.ship_box(ship)
	var need := 0.0
	for k in 8:
		var c: Vector3 = inv * box.get_endpoint(k)
		need = maxf(need, floor_y * maxf(-c.z, 1.0) * tn - c.y)
	return need


## The same on the way between two views, with any lens and only while your ship
## is near the bar sideways: how far it must go up, in half screen heights.
func _bar_need(ship: Node, cam: Transform3D, fov: float) -> float:
	if _volley_bar == null or not _volley_bar.visible or not _volley_bar.shows:
		return 0.0
	var vs := get_viewport().get_visible_rect().size
	var tn := tan(deg_to_rad(fov) * 0.5)
	var bar := _volley_bar.get_global_rect()
	var floor_y := 1.0 - (bar.position.y - BAR_CLEAR) / vs.y * 2.0
	var inv := cam.affine_inverse() * Smooth.xf(ship)
	var box := PilotHud.ship_box(ship)
	var low := INF
	var lo := INF
	var hi := -INF
	for k in 8:
		var c: Vector3 = inv * box.get_endpoint(k)
		var z := maxf(-c.z, 1.0) * tn
		low = minf(low, c.y / z)
		lo = minf(lo, c.x / z)
		hi = maxf(hi, c.x / z)
	var px := vs.y * 0.5   # half screen heights -> px from the middle
	# All of it while the ship touches the bar's width, none from 8 px clear of it.
	var over := minf(vs.x * 0.5 + hi * px - bar.position.x, bar.end.x - vs.x * 0.5 - lo * px) + 8.0
	return maxf(0.0, floor_y - low) * clampf(over / 8.0, 0.0, 1.0)


## A point as a camera with this lens sees it: x, y in half screen heights
## from the middle, z = log of its apparent size.
func _on_screen(xf: Transform3D, fov: float, p: Vector3) -> Vector3:
	var q := xf.basis.orthonormalized().inverse() * (p - xf.origin)
	var zt := maxf(-q.z, 0.1) * tan(deg_to_rad(fov) * 0.5)
	return Vector3(q.x / zt, q.y / zt, -log(zt))


## The aim ring in free flight (vision, 28 Dec, specs/aim-ring-plan.md): its middle
## keeps to a share of the half picture, up and down.
## Upward the whole ring (RING_R, its outer edge) stays under the row of warnings
## at the top (body_warn: 13 % of the picture down, one plate under a news line).
const RING_R := 54.0      # px
const RING_ROW := 26.0    # px, that row's lower edge below its 13 %
const RING_SOFT := 0.09   # radians before that in which the view begins to follow
## Downward its inner circle stays over the upper edge of your own ship, or the
## ship hides what you dive at (specs/dive-view-plan.md).
const RING_AIM := 30.0        # px, that circle (15) and as much air
const RING_DIVE_SOFT := 0.06  # radians
const RING_ROOM := 60.0   # px from the edge for a whole ring, while the view still comes after a hard pull

## The highest the middle of the ring may stand, as a share of the half picture,
## with this much air between the ring and the row.
static func ring_top(tall: float, air: float) -> float:
	return 1.0 - (tall * 0.13 + RING_ROW + RING_R + air) / (tall * 0.5)


## Angle of the ring over the middle of the picture, from the one it would have with
## the view following half way.
static func ring_height(a: float, fov: float, tall: float, low: float) -> float:
	var from := atan(ring_top(tall, 8.0) * tan(deg_to_rad(fov) * 0.5)) - RING_SOFT
	if a > from:
		return from + RING_SOFT * (1.0 - exp((from - a) / RING_SOFT))
	var to := low + RING_DIVE_SOFT
	return a if a >= to else to - RING_DIVE_SOFT * (1.0 - exp((a - to) / RING_DIVE_SOFT))


## The corners of a ship's hull and the top of its clone tank, in its own space.
static func ship_marks(ship: Node) -> Array:
	var box := PilotHud.ship_box(ship)
	var out := range(8).map(func(k): return box.get_endpoint(k))
	var tank: Array = ship._tank_body()
	if not tank.is_empty():
		out.append(tank[2] + Vector3(0, tank[3], 0))
	return out


## How low the ring may sink: the angle over the middle of the picture at which its
## inner circle just clears your ship, which tilts in the picture with it. The camera
## hangs at (0, 0.55, 3) ship radii * zoom.
func _ring_low(ship: Node, fov: float, tall: float) -> float:
	var key := [ship.ship_id, ship.radius, _zoom, fov, tall]
	if key == _ring_low_key:
		return _ring_low_is
	_ring_low_key = key
	var marks := ship_marks(ship)
	var arm: Vector3 = Vector3(0, 0.55, 3.0) * ship.radius * _zoom
	var gap := RING_AIM / (tall * 0.5) * tan(deg_to_rad(fov) * 0.5)
	var lo := -0.3
	var hi := RING_LEVEL - RING_DIVE_SOFT   # never so high that level flight changes
	for i in 10:
		var a := (lo + hi) * 0.5
		var tilt := Basis(Vector3.RIGHT, a)
		var top := -INF
		for at: Vector3 in marks:
			var c := tilt * at - arm
			top = maxf(top, c.y / maxf(-c.z, 0.1))
		if tan(a) - gap > top:
			hi = a
		else:
			lo = a
	_ring_low_is = hi
	return hi

const RING_LEVEL := 0.16   # radians the ring stands over the middle in level flight
var _ring_low_key := []
var _ring_low_is := 0.0


## The view b, tilted as far as it needs for the whole ring to be in it.
func _ring_whole(b: Basis, fwd: Vector3) -> Basis:
	var q := b.inverse() * fwd
	if q.z > -0.05:   # a turn about: it swings round by itself
		return b
	var tall := get_viewport().get_visible_rect().size.y
	var at := atan2(q.y, -q.z)
	var most := atan((ring_top(tall, 0.0) if at > 0.0 else 1.0 - RING_ROOM / (tall * 0.5)) * tan(deg_to_rad(pilot_fov(70.0)) * 0.5))
	return b if absf(at) <= most else (b * Basis(Vector3.RIGHT, at - signf(at) * most)).orthonormalized()


func _chase_cam(ship: Node, delta: float) -> Transform3D:
	var r: float = ship.radius
	var want: Transform3D
	var zm: float = _zoom
	# Out of a jump the view stands behind the ship at once: turning there
	# whipped the whole sky past in a fifth of a second. A client may hear of
	# the new system a tick before the new heading, so for a moment.
	var here := Vector2i(ship.ship_id, ship.system)
	if here.x == _chase_in.x and here.y != _chase_in.y:
		_arrive_snap = 0.15
	_chase_in = here
	_arrive_snap = maxf(0.0, _arrive_snap - delta)
	var snap := _chase_snap or _arrive_snap > 0.0
	_chase_snap = false
	if acro and not pilot_locked():
		# Free roll: the camera is fixed to the ship, rolls and loops with it.
		var bq: Basis = Smooth.xf(ship).basis.orthonormalized() * Basis(Vector3.RIGHT, -0.16)
		var ka := clampf(delta * 6.0, 0.0, 1.0) if not snap else 1.0
		_pilot_xform.basis = _pilot_xform.basis.slerp(bq, ka).orthonormalized()
		_pilot_xform.origin = Smooth.pos(ship) + _pilot_xform.basis * (Vector3(0, r * 0.55, r * 3.0) * zm)
		return _pilot_xform
	if _look_at != null:
		# Far lock: the free-flight view turned to the target, so your ship
		# keeps its size and place, and the target sits above it.
		var lb: Basis = ship.los_basis(Smooth.pos(ship), _look_at, _pilot_xform.basis.y) * Basis(Vector3.RIGHT, -0.16 * (base_lens if at_base_helm(ship) else 1.0))
		var kl := clampf(delta * 5.0, 0.0, 1.0) if not snap else 1.0
		_pilot_xform.basis = _pilot_xform.basis.slerp(lb, kl).orthonormalized()
		_pilot_xform.origin = Smooth.pos(ship) + _pilot_xform.basis * (Vector3(0, r * 0.55, r * 3.0) * zm)
		return _pilot_xform
	if Clarity.simple() or not Clarity.split():
		var fwd: Vector3 = -Smooth.xf(ship).basis.z
		var flat := Vector3(fwd.x, 0.0, fwd.z)
		if flat.length() < 0.2:
			flat = -_pilot_xform.basis.z
			flat.y = 0.0
		# Yaw follows the nose; pitch follows only half of it, so climbing
		# and diving show without the horizon swinging. Where that would take
		# the aim ring out of the middle of the picture, it follows fully.
		var nose := asin(clampf(fwd.y, -1.0, 1.0))
		var tall := get_viewport().get_visible_rect().size.y
		var b := Basis.looking_at(flat.normalized(), Vector3.UP) * Basis(Vector3.RIGHT, nose - ring_height(nose * 0.5 + RING_LEVEL, pilot_fov(70.0), tall, _ring_low(ship, pilot_fov(70.0), tall)))
		want = Transform3D(b, Smooth.pos(ship) + b * (Vector3(0, r * 0.55, r * 3.0) * zm))
		var kb := clampf(delta * 5.0, 0.0, 1.0) if not snap else 1.0
		_pilot_xform = Transform3D(_ring_whole(_pilot_xform.basis.slerp(want.basis, kb).orthonormalized(), fwd), want.origin)
		# Position always exactly behind (no lag sideways), only the turn eases.
		_pilot_xform.origin = Smooth.pos(ship) + _pilot_xform.basis * (Vector3(0, r * 0.55, r * 3.0) * zm)
		return _pilot_xform
	var b: Basis = ship.los_basis(Vector3.ZERO, pilot_heading(), Vector3.UP)
	b = b * Basis(Vector3.RIGHT, -0.12)
	want = Transform3D(b, Smooth.pos(ship) + b * (Vector3(0, r * 0.7, r * 2.9) * zm))
	var k := clampf(delta * 8.0, 0.0, 1.0)
	_pilot_xform = Transform3D(_pilot_xform.basis.slerp(want.basis, k).orthonormalized(), _pilot_xform.origin.lerp(want.origin, clampf(delta * 14.0, 0.0, 1.0)))
	if snap or _pilot_xform.origin.distance_to(want.origin) > r * 8.0:
		_pilot_xform = want
	return _pilot_xform


## The locked enemy your ship's scanner sees inside: [ship_id, tier] or [].
func scanned_target() -> Array:
	var me := _my()
	var mine = arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	if mine == null or mine.team != me.get("team", -1):
		return []
	var t = arena.ships.get(mine.target_id)
	var tier: int = mine.looks_inside(t)
	if tier <= 0:
		return []
	return [t.ship_id, tier]


## Screen rects of the HUD panels, for labels that must not hide under them.
func _publish_hud_blocks() -> void:
	var out: Array[Rect2] = []
	for c in [own_panel, ship_bar, supply_bars, _volley_bar, _tgt_panel, _globe, _target_view]:   # globe: notices kept off it; the target window of a gun: HEAT BAND ran into it
		# A panel faded out to nothing blocks nothing (the hidden target card
		# in the gun seat swallowed the target's name and bracket corners).
		if c != null and is_instance_valid(c) and c.is_visible_in_tree() and c.modulate.a > 0.05:
			out.append(c.get_global_rect())
	# The seat line / status panel (vision r5: the travel row covered "F1 help").
	if _hud and _hud.is_visible_in_tree() and _hud.text.strip_edges() != "":
		out.append(_hud.get_global_rect())
	var card := Clarity.card_rect()
	if card.size.x > 0.0:
		out.append(card)
	# The big notice line: world labels (body warning, galaxy names) keep out
	# of it while it shows (v0.15 audit: "COCKPIT EMPTY" ran through a label).
	if _notice and _notice.visible and _notice.modulate.a > 0.05 and _notice.text != "":
		var nf: Font = _notice.get_theme_font("font")
		var nfs: int = _notice.get_theme_font_size("font_size")
		var nr := _notice.get_global_rect()
		var lines := _notice.text.split("\n")
		var tw := 0.0
		for ln in lines:
			tw = maxf(tw, nf.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs).x)
		var th := nf.get_height(nfs) * lines.size()
		_notice_block = Rect2(nr.position.x + (nr.size.x - tw) / 2.0 - 12.0, nr.position.y - 6.0, tw + 24.0, th + 12.0)
		if Clarity.stands_now().has_area():
			_notice_block = Clarity.stands_rect
		out.append(_notice_block)
	# The red INCOMING line: the target's name and other marks step off it
	# (QA r11: it touched the TARGET line).
	if _incoming and _incoming.is_visible_in_tree() and _incoming.text != "" and _incoming_rect.size.x > 0.0:
		out.append(_incoming_rect)
	# The helm status lines (jump charging, cruise, "SPACE: fly to a jump
	# point"): the pilot's SHIFT/SPACE key row moves up out of them.
	if _volley_label and _volley_label.is_visible_in_tree() and _volley_label.text.strip_edges() != "":
		var vf: Font = _volley_label.get_theme_font("font")
		var vfs: int = _volley_label.get_theme_font_size("font_size")
		var vr := _volley_label.get_global_rect()
		var vlines := _volley_label.text.strip_edges().split("\n")
		var vw := 0.0
		for ln in vlines:
			vw = maxf(vw, vf.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, vfs).x)
		var vh := vf.get_height(vfs) * _volley_label.get_line_count()
		var vy := vr.position.y
		if _volley_label.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
			vy = vr.end.y - vh
		elif _volley_label.vertical_alignment == VERTICAL_ALIGNMENT_CENTER:
			vy = vr.position.y + (vr.size.y - vh) / 2.0
		Clarity.status_block = Rect2(vr.position.x + (vr.size.x - vw) / 2.0 - 8.0, vy - 4.0, vw + 16.0, vh + 8.0)
		out.append(Clarity.status_block)
	else:
		Clarity.status_block = Rect2()
	# The OUTSIDE window on foot: room labels step off it (audit 23 Dec: it
	# cut the top off "FIRE: hold R").
	if _window and _window.is_visible_in_tree():
		out.append(_window.get_global_rect().grow(4.0))
	Clarity.hud_blocks = out
	# The split view's target windows, apart: marks drawn in the main view
	# (tutorial ring) keep out of them; their own part labels still draw.
	# (_split writes them again once it has laid them out for this frame).
	Clarity.card_windows = _split.windows() if _split != null else ([] as Array[Rect2])


## What the marks in the world pass behind, as the panels stand in this very frame.
func _lay_mask() -> void:
	if is_inside_tree():
		PaneMask.lay(Clarity.hud_blocks, Clarity.card_windows, _globe.get_global_rect() if _globe != null and _globe.is_visible_in_tree() else Rect2())


## Mouse motion on the free-flight stick. The mouse moves a virtual point
## (_stick_px) around the centre; the pull is that point / STICK_PX. Moving
## back toward the centre ends the pull exactly at the centre; only a further,
## deliberate move (STICK_CENTRE_PX) starts a pull the other way.
var _stick_px := Vector2.ZERO
## Recent virtual mouse positions [time, px] for the on-screen trace (clips).
var stick_trace: Array = []
static var show_stick_trace := false


## Game-time clock of the stick (also right in recorded clips, where real
## time runs slower than the game).
var stick_clock := 0.0


func stick_drag(rel: Vector2) -> void:
	_stick_moved = stick_clock
	var out := _stick_px
	for a in 2:
		var d: float = rel[a]
		var cur: float = out[a]
		if cur != 0.0 and d != 0.0 and signf(d) != signf(cur):
			var nv := cur + d
			if signf(nv) != signf(cur):
				# Crossed the centre: it stops there; only motion beyond
				# STICK_CENTRE_PX pulls the other way.
				var rest := absf(nv)
				_stick_guard[a] = maxf(0.0, STICK_CENTRE_PX - rest)
				nv = signf(nv) * maxf(0.0, rest - STICK_CENTRE_PX)
			out[a] = nv
		elif cur == 0.0 and _stick_guard[a] > 0.0 and d != 0.0:
			var px := absf(d)
			if px <= _stick_guard[a]:
				_stick_guard[a] -= px
			else:
				out[a] = signf(d) * (px - _stick_guard[a])
				_stick_guard[a] = 0.0
		else:
			out[a] = cur + d
	_stick_px = out.limit_length(STICK_PX)
	stick = _stick_px / STICK_PX
	if show_stick_trace:
		stick_trace.append([_stick_moved, _stick_px])


## The pull holds while the mouse is being pushed or rests briefly out there,
## then loosens over time. A still mouse also clears the centre guard.
func stick_ease(delta: float) -> void:
	stick_clock += delta
	var rest := stick_clock - _stick_moved
	if rest > STICK_HOLD:
		_stick_px *= exp(-STICK_EASE * delta)
	if _stick_px.length() < 0.02 * STICK_PX:
		_stick_px = Vector2.ZERO
	stick = _stick_px / STICK_PX
	if rest > 0.3:
		_stick_guard = Vector2.ZERO


## For scripted drivers (tutorial autoplay, playtests, later bots): the mouse
## motion (px) that sets the stick to steer the nose toward a world point.
## Send it as one InputEventMouseMotion each frame: a closed loop.
func stick_toward(ship: Node, world_point: Vector3) -> Vector2:
	var to: Vector3 = world_point - ship.global_position
	if to.length() < 0.01:
		return -_stick_px
	var local: Vector3 = ship.global_basis.inverse() * to.normalized()
	# Angle off the nose, right (+x) and down (+y) like the mouse.
	var err := Vector2(atan2(local.x, -local.z), -asin(clampf(local.y, -1.0, 1.0)))   # elevation: a point behind never tips the nose over
	var want := (err / 0.6).limit_length(1.0) * STICK_PX
	return want - _stick_px


## The pilot room's own word (one voice with the title: a Frigate flies from
## its BRIDGE, a shuttle from its COCKPIT).
func _brain_word(ship) -> String:
	for b in ["command", "bridge"]:
		if b in ship.types:
			return ShipInterior.module_label(b)
	return "COCKPIT"


## Why the jump key did nothing (vision 24 Dec): the reason, then the place.
static func jump_answer(note: String) -> String:
	const FAR := "Fly to a jump point ("
	var k := Keybinds.label("jump").to_upper()
	if note.begins_with(FAR):
		return cap_text("[%s]" % k) + "  jumps only at a jump point: nearest " + note.trim_prefix(FAR).trim_suffix(")")
	return "%s: %s" % [k, note]

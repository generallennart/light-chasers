extends Node3D
## Primitive ship builder: place and remove parts on a 3D grid, one layer
## at a time (layer 0 is the crew deck), save, share as a text code, and
## test the ship straight away against any other design.
##
## Mouse: left = place, right click = remove, right drag = turn the view,
## wheel = zoom. Keys: 1-0 parts, Q/E layer down/up, M mirror, Tab seat,
## F shield facing, Ctrl+Z undo, T test, Esc menu.

const MENU := "res://scenes/main_menu.tscn"
const ARENA := "res://scenes/combat_arena.tscn"
const PARTS := ["hull", "armor", "helm", "bridge", "command", "reactor", "thruster", "shield", "laser", "cannon", "rocket", "pd", "clone", "medbay", "pod", "scanner", "deep_scanner", "mining", "cargo",
	"ion", "emp", "stunner", "halberd", "emitter", "prism", "aperture", "tractor", "firebomb", "breachbomb", "probe", "charge", "ram", "jump", "jump_l", "probe2", "ward", "drones", "reactor_l", "thruster_l", "shield_l"]
const PART_NAMES := {"hull": "Hull (corridor)", "armor": "Armour", "helm": "Helm", "bridge": "Bridge", "command": "Command deck", "reactor": "Reactor",
	"thruster": "Thruster", "shield": "Shield", "laser": "Laser", "cannon": "Cannon", "rocket": "Rockets",
	"pd": "Point defence", "clone": "Clone bay", "medbay": "Medbay", "pod": "Pod bay", "scanner": "Scanner", "deep_scanner": "Deep scanner", "mining": "Mining laser", "cargo": "Cargo bay",
	"ion": "Ion pulser", "emp": "EMP launcher", "stunner": "Stun EMP", "halberd": "Halberd beam", "emitter": "Beam emitter",
	"prism": "Focus prism", "aperture": "Beam aperture", "tractor": "Tractor beam", "firebomb": "Fire bombs",
	"breachbomb": "Breach bombs", "probe": "Hacking probes", "charge": "Explosive charge", "ram": "Ram spike",
	"jump": "Jump drive S", "jump_l": "Jump drive L", "probe2": "Hacking probes II", "ward": "Bomb ward", "drones": "Repair drone bay",
	"reactor_l": "Reactor L", "thruster_l": "Thruster L", "shield_l": "Shield L"}
const PART_HELP := {
	"hull": "Corridor tile: crew walk here. Cheap, 85 HP.",
	"armor": "Solid wall, 120 HP. Crew can't walk through it.",
	"helm": "A brain: the pilot sits here, 10 Command Points. Lose every helm/bridge/command deck and the ship is out.",
	"bridge": "Bigger brain (2x2): 24 Command Points, 300 HP. A bigger target too. Extra helms are backups that work once someone sits there.",
	"command": "Behemoth brain (3x3): 50 Command Points, 600 HP. The biggest target on the ship: protect it.",
	"reactor": "The heart: power for guns and shields. Lose every reactor and the ship is out; it explodes.",
	"thruster": "9 thrust. More thrusters per tile = faster and turns better.",
	"shield": "200 HP arc, 80 degrees each side of its facing. Regrows after 1.5 s without hits.",
	"laser": "3 x 30 damage volley every 5 s. Half damage on shields.",
	"cannon": "120 damage every 8 s, splash. Strong against shields.",
	"rocket": "180 damage homing rocket every 12 s. Point defence can shoot it.",
	"pd": "Shoots down rockets and boarding pods nearby.",
	"clone": "Respawn point for dead crew.",
	"medbay": "Heals crew standing in it.",
	"pod": "Launches a boarding pod at a declared room.",
	"scanner": "Looks inside the locked enemy (700 m): rooms and systems.",
	"deep_scanner": "Like the scanner, plus enemy crew, fires and breaches.",
	"mining": "Mining laser (2 cells long): mines asteroids and salvages wrecks once the economy lands.",
	"cargo": "Cargo bay: holds mined and salvaged goods once the economy lands.",
	"ion": "2 ion bolts every 7 s. Each strips a shield layer and stalls the arc 5 s, or switches a part off 5 s. Stacks.",
	"emp": "Slow EMP torpedo every 16 s (point defence can stop it). Switches off the shield generator it reaches, or everything within 1.5 cells. No hull damage.",
	"stunner": "EMP torpedo that also stuns the crew at stations in the blast for 3 s.",
	"halberd": "Beam every 10 s: sweeps a 12 m line across the target, 60 per part. Gets through one shield layer at half damage.",
	"emitter": "Beam array: makes the beam. Touch it to prisms and an aperture. 25 dmg/s per emitter.",
	"prism": "Beam array: each prism adds +50% (no more prisms than emitters). Heat rises with emitters x prisms.",
	"aperture": "Beam array: where the beam leaves. Click on, burns while powered; a heavy hit here blows the whole array.",
	"tractor": "Grabs a ship or small rock within 300 m. Pulls; hold Q to push; click again to let go.",
	"firebomb": "Slow bomb, point defence can stop it. Starts a fire in the room it hits.",
	"breachbomb": "Slow bomb, point defence can stop it. Tears a hull breach in the room it hits.",
	"probe": "Hacking probe: bounces off strong shields, sticks to the declared part. Click again to switch it on: the part goes off for 6 s. Crew tear it off with R.",
	"charge": "Blows up (300 damage, 2 cells) when destroyed or when the pilot holds K. Bombers, ship splitting.",
	"ram": "300 HP spike: rams deal 3x damage and take 0.2x.",
	"jump": "Jump drive for ships up to 45 tiles. Pilot presses Space at a jump point.",
	"jump_l": "Jump drive for any ship size.",
	"probe2": "Armoured hacking probe: reaches the 3 parts nearest where it sticks.",
	"ward": "Stops one fire or breach bomb every 12 s. Useless if the enemy brings no bombs.",
	"reactor_l": "Big reactor (2x2): 640 HP, costs less than four small ones. Counts as a reactor; a bigger blast when it dies.",
	"thruster_l": "Big thruster (2x2): 44 thrust, more than four small ones. Needs 2 clear cells behind.",
	"shield_l": "Big shield (2x2): 700 HP arc that regrows fast. Must sit on the OUTER hull with nothing in front of its face; small shields work through hull.",
	"drones": "Repair drone (placeholder): puts out fires, seals breaches, mends parts while switched on.",
}
const BOUNDS := Vector3i(12, 4, 16)
const SEAT_COLORS := {"helm": Color("f0e442"), "gun1": Color("56b4e9"), "gun2": Color("e69f00"), "gun3": Color("cc79a7"), "gun4": Color("ffffff")}
const ARC_COLOR := Color(0.34, 0.71, 0.91, 0.16)

## Anchor cell (lowest corner) -> [type, seat, facing, rot, ghost]. One
## entry per part; bigger parts cover more cells (see _owner).
var cells: Dictionary = {}
## Every covered cell -> the anchor of the part covering it.
var _owner: Dictionary = {}
var rot := 0
var ghost_brush := false
var design_name := "My ship"
var note := ""
var layer := 0
var tool := "hull"
var seat := "helm"
var facing := ""
var mirror := true

var _undo: Array = []
var _camera: Camera3D
var _cam_yaw := 0.6
var _cam_pitch := 0.75
var _cam_dist := 28.0
var _cam_target := Vector3.ZERO
var _ship_root: Node3D
var _grid: MeshInstance3D
var _arcs: MeshInstance3D
var _ghost: MeshInstance3D
var _ghost_mat: StandardMaterial3D
var _hover := Vector3i(0, 0, 0)
var _hover_ok := false
var _right_down := false
var _right_moved := 0.0
var _left_down := false
var _last_painted := Vector3i(999, 999, 999)

# UI
var _part_buttons: Dictionary = {}
var _seat_buttons: Dictionary = {}
var _facing_buttons: Dictionary = {}
var _mirror_box: CheckBox
var _ghost_box: CheckBox
var _layer_label: Label
var _name_edit: LineEdit
var _stats: RichTextLabel
var _cp_bar: ProgressBar
var _cp_label: Label
var _checks: RichTextLabel
var _load_pick: OptionButton
var _enemy_pick: OptionButton
var _mode_pick: OptionButton
var _status: Label
var _help: Label


func _ready() -> void:
	_build_world()
	_build_ui()
	var start := "Ranger"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--builder="):
			start = a.trim_prefix("--builder=")
	if Net.settings.has("builder_design") and DesignLib.has(str(Net.settings.builder_design)):
		start = str(Net.settings.builder_design)
	_load(start)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_screenshot(a.trim_prefix("--shot="))
		elif a == "--builder-selftest":
			_selftest()


# --- World ------------------------------------------------------------------------

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("0b0f1a")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.6, 0.7)
	e.ambient_light_energy = 0.7
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 55
	add_child(_camera)
	_camera.make_current()
	_ship_root = Node3D.new()
	add_child(_ship_root)
	_grid = MeshInstance3D.new()
	add_child(_grid)
	_arcs = MeshInstance3D.new()
	add_child(_arcs)
	_ghost = MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3.ONE * 1.02
	_ghost.mesh = gm
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost.material_override = _ghost_mat
	add_child(_ghost)
	var front := Label3D.new()
	front.text = "FRONT"
	front.font_size = 96
	front.pixel_size = 0.01
	front.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	front.position = Vector3(0, 0, -BOUNDS.z - 1.5)
	front.modulate = Color(1, 1, 1, 0.6)
	add_child(front)
	_place_camera()


func _place_camera() -> void:
	_cam_pitch = clampf(_cam_pitch, 0.08, 1.5)
	_cam_dist = clampf(_cam_dist, 6.0, 90.0)
	var t := _cam_target + Vector3(0, layer, 0)
	var off := Vector3(sin(_cam_yaw) * cos(_cam_pitch), sin(_cam_pitch), cos(_cam_yaw) * cos(_cam_pitch)) * _cam_dist
	_camera.position = t + off
	_camera.look_at(t, Vector3.UP)


func _rebuild() -> void:
	for c in _ship_root.get_children():
		c.queue_free()
	_owner.clear()
	for p in cells:
		for c in DesignLib.covered([cells[p][0], p.x, p.y, p.z, "", "", cells[p][3]]):
			_owner[c] = p
	for p in cells:
		var e: Array = cells[p]
		var sz := DesignLib.footprint(e[0], e[3])
		var node := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var on_layer: bool = layer >= p.y and layer < p.y + sz.y
		bm.size = Vector3(sz) - Vector3.ONE * (0.06 if on_layer else 0.2)
		node.mesh = bm
		node.position = _center(p, sz)
		var mat := StandardMaterial3D.new()
		var col: Color = Defs.MODULES[e[0]].color
		mat.albedo_color = col
		if e[0] in ["helm", "bridge", "command", "reactor"]:
			mat.emission_enabled = true
			mat.emission = col
			mat.emission_energy_multiplier = 0.6
		if not on_layer or e[4]:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.22 if absi(p.y - layer) == 1 else 0.08
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if e[4]:
			# Ghost: a planned part, drawn as a pale see-through frame.
			mat.albedo_color = Color(col.lightened(0.5), 0.3 if on_layer else 0.1)
		node.material_override = mat
		_ship_root.add_child(node)
		# Labels: who fires a gun, and where the heart and brain are.
		var text := ""
		var tcol := Color.WHITE
		if e[0] in DesignLib.WEAPONS:
			text = {"helm": "P", "gun1": "1", "gun2": "2", "gun3": "3", "gun4": "4"}.get(e[1], "?")
			tcol = SEAT_COLORS.get(e[1], Color.WHITE)
		elif e[0] in Defs.BRAINS:
			text = {"helm": "HELM", "bridge": "BRIDGE", "command": "COMMAND"}[e[0]]
		elif e[0] == "reactor":
			text = "REACTOR"
		elif e[0] == "shield":
			text = {"": "S", "front": "S^", "back": "Sv", "left": "<S", "right": "S>"}.get(e[2], "S")
		if e[4] and on_layer:
			text = "plan " + (text if text != "" else str(PART_NAMES.get(e[0], e[0])).to_lower())
		if text != "" and (on_layer or e[0] in ["helm", "bridge", "command", "reactor"]):
			var l := Label3D.new()
			l.text = text
			l.font_size = 64 if text.length() == 1 else 40
			l.pixel_size = 0.01
			l.outline_size = 12
			l.modulate = tcol if on_layer else Color(tcol, 0.5)
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = on_layer
			l.position = _center(p, sz) + Vector3(0, sz.y * 0.5 + 0.25, 0)
			_ship_root.add_child(l)
	_draw_grid()
	_draw_arcs()
	_refresh_info()


func _draw_grid() -> void:
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	var y := layer - 0.5
	for x in range(-BOUNDS.x, BOUNDS.x + 2):
		var c := Color(1, 1, 1, 0.22 if x == 0 or x == 1 else 0.08)
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(x - 0.5, y, -BOUNDS.z - 0.5))
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(x - 0.5, y, BOUNDS.z + 0.5))
	for z in range(-BOUNDS.z, BOUNDS.z + 2):
		var c := Color(1, 1, 1, 0.08)
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(-BOUNDS.x - 0.5, y, z - 0.5))
		im.surface_set_color(c)
		im.surface_add_vertex(Vector3(BOUNDS.x + 0.5, y, z - 0.5))
	im.surface_end()
	_grid.mesh = im


## Every shield's arc as a flat fan around the ship: gaps are where flankers go.
func _draw_arcs() -> void:
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = false
	var r := 3.0
	for p in _owner:
		r = maxf(r, Vector2(p.x, p.z).length() + 3.0)
	var any := false
	var half := deg_to_rad(Defs.SHIELD_ARC_DEG)
	for p in cells:
		if cells[p][0] != "shield":
			continue
		if not any:
			im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
			any = true
		var dir := _arc_dir(Vector3i(_center(p, DesignLib.footprint("shield", cells[p][3])).round()), cells[p][2])
		var a0 := atan2(dir.x, -dir.z)
		var steps := 24
		for k in steps:
			var t0 := a0 - half + 2.0 * half * k / steps
			var t1 := a0 - half + 2.0 * half * (k + 1) / steps
			for v in [Vector3.ZERO, Vector3(sin(t0), 0, -cos(t0)) * r, Vector3(sin(t1), 0, -cos(t1)) * r]:
				im.surface_set_color(ARC_COLOR)
				im.surface_add_vertex(v + Vector3(0, layer - 0.48, 0))
	if any:
		im.surface_end()
	_arcs.mesh = im


func _arc_dir(p: Vector3i, f: String) -> Vector3:
	if DesignLib.FACING_DIRS.has(f):
		return DesignLib.FACING_DIRS[f]
	var c := Vector3(p.x, 0, p.z)
	return c.normalized() if c.length() > 0.1 else Vector3.FORWARD


# --- Editing ----------------------------------------------------------------------

func _center(anchor: Vector3i, sz: Vector3i) -> Vector3:
	return Vector3(anchor) + Vector3(sz - Vector3i.ONE) * 0.5


func _snapshot() -> void:
	_undo.append(cells.duplicate(true))
	if _undo.size() > 80:
		_undo.pop_front()


func _in_bounds(p: Vector3i) -> bool:
	return absi(p.x) <= BOUNDS.x and absi(p.y) <= BOUNDS.y and absi(p.z) <= BOUNDS.z


## Mirror image of a part's anchor (the part keeps its width).
func _mirror_of(p: Vector3i, sz := Vector3i.ONE) -> Vector3i:
	return Vector3i(-p.x - (sz.x - 1), p.y, p.z)


## True if a part of footprint sz fits at anchor p (cells free, or held by
## the part at p itself, which gets replaced).
func _fits(p: Vector3i, sz: Vector3i) -> bool:
	for dx in sz.x:
		for dy in sz.y:
			for dz in sz.z:
				var c := p + Vector3i(dx, dy, dz)
				if not _in_bounds(c):
					return false
				if _owner.has(c) and _owner[c] != p:
					return false
	return true


func _place(p: Vector3i) -> void:
	var sz := DesignLib.footprint(tool, rot)
	if not _fits(p, sz):
		_say("No room: a %s needs %d x %d x %d free cells there (R turns it)." % [PART_NAMES[tool], sz.x, sz.z, sz.y])
		return
	var f := facing if tool == "shield" else ""
	var s := seat if tool in DesignLib.WEAPONS else ""
	cells[p] = [tool, s, f, rot, ghost_brush]
	_rebuild_owner()
	var m := _mirror_of(p, sz)
	if mirror and m != p and _fits(m, sz):
		var mf: String = {"left": "right", "right": "left"}.get(f, f)
		cells[m] = [tool, s, mf, rot, ghost_brush]
		_rebuild_owner()


func _remove(p: Vector3i) -> void:
	if not _owner.has(p):
		return
	var a: Vector3i = _owner[p]
	var sz := DesignLib.footprint(cells[a][0], cells[a][3])
	cells.erase(a)
	_rebuild_owner()
	if mirror:
		var m := _mirror_of(a, sz)
		if cells.has(m):
			cells.erase(m)
			_rebuild_owner()


func _rebuild_owner() -> void:
	_owner.clear()
	for p in cells:
		for c in DesignLib.covered([cells[p][0], p.x, p.y, p.z, "", "", cells[p][3]]):
			_owner[c] = p


func _paint_at(p: Vector3i, add: bool) -> void:
	if p == _last_painted:
		return
	_last_painted = p
	if add:
		if cells.has(p) and cells[p][0] == tool and (cells[p][1] == (seat if tool in DesignLib.WEAPONS else "")) and cells[p][2] == (facing if tool == "shield" else "") and cells[p][3] == rot and cells[p][4] == ghost_brush:
			return
		_place(p)
	else:
		if not _owner.has(p):
			return
		_remove(p)
	_rebuild()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _right_down:
			_right_moved += event.relative.length()
			if _right_moved > 6.0:
				_cam_yaw -= event.relative.x * 0.008
				_cam_pitch += event.relative.y * 0.008
				_place_camera()
		_update_hover(event.position)
		if _left_down and _hover_ok:
			_paint_at(_hover, true)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_cam_dist *= 0.9
			_place_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_cam_dist *= 1.1
			_place_camera()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_left_down = event.pressed
			_last_painted = Vector3i(999, 999, 999)
			_update_hover(event.position)
			if event.pressed and _hover_ok:
				_snapshot()
				_paint_at(_hover, true)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_right_down = true
				_right_moved = 0.0
			else:
				_right_down = false
				_update_hover(event.position)
				if _right_moved <= 6.0 and _hover_ok and _owner.has(_hover):
					_snapshot()
					_last_painted = Vector3i(999, 999, 999)
					_paint_at(_hover, false)
		elif event.button_index == MOUSE_BUTTON_MIDDLE and event.pressed:
			_cam_target = Vector3.ZERO
			_place_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		_key(event)


func _key(event: InputEventKey) -> void:
	if _name_edit.has_focus():
		return
	var k := event.keycode
	if event.ctrl_pressed and k == KEY_Z:
		_do_undo()
	elif (k >= KEY_1 and k <= KEY_9) or k in [KEY_0, KEY_MINUS, KEY_EQUAL, KEY_BACKSPACE]:
		var keyed := PARTS.filter(func(p): return not p in ["bridge", "command"])
		var idx: int = {KEY_0: 9, KEY_MINUS: 10, KEY_EQUAL: 11, KEY_BACKSPACE: 12}.get(k, k - KEY_1)
		_set_tool(keyed[idx])
	elif k == KEY_Q or k == KEY_PAGEDOWN:
		_set_layer(layer - 1)
	elif k == KEY_E or k == KEY_PAGEUP:
		_set_layer(layer + 1)
	elif k == KEY_M:
		_mirror_box.button_pressed = not mirror
	elif k == KEY_R:
		rot = 1 - rot
		var sz := DesignLib.footprint(tool, rot)
		_say("Turned: %s is now %d wide, %d long." % [PART_NAMES[tool], sz.x, sz.z])
		_update_hover(get_viewport().get_mouse_position())
	elif k == KEY_G:
		_ghost_box.button_pressed = not ghost_brush
	elif k == KEY_TAB:
		var i := DesignLib.SEAT_ORDER.find(seat)
		_set_seat(DesignLib.SEAT_ORDER[(i + (-1 if event.shift_pressed else 1) + 5) % 5])
	elif k == KEY_F:
		var i := DesignLib.FACINGS.find(facing)
		_set_facing(DesignLib.FACINGS[(i + 1) % DesignLib.FACINGS.size()])
	elif k == KEY_T:
		_test()
	elif k == KEY_LEFT:
		_cam_yaw += 0.15
		_place_camera()
	elif k == KEY_RIGHT:
		_cam_yaw -= 0.15
		_place_camera()
	elif k == KEY_UP:
		_cam_pitch += 0.1
		_place_camera()
	elif k == KEY_DOWN:
		_cam_pitch -= 0.1
		_place_camera()
	elif k == KEY_ESCAPE:
		get_tree().change_scene_to_file(MENU)


func _do_undo() -> void:
	if _undo.is_empty():
		return
	cells = _undo.pop_back()
	_rebuild_owner()
	_rebuild()


func _update_hover(mouse: Vector2) -> void:
	var from := _camera.project_ray_origin(mouse)
	var dir := _camera.project_ray_normal(mouse)
	_hover_ok = false
	# Prefer the part under the cursor on this layer, then the layer plane.
	var plane := Plane(Vector3.UP, layer)
	var hit = plane.intersects_ray(from, dir)
	if hit != null:
		var p := Vector3i(roundi(hit.x), layer, roundi(hit.z))
		if _in_bounds(p):
			_hover = p
			_hover_ok = true
	_ghost.visible = _hover_ok
	if _hover_ok:
		var sz := DesignLib.footprint(tool, rot)
		_ghost.position = _center(_hover, sz)
		_ghost.scale = Vector3(sz)
		var col: Color = Defs.MODULES[tool].color
		var ok: bool = _fits(_hover, sz) or (_owner.get(_hover, Vector3i(999, 0, 0)) == _hover)
		_ghost_mat.albedo_color = Color(col, 0.45) if ok and not _owner.has(_hover) else Color(1, 1, 1, 0.25)


# --- UI ------------------------------------------------------------------------------

func _build_ui() -> void:
	var layer_ui := CanvasLayer.new()
	add_child(layer_ui)

	var left := _panel(layer_ui, Vector2(10, 10), Vector2(310, 0))
	var lbox := VBoxContainer.new()
	left.add_child(lbox)
	_title(lbox, "PARTS")
	var key_names := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=", "Bksp"]
	var keys := []
	var k_i := 0
	for p in PARTS:
		if p in ["bridge", "command"] or k_i >= key_names.size():
			keys.append("")
		else:
			keys.append(key_names[k_i])
			k_i += 1
	var grid := GridContainer.new()
	grid.columns = 2
	lbox.add_child(grid)
	for i in PARTS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(150, 0)
		b.add_theme_font_size_override("font_size", 14)
		b.text = ("%s  %s" % [keys[i], PART_NAMES[PARTS[i]]]) if keys[i] != "" else "     " + PART_NAMES[PARTS[i]]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.add_theme_color_override("font_color", Defs.MODULES[PARTS[i]].color.lightened(0.3))
		b.pressed.connect(_set_tool.bind(PARTS[i]))
		b.tooltip_text = PART_HELP[PARTS[i]]
		grid.add_child(b)
		_part_buttons[PARTS[i]] = b
	_title(lbox, "WEAPON SEAT  (Tab)")
	var srow := HBoxContainer.new()
	lbox.add_child(srow)
	for s in DesignLib.SEAT_ORDER:
		var b := Button.new()
		b.text = {"helm": "P", "gun1": "1", "gun2": "2", "gun3": "3", "gun4": "4"}[s]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(38, 0)
		b.add_theme_color_override("font_color", SEAT_COLORS[s])
		b.add_theme_color_override("font_pressed_color", SEAT_COLORS[s])
		b.tooltip_text = DesignLib.SEAT_NAMES[s] + (" (fires straight ahead)" if s == "helm" else " (aims freely)")
		b.pressed.connect(_set_seat.bind(s))
		srow.add_child(b)
		_seat_buttons[s] = b
	_title(lbox, "SHIELD FACING  (F)")
	var frow := HBoxContainer.new()
	lbox.add_child(frow)
	for f in DesignLib.FACINGS:
		var b := Button.new()
		b.text = {"": "Auto", "front": "^", "right": ">", "back": "v", "left": "<"}[f]
		b.toggle_mode = true
		b.tooltip_text = "Outward from the centre" if f == "" else "Faces " + f
		b.pressed.connect(_set_facing.bind(f))
		frow.add_child(b)
		_facing_buttons[f] = b
	_mirror_box = CheckBox.new()
	_mirror_box.text = "Mirror left/right  (M)"
	_mirror_box.button_pressed = mirror
	_mirror_box.toggled.connect(func(on): mirror = on)
	lbox.add_child(_mirror_box)
	_ghost_box = CheckBox.new()
	_ghost_box.text = "Plan as ghost parts  (G)"
	_ghost_box.tooltip_text = "Ghost parts are part of the blueprint but not built yet: the crew builds them in the field with R."
	_ghost_box.toggled.connect(func(on): ghost_brush = on)
	lbox.add_child(_ghost_box)
	var lrow := HBoxContainer.new()
	lbox.add_child(lrow)
	var down := Button.new()
	down.text = "Q  down"
	down.pressed.connect(func(): _set_layer(layer - 1))
	lrow.add_child(down)
	_layer_label = Label.new()
	_layer_label.custom_minimum_size = Vector2(70, 0)
	_layer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lrow.add_child(_layer_label)
	var up := Button.new()
	up.text = "E  up"
	up.pressed.connect(func(): _set_layer(layer + 1))
	lrow.add_child(up)

	var right := _panel(layer_ui, Vector2.ZERO, Vector2(360, 0))
	right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right.offset_left = -370
	right.offset_right = -10
	right.offset_top = 10
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var rbox := VBoxContainer.new()
	right.add_child(rbox)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Ship name"
	_name_edit.text_changed.connect(func(t): design_name = t; _refresh_info())
	rbox.add_child(_name_edit)
	_stats = RichTextLabel.new()
	_stats.fit_content = true
	_stats.bbcode_enabled = true
	_stats.custom_minimum_size = Vector2(340, 0)
	rbox.add_child(_stats)
	_cp_label = Label.new()
	rbox.add_child(_cp_label)
	_cp_bar = ProgressBar.new()
	_cp_bar.show_percentage = false
	_cp_bar.custom_minimum_size = Vector2(0, 14)
	rbox.add_child(_cp_bar)
	_checks = RichTextLabel.new()
	_checks.fit_content = true
	_checks.bbcode_enabled = true
	_checks.custom_minimum_size = Vector2(340, 0)
	rbox.add_child(_checks)

	var bottom := _panel(layer_ui, Vector2(0, 0), Vector2(0, 0))
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -96
	var bbox := VBoxContainer.new()
	bottom.add_child(bbox)
	var row := HBoxContainer.new()
	bbox.add_child(row)
	_button(row, "New", _new)
	_load_pick = OptionButton.new()
	_load_pick.custom_minimum_size = Vector2(150, 0)
	_load_pick.item_selected.connect(func(i): _load(_load_pick.get_item_text(i)))
	row.add_child(_load_pick)
	_button(row, "Save", _save)
	_button(row, "Copy code", _copy_code)
	_button(row, "Paste code", _paste_code)
	_button(row, "Delete saved", _delete)
	var sep := Label.new()
	sep.text = "   Test against:"
	row.add_child(sep)
	_enemy_pick = OptionButton.new()
	_enemy_pick.custom_minimum_size = Vector2(150, 0)
	row.add_child(_enemy_pick)
	_mode_pick = OptionButton.new()
	for m in ["enemy fights back", "enemy holds still", "enemy flies, never shoots"]:
		_mode_pick.add_item(m)
	row.add_child(_mode_pick)
	_button(row, "TEST  (T)", _test)
	_button(row, "Menu", func(): get_tree().change_scene_to_file(MENU))
	_status = Label.new()
	bbox.add_child(_status)
	_help = Label.new()
	_help.text = "Left click: place (drag)   Right click: remove   Right drag: view   Wheel: zoom   Q/E: deck   R: turn part   M: mirror   G: ghost   Ctrl+Z: undo   One cell = 3 m. Crew walk every non-armour cell; stacked cells get ladders."
	_help.modulate = Color(1, 1, 1, 0.6)
	bbox.add_child(_help)
	_refresh_lists()
	_set_tool(tool)
	_set_seat(seat)
	_set_facing(facing)
	_set_layer(0)


func _panel(parent: Node, pos: Vector2, min_size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	p.custom_minimum_size = min_size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.12, 0.88)
	sb.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


func _title(box: Node, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.modulate = Color(1, 1, 1, 0.6)
	box.add_child(l)


func _button(row: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	row.add_child(b)


func _refresh_lists() -> void:
	var names := DesignLib.names()
	_load_pick.clear()
	for n in names:
		_load_pick.add_item(n)
	var cur_enemy := _enemy_pick.get_item_text(_enemy_pick.selected) if _enemy_pick.item_count > 0 else str(Net.settings.get("enemy_ship", "Ranger"))
	_enemy_pick.clear()
	for n in names:
		_enemy_pick.add_item(n)
	_enemy_pick.selected = maxi(0, names.find(cur_enemy))


func _set_tool(t: String) -> void:
	tool = t
	for k in _part_buttons:
		_part_buttons[k].button_pressed = k == t
	_say(PART_NAMES[t] + ": " + PART_HELP[t])


func _set_seat(s: String) -> void:
	seat = s
	for k in _seat_buttons:
		_seat_buttons[k].button_pressed = k == s
	if not tool in DesignLib.WEAPONS:
		_set_tool("laser")
	_say("New weapons go to: " + DesignLib.SEAT_NAMES[s])


func _set_facing(f: String) -> void:
	facing = f
	for k in _facing_buttons:
		_facing_buttons[k].button_pressed = k == f


func _set_layer(l: int) -> void:
	layer = clampi(l, -BOUNDS.y, BOUNDS.y)
	_layer_label.text = "Deck %d%s" % [layer, " (main)" if layer == 0 else ""]
	_place_camera()
	if not cells.is_empty() or _ship_root.get_child_count() > 0:
		_rebuild()
	else:
		_draw_grid()


func _say(t: String) -> void:
	if _status:
		_status.text = t


func _design() -> Dictionary:
	var list := []
	var keys := cells.keys()
	keys.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and (a.z < b.z or (a.z == b.z and a.x < b.x))))
	for p in keys:
		var e: Array = cells[p]
		list.append([e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]])
	return DesignLib.normalize({"name": design_name.strip_edges(), "note": note, "cells": list})


func _refresh_info() -> void:
	var d := _design()
	var st := DesignLib.stats(d)
	var ck := DesignLib.check(d)
	var guns := []
	for s in DesignLib.SEAT_ORDER:
		if st.guns.has(s):
			guns.append("[color=#%s]%s[/color]: %s" % [SEAT_COLORS[s].to_html(false), DesignLib.SEAT_NAMES[s], ", ".join(st.guns[s])])
	_stats.text = "[b]%s[/b]  %s, %d crew seats\n[color=#9aa6b8]%s[/color]\n%.0f m long, %.0f m wide, %d cells   value %d%s\nTop speed %.0f m/s   turn %.0f deg/s\nShields %d arcs (%d HP)   hull %d HP\n%s" % [
		d.name, st["class"], st.seats.size(),
		"class score %d = power %d/min x %s + Command Points %d%s" % [st.class_score, st.power_used, str(DesignLib.CLASS_POWER_WEIGHT), st.cp_used, ("   " + st.class_hint) if st.class_hint != "" else ""],
		st.length_m, st.width_m, st.tiles, st.value,
		("   %d ghost parts" % st.ghosts) if st.ghosts > 0 else "", st.top_speed, st.turn_deg,
		st.count.get("shield", 0), st.shield, st.hp, "\n".join(guns) if guns else "No weapons"]
	_cp_label.text = "Command Points: needs %d CP, full crew gives %d" % [st.cp_cost, st.cp_supply]
	_cp_bar.max_value = maxf(st.cp_supply, st.cp_cost)
	_cp_bar.value = st.cp_cost
	_cp_bar.modulate = Color("f0e442") if st.cp_cost <= st.cp_supply else Color("d55e00")
	var lines := []
	for e in ck.errors:
		lines.append("[color=#ff9a6a]X  %s[/color]" % e)
	for w in ck.warnings:
		if not w.begins_with("Command Points"):
			lines.append("[color=#f0e442]!  %s[/color]" % w)
	if lines.is_empty():
		lines.append("[color=#8ccbff]Ready to fly.[/color]")
	_checks.text = "\n".join(lines)


# --- Files, codes, testing ---------------------------------------------------------------

func _load(n: String) -> void:
	var d := DesignLib.get_design(n)
	cells.clear()
	for c in d.cells:
		cells[Vector3i(c[1], c[2], c[3])] = [c[0], c[4], c[5], c[6], c[7]]
	_rebuild_owner()
	design_name = d.name
	note = d.get("note", "")
	_name_edit.text = design_name
	_undo.clear()
	var r := 3.0
	for p in _owner:
		r = maxf(r, Vector3(p).length())
	_cam_dist = maxf(14.0, r * 2.8)
	_place_camera()
	var names := DesignLib.names()
	_load_pick.selected = names.find(n)
	_rebuild()
	_say("Loaded %s. %s" % [n, note])


func _new() -> void:
	_snapshot()
	cells.clear()
	cells[Vector3i(0, 0, -1)] = ["helm", "", "", 0, false]
	cells[Vector3i(0, 0, 0)] = ["reactor", "", "", 0, false]
	cells[Vector3i(0, 0, 1)] = ["thruster", "", "", 0, false]
	_rebuild_owner()
	design_name = "My ship"
	note = ""
	_name_edit.text = design_name
	_set_layer(0)
	_say("New ship: a helm, a reactor and a thruster. Build around them.")


func _save() -> bool:
	var d := _design()
	if d.name == "" or d.name == "Unnamed":
		_say("Give the ship a name first.")
		return false
	if DesignLib.is_preset(d.name):
		d.name = d.name + " mk2"
		design_name = d.name
		_name_edit.text = d.name
	var err := DesignLib.save(d)
	if err != "":
		_say(err)
		return false
	_refresh_lists()
	_load_pick.selected = DesignLib.names().find(d.name)
	_say("Saved %s (presets are never overwritten; a copy gets \"mk2\")." % d.name)
	return true


func _delete() -> void:
	if DesignLib.is_preset(design_name):
		_say("Presets can't be deleted.")
		return
	DesignLib.delete(design_name)
	_refresh_lists()
	_say("Deleted %s from your saved designs (still open here)." % design_name)


func _copy_code() -> void:
	var code := DesignLib.to_code(_design())
	DisplayServer.clipboard_set(code)
	_say("Code copied (%d characters). Paste it in Discord; others use Paste code." % code.length())


func _paste_code() -> void:
	var d := DesignLib.from_code(DisplayServer.clipboard_get())
	if d.is_empty():
		_say("The clipboard has no ship code (they start with LC1:).")
		return
	_snapshot()
	cells.clear()
	for c in d.cells:
		cells[Vector3i(c[1], c[2], c[3])] = [c[0], c[4], c[5], c[6], c[7]]
	_rebuild_owner()
	design_name = d.name
	_name_edit.text = design_name
	_rebuild()
	_say("Pasted %s. Save it to keep it." % d.name)


func _test() -> void:
	var ck := DesignLib.check(_design())
	if not ck.errors.is_empty():
		_say("Fix first: " + ck.errors[0])
		return
	if not _save():
		return
	Net.settings.scenario = Scenarios.DUEL
	Net.settings.my_ship = design_name
	Net.settings.enemy_ship = _enemy_pick.get_item_text(_enemy_pick.selected)
	Net.settings.swap = false
	Net.settings.bots = [1, Net.BOTS_DUMMIES, Net.BOTS_MOVING_DUMMIES][_mode_pick.selected]
	Net.settings.builder_design = design_name
	Net.session_started.connect(func(): get_tree().change_scene_to_file.call_deferred(ARENA), CONNECT_ONE_SHOT)
	Net.start_offline()


func _screenshot(path: String) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--layer="):
			_set_layer(int(a.trim_prefix("--layer=")))
		elif a.begins_with("--tool="):
			_set_tool(a.trim_prefix("--tool="))
	_update_hover(Vector2(800, 430))
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit(0)


## --builder-selftest: drives the editor with real mouse events, then
## saves, reloads and checks the result. Prints BUILDER TEST PASS/FAIL.
func _selftest() -> void:
	await get_tree().process_frame
	var fails := []
	_new()
	_set_tool("armor")
	var target := Vector3i(3, 0, -1)
	var screen := _camera.unproject_position(Vector3(target))
	_click(screen, MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(target) or cells[target][0] != "armor":
		fails.append("left click did not place armour at %s (hover %s)" % [target, _hover])
	if not cells.has(Vector3i(-3, 0, -1)):
		fails.append("mirror did not place the left copy")
	_click(screen, MOUSE_BUTTON_RIGHT)
	await get_tree().process_frame
	if cells.has(target) or cells.has(Vector3i(-3, 0, -1)):
		fails.append("right click did not remove both copies")
	_set_tool("laser")
	_set_seat("gun3")
	_set_layer(1)
	var t2 := Vector3i(0, 1, 0)
	_click(_camera.unproject_position(Vector3(t2)), MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(t2) or cells[t2][1] != "gun3":
		fails.append("laser for gunner 3 not placed on layer 1")
	_set_layer(0)
	_set_tool("shield")
	_set_facing("left")
	_snapshot()
	cells[Vector3i(1, 0, 0)] = ["shield", "", "left", 0, false]
	_do_undo()
	if cells.has(Vector3i(1, 0, 0)):
		fails.append("undo did not remove the last change")
	design_name = "Selftest Probe"
	if not _save():
		fails.append("save failed")
	DesignLib._loaded = false
	var back := DesignLib.get_design("Selftest Probe")
	if back.cells.size() != cells.size():
		fails.append("reload has %d parts, editor %d" % [back.cells.size(), cells.size()])
	if not "gun3" in back.seats:
		fails.append("seats after reload: %s" % str(back.seats))
	var code := DesignLib.from_code(DesignLib.to_code(back))
	if code.cells.size() != back.cells.size():
		fails.append("text code round trip lost parts")
	DesignLib.delete("Selftest Probe")
	# Multi-cell parts: a bridge covers 2 x 2 cells, right click on any of
	# them removes it, R turns a mining laser.
	_new()
	mirror = false
	_set_tool("bridge")
	var bp := Vector3i(2, 0, -4)
	_click(_camera.unproject_position(Vector3(bp)), MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(bp) or _owner.get(bp + Vector3i(1, 0, 1), Vector3i.ZERO) != bp:
		fails.append("bridge did not cover 2x2 cells from %s" % bp)
	_click(_camera.unproject_position(Vector3(bp + Vector3i(1, 0, 1))), MOUSE_BUTTON_RIGHT)
	await get_tree().process_frame
	if cells.has(bp):
		fails.append("right click on a covered cell did not remove the bridge")
	_set_tool("mining")
	rot = 1
	_place(Vector3i(-4, 0, 3))
	if _owner.get(Vector3i(-3, 0, 3), Vector3i.ZERO) != Vector3i(-4, 0, 3):
		fails.append("turned mining laser does not run along x")
	rot = 0
	# Runtime: a ghost part spawns unbuilt and does not count toward health.
	var ship = load("res://scripts/combat/combat_ship.gd").new()
	var dd := DesignLib.get_design("Frame M")
	dd.cells[0][7] = true
	ship.setup({"id": 99, "team": 0, "design": "Frame M", "design_data": dd, "pos": Vector3.ZERO})
	if ship.ghost[0] != 1 or ship.hp[0] != 0.0 or absf(ship.health_fraction() - 1.0) > 0.001:
		fails.append("ghost part spawned wrong (hp %s, health %s)" % [ship.hp[0], ship.health_fraction()])
	var bd := DesignLib.get_design("Frame L")
	var ship2 = load("res://scripts/combat/combat_ship.gd").new()
	ship2.setup({"id": 98, "team": 0, "design": "Frame L", "design_data": bd, "pos": Vector3.ZERO})
	var bi: int = ship2.types.find("bridge")
	if bi < 0 or ship2.cells_of(bi).size() != 4 or ship2.cell_owner.get(ship2.cells[bi] + Vector3i(1, 0, 1), -1) != bi:
		fails.append("bridge in a live ship does not cover 4 cells")
	ship.free()
	ship2.free()
	print("BUILDER TEST %s %s" % ["PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])
	get_tree().quit(0 if fails.is_empty() else 1)


func _click(pos: Vector2, button: MouseButton) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	get_viewport().push_input(m)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = pos
		e.global_position = pos
		get_viewport().push_input(e)

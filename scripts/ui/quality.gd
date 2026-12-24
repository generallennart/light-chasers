class_name Quality
## Graphics quality (menu: GRAPHICS). Saved to user://graphics.cfg.
## HIGH is the game's intended look and the default. MEDIUM and LOW are for
## laptops that run LoL on low: they trade edge smoothing, resolution and the
## most expensive effects for frame rate, never what you need to read the
## fight. Code asks Quality.level (0 low, 1 medium, 2 high) or the helpers.

enum { LOW, MEDIUM, HIGH }
const NAMES := ["Low (laptops)", "Medium", "High"]
const PATH := "user://graphics.cfg"

static var level := HIGH
static var show_fps := false
## Own switch, off until a real graphics card has shown what it costs (vision 24 Dec).
static var sharp_space := false
static var _loaded := false
static var _viewports: Array = []   # weak refs of 3D sub-viewports to update


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		level = clampi(int(cf.get_value("graphics", "level", HIGH)), LOW, HIGH)
		show_fps = bool(cf.get_value("graphics", "show_fps", false))
		sharp_space = bool(cf.get_value("graphics", "sharp_space", false))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--quality="):
			level = clampi(int(a.trim_prefix("--quality=")), LOW, HIGH)
		if a == "--sharp-space":
			sharp_space = true
		if a == "--show-fps":
			show_fps = true
	apply_globals()


static func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("graphics", "level", level)
	cf.set_value("graphics", "show_fps", show_fps)
	cf.set_value("graphics", "sharp_space", sharp_space)
	cf.save(PATH)


static func set_level(l: int) -> void:
	level = clampi(l, LOW, HIGH)
	save_settings()
	apply_globals()
	for w in _viewports.duplicate():
		var vp = w.get_ref()
		if vp == null:
			_viewports.erase(w)
		else:
			_apply(vp)
	# Cloud volumes take their march steps from the level (they were fixed at
	# build time, so a change in the menu did nothing to them).
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		for c in tree.get_nodes_in_group("cloud_volumes"):
			var mi := c as MeshInstance3D
			if mi and mi.has_meta("grade"):   # what this piece alone does at each level
				(mi.get_meta("grade") as Callable).call()
			if mi and mi.material_override is ShaderMaterial and not mi.has_meta("own_steps"):
				(mi.material_override as ShaderMaterial).set_shader_parameter("steps", cloud_steps())
				(mi.material_override as ShaderMaterial).set_shader_parameter("max_steps", cloud_max_steps())


## Ray-march steps of a cloud volume, and the most a far cloud may take.
static func cloud_steps() -> int:
	return [4, 6, 7][clampi(level, 0, 2)]


static func cloud_max_steps() -> int:
	return [4, 10, 10][clampi(level, 0, 2)]


static func get_level() -> int:
	load_settings()
	return level


## Edge smoothing on 3D views: 2x on HIGH, none below.
static func msaa() -> Viewport.MSAA:
	return Viewport.MSAA_2X if get_level() >= HIGH else Viewport.MSAA_DISABLED


## 3D resolution scale: LOW draws the world at 75 % and scales it up.
static func scale_3d() -> float:
	return 0.75 if get_level() <= LOW else 1.0


## Space views at the window's real size stop at this many lines: on a 4K
## screen the step from 1440 to 2160 costs more than twice as much again.
const MOST_LINES := 1440.0


## Pixels a space view draws for one pixel of the layout. The interface is laid
## out for 900 lines and scaled up to the window; a view that is only scaled up
## with it looks soft. With the switch on it has the window's own size.
static func view_px(vp: Viewport) -> float:
	load_settings()
	if not sharp_space:
		return 1.0
	var lines := vp.get_visible_rect().size.y
	return clampf(minf(float(vp.get_window().size.y), MOST_LINES) / maxf(lines, 1.0), 1.0, 4.0)


## Tells the shaders, so that hairlines and smallest dots keep their width on
## the screen.
static func use_view_px(k: float) -> void:
	if not is_equal_approx(k, _view_px):
		_view_px = k
		RenderingServer.global_shader_parameter_set("lc_px", k)


static var _view_px := 1.0


## Big screen-space effects (lensing, heavy volumetrics) may simplify below HIGH.
## Ship part details (trim, skirts, small lights) draw up to this far; 0 = always.
static func detail_range() -> float:
	return [140.0, 240.0, 0.0][get_level()]


static func fancy() -> bool:
	return get_level() >= HIGH


static func low() -> bool:
	return get_level() <= LOW


## A 3D view (main window or sub-viewport) follows the setting, now and when
## it changes.
static func apply_viewport(vp: Viewport) -> void:
	load_settings()
	_viewports.append(weakref(vp))
	_apply(vp)


## Shared shader knobs (project.godot [shader_globals]).
static func apply_globals() -> void:
	load_settings()
	# Black hole ray march: High traces every step; Medium/Low take longer
	# strides (same bending law, coarser), a third / half of the work.
	RenderingServer.global_shader_parameter_set("lc_step_scale", [2.0, 1.5, 1.0][level])
	# Fine shader detail (star granulation's second cell layer): High only.
	RenderingServer.global_shader_parameter_set("lc_detail", 1.0 if level >= HIGH else 0.0)


static func _apply(vp: Viewport) -> void:
	vp.msaa_3d = msaa()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale_3d()

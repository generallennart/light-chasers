class_name LoadingScreen
extends CanvasLayer
## One loading screen (G 2026-12-16: "we definitely need a loading screen").
## LoadingScreen.go(tree, scene) puts it up, lets it draw, then changes scene.
## It lives on the tree root, so it stays over the new scene while that scene
## builds its world and ships. Then it WARMS: GL Compatibility has no shader
## cache, so each material compiles the first time it is drawn. The cover
## stays up while the first frames draw the real world behind it, and while
## ArtFx.warm(scene) (art) draws every runtime effect once, hidden, and
## Sfx.preload_combat() (sound) loads the fight sounds. Then it fades out.
## Input passes through, so scripted players are never blocked.

const MIN_SECS := 1.0       # after the world is up: let the first frames compile
const MIN_FRAMES := 20
var max_secs := 60.0      # never trap the player behind the cover (first warm on a slow GPU can take a while)

static var active: LoadingScreen = null

var _bar: ProgressBar
var _label: Label
var _root: Control
var _t := 0.0
var _world_t := -1.0
var _frames := 0
var _warmed := false
var _warm_done := false
var _fading := false
var _shot_done := false   # dev: --loading-shot=PNG


## Show the cover, give it two frames to draw, then change to `scene`.
static func go(tree: SceneTree, scene: String) -> void:
	if DisplayServer.get_name() == "headless" or "--no-loading" in OS.get_cmdline_user_args():
		tree.change_scene_to_file.call_deferred(scene)
		return
	if active == null or not is_instance_valid(active):
		active = LoadingScreen.new()
		tree.root.add_child.call_deferred(active)
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	tree.change_scene_to_file(scene)


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.025, 0.04, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = Vector2(520, 0)
	box.position = Vector2(-260, -60)
	box.add_theme_constant_override("separation", 14)
	_root.add_child(box)
	var title := Label.new()
	title.text = "LIGHT CHASERS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color("8ccbff"))
	box.add_child(title)
	_label = Label.new()
	_label.text = "Loading the match..."
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_label)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(520, 10)
	_bar.max_value = 1.0
	box.add_child(_bar)


func _scene_ready() -> bool:
	var sc := get_tree().current_scene
	if sc == null or sc.get("ships") == null:
		return false
	var ships = sc.get("ships")
	return ships is Dictionary and not (ships as Dictionary).is_empty()


func _process(delta: float) -> void:
	_t += delta
	if not _shot_done and _t > 0.6:
		_shot_done = true
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--loading-shot="):
				get_viewport().get_texture().get_image().save_png(a.trim_prefix("--loading-shot="))
	if _fading:
		return
	if _world_t < 0.0:
		_bar.value = minf(0.5, _t / 8.0)
		if _scene_ready():
			_world_t = _t
			_label.text = "Preparing effects..."
		elif _t > max_secs:
			_finish()
		return
	_frames += 1
	if not _warmed and _frames >= 2:
		_warmed = true
		_warm(get_tree().current_scene)
	var since := _t - _world_t
	_bar.value = 0.5 + 0.5 * clampf(minf(since / MIN_SECS, float(_frames) / MIN_FRAMES), 0.0, 1.0) * (1.0 if _warm_done else 0.6)
	if (_warm_done and since >= MIN_SECS and _frames >= MIN_FRAMES) or _t > max_secs:
		_finish()


## Art draws every runtime effect once in front of the match camera
## (ArtFx.warm / FxWarm); sound loads the fight sounds (Sfx.preload_combat).
func _warm(scene: Node) -> void:
	_label.text = "Preparing effects (the first match takes longest)..."
	Sfx.preload_combat()
	var w := ArtFx.warm(scene)
	if w == null or not is_instance_valid(w):
		_warm_done = true
		return
	await w.done
	_warm_done = true


func _finish() -> void:
	_fading = true
	print("[loading] cover off after %.1f s (world %s, warm %s)" % [_t, _world_t >= 0.0, _warm_done])
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func():
		if active == self:
			active = null
		queue_free())

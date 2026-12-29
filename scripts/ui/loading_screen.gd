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

## Plain-words tips, one at a time under the bar (vision: what confused G most).
const TIPS := [
	"Hold {cruise} to cruise: fast travel inside a system.",
	"{jump} jumps through a gate to another system.",
	"Cruise does not protect you: suns and their flares kill.",
	"Esc opens the menu: settings, sound and keys are there.",
	"{man} sits you down at a station or gets you up again.",
	"On a spacewalk, hold {fix} at your hull: plates mend three times as fast from outside.",
	"Lost parts can be rebuilt once the fight has been calm for a while.",
	"Every ship you lose costs its build price, never your progress.",
]
const TIP_SECS := 4.0
const MIN_SECS := 1.0       # after the world is up: let the first frames compile
const MIN_FRAMES := 20
var max_secs := 60.0      # never trap the player behind the cover (first warm on a slow GPU can take a while)

static var active: LoadingScreen = null

var _bar: ProgressBar
var _label: Label
var _tip: Label
var _tip_i := 0
var _stars: Control
var _star_pts: Array = []   # [pos, speed, size, brightness]
var _root: Control
var _t := 0.0
var _world_t := -1.0
var _frames := 0
var _warmed := false
var _warm_done := false
var _fading := false
var _shot_done := false   # dev: --loading-shot=PNG


## Show the cover and change to `scene` in the same frame. The scene must
## change at once: on a LAN client the host's spawn messages arrive right
## away and need the new scene's spawner (waiting frames lost every ship).
## The cover lives on the root, so it sits over the new scene as it builds.
static func go(tree: SceneTree, scene: String) -> void:
	if not (DisplayServer.get_name() == "headless" or "--no-loading" in OS.get_cmdline_user_args()):
		show_on(tree)
	tree.change_scene_to_file.call_deferred(scene)


static func show_on(tree: SceneTree) -> void:
	if active == null or not is_instance_valid(active):
		active = LoadingScreen.new()
		tree.root.add_child.call_deferred(active)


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
	# A slow starfield drifting past (2D, cheap: nothing to compile).
	_stars = Control.new()
	_stars.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stars.draw.connect(_draw_stars)
	_root.add_child(_stars)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 260:
		var depth := rng.randf()
		_star_pts.append([Vector2(rng.randf(), rng.randf()), lerpf(0.004, 0.03, depth * depth), lerpf(0.8, 2.4, depth), lerpf(0.25, 1.0, depth)])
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
	_label.text = FirstStart.line() if FirstStart.running else "Loading the match..."
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_label)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(520, 10)
	_bar.max_value = 1.0
	_bar.step = 0.0   # every small step shows: a bar that stands still reads as a hang
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.16, 0.19, 0.25)
	bar_bg.set_corner_radius_all(5)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color("bfe6ff")   # bright on dark: reads by brightness alone
	bar_fill.set_corner_radius_all(5)
	_bar.add_theme_stylebox_override("background", bar_bg)
	_bar.add_theme_stylebox_override("fill", bar_fill)
	box.add_child(_bar)
	_tip = Label.new()
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.custom_minimum_size = Vector2(520, 0)
	_tip.add_theme_font_size_override("font_size", 18)
	_tip.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	box.add_child(_tip)
	if FirstStart.running:
		max_secs = FirstStart.SECS
		_slow = Label.new()
		_slow.text = FirstStart.SLOW_LINE
		_slow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_slow.modulate.a = 0.0   # its place is kept, nothing hops
		box.add_child(_slow)
		var skip := Label.new()
		skip.text = FirstStart.SKIP_LINE
		skip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		skip.custom_minimum_size = Vector2(520, 0)
		skip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		skip.add_theme_font_size_override("font_size", 16)
		skip.modulate = Color(1, 1, 1, 0.75)
		box.add_child(skip)
	_tip_i = randi() % TIPS.size()
	_tip.text = Keybinds.fmt(TIPS[_tip_i])


func _draw_stars() -> void:
	var sz := _stars.size
	for p in _star_pts:
		var x: float = fposmod((p[0] as Vector2).x - _t * float(p[1]), 1.0)
		_stars.draw_circle(Vector2(x * sz.x, (p[0] as Vector2).y * sz.y), float(p[2]), Color(0.8, 0.88, 1.0, float(p[3])))


func _scene_ready() -> bool:
	var sc := get_tree().current_scene
	if sc == null or sc.get("ships") == null:
		return false
	var ships = sc.get("ships")
	return ships is Dictionary and not (ships as Dictionary).is_empty()


## How much of the bar the world's building takes: at the first start next to nothing.
func _world_share() -> float:
	return 0.28 if FirstStart.running else 0.5


func _process(delta: float) -> void:
	_t += delta
	_stars.queue_redraw()
	if fmod(_t, TIP_SECS) < delta:
		_tip_i = (_tip_i + 1) % TIPS.size()
		_tip.text = Keybinds.fmt(TIPS[_tip_i])
	if not _shot_done and _t > 1.2:
		_shot_done = true
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--loading-shot="):
				get_viewport().get_texture().get_image().save_png(a.trim_prefix("--loading-shot="))
	if _fading:
		return
	if _slow:
		_slow.modulate.a = 1.0 if (_warmer.slow_step() if is_instance_valid(_warmer) else FirstStart.slow and not _warm_done) else 0.0
	if FirstStart.running and _skip:
		_end_first_start()
		return
	if get_index() != get_parent().get_child_count() - 1:
		get_parent().move_child(self, -1)   # the new scene came after it: first to hear a key again
	if _world_t < 0.0:
		_bar.value = FirstStart.share if FirstStart.running else minf(0.5, _t / 8.0)
		if _scene_ready():
			_world_t = _t
			if not FirstStart.running:
				_label.text = "Preparing effects..."
			_hold_match(true)
		elif _t > max_secs:
			_finish()
		return
	if FirstStart.running and not _warmed and not FirstStart.reveal():
		_bar.value = FirstStart.share
		return
	_frames += 1
	if "--loading-guard" in OS.get_cmdline_user_args() and _frames < 15:
		_guard_keys()
	if not _warmed and _frames >= (4 if FirstStart.running else 2):   # its line is read first
		_warmed = true
		_warm(get_tree().current_scene)
	var since := _t - _world_t
	var done := clampf(minf(since / MIN_SECS, float(_frames) / MIN_FRAMES), 0.0, 1.0)
	if not _warm_done:
		done = _warmer.progress() * 0.95 if is_instance_valid(_warmer) else 0.0
	_bar.value = maxf(_bar.value, lerpf(_world_share(), 1.0, done))
	if FirstStart.running:   # no match to wait for: back to the menu
		if _warm_done or _t > max_secs:
			_end_first_start()
		return
	if (_warm_done and since >= MIN_SECS and _frames >= MIN_FRAMES) or _t > max_secs:
		# LAN: the host's cover stays until every player's cover is off (the
		# match is held for all), never past max_secs.
		var sc := get_tree().current_scene
		if _t <= max_secs and multiplayer.has_multiplayer_peer() and multiplayer.is_server() \
				and sc != null and sc.has_method("peers_ready") and not sc.peers_ready():
			var who: String = sc.covered_names() if sc.has_method("covered_names") else ""
			_label.text = "Waiting for %s..." % (who if who != "" else "the other players")
			return
		_finish()


## Art draws every runtime effect once in front of the match camera
## (ArtFx.warm / FxWarm); sound loads the fight sounds (Sfx.preload_combat).
func _warm(scene: Node) -> void:
	var first := not FirstStart.done()
	if not FirstStart.running:
		_label.text = "Preparing effects..." if not first else FirstStart.line()
	Sfx.preload_combat()
	var w := ArtFx.warm(scene)
	if w != null and is_instance_valid(w):
		_warmer = w
		w.process_mode = Node.PROCESS_MODE_ALWAYS   # the match is held (paused) under the cover
	if w == null or not is_instance_valid(w):
		_warm_done = true
		return
	await w.done
	_warm_done = true
	if first and scene.get("galaxy") != null:   # a skirmish draws less than a galaxy match
		FirstStart.mark()


var _warmer: Node = null
var _skip := false
var _slow: Label
var _born := Time.get_ticks_msec()   # _t runs slower than the clock while a picture takes long


## The first start's match is thrown away and the menu comes, under the same cover.
func _end_first_start() -> void:
	_fading = true
	print("[loading] first start %s after %.1f s" % ["prepared" if _warm_done else "skipped", (Time.get_ticks_msec() - _born) / 1000.0])
	await FirstStart.end(get_tree())
	_fade()


## Nothing in the match advances under the cover (QA r10/r11: a duel laser
## was destroyed before the cover lifted). The host (or an offline game)
## pauses its tree from the moment the world exists until its cover lifts,
## and on LAN until every player's cover is off (arena.peers_ready). A
## client never pauses its own tree: the host's hold stops the match.
func _hold_match(on: bool) -> void:
	var sc := get_tree().current_scene
	if on:
		var net := get_tree().root.get_node_or_null("Net")
		if net:
			net.process_mode = Node.PROCESS_MODE_ALWAYS
		if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
			get_tree().paused = true
			if sc:
				sc.set_meta("held_at", sc.get("_time"))
		return
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		if sc and sc.has_method("_peer_cover_off"):
			sc._peer_cover_off.rpc_id(1)
	else:
		if sc and sc.get("_time") != null:   # a match scene (the settings test has none)
			var moved := float(sc.get("_time")) - float(sc.get_meta("held_at", 0.0))
			print("[loading] match held: time %.2f -> %.2f under the cover" % [float(sc.get_meta("held_at", 0.0)), float(sc.get("_time"))])
			if "--loading-guard" in OS.get_cmdline_user_args():
				# Guard test (xvfb): the match clock must not move under the cover.
				var heard := _ear.heard if _ear else -1
				var ok := moved < 0.02 and heard == 0
				print("LOADING GUARD %s (match moved %.3f s under the cover, heard %d keys)" % ["PASS" if ok else "FAIL", moved, heard])
				get_tree().quit(0 if ok else 1)
		get_tree().paused = false


## A key or a click means nothing before the match can be seen: Y opened the
## shipyard under the cover (QA, 24 Dec). Last child of the root = first to hear.
func _input(event: InputEvent) -> void:
	if FirstStart.running and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_skip = true
	if not _fading and event.is_pressed() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		get_viewport().set_input_as_handled()


## Guard: a node of the match that would hear a key pressed under the cover.
class KeyEar extends Node:
	var heard := 0
	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed:
			heard += 1

var _ear: KeyEar

func _guard_keys() -> void:
	if _ear == null:
		_ear = KeyEar.new()
		_ear.process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().current_scene.add_child(_ear)
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = KEY_Y
		k.physical_keycode = KEY_Y
		k.pressed = down
		Input.parse_input_event(k)


func _finish() -> void:
	_fading = true
	_hold_match(false)
	print("[loading] cover off after %.1f s (world %s, warm %s)" % [_t, _world_t >= 0.0, _warm_done])
	_fade()


func _fade() -> void:
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func():
		if active == self:
			active = null
		queue_free())

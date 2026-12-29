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

## Plain-words tips, one at a time. The first ones are what a new player needs first,
## and the first start shows them in this order.
const TIPS := [
	"Hold {fix} at a fire, a hole or a broken part: it mends all three.",
	"{use} opens doors, picks things up and puts them back.",
	"{man} sits you down at a station or gets you up again.",
	"Hold {cruise} to cruise: fast travel inside a system.",
	"Near a gate, tap {jump} to jump to the next system.",
	"Esc opens the menu: settings, sound and keys are there.",
	"Cruise does not protect you: suns and their flares kill.",
	"A lost part: hold {fix} there once the fight is over. It costs materials.",
	"A lost ship is a setback, not the end: your team prints another at its Outpost.",
	"F1 shows the keys for where you are right now.",
	"Docked at your Outpost, Y opens the yard.",
]
const TIP_SECS := 9.0       # time to read one twice
## Our own views of the game behind the words: plain pictures, there from the first frame.
const VIEWS := 7
const VIEW_PATH := "res://assets/textures/loading/view%d.jpg"
const TIPS_A_VIEW := 3      # the first start takes minutes: then the view changes too
const MIN_SECS := 1.0       # after the world is up: let the first frames compile
const MIN_FRAMES := 20
var max_secs := 60.0      # never trap the player behind the cover (first warm on a slow GPU can take a while)

static var active: LoadingScreen = null

var _bar: ProgressBar
var _label: Label
var _tip: Label
var _tip_i := 0
var _view: TextureRect
var _view_i := 1
var _name: Label      # what is being loaded
var _goal: Label      # and what it is about
var _pick: TeamPick   # which team you wake in: chosen here or not at all
var _shown := 0       # tips so far
static var _seen := -1      # the view of the loading before: not twice in a row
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
	bg.color = MenuLook.GROUND
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	_view = TextureRect.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_root.add_child(_view)
	_view_i = 1 if FirstStart.running else randi_range(1, VIEWS)
	if _view_i == _seen:
		_view_i = _view_i % VIEWS + 1
	_show_view()
	_shade(Vector2(0, 1), Vector2(0, 0.35))   # dark ground for the words, from below
	_shade(Vector2(0, 0), Vector2(0, 0.25))
	var logo := TextureRect.new()
	logo.texture = load("res://assets/textures/brand/title.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.position = Vector2(56, 32)
	logo.size = Vector2(320, 65)
	_root.add_child(logo)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	box.offset_left = 64
	box.offset_right = -64
	box.offset_bottom = -44
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 8)
	_root.add_child(box)
	_pick = TeamPick.new()
	box.add_child(_pick)
	_name = MenuLook.title("", 34, MenuLook.WORD, 2)
	box.add_child(_name)
	_goal = MenuLook.text("", 18, MenuLook.WORD, 0)
	box.add_child(_goal)
	_tip = MenuLook.text("", 24, MenuLook.LIT, 0)
	_tip.custom_minimum_size.y = 68   # two lines are kept: nothing hops when a tip is longer
	_tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(_tip)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 8)
	_bar.max_value = 1.0
	_bar.step = 0.0   # every small step shows: a bar that stands still reads as a hang
	_bar.add_theme_stylebox_override("background", MenuLook.box(Color(0.24, 0.28, 0.36, 0.9), Color.TRANSPARENT, 0, Vector2.ZERO, 4))
	_bar.add_theme_stylebox_override("fill", MenuLook.box(MenuLook.LIT, Color.TRANSPARENT, 0, Vector2.ZERO, 4))   # bright on dark: reads by brightness alone
	box.add_child(_bar)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 24)
	box.add_child(row)
	_label = MenuLook.text(FirstStart.line() if FirstStart.running else "Loading...", 16, MenuLook.WORD, 0)
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(_label)
	if FirstStart.running:
		max_secs = FirstStart.SECS
		_slow = MenuLook.text(FirstStart.SLOW_LINE, 16, MenuLook.LIT, 0)
		_slow.autowrap_mode = TextServer.AUTOWRAP_OFF
		_slow.modulate.a = 0.0   # its place is kept, nothing hops
		row.add_child(_slow)
		box.add_child(MenuLook.text(FirstStart.SKIP_LINE, 16, MenuLook.SOFT, 0))
	_say_what()
	_tip_i = 0 if FirstStart.running else randi() % TIPS.size()
	_tip.text = Keybinds.fmt(TIPS[_tip_i])


func _show_view() -> void:
	_seen = _view_i
	_view.texture = load(VIEW_PATH % _view_i)


func _shade(from: Vector2, to: Vector2) -> void:
	var g := Gradient.new()
	g.set_color(0, Color(0.01, 0.015, 0.03, 0.94))
	g.set_color(1, Color(0.01, 0.015, 0.03, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.width = 4
	tex.height = 128
	tex.fill_from = from
	tex.fill_to = to
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(r)


## What is coming, in the words of the start page. A friend who joins hears the
## host's rules a moment after the cover is up: asked again with every picture.
func _say_what() -> void:
	var what := ["", ""]
	var st: Dictionary = Net.settings
	if FirstStart.running:
		what = ["WELCOME ABOARD", ""]
	elif st.has("tutorial"):
		what = ["FLIGHT SCHOOL" if int(st.tutorial) == 0 else "TRAINING", ""]
	elif str(st.get("mode", "")) == "galaxy":
		what = ["GALAXY MATCH", "Find an enemy Outpost, take its Core home and hold it there until it breaks."]
	else:
		what = ["QUICK FIGHT", ""]
	_name.text = what[0]
	_name.visible = what[0] != ""
	_goal.text = what[1]
	_goal.visible = what[1] != ""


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
	if not _fading:
		_say_what()
	var stood := (Time.get_ticks_msec() - _born) / 1000.0
	if stood >= TIP_SECS * (_shown + 1):
		_shown = int(stood / TIP_SECS)
		_tip_i = (_tip_i + 1) % TIPS.size()
		if _shown % TIPS_A_VIEW == 0:
			_view_i = _view_i % VIEWS + 1
			_show_view()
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
	_pick.loaded = _warm_done and since >= MIN_SECS and _frames >= MIN_FRAMES
	if _pick.loaded:
		_label.text = "Ready"   # only the choice of team holds it now
	_pick.fill(get_tree().current_scene)
	if FirstStart.running:   # no match to wait for: back to the menu
		if _warm_done or _t > max_secs:
			_end_first_start()
		return
	if (_pick.loaded and _pick.read()) or _t > max_secs:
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
		if sc and sc.has_method("wakes"):
			sc.wakes(1)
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
	if event is InputEventMouse and _pick != null and _pick.over(event.position):
		return   # a click on a team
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
	_pick.shut()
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

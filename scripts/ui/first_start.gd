class_name FirstStart
## The first start on a computer prepares the game before the menu, not before a match.
## The graphics driver builds every shader the first time it is drawn, and Godot keeps
## the result in the player's folder. Done under a match's loading cover it can take
## minutes on a slow computer, and a LAN match does not wait that long: the host starts
## after 60 s and a ship is covered for 75 s at most (vision, 29 Dec: never arrive in a
## match that has run on, or in a ship that can be hit).
## So a match alone is loaded once behind the loading screen, everything in it is drawn
## (FxWarm), and the menu comes. Again only when shaders, driver or graphics card change.

const PATH := "user://prepared.cfg"
const LINE := "Preparing the game: once on this computer, later starts are quick"
const LINE_NEW := "Preparing the new version: once on this computer, later starts are quick"
const SKIP_LINE := "Esc skips this. Your first match then loads much longer, and a match with friends may start without you."
const SLOW_LINE := "This step takes a moment."
const SECS := 900.0       # never trapped behind it either
## The match that is loaded: kinds of system that bring the most looks along.
const KINDS := ["common", "nebula", "merging_bh", "rich", "wolf_rayet"]

static var running := false
static var _asked := false      # once in a session: whoever skips is not asked at every return
static var _before := {}
static var slow := false        # the next picture may stand for many seconds
static var share := 0.0         # of the bar, before the match's world stands
static var _kept := []
static var _looks := {}        # look -> [[piece, its layers], ...] still to be shown
static var _looks_all := 1
static var _lot := 2
static var _last := 0
const ARENA := "res://scenes/combat_arena.tscn"


static func key() -> String:
	var code := []
	for path in FxWarm._shader_paths():
		var sh := load(path) as Shader
		code.append(sh.code.hash() if sh else 0)
	return "%s|%s|%s|%s" % [hash(code), Engine.get_version_info().string,
		RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()]


static func done() -> bool:
	var cf := ConfigFile.new()
	return cf.load(PATH) == OK and str(cf.get_value("prepared", "key", "")) == key()


## After an update the file is there, but for the version before.
static func line() -> String:
	return LINE_NEW if FileAccess.file_exists(PATH) else LINE


static func mark() -> void:
	var cf := ConfigFile.new()
	cf.set_value("prepared", "key", key())
	cf.save(PATH)


## The menu asks: a normal start (no command line of a test), and not done yet.
static func needed() -> bool:
	if _asked or DisplayServer.get_name() == "headless":
		return false
	_asked = true
	var args := OS.get_cmdline_user_args()
	return (args.is_empty() or "--first-start" in args) and not done()


static func begin(tree: SceneTree) -> void:
	running = true
	_before = Net.settings.duplicate(true)   # first of all: Esc may end it at any time
	Quality.load_settings()
	GameSettings.load_settings()
	LoadingScreen.show_on(tree)
	for i in 3:   # the cover is seen before the long pictures come
		await tree.process_frame
	await RenderingServer.frame_post_draw
	# Shader by shader, then the match's scripts beside the picture: all in one go
	# the bar stood still for half a minute on a slow computer.
	var paths := FxWarm._shader_paths()
	for i in paths.size():
		var sh := load(paths[i]) as Shader
		if sh:
			sh.get_rid()   # loading alone builds nothing yet
			_kept.append(sh)
		share = 0.12 * i / paths.size()
		await tree.process_frame
		if not running:
			return
	ResourceLoader.load_threaded_request(ARENA)
	while ResourceLoader.load_threaded_get_status(ARENA) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		share = minf(share + 0.0005, 0.16)
		await tree.process_frame
	_kept.append(ResourceLoader.load_threaded_get(ARENA))
	share = 0.16
	if not running:   # skipped meanwhile
		return
	for k in ["recipe", "tutorial", "scenario"]:
		Net.settings.erase(k)
	Net.settings.merge({"mode": "galaxy", "galaxy_seed": 1, "systems": KINDS.size(),
		"system_types": KINDS, "teams": 2, "bots": 1, "galaxy_bots": true}, true)
	Net.start_offline()
	slow = true
	await tree.process_frame
	await RenderingServer.frame_post_draw   # the line is read before the picture stands
	if not running:
		return
	tree.change_scene_to_file(ARENA)
	await tree.scene_changed
	if running:
		_hide(tree.current_scene)


## The world's first picture held most of a minute's building by itself: so it starts
## empty, and reveal() brings it in look by look, a few in every picture.
static func _hide(scene: Node) -> void:
	_looks.clear()
	for n: GeometryInstance3D in scene.find_children("*", "GeometryInstance3D", true, false):
		if n.layers != 0 and n.is_visible_in_tree():
			_looks.get_or_add(FxWarm._look(n), []).append([n, n.layers])
			n.layers = 0
	_looks_all = maxi(_looks.size(), 1)


## Called once a picture by the loading screen; true when the whole world is there.
static func reveal() -> bool:
	var now := Time.get_ticks_msec()
	_lot = clampi(_lot * 2 if now - _last < 500 else _lot / 2, 1, 32)
	_last = now
	for k in _looks.keys().slice(0, _lot):
		for row in _looks[k]:
			if is_instance_valid(row[0]):
				row[0].layers = row[1]
		_looks.erase(k)
	slow = _looks.is_empty()   # the effects come next
	share = lerpf(0.28, 0.18, float(_looks.size()) / _looks_all)
	return _looks.is_empty()


## The settings as they were, no match, and the menu.
static func end(tree: SceneTree) -> void:
	running = false
	slow = false
	_kept.clear()
	_looks.clear()
	Net.settings = _before
	tree.change_scene_to_file("res://scenes/main_menu.tscn")
	await tree.scene_changed
	Net.leave()   # only now: the match asks for its own number up to its last frame
	tree.paused = false

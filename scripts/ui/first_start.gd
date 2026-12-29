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
const SKIP_LINE := "Esc skips this. Your first match then loads much longer."
const SECS := 900.0       # never trapped behind it either
## The match that is loaded: kinds of system that bring the most looks along.
const KINDS := ["common", "nebula", "merging_bh", "rich", "wolf_rayet"]

static var running := false
static var _asked := false      # once in a session: whoever skips is not asked at every return
static var _before := {}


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


static func begin() -> void:
	running = true
	_before = Net.settings.duplicate(true)
	for k in ["recipe", "tutorial", "scenario"]:
		Net.settings.erase(k)
	Net.settings.merge({"mode": "galaxy", "galaxy_seed": 1, "systems": KINDS.size(),
		"system_types": KINDS, "teams": 2, "bots": 1, "galaxy_bots": true}, true)
	Net.start_offline()   # the menu puts the loading screen up, as for any match


## The settings as they were, no match, and the menu.
static func end(tree: SceneTree) -> void:
	Net.settings = _before
	tree.change_scene_to_file("res://scenes/main_menu.tscn")
	await tree.scene_changed
	Net.leave()   # only now: the match asks for its own number up to its last frame
	tree.paused = false
	running = false

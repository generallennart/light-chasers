class_name FirstTime
## First-time hints for players who never did Flight School (G's ninth
## belief: "easy on the surface"). One shared memory of what this player has
## already DONE at least once, so every seat's hints can stay up until the
## thing has been done, instead of fading on a timer for a player who never
## learned it. Saved to user://first_time.cfg.
##
## Keys (one per first success, add more as needed):
##   fly     held a flight key in the cockpit for a few seconds
##   fire    fired a volley (cockpit or gun)
##   gun     aimed and fired from a gun station
##   walk    walked on foot
##   use     used / picked up / plugged in something (E)
##   fix     finished a repair or put out a fire (R)
##   man     manned a station (F)
##   dock    docked at a station and opened the trade panel
##   mine    cut ore with a mining laser
##   build   placed parts in the builder
## Finishing Flight School (tutorial.gd marks "school") marks them all.

const PATH := "user://first_time.cfg"
const SCHOOL_KEYS := ["fly", "fire", "gun", "walk", "use", "fix", "man", "dock", "mine"]

static var _seen: Dictionary = {}
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for k in cf.get_section_keys("seen") if cf.has_section("seen") else PackedStringArray():
			_seen[k] = bool(cf.get_value("seen", k, false))
	var tc := ConfigFile.new()   # Flight School progress (tutorial.gd SAVE)
	var tut: Array = tc.get_value("progress", "done", []) if tc.load("user://tutorial.cfg") == OK else []
	if tut.has("school"):
		for k in SCHOOL_KEYS:
			_seen[k] = true


## True once this player has done `key` at least once (in any match or in
## Flight School). Hints for `key` can stop insisting after that.
static func seen(key: String) -> bool:
	_load()
	return bool(_seen.get(key, false))


## Call on the first success. Cheap to call every frame: it only writes once.
static func mark(key: String) -> void:
	_load()
	if bool(_seen.get(key, false)):
		return
	_seen[key] = true
	var cf := ConfigFile.new()
	cf.load(PATH)
	cf.set_value("seen", key, true)
	cf.save(PATH)


## Dev/test: forget everything (--first-time-reset).
static func reset() -> void:
	_seen.clear()
	_loaded = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

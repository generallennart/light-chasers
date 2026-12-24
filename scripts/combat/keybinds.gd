class_name Keybinds
## Rebindable keys (G 2026-12-09, answer 25): "make it adjustable in
## settings. E use/pick up, R repair, F/C for ladders, left click for combat."
## One table, action -> physical keycode, saved to user://keybinds.cfg.
## Code asks Keybinds.key("use") instead of a hard keycode, and player text
## asks Keybinds.label("use") so hints always show the key the player set.
##
## G 2026-12-09 20:07 on the man-station key: "you can make it Q or F. I
## think these are flexible anyways". Q clashed with the pilot's climb key
## (QA r3), so F: at a free station F mans it, elsewhere F is ladder up.
## Doors are worked with USE at the door.

const PATH := "user://keybinds.cfg"

## Order = order in the settings list.
const ACTIONS := [
	["use", "Use / pick up / plug in / put back / open a door", KEY_E],
	["fix", "Repair, fight fire, patch breach (hold)", KEY_R],
	["man", "Man or leave the station you stand at", KEY_F],
	["ladder_up", "Climb ladder up (outside: fly up)", KEY_SPACE],
	["ladder_down", "Climb ladder down", KEY_C],
	["cruise", "Helm: cruise (hold) - fast travel inside a system", KEY_SHIFT],
	["jump", "Helm: tap = jump at a jump point, hold = emergency jump anywhere (again: cancel)", KEY_SPACE],
	["mine", "Helm: lay a mine behind you", KEY_C],
	["cloak", "Helm: cloak on, again: off", KEY_I],
	["saw", "Helm: turn the saw arm (hold)", KEY_G],
	["peek_deck", "Hold: see the plan of the deck below (look before you climb)", KEY_G],
	["peek_up", "Hold: see the plan of the deck above", KEY_H],
	["race", "Crystal: close the room you stand in, nobody gets in for 8 s", KEY_X],
	["shells", "Buy an antimatter warhead at a dock, switch what your gun fires", KEY_J],
	["kit", "Helm: load a base kit (tap), unfold it (hold)", KEY_O],
	["lockdown", "Control room seat: lock down / open all doors", KEY_L],
]

## Where an action listens. Two actions may share a key when no place has both
## (SPACE: ladder up on foot, jump at the helm). An action that is not here
## counts as listening everywhere.
const PLACES := {
	"use": ["foot"], "fix": ["foot"], "ladder_up": ["foot"], "ladder_down": ["foot"],
	"peek_deck": ["foot"], "peek_up": ["foot"], "race": ["foot"],
	"cruise": ["helm"], "jump": ["helm"], "mine": ["helm"], "saw": ["helm"], "cloak": ["helm"], "kit": ["helm"],
	"lockdown": ["seat"],
}
const EVERYWHERE := ["foot", "helm", "seat"]

## Keys the game keeps for itself, and what they do there. No action can go on
## one (K is the charges: a jump on it would arm them).
const TAKEN := {
	"foot": {KEY_W: "walk", KEY_A: "walk", KEY_S: "walk", KEY_D: "walk"},
	"helm": {KEY_W: "steer", KEY_A: "steer", KEY_S: "steer", KEY_D: "steer", KEY_Q: "steer", KEY_E: "steer",
		KEY_X: "roll", KEY_R: "point the nose at the target", KEY_H: "choose the side that faces the target",
		KEY_U: "free roll", KEY_K: "set off the charges", KEY_P: "share out Command Points", KEY_N: "mining"},
	"seat": {KEY_Q: "tractor and hook", KEY_E: "tractor and hook", KEY_Z: "gun view"},
}
const TAKEN_EVERYWHERE := {KEY_TAB: "show more", KEY_M: "map", KEY_V: "ping", KEY_Y: "trade", KEY_T: "lock on",
	KEY_B: "bots", KEY_ALT: "free the mouse", KEY_ENTER: "start", KEY_KP_ENTER: "start", KEY_ESCAPE: "menu"}
## Where an action goes that is new to a player whose saved keys sit on its own.
const SPARE := [KEY_COMMA, KEY_PERIOD, KEY_SEMICOLON, KEY_APOSTROPHE, KEY_SLASH]

## The part an action works. The settings never name what the game does not show
## yet (vision, 24 Dec): the row comes when its part does.
const PARTS := {"mine": "mines", "saw": "saw", "cloak": "cloak"}

static var _map: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for a in ACTIONS:
		_map[a[0]] = int(a[2])
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for a in ACTIONS:
			var k: int = int(cf.get_value("keys", a[0], a[2]))
			if k > 0:
				_map[a[0]] = k
	# G 2026-12-16: one key, one job. F was both "man" and "ladder up";
	# old saved files still say so, so give the ladder its new default.
	if _map.get("ladder_up", 0) == _map.get("man", -1):
		_map["ladder_up"] = KEY_SPACE
	# An action newer than the saved file: its own key may be in use by now.
	for a in ACTIONS:
		if cf.has_section("keys") and not cf.has_section_key("keys", a[0]) and _clashes(a[0], _map[a[0]]):
			for k in SPARE:
				if not _clashes(a[0], k):
					_map[a[0]] = k
					break
	# The emergency jump moved from J to holding the jump key (one key for
	# every jump); an old saved "emergency_jump" entry is simply ignored.


## Physical keycode of an action.
static func key(action: String) -> Key:
	_ensure()
	return int(_map.get(action, 0)) as Key


## What to print on a key cap for an action ("E", "R", ...), in the
## player's keyboard layout.
static func label(action: String) -> String:
	return key_name(key(action))


static func key_name(k: int) -> String:
	if k <= 0:
		return "?"
	var shown := DisplayServer.keyboard_get_keycode_from_physical(k) if DisplayServer.get_name() != "headless" else k
	var s := OS.get_keycode_string(shown)
	return s if s != "" else OS.get_keycode_string(k)


## Which action a pressed physical key is, or "" when none.
static func action_of(k: int) -> String:
	_ensure()
	for a in _map:
		if int(_map[a]) == k:
			return a
	return ""


## What the settings call an action. A fabricator is named only where there are some.
static func title(action: String) -> String:
	if action == "shells" and Fabricator.on():
		return "Switch what a gun or the fabricator uses"
	for a in ACTIONS:
		if a[0] == action:
			return a[1]
	return ""


static func shown(action: String) -> bool:
	if action == "kit":
		return FieldPost.switched_on()
	if action == "shells":
		return WarheadDock.on() or Fabricator.on()
	return not PARTS.has(action) or _part_shown(PARTS[action])


static func _part_shown(t: String) -> bool:
	return Defs.MODULES.has(t) and not DesignLib.is_later(t)


static func meet(a: String, b: String) -> bool:
	return PLACES.get(a, EVERYWHERE).any(func(p): return p in PLACES.get(b, EVERYWHERE))


static func _clashes(action: String, k: int) -> bool:
	return _map.keys().any(func(b): return b != action and int(_map[b]) == k and meet(action, b))


## Why this key cannot be used for the action, "" when it can.
static func why_not(action: String, k: int) -> String:
	var what: String = TAKEN_EVERYWHERE.get(k, "")
	var where := ""
	if what == "":
		for p in PLACES.get(action, EVERYWHERE):
			if TAKEN[p].has(k):
				what = TAKEN[p][k]
				where = {"foot": " on foot", "helm": " at the helm", "seat": " at a gun"}[p]
	if k == KEY_K and what != "" and not _part_shown("charge"):
		return "%s cannot be used at the helm. Pick another key." % key_name(k)
	return "" if what == "" else "%s stays \"%s\"%s. Pick another key." % [key_name(k), what, where]


## Rebind and save; returns why not, or "". Actions that would meet on the new
## key take the old one, and so on until no place has two actions on one key.
## What only shares the key in another place stays where it is.
static func rebind(action: String, k: int) -> String:
	_ensure()
	var why := why_not(action, k)
	if why != "" or int(_map[action]) == k:
		return why
	var old: int = int(_map[action])
	var moved := {action: k}
	var todo := [action]
	while not todo.is_empty():
		var a: String = todo.pop_back()
		for b in _map:
			if not moved.has(b) and int(_map[b]) == moved[a] and meet(a, b):
				moved[b] = old if moved[a] == k else k
				why = why_not(b, moved[b])
				if why != "":
					return "%s is in use, and %s" % [key_name(k), why]
				todo.append(b)
	_map.merge(moved, true)
	save()
	return ""


static func reset() -> void:
	_loaded = true
	for a in ACTIONS:
		_map[a[0]] = int(a[2])
	save()


static func save() -> void:
	var cf := ConfigFile.new()
	for a in _map:
		cf.set_value("keys", a, int(_map[a]))
	cf.save(PATH)


## Replace {use} {fix} {man} {ladder_up} {ladder_down} {lockdown} in player
## text with the bound key names ({door} = the use key).
static func fmt(t: String) -> String:
	_ensure()
	t = t.replace("{door}", "{use}")
	for a in _map:
		t = t.replace("{" + a + "}", label(a))
	return t

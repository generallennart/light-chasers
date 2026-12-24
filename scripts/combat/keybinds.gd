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
	["saw", "Helm: turn the saw arm (hold)", KEY_G],
	["peek_deck", "Hold: see the plan of the deck below (look before you climb)", KEY_G],
	["peek_up", "Hold: see the plan of the deck above", KEY_H],
	["race", "Crystal: close the room you stand in, nobody gets in for 8 s", KEY_X],
	["shells", "Switch what a gun or the fabricator uses", KEY_J],
	["kit", "Helm: load a base kit (tap), unfold it (hold)", KEY_O],
	["lockdown", "Control room seat: lock down / open all doors", KEY_L],
]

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


## Rebind and save. A key already used by another crew action is swapped
## onto that action, so two actions never share a key.
static func rebind(action: String, k: int) -> void:
	_ensure()
	var old: int = int(_map.get(action, 0))
	for a in _map:
		if a != action and int(_map[a]) == k:
			_map[a] = old
	_map[action] = k
	save()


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

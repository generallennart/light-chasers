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
	["use", "Use, pick up, plug in, put back, open a door", KEY_E],
	["fix", "Hold: repair, fight fire, patch a breach (enemy ship: break)", KEY_R],
	["man", "Man or leave the station you stand at", KEY_F],
	["ladder_up", "Climb a ladder up (outside: fly up)", KEY_SPACE],
	["ladder_down", "Climb a ladder down (outside: fly down)", KEY_C],
	["cruise", "Hold: cruise, fast travel inside a system", KEY_SHIFT],
	["jump", "Jump at a jump point (hold: emergency jump)", KEY_SPACE],
	["mine", "Lay a mine behind you", KEY_C],
	["cloak", "Cloak on, off", KEY_I],
	["saw", "Hold: turn the saw arm", KEY_G],
	["peek_deck", "Hold: plan of the deck below", KEY_G],
	["peek_up", "Hold: plan of the deck above", KEY_H],
	["race", "Crystal: close your room for 8 s", KEY_X],
	["shells", "Buy an antimatter warhead at a dock, switch what your gun fires", KEY_J],
	["kit", "Load a field post kit (hold: unfold it)", KEY_O],
	["lockdown", "Control room: lock down, open all doors", KEY_L],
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

## Keys the game keeps for itself: the settings list them grey, and no action can
## go on one (K is the charges: a jump on it would arm them). [where, what the
## settings print, keys, what they do]. SPOTS go by the place on the keyboard
## and print in your layout; LETTERS by the letter on the key (Y and Z trade
## places on a German keyboard). MOUSE is never taken.
const SPOT := 0
const LETTER := 1
const MOUSE := 2
const FIXED := [
	["", LETTER, [KEY_TAB], "Hold: more about your ship, point at the ship bar"],
	["", LETTER, [KEY_T], "Lock on to the next enemy"],
	["", LETTER, [KEY_M], "Map (hold CTRL there: more about a system)"],
	["", LETTER, [KEY_Y], "Trade, shipyard, base"],
	["", LETTER, [KEY_V], "Mark what you point at (or middle click)"],
	["", LETTER, [KEY_ALT], "Free the mouse"],
	["", LETTER, [KEY_B], "Bots on ships without a player (host)"],
	["", LETTER, [KEY_F1], "Help, then ENTER: the one-page sheet"],
	["", LETTER, [KEY_F2], "View: battle, duel, chase, simple"],
	["", LETTER, [KEY_F3, KEY_F4, KEY_F5], "On, off: damage smoke. Shot trails. Incoming volleys"],
	["", LETTER, [KEY_F6, KEY_F7], "Size of the panels. Shot speed (host)"],
	["", LETTER, [KEY_F8, KEY_F9], "Sensor globe: size. North up"],
	["", LETTER, [KEY_ESCAPE], "Menu"],
	["foot", SPOT, [KEY_W, KEY_A, KEY_S, KEY_D], "Walk"],
	["foot", MOUSE, "MOUSE", "Look"],
	["foot", MOUSE, "CLICK", "Hand gun"],
	["helm", MOUSE, "MOUSE", "Move to turn"],
	["helm", SPOT, [KEY_W, KEY_S], "Speed (locked on: closer, farther)"],
	["helm", SPOT, [KEY_A, KEY_D], "Turn (locked on: around it)"],
	["helm", SPOT, [KEY_Q, KEY_E], "Up, down (locked on: over, under)"],
	["helm", SPOT, [KEY_Z, KEY_X], "Slide sideways (locked on: roll)"],
	["helm", MOUSE, "CLICK", "Fire the pilot's guns (hold: every volley)"],
	["helm", MOUSE, "RIGHT CLICK", "Lock on, let go"],
	["helm", LETTER, [KEY_R], "Locked on: nose to it"],
	["helm", LETTER, [KEY_H], "Locked on: which side faces it"],
	["helm", LETTER, [KEY_U], "Free roll: loops and rolls. Again: levels out"],
	["helm", LETTER, [KEY_P], "Choose what stays on"],
	["helm", LETTER, [KEY_N], "Mining lasers on, off"],
	["helm", SPOT, [KEY_K], "Hold 8 s: arm the charges. Let go: set them off", "charge"],
	["seat", MOUSE, "MOUSE", "Aim"],
	["seat", MOUSE, "CLICK", "Fire (hold: every volley)"],
	["seat", MOUSE, "RIGHT CLICK", "Zoom (target window: mark that part)"],
	["seat", LETTER, [KEY_Z], "Gun view or target window"],
	["seat", SPOT, [KEY_Q, KEY_E], "Tractor: push. Hook: line out, line in"],
	["dead", SPOT, [KEY_Q, KEY_E], "Watch another ship"],
	["dead", LETTER, [KEY_R], "Choose where you come back"],
]
const AT := {"foot": " on foot", "helm": " at the helm", "seat": " at a gun"}
## Where an action goes that is new to a player whose saved keys sit on its own.
const SPARE := [KEY_COMMA, KEY_PERIOD, KEY_SEMICOLON, KEY_APOSTROPHE, KEY_SLASH]

## The part an action works. The settings never name what the game does not show
## yet (vision, 24 Dec): the row comes when its part does.
const PARTS := {"mine": "mines", "saw": "saw", "cloak": "cloak"}

const MOVED := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0,
	KEY_COMMA, KEY_PERIOD, KEY_SLASH, KEY_SEMICOLON, KEY_APOSTROPHE, KEY_MINUS]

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
	# Dev: every key moved, none of them where it was. No line may name an old one.
	if "--moved-keys" in OS.get_cmdline_user_args():
		for i in ACTIONS.size():
			_map[ACTIONS[i][0]] = MOVED[i]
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
	var s := OS.get_keycode_string(_letter(k))
	if s == "AsciiCircum":   # the key beside 1 on a German keyboard
		return "^"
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
	if action == "shells" and _part_shown("probe"):
		return "Buy a warhead at a dock, switch a gun's load or a probe's aim"
	for a in ACTIONS:
		if a[0] == action:
			return a[1]
	return ""


static func shown(action: String) -> bool:
	if action == "kit":
		return FieldPost.switched_on()
	if action == "shells":
		return WarheadDock.on() or Fabricator.on() or _part_shown("probe")
	return not PARTS.has(action) or _part_shown(PARTS[action])


static func _part_shown(t: String) -> bool:
	return Defs.MODULES.has(t) and not DesignLib.is_later(t)


static func meet(a: String, b: String) -> bool:
	return PLACES.get(a, EVERYWHERE).any(func(p): return p in PLACES.get(b, EVERYWHERE))


static func _clashes(action: String, k: int) -> bool:
	return _map.keys().any(func(b): return b != action and int(_map[b]) == k and meet(action, b))


## What the settings print on a fixed key: "W S", "F2 - F9", "RIGHT CLICK".
static func fixed_label(row: Array) -> String:
	if row[1] == MOUSE:
		return row[2]
	var names: Array = row[2].map(func(k): return (key_name(k) if row[1] == SPOT else OS.get_keycode_string(k)).to_upper())
	return " ".join(names).replace("ESCAPE", "ESC")


static func fixed_shown(row: Array) -> bool:
	return row.size() < 5 or _part_shown(row[4])


## The letter the keyboard prints on this spot (a German Z spot says Y).
static var layout := {}   # a guard's own keyboard: spot -> letter
static var _printed := {}   # spot -> letter, this second
static var _asked := -1
static func _letter(k: int) -> int:
	if layout.has(k):
		return layout[k]
	if DisplayServer.get_name() == "headless":
		return k
	# The hints ask some 200 times a frame. Asked anew each second: the player may switch the keyboard's language.
	var now := Time.get_ticks_msec() / 1000
	if now != _asked:
		_asked = now
		_printed.clear()
	if not _printed.has(k):
		_printed[k] = DisplayServer.keyboard_get_keycode_from_physical(k as Key)
	return _printed[k]


## A German keyboard has its Y on the spot that slides left. At the helm that key
## does both: held it slides, a short press opens the yard (EconHud).
static func yard_on_slide() -> bool:
	return _letter(KEY_Z) == KEY_Y


static func fixed_words(row: Array) -> String:
	return row[3] + (" (at the helm: a short press)" if row[1] == LETTER and row[2] == [KEY_Y] and yard_on_slide() else "")


## The fixed key an action would meet on this spot, [] when none.
static func fixed_at(action: String, k: int) -> Array:
	for row in FIXED:
		if row[1] == MOUSE or row[0] == "dead" or not (row[0] == "" or row[0] in PLACES.get(action, EVERYWHERE)):
			continue
		var at: int = k if row[1] == SPOT else _letter(k)
		if at in row[2] or (row[2][0] == KEY_F1 and at in [KEY_ENTER, KEY_KP_ENTER]):
			return row
	return []


## Why this key cannot be used for the action, "" when it can.
static func why_not(action: String, k: int) -> String:
	var row := fixed_at(action, k)
	if row.is_empty():
		return ""
	if not fixed_shown(row):   # never name what the game does not show yet
		return "%s cannot be used%s. Pick another key." % [key_name(k), AT[row[0]]]
	return "%s stays \"%s\"%s. Pick another key." % [key_name(k), row[3], AT.get(row[0], "")]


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

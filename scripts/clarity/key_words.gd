class_name KeyWords
## One table for what a key does: the key rows on the screen and the F1 help read
## the same words, so they cannot drift apart (vision, 28 Dec 2026).
## A mouse button has one name everywhere: CLICK, RIGHT CLICK, MIDDLE CLICK.

## The pilot's bottom row, free and locked on: the same five keys in the same five
## places (each slot as wide as the longer of its two wordings).
const FLY := [["MOUSE", "move to turn"], ["W S", "speed"], ["A D", "turn"], ["Q E", "up / down"], ["RIGHT CLICK", "lock on"]]
const LOCK := [["MOUSE", "move to turn"], ["W S", "closer / farther"], ["A D", "around it"], ["Q E", "over / under"], ["RIGHT CLICK", "let go"]]
## The command deck of a base.
const COMMAND := [["MOUSE", "look round"], ["WHEEL", "closer"], ["RIGHT CLICK", "all guns on the enemy you point at"], ["T", "next enemy"], ["Y", "shipyard"]]
const COMMAND_LOCK := [["WHEEL", "closer"], ["CLICK", "on the part you point at"], ["RIGHT CLICK", "let the crew choose"], ["T", "next enemy"]]
## What W does without a lock (controls and vision, 29 Dec): the same sentence stands
## on card 1 of the lesson FLYING.
const W_WORDS := ["%s flies you where your nose points, %s brakes.", "Ships drift on when you let go: brake with %s to stop."]
## The gunner's row under the weapon bar.
const GUN := [["MOUSE", "aim"], ["CLICK", "fire"], ["HOLD RIGHT CLICK", "zoom"]]
const CUT := ["HOLD CLICK", "cut"]   # a mining laser worked by hand, in place of CLICK fire

const ROLES := {"pilot": "YOU FLY THE SHIP", "pilot_lock": "YOU FLY THE SHIP: LOCKED ON", "command": "YOU COMMAND THE BASE", "gunner": "YOU RUN THE GUNS",
	"window": "YOU RUN THE GUNS: TARGET WINDOW", "control": "YOU SIT IN THE CONTROL ROOM", "walk": "YOU ARE INSIDE YOUR SHIP",
	"board": "YOU ARE ABOARD AN ENEMY SHIP", "eva": "YOU ARE OUTSIDE, IN YOUR SUIT", "pod": "YOU RIDE A BOARDING POD",
	"dead": "YOU ARE DEAD", "watch": "YOUR TEAM IS OUT: YOU WATCH", "none": "HELP"}


## Where you are now: one of ROLES.
static func role(ctl: Node) -> String:
	var me: Dictionary = ctl.my()
	if ctl.watching != null and ctl.watching.on():
		return "watch"
	if me.has("pod"):
		return "pod"
	if me.get("eva", false):
		return "eva"
	if me.get("walk", 0) != 0:
		var s = ctl.arena.ships.get(me.walk)
		return "board" if s and s.team != me.get("team", -1) else "walk"
	var seat: String = me.get("seat", "")
	if seat == "helm" and ctl.at_base_helm(ctl.arena.ships.get(me.get("ship", 0))):
		return "command"
	if seat == "helm":
		return "pilot_lock" if ctl.pilot_locked() else "pilot"
	if seat != "":
		var ship = ctl.arena.ships.get(me.get("ship", 0))
		if seat == "control" and (ship == null or ControlLinks.guns_at(ship, seat).is_empty()):
			return "control"
		return "gunner" if Clarity.gun_pov or not ctl._split_on() else "window"
	return "dead" if float(me.get("dead", 0.0)) > 0.0 else "none"


## The help's two columns: [key, words, pictogram]. A line without a key is a
## thing to know. Nothing that this ship lacks is listed.
static func lines(r: String, ctl: Node) -> Array:
	var me: Dictionary = ctl.my()
	var ship = ctl.arena.ships.get(me.get("walk", 0) if me.get("walk", 0) != 0 else me.get("ship", 0))
	var man := Keybinds.label("man").to_upper()
	var use := Keybinds.label("use").to_upper()
	var fix := "HOLD " + Keybinds.label("fix").to_upper()
	var left := []
	var right := []
	match r:
		"command":
			left = [[COMMAND[0][0], COMMAND[0][1], "mouse"], ["WHEEL", "look closer, back", "zoom"], ["RIGHT CLICK", "all guns fire at the enemy you point at. Again: the crew chooses", "lock"], ["CLICK", "all guns go for the part you point at. Of a small ship no part can be chosen", "fire"], ["T", "next enemy", "next"],
				["", "With nobody at this seat the crew chooses", "fire"]]
			right.append(["P", "choose what stays on when crew is short" + (", now " + StaysOn.name_of(ship) if ship != null else ""), "cp"])
			right.append([man, "stand up", "walk"])
		"pilot", "pilot_lock":
			var row := LOCK if r == "pilot_lock" else FLY
			var pics := ["mouse", "range", "orbit", "climb", "lock"] if r == "pilot_lock" else ["mouse", "updown", "turn", "climb", "lock"]
			for k in 4:
				var words: String = row[k][1] if k != 3 or ship == null else _up_down(ship, row[k][1])
				if words != "":
					left.append([_caps(row[k][0]), words if k != 1 or r == "pilot_lock" else W_WORDS[0] % [_caps("W"), _caps("S")], pics[k]])
			if r == "pilot":
				left.insert(2, ["", W_WORDS[1] % _caps("S"), "updown"])
			left.append(["HOLD " + Keybinds.label("cruise").to_upper(), "cruise: fast travel. In a fight: boost", "boost"])
			if ship != null and ctl.arena.get("galaxy") != null:
				left.append([Keybinds.label("jump").to_upper(), "jump, at a jump gate" + (". HOLD: emergency jump" if ShipSystems.can_jump_size(ship) == "" else ""), "jump"])
			if ship != null and ctl.arena.get("galaxy") != null and ShipSystems.can_jump_size(ship) == "":
				for k in 2:
					left.append(["", leave_words()[k], ["jump", "range"][k]])
			right.append([row[4][0], row[4][1] + (" to the ship you point at" if r == "pilot" else " of the lock"), "lock"])
			right.append(["T", "next enemy", "next"])
			if ship != null and not ControlLinks.guns_at(ship, "helm").is_empty():
				right.append([GUN[1][0], GUN[1][1] + ". HOLD: every volley", "fire"])
			if r == "pilot_lock":
				right.append(["H", "which side faces it", "side"])
				right.append(["R", "nose to it", "side"])
			else:
				if ctl._pilot_hud != null and ship != null and not ctl._pilot_hud._miner_of(ship).is_empty():
					left.append(["N", "switch mining off / on", "fire"])
				right.append(["P", "choose what stays on when crew is short" + (", now " + StaysOn.name_of(ship) if ship != null else ""), "cp"])
			right.append([man, "stand up", "walk"])
		"gunner", "window", "control":
			if r == "gunner":
				left = [[GUN[0][0], GUN[0][1], "mouse"], [GUN[1][0], GUN[1][1] + ". HOLD: every volley", "fire"], [GUN[2][0], GUN[2][1], "zoom"]]
			elif r == "window":
				left = [["MOUSE", "point at a part in the target window", "mouse"], ["CLICK", "fire: at the marked part, else at the one you point at. HOLD: every volley", "fire"],
					["RIGHT CLICK", "mark that part: shots go to it", "lock"], ["HOLD MIDDLE CLICK", "turn the target window", "turnview"]]
			if ship != null and r != "control":
				var seat: String = me.get("seat", "")
				if _fitted(ship, seat, "hook"):
					left.append([_caps("Q E"), "hook: line out / line in", "climb"])
				elif _fitted(ship, seat, "tractor"):
					left.append([_caps("Q"), "tractor: push", "range"])
			if ship != null and me.get("seat", "") == "control":
				var all: String = preload("res://scripts/clarity/volley_bar.gd").doors_line(ship)
				left.append([Keybinds.label("lockdown").to_upper(), all.get_slice("] ", 1) if ship.control_manned("doors") else "doors: the control room is off", "door"])
			if r != "control":
				right.append(["T", "next enemy", "next"])
				right.append([_letter(KEY_Z), "target window" if r == "gunner" else "gun view", "turnview"])
			else:
				if ctl.overlooks(ship, me.get("seat", "")) and Clarity.gun_pov:
					left.append(["CLICK", "mark the enemy part the crew's guns go for", "lock"])
				right.append(["T", "next enemy", "next"])
				right.append(["", "No gun is linked to this room", "fire"])
			if SeatFirst.on and r != "control":
				right.append(["", "A gun you sit at fires before point defence, pods and the pilot's guns. It takes the shields only on GUNS FIRST", "cp"])
			right.append([man, "stand up", "walk"])
		"walk":
			left = [[_caps("W A S D"), "walk", "walk"], ["MOUSE", "look", "mouse"]]
			if ship != null and _decks(ship) > 1:
				left.append(["%s / %s" % [Keybinds.label("ladder_up").to_upper(), Keybinds.label("ladder_down").to_upper()], "climb a ladder up / down", "updown"])
				left.append(["HOLD %s / %s" % [Keybinds.label("peek_deck").to_upper(), Keybinds.label("peek_up").to_upper()], "see the deck below / above", "zoom"])
			left.append([man, "man the station you stand at", "seat"])
			right = [[fix, "mend: fire first, then hull holes, then parts", "repair"],
				["HOLD " + use, "take a battery, plug it in", "battery"], [use, "at a door: open, close. HOLD: lock", "door"]]
			if ship != null and ship.seats().any(func(st): return str(st).begins_with("gun")):   # vision and crew, 29 Dec
				right.append(["", "Without a pilot, a gun you sit at always fires. The rest depends on how many are aboard", "seat"])
			if ship != null and range(ship.types.size()).any(func(i: int) -> bool: return ship.types[i] == "pod" and ship.hp[i] > 0.0):
				right.append([use, "in the pod bay: fire a boarding pod where you look", "pod"])
			right.append(["CLICK", "shoot", "fire"])
		"board":
			left = [[_caps("W A S D"), "walk", "walk"], ["MOUSE", "look", "mouse"], ["CLICK", "shoot", "fire"]]
			right = [[fix, "break the part or the door in front of you", "repair"], ["", "Everything you can do in a room stands at the bottom, with its key", "seat"]]
		"eva":
			left = [[_caps("W A S D"), "fly", "walk"], ["MOUSE", "look", "mouse"],
				["%s / %s" % [Keybinds.label("ladder_up").to_upper(), Keybinds.label("ladder_down").to_upper()], "up / down", "updown"]]
			right = [[use, "at a hatch or a hole: go in", "door"], ["HOLD " + use, "at a wreck: gather scrap", "pod"],
				[fix, "at a hurt hull: mend it", "repair"], ["", "Your air runs out: go in before it does", "air"]]
		"pod":
			left = [["MOUSE", "steer: it flies where you look", "mouse"]]
			right = [["", "A miss, or a shield that faces you, kills you", "fire"]]
		"dead":
			var st: Dictionary = ctl.respawn_picker.state if ctl.respawn_picker != null else {}
			left = [["", back_words(st), "walk"]]
			if int(st.get("places", 0)) > 1:
				right.append(["R", "pick another place", "place"])
			if ctl.watch_count > 1:
				right.append([_caps("Q E"), "other ally", "turnview"])
		"watch":
			left = [["", "You are out. Your view goes along with the ships still in the match", "turnview"]]
			if ctl.watching.around().size() > 1:
				right.append(["E", "next ship", "turnview"])
				if ctl.watching.before() != null:
					right.append(["Q", "back", "turnview"])
	if ctl.arena.get("galaxy") != null and r not in ["none", "pod", "dead"]:
		(left if r in ["pilot", "pilot_lock"] else right).append(["M", "map", "map"])
	# A match with a shipyard: its key, found again any time (cold run 4).
	if ctl.arena.get("economy") != null and r in ["pilot", "walk", "command"]:
		right.append(["Y", "shipyard: print your ships", "pod"])
	return [left, right]


## How to get out of a fight you lose, in vision's words (28 Dec; flown by controls:
## close up nobody flies away). The lesson FLYING AND FIGHTING says the same two.
static func leave_words() -> Array[String]:
	return ["Losing? Leave when your first system breaks, with fuel in the tank: hold %s, lock on and back away with %s and %s." % [Keybinds.label("jump").to_upper(), _caps("S"), Keybinds.label("cruise").to_upper()],
		"Inside 300 m their tractor stops the jump."]


## When and where you come back: the respawn plate's own words, never a second count.
static func back_words(st: Dictionary) -> String:
	if st.is_empty():
		return "You come back by yourself"
	var out: String = str(st.title)
	if int(st.secs) >= 0:
		out = "%s%d s: %s" % ["about " if st.about else "", st.secs, out]
	return out + (", " + str(st.line) if str(st.line) != "" else "")


static func _up_down(ship: Node, words: String) -> String:
	var w: String = preload("res://scripts/combat/pilot_hud.gd").drift_words(ship, words)
	return "" if w == "drifts" else w


static func _fitted(ship: Node, seat: String, kind: String) -> bool:
	return range(ship.types.size()).any(func(i: int) -> bool: return ship.types[i] == kind and ship.seat_of[i] == seat and ship.hp[i] > 0.0 and not ship.ghost[i])


static func _decks(ship: Node) -> int:
	var seen := {}
	for t: Vector3i in ShipInterior.tiles(ship):
		seen[t.y] = true
	return seen.size()


## Keys that go by their place on the keyboard, as this keyboard prints them.
static func _caps(spots: String) -> String:
	return " ".join(Array(spots.split(" ")).map(func(c: String) -> String:
		return c if c.length() > 1 else Keybinds.key_name(OS.find_keycode_from_string(c)).to_upper()))


static func _letter(k: Key) -> String:
	return OS.get_keycode_string(k)

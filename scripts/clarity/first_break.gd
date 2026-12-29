class_name FirstBreak
extends RefCounted
## The first system that breaks in a fight reaches the pilot where they look
## (specs/first-break-plan.md, vision 28 Dec): one line at the top, once per
## fight, a loud break sound, and SPACE drawn bright for as long. It is the moment
## from which leaving still works; a hull number comes too late. The line only says
## what broke: the advice is the lesson's and F1's.
## Plain rules over a ship, so they are tested without a screen.

const STAY := 4.0      # s the line stands and the key is bright
const SOON := 0.15     # s it waits for what breaks in the same blow
const TOGETHER := 1.0  # s in which more of it still joins the line
const WAITS := 3.0     # s it may wait behind a graver line, then it is dropped
const CALM := 8.0      # s without a fight until the next break is a first one again
const MOST := 2        # kinds named in one line, then "1 MORE" (HUD: it must stay clear of the target window)

## What counts, gravest first: [key, all of them, one of them]. The measure (vision):
## losing it changes how the pilot can fly, shoot, shield or stay alive. So never
## storage, corridors, hull or armour, nor point defence, the outermost of all. Gun stations stand between medbay and thrusters.
const KINDS := [["brain", "", ""], ["reactor", "REACTORS", "REACTOR"], ["shield", "SHIELDS", "SHIELD"], ["control", "CONTROL", "CONTROL"],
	["o2", "O2 GENERATORS", "O2 GENERATOR"], ["jump", "JUMP DRIVES", "JUMP DRIVE"], ["medbay", "MEDBAYS", "MEDBAY"], ["gun", "", ""], ["thruster", "THRUSTERS", "THRUSTER"]]
const OWN_LINE := ["o2", "jump"]   # with none left these have a line that says what to do

var ship_id := 0
var line := ""         # as it was last said
var kinds: Array = []  # the keys in it
var _down := {}        # part -> true: broken already
var _hit := {}         # keys of this blow
var _hit_at := -1.0    # when the first of them broke
var _said_at := -1.0
var _spent := false    # this fight has had its line
var _fought := -1.0    # when there last was a fight


## The key of a part that counts, "" for one that does not.
static func key_of(s: Node, i: int) -> String:
	var type: String = s.types[i]
	var fam := Defs.family(type)
	if type in Defs.BRAINS:
		return "brain"
	if fam in ["jump", "jump_l"]:
		return "jump"
	if fam in ["reactor", "shield", "control", "o2", "medbay", "thruster"]:
		return fam
	if Defs.MODULES[type].has("weapon"):
		var seat: String = s.seat_of[i] if i < s.seat_of.size() else ""
		return "gun:" + seat
	return ""


## Gravest first; guns in the order of their seats, the pilot's own first.
static func rank(key: String) -> int:
	for k in KINDS.size():
		if key.get_slice(":", 0) == KINDS[k][0]:
			return k * 10 + (0 if key == "gun:helm" else key.right(1).to_int() if key.begins_with("gun:gun") else 9 if k == 7 else 0)
	return 999


## [how many of that kind the ship has, how many are broken, all of those torn off].
static func count(s: Node, key: String) -> Array:
	var n := 0
	var down := 0
	var gone := 0
	for i in s.types.size():
		if key_of(s, i) != key or (s.ghost[i] and not s.part_gone(i)):
			continue
		n += 1
		if s.hp[i] <= 0.0:
			down += 1
			gone += int(s.part_gone(i))
	return [n, down, down > 0 and gone == down]


## The name of `n` of them, `all`: every one is broken.
static func name_of(s: Node, key: String, n: int, all: bool) -> String:
	if key == "brain":
		return Clarity.brain_word(s)
	if key == "gun:helm":
		return "PILOT GUNS" if all and n > 1 else "PILOT GUN"
	if key.begins_with("gun:"):
		var seat := key.trim_prefix("gun:")
		return "GUN" if seat == "" else str(DesignLib.SEAT_NAMES.get(seat, seat)).replace("GUNNER ", "GUN ")
	var k: Array = KINDS[rank(key) / 10]
	return k[1] if all and (n > 1 or key == "shield") else k[2]


## "SHIELDS AND CONTROL LOST · THRUSTER BROKEN, 1 of 8". BROKEN can be mended,
## LOST is torn off. Kinds that work again are left out.
static func words(s: Node, keys: Array) -> String:
	var ks: Array = keys.duplicate()
	ks.sort_custom(func(a, b): return rank(a) < rank(b))
	var bits: Array = []   # [names, state, "1 of 8" or ""]
	var left := 0
	for key: String in ks:
		var c := count(s, key)
		if c[1] == 0 or (key in OWN_LINE and c[0] == c[1]):
			continue
		if bits.reduce(func(a, b): return a + b[0].size(), 0) == MOST:
			left += 1
			continue
		var state := "LOST" if c[2] else "BROKEN"
		var part := "" if c[0] == c[1] else "%d of %d" % [c[1], c[0]]
		var nm := name_of(s, key, c[0], c[0] == c[1])
		if part == "" and not bits.is_empty() and bits[-1][1] == state and bits[-1][2] == "":
			bits[-1][0].append(nm)
		else:
			bits.append([[nm], state, part])
	var out: Array = bits.map(func(b): return "%s %s%s" % [", ".join(b[0].slice(0, -1)) + (" AND " if b[0].size() > 1 else "") + b[0][-1], b[1], ", " + b[2] if b[2] != "" else ""])
	if left > 0:
		out.append("%d MORE" % left)
	return " · ".join(out)


## Would the jump key take this ship out of the fight now?
static func can_leave(s: Node, arena: Node) -> bool:
	if s.jump_charge > 0.0 or ShipSystems.can_jump_size(s) != "" or ShipSystems.held_by(s, arena) != "" or ShipSystems.stunned(s, "helm"):
		return false
	var g = arena.get("galaxy")
	return g == null or (g.has_method("emergency_allowed") and g.emergency_allowed(s) == "")


## SPACE is drawn bright: the line was said less than STAY ago, and the key works.
func key_bright(s: Node, arena: Node, t: float) -> bool:
	return s != null and s.ship_id == ship_id and _said_at >= 0.0 and t - _said_at < STAY and can_leave(s, arena)


## This seat's own "GUN 1 BROKEN" would only say the line again.
func covers(seat: String, t: float) -> bool:
	return "gun:" + seat in kinds and _hit_at >= 0.0 and t - _hit_at < TOGETHER + STAY


## The line that stands, or has just stood, names that kind.
func has_told(key: String, t: float) -> bool:
	return key in kinds and _hit_at >= 0.0 and t - _hit_at < TOGETHER + STAY


## Each frame at the helm. {} or {"say": text} for a new line, {"turn": [old, new]}
## when more of the same blow joins it, or when what broke has been torn off since.
## "sound": the part that is heard.
func step(s: Node, fight: bool, t: float) -> Dictionary:
	if s.ship_id != ship_id:
		ship_id = s.ship_id
		_forget()
		for i in s.types.size():
			if s.hp[i] <= 0.0:
				_down[i] = true
	if fight:
		_fought = t
	elif _fought >= 0.0 and t - _fought > CALM:
		_fought = -1.0
		_spent = false
		_said_at = -1.0
		_hit.clear()
	for i in s.types.size():
		if s.hp[i] > 0.0:
			_down.erase(i)
		elif not _down.has(i):
			_down[i] = true
			var key := key_of(s, i)
			if key == "" or s.ghost[i] and not s.part_gone(i) or _spent and t - _hit_at > TOGETHER:
				continue
			if _hit.is_empty():
				_hit_at = t
			if not _hit.has(key):
				_hit[key] = i
	if _hit.is_empty():
		return {}
	if not _spent:
		if _fought < 0.0:   # a rock, a dock: no fight
			if t - _hit_at > TOGETHER:
				_hit.clear()
			return {}
		if t - _hit_at < SOON:
			return {}
		_spent = true
		_said_at = t
		kinds = _hit.keys()
		line = words(s, kinds)
		kinds.sort_custom(func(a, b): return rank(a) < rank(b))
		return {"say": line, "sound": s.types[_hit[kinds[0]]]}
	if t - _hit_at > TOGETHER + STAY:
		_hit.clear()
		return {}
	var now := words(s, _hit.keys())
	kinds = _hit.keys()
	if now == line or now == "":
		return {}
	var old := line
	line = now
	return {"turn": [old, now]} if old != "" else {"say": now}


func _forget() -> void:
	line = ""
	kinds = []
	_down.clear()
	_hit.clear()
	_hit_at = -1.0
	_said_at = -1.0
	_spent = false
	_fought = -1.0


## Is this one of its lines? For its place at the top (TopPlates).
static func is_line(text: String) -> bool:
	for k in [" LOST", " BROKEN"]:
		if text.contains(k + ", ") or text.contains(k + " · ") or text.ends_with(k):
			return not text.begins_with("SHIP LOST") and not text.begins_with("YOUR ")
	return false

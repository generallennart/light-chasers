class_name NearEnd
## What ends a ship next, and how near that is (specs/ship-near-end.md, vision
## 24 Dec). A ship ends with its last cockpit, its last reactor, or when under
## 35 % of the whole is left (CombatShip._check_destroyed). One source for the row in the
## ship bar, the ring on the hull, the plate, and the words after death.

const PART_AT := 0.6      # the last cockpit or reactor: told from here down
const WHOLE_AT := 0.5     # the whole ship
const RED_AT := 0.3       # amber above, red with a sign from here down
const BAD := Color("ff4a2a")
const AGAIN := 0.1        # mended this far past a step, that step may be told again
const COVER := 1          # living parts more in the way that make a turn worth it


## {} while nothing is near, else {kind: "brain" | "heart" | "whole", part: its
## index (-1 for the whole), f: what is left 0..1, word: "COCKPIT"}.
static var _memo := {}
static var _memo_frame := -1

static func of(s: Node) -> Dictionary:
	var fr := Engine.get_process_frames()
	if fr != _memo_frame:
		_memo_frame = fr
		_memo = {}
	if s == null:
		return {}
	if not _memo.has(s):
		_memo[s] = look(s)
	return _memo[s]


static func look(s: Node) -> Dictionary:
	if s == null or not s.alive or s.get("_hulk") != null or s.design.get("base", false) or s.has_meta("tutorial_safe"):
		return {}
	var out := {}
	var near := INF   # 0 = the end, 1 = where it is first told
	for kind: String in ["brain", "heart"]:
		if kind == "brain" and FieldPost.is_post(s):
			continue
		var i := last_of(s, kind)
		if i < 0:
			continue
		var f: float = s.hp[i] / s.max_hp[i]
		if f <= PART_AT and f / PART_AT < near:
			near = f / PART_AT
			out = {"kind": kind, "part": i, "f": f, "word": word(s, kind)}
	var whole: float = s.rest_fraction()
	if whole <= WHOLE_AT and (whole - Hulk.HULL_LINE) / (WHOLE_AT - Hulk.HULL_LINE) < near:
		out = {"kind": "whole", "part": -1, "f": whole, "word": "SHIP"}
	return out


## The one working part of that kind, -1 with none or a second one: losing one of
## two ends nothing.
static func last_of(s: Node, kind: String) -> int:
	var found := -1
	for i in s.types.size():
		if s.ghost[i] or s.hp[i] <= 0.0 or not (s.types[i] in Defs.BRAINS if kind == "brain" else Defs.family(s.types[i]) == "reactor"):
			continue
		if found >= 0:
			return -1
		found = i
	return found


static func word(s: Node, kind: String) -> String:
	return Clarity.brain_word(s) if kind == "brain" else preload("res://scripts/clarity/supply_bars.gd").source_name(s).to_upper() if kind == "heart" else "SHIP"


static func red(e: Dictionary) -> bool:
	return e.f <= (RED_AT if e.kind != "whole" else 0.42)


static func colour(e: Dictionary) -> Color:
	return BAD if red(e) else Clarity.AMBER


## Never "0 %" while it stands.
static func share(e: Dictionary) -> String:
	return "%d %%" % maxi(1, roundi(100.0 * e.f))


## The plate. `turns`: turning that side away puts more of the ship in between.
static func line(e: Dictionary, turns: bool) -> String:
	if e.kind == "whole":
		return "SHIP %s: it breaks up at %d %%" % [share(e), roundi(100.0 * Hulk.HULL_LINE)]
	return "%s %s: lose it and the ship is lost%s" % [e.word, share(e), "\n" + TURN if turns else ""]


static func is_line(text: String) -> bool:
	return text.contains(": lose it and the ship is lost") or text.contains(": it breaks up at ")


## Does this line still say what is so?
static func holds(text: String, e: Dictionary) -> bool:
	return not e.is_empty() and text.begins_with(e.word + " ")


## After death, in the plate's own words.
static func ended(kind: String, name: String) -> String:
	return {"brain": "your %s was lost" % name, "heart": "your %s was lost" % name, "whole": "too little of the ship was left"}.get(kind, "")


## Host, as the ship ends: which of the three it was.
static func why(s: Node) -> String:
	if s.has_meta("heart_first") and s.count_alive("reactor") == 0:
		return "heart"   # its blast took the cockpit with it: the reactor was what ended the ship
	if not FieldPost.is_post(s) and s.count_brains() == 0:
		return "brain"
	return "heart" if s.count_alive("reactor") == 0 else "whole"


## Does another side of the ship stand better between part i and a shooter at
## `from` (world)? Counts living parts from the part outward.
static func turning_helps(s: Node, i: int, from: Vector3) -> bool:
	var d: Vector3 = (s.global_transform.affine_inverse() * from - s.cell_pos(i)).normalized()
	var now := cover(s, i, d)
	for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
		if side.dot(d) < 0.7 and cover(s, i, side) > now + COVER:
			return true
	return false


static func cover(s: Node, i: int, dir: Vector3) -> int:
	var seen := {}
	var p: Vector3 = s.cell_pos(i)
	for k in range(1, 60):
		var q: Vector3 = p + dir * s.CELL * 0.5 * k
		var j: int = s.cell_owner.get(Vector3i(roundi(q.x / s.CELL), roundi(q.y / s.CELL), roundi(q.z / s.CELL)), -1)
		if j >= 0 and j != i and not s.ghost[j] and s.hp[j] > 0.0:
			seen[j] = true
	return seen.size()


## The ring round that part: how full it is says how much is left. Red comes with
## a sign, so it reads without colour.
## The sign stands on the side `out` points to.
static func ring(ci: CanvasItem, p: Vector2, r: float, e: Dictionary, out := Vector2(1, -1)) -> void:
	var c := colour(e)
	ci.draw_arc(p, r, 0.0, TAU, 40, Color(0, 0, 0, 0.92), 10.0, true)
	ci.draw_arc(p, r, 0.0, TAU, 40, Color(1, 1, 1, 0.35), 2.0, true)
	ci.draw_arc(p, r, -PI / 2.0, -PI / 2.0 + TAU * clampf(e.f, 0.03, 1.0), 40, Color.WHITE, 8.0, true)   # a white edge: red on a red hull
	ci.draw_arc(p, r, -PI / 2.0, -PI / 2.0 + TAU * clampf(e.f, 0.03, 1.0), 40, c, 5.0, true)
	if red(e):
		mark(ci, p + out.normalized() * (r + 13.0), 10.0, c)


static func mark(ci: CanvasItem, p: Vector2, k: float, c: Color) -> void:
	var tri := PackedVector2Array([p + Vector2(0, -k), p + Vector2(k, k * 0.8), p + Vector2(-k, k * 0.8)])
	ci.draw_colored_polygon(tri, c)
	ci.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color.BLACK, 1.5)
	ci.draw_line(p + Vector2(0, -k * 0.35), p + Vector2(0, k * 0.25), Color.BLACK, 2.0)
	ci.draw_circle(p + Vector2(0, k * 0.55), 1.2, Color.BLACK)


# --- The sign beside a ship's name ---------------------------------------------------
# specs/whom-to-hit.md, vision 24 Dec: which ship is nearly lost, for everybody
# who sees it. No number, no part, nothing that moves.

const SIGN_R := 7.0
const SIGN_ROOM := 25.0   # what it takes before a name

static var signs := []    # guard: [ship id, own team, who drew it, baseline, middle], this frame
static var _signs_frame := -1


## From the red step on, and only a ship that stands in somebody's own sight: the
## caller has looked (Clarity.in_sight), an echo or a remembered place has none.
static func weak(s: Node) -> bool:
	if s == null or not s.alive or Cloak.on(s) or FieldPost.is_post(s):
		return false
	var e := of(s)
	return not e.is_empty() and red(e)


## Two halves of a ring, sprung apart. Your own team's is heavier. The words'
## baseline starts at `at`; they go SIGN_ROOM further right.
static func before(ci: CanvasItem, at: Vector2, fs: int, s: Node, own: bool, a := 1.0) -> void:
	var c := (at + Vector2(SIGN_R + 2.5, -fs * 0.35)).round()
	broken(ci, c, SIGN_R, own, a)
	if Engine.get_process_frames() != _signs_frame:
		_signs_frame = Engine.get_process_frames()
		signs = []
	signs.append([s.ship_id, own, ci.name, at, c])


const CRACK := -1.05   # radians: the way the crack runs
const GAP := 0.42      # radians left open on each side of it

static func broken(ci: CanvasItem, c: Vector2, r: float, own: bool, a := 1.0) -> void:
	var apart := Vector2.from_angle(CRACK + PI / 2.0) * r * 0.22
	var w := 4.5 if own else 3.0
	for ink: Array in [[Color(0, 0, 0, 0.85 * a), w + 2.5], [Color(SIGN_INK, a), w]]:
		for half in 2:
			var from := CRACK + PI * half + GAP
			ci.draw_arc(c + (apart if half == 0 else -apart), r, from, from + PI - 2.0 * GAP, 12, ink[0], ink[1], true)


const SIGN_INK := Color("ffd9cf")   # nearly white: the names are red or blue, and it holds in grey


const TURN := "turn that side away"

## This frame the plate stands and gives its order: no other plate gives one
## (vision, 24 Dec: one told the pilot to turn, the other to stand up).
static var ordering := false


# --- The plate's own clock ---------------------------------------------------------

var _ship := 0
var _kind := ""
var _step := 0      # 0 nothing told, 1 told at the first step, 2 at the red one


## The line to say now, "" for none. `quiet`: something ends the ship sooner; the
## line waits, and is said if it is still true then.
func tell(s: Node, shooter: Node, quiet: bool) -> String:
	var e := of(s)
	if s == null or s.ship_id != _ship:
		_ship = s.ship_id if s != null else 0
		_step = 0
	if e.is_empty():
		if _step > 0 and s.alive and _healed(s):
			_step = 0
		return ""
	if e.kind != _kind:
		_kind = e.kind
		_step = 0
	var step := 2 if red(e) else 1
	if quiet or step <= _step:
		return ""
	_step = step
	return line(e, shooter != null and e.part >= 0 and turning_helps(s, e.part, shooter.global_position))


## What stands on after it has been told, "" for nothing: with the share of now, and
## without the turn, which was true of that one shooter.
func standing(s: Node) -> String:
	var e := of(s)
	if _step == 0 or e.is_empty() or s.ship_id != _ship or e.kind != _kind:
		return ""
	return line(e, false)


func _healed(s: Node) -> bool:
	if _kind == "whole":
		return s.rest_fraction() > WHOLE_AT + AGAIN
	var i := last_of(s, _kind)
	return i < 0 or s.hp[i] / s.max_hp[i] > PART_AT + AGAIN

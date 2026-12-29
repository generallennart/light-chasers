class_name NearEnd
## What ends a ship next, and how near that is (specs/ship-near-end.md, vision
## 24 Dec). A ship ends with its last cockpit, its last reactor, or when under
## 35 % of the whole is left (CombatShip._check_destroyed). One source for the row in the
## ship bar, the ring on the hull, the plate, and the words after death.

const PART_AT := 0.6      # the last cockpit or reactor: told from here down
const EARLY_AT := 0.8     # ... and from here in a fight, to a seat with something to do about it (vision, 29 Dec)
const MEND_AT := 0.8       # from here one gunner leaves the gun for it (96 fights, 29 Dec: mending did not cost wins; not that it helps)
const FOOT_AT := 0.8       # ... and whoever is on foot in the fight already is led there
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


## What of() will say soon: the last cockpit or reactor between EARLY_AT and PART_AT.
static func early(s: Node) -> Dictionary:
	return look(s, EARLY_AT) if of(s).is_empty() else {}


static var early_ship := 0    # the early line stands on this screen: ring and row come with it
static var early_frame := -10

## What the ring on the hull and the row in the ship bar show: of(), and while the
## early line stands its part too, or nobody knows which side is "that side".
static func shown(s: Node) -> Dictionary:
	var e := of(s)
	return early(s) if e.is_empty() and s != null and s.ship_id == early_ship and Engine.get_process_frames() - early_frame <= 2 else e


static func look(s: Node, at := PART_AT) -> Dictionary:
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
		if f <= at and f / at < near:
			near = f / at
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
		if s.ghost[i] or s.hp[i] <= 0.0 or s.raising.has(i) and RefitYard.unmade(s, i) or not (s.types[i] in Defs.BRAINS if kind == "brain" else Defs.family(s.types[i]) == "reactor"):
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


## The plate. `order`: the one thing this seat can do about it, "" = none.
static func line(e: Dictionary, order := "") -> String:
	if e.kind == "whole":
		return "SHIP %s: it breaks up at %d %%" % [share(e), roundi(100.0 * Hulk.HULL_LINE)]
	return "%s %s: lose it and the ship is lost%s" % [e.word, share(e), "\n" + order if order != "" else ""]


## A friend mends it already: good to know, no alarm. White, no sign, no sound (vision, 29 Dec).
static func in_hand(text: String) -> bool:
	return is_line(text) and text.ends_with(MENDS)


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
const MEND := "stand up ({man}) and mend it"
const CUT := "no way to it from this room"   # shot off from it: said plainly, or she looks for the key (film, 29 Dec)
const MENDS := " MENDS IT"   # a friend stands at it: no order, but good to know

## What the person at `seat` of ship s can do about e now, "" = nothing. One gunner
## goes, the nearest, and nobody while a friend is on foot already; with two aboard
## only from PART_AT on (vision, 29 Dec). The same on every screen.
static func order_for(arena: Node, s: Node, me: int, seat: String, e: Dictionary, shooter: Node) -> String:
	if int(e.get("part", -1)) < 0 or seat == "":
		return ""
	if seat == "helm":
		if shooter != null and turning_helps(s, e.part, shooter.global_position):
			return TURN
		return _mender_name(arena, s, me, e.part)
	var said := _mender_name(arena, s, me, e.part)
	if said != "" or e.f > MEND_AT or e.f > PART_AT and people(arena, s).size() < 3:
		return said
	var who := goes(arena, s, e.part)
	if who == 0 and JobShare.hands(arena, s, 0).is_empty() and cut_off(s, seat, e.part):
		return CUT
	return MEND if who == me else ""


static var _cut := {}   # [ship, seat, part] -> [when, answer]

## The way inside from this seat to part i is shot away.
static func cut_off(s: Node, seat: String, i: int) -> bool:
	if seat == "" or i < 0 or not (seat in s.seats()):
		return false
	var key := [s.ship_id, seat, i]
	var t := Defs.game_time()
	var had: Array = _cut.get(key, [])
	if not had.is_empty() and absf(t - had[0]) < 0.5:
		return had[1]
	if _cut.size() > 40:
		_cut.clear()
	var cut: bool = not ShipInterior.severed_tiles(s).is_empty() \
		and not ShipInterior.reachable(s, ShipInterior.seat_tile(s, seat)).has(s.cells[i])
	_cut[key] = [t, cut]
	return cut


## No living reactor of this ship can be walked to from this seat.
static func no_battery_way(s: Node, seat: String) -> bool:
	var any := false
	for i in s.types.size():
		if s.hp[i] > 0.0 and not s.ghost[i] and Defs.MODULES.get(s.types[i], {}).has("power_out"):
			any = true
			if not cut_off(s, seat, i):
				return false
	return any


static var _mending := {}   # ship id -> the part, until it is whole again

## The last cockpit or reactor that somebody on foot should mend now, -1 = none:
## from FOOT_AT down, and until it is whole, so that nobody turns back at 61 %.
static func to_mend(s: Node) -> int:
	var i := int(_mending.get(s.ship_id, -1))
	if i >= 0 and i < s.types.size() and s.hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * ShipInterior.REPAIRED_FRAC:
		return i
	_mending.erase(s.ship_id)
	var e := look(s, FOOT_AT)
	if int(e.get("part", -1)) < 0 or e.kind == "whole":
		return -1
	_mending[s.ship_id] = e.part
	return e.part


## Living people of the ship's own team aboard, no machines.
static func people(arena: Node, s: Node) -> Array:
	return arena.crew.keys().filter(func(p): return not BotBoard.is_bot(arena, p) and arena.crew[p].team == s.team and float(arena.crew[p].get("dead", 0.0)) <= 0.0 \
		and (int(arena.crew[p].get("walk", 0)) == s.ship_id or int(arena.crew[p].get("walk", 0)) == 0 and int(arena.crew[p].get("ship", 0)) == s.ship_id))


## Who leaves the seat for part i: the nearest of the seated but the pilot. 0 =
## nobody (somebody is on foot, or no way there).
static func goes(arena: Node, s: Node, i: int) -> int:
	if not JobShare.hands(arena, s, 0).is_empty():
		return 0
	var best := 0
	var near := INF
	var cut: bool = not ShipInterior.severed_tiles(s).is_empty()
	for p in people(arena, s):
		var seat: String = arena.crew[p].get("seat", "")
		if seat in ["", "helm"]:
			continue
		var t: Vector3i = ShipInterior.seat_tile(s, seat)
		if cut and not ShipInterior.reachable(s, t).has(s.cells[i]):
			continue
		var d := ShipInterior.tile_center(t).distance_to(ShipInterior.tile_center(s.cells[i]))
		if d < near - 0.01 or absf(d - near) <= 0.01 and int(p) < best:
			near = d
			best = int(p)
	return best


static func _mender_name(arena: Node, s: Node, me: int, i: int) -> String:
	for p in people(arena, s):
		if p != me and int(arena.crew[p].get("walk", 0)) == s.ship_id and arena.crew[p].get("seat", "") == "" and arena.avatar_pos.has(p) \
				and s.hp[i] < s.max_hp[i] * ShipInterior.REPAIRED_FRAC and ShipInterior.in_reach(s, arena.avatar_pos[p][1], i):
			return str(Net.players.get(p, "A FRIEND")).to_upper() + MENDS
	return ""

## This frame the plate stands and gives its order: no other plate gives one
## (vision, 24 Dec: one told the pilot to turn, the other to stand up).
static var ordering := false


# --- The plate's own clock ---------------------------------------------------------

var _ship := 0
var _kind := ""
var _step := 0      # 0 nothing told, 1 told early, 2 at the first step, 3 at the red one


## The line to say now with its sound, "" for none. `quiet`: something ends the ship
## sooner; the line waits, and is said if it is still true then. An early one only
## stands (standing), without a sound.
func tell(s: Node, e: Dictionary, order: String, quiet: bool) -> String:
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
	var step := 3 if red(e) else 1 if e.kind != "whole" and e.f > PART_AT else 2
	if quiet or step <= _step:
		return ""
	_step = step
	return line(e, order) if step > 1 else ""


## What stands on after it has been told, "" for nothing: with the share of now, and
## the order only while it is true.
func standing(s: Node, e: Dictionary, order := "") -> String:
	if _step == 0 or e.is_empty() or s.ship_id != _ship or e.kind != _kind:
		return ""
	return line(e, order)


func _healed(s: Node) -> bool:
	if _kind == "whole":
		return s.rest_fraction() > WHOLE_AT + AGAIN
	var i := last_of(s, _kind)
	return i < 0 or s.hp[i] / s.max_hp[i] > (EARLY_AT if _step == 1 else PART_AT) + AGAIN

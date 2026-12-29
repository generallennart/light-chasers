class_name ShieldWords
## SHIELD HOLDS in the target window (vision, 29 Dec): your ship shoots at one side
## and that side's shield fills up again between the shots. A fact, never an order
## what to do instead. When it is so is weapons' (ShieldHolds: over the last 20 s
## more than half of the damage ended there). It stands where SHIELD DOWN stands.

const HOLDS := "SHIELD HOLDS: it refills faster than you shoot"
const EVERY := 0.25   # s between two looks
const QUIET := 8.0    # s without a hit of yours: you do not shoot, so it says nothing (longer than the slowest reload)

const OPEN := ["OPEN FROM THE LEFT", "OPEN FROM THE RIGHT", "OPEN FROM ABOVE", "OPEN FROM BELOW"]
const LOOK := 1.0     # s between two looks round the target
const FARTHEST := 90  # degrees round it: farther is no way anybody would guess from here
const STAYS := 15     # degrees another way must be shorter before the word changes

var said := ""        # guard
var open_said := ""   # guard: the second line, "" = no side is open, or you are there
var _open_is := -1
var _open_next := -INF
var _of := []
var _next := -INF


func of(mine: Node, t: Node, now := Defs.game_time()) -> String:
	var pair := [mine.ship_id, t.ship_id]
	if pair != _of or now >= _next or now < _next - EVERY:
		if pair != _of:
			said = ""
			open_said = ""
			_open_is = -1
			_open_next = -INF
		_of = pair
		_next = now + EVERY
		said = words(mine, t, now)
	if said == "":
		open_said = ""
		_open_is = -1
		_open_next = -INF
	elif now >= _open_next or now < _open_next - LOOK:
		_open_next = now + LOOK
		_open_is = open_way(mine, t, _open_is)
		open_said = OPEN[_open_is] if _open_is >= 0 else ""
	return said


## Which way round the target the marked part (or its middle) lies open, as the
## pilot steers: 0 left, 1 right, 2 above, 3 below; -1 = none, or open from here
## already. A fact, not a way to fly: no arrow, no mark in space (vision, 29 Dec).
static func open_way(mine: Node, t: Node, was := -1) -> int:
	var to: Vector3 = t.global_position
	if mine.target_id == t.ship_id and mine.target_module >= 0 and mine.target_module < t.cells.size():
		to = t.global_transform * t.cell_pos(mine.target_module)
	var arm: Vector3 = mine.global_position - t.global_position
	if arm.length() < 1.0 or ShieldHolds._open(t, mine.global_position, to):
		return -1
	var best := -1
	var least := FARTHEST + 1
	for w in 4:
		var way: Vector3 = [-mine.global_basis.x, mine.global_basis.x, mine.global_basis.y, -mine.global_basis.y][w]
		var axis: Vector3 = arm.cross(way)
		if axis.length() < 0.2 * arm.length():
			continue   # it lies straight above or below me: that way leads nowhere round it
		axis = axis.normalized()
		for deg in range(5, FARTHEST + 1, 5):
			# Room to both sides: a gap you only pass through is none.
			if [-7.0, 0.0, 7.0].all(func(m: float) -> bool: return ShieldHolds._open(t, t.global_position + arm.rotated(axis, deg_to_rad(deg + m)), to)):
				var far: int = deg - (STAYS if w == was else 0)
				if far < least:
					least = far
					best = w
				break
	return best


static func words(mine: Node, t: Node, now := Defs.game_time()) -> String:
	if t.team == mine.team or not t.alive or t.shield_max <= 0.0 or ShieldHolds.side(mine.ship_id, t) < 0:
		return ""
	return HOLDS if now - float(t.get_meta("shield_holds")[mine.ship_id].last) <= QUIET else ""

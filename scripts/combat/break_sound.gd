class_name BreakSound
extends RefCounted
## Every part that breaks is heard once, whatever broke it (specs/sound-break-plan.md).
## A shot rings it itself (_impact knows who fired); fire, ram, saw and blasts ring it here,
## when no shot has done so. On a ship you are not aboard only what can be seen from outside:
## a fire that eats a room deep inside gives nothing away (vision, 30 Dec).

const WAIT := 0.1          # s for a shot to claim it
const CLAIM := 0.5         # s: its message may also come first
const LARGE_GAP := 0.15    # s: one large burst per ship, what breaks with it is small
const SMALL := -4.0        # dB
const SMALL_CUT := 0.45    # s: a small one has no last breath
const MOST := 3            # of one ship in LARGE_GAP: more than that nobody can tell apart
const DIRS := [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]

static var _queue: Array = []   # [ship, part, since]
static var _claims := {}        # Vector2i(ship_id, part) -> game time a shot rang it
static var _own: Array = []     # [ship, type, game time, player] of the last one aboard your ship
static var _large := {}         # ship_id -> [parts since, game time of the first]


## A shot rings this break.
static func rang(s: Node, i: int) -> void:
	_claims[Vector2i(s.ship_id, i)] = Defs.game_time()


static func broke(s: Node, i: int) -> void:
	_queue.append([s, i, Defs.game_time()])


## The pilot's first broken system of a fight is to be as loud as news. Where it rang here a
## moment ago, that sound is raised instead of a second one beside it. -> was it.
static func raised(s: Node, type: String) -> bool:
	if _own.is_empty() or _own[0] != s or _own[1] != type or Defs.game_time() - float(_own[2]) > CLAIM or not is_instance_valid(_own[3]) or not _own[3].playing:
		return false
	Sfx.set_hull(_own[3], Sfx.level(Sfx.break_sound(type)), 0.0)
	return true


## Is this the large burst of its ship just now? The same answer for picture and sound, as
## often as you ask. A reactor always is.
static func large(s: Node, i: int) -> bool:
	return _place(s, i) == 0 or Defs.family(s.types[i]) == "reactor"


static func _place(s: Node, i: int) -> int:
	var now := Defs.game_time()
	var l: Array = _large.get(s.ship_id, [])
	if l.is_empty() or now - float(l[1]) > LARGE_GAP or now < float(l[1]):
		l = [[], now]
		_large[s.ship_id] = l
	if i not in l[0]:
		l[0].append(i)
	return (l[0] as Array).find(i)


static func step(arena: Node) -> void:
	var now := Defs.game_time()
	for k: Vector2i in _claims.keys():
		if absf(now - float(_claims[k])) > CLAIM:
			_claims.erase(k)
	for q: Array in _queue.duplicate():
		var s = q[0]
		if not is_instance_valid(s) or not s.alive or now < float(q[2]):   # its death says it all
			_queue.erase(q)
			continue
		if now - float(q[2]) < WAIT:
			continue
		_queue.erase(q)
		if _claims.has(Vector2i(s.ship_id, q[1])) or q[1] >= s.types.size():
			continue
		var at: Vector3 = s.to_global(s.cell_pos(q[1]))
		var inside: float = arena._inside_dist(s.ship_id, at)
		if inside < 0.0 and not (arena.in_view_system(arena.galaxy.ship_system(s) if arena.galaxy else -1) and seen(s, q[1])):
			continue
		if _place(s, q[1]) >= MOST:
			continue
		var p := Sfx.part_break(s.types[q[1]], at, arena._break_db(s, inside, false), inside >= 0.0, not large(s, q[1]))
		if inside >= 0.0 and p != null:
			_own = [s, s.types[q[1]], now, p]


## Does any side of this part look out into space? (Parts already lost let you look in.)
static func seen(s: Node, i: int) -> bool:
	var full := {}
	for k in s.types.size():
		if k != i and not s.part_gone(k):
			for x in s.sizes[k].x:
				for y in s.sizes[k].y:
					for z in s.sizes[k].z:
						full[s.cells[k] + Vector3i(x, y, z)] = true
	for x in s.sizes[i].x:
		for y in s.sizes[i].y:
			for z in s.sizes[i].z:
				for d: Vector3i in DIRS:
					var c: Vector3i = s.cells[i] + Vector3i(x, y, z) + d
					var own: bool = Rect2i(s.cells[i].x, s.cells[i].z, s.sizes[i].x, s.sizes[i].z).has_point(Vector2i(c.x, c.z)) and c.y >= s.cells[i].y and c.y < s.cells[i].y + s.sizes[i].y
					if not own and not full.has(c):
						return true
	return false

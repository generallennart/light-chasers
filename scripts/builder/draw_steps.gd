class_name DrawSteps
## One change to a drawing as data: what stood there before, what stands there
## now (specs/draw-together-plan.md, steps 1 and 2; not switched on yet).
## A drawing = [cells, auto skin, cells kept clear, doors, doors kept shut], the
## first five of ShipBuilder._state(). A step is the difference between two of
## them, so every tool makes one without knowing it, Fix and Paste too.
## Pure functions and two small tables, no scene: the builder and the test use
## the same code.

const LAYERS := 5
const CELLS := 0
const AUTO := 1
const CLEAR := 2
const DOORS := 3
const SHUT := 4


static func copy(d: Array) -> Array:
	return [d[0].duplicate(true), d[1].duplicate(), d[2].duplicate(), d[3].duplicate(), d[4].duplicate()]


## The step from a to b: per layer {key: [before, after]}, null = nothing there.
static func diff(a: Array, b: Array) -> Array:
	var out := []
	for i in LAYERS:
		var l := {}
		for k in a[i]:
			if not b[i].has(k) or b[i][k] != a[i][k]:
				l[k] = [_dup(a[i][k]), _dup(b[i].get(k))]
		for k in b[i]:
			if not a[i].has(k):
				l[k] = [null, _dup(b[i][k])]
		out.append(l)
	return out


static func _dup(v):
	return v.duplicate() if v is Array else v


static func is_empty(step: Array) -> bool:
	return step.all(func(l): return l.is_empty())


static func apply(d: Array, step: Array) -> void:
	for i in LAYERS:
		for k in step[i]:
			var to = step[i][k][1]
			if to == null:
				d[i].erase(k)
			else:
				d[i][k] = _dup(to)


static func invert(step: Array) -> Array:
	return step.map(func(l):
		var o := {}
		for k in l:
			o[k] = [l[k][1], l[k][0]]
		return o)


## Two steps of one person as one: a drag is taken back in one go.
static func merge(first: Array, then: Array) -> Array:
	var out := []
	for i in LAYERS:
		var l: Dictionary = first[i].duplicate(true)
		for k in then[i]:
			l[k] = [l[k][0] if l.has(k) else then[i][k][0], then[i][k][1]]
			if l[k][0] == l[k][1]:
				l.erase(k)
		out.append(l)
	return out


## What the person MEANT, for the other's drawing: parts and walls set by hand.
## Grey skin and the doors that lay themselves stay out: they are laid again
## where the step arrives, round whatever stands there by then.
static func meant(a: Array, b: Array) -> Array:
	var out := [{}, {}, {}, {}, {}]
	var step := diff(a, b)
	var keys: Dictionary = step[CELLS].duplicate()
	keys.merge(step[AUTO])
	for k in keys:
		var was = real(a, k)
		var now = real(b, k)
		if was != now:
			out[CELLS][k] = [_dup(was), _dup(now)]
	out[CLEAR] = step[CLEAR]
	out[SHUT] = step[SHUT]
	if out[CELLS].is_empty():   # a door set by hand; beside a new room they lay themselves
		for k in step[DOORS]:
			out[DOORS][k] = step[DOORS][k]
	return out


## The part a player set at p, or null (grey skin counts as free).
static func real(d: Array, p: Vector3i):
	return null if d[AUTO].has(p) else d[CELLS].get(p)


## Does a step still go in here? null = yes, else the anchor of the part in the
## way: what the step takes away must still stand, what it sets needs free cells.
static func in_the_way(d: Array, step: Array):
	var owner := {}
	for p in d[CELLS]:
		if not d[AUTO].has(p):
			for c in _covers(p, d[CELLS][p]):
				owner[c] = p
	for p in step[CELLS]:
		if step[CELLS][p][0] != real(d, p):
			return owner.get(p, p)
	for p in step[CELLS]:
		if step[CELLS][p][0] != null:
			for c in _covers(p, step[CELLS][p][0]):
				owner.erase(c)
	for p in step[CELLS]:
		if step[CELLS][p][1] != null:
			for c in _covers(p, step[CELLS][p][1]):
				if owner.has(c):
					return owner[c]
	return null


static func _covers(p: Vector3i, e: Array) -> Array:
	return DesignLib.covered([e[0], p.x, p.y, p.z, "", "", e[3]])


## Puts a meant step in: skin under new parts goes, the caller lays it again.
static func put(d: Array, step: Array) -> void:
	var skin := {}
	for p in d[AUTO]:
		for c in _covers(p, d[CELLS].get(p, ["hull", "", "", 0, false])):
			skin[c] = p
	for p in step[CELLS]:
		if step[CELLS][p][1] == null:
			if not d[AUTO].has(p):
				d[CELLS].erase(p)
	for p in step[CELLS]:
		var e = step[CELLS][p][1]
		if e == null:
			continue
		for c in _covers(p, e):
			if skin.has(c):
				d[CELLS].erase(skin[c])
				d[AUTO].erase(skin[c])
			d[CLEAR].erase(c)
		d[CELLS][p] = e.duplicate()
	for i in [CLEAR, SHUT]:
		for k in step[i]:
			if step[i][k][1] == null:
				d[i].erase(k)
			elif i == SHUT or real(d, k) == null:
				d[i][k] = step[i][k][1]
				if i == CLEAR and d[AUTO].has(k):
					d[CELLS].erase(k)
					d[AUTO].erase(k)
	for k in step[SHUT]:
		if step[SHUT][k][1] != null:
			d[DOORS].erase(k)
	for k in step[DOORS]:
		if step[DOORS][k][1] == null:
			d[DOORS].erase(k)
		else:
			d[DOORS][k] = step[DOORS][k][1]


## A store begun by two people at once must stay two rooms: a letter this step
## brought new, and that is taken by now, becomes the next free one.
static func own_rooms(d: Array, step: Array) -> Array:
	var taken := {}
	for p in d[CELLS]:
		if d[CELLS][p][0] == "cargo":
			taken[d[CELLS][p][1]] = true
	var to := {}
	for z in step[CELLS].values():
		if z[1] != null and z[1][0] == "cargo" and z.size() > 2 and taken.has(z[1][1]) and not to.has(z[1][1]):
			for i in range(1, 400):
				var free := "z" + str(i)
				if not taken.has(free):
					taken[free] = true
					to[z[1][1]] = free
					break
	if to.is_empty():
		return step
	var out := step.duplicate(true)
	for z in out[CELLS].values():
		if z[1] != null and z[1][0] == "cargo" and z.size() > 2:
			z[1][1] = to.get(z[1][1], z[1][1])
	return out


## Marks the stores a step begins (see own_rooms): before it leaves its maker.
static func mark_rooms(before: Array, step: Array) -> void:
	var known := {}
	for p in before[CELLS]:
		if before[CELLS][p][0] == "cargo":
			known[before[CELLS][p][1]] = true
	for z in step[CELLS].values():
		if z[1] != null and z[1][0] == "cargo" and not known.has(z[1][1]):
			z.append(true)


## A short number for the whole drawing: two that differ have drifted apart.
static func sum(d: Array) -> int:
	var rows := []
	for i in LAYERS:
		for k in d[i]:
			rows.append("%d %s %s" % [i, k, d[i][k]])
	rows.sort()
	return hash("\n".join(rows))


## THE OWNER'S TABLE: the one drawing that counts. Steps go in one after the
## other, so whoever comes first is first. settle lays skin and doors again.
class Table:
	var d: Array
	var seq := 0
	var settle: Callable   # func(d: Array) -> void, in place

	func _init(from: Array, lay: Callable) -> void:
		d = DrawSteps.copy(from)
		settle = lay

	## {ok, by, n, seq, step (exactly what changed), done (what to undo)} or
	## {ok = false, by, n, seq, way: the part in the way, part: its entry}.
	func take(by: int, n: int, step: Array) -> Dictionary:
		var way = DrawSteps.in_the_way(d, step)
		if way != null:
			return {"ok": false, "by": by, "n": n, "seq": seq, "way": way, "part": DrawSteps._dup(d[CELLS].get(way))}
		var was := DrawSteps.copy(d)
		DrawSteps.put(d, DrawSteps.own_rooms(d, step))
		settle.call(d)
		seq += 1
		return {"ok": true, "by": by, "n": n, "seq": seq, "step": DrawSteps.diff(was, d), "done": DrawSteps.meant(was, d), "sum": DrawSteps.sum(d)}


## EACH PLAYER'S DESK: the truth as far as it has arrived, and on top their own
## steps that are still on the way. So a click shows at once and never waits.
class Desk:
	var me: int
	var truth: Array
	var seq := 0
	var view: Array
	var waiting := []        # [n, step]
	var undo := []           # my steps, as the table took them
	var redo := []
	var _n := 0
	var _kind := {}          # n -> "undo" / "redo"
	var _act := {}           # n -> the action it belongs to: a drag is many steps and one undo
	var _undo_act := -1      # the action of the last entry in undo
	var settle: Callable
	var lost := false        # a step never came: ask for the whole drawing

	func _init(id: int, from: Array, at: int, lay: Callable) -> void:
		me = id
		truth = DrawSteps.copy(from)
		view = DrawSteps.copy(from)
		seq = at
		settle = lay

	## I changed my view: returns [n, step] to send, or [] if nothing was meant.
	func changed(was: Array, now: Array, kind := "", act := -1) -> Array:
		var step := DrawSteps.meant(was, now)
		if DrawSteps.is_empty(step):
			return []
		DrawSteps.mark_rooms(was, step)
		view = DrawSteps.copy(now)
		return _send(step, kind, act)

	func _send(step: Array, kind: String, act := -1) -> Array:
		_n += 1
		_act[_n] = act
		waiting.append([_n, step])
		_kind[_n] = kind
		if kind == "":
			redo.clear()
		return [_n, step]

	## My own last step back, never the other's. [n, step] to send, or [] when
	## there is none left; blocked collects the parts that stood in the way.
	func take_back(blocked: Array, again := false) -> Array:
		var from: Array = redo if again else undo
		while not from.is_empty():
			var step := DrawSteps.invert(from.pop_back())
			var way = DrawSteps.in_the_way(view, step)
			if way != null:
				blocked.append(way)
				continue
			DrawSteps.put(view, step)
			settle.call(view)
			return _send(step, "redo" if again else "undo")
		return []

	## An answer from the table, mine or another's. Returns the refused step's
	## answer when it was mine, else {}.
	func hear(r: Dictionary) -> Dictionary:
		var mine: bool = r.by == me
		if mine:
			waiting = waiting.filter(func(w): return w[0] != r.n)
		if r.ok:
			if r.seq != seq + 1:
				lost = true
				return {}
			seq = r.seq
			DrawSteps.apply(truth, r.step)
			lost = lost or DrawSteps.sum(truth) != r.sum
			if mine:
				var a: int = _act.get(r.n, -1)
				if _kind.get(r.n, "") == "undo":
					redo.append(r.done)
					_undo_act = -1
				elif a >= 0 and a == _undo_act and not undo.is_empty():
					undo.append(DrawSteps.merge(undo.pop_back(), r.done))
				else:
					undo.append(r.done)
					_undo_act = a
		if mine:
			_kind.erase(r.n)
			_act.erase(r.n)
		view = DrawSteps.copy(truth)
		for w in waiting:
			if DrawSteps.in_the_way(view, w[1]) == null:
				DrawSteps.put(view, w[1])
		if not waiting.is_empty():
			settle.call(view)
		return r if mine and not r.ok else {}

	## The whole drawing anew, after a lost step.
	func fresh(from: Array, at: int) -> void:
		lost = false
		seq = at
		truth = DrawSteps.copy(from)
		view = DrawSteps.copy(from)

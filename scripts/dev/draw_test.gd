extends Node
## Two people on one drawing (specs/draw-together-plan.md, steps 1 and 2):
##   --builder --draw-together-test [--draw-acts=1000]
## 1. Every change as a step: back and forth it is exact, for every tool.
## 2. Two people with a slow line draw on one ship: at the end both have the
##    owner's drawing, nothing stands in anything else, and each one's Undo took
##    back their own work only.

var b: Node
var rng := RandomNumberGenerator.new()
var fails := []
var _clean := 0
const TOOLS := ["hull", "armor", "laser", "laser_m", "cannon", "cannon_m", "pd", "reactor", "shield", "cargo", "thruster", "thruster_s", "medbay", "engineering", "o2", "bed", "wedge"]


func _ready() -> void:
	rng.seed = 11
	var acts := 1000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--draw-acts="):
			acts = int(a.trim_prefix("--draw-acts="))
	await get_tree().create_timer(1.0).timeout
	var t := Time.get_ticks_msec()
	var part := ""   # --draw-part=steps | two: side by side in two games
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--draw-part="):
			part = a.trim_prefix("--draw-part=")
	if part != "two":
		_quick()
		_steps(acts)
	print("DRAW: steps %d ms" % (Time.get_ticks_msec() - t))
	for k in 3 if part != "steps" else 0:
		t = Time.get_ticks_msec()
		_two(["Ranger", "Vanguard", "Wasp"][k], acts / 5)
		print("DRAW: two people %d ms" % (Time.get_ticks_msec() - t))
	for k in 8 if part != "steps" else 0:
		_two("Ranger", 8)
	if part != "steps" and _clean < 4:
		fails.append("only %d rounds were taken back whole: nothing is proved" % _clean)
	for f in fails.slice(0, 20):
		print("  DRAW: ", f)
	print("DRAW TOGETHER TEST %s" % ("PASS" if fails.is_empty() else "FAIL (%d)" % fails.size()))
	get_tree().quit(0 if fails.is_empty() else 1)


func _five() -> Array:
	return b._state().slice(0, 5)


func _show(d: Array) -> void:
	var c := DrawSteps.copy(d)
	b.cells = c[0]
	b._auto = c[1]
	b._suppressed = c[2]
	b.doors = c[3]
	b._door_off = c[4]
	b._rebuild_owner()


## Lays skin and doors again on a drawing, in place.
func _settle(d: Array) -> void:
	_show(d)
	b._reskin()
	var got := _five()
	for i in 5:
		d[i] = got[i]


## Anything one click can do, at a random place on or beside the ship.
func _act() -> String:
	var at: Vector3i = b._owner.keys()[rng.randi() % b._owner.size()]
	b.mirror = rng.randf() < 0.5
	b.mirror_fb = rng.randf() < 0.1
	b.layer = at.y
	var what := rng.randf()
	if what < 0.6:
		var tools: Array = TOOLS.filter(func(t): return Defs.MODULES.has(t))
		b._set_tool(tools[rng.randi() % tools.size()])
		b.rot = rng.randi() % 4
		b.seat = ["helm", "gun1", "gun2"][rng.randi() % 3]
		at += [Vector3i.ZERO, Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK, Vector3i.FORWARD][rng.randi() % 5]
		if rng.randf() < 0.1:
			at.y += 1
		b._place(at)
		return "place %s at %s" % [b.tool, at]
	if what < 0.9:
		b._remove(at)
		return "remove at %s" % at
	var spots: Array = b._layout().spots
	if spots.is_empty():
		return "nothing"
	var k: Vector4i = spots[rng.randi() % spots.size()]
	b._do_op({"op": "door", "k": k, "on": not b.doors.has(k)})
	return "door %s" % k


## No click makes you wait, also on a ship with a room nobody can reach, and the
## skin lies as it does when every corridor is tried.
func _quick() -> void:
	var worst := 0
	var hard := 0
	for ship in ["Vanguard", "Ranger", "Reclaimer"]:
		b._load(ship)
		for n in 60:
			_act()
			var was := _five()
			var sum := []
			for all in [true, false]:
				_show(was)
				b.dig_all = all
				var t := Time.get_ticks_usec()
				b._reskin()
				t = (Time.get_ticks_usec() - t) / 1000
				if all:
					hard += int(t > 300)
				else:
					worst = maxi(worst, t)
				sum.append(DrawSteps.sum(_five()))
			if sum[0] != sum[1]:
				fails.append("%s, act %d: the quick skin lies another way" % [ship, n])
	print("DRAW: slowest click %d ms, %d clicks took over 300 ms the old way" % [worst, hard])
	if worst > 250:
		fails.append("a click takes %d ms" % worst)
	if hard == 0:
		fails.append("no ship with a room nobody reaches came up: nothing is proved")


func _steps(acts: int) -> void:
	b._load("Vanguard")
	var first := _five()
	var done := []
	var empty := 0
	var other := 0
	for n in acts:
		var was := _five()
		var what := _act()
		var now := _five()
		var step := DrawSteps.diff(was, now)
		var got := DrawSteps.copy(was)
		DrawSteps.apply(got, step)
		if DrawSteps.sum(got) != DrawSteps.sum(now):
			fails.append("step %d (%s) forwards is another drawing" % [n, what])
		if DrawSteps.is_empty(step):
			empty += 1
		else:
			done.append(step)
		# What was meant, laid on the old drawing, gives the same parts.
		var meant := DrawSteps.copy(was)
		DrawSteps.put(meant, DrawSteps.meant(was, now))
		if _parts(meant) != _parts(now):
			fails.append("step %d (%s): what was meant gives other parts" % [n, what])
		_settle(meant)
		if DrawSteps.sum(meant) != DrawSteps.sum(now):
			other += 1
		_show(now)
	var d := _five()
	for i in range(done.size() - 1, -1, -1):
		DrawSteps.apply(d, DrawSteps.invert(done[i]))
	if DrawSteps.sum(d) != DrawSteps.sum(first):
		fails.append("%d steps and as many undos do not end where they began" % done.size())
	print("DRAW: %d actions, %d did nothing, %d laid skin or doors another way from what was meant" % [acts, empty, other])


## The parts set by hand, as text.
func _parts(d: Array) -> String:
	var out := []
	for p in d[0]:
		if not d[1].has(p):
			out.append("%s %s" % [p, d[0][p]])
	out.sort()
	return "\n".join(out)


func _two(ship: String, acts: int) -> void:
	b._load(ship)
	var from := _five()
	var table := DrawSteps.Table.new(from, _settle)
	var desks := {1: DrawSteps.Desk.new(1, from, 0, _settle), 2: DrawSteps.Desk.new(2, from, 0, _settle)}
	var up := {1: [], 2: []}      # on the way to the owner: [arrives, n, step]
	var down := {1: [], 2: []}    # answers on the way back
	var now := 0
	var refused := 0
	var undone := 0
	var told := 0
	var sent := {1: 0, 2: 0}
	var draw := true
	while draw or [up[1], up[2], down[1], down[2]].any(func(q): return not q.is_empty()):
		now += 1
		draw = now <= acts
		for who in [1, 2]:
			var desk: DrawSteps.Desk = desks[who]
			if draw and rng.randf() < 0.7:
				var out := []
				if rng.randf() < 0.15:
					var blocked := []
					out = desk.take_back(blocked, rng.randf() < 0.3)
					told += blocked.size()
					undone += int(not out.is_empty())
				else:
					_show(desk.view)
					var was := _five()
					_act()
					out = desk.changed(was, _five())
				if not out.is_empty():
					sent[who] += 1
					_post(up[who], now, out)
		for who in [1, 2]:
			while not up[who].is_empty() and up[who][0][0] <= now:
				var m: Array = up[who].pop_front()[1]
				var r := table.take(who, m[0], m[1])
				refused += int(not r.ok)
				for to in [1, 2]:
					if r.ok or to == who:
						_post(down[to], now, r)
		for who in [1, 2]:
			while not down[who].is_empty() and down[who][0][0] <= now:
				desks[who].hear(down[who].pop_front()[1])
			if desks[who].lost:
				fails.append("%s: player %d drifted from the owner's drawing at %d" % [ship, who, now])
				return
	for who in [1, 2]:
		if DrawSteps.sum(desks[who].view) != DrawSteps.sum(table.d):
			fails.append("%s: player %d ends with another drawing" % [ship, who])
		if not desks[who].waiting.is_empty():
			fails.append("%s: %d steps of player %d never got an answer" % [ship, desks[who].waiting.size(), who])
	var owner := {}
	for p in table.d[0]:
		for c in DrawSteps._covers(p, table.d[0][p]):
			if owner.has(c):
				fails.append("%s: %s and %s stand in each other at %s" % [ship, table.d[0][p][0], table.d[0][owner[c]][0], c])
			owner[c] = p
	# Both take back all they did: the ship is the one they began with, unless
	# something stood in the way of one of the undos.
	for who in [1, 2, 1, 2, 1, 2]:
		while true:
			var blocked := []
			var out: Array = desks[who].take_back(blocked)
			told += blocked.size()
			if out.is_empty():
				break
			var r := table.take(who, out[0], out[1])
			for to in [1, 2]:
				if r.ok or to == who:
					desks[to].hear(r)
			told += int(not r.ok)
	if told == 0:
		_clean += 1
		if _parts(table.d) != _parts(from):
			fails.append("%s: both took back everything, and it is another ship" % ship)
	print("DRAW: %s, %d and %d steps, %d undone, %d refused, %d undos had something in the way" % [ship, sent[1], sent[2], undone, refused, told])


## A line with 0 to 6 beats of delay that keeps its order.
func _post(line: Array, now: int, what) -> void:
	var at := now + rng.randi_range(0, 6)
	if not line.is_empty():
		at = maxi(at, line[-1][0])
	line.append([at, what])

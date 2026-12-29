extends "res://scripts/dev/draw_test.gd"
## Parts dragged with an empty hand (part_move.gd):
##   --builder --move-test [--moves=600] [--move-seed=3]
## After every drag the ship has the very same parts, only elsewhere; a refused
## one leaves it untouched, one Undo takes it back, the hand is empty again.

func _ready() -> void:
	var moves := 600
	rng.seed = 3
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--moves="):
			moves = int(a.trim_prefix("--moves="))
		elif a.begins_with("--move-seed="):
			rng.seed = int(a.trim_prefix("--move-seed="))
	await get_tree().create_timer(1.0).timeout
	var n := {"moved": 0, "copies": 0, "alone": 0, "back": 0, "refused": 0, "door off": 0}
	var worst := 0
	var slow := ""
	for i in moves:
		if i % 20 == 0:
			b._load(Designs.ORDER[rng.randi() % Designs.ORDER.size()])
			for k in 6:
				_act()
				b._rebuild()
		b._empty_hand()
		b.mirror = rng.randf() < 0.7
		b.mirror_fb = rng.randf() < 0.1
		var mine: Array = b._owner.keys().filter(func(q): return not b._auto.has(b._owner[q]) and not b.cells[b._owner[q]][0] in ["hull", "armor"])
		if mine.is_empty():
			continue
		var from: Vector3i = mine[rng.randi() % mine.size()]
		if rng.randf() < 0.3:   # a door taken out by hand beside it
			for k: Vector4i in b.doors.keys():
				if from in Doorways.cells_of(k):
					b._do_op({"op": "door", "k": k, "on": false})
					b._reskin()
					b._rebuild()
					n["door off"] += 1
					break
		var a: Vector3i = b._owner[from]
		var what: Array = b.cells[a].duplicate()
		var was := _five()
		var had := _bag()
		var hold := [b.tool, b.seat, b.facing, b.rot, b.mirror, b.mirror_fb]
		var undos: int = b._undo.size()
		var t := Time.get_ticks_msec()
		b.part_move.press(from, Vector2.ZERO)
		b.part_move.drag(Vector2(3, 3))
		if b.part_move.on():
			fails.append("%d: three pixels lift a part" % i)
		b.part_move.drag(Vector2(400, 0))
		if not b.part_move.on():
			fails.append("%d: %s does not come along" % [i, what[0]])
			continue
		var lift := Time.get_ticks_msec() - t
		var many: int = b.part_move._items.size()
		b._hover_ok = rng.randf() < 0.95
		b._hover = a + Vector3i(rng.randi_range(-6, 6), 0 if rng.randf() < 0.85 else rng.randi_range(-1, 1), rng.randi_range(-6, 6))
		var to: Vector3i = b._hover
		if rng.randf() < 0.05:
			b.part_move.back()
			b._hover_ok = false
		b.part_move.drop()
		t = Time.get_ticks_msec() - t
		if t > worst and b._owner.size() < 400:   # any click on a great base takes a second here
			worst = t
			slow = "%s of %s to %s, lift %d ms" % [what[0], b.design_name, to - a, lift]
		if b.part_move.on() or not b._hand_empty or hold != [b.tool, b.seat, b.facing, b.rot, b.mirror, b.mirror_fb]:
			fails.append("%d: the hand is not as it was before" % i)
		if _bag() != had:
			fails.append("%d: %s to %s: other parts than before" % [i, what[0], to - a])
		if str(b._status.text).begins_with("Moved"):
			n.moved += 1
			n["copies" if many > 1 else "alone"] += 1
			if b.cells.get(to, []) != what:
				fails.append("%d: %s stands there as %s" % [i, what, b.cells.get(to, [])])
			if b._undo.size() != mini(120, undos + 1):
				fails.append("%d: a move is %d steps" % [i, b._undo.size() - undos])
			for q in b._owner:   # nothing in anything else
				if not b.cells.has(b._owner[q]):
					fails.append("%d: a cell without its part" % i)
			if rng.randf() < 0.6:
				b._do_undo()
				if DrawSteps.sum(_five()) != DrawSteps.sum(was):
					fails.append("%d: Undo of moving %s is another ship" % [i, what[0]])
		else:
			n["refused" if b._hover_ok else "back"] += 1
			if DrawSteps.sum(_five()) != DrawSteps.sum(was) or b._undo.size() != undos:
				fails.append("%d: %s put back, but the ship is another" % [i, what[0]])
	for ship in ["Lighthouse", "Citadel"]:
		b._load(ship)
		var big: Array = b.cells.keys().filter(func(q): return Defs.family(b.cells[q][0]) == "shield")
		var e: Array = b.cells[big[0]]
		for k in 2:
			b._do_op({"op": "remove", "at": big[0]} if k == 0 else {"op": "place", "at": big[0], "e": e})
			var t0 := Time.get_ticks_msec()
			b._reskin()
			var t1 := Time.get_ticks_msec()
			b._rebuild()
			print("MOVE: %s, %s a shield: skin %d ms, picture %d ms" % [ship, ["without", "with"][k], t1 - t0, Time.get_ticks_msec() - t1])
	print("MOVE: ", n, ", slowest %d ms (%s)" % [worst, slow])
	for k in n:
		if n[k] == 0:
			fails.append("never came up: %s" % k)
	if worst > 800:
		fails.append("a drag takes %d ms" % worst)
	for f in fails.slice(0, 20):
		print("  MOVE: ", f)
	print("MOVE TEST %s" % ("PASS" if fails.is_empty() else "FAIL (%d)" % fails.size()))
	get_tree().quit(0 if fails.is_empty() else 1)


## Every part that is no grey skin and no corridor of its own making, counted.
func _bag() -> Dictionary:
	var out := {}
	for a in b.cells:
		if not b._auto.has(a):
			var k := str(b.cells[a])
			out[k] = int(out.get(k, 0)) + 1
	return out

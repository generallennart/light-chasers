extends "res://scripts/dev/draw_test.gd"
## A Fix button never leaves a fault that was not there (cold run of 29 Dec):
##   --builder --fix-test [--fix-ships=300] [--fix-seed=5]
## Our ships are changed at random, then every Fix on offer is pressed, each on
## the same drawing. Red and orange lines may only become fewer; one Undo takes
## the whole Fix back.


func _ready() -> void:
	var ships := 300
	rng.seed = 5
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fix-ships="):
			ships = int(a.trim_prefix("--fix-ships="))
		elif a.begins_with("--fix-seed="):
			rng.seed = int(a.trim_prefix("--fix-seed="))
	await get_tree().create_timer(1.0).timeout
	var names: Array = Designs.ORDER
	var tried := {}
	if "--part-draw" in OS.get_cmdline_user_args():
		for t in Defs.MODULES:
			var m: Dictionary = Defs.MODULES[t]
			if not DesignLib.is_later(t):
				print("PD ", t, " draw=", DesignLib.power_draw(t), " cp=", m.get("cp", 0))
		get_tree().quit()
		return
	var bad := {}
	var refused := {}
	for n in ships:
		var ship: String = names[rng.randi() % names.size()]
		b._load(ship)
		for k in rng.randi_range(1, 14):
			_act()
		if n % 2 == 0:   # one thruster left, or no hatch: the Fixes a beginner meets
			var ways: Array = b.cells.keys().filter(func(q): return Defs.family(b.cells[q][0]) in (["hatch"] if n % 8 == 0 else ["thruster", "booster"]))
			for q in ways.slice(0 if n % 8 == 0 else 1):
				if b.cells.has(q):
					b._remove(q)
		b._reskin()
		b._refresh_info_now()
		var was := _five()
		var before := _faults()
		for i in b._issues.size():
			_show(was)
			b._refresh_info_now()
			var it: Dictionary = b._issues[i]
			if it.fix.is_empty():
				continue
			tried[it.tag] = int(tried.get(it.tag, 0)) + 1
			var depth: int = b._undo.size()
			b._fix_issue(i)
			if "Nothing changed" in b._status.text:
				refused[b._status.text] = int(refused.get(b._status.text, 0)) + 1
				if DrawSteps.sum(_five()) != DrawSteps.sum(was) or b._undo.size() != depth:
					fails.append("%s #%d: a refused Fix of %s changed the ship" % [ship, n, it.tag])
				continue
			var after := _faults()
			for t in after:
				if after[t] > int(before.get(t, 0)):
					var key := "%s -> %s" % [it.tag, t]
					bad[key] = int(bad.get(key, 0)) + 1
					fails.append("%s #%d: Fix of %s brings %s" % [ship, n, it.tag, t])
			b._do_undo()
			if DrawSteps.sum(_five()) != DrawSteps.sum(was):
				fails.append("%s #%d: one Undo does not take the Fix of %s back" % [ship, n, it.tag])
	print("FIX: pressed ", tried)
	print("FIX: new faults ", bad)
	print("FIX: refused ", refused)
	for f in fails.slice(0, 25):
		print("  FIX: ", f)
	if tried.size() < 3:
		fails.append("only %d kinds of Fix came up: nothing is proved" % tried.size())
	print("FIX TEST %s" % ("PASS" if fails.is_empty() else "FAIL (%d)" % fails.size()))
	get_tree().quit(0 if fails.is_empty() else 1)


## Red and orange lines by name, counted; advice is left out.
func _faults() -> Dictionary:
	var out := {}
	for it in DesignLib.check(b._design()).issues:
		if it.sev != DesignLib.ADVICE:
			out[it.tag] = int(out.get(it.tag, 0)) + maxi(1, it.cells.size())
	return out

extends Node
## Changing a docked ship (specs/refit-at-dock-plan.md, step 1).
##   --refit-test=time   how long everything stands still when a ship is put in
##                       place of another of the same drawing (host, real time)
##   --refit-test=same   fit nothing: every value of a used ship is the same after it
##                       (run it with --seed=3: on a random map a star can stand where its ships are put)

var arena: Node


func _ready() -> void:
	await get_tree().create_timer(4.0).timeout
	if "--refit-test=same" in OS.get_cmdline_user_args():
		await _same()
		return
	for n in ["Sparrow", "Ranger", "Vanguard", "Citadel"]:
		await _time(n)
	get_tree().quit()


func _time(n: String) -> void:
	var data := DesignLib.get_design(n)
	var ms := []
	for k in 5:
		var base := []
		for i in 6:
			var b := Time.get_ticks_usec()
			await get_tree().process_frame
			base.append((Time.get_ticks_usec() - b) / 1000.0)
		base.sort()
		var t0 := Time.get_ticks_usec()
		var id: int = arena.spawn_design(0, n, Vector3(600 + 200 * k, 900, 0), 0.0, 0, data, 0)
		var made := (Time.get_ticks_usec() - t0) / 1000.0
		var frames := []
		for i in 4:
			var b := Time.get_ticks_usec()
			await get_tree().process_frame
			frames.append(snappedf((Time.get_ticks_usec() - b) / 1000.0, 0.1))
		t0 = Time.get_ticks_usec()
		var sw := Time.get_ticks_usec()
		Refit.swap(arena, id, arena.ships[id].design.duplicate(true))
		print("REFIT SWAP %s: %.1f ms" % [n, (Time.get_ticks_usec() - sw) / 1000.0])
		t0 = Time.get_ticks_usec()
		arena.ships[id].free()
		ms.append([snappedf(made, 0.1), frames, snappedf(base[3], 0.1), snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)])
	print("REFIT TIME %s %d parts: [made, next frames, a usual frame, taken away] %s" % [n, data.cells.size(), ms])


const FAR := 20000.0   # up there nobody of the running match shoots at them
var _bad := []


func _vars(s: Node) -> Dictionary:
	var out := {}
	for p in s.get_script().get_script_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p.name] = s.get(p.name)
	return out


func _same() -> void:
	var named := {}
	for list: Array in [Refit.DRAWN, Refit.OWN, Refit.EACH_PART, Refit.PART_KEYS, Refit.ONE_PART, Refit.EACH_SHIELD, Refit.TILES, Refit.SAME]:
		for v: String in list:
			if named.has(v):
				_bad.append("%s is named twice in refit.gd" % v)
			named[v] = true
	var probe: Node = arena.ships.values()[0]
	for v: String in _vars(probe):
		if not named.erase(v):
			_bad.append("CombatShip.%s: say in refit.gd how it goes over" % v)
	for v: String in named:
		_bad.append("refit.gd names %s, no such variable" % v)
	for n in ["Ranger", "Vanguard", "Citadel"]:
		await _used(n)
	_odd()
	await _changed()
	for b in _bad:
		print("  REFIT: ", b)
	print("REFIT SAME %s" % ("PASS" if _bad.is_empty() else "FAIL"))
	get_tree().quit(0 if _bad.is_empty() else 1)


## A ship with a life behind it, then nothing is fitted to it.
func _used(n: String) -> void:
	var id: int = arena.spawn_design(0, n, Vector3(900, FAR + 400 * ["Ranger", "Vanguard", "Citadel"].find(n), 300), 0.7, 0, DesignLib.get_design(n), 0)
	await get_tree().create_timer(1.0).timeout
	var s: Node = arena.ships[id]
	for i in s.types.size():
		if i % 5 == 1:
			s.set_module_hp(i, s.max_hp[i] * 0.4)
		if s.store[i] > 1.0:
			s.store[i] -= 1.0 + i % 2
	s.damage_module(s.seat_of.find("gun1"), 9999.0, 0.0, arena)   # broken, then torn off
	s.damage_module(s.seat_of.find("gun1"), 9999.0, 0.0, arena)
	var tiles: Array = s.cell_owner.keys()
	s.fires[tiles[2]] = 0.6
	s.breaches[tiles[7]] = 0.5
	s.set_meta("dense", 7)
	s.set_meta("tutorial_safe", true)   # a gun torn off can take its magazine and the ship along
	await get_tree().create_timer(1.0).timeout
	var before := _vars(s).duplicate(true)
	var metas := {}
	for m in s.get_meta_list():
		if not s.get_meta(m) is Object and not String(m) in Refit.MEMOS:
			metas[String(m)] = str(s.get_meta(m))
	var xf: Transform3D = s.transform
	var fresh: Node = Refit.swap(arena, id, s.design.duplicate(true))
	if fresh == s or arena.ships.get(id) != fresh or s.is_inside_tree():
		_bad.append("%s: no new ship in its place (%s)" % [n, fresh.name])
	if not fresh.transform.is_equal_approx(xf):
		_bad.append("%s stands elsewhere" % n)
	var after := _vars(fresh)
	for v: String in before:
		if not v in Refit.OWN and var_to_str(before[v]) != var_to_str(after[v]):
			_bad.append("%s.%s was %s, is %s" % [n, v, str(before[v]).left(150), str(after[v]).left(150)])
	for m: String in metas:
		if str(fresh.get_meta(m, null)) != metas[m]:
			_bad.append("%s meta %s was %s, is %s" % [n, m, metas[m].left(100), str(fresh.get_meta(m, null)).left(100)])
	print("REFIT %s: %d values, %d metas compared" % [n, before.size() - Refit.OWN.size(), metas.size()])
	await get_tree().create_timer(3.0).timeout   # it lives on without an error
	if not arena.ships.has(id) or arena.ships[id].interior.get_parent() != fresh:
		_bad.append("%s is gone or without its inside three seconds later" % n)


## Every value that goes over set to something it never is by itself: what
## stands at its beginning cannot show that it was forgotten.
func _odd() -> void:
	var id: int = arena.spawn_design(0, "Citadel", Vector3(-900, FAR, 300), 0.7, 0, DesignLib.get_design("Citadel"), 0)
	var s: Node = arena.ships[id]
	var tiles: Array = s.cell_owner.keys()
	# A door is only what the drawing has: every one stays, one of them broken, locked, half pried.
	var doors_as := func(v: String) -> Dictionary:
		var some: Array = s.door_set.keys().filter(func(k): return s.doors.has(k))
		return s.doors.merged({some[0]: 2, some[1]: 0}, true) if v == "doors" else {some[2]: true}
	var set_to := {}
	var fresh_vars := _vars(s).duplicate(true)
	for list: Array in [Refit.EACH_PART, Refit.PART_KEYS, Refit.ONE_PART, Refit.EACH_SHIELD, Refit.TILES, Refit.SAME]:
		for v: String in list:
			if v in ["ghost", "alive", "hacks", "team"]:
				continue
			var now = s.get(v)
			if list == Refit.PART_KEYS:
				now = {4: 0.5, 9: 0.25}
			elif list == Refit.TILES:
				now = {tiles[3]: 5} if v == "sealed" else (doors_as.call(v) if "door" in v else {tiles[3]: 0.5})
			elif list == Refit.EACH_PART and now.is_empty():
				now.resize(s.types.size())
			if now is PackedFloat32Array or now is PackedInt32Array or now is PackedByteArray:
				if v == "pods_out" or v == "saws" or now.is_empty():
					now = type_convert([5, 7], typeof(now))
				else:
					for i in now.size():
						now[i] += 1 + i % 3
			elif now is PackedStringArray:
				now = PackedStringArray(["odd"])
			elif now is bool:
				now = not now
			elif now is int or now is float:
				now = 3.0 if now is float and not is_finite(now) else now + 3   # "never" is -INF
			elif now is Vector3:
				now += Vector3(0.1, 0.2, 0.3)
			elif now is Quaternion:
				now = Quaternion(Vector3.UP, 0.4)
			elif now is String:
				now = "odd"
			elif now is Array and now.is_empty():
				now = [1, 2]
			elif now is Dictionary and now.is_empty():
				now = {"odd": 1}
			set_to[v] = now
	for v: String in set_to:
		s.set(v, set_to[v])
	var before := _vars(s).duplicate(true)
	for v: String in set_to:
		if var_to_str(before[v]) == var_to_str(fresh_vars[v]):
			_bad.append("odd: %s stayed as it was, nothing is proved" % v)
	var after := _vars(Refit.swap(arena, id, s.design.duplicate(true)))
	for v: String in before:
		if not v in Refit.OWN and var_to_str(before[v]) != var_to_str(after[v]):
			_bad.append("odd %s was %s, is %s" % [v, str(before[v]).left(120), str(after[v]).left(120)])
	print("REFIT odd values: %d set" % set_to.size())
	arena.ships[id].free()


## A changed room: the parts that stay keep what they had, on new numbers.
func _changed() -> void:
	var d := DesignLib.get_design("Vanguard").duplicate(true)
	var id: int = arena.spawn_design(0, "Vanguard", Vector3(-900, FAR + 200, 300), 0.7, 0, d, 0)
	await get_tree().create_timer(1.0).timeout
	var s: Node = arena.ships[id]
	var bay: int = s.types.find("medbay")
	var was := {}
	for i in s.types.size():
		if i % 3 == 0:
			s.set_module_hp(i, s.max_hp[i] * 0.5)
		s.store[i] *= 0.5
		was[s.cells[i]] = [s.types[i], s.hp[i], s.store[i]]
	s.boost_cd = {bay: 1.0, s.types.size() - 1: 2.0}
	var last: Vector3i = s.cells[s.types.size() - 1]
	s.fires[s.cells[bay]] = 0.5
	var next: Dictionary = s.design.duplicate(true)
	next.cells.remove_at(bay)   # every later part gets another number
	var n: Node = Refit.swap(arena, id, next)
	if n.types.size() != s.types.size() - 1 or "medbay" in n.types:
		_bad.append("changed: %d parts after %d" % [n.types.size(), s.types.size()])
	for i in n.types.size():
		if was.get(n.cells[i]) != [n.types[i], n.hp[i], n.store[i]]:
			_bad.append("changed: %s was %s, is %s" % [n.types[i], was.get(n.cells[i]), [n.hp[i], n.store[i]]])
	if n.boost_cd != {n.cells.find(last): 2.0} or not n.fires.is_empty():
		_bad.append("changed: what hung on the room that went is still there (%s, %s)" % [n.boost_cd, n.fires])
	print("REFIT changed: %d parts compared" % n.types.size())
	# Cold run at the dock: every room new, nothing built yet. No wreck, no alarm.
	var id2: int = arena.spawn_design(0, "Dart", Vector3(-900, FAR + 700, 300), 0.0, 0, DesignLib.get_design("Dart").duplicate(true), 0)
	await get_tree().create_timer(1.0).timeout
	var plan: Dictionary = DesignLib.get_design("Ranger").duplicate(true)
	for c in plan.cells:
		while c.size() < 8:
			c.append(false)
		c[7] = true
	var m: Node = Refit.swap(arena, id2, plan)
	var say := func(when: String) -> void:
		m._check_destroyed(arena)
		var e: Dictionary = preload("res://scripts/clarity/near_end.gd").look(m)
		print("REFIT %s: alive %s, stands %.2f, alarm %s" % [when, m.alive, m.rest_fraction(), e])
		if not m.alive or e.get("kind", "") == "whole":
			_bad.append("a ship under work, %s: alive %s, alarm %s" % [when, m.alive, e])
	say.call("nothing built")
	var hull: int = Array(m.types).find("armor")
	m.set_module_hp(hull, m.max_hp[hull])
	m.hit_module(arena, hull, 5.0) if m.has_method("hit_module") else m.set_module_hp(hull, m.max_hp[hull] * 0.6)
	say.call("one plate, hit")
	var small: Array = range(m.types.size()).filter(func(i): return m.types[i] in ["cargo", "hull"]).slice(0, 2)
	for i in small:
		m.set_module_hp(i, m.max_hp[i])
	m.set_module_hp(small[0], 0.0)   # QA: two rooms stand, a shell, one is lost
	say.call("one of three rooms shot away")
	var big := 0.0                   # but it is weaker than a whole ship
	for i in m.types.size():
		if not m.types[i] in Defs.BRAINS and Defs.family(m.types[i]) != "reactor" and big < 0.4 * Array(m.max_hp).reduce(func(a, b): return a + b, 0.0):
			big += m.max_hp[i]
			m.set_module_hp(i, 0.0 if m.ghost[i] == 0 else 1.0)
			m.set_module_hp(i, 0.0)
	print("REFIT 40 %% of the finished ship shot away: stands %.2f" % m.rest_fraction())
	if m.rest_fraction() >= 0.35:
		_bad.append("a ship under work takes 40 %% of the finished ship and stands at %.2f" % m.rest_fraction())
	for i in m.types.size():
		m.set_module_hp(i, m.max_hp[i])
	# QA, 29 Dec: few rooms stand and the yard waits, so enough hits must end it.
	var few: Node = Refit.swap(arena, arena.spawn_design(0, "Dart", Vector3(900, FAR + 700, 300), 0.0, 0, DesignLib.get_design("Dart").duplicate(true), 0), plan)
	few._check_destroyed(arena)
	var cells: Array = range(few.types.size()).filter(func(i): return few.types[i] == "hull").slice(0, 4)
	for i in cells:
		few.set_module_hp(i, few.max_hp[i])
	var seen := []
	for i in cells:
		few.set_module_hp(i, 0.0)
		few._check_destroyed(arena)
		seen.append("%s %.2f" % ["lives" if few.alive else "ends", few.rest_fraction()])
	print("REFIT four rooms stand, one after another shot away: %s" % [seen])
	if seen.map(func(q): return q.get_slice(" ", 0)) != ["lives", "lives", "lives", "ends"]:
		_bad.append("four rooms stand, shot away one by one: %s" % [seen])
	say.call("done")
	var hulk: Dictionary = DesignLib.get_design("Redoubt").duplicate(true)   # abandoned, most of it only planned
	for i in range(1, hulk.cells.size()):
		hulk.cells[i][7] = true
	var left: Node = arena.ships[arena.spawn_design(0, "Redoubt", Vector3(900, FAR + 1100, 300), 0.0, 0, hulk, 0)]
	for i in 3:
		left.set_module_hp(i, left.max_hp[i])
	print("REFIT what is left of a Redoubt is a %s" % left.display_name())
	if left.display_name() != "Frigate Redoubt":
		_bad.append("a Redoubt with one room is a %s" % left.display_name())
	for i in m.types.size():   # and once it stands, a lost cockpit ends it as ever
		if m.types[i] in Defs.BRAINS:
			m.set_module_hp(i, 0.0)
	m._check_destroyed(arena)
	if m.alive:
		_bad.append("a finished ship lives on without its cockpit")
	await get_tree().create_timer(3.0).timeout

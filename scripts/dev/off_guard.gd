extends Node
## A part that an ion or EMP hit switched off says OFF and for how long, on the
## ship bar, the gun bar and the target, and stops saying it when it is back
## (vision, 23 Dec). Needs a display (xvfb):
##   --offline --scenario=1 --test-mode --no-loading --my-ship=Vanguard --enemy-ship=Vanguard --off-guard[=DIR]
## Pilot and gunner, three window sizes, near and far; every label is measured.

const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080)]

var arena: Node
var dir := ""
var _n := {"sign": 0, "name": 0, "big": 0, "plate": 0}


func _ready() -> void:
	await get_tree().create_timer(3.0).timeout
	var ctl: Node = arena.controller
	var pid := multiplayer.get_unique_id()
	var me: Node = arena.ships.get(int(arena.crew[pid].ship))
	var foe: Node = arena.ships.get(arena._nearest_enemy(me.team, me.global_position))
	me.target_id = foe.ship_id
	for s in [me, foe]:
		s.set_meta("tutorial_safe", true)
	for seat in ["helm", "gun1", "control"]:
		arena.request_seat(me.ship_id, seat)
		await get_tree().create_timer(0.4).timeout
		if str(arena.crew[pid].seat) != seat:
			return _end("could not sit at %s" % seat)
		for size: Vector2i in SIZES:
			get_window().size = size
			for gap: float in [150.0, 700.0]:
				foe.global_position = me.global_position - me.global_basis.z * gap
				me.velocity = Vector3.ZERO
				foe.velocity = Vector3.ZERO
				for s in [me, foe]:
					for i in s.types.size():
						s.ion_t[i] = 0.0
						s.ion_free[i] = 0.0   # else it holds out against the next EMP (Defs.ION_REST)
						if s.hp[i] > 0.0:
							s.hp[i] = s.max_hp[i]
						elif not s.ghost[i]:
							s.set_module_hp(i, s.max_hp[i])   # a stray shot broke it: no guns, no words about them
					s.stun = {}
				me.target_module = _part_of(foe, "gun1") if gap < 200.0 else -1
				await _frames(3)
				if ctl._volley_bar.head_now.contains("OFF") or not view_marks(ctl).is_empty():
					return _end("%s: says OFF with everything running" % seat)
				_hit("emp" if seat != "control" else "stunner", me, _part_of(me, seat))
				if seat == "helm":   # a big ship's nose guns stand far from its bridge: each gets its own
					for g in ControlLinks.guns_at(me, seat):
						if me.hp[g] > 0.0 and ShipSystems.off_secs(me, g) == 0:
							_hit("emp", me, g)
				_hit("emp", foe, _part_of(foe, "gun1"))
				await _frames(3)
				ctl.ship_bar._clock = 0.0   # it looks every so many seconds, a fast machine draws 4 frames before that
				await _frames(2)
				var bad := _check(ctl, me, foe, seat, pid)
				if dir != "":
					get_viewport().get_texture().get_image().save_png("%s/%s_%d_%d.png" % [dir, seat, size.x, gap])
				if bad != "":
					return _end("%s, %d x %d, %d m: %s" % [seat, size.x, size.y, gap, bad])
	# The name of scrap beside your target keeps off its bracket and its name.
	var tag: Label3D = load("res://scripts/economy/econ_view.gd").wreck_tag(5.0)
	tag.text = "SCRAP  Frigate Citadel"
	tag.pixel_size = 0.0006
	tag.fixed_size = true
	tag.no_depth_test = true
	tag.position = Vector3.ZERO
	tag.set_script(preload("res://scripts/combat/scrap_tag.gd"))
	tag.arena = arena
	tag.hull = AABB(Vector3(-6, -3, -9), Vector3(12, 6, 18))
	var wreck := Node3D.new()
	arena._fx_root.add_child(wreck)
	wreck.add_child(tag)
	for k in 40:   # the stunner of the last seat still holds you: no seat until then
		arena.request_seat(me.ship_id, "helm")
		await get_tree().create_timer(0.4).timeout
		if str(arena.crew[pid].seat) == "helm":
			break
	if str(arena.crew[pid].seat) != "helm":
		return _end("could not sit at the helm for the names of scrap")
	var shown := 0
	for size: Vector2i in SIZES:
		get_window().size = size
		for off: Vector3 in [Vector3.ZERO, Vector3(0, 12, 0), Vector3(0, -12, 0), Vector3(25, 0, 0), Vector3(-60, 20, 0)]:
			foe.global_position = me.global_position - me.global_basis.z * 200.0
			foe.velocity = Vector3.ZERO
			me.velocity = Vector3.ZERO
			wreck.global_position = foe.global_position + me.global_basis * off
			await get_tree().create_timer(0.5).timeout   # it fades from place to place
			if not tag.drawn.has_area():
				continue
			shown += 1
			var name_at := Clarity.target_label_rect if Clarity.target_label_on() else Rect2()   # an old one is not on the screen
			if tag.drawn.intersects(Clarity.target_bracket) or tag.drawn.intersects(name_at) or Clarity.under_hud(tag.drawn):
				return _end("SCRAP at %s lies on the target %s, its name %s or a panel" % [tag.drawn, Clarity.target_bracket, name_at])
			if tag.drawn.intersects(tag.body):
				return _end("SCRAP at %s lies on its own wreck %s" % [tag.drawn, tag.body])
		if dir != "":
			get_viewport().get_texture().get_image().save_png("%s/scrap_%d.png" % [dir, size.x])
	# Five wrecks in one heap: one name with a count. Side by side: names that keep apart.
	var heap: Array = [tag]
	for k in 4:
		var t2: Label3D = tag.duplicate(0)
		t2.set_script(preload("res://scripts/combat/scrap_tag.gd"))
		t2.arena = arena
		t2.hull = tag.hull
		t2.text = "SCRAP  Corvette Ranger"
		var w2 := Node3D.new()
		arena._fx_root.add_child(w2)
		w2.add_child(t2)
		heap.append(t2)
	foe.global_position = me.global_position + me.global_basis.x * 3000.0
	for apart: float in [6.0, 22.0, 45.0]:   # m from one to the next
		for k in heap.size():
			heap[k].get_parent().global_position = me.global_position - me.global_basis.z * (240.0 + 12.0 * k) + me.global_basis * Vector3((k - 2) * apart, 45.0 + (k % 2) * apart * 0.3, 0)
		await get_tree().create_timer(0.9).timeout
		var seen: Array = heap.filter(func(t): return t.drawn.has_area())
		var spoken := 0
		for t in heap:
			spoken += t.heap
		print("[off] five wrecks %d m apart: %s" % [apart, seen.map(func(t): return t.text)])
		if dir != "":
			get_viewport().get_texture().get_image().save_png("%s/heap_%d.png" % [dir, apart])
		if seen.is_empty() or spoken != 5 or apart == 6.0 and (seen.size() != 1 or seen[0].text != "SCRAP · 5 wrecks"):
			return _end("five wrecks %d m apart read %s, they speak for %d" % [apart, seen.map(func(t): return t.text), spoken])
		for i in seen.size():
			for j in i:
				if seen[i].drawn.intersects(seen[j].drawn):
					return _end("two names of scrap lie on each other: %s %s" % [seen[i].drawn, seen[j].drawn])
	for t in heap:
		if t != tag:
			t.get_parent().queue_free()
	wreck.queue_free()
	if shown < 3:
		return _end("the name of scrap was shown %d times only" % shown)
	# A long INCOMING line, then a short one: the short one is centred again.
	ctl._incoming.text = "INCOMING  12 Slow roof laser and more words than fit   0.9 s\n3 Missile rack M 1.2 s   1 Cheap rocket 1.4 s   2 Laser S   +2 more"
	await _frames(2)
	ctl._incoming.text = "INCOMING  1 Cannon M   0.9 s"
	ctl._place_incoming()
	var mid: float = ctl._incoming.position.x + ctl._incoming.size.x / 2.0
	if absf(mid - ctl._incoming_rect.get_center().x) > 2.0:
		return _end("INCOMING stands %d px beside its place" % (mid - ctl._incoming_rect.get_center().x))
	# NO PILOT is the pilot's seat and guns, and what somebody at the helm would turn on.
	var flown: PackedByteArray = me.online_plan(true)
	me.helm_manned = false
	for i in me.types.size():
		if me.hp[i] > 0.0 and ShipSystems.off_secs(me, i) == 0 and (ctl.ship_bar._why_off(i) == "NO PILOT") != (me.types[i] in Defs.BRAINS or me.seat_of[i] == "helm" and CrewDrones.on(me) or flown[i] == 1 and (arena.crew_aboard_of(me) > 0 or not arena.drone_seats(me).is_empty())):
			return _end("%s without a pilot reads %s" % [me.types[i], ctl.ship_bar._why_off(i)])
	# NO CREW only where nobody is.
	var down: PackedStringArray = me.drones_down
	for all_dead in [false, true]:
		me.drones_down = PackedStringArray(me.seats()) if all_dead else PackedStringArray()
		for i in me.types.size():
			var st: String = me.seat_of[i]
			if me.hp[i] <= 0.0 or ShipSystems.off_secs(me, i) > 0 or st == "" or me.types[i] in Defs.BRAINS:
				continue
			if st == "helm" and CrewDrones.on(me):
				continue   # NO PILOT
			var there: bool = arena.crew_aboard_of(me) > 0 or not arena.drone_seats(me).is_empty()
			if ctl.ship_bar._why_off(i) != (("NO PILOT" if flown[i] == 1 else "TOO FEW CREW") if there else "NO CREW"):
				return _end("%s at %s, somebody there %s, reads %s" % [me.types[i], st, there, ctl.ship_bar._why_off(i)])
	me.drones_down = down
	# A lost bridge is the cause then, not the crew: told by its name.
	var brains: Array = range(me.types.size()).filter(func(i): return int(Defs.MODULES[me.types[i]].get("cp_supply", 0)) > 0)
	if me.lost_brain() != -1:
		return _end("a ship with its bridge misses one")
	var hp0: PackedFloat32Array = PackedFloat32Array(me.hp)
	var types0: Array = Array(me.types)
	var spare: int = range(me.types.size()).filter(func(i): return me.hp[i] > 0.0 and not i in brains)[0]
	me.helm_manned = true
	me.types[spare] = "helm"   # a second, lesser cockpit flies on
	me.hp[brains[0]] = 0.0
	var on0: PackedByteArray = me.online.duplicate()
	for i in me.types.size():
		if Defs.MODULES[me.types[i]].has("cp") and me.hp[i] > 0.0:
			me.online[i] = 0
	var told: String = me.offline_note("helm")
	var got: int = me.lost_brain()
	var lost0: PackedByteArray = me.lost.duplicate()
	var ghost0: PackedByteArray = me.ghost.duplicate()
	if me.lost.size() < me.types.size():
		me.lost.resize(me.types.size())
	me.lost[brains[0]] = 1
	me.ghost[brains[0]] = 1
	var told_lost: String = me.offline_note("helm")
	me.lost = lost0
	me.ghost = ghost0
	me.online = on0
	me.types[spare] = types0[spare]
	me.hp[brains[0]] = hp0[brains[0]]
	if got != brains[0] or not told.contains(", the BRIDGE is BROKEN"):
		return _end("a lost bridge reads '%s' (%d)" % [told, got])
	if not told_lost.contains(", the BRIDGE is LOST"):
		return _end("a bridge that broke off reads '%s'" % told_lost)
	# No rounds in the stores: nobody is sent there for more.
	var bar: Node = ctl._volley_bar
	if Storage.current == null:
		return _end("no stores to run dry")
	for what: String in ["missiles", "shells"]:
		var kind := "shell" if what == "shells" else "rocket"
		var had: float = Storage.current.count(me, kind)
		Storage.current.store(me.ship_id)[kind] = 4.0
		var full: String = bar._carry(what)
		Storage.current.take(me, kind, 4.0)
		var dry: String = bar._carry(what)
		if had > 0.0:
			Storage.current.store(me.ship_id)[kind] = had
		if full != "carry %s from a storage room" % what or dry != "none aboard":
			return _end("out of %s reads '%s' with rounds in the stores and '%s' without" % [what, full, dry])
	if _n.sign == 0 or _n.name == 0 or _n.big == 0 or _n.plate == 0:
		return _end("saw %s" % _n)
	print("  lost bridge: " + told)
	print("OFF GUARD PASS (%d signs, %d names in the target windows, %d signs in the big view, %d plates)" % [_n.sign, _n.name, _n.big, _n.plate])
	get_tree().quit(0)


func _check(ctl: Node, me: Node, foe: Node, seat: String, pid: int) -> String:
	# Your bar: every row with a part off says so, with the longest time left.
	for g in ctl.ship_bar._sys:
		var secs := 0
		for i in g.parts:
			secs = maxi(secs, ShipSystems.off_secs(me, i))
		if absi(int(g.off_s) - secs) > 1 or (secs > 0 and g.off_by != "EMP"):
			return "row %s says %d s %s, true is %d s EMP" % [g.name, g.off_s, g.off_by, secs]
		if secs > 0 and g.broken == 0 and g.gone == 0 and g.fires == 0 and g.breaches == 0 and g.word != "OFF" and not str(g.word).contains("NO "):   # NO BATTERY needs hands: it leads
			return "row %s says '%s'" % [g.name, g.word]
	var head: String = ctl._volley_bar.head_now
	if ShipSystems.stunned(me, seat):
		if not head.begins_with("STUNNED "):
			return "stunned, and the line reads '%s'" % head
	elif seat != "control" and not head.begins_with("NO ") and (not head.begins_with("OFF BY EMP, back by ") or head.contains("CHARGING") or head.contains("READY")):
		return "guns off, and the line reads '%s'" % head
	# The target: signs and names apart from each other, all readable.
	var marks := view_marks(ctl)
	if marks.is_empty():
		return "nothing on the target"
	for k in marks.size():
		var m: Array = marks[k]
		_n["big" if m[0] == 0 else ("sign" if m[2] == "" else "name")] += 1
		if not m[3].encloses(m[1]):
			return "%s runs out of its picture" % [m]
		for j in k:
			if marks[j][0] == m[0] and marks[j][1].intersects(m[1]):
				return "%s lies on %s" % [m, marks[j]]
		if m[0] == 1 and not m[4].is_empty() and m[4].any(func(q): return q.intersects(m[1])):
			return "%s lies on the YOU line" % [m]
	var plates: Array[Rect2] = ctl.hit_words.drawn
	for a in plates.size():
		_n["plate"] += 1
		if not ctl.hit_words.drawn_own[a]:
			# The target's words stay at the target, away from your own.
			if ctl._volley_bar.is_visible_in_tree() and seat != "helm" and ctl._volley_bar.get_global_rect().grow(ctl.hit_words.BAR_FREE - 1.0).intersects(plates[a]):
				return "the target's plate at %s is beside your weapon bar" % plates[a]
			if not Clarity.bracket_now().grow(75.0).intersects(plates[a]):
				return "the target's plate at %s has left the target at %s" % [plates[a], Clarity.bracket_now()]
		for b in a:
			if plates[a].intersects(plates[b]):
				return "two plates lie on each other"
		if ctl._markers.is_visible_in_tree() and ctl._markers.part_rect.intersects(plates[a]):
			return "TARGET PART lies under the plate at %s" % plates[a]
		for m in marks:
			if m[0] == 0 and m[1].intersects(plates[a]):
				return "%s lies under the plate at %s" % [m, plates[a]]
	if not marks.any(func(m): return m[0] != 0):
		return "no sign in the target window"
	return "" if marks.any(func(m): return m[0] == 0) else "no sign on the target in the big view"


## [view (0 big, 1 pilot's window, 2 gunner's), rect, text, picture, keep-off].
func view_marks(ctl: Node) -> Array:
	var out := []
	var sv: Node = ctl._split
	if sv != null and sv.visible:
		for d in sv.off_drawn:
			out.append([d[0], d[1], d[2], sv._rects[d[0]], sv._you_at if d[0] == 1 else []])
	elif ctl.get("_markers") != null and ctl._markers.is_visible_in_tree():
		for d in ctl._markers.off_drawn:
			out.append([0, d[0], d[1], Rect2(Vector2.ZERO, ctl._markers.size), []])
	var tv: Node = ctl._target_view
	if tv != null and tv.is_visible_in_tree():
		for d in tv.off_drawn:
			out.append([2, d[0], d[1], Rect2(Vector2.ZERO, tv._marks.size), []])
	return out


func _part_of(s: Node, seat: String) -> int:
	for i in s.types.size():
		if s.hp[i] > 0.0 and (s.types[i] in Defs.BRAINS if seat == "helm" else s.seat_of[i] == seat):
			return i
	return 0


func _hit(w: String, s: Node, m: int) -> void:
	ShipSystems.on_hull_hit(arena, {"weapon": w, "team": 1 - int(s.team), "owner": -1, "seat": "gun1"}, s, m)


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().physics_frame
		await get_tree().process_frame


func _end(why: String) -> void:
	print("OFF GUARD FAIL: ", why)
	get_tree().quit(1)

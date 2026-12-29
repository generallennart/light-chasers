extends Node
## Dev: play the game by hand from a shell, for cold runs (--drive=DIR).
## Write lines into DIR/cmd; when they are done DIR/shot.png is new and
## DIR/done holds how many batches ran. Lines:
##   move X Y | click X Y | right X Y | double X Y | drag X Y X2 Y2
##   wheel X Y N (up > 0) | key NAME (Ctrl+Z, Escape, T) | hold NAME SECONDS
##   down NAME | up NAME (held over several shots) | type TEXT | wait SECONDS
##   board SHIP SEAT (of your team, at once; SEAT crew = on foot)
##   print DESIGN TEAM (a free ship from the yard, at once)
##   skip SECONDS (wait without drawing, much faster)
##   raid TEAM ENEMY METRES (all its armed ships beside the enemy Outpost)
##   trade METRES (everybody armed round a merchant's station, two haulers among them)
##   pirates METRES (three of them beside your ship)
##   core TEAM me|mate|foe (that ship carries this team's Core now)
##   beside TEAM METRES [me|mate|foe] (that ship beside this team's Outpost)
##   turn YAW PITCH (your ship stands so, in degrees)
##   rock METRES [UP] (your ship so far off the skin of the nearest big rock with ore, nose to it, the rock UP metres over the nose)
##   breaks TEAM SECONDS (what is left of the countdown of its Core)
##   shoot NAME (a still into DIR/NAME.png)
##   wound SHARE (your ship keeps that share of every part)
##   tally (from now on it counts what I do in a fight; prints it each time)
##   look DX DY (the mouse moves, at a gun) | trigger on|off (left button held)
##   where (my tile, the four beside it, what is shut)
##   speed N (the game runs N times as fast; wait counts its seconds)

var dir := ""
var _n := 0
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(dt: float) -> void:
	if _on:
		_count(dt)
	if _busy or not FileAccess.file_exists(dir + "/cmd"):
		return
	_busy = true
	var lines := FileAccess.get_file_as_string(dir + "/cmd").split("\n", false)
	DirAccess.remove_absolute(dir + "/cmd")
	for l in lines:
		await _do(l.strip_edges())
	await _wait(0.4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/shot.png")
	_n += 1
	var f := FileAccess.open(dir + "/done", FileAccess.WRITE)
	f.store_string(str(_n))
	f.close()
	_busy = false


var _on := false
var _sums := {}

## tally: what I did, in seconds of the fight, and both ships' health.
func _count(dt: float) -> void:
	var a := _fight()
	if a == null or not a.crew.has(1):
		return
	var c: Dictionary = a.crew[1]
	var s = a.ships.get(int(c.ship) if int(c.ship) != 0 else int(c.walk))
	if s == null or not s.alive or c.dead > 0.0:
		return
	var what := "on foot, walking"
	if c.seat != "":
		what = ["seated, no enemy or empty", "seated, NO SHOT", "seated, a gun bears"][IdleGun.bears(a, s, c.seat) + 1]
	elif not a.controller._crew_overlay.action.is_empty():
		what = "on foot, working"
	_sums[what] = float(_sums.get(what, 0.0)) + dt
	var foe = a.ships.get(s.target_id)
	_sums["mine"] = s.health_fraction()
	if foe != null:
		_sums["foe"] = foe.health_fraction() if foe.alive else 0.0


func _fight() -> Node:
	var all := get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out"))
	return null if all.is_empty() else all[0]


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true).timeout


func _mouse(at: Vector2, button := 0, down := false, double := false) -> void:
	var e: InputEventMouse = InputEventMouseMotion.new() if button == 0 else InputEventMouseButton.new()
	if button != 0:
		e.button_index = button
		e.pressed = down
		e.double_click = double
	e.position = at
	e.global_position = at
	if button == 0:
		Input.warp_mouse(at)   # code that asks where the mouse is (the cursor card) must see it too
	get_tree().root.push_input(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _key(name: String, down: bool) -> void:
	var e := InputEventKey.new()
	var parts := name.split("+")
	e.keycode = OS.find_keycode_from_string(parts[-1])
	e.physical_keycode = e.keycode
	e.ctrl_pressed = "Ctrl" in parts
	e.shift_pressed = "Shift" in parts
	e.pressed = down
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _arena() -> Node:
	return get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat"))[0]


## My ship, another armed one of my team, or an enemy's.
func _who(a: Node, who: String) -> Node:
	var c: Dictionary = a.crew[multiplayer.get_unique_id()]
	var me: Node = a.ships[c.ship if int(c.ship) != 0 else c.walk if int(c.walk) != 0 else int(a.evas[multiplayer.get_unique_id()].from)]   # outside: the ship I left
	if who == "me":
		return me
	var all: Array = a.ships.values().filter(func(s: Node) -> bool: return s.alive and s != me and s.team in [0, 1] and (s.team == me.team) == (who == "mate") and a.match_rules._fights(s))
	all.sort_custom(func(x: Node, y: Node) -> bool: return x.radius > y.radius)
	return all[0]


var _hands: Node = null

func _my_hands() -> Node:
	if _hands == null:
		_hands = load("res://scripts/dev/drive_hands.gd").new()
		_hands.arena = _arena()
		add_child(_hands)
	return _hands


## As a person does at a gun or at the helm: the sight follows the target, a full
## volley leaves when it bears. Ends early, and says why, when a decision is due.
func _fight_on(secs: float) -> void:
	var a := _arena()
	var id := multiplayer.get_unique_id()
	var s := _who(a, "me")
	var seat: String = a.crew[id].seat
	var ctl: Node = a.controller
	var t := 0.0
	var shots := 0
	var full: float = s.health_fraction()
	var why := "time"
	while t < secs:
		await get_tree().process_frame   # one move per picture: the sight turns once in each
		t += get_process_delta_time()
		var foe = a.ships.get(s.target_id)
		if float(a.crew[id].dead) > 0.0 or not s.alive:
			why = "I am dead" if s.alive else "my ship is gone"
			break
		if a.crew[id].seat != seat or seat == "":
			why = "not in my seat"
			break
		if foe == null or not is_instance_valid(foe) or not foe.alive or foe.wreck >= 0.0:
			why = "no target"
			break
		if ctl._volley_bar.idle.line != "":
			why = "line: " + ctl._volley_bar.idle.line
			break
		if full - s.health_fraction() > 0.12:
			why = "hull down"
			break
		var cam := get_viewport().get_camera_3d()
		if seat != "helm" and cam != null:
			var v: Vector3 = cam.global_basis.inverse() * (foe.global_position - cam.global_position).normalized()
			var e := InputEventMouseMotion.new()
			e.relative = (Vector2(atan2(v.x, -v.z), -asin(clampf(v.y, -1.0, 1.0))) / ctl.AIM_SENS * 0.5).limit_length(160.0)
			e.screen_relative = e.relative
			Input.parse_input_event(e)
		if s.seat_full_charge(seat) >= 1.0 and IdleGun.bears(a, s, seat) == 1:
			var mid := get_viewport().get_visible_rect().size / 2.0
			await _mouse(mid, MOUSE_BUTTON_LEFT, true)
			await _mouse(mid, MOUSE_BUTTON_LEFT, false)
			shots += 1
	var f = a.ships.get(s.target_id)
	print("[drive] fight %d s, %d volleys, %s. We %d%%, target %s" % [t, shots, why, roundi(100.0 * s.health_fraction()), "none" if f == null else "%s %d%%" % [f.display_name(), roundi(100.0 * f.health_fraction())]])


func _do(line: String) -> void:
	var w := line.split(" ", false)
	if w.is_empty():
		return
	var n := func(k: int) -> float: return float(w[k])
	match w[0]:
		"wait": await _wait(n.call(1))
		"tally":
			_on = true
			print("[drive] tally ", _sums)
		"board":
			for s in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("display_name") and q.get("arena_node") != null):
				if s.team == s.arena_node.crew[1].team and s.alive and s.display_name().ends_with(w[1]):
					s.arena_node.request_seat(s.ship_id, w[2])
					return
			print("[drive] no ship ", w[1])
		"print":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				a.economy.prints.append({"team": int(n.call(2)), "design": w[1], "peer": -1, "free": true, "left": 0.0, "total": 0.0, "started": true})
		"skip":
			RenderingServer.render_loop_enabled = false
			await _wait(n.call(1))
			RenderingServer.render_loop_enabled = true
		"raid":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				var b: Node = a.match_rules.home_base(int(n.call(2)))
				var k := 0
				for s in a.ships.values():
					if s.team == int(n.call(1)) and s.alive and a.match_rules._fights(s):
						s.system = b.system
						s.global_position = b.global_position + Vector3(180.0 * k, 60, n.call(3))
						s.velocity = Vector3.ZERO
						k += 1
				print("[drive] raid with ", k)
		"pirates":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				var me: Node = _who(a, "me")
				var ids: Array = a.get_node("Pirates")._spawn_group(me.system, "roam", me.global_position + Vector3(n.call(1), 80, 0), 3)
				for i in ids:
					a.ships[i].global_position = me.global_position + Vector3(n.call(1), 80, 60 * (i % 3))
				print("[drive] pirates ", ids)
		"trade":
			var a := _arena()
			var st: Dictionary = a.economy.merchants.stations[0]
			var at: Vector3 = st.pos
			for h in 2:
				a.economy.haulers._launch(0)
			var k := 0
			for s: Node in a.ships.values():
				if not s.alive or s.design.get("base", false) or not (s.team == Haulers.TRADER_TEAM or a.match_rules._fights(s)):
					continue
				var mine: bool = s == _who(a, "me")
				s.system = int(st.sys)
				s.global_position = at + (Vector3(0, 60, n.call(1)) if mine else Vector3(-420.0 + 170.0 * (k % 6), 30.0 * (k % 3), 40.0 - 160.0 * (k / 6)))
				s.velocity = Vector3.ZERO
				k += int(not mine)
			print("[drive] trade: ", k, " ships round the station of system ", st.sys)
		"core":
			var a := _arena()
			var s := _who(a, w[2])
			var c: Dictionary = a.match_rules.cores[int(n.call(1))]
			a.match_rules._drop_core(int(n.call(1)), s.global_position + Vector3(0, 20, 0), "its vault was breached")
			c.sys = s.system
			print("[drive] core of ", w[1], " beside ", s.display_name(), ", team ", s.team)
		"beside":
			var a := _arena()
			var b: Node = a.match_rules.home_base(int(n.call(1)))
			var s := _who(a, w[3] if w.size() > 3 else "me")
			s.system = b.system
			s.global_position = b.global_position + Vector3(0, 60, n.call(2))
			s.velocity = Vector3.ZERO
		"fight":   # fight SECONDS: my hands at this seat, until something wants a decision
			await _fight_on(n.call(1))
		"crew":   # crew SECONDS: up from the seat and to work: fires, broken parts, batteries
			await _my_hands().phase_crew(n.call(1))
		"sit":   # sit SEAT: walk there and sit down
			print("[drive] sit ", w[1], ": ", await _my_hands().go_sit(w[1]))
		"gate":   # gate SYSTEM: 300 m before my system's jump point to that one, nose to it
			var a := _arena()
			var s := _who(a, "me")
			var g: Node = a.galaxy
			for q in g.data.systems:
				if str(q.name).to_lower() == w[1].to_lower() and g.system(g.ship_system(s)).jumps.has(q.id):
					var at: Vector3 = g.jump_point(g.ship_system(s), q.id)
					s.global_position = at + Vector3(0, 0, 300)
					s.global_basis = Basis.IDENTITY
					s.velocity = Vector3.ZERO
		"steer":   # steer DX DY: the left button held, the mouse moves so far (the pilot's drag)
			var mid := get_viewport().get_visible_rect().size / 2.0
			await _mouse(mid, MOUSE_BUTTON_LEFT, true)
			for k in 10:
				var e := InputEventMouseMotion.new()
				e.relative = Vector2(n.call(1), n.call(2)) / 10.0
				e.screen_relative = e.relative
				e.button_mask = MOUSE_BUTTON_MASK_LEFT
				e.position = mid
				get_tree().root.push_input(e)
				await get_tree().process_frame
			await _mouse(mid, MOUSE_BUTTON_LEFT, false)
		"rock":   # rock METRES [UP]: the nearest rock with ore lies so far ahead, UP metres over the nose
			var ar := _arena()
			var s := _who(ar, "me")
			var ec = ar.economy
			var near := -1
			for i in ec.rock_info.size():
				if ec.rock_info[i].amount > 1.0 and ar.rocks[i][1] >= 10.0 and ec.asteroids.minable(i) and ec.same_sys(ec.rock_sys(i), ec.sys_of(s)) and (near < 0
						or ar.rocks[i][0].distance_to(s.global_position) < ar.rocks[near][0].distance_to(s.global_position)):
					near = i
			if near >= 0:
				s.global_basis = Basis.IDENTITY
				s.global_position = ar.rocks[near][0] + Vector3(0, -(n.call(2) if w.size() > 2 else 0.0), ar.rocks[near][1] + s.radius + n.call(1))
				s.velocity = Vector3.ZERO
				print("[drive] rock %d, radius %.0f" % [near, ar.rocks[near][1]])
		"turn":   # turn YAW PITCH: my ship stands so, in degrees
			var s := _who(_arena(), "me")
			s.global_basis = Basis.from_euler(Vector3(deg_to_rad(n.call(2)), deg_to_rad(n.call(1)), 0.0))
			s.velocity = Vector3.ZERO
		"breaks":
			_arena().match_rules.cores[int(n.call(1))].countdown = n.call(2)
			print("[drive] core ", w[1], " is ", _arena().match_rules.cores[int(n.call(1))])
		"shoot":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, w[1]])
		"wound":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				for i in s.hp.size():
					s.hp[i] *= n.call(1)
		"lose", "stand", "cockpit":   # lose/stand FAMILY [n]: that part is shot away / I stand in it; cockpit SHARE: its battery
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				if w[0] == "cockpit":
					s.store[Supply.cockpit_of(s)] = s.store_max[Supply.cockpit_of(s)] * n.call(1)
					continue
				var these := range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == w[1] and s.hp[i] > 0.0)
				var i: int = these[int(n.call(2)) if w.size() > 2 else 0]
				if w[0] == "stand":
					a._put_on_foot(1, s.ship_id, ShipInterior.tile_center(s.cells[i]))
				else:
					s.damage_module(i, 9999.0, 0.0, a)
					s.damage_module(i, 9999.0, 0.0, a)
				print("[drive] ", w, " part ", i, " at ", s.cells[i])
		"four":   # four METRES [live]: a ship of every team in front of me, side by side, held still; live = they fight
			var a := _arena()
			var s := _who(a, "me")
			var cam: Camera3D = a.controller._split._cams[0] if a.controller._split_on() else get_viewport().get_camera_3d()
			var where := func(t: int) -> Vector3:
				return cam.project_position(Vector2([430, 500, 960, 760][t], [330, 230, 380, 170][t]), n.call(1) - 40.0 * int(t == 1))
			var them: Array[Node] = []
			for t in 4:
				var id: int = a.spawn_ship_at(t, "Ranger", DesignLib.get_design("Ranger"), where.call(t), 0.0, int(s.system))
				var q: Node = a.ships[id]
				if "live" in w:
					continue
				q.set_meta("bots_gone", true)
				a.crew[900 + id] = {"team": t, "ship": id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
				for i in q.types.size() if t == s.team else 0:   # a friend has a name when it is nearly lost
					if Defs.family(q.types[i]) == "reactor":
						q.hp[i] = q.max_hp[i] * 0.1
				them.append(q)
			for _k in 0 if "live" in w else 40:   # they stay there for the next still
				for t in 4:
					them[t].global_position = where.call(t)
					them[t].velocity = Vector3.ZERO
				await get_tree().process_frame
		"foes":   # foes DESIGN N METRES: N of them of the next team before my ship, crewed, and they fight
			var a := _arena()
			var s := _who(a, "me")
			for k in int(n.call(2)):
				var id: int = a.spawn_ship_at((int(s.team) + 1) % 2, w[1], DesignLib.get_design(w[1]), s.global_position + s.global_basis * Vector3(90.0 * k, 30.0, -n.call(3)), 0.0, int(s.system))
				print("[drive] foe ", a.ships[id].display_name(), " ", id)
		"film":   # film SECONDS EVERY NAME: a still every so many seconds, and what the plates say each time
			if w.size() > 4:   # hands: I play at this seat meanwhile; feet: I work on foot
				if w[4] == "hands":
					_fight_on(n.call(1))
				else:
					_my_hands().phase_crew(n.call(1))
			var t := 0.0
			var k := 0
			while t < n.call(1):
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/%s_%02d.png" % [dir, w[3], k])
				var a := _arena()
				var c: Dictionary = a.crew[1]
				var s: Node = a.ships.get(int(c.ship) if int(c.ship) != 0 else int(c.walk))
				print("[film] %s_%02d %s hull %s | %s | %s | %s" % [w[3], k, c.seat, "gone" if s == null else "%d%%" % roundi(100.0 * s.health_fraction()), a.controller.notice_now(), a.controller._volley_bar.head_now, a.controller.walk_hud.rows_drawn])
				k += 1
				RenderingServer.render_loop_enabled = false
				await _wait(maxf(n.call(2) - 0.4, 0.1))
				RenderingServer.render_loop_enabled = true
				await _wait(0.4)
				t += n.call(2)
		"outside":   # outside [METRES] [N]: N plates of my ship's back are hurt, and I float in my suit so far over the first, looking at it
			var a := _arena()
			var s := _who(a, "me")
			var top := {}   # the topmost part of each column
			for i in s.types.size():
				var c: Vector3i = s.cells[i]
				if not top.has(Vector2i(c.x, c.z)) or s.cells[top[Vector2i(c.x, c.z)]].y < c.y:
					top[Vector2i(c.x, c.z)] = i
			var plates: Array = top.values().filter(func(i: int) -> bool: return Defs.family(s.types[i]) in ShipInterior.STRUCTURE)
			plates.sort_custom(func(x: int, y: int) -> bool: return s.cell_pos(x).length() < s.cell_pos(y).length())
			for i: int in plates.slice(0, int(n.call(2)) if w.size() > 2 else 3):
				s.hp[i] = s.max_hp[i] * 0.3
			var up: Vector3 = s.global_basis.y
			a.eva_start(1, s.global_transform * s.cell_pos(plates[0]) + up * (n.call(1) if w.size() > 1 else 4.0), s.velocity, s)
			await _wait(0.5)
			a.controller._walk_yaw = 0.0
			a.controller._look_pitch = -0.7
			print("[drive] outside over part ", plates[0], " of ", s.display_name(), ", ", plates.size(), " plates on its back")
		"aboard":   # aboard DESIGN FAMILY: I stand in that room of the nearest enemy ship of that design, as after a landing
			var a := _arena()
			var mine := _who(a, "me")
			var foes: Array = a.ships.values().filter(func(o: Node) -> bool: return o.alive and o.team != a.crew[1].team and o.design.name == w[1] and o.system == mine.system)
			foes.sort_custom(func(x, y): return x.global_position.distance_to(mine.global_position) < y.global_position.distance_to(mine.global_position))
			if not foes.is_empty():
				var o: Node = foes[0]
				var i: int = (range(o.types.size()).filter(func(k): return Defs.family(o.types[k]) == w[2]) + [0])[0]
				a._put_on_foot(1, o.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(o, o.cells[i])))
				a._sync_crew.rpc(a.crew)
				print("[drive] aboard %s, %d m off" % [o.display_name(), o.global_position.distance_to(mine.global_position)])
		"pods":   # pods N: a Wasp of team 1 before my ship, my shield down, N of its crew on the way to me
			var a := _arena()
			var s := _who(a, "me")
			for i in s.types.size():
				if Defs.family(s.types[i]) == "shield":
					s.damage_module(i, s.hp[i], 0.0, a)
			var wid: int = a.spawn_ship_at(1, "Wasp", DesignLib.get_design("Wasp"), s.global_position - s.global_basis.z * 150.0, 0.0, int(s.system))
			var foe: Node = a.ships[wid]
			var bays := range(foe.types.size()).filter(func(i): return foe.types[i] == "pod")
			for k in int(n.call(1)):
				var id := BotBoard.make(a, foe, ["gun1", "helm"][k % 2])
				a.bot_minds[id]["on"] = s.ship_id
				a._launch(id, a.crew[id], foe, bays[k % bays.size()], (s.global_position - foe.global_position).normalized())
				await _wait(1.0)
		"rock_ship":   # rock_ship DESIGN METRES: I fly that ship, its nose to the nearest full rock of this system
			var a := _arena()
			var s := _who(a, "me")
			var best := -1
			for k in a.rocks.size():
				if a.economy.rock_sys(k) == int(s.system) and a.economy.rock_info[k].amount > 50.0 and (best < 0 or a.rocks[k][0].distance_to(s.global_position) < a.rocks[best][0].distance_to(s.global_position)):
					best = k
			if best < 0:
				print("[drive] no rock here")
				return
			var at: Vector3 = a.rocks[best][0]
			var id: int = a.spawn_ship_at(s.team, w[1], DesignLib.get_design(w[1]), at + Vector3(0, 0, float(a.rocks[best][1]) + n.call(2)), 0.0, int(s.system))
			a._put_in_seat(1, id, "helm")
			a._sync_crew.rpc(a.crew)
			await _wait(0.5)
			a.ships[id].global_transform = Transform3D(Basis.IDENTITY, at + Vector3(0, 0, float(a.rocks[best][1]) + n.call(2)))
			a.ships[id].velocity = Vector3.ZERO
			print("[drive] in a ", w[1], " at rock ", best)
		"foe_at":   # foe_at X Y METRES: the nearest enemy stands there in the picture (1280 x 720)
			var a := _arena()
			var s := _who(a, "me")
			var foes: Array = a.ships.values().filter(func(q): return q.alive and q.team != s.team and q.system == s.system and not q.design.get("base", false))
			if foes.is_empty():
				print("[drive] no enemy here")
				return
			foes.sort_custom(func(q, o): return q.global_position.distance_to(s.global_position) < o.global_position.distance_to(s.global_position))
			for _k in 20:   # it stays there for the next still
				foes[0].global_position = get_viewport().get_camera_3d().project_position(Vector2(n.call(1), n.call(2)), n.call(3))
				foes[0].velocity = Vector3.ZERO
				await get_tree().process_frame
		"hit_home":   # a foe hits our Outpost
			ShipSystems.mark_foe_hit(_arena().match_rules.home_base(0), 1)
		"news":   # news WORDS: said at the top, as the game says it
			_arena().controller._show_notice(line.substr(5))
			await _wait(0.3)
			print("[drive] news at ", Clarity.notice_rect, ", aim ring ", Clarity.stick_ring, ", sights ", Clarity.sights())
		"breach", "fire":   # breach/fire FAMILY [n]: a hole or a fire beside that part of my ship
			var s := _who(_arena(), "me")
			var these := range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == w[1] and s.hp[i] > 0.0)
			var at: Vector3i = ShipSystems._room_of(s, these[int(n.call(2)) if w.size() > 2 else 0])
			if w[0] == "fire":
				Hazards._set_fire(s, at, 1.0)
			else:
				var b: Dictionary = s.breaches.duplicate()
				b[at] = 0.0
				s.breaches = b
			print("[drive] ", w, " at ", at)
		"stun":   # as from a stun EMP at the cockpit
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				ShipSystems._stun_near(s, ShipSystems._c(s, Supply.cockpit_of(s)))
		"die":   # die [fight] [weak]: I die, my ship is under fire, its last cockpit all but gone
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				if "fight" in w:
					s.set_meta("foe_hit_t", Defs.game_time() + 60.0)
				if "weak" in w:
					var at := NearEnd.last_of(s, "brain")
					s.hp[at] = s.max_hp[at] * 0.15
				a._kill(1, "shot")
		"where":   # my tile and the four beside it: is there a way, is a door shut
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				var at: Vector3 = a.avatar_pos[1][1] if a.avatar_pos.has(1) else Vector3.ZERO
				var t: Vector3i = ShipInterior.tile_of(at)
				print("[drive] where ", at, " tile ", t, " of ", s.display_name())
				for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
					print("[drive]   ", d, " ", ShipInterior.room_here(s, ShipInterior.tile_center(t + d)), " walkable ", ShipInterior.walkable(s, t + d), " connected ", ShipInterior.connected(s, t, t + d), " shut ", ShipInterior.door_blocks(s, t, t + d))
		"speed": Engine.time_scale = n.call(1)
		"key":
			await _key(w[1], true)
			await _key(w[1], false)
		"hold":
			await _key(w[1], true)
			await _wait(n.call(2))
			await _key(w[1], false)
		"look":   # look DX DY: the mouse moves so far (a gun's sight)
			var e := InputEventMouseMotion.new()
			e.relative = Vector2(n.call(1), n.call(2))
			e.screen_relative = e.relative
			e.position = get_viewport().get_visible_rect().size / 2.0
			get_tree().root.push_input(e)
			await get_tree().process_frame
		"trigger":   # trigger on | off: the left button stays down
			await _mouse(get_viewport().get_visible_rect().size / 2.0, MOUSE_BUTTON_LEFT, w[1] == "on")
			var b := InputEventMouseButton.new()
			b.button_index = MOUSE_BUTTON_LEFT
			b.pressed = w[1] == "on"
			Input.parse_input_event(b)   # code that asks whether it is down
		"down": await _key(w[1], true)
		"up": await _key(w[1], false)
		"type":
			for c in line.substr(5):
				var e := InputEventKey.new()
				e.unicode = c.unicode_at(0)
				e.pressed = true
				get_tree().root.push_input(e)
				await get_tree().process_frame
		_:
			var at := Vector2(n.call(1), n.call(2))
			await _mouse(at)
			match w[0]:
				"click", "right", "double":
					var b := MOUSE_BUTTON_RIGHT if w[0] == "right" else MOUSE_BUTTON_LEFT
					await _mouse(at, b, true)
					await _mouse(at, b, false)
					if w[0] == "double":
						await _mouse(at, b, true, true)
						await _mouse(at, b, false)
				"drag":
					var to := Vector2(n.call(3), n.call(4))
					await _mouse(at, MOUSE_BUTTON_LEFT, true)
					for k in 8:
						await _mouse(at.lerp(to, (k + 1) / 8.0))
					await _mouse(to, MOUSE_BUTTON_LEFT, false)
				"wheel":
					for k in absi(int(n.call(3))):
						await _mouse(at, MOUSE_BUTTON_WHEEL_UP if n.call(3) > 0 else MOUSE_BUTTON_WHEEL_DOWN, true)
						await _mouse(at, MOUSE_BUTTON_WHEEL_UP if n.call(3) > 0 else MOUSE_BUTTON_WHEEL_DOWN, false)

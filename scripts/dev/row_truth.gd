extends "res://scripts/dev/lock_shots.gd"
## Does every key row on foot tell the truth? At each kind of part, with empty
## hands, a battery, goods, and the part broken: every key a row names is really
## pressed and must do something, and a key that does something must be in a row.
##   --offline --bots=0 --scenario=1 --no-loading --my-ship=X --enemy-ship=Y --row-truth=own|enemy|seats|panels [--row-quick] [--row-part=reactor]

const KEYS := ["use", "man", "fix", "ladder_up", "ladder_down", "shells"]
const HELD := {"use": 1.3, "fix": 0.8}

var ctl: Node
var said: Array = []
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	add_child(_view)
	_run.call_deferred()


func _state(s: Node, me: Dictionary) -> Dictionary:
	return {"hp": s.hp.duplicate(), "doors": s.doors.duplicate(), "locks": s.get("locks"), "work": s.door_work.duplicate(true),
		"fires": s.fires.duplicate(), "seed": s.seed_part, "pod": s.pod_loaded, "seat": me.get("seat", ""), "on": me.get("walk", 0), "eva": me.get("eva", false),
		"take": me.has("capture"), "carry": me.get("carry", 0), "item": me.get("item", {}).duplicate(), "deck": ShipInterior.tile_of(ctl._walk_pos).y, "act": ctl._crew_overlay.action.get("label", "")}


func _changed(a: Dictionary, b: Dictionary) -> String:
	var out := []
	for k in a:
		if str(a[k]) != str(b[k]):
			out.append(k)
	return ",".join(out)


func _run() -> void:
	await _wait(2.5)
	ctl = arena.controller
	ctl.said.connect(func(t): said.append(t))
	var mine: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = null
	for id in arena.ships:
		arena.ships[id].set_meta("tutorial_safe", true)
		if arena.ships[id].team != mine.team:
			foe = arena.ships[id]
	if "--row-truth=panels" in OS.get_cmdline_user_args():
		var pt: Node = load("res://scripts/dev/panel_truth.gd").new()
		pt.arena = arena
		add_child(pt)
		return
	if "--row-truth=seats" in OS.get_cmdline_user_args():
		await _seats(mine, foe)
		return
	var own := not "--row-truth=enemy" in OS.get_cmdline_user_args()
	var s: Node = mine if own else foe
	var seen := {}
	var bad := 0
	var quick := "--row-quick" in OS.get_cmdline_user_args()   # empty hands only (GitHub)
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--row-part="):
			only = a.trim_prefix("--row-part=")
	for i in s.types.size():
		if only != "" and s.types[i] != only:
			continue
		if s.types[i] in ["hull", "armor", "corridor", "spikes"] or seen.has(s.types[i]):
			continue
		seen[s.types[i]] = true
		var spot: Vector3 = ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells_of(i)[0]))
		for kind in ["empty"] if quick else ["empty", "battery", "goods", "broken"] if own else ["empty", "broken"]:
			var hp: Array = Array(s.hp).duplicate()
			var store: Array = Array(s.store).duplicate()
			var doors: Dictionary = s.doors.duplicate()
			var setup := func() -> void:
				for k in hp.size():
					if s.hp[k] != hp[k]:
						s.set_module_hp(k, hp[k])
					s.store[k] = store[k] * (0.5 if kind == "battery" else 1.0)
				s.doors = doors.duplicate()
				s.door_work = {}
				s.fires = {}
				s.breaches = {}
				if kind == "broken":
					s.set_module_hp(i, s.max_hp[i] * 0.4)
				var c: Dictionary = arena.crew[1]
				arena._put_on_foot(1, s.ship_id, spot)
				c.hp = Defs.CREW_HP
				c.carry = 1 if kind == "battery" else 0
				c.item = {"kind": "ferrite", "n": 1} if kind == "goods" else {}
				arena._sync_crew.rpc(arena.crew)
				var to: Vector3 = s.cell_pos(i) - spot
				if to.length() > 0.2:
					ctl._walk_yaw = atan2(-to.x, -to.z)
			setup.call()
			await _wait(0.5)
			var hud: Control = ctl.walk_hud
			var shown: Array = hud.rows_drawn.map(func(r): return str(r[0]))
			var rows: Array = ctl.walk_info.get("acts", []).filter(func(a): return str(a[1]) in shown)
			for q in [hud.run_said, hud.air_drawn[1] if hud.air_drawn.size() > 1 else []]:
				if not q.is_empty():
					rows.append(q)
			for key: String in KEYS:
				var cap := Keybinds.label(key).to_upper()
				var row: Array = rows.filter(func(a): return cap in Array(str(a[0]).to_upper().replace("HOLD ", "").replace("/", " ").split(" ")))
				var did := ""
				for go in 2:   # a busy machine can miss a tap: twice is no chance
					setup.call()
					await _wait(0.15)
					said.clear()
					var a := _state(s, arena.crew[1])
					_press(key, true)
					await _wait(0.12 if not HELD.has(key) or not row.is_empty() and not "HOLD" in str(row[0][0]).to_upper() else HELD[key])
					var held := _state(s, arena.crew[1])
					_press(key, false)
					await _wait(0.15)
					did = _changed(a, _state(s, arena.crew[1]))
					if did == "":
						did = _changed(a, held)
					if did == "work" and key != "fix":
						did = ""   # a door mends itself
					if did == "" and not said.is_empty() and not rows.any(func(r): return str(r[1]) == said[0]):   # the row gives the reason, without a key
						did = "says '%s'" % said[0]
					if row.is_empty() == (did == ""):
						break
				if row.is_empty() != (did == ""):
					bad += 1
					print("ROW %s %s at %s, %s: [%s] %s -> %s" % ["DEAD" if did == "" else "SILENT", "own" if own else "enemy", s.types[i], kind, cap,
						row.map(func(r): return r[1]), (did if did != "" else "nothing") + ("" if not row.is_empty() else ", the rows say %s" % [rows.map(func(r): return r[1])])])
				if arena.crew[1].get("walk", 0) != s.ship_id or arena.crew[1].get("seat", "") != "":
					setup.call()
					await _wait(0.1)
			for k in hp.size():
				s.set_module_hp(k, hp[k])
				s.store[k] = store[k]
	print("ROW TRUTH %s %s at %d kinds of part" % ["own" if own else "enemy", "PASS" if bad == 0 else "FAIL: %d rows" % bad, seen.size()])
	get_tree().quit(0 if bad == 0 else 1)


## Seats: every bright key cap on screen is pressed for real and must change
## something that does not change by itself.
## They move by themselves now and then: no answer to a key.
const CLOCKS := ["ctl._here_ms", "ctl._out_at", "ctl._last_ug", "ctl._notice_block", "ctl._quiet", "ctl._freed_once",
	"ctl.answer_rect", "ctl._pass_idle", "ctl._incoming_keep", "ctl._last_ship_pos", "bar._clock", "bar.skills_drawn", "ctl._window_said",
	"ctl._pilot_xform", "ctl._last_view_xf", "ctl._eye_xf", "ctl._was_ready", "ctl._out_rot", "ctl._seat_sound", "ctl._cam_focus",
	"pilot._row_last", "pilot._row_keys", "pilot._row_short_t", "pilot._row_back"]


func _all(s: Node) -> Dictionary:
	var out := {}
	for o: Array in [["ctl", ctl], ["ship", s], ["econ", arena.economy], ["hud", arena.economy.view.hud if arena.economy and arena.economy.view else null], ["bar", ctl.ship_bar], ["pilot", ctl._pilot_hud]]:
		if o[1] == null:
			continue
		for p in o[1].get_property_list():
			if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.type != TYPE_OBJECT:
				out[o[0] + "." + p.name] = str(o[1].get(p.name)).left(400)
	out["me"] = str(arena.crew[1])
	out["Clarity"] = str([Clarity.gun_pov, Clarity.informed, Clarity.map_open, Clarity.modal_rect, Clarity.panel_size])
	out["help"] = str(ctl.get_tree().paused)
	out["shots"] = str(arena.get("shots").size() if arena.get("shots") is Array else 0)
	return out


func _diff(a: Dictionary, b: Dictionary) -> Array:
	return a.keys().filter(func(k): return a[k] != b.get(k) and not k in CLOCKS)


## The input events of a cap: "HOLD R", "W S", "CLICK", "MOUSE".
func _events(cap: String) -> Array:
	var out := []
	for w in cap.to_upper().replace("HOLD ", "").replace("RIGHT CLICK", "RIGHT_CLICK").replace("/", " ").split(" ", false):
		if w in ["CLICK", "RIGHT_CLICK", "MOUSE"]:
			out.append(w)
			continue
		var k := OS.find_keycode_from_string(w.capitalize())
		if k != KEY_NONE:
			out.append(k)
	return out


func _send(e, down: bool) -> void:
	if e is int:
		var ev := InputEventKey.new()
		ev.physical_keycode = e
		ev.keycode = e
		ev.pressed = down
		Input.parse_input_event(ev)
		return
	if e == "MOUSE":
		if down:
			for k in 6:
				var mv := InputEventMouseMotion.new()
				mv.relative = Vector2(25, 10)
				mv.position = get_viewport().get_visible_rect().size / 2.0
				ctl._unhandled_input(mv)   # a virtual screen has no captured mouse
				await get_tree().process_frame
		return
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_RIGHT if e == "RIGHT_CLICK" else MOUSE_BUTTON_LEFT
	mb.position = get_viewport().get_visible_rect().size / 2.0
	mb.pressed = down
	Input.parse_input_event(mb)


func _seats(s: Node, foe: Node) -> void:
	var bad := 0
	var n := 0
	var full: Array = Array(s.max_hp)
	var words := []
	ctl.said.connect(func(text): words.append(text))   # an answer in words is an answer
	for state in ["near", "hurt"] if "--row-quick" in OS.get_cmdline_user_args() else ["calm", "near", "hurt"]:
		for seat: String in Array(s.seat_of).filter(func(q): return q != "").reduce(func(l, q): return l if q in l else l + [q], ["helm"]):
			var setup := func() -> void:
				for k in full.size():
					s.set_module_hp(k, full[k] * (0.5 if state == "hurt" else 1.0))
				s.velocity = Vector3.ZERO
				s.ang_velocity = Vector3.ZERO
				s.target_id = 0
				ctl._lock_on = false
				Clarity.gun_pov = true   # Z may have left it at the window
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				var dir: Vector3 = -s.global_basis.z if seat == "helm" else ctl._aim_dir(s)
				foe.global_position = s.global_position + dir * (400.0 if state == "near" else 9000.0)
				foe.velocity = Vector3.ZERO
				for k in foe.max_hp.size():
					foe.set_module_hp(k, foe.max_hp[k])
				arena._put_in_seat(1, s.ship_id, seat)
				arena._sync_crew.rpc(arena.crew)
			setup.call()
			await _wait(1.2)
			var now := Engine.get_process_frames()
			var caps: Array = Clarity.caps_seen.keys().filter(func(c): return Clarity.caps_seen[c][0] >= now - 2)
			var where := {}
			for c in caps:
				where[c] = Clarity.caps_seen[c][1]
			for cap: String in caps:
				if cap.to_upper().contains("F1") or cap.to_upper().contains("ESC"):
					continue
				for e in _events(cap):
					n += 1
					var did := []
					for go in 3:
						setup.call()
						await _wait(0.4 + go * 1.2)   # what still moves from the key before may hide the answer
						var a := _all(s)
						await _wait(0.45)
						var noise := _diff(a, _all(s))
						var b := _all(s)
						words.clear()
						await _send(e, true)
						await _wait(0.45)
						did = _diff(b, _all(s)).filter(func(k): return not k in noise)
						_send(e, false)
						await _wait(0.25)
						for k in _diff(b, _all(s)):
							if not k in noise and not k in did:
								did.append(k)
						did.append_array(words)
						if not did.is_empty():
							break
					var shut: bool = Clarity.map_open or Clarity.modal_rect.has_area()
					if shut:   # leave the panel as one came
						_send(e, true)
						_send(e, false)
						await _wait(0.3)
					if "--row-list" in OS.get_cmdline_user_args() or did.is_empty():
						print("ROW %s seat %s, %s: [%s] %s in %s -> %s" % ["ok" if not did.is_empty() else "DEAD", seat, state, cap, e, where[cap], did.slice(0, 5)])
					bad += int(did.is_empty())
	print("ROW TRUTH seats %s, %d keys" % ["PASS" if bad == 0 else "FAIL: %d" % bad, n])
	get_tree().quit(0 if bad == 0 else 1)

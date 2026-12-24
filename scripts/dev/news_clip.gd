extends Node
## Dev: the sounds new in v0.20, as the pilot hears them. The game's own calls, staged times.
##   -- --offline --galaxy --lab-start=TYPE --pirates=0 --no-bot-teams --bots=1 --no-loading --news-clip=PART [--blind]
## PART: ring (white_hole: thrown rock comes, carries us; then one we miss in a gap),
##   merge (merging_bh: beside the gas ring, in it, then the merger from the rim),
##   halo (boson: beside a lump, in it, the collapse), load (--test-mode --my-ship=NAME instead of --galaxy: a warhead goes in; refused shots),
##   charges (the same: armed, let go early; armed, held, let go).

var arena: Node
var part := ""
var _s: Node
var _at := Vector3.INF


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--news-clip="):
			part = a.get_slice("=", 1)
		if a.begins_with("--mix-probe="):
			var probe: Node = load("res://scripts/dev/mix_probe.gd").new()
			probe.path = a.trim_prefix("--mix-probe=")
			add_child(probe)
	_go.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, true).timeout


func _say(t: String) -> void:
	print("NEWS CLIP %.1f s  %s" % [arena._time, t])


func _physics_process(_d: float) -> void:
	if _at != Vector3.INF and is_instance_valid(_s):
		_s.global_position = _at
		_s.velocity = Vector3.ZERO


## A place on this bearing, `rho` m out, where `ok` holds.
func _place(sys: Dictionary, rho: float, ok: Callable) -> Vector3:
	for k in 720:
		var a := k * TAU / 720.0
		var p := Vector3(cos(a), 0.0, sin(a)) * rho
		if ok.call(p):
			return sys.offset + p
	_say("NO SUCH PLACE")
	return sys.offset + Vector3(rho, 0, 0)


func _go() -> void:
	while _s == null:
		await get_tree().process_frame
		_s = arena.ships.get(arena._aboard())
	get_viewport().disable_3d = "--blind" in OS.get_cmdline_user_args()
	await _wait(2.0)
	for i in _s.types.size():
		_s.max_hp[i] *= 20.0
		_s.hp[i] = _s.max_hp[i]
	var g = arena.galaxy
	var sys: Dictionary = g.system(g.ship_system(_s)) if g else {}
	var ph = g.phenomena if g else null
	var R: float = GalaxyGen.radius_of(sys) if g else 0.0
	_say("%s in %s" % [_s.display_name(), "%s (%s), %.0f km" % [sys.name, sys.type, R / 1000.0] if g else "the test lab"])
	match part:
		"ring":
			_at = _place(sys, R * 0.3, func(p): return sys.get("storms", []).all(func(q): return p.distance_to(q.pos) > float(q.radius) + 3000.0))
			await _wait(1.0)
			ph._throw.rpc(int(sys.id), ph.clock())
			var t0: float = sys.thrown[-1]
			_at = _place(sys, R * 0.3, func(p): return not RockRing.misses(sys, t0, p, ph.clock()) and sys.get("storms", []).all(func(q): return p.distance_to(q.pos) > float(q.radius) + 3000.0))
			while RockRing.on(sys, _s.global_position - sys.offset, ph.clock()) < 0.0 and ph.clock() - t0 < 15.0:
				await _wait(0.1)
			_say("it is here: %s" % RockRing.line(g, _s))
			_at = Vector3.INF
			await _wait(6.0)
			_at = _place(sys, R * 0.3, func(p): return sys.get("storms", []).all(func(q): return p.distance_to(q.pos) > float(q.radius) + 3000.0))
			ph._throw.rpc(int(sys.id), ph.clock())
			var t1: float = sys.thrown[-1]
			_at = _place(sys, R * 0.3, func(p): return RockRing.misses(sys, t1, p, ph.clock()))
			_say("one that misses us")
			await _wait(11.0)
		"merge":
			var f: Dictionary = WindArm.of(sys)
			var mid: float = f.arm.band
			_at = _place(sys, mid * 0.6, func(p): return WindArm.at(f.arm, p, WindArm.clock) < 0.01)
			_say("beside the gas")
			await _wait(5.0)
			_at = _place(sys, mid, func(p): return WindArm.at(f.arm, p, WindArm.clock) > 0.95)
			_say("in the gas ring")
			await _wait(5.0)
			_at = sys.offset + Vector3(0, R * 0.05, R * 0.85)
			_say("out at the rim, the merger in 8 s")
			sys["merge_at"] = ph.clock() + 8.0
			await _wait(11.0)
		"halo":
			var f: Dictionary = sys.features.filter(func(q): return str(q.kind) == "boson_cloud")[0]
			_at = sys.offset + (f.pos as Vector3) + Vector3(0, float(f.radius) * 1.5, 0)
			_say("beside a lump")
			await _wait(4.0)
			_at = sys.offset + (f.pos as Vector3)
			_say("in it")
			await _wait(5.0)
			_say("the boson star collapses")
			ph._bosenova(sys)
			await _wait(8.0)
		"load":
			for i in _s.types.size():
				if Warhead.fits(_s, i):
					_say("a warhead goes in")
					Warhead.load_one(_s, i)
					break
			await _wait(4.0)
			var seat: String = arena.crew[1].seat
			_say("fire, all guns fine: '%s'" % RefusedShot.why(_s, seat))
			RefusedShot.press(_s, seat)
			await _wait(1.5)
			_s.stun[seat] = 5.0
			for k in 3:
				_say("fire while stunned: '%s'" % RefusedShot.why(_s, seat))
				RefusedShot.press(_s, seat)
				await _wait(0.6)
			await _wait(2.0)
		"charges":
			for hold in [3.0, Defs.DETONATE_HOLD + 5.0]:
				_say("K held for %.0f s, %d charges" % [hold, _s.count_alive("charge")])
				var ev := InputEventKey.new()
				ev.keycode = KEY_K
				ev.physical_keycode = KEY_K
				ev.pressed = true
				Input.parse_input_event(ev)
				await _wait(hold)
				ev = ev.duplicate()
				ev.pressed = false
				Input.parse_input_event(ev)
				_say("let go")
				await _wait(4.0)
	print("NEWS CLIP DONE")
	get_tree().quit()

extends Node
## Dev: the sounds new in v0.20, as the pilot hears them. The game's own calls, staged times.
##   -- --offline --galaxy --lab-start=TYPE --pirates=0 --no-bot-teams --bots=1 --no-loading --news-clip=PART [--blind]
## PART: ring (white_hole: thrown rock comes, carries us; then one we miss in a gap),
##   merge (merging_bh: beside the gas ring, in it, then the merger from the rim),
##   halo (boson: beside a lump, in it, the collapse), load (--test-mode --my-ship=NAME instead of --galaxy: a warhead goes in; refused shots),
##   charges (the same: armed, let go early; armed, held, let go),
##   alone (the same: the helm left for the floor and for a gun; a crewmate hired, at work, shot. --hired-only, --helm-only: one half, --fight: guns go off 120 m away),
##   end-win, end-lose (--galaxy --economy: a Core's last 31 s, the end; --volley: three guns beside you with each of the first cracks),
##   core-60, theirs-60 (the same: a Core is taken with 75 s left, ours or theirs; --no-shots: without the guns),
##   rock (--lab-start=shattered: a run into standing rock, slower, still, on foot), broken (--lab-start=shattered: up to a half, between them; --fight: guns, a cloak, --bare: without the place),
##   horns (as load: the last warning beside the other alarms and the winners' horn), dry (as load: the guns of your station run empty), knock (as load: a friend asks for our station), beam (as load: a tractor takes us again and again),
##   disc (--my-ship and --enemy-ship=Sawfish: a saw arm is shot off, its disc sails away; --fight),
##   bears (as load, --enemy-ship: a gunner on foot, their gun bears again; --fight),
##   alarms (as load, --enemy-ship: fire, hole, reactor, low energy, then their ship; --fight),
##   end-out (the same with --teams=4: your team is out first, then the others until one has won),
##   post (--galaxy --economy: a field post's kit, unfolding, an addition, seen from outside, its two pieces of news),
##     post --fight: it unfolds, a fight begins, both pieces of news come with a volley beside you,
##   deals (the same, drawn: trade, a print and refusals at the yard, the builder's refusals, undo, redo, then an attack that calls you back),
##   lost (as load: parts and a shield break at a friend's and at an enemy's; an enemy, a friend, then two friends close together are lost),
##   sides (as load: hits from ahead, the right, behind, the left; our shield goes down and comes back),
##   roof (the same: at an Outpost's roof guns, the last hard shells, weak bolts, a shell is back),
##   free (the same: a tractor lets go), command (your Outpost's command deck falls), grow (your ship is changed at the dock),
##   piled (as load: thuds of hits on us alone, nine together, with an own part's break, with the hull alarm; launches near and far),
##   bed (as load: our ship's hum at a seat, in cruise, on foot, and what must be heard over it),
##   fab (the same: a fabricator at work, its tray, the switch, a plate, a strange warhead), people (the same: hole, hatch, a person's steps, the view, a cargo bay breaks).

var arena: Node
var part := ""
var _s: Node
var _at := Vector3.INF
var _beams := []            # [ship, what its tractor holds], kept so each frame
var _go_on := Vector3.INF    # held speed, m/s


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
	for b in _beams:
		b[0].tractor_on = b[1]
	if _go_on != Vector3.INF and is_instance_valid(_s):
		_s.velocity = _go_on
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
		"alone":
			if "--fight" in OS.get_cmdline_user_args():
				_shots()
			_s.set_meta("crew_rule", true)
			var helm := ShipInterior.tile_center(ShipInterior.seat_tile(_s, "helm"))
			for seat in ([] if "--hired-only" in OS.get_cmdline_user_args() else ["", "gun1"]):
				if seat == "":
					_say("the pilot stands up, on foot beside the helm")
					arena._put_on_foot(1, _s.ship_id, helm)
				else:
					_say("the pilot goes to %s" % seat)
					arena._put_in_seat(1, _s.ship_id, seat)
				arena._sync_crew.rpc(arena.crew)
				var on0: Array = Array(_s.online)
				await _wait(1.0)
				_say("will go off, and works: %s" % [Autopilot.off_next(_s).map(func(i): return _s.types[i])])
				await _wait(Defs.CP_HOLD_SECONDS + 1.0)
				_say("went off: %s" % [range(_s.types.size()).filter(func(i): return on0[i] == 1 and _s.online[i] != 1).map(func(i): return _s.types[i])])
				_say("back at the helm")
				arena._put_in_seat(1, _s.ship_id, "helm")
				arena._sync_crew.rpc(arena.crew)
				await _wait(2.5)
			if "--helm-only" in OS.get_cmdline_user_args():
				print("NEWS CLIP DONE")
				get_tree().quit()
				return
			arena._put_on_foot(1, _s.ship_id, helm)
			arena._sync_crew.rpc(arena.crew)
			await _wait(1.0)
			_say("a crewmate is hired")
			_s.crew_drones = 1
			for i in _s.types.size():
				if _s.store_max[i] > 0.0:
					_s.store[i] = _s.store_max[i] * 0.2
			await _wait(0.4)
			arena._put_on_foot(1, _s.ship_id, _s.house_drones[-1].at)   # where it works: walls take its sounds
			arena._sync_crew.rpc(arena.crew)
			for k in 5:
				await _wait(1.0)
				if k % 4 == 0 and _s.house_drones.has(-1):
					_say("it is %.0f m from me, load %s" % [(_s.house_drones[-1].at as Vector3).distance_to(arena.avatar_pos[1][1]), BayDrones._minds(_s).get(-1, {}).get("load", {})])
			var guns: Array = CrewDrones.guns(_s)
			_say("told to sit at %s" % guns[0])
			CrewDrones.give(arena, _s, 0, guns[0])
			await _wait(12.0)
			_say("sits: %s; it is shot at its gun" % _s.hand_seats)
			arena.hurt_drone(_s, guns[0], 999.0)
			await _wait(3.0)
			_s.crew_drones = 2
			_say("a second one is hired")
			await _wait(3.0)
			_say("it dies on its feet")
			if _s.house_drones.has(-2):
				BayDrones.hurt(arena, _s, -2, 999.0, 0)
			await _wait(3.0)
		"end-win", "end-lose", "core-60", "theirs-60":
			var rules = arena.match_rules
			var mine: int = _s.team
			var t: int = 1 - mine if part in ["end-win", "theirs-60"] else mine
			var short := part.ends_with("-60")
			_shots()
			_at = _s.global_position
			await _wait(1.0)
			_say("%s breaks in %d s" % ["our Core" if t == mine else "their Core", 75 if short else 31])
			rules.cores[t].merge({"state": "captured", "holder": 1 - t, "countdown": 75.0 if short else 31.0}, true)
			if short:
				rules._core_sound(t, "core_grab", "core_taken", 1 - t, t)
				await _wait(48.0)   # the 60 s, the second reveal does not come before the end
				_say("%.0f s left" % rules.cores[t].countdown)
				print("NEWS CLIP DONE")
				get_tree().quit()
				return
			while rules.winner == -2:
				var c: float = rules.cores[t].get("countdown", 0.0)
				await get_tree().process_frame
				if "--volley" in OS.get_cmdline_user_args():
					for m in [30.0, 20.0, 10.0]:
						if c > m and rules.cores[t].get("countdown", 0.0) <= m:
							_say("a volley beside us, %.0f s left" % m)
							for k in 3:
								Sfx.play("cannon_fire_m", _s.global_position + Vector3(20, 0, 8 * k))
			_say("the match is over, team %d wins" % rules.winner)
			await _wait(12.0)
		"end-out":
			var rules = arena.match_rules
			_shots()
			_at = _s.global_position
			await _wait(1.0)
			for t: int in [_s.team] + range(rules.teams).filter(func(q): return q != _s.team).slice(1):
				_say("team %d's Core breaks in 2 s" % t)
				var by: int = range(rules.teams).filter(func(q): return q != t and not rules.out.has(q))[0]
				rules.cores[t].merge({"state": "captured", "holder": by, "countdown": 2.0}, true)
				await _wait(14.0 if t == _s.team else 5.0)
			_say("the match is over, team %d wins" % rules.winner)
			await _wait(10.0)
		"rock":
			var c: Dictionary = sys.features.filter(func(q): return q.has("split"))[0].split
			var from: Vector3 = c.at + c.side * 35000.0
			while not g.belts.stand_at(int(sys.id), from).is_empty():
				from -= c.dir * 500.0
			from += sys.offset - c.dir * 1500.0
			var inward: Vector3 = c.dir
			_at = from
			await _wait(3.0)
			_at = Vector3.INF
			_say("a run at 3000 m/s into the belt, 1.5 km ahead")
			_s.velocity = inward * 3000.0
			for k in 14:
				await _wait(1.0)
				_say("%.0f m/s, in rock: %s" % [_s.velocity.length(), not g.belts.stand_at(int(sys.id), _s.global_position - sys.offset).is_empty()])
			for v in [200.0, 60.0, 5.0]:
				_go_on = inward * v
				_say("%.0f m/s" % v)
				await _wait(5.0)
			_go_on = inward * 700.0
			arena._put_on_foot(1, _s.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_s, "helm")))
			arena._sync_crew.rpc(arena.crew)
			_say("700 m/s, but the pilot is on foot")
			await _wait(5.0)
			arena._put_in_seat(1, _s.ship_id, "helm")
			arena._sync_crew.rpc(arena.crew)
			_say("at the helm again; our own hull is hit in 1 s")
			await _wait(1.0)
			for snd in ["hit_hull", "alarm_hit_on_you", "hull_wave"]:
				_say(snd)
				if snd == "hit_hull":
					Sfx.play(snd, _s.global_position)
				else:
					Sfx.ui(snd, Sfx.level(snd) + 4.0)
				await _wait(3.0)
		"broken":
			var c: Dictionary = sys.features.filter(func(q): return q.has("split"))[0].split
			var bare := "--bare" in OS.get_cmdline_user_args()
			if bare:
				g.get_node("RockSound").queue_free()
				SpaceSound.beds_off.append("sp_broken_loop")
			for far in ([] if bare else [22000.0, 14000.0, 8000.0]):
				_at = sys.offset + c.at + c.dir * far
				_say("%.0f km before the gap, level %.2f" % [far / 1000.0, RockSound.half_at(sys, _at - sys.offset)[1]])
				await _wait(6.0)
			_at = sys.offset + c.at
			_say("between the halves, level %.2f" % RockSound.half_at(sys, _at - sys.offset)[1])
			await _wait(4.0 if bare else 45.0)
			if "--fight" in OS.get_cmdline_user_args():
				for snd in [["cloak_go", 150.0], ["cloak_back", 150.0], ["warhead_load", 0.0], ["ui_volley_ready", 0.0], ["jump_charge_loop", 250.0], ["warhead_doors_loop", 150.0], ["cannon_fire_m", 300.0], ["core_crack", 0.0], ["rocket_rattle", 0.0]]:
					if Sfx.stream(snd[0]) == null:
						_say("no sound %s" % snd[0])
						continue
					_say("%s, %.0f m" % snd)
					if str(snd[0]).ends_with("_loop"):
						var there := Node3D.new()
						_s.add_child(there)
						there.position = Vector3(snd[1], 0, 0)
						Sfx.loop(snd[0], there)
						await _wait(4.0)
						there.queue_free()
						continue
					if snd[1] > 0.0:
						Sfx.play(snd[0], _s.global_position + Vector3(snd[1], 0, 0))
					else:
						Sfx.ui(snd[0], Sfx.level(snd[0]) + 4.0)
					await _wait(4.0)
		"horns":   # the last warning beside the winners' horn and the other alarms aboard
			for snd in ["alert_end", "alert_breach", "alert_end", "alert_fire", "alert_end", "alert_reactor", "alert_end", "match_win"]:
				_say(snd)
				Sfx._alert_ms.clear()
				if snd == "match_win":
					Sfx.ui(snd, Sfx.level(snd) + 4.0)
				else:
					Sfx.alert(snd)
				await _wait(3.0)
			await _wait(9.0)
		"beam":   # their beam slips and takes us again every 6 s: told at 0 and at 24 s
			var foe: Node = arena.ships.values().filter(func(o): return o.team != _s.team and o.alive)[0]
			for k in 6:
				_say("the beam takes hold")
				for f in 15:   # 5 s of it
					foe.tractor_on = "ship:%d" % _s.ship_id
					await _wait(0.33)
				foe.tractor_on = ""
				await _wait(1.0)
		"knock":   # at a gun: a friend asks, takes it back, asks again; then two seconds after a volley beside us
			arena._put_in_seat(1, _s.ship_id, "gun1")
			for k in 3:
				if k == 2:
					for q in 3:
						Sfx.play("cannon_fire_m", _s.global_position + Vector3(20, 0, 8 * q))
				_say("a friend asks for our station")
				arena.crew[1]["asked"] = {"by": 2, "seat": "gun1"}
				arena.seat_asks[[2, 1]] = arena._time
				var t0 := _s.get_tree().get_frame()
				while _s.get_tree().get_frame() - t0 < 60:   # SeatSwap takes a question back whose asker is not there
					arena.crew[1]["asked"] = {"by": 2, "seat": "gun1"}
					await _s.get_tree().process_frame
				arena.crew[1].erase("asked")
				await _wait(2.0)
		"dry":   # our guns run empty at the helm, are filled, run empty again; then at a gun
			var full: Array = Array(_s.store)
			for seat: String in ["helm", "gun1"]:
				if not seat in _s.seats():
					continue
				arena._put_in_seat(1, _s.ship_id, seat)
				arena._sync_crew.rpc(arena.crew)
				for k in 2:
					for i in full.size():
						_s.store[i] = full[i]
					await _wait(2.0)
					_say("%s: every gun runs empty" % seat)
					for i in full.size():
						if Defs.MODULES[_s.types[i]].has("weapon") or i == preload("res://scripts/combat/supply.gd").cockpit_of(_s):
							_s.store[i] = 0.0
					await _wait(1.0)
					_say("the station says '%s', of %d guns" % [preload("res://scripts/clarity/volley_bar.gd").seat_out(_s, seat), range(_s.types.size()).filter(func(i): return ControlLinks.gun_seat(_s, i, _s.control_guns) == seat and Defs.MODULES[_s.types[i]].has("weapon")).size()])
					await _wait(2.0)
		"disc":   # a saw's arm is shot off twice: 40 m from us, then 15 m; then our own
			if "--fight" in OS.get_cmdline_user_args():
				_shots()
			var foe: Node3D = arena.ships.values().filter(func(t): return t.team != _s.team)[0]
			for who: Array in [[foe, 60.0], [foe, 30.0], [_s, 200.0]]:
				var saw: int = Array(who[0].types).find("saw")
				if saw < 0:
					_say("no saw on %s" % who[0].name)
					continue
				foe.global_position = _s.global_position + _s.global_basis * Vector3(who[1], 0, 0)
				who[0].set_module_hp(saw, who[0].max_hp[saw])
				await _wait(3.0)
				_say("a saw's arm is shot off, %s" % ("our own" if who[0] == _s else "%d m away" % who[1]))
				who[0].set_module_hp(saw, 0.0)
				await _wait(4.0)
		"bears":
			if "--fight" in OS.get_cmdline_user_args():
				_shots()
			var helm := ShipInterior.tile_center(ShipInterior.seat_tile(_s, "helm"))
			var idle: IdleGun = arena.controller._volley_bar.idle
			arena._put_on_foot(1, _s.ship_id, helm)
			arena._sync_crew.rpc(arena.crew)
			await _wait(3.0)
			_s.set_meta("foe_hit_t", Defs.game_time() + 300.0)
			for t in arena.ships.values():
				if t.team != _s.team and t.alive:
					_s.target_id = t.ship_id
					for d: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
						t.global_position = _s.global_position + _s.global_basis * d * 150.0
						if IdleGun.bears(arena, _s, "gun1") == 1:
							break
			_say("the gun bears: %d" % IdleGun.bears(arena, _s, "gun1"))
			for k in 3:
				if idle != null:
					idle._seat = [_s.ship_id, "gun1"]
					idle._passed = true
					idle._told = k == 2
					idle._good = 0.0
				_say("up from GUN 1, it bears again%s" % (" (told already)" if k == 2 else ""))
				await _wait(4.0)
			_say("our reactor falls to a quarter, we are on foot")
			for i in _s.types.size():
				if Defs.family(_s.types[i]) == "reactor":
					_s.set_module_hp(i, _s.max_hp[i] * 0.25)
			await _wait(3.0)
			for snd in ["door", "low_air", "footstep_metal"]:
				_say(snd)
				Sfx.play(snd, get_viewport().get_camera_3d().global_position, -4.0) if snd == "footstep_metal" else Sfx.ui(snd, Sfx.level(snd) + 4.0)
				await _wait(2.5)
		"alarms":
			var fight := "--fight" in OS.get_cmdline_user_args()
			if fight:
				_shots()
			var mine: Array = ShipInterior.tiles(_s).keys().filter(func(t): return ShipInterior.walkable(_s, t))
			var foe: Node = arena.ships.values().filter(func(o): return o.team != _s.team and o.alive)[0]
			for step: Array in [["a fire", "fires", mine[0], 7.0], ["the fire is in a second room", "fires", mine[-1], 4.0], ["a hole", "breaches", mine[mine.size() / 2], 8.0], ["a second hole", "breaches", mine[mine.size() / 3], 5.0]]:
				_say(step[0])
				if fight:
					for k in 3:
						Sfx.play("cannon_fire_m", _s.global_position + Vector3(20, 0, 8 * k))
				var d: Dictionary = _s.get(step[1]).duplicate()
				d[step[2]] = 0.6 if step[1] == "fires" else 0.0
				_s.set(step[1], d)
				await _wait(step[3])
			_s.fires = {}
			_s.breaches = {}
			for i in _s.types.size():
				if Defs.family(_s.types[i]) == "reactor":
					_say("the reactor falls to a quarter")
					_s.set_module_hp(i, _s.max_hp[i] * 0.25)
			await _wait(5.0)
			for i in _s.types.size():   # a second one would keep the plate away
				if Defs.family(_s.types[i]) == "reactor":
					_s.set_module_hp(i, _s.max_hp[i])
			var brain := NearEnd.last_of(_s, "brain")
			for f: float in [0.5, 0.25]:
				_say("the last bridge falls to %d %%" % roundi(100.0 * f))
				_s.set_module_hp(brain, _s.max_hp[brain] * f)
				await _wait(7.0)
			_say("low energy")
			Sfx.alert("low_energy")
			await _wait(5.0)
			_say("aboard their ship, a fire and a hole there: nothing may ring")
			arena._put_on_foot(1, foe.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(foe, "helm")))
			arena._sync_crew.rpc(arena.crew)
			await _wait(2.0)
			var theirs: Array = ShipInterior.tiles(foe).keys().filter(func(t): return ShipInterior.walkable(foe, t))
			foe.fires = {theirs[-1]: 0.6}
			foe.breaches = {theirs[0]: 0.0}
			await _wait(4.0)
		"post":
			await _post()
		"losses":
			await _losses()
		"bed":
			await _bed()
		"piled":
			await _piled()
		"free":
			await _free()
		"command":
			await _command()
		"roof":
			await _roof()
		"grow":
			await _grow()
		"fab":
			await _fab()
		"lookout":   # the two that must not be taken for each other, twice
			for k in 2:
				for row in [[Roof.raid_words(2, "Vasni"), "gate_seen"], ["YOUR BASE IS UNDER ATTACK", "base_blow"]]:
					arena.news_to(int(_s.team), row[1])
					_say("%s: rings %s" % [row[0], Sfx.news_last])
					await _wait(4.0)
		"deals":
			await _deals()
		"lost":
			await _lost()
		"beaten":
			await _beaten()
		"ash":
			await _ash(ph)
		"wakes":
			await _star_wakes(ph)
		"warms":
			await _star_warms(ph)
		"starturn":
			await _star_turn()
		"wreck":
			await _wreck()
		"loose":
			await _loose()
		"mates":
			await _mates()
		"vault":
			await _vault()
		"lid":
			await _lid()
		"steps":
			await _steps()
		"yours":
			await _yours()
		"aboard":
			await _on_foot()
		"hands":
			await _hands()
		"sides":
			await _sides()
		"people":
			var helm := ShipInterior.tile_center(ShipInterior.seat_tile(_s, "helm"))
			arena._put_on_foot(1, _s.ship_id, helm)
			arena._sync_crew.rpc(arena.crew)
			await _wait(2.0)
			for snd in ["step_out", "eva_out", "step_in", "eva_in"]:
				_say("you: %s" % snd)
				arena.board_heard(snd, _s.ship_id, helm, 1, 0.0)
				await _wait(2.0)
			_say("somebody else, 9 m away: step_in")
			arena.board_heard("step_in", _s.ship_id, helm + Vector3(9, 0, 0), 0, 0.0)
			await _wait(2.0)
			_say("a person walks beside us")
			for k in 5:
				Sfx.play("footstep_metal", get_viewport().get_camera_3d().global_position, -4.0)
				await _wait(0.5)
			_say("the control room looks from another gun")
			Sfx.ui("view_moves", Sfx.level("view_moves") + 4.0)
			await _wait(2.0)
			for i in _s.types.size():
				if Defs.family(_s.types[i]) == "cargo":
					var st = arena.economy.store()
					st.put(_s, "ferrite", 9999.0)
					_say("a cargo bay breaks, goods aboard: %s" % [st.store(_s.ship_id)])
					_s.damage_module(i, _s.max_hp[i] * 2.0, 0.0, arena)
					break
			await _wait(4.0)
	print("NEWS CLIP DONE")
	get_tree().quit()


func _post() -> void:
	var e = arena.economy
	var posts: FieldPosts = e.posts
	var g = arena.galaxy
	var home: Node = e.yard_of(int(_s.team))
	var sys: int = g.ship_system(home)
	e.set_materials(home, {"ferrite": 900.0, "volatiles": 500.0})
	e.clear_materials(_s)
	posts.kits[home.ship_id] = 1
	_at = home.global_position + home.global_basis.x * (home.radius + 30.0)
	g.place(_s, sys, _at)
	await _wait(3.0)
	_say("the kit comes aboard: '%s'" % posts.load_kit(_s))
	await _wait(3.0)
	for k in 400:
		var at: Vector3 = home.global_position + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (2000.0 + 150.0 * k)
		if posts.refusal(_s.team, at, sys) == "":
			_at = at
			break
	g.place(_s, sys, _at)
	await _wait(2.0)
	var p := posts.unfold(_s)
	if "--foe" in OS.get_cmdline_user_args():   # as an enemy 80 m off its hull hears it
		var them: int = arena.spawn_design(_s.team, "Dart", _at + Vector3(0, 40, 0), 0.0, 0, DesignLib.get_design("Dart"), sys)
		p.get_meta("post").carrier = them
		_s.team = 1 - _s.team
		_at = p.global_position + Vector3(0, p.radius + 80.0, 0)
		_say("an enemy sees it unfold, %.0f m from its hull" % 80.0)
		await _wait(20.0)
		return
	_say("it unfolds")
	if "--fight" in OS.get_cmdline_user_args():
		await _wait(8.0)
		_say("a fight begins 120 m off")
		_shots()
		await _wait(10.0)
		for snd in ["post_blow", "post_silent", "", "base_blow"]:
			_say("three guns beside us, news: '%s'" % snd)
			for k in 3:
				Sfx.play("cannon_fire_m", _s.global_position + Vector3(20, 0, 8 * k))
			if snd != "":
				arena.news_to(_s.team, snd)
			await _wait(0.15)
			_say("rockets on their way to us")
			Sfx.ui("rocket_rattle", -3.0)
			await _wait(4.85)
		return
	await _wait(12.0)
	_say("we fly off")
	_at += Vector3(0, 0, 330)
	await _wait(5.0)
	_say("and come back")
	_at -= Vector3(0, 0, 330)
	while p.get_meta("post").kit:
		await _wait(0.1)
	_say("it stands")
	await _wait(4.0)
	e.set_materials(p, {"ferrite": 900.0, "volatiles": 500.0})
	_say("an addition: %s" % posts.buy(p, "storage"))
	while not p.get_meta("post").todo.is_empty():
		await _wait(0.1)
	_say("it is built")
	await _wait(4.0)
	_say("news: under attack")
	arena.news_to(_s.team, "post_blow")
	await _wait(4.0)
	_say("news: silent")
	arena.news_to(_s.team, "post_silent")
	await _wait(4.0)


func _fab() -> void:
	var s: Node = arena.ships[arena.spawn_design(_s.team, "Fabricator test", _s.global_position + Vector3(0, 900, 0), 0.0, 0, FabShots.design(), int(_s.system))]
	await _wait(0.5)
	var i: int = s.types.find(Fabricator.PART)
	var beside: Vector3 = ShipInterior.tile_center(FabShots.ROOM[2]).lerp(ShipInterior.tile_center(FabShots.ROOM[3]), 0.5)
	arena._put_on_foot(1, s.ship_id, beside)
	arena._sync_crew(arena.crew)
	arena.controller._walk_pos = beside
	await _wait(2.0)
	Storage.current.put(s, "ferrite", 200)
	Fabricator.bring(s, i, "neutronium", 2)
	_say("the fabricator works, we stand beside it")
	await _wait(10.0)
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew(arena.crew)
	_say("we sit at the helm, %.0f m away" % s.cell_pos(i).distance_to(arena._ear_in(s)))
	while int(Fabricator.state(s, i).out) == 0:
		await _wait(0.1)
	_say("it is ready")
	await _wait(3.0)
	arena._put_on_foot(1, s.ship_id, beside)
	arena._sync_crew(arena.crew)
	await _wait(1.0)
	Fabricator.fetch(s, i, "plate", 1)
	_say("the switch at the machine: %s" % Fabricator.switch(s, i))
	arena._shells_switched.rpc(s.ship_id, FabGear.pack(s), 1)
	await _wait(2.0)
	for k in s.types.size():
		if FabGear.takes(s, k, FabGear.PLATE):
			_say("a plate is bolted on: %d" % FabGear.fit(s, k))
			break
	await _wait(3.0)
	_say("a strange warhead goes into its launcher")
	arena.board_heard("warhead_load", s.ship_id, s.cell_pos(i), 0, 0.0)
	await _wait(3.0)


## A fight goes on somewhere near, so that one hears it sink away.
func _shots() -> void:
	if "--no-shots" in OS.get_cmdline_user_args():
		return
	var dice := RandomNumberGenerator.new()   # the same guns in every take
	dice.seed = 7
	while is_inside_tree():
		Sfx.play(["cannon_fire_m", "laser_fire_m", "hit_hull"][dice.randi() % 3], _s.global_position + Vector3(120, 0, 0))
		await _wait(0.6)


## The yard's and the builder's answers, asked for as their buttons do.
func _deals() -> void:
	var econ: Node = arena.economy
	econ.merchants.scrip[_s.team] = 300.0
	for row in [["buy 50 Ferrite", 50.0, true], ["sell 50 Ferrite", 50.0, false], ["buy all the Scrip gives", 90000.0, true], ["buy more", 50.0, true]]:
		_say(row[0])
		econ.request_home_trade.rpc_id(1, "ferrite", row[1], row[2])
		await _wait(2.0)
	_say("print a Dart")
	econ.ask_print("Dart")
	await _wait(2.0)
	_say("print a ship nobody has: refused")
	econ.request_print.rpc_id(1, "No such ship")
	await _wait(2.0)
	var mb: MatchBuilder = MatchBuilder.of(arena)
	_say("open the builder: %s" % mb.open("Dart"))
	await _wait(2.0)
	var b = mb.builder
	b._delete()
	_say("delete a preset: refused")
	await _wait(2.0)
	b._snapshot()
	b._remove(b.cells.keys()[0])
	_say("take a part away")
	await _wait(1.5)
	_say("undo")
	b._do_undo()
	await _wait(1.5)
	_say("redo")
	b._do_redo()
	await _wait(2.5)
	_say("three guns fire at our ship while we design")
	_s.set_meta("foe_hit_t", Defs.game_time())
	mb._hurt_t = mb._clock
	for q in 3:
		Sfx.play("cannon_fire_m", _s.global_position + Vector3(20, 0, 8 * q))
	for k in 30:
		_s.set_meta("foe_hit_t", Defs.game_time())
		mb._hurt_t = mb._clock
		await _wait(0.1)
	await _wait(3.0)


func _spawn(team: int, at: Vector3) -> Node:
	var id: int = arena.spawn_design(team, "Ranger", at, 0.0, 0, {}, int(_s.system))
	var s: Node = arena.ships[id]
	s.set_meta("lab_crew", "empty")
	return s


func _gone(s: Node) -> void:
	s.alive = false
	s.destroyed.emit(s)
	await _wait(0.1)
	if is_instance_valid(s) and s.wreck >= 0.0:   # it would have stayed as a wreck
		arena._ship_blows(s)


func _lost() -> void:
	var c: Vector3 = _s.global_position
	var f: Vector3 = -_s.global_basis.z
	var r: Vector3 = _s.global_basis.x
	var team := int(_s.team)
	var ally := _spawn(team, c + f * 350.0 + r * 120.0)
	var foe := _spawn(1 - team, c + f * 350.0 - r * 120.0)
	var two := [_spawn(team, c + f * 500.0 + r * 200.0), _spawn(team, c + f * 500.0 - r * 200.0)]
	await _wait(3.0)
	for row in [["a friend's", ally, 1 - team], ["an enemy's", foe, team]]:
		for part in ["cannon", "laser"]:
			var i: int = row[1].types.find(part)
			_say("%s %s breaks" % [row[0], part])
			arena._impact(row[1].to_global(row[1].cell_pos(i)), arena.IMPACT_HULL, 9999, row[2], "", row[1].ship_id, i, 100.0, true, "cannon")
			await _wait(1.5)
		_say("%s shield goes down" % row[0])
		arena._impact(row[1].global_position, arena.IMPACT_SHIELD, 9999, row[2], "", row[1].ship_id, -1, 100.0, true, "cannon")
		await _wait(2.0)
	_say("an ENEMY is lost")
	_gone(foe)
	await _wait(9.0)
	_say("a FRIEND is lost")
	_gone(ally)
	await _wait(9.0)
	_say("two FRIENDS are lost, half a second apart")
	_gone(two[0])
	await _wait(0.5)
	_gone(two[1])
	await _wait(11.0)


## Most ships stay as a wreck and blow a minute later: one stroke for a friend's,
## at its loss and not at the blast; none for an enemy's; none for your own.
func _wreck() -> void:
	var c: Vector3 = _s.global_position
	var f: Vector3 = -_s.global_basis.z
	var r: Vector3 = _s.global_basis.x
	var ally := _spawn(int(_s.team), c + f * 350.0 + r * 120.0)
	var foe := _spawn(1 - int(_s.team), c + f * 350.0 - r * 120.0)
	await _wait(3.0)
	for row in [["an ENEMY", foe], ["a FRIEND", ally], ["YOUR OWN ship", _s]]:
		_say("%s loses the bridge" % row[0])
		_no_bridge(row[1])
		await _wait(6.0)
		if is_instance_valid(row[1]) and row[1].wreck > 0.0:
			_say("the wreck of %s blows" % row[0])
			row[1].wreck = 0.1
		else:
			_say("no wreck of %s" % row[0])
		await _wait(8.0)


## An enemy you beat stays as a wreck: its machines run down, near, farther off, under
## your guns; and a friend's beside them, which has its bell instead.
func _beaten() -> void:
	var c: Vector3 = _s.global_position
	var f: Vector3 = -_s.global_basis.z
	var r: Vector3 = _s.global_basis.x
	var foes := 1 - int(_s.team)
	for row in [["an ENEMY 300 m off", foes, 300.0, false], ["an ENEMY 700 m off", foes, 700.0, false], ["an ENEMY 300 m off, our guns firing", foes, 300.0, true], ["a FRIEND 300 m off", int(_s.team), 300.0, false]]:
		var o := _spawn(row[1], c + f * row[2] + r * 40.0)
		await _wait(2.0)
		_say("%s becomes a wreck" % row[0])
		_no_bridge(o)
		for k in 6:
			if row[3]:
				for i in _s.types.size():
					if Defs.MODULES[_s.types[i]].has("weapon"):
						Sfx.weapon(_s.types[i], _s.to_global(_s.cell_pos(i)))
			await _wait(1.0)
		o.visible = false


## A flare star's ash rolls over us: from 18 s before it is here until it has gone;
## in the middle our guns fire, then grit on the hull to compare.
func _ash(ph: Node) -> void:
	var sys: Dictionary = arena.galaxy.data.systems.filter(func(x): return AshFront.here(x))[0]   # --system-types=common,flare,common
	arena.galaxy.place(_s, int(sys.id), sys.offset + Vector3(0, 9000, 0))
	await _wait(1.0)
	ph._events["%d:flare" % sys.id] = {"next": INF, "warned": false}
	ph.blow_ash(sys)
	var t0: float = float(sys.ash.t0) - 60.0   # it is well out already
	ph._ash_rpc.rpc(int(sys.id), t0, int(sys.ash.n))
	var f := AshFront.at_time(sys, ph.clock())
	var out := Vector3(cos(f.ang), 0.0, sin(f.ang))
	var w: float = 0.9 * float(f.half)
	_at = sys.offset + out * (float(f.r) + w + 18.0 * float(f.speed))
	_s.look_at(_at - out * 1000.0, Vector3.UP)
	_say("the ash is 18 s off, it lasts %.0f s over us" % (2.0 * w / float(f.speed)))
	await _wait(18.0)
	_say("it is here")
	await _wait(5.0)
	_say("our guns fire in it")
	for k in 6:
		for i in _s.types.size():
			if Defs.MODULES[_s.types[i]].has("weapon"):
				Sfx.weapon(_s.types[i], _s.to_global(_s.cell_pos(i)))
		await _wait(1.0)
	_say("quiet again")
	await _wait(4.0)
	ph._ash_rpc.rpc(int(sys.id), float(sys.ash.t0) - (AshFront.passes_in(sys, _at - sys.offset, ph.clock()) - 22.0), int(sys.ash.n))
	_say("22 s until it has rolled past: %s" % AshFront.plate(arena.galaxy, _s))
	await _wait(24.0)
	_say("it is gone")
	await _wait(3.0)
	var grit := AudioStreamPlayer.new()
	grit.stream = Sfx.stream("sp_dust_loop")
	grit.bus = Sfx.cat_bus("space", Sfx.BUS_OUT)
	grit.volume_db = float(SpaceSound.BEDS.sp_dust_loop) + 20.0 * log(30.0 / SpaceSound.NEAR) / log(10.0) - 3.0   # as SpaceSound._drive; a plain player is 3 dB louder on two channels
	add_child(grit)
	grit.play()
	_say("to compare: the grit of a dust cloud at its loudest")
	await _wait(5.0)
	grit.queue_free()


## Our shots on a sleeping star from 450 m, then in its light a Ranger is in sight at 8.6 km and
## closes in after 10 s, another after 40 s (flags as "wakes").
func _star_warms(ph: Node) -> void:
	var sys: Dictionary = arena.galaxy.data.systems.filter(func(x: Dictionary) -> bool: return x.has("wake"))[0]
	var w: Dictionary = sys.wake[0]
	var star: Vector3 = sys.offset + w.at
	var side: Vector3 = (sys.offset - star).normalized()
	_s.set_meta("bots_gone", true)
	for off: float in [450.0]:
		_at = star + side * off
		arena.galaxy.place(_s, int(sys.id), _at)
		_s.look_at(star, Vector3.UP)
		w["hurt"] = 0.0
		await _wait(4.0)
		_say("our guns on the star, %d m off" % int(off))
		for k in 12:   # below what wakes it
			WakeStar.hit(ph, int(sys.id), 0, WakeStar.NEED / 13.0)
			arena._impact.rpc(star + side * WakeStar.R, arena.IMPACT_ROCK, _s.ship_id, _s.team, "helm", 0, -1, 10.0, false, "laser")
			await _wait(0.5)
		_say("%d %% warm" % int(100.0 * float(w.hurt) / WakeStar.NEED))
	w["t0"] = ph.clock() - 20.0
	w["told"] = w.t0
	for late: float in [10.0, 40.0]:
		_at = star + side * 5000.0
		arena.galaxy.place(_s, int(sys.id), _at)
		await _wait(3.0)
		_say("a Ranger 8.6 km off in our light, near after %d s" % int(late))
		var foe: Node = arena.ships[arena.spawn_ship_at(1 - int(_s.team), "Ranger", DesignLib.get_design("Ranger"), _at + side.cross(Vector3.UP).normalized() * 8600.0, 0.0, int(sys.id))]
		foe.set_meta("bots_gone", true)
		foe.set_meta("tutorial_safe", true)
		var way := side.cross(Vector3.UP).normalized()
		var end: float = arena._time + late + 6.0
		var said := false
		while arena._time < end:
			var near: bool = arena._time > end - 6.0
			if near and not said:
				said = true
				_say("it is 1.7 km off and comes")
			foe.global_position = _at + way * (1700.0 if near else 8600.0)
			foe.velocity = way * -40.0
			await get_tree().physics_frame
		foe.global_position = _at + way * 90000.0
		foe.alive = false
		await _wait(1.0 if late > 30.0 else 34.0)   # forgotten between the two


## A sleeping star wakes, near it, then far off (--seed=1 --systems=3 --system-types=common,nebula,common).
func _star_wakes(ph: Node) -> void:
	var sys: Dictionary = arena.galaxy.data.systems.filter(func(x: Dictionary) -> bool: return x.has("wake"))[0]
	for row: Array in [["2 km off", 0, 2000.0, false], ["2 km off, our guns firing", 1, 2000.0, true], ["12 km off, no count here", 2, 12000.0, false]]:
		var w: Dictionary = sys.wake[row[1]]
		var star: Vector3 = sys.offset + w.at
		var side: Vector3 = (sys.offset - star).normalized()
		arena.galaxy.place(_s, int(sys.id), star + side * float(row[2]))
		_at = star + side * float(row[2])
		_s.look_at(star, Vector3.UP)
		await _wait(5.0)
		_say("a star %s sleeps" % row[0])
		await _wait(2.0)
		ph.wake_rpc.rpc(int(sys.id), row[1], ph.clock() + WakeStar.COUNT)
		_say("its count begins")
		for k in int(WakeStar.COUNT) + 12:
			if row[3]:
				for i in _s.types.size():
					if Defs.MODULES[_s.types[i]].has("weapon"):
						Sfx.weapon(_s.types[i], _s.to_global(_s.cell_pos(i)))
			await _wait(1.0)
			if k == int(WakeStar.COUNT) - 1:
				_say("the flare")
			elif k == int(WakeStar.COUNT) + 8:
				_say("awake")
	_at = sys.offset + sys.wake[0].at + Vector3(0, 0, 700)
	arena.galaxy.place(_s, int(sys.id), _at)
	_say("700 m beside the first one, awake")
	await _wait(1.0)
	print("NEWS bed %s, heat %.2f, %d m" % [SpaceSound._inst._level, WakeStar.heat(sys.wake[0], ph.clock()), int(_s.global_position.distance_to(sys.offset + sys.wake[0].at))])
	await _wait(6.0)


## The Outpost's command deck falls: on foot far from it, then at a gun, then at one with a fight outside.
func _command() -> void:
	var own: Node = arena.match_rules.home_base(int(_s.team))
	var deck: int = own.types.find("command")
	for row: Array in [["on foot at GUN 1", "", false], ["at GUN 1", "gun1", false], ["at GUN 1, a fight outside", "gun1", true]]:
		own.hp[deck] = own.max_hp[deck]
		if row[1] == "":
			arena._put_on_foot(1, own.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(own, ShipInterior.seat_tile(own, "gun1"))))
		else:
			arena._put_in_seat(1, own.ship_id, row[1])
		arena._sync_crew.rpc(arena.crew)
		await _wait(5.0)
		var on: Callable = func() -> int: return range(own.types.size()).filter(func(i): return own.is_online(i) and own.hp[i] > 0.0 and Defs.MODULES[own.types[i]].has("weapon")).size()
		_say("%s: %d guns are on, the command deck breaks" % [row[0], on.call()])
		own.set_module_hp.rpc(deck, 0.0)
		var was: int = on.call()
		for k in 180:
			if row[2] and k % 12 == 0:
				Sfx.weapon("cannon_m", own.global_position + Vector3(0, 0, own.radius + 60.0))
			await _wait(0.1)
			if on.call() != was:
				was = on.call()
				_say("%d guns are on" % was)
		_say("what stands on the screen: %s" % [HelmLines.lines(arena, own, false).map(func(l): return l[0])])


## You at an Outpost's roof guns: the last hard shells, weak bolts, the guns rest, a shell is back.
func _roof() -> void:
	var own: Node = arena.match_rules.home_base(int(_s.team))
	var guns: Array = range(own.types.size()).filter(func(i): return BattleStations.is_roof(own, i))
	var seat: String = own.seat_of[guns[0]]
	var foe: Node = arena.ships[arena.spawn_ship_at(1 - int(own.team), "Vanguard", DesignLib.get_design("Vanguard"), own.global_position + own.global_basis * Vector3(0, 260, 500), 0.0, int(own.system))]
	foe.set_meta("tutorial_safe", true)
	foe.set_meta("bots_gone", true)
	arena._put_in_seat(1, own.ship_id, seat)
	arena._sync_crew.rpc(arena.crew)
	arena.lock_target(own.ship_id, foe.ship_id)
	await _wait(5.0)
	BattleStations.on(own, arena)
	own.get_meta("battle").shells = {}
	for i in guns:
		own.get_meta("battle").shells[i] = 2.0
	var ctl: Node = arena.get_node("Controller")
	_say("at %s, %d hard shells left, a Vanguard at 560 m; I fire" % [seat, BattleStations.shells_left(own)])
	ctl._autofire[seat] = true
	var said := ""
	for k in 300:
		await _wait(0.1)
		var now := "%d hard shells, the seat reads '%s'" % [BattleStations.shells_left(own), BattleStations.shell_words(own, guns)]
		if now != said:
			said = now
			_say(now)
	ctl._autofire[seat] = false
	_say("the Vanguard is gone, the guns rest")
	foe.global_position += Vector3(0, 40000, 0)
	for k in 700:
		await _wait(0.1)
		var now := "%d hard shells, the seat reads '%s'" % [BattleStations.shells_left(own), BattleStations.shell_words(own, guns)]
		if now != said:
			said = now
			_say(now)
		if BattleStations.shells_left(own) >= 6:
			break
## A tractor takes us and lets go; it slips; ours takes them and lets go; a press at nothing.
## The ship's hum in quiet flight, and over it the softest things that are news.
## A ship loses a gun, an engine and a generator in turn, 80 m before us, then ours does.
func _losses() -> void:
	var foe: Node = arena.ships.values().filter(func(o): return o.team != _s.team)[0]
	foe.set_meta("dev_helm", {})
	foe.set_meta("test_helm", {})
	_at = _s.global_position
	foe.global_transform = Transform3D(Basis(_s.global_basis.y.normalized(), 0.9) * _s.global_basis, _s.global_position - _s.global_basis.z * 80.0 + _s.global_basis.y * 8.0)
	foe.velocity = Vector3.ZERO
	await _wait(3.0)
	for own: bool in [false, true]:
		var s: Node = _s if own else foe
		var by: Node = foe if own else _s
		for want: Array in [["cannon", "laser", "rocket"], ["thruster"], ["shield"], ["armor"], ["reactor"]]:
			var is_it := func(i: int) -> bool: return s.hp[i] > 0.0 and Defs.family(s.types[i]) in want
			var got: Array = range(s.types.size()).filter(is_it)
			if got.is_empty():
				continue
			var i: int = got[0]
			var at: Vector3 = s.to_global(s.cell_pos(i))
			_say("%s: one hit" % ("ours" if own else "theirs"))
			arena._impact(at, arena.IMPACT_HULL, by.ship_id, int(by.team), "gun1", s.ship_id, i, 12.0, false, "cannon")
			await _wait(1.5)
			_say("%s: %s breaks, shot" % ["ours" if own else "theirs", s.types[i]])
			arena._impact(at, arena.IMPACT_HULL, by.ship_id, int(by.team), "gun1", s.ship_id, i, 50.0, true, "cannon")
			s.set_module_hp(i, 0.0)
			await _wait(3.0)
			if want[0] == "reactor":
				continue
			got = range(s.types.size()).filter(is_it)
			if not got.is_empty():
				_say("%s: %s breaks, burnt" % ["ours" if own else "theirs", s.types[got[0]]])
				s.set_module_hp(got[0], 0.0)
				await _wait(3.0)


func _bed() -> void:
	_at = _s.global_position
	var flat := func(snd: String, db: float) -> void:   # a loop from outside, at the level it has in the game
		var p := AudioStreamPlayer.new()
		p.stream = Sfx.stream(snd)
		p.volume_db = db
		add_child(p)
		p.play()
		await _wait(3.0)
		p.queue_free()
	_say("at rest")
	await _wait(6.0)
	for sunk in [0.0, -10.0, -14.0]:
		_say("our laser on a rock, %.0f dB" % sunk)
		var p := Sfx.loop("mine_rock_loop", _s)
		Sfx.set_hull(p, Sfx.level("mine_rock_loop") + sunk, 6.0)
		await _wait(3.0)
		p.queue_free()
		await _wait(1.0)
	_say("the hold is full")
	Sfx.through_hull("hold_full", _s.global_position, 0.0, _s)
	await _wait(3.0)
	_say("a request")
	Sfx.crew_call()
	await _wait(3.0)
	_say("ash outside, -36")
	await flat.call("sp_ash_loop", -36.0 + 13.9)   # the file, loudest tenth
	await _wait(1.0)
	for far in [-44.0, -38.0, -32.0]:
		_say("a star wakes, %.0f" % far)
		await flat.call("sp_wake_count", far + 5.8)
		await _wait(1.0)
	var foe: Node = arena.ships.values().filter(func(o): return o.team != _s.team)[0]
	_say("the first hit")
	arena._impact(_s.global_position, arena.IMPACT_HULL, foe.ship_id, int(foe.team), "gun1", _s.ship_id, 0, 12.0, false, "cannon")
	await _wait(8.0)
	_at = Vector3.INF
	_say("cruise")
	_s.set_meta("test_helm", {"pilot": 1, "move": Vector3(0, 0, -1), "heading": -_s.global_basis.z, "cruise": true})
	await _wait(12.0)
	_say("a request in cruise")
	Sfx.crew_call()
	await _wait(3.0)
	_say("enemies close in, in cruise")
	Sfx.closing()
	await _wait(3.0)
	_s.remove_meta("test_helm")
	_s.velocity = Vector3.ZERO
	_at = _s.global_position
	arena._put_on_foot(1, _s.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_s, "helm")))
	arena._sync_crew.rpc(arena.crew)
	await _wait(4.0)
	_say("at rest, on foot")
	await _wait(6.0)
	_say("bed done")
	await _wait(1.0)


## Many hits at once: one ceiling for their thuds, and what says that the ship breaks stays above.
func _piled() -> void:
	var side: Vector3 = _s.global_position + _s.global_basis.x * 6.0
	var thuds := func(n: int, gap: float) -> void:
		for i in n:
			Sfx.thud(-2.0, side)
			if gap > 0.0:
				await _wait(gap)
	_say("one thud")
	await thuds.call(1, 0.0)
	await _wait(2.0)
	for gap in [0.0, 0.05, 0.1, 0.2]:
		_say("nine thuds, %.2f s apart" % gap)
		await thuds.call(9, gap)
		await _wait(2.0)
	_say("one thud from the side")
	Sfx.lean = true
	await thuds.call(1, 0.0)
	await _wait(2.0)
	_say("nine from the side, 0.05 s apart")
	await thuds.call(9, 0.05)
	Sfx.lean = false
	await _wait(2.0)
	var engine: int = range(_s.types.size()).filter(func(i): return Defs.family(_s.types[i]) == "thruster")[0]
	var foe: Node = arena.ships.values().filter(func(o): return o.team != _s.team)[0]
	var hit := func(broke: bool) -> void:
		arena._impact(_s.to_global(_s.cell_pos(engine)), arena.IMPACT_HULL, foe.ship_id, int(foe.team), "gun1", _s.ship_id, engine, 12.0, broke, "cannon")
	for type in ["thruster", "laser", "laser", "laser", "laser", "hull", "cargo", "armor", "armor", "armor"]:
		_say("%s of ours breaks" % type)
		Sfx.part_break(type, _s.to_global(_s.cell_pos(engine)), 0.0, true)
		await _wait(2.0)
	_say("own part breaks, alone")
	Sfx.part_break(_s.types[engine], _s.to_global(_s.cell_pos(engine)), 0.0, true)
	await _wait(3.0)
	_say("nine real hits, 0.05 s apart")
	for i in 9:
		hit.call(false)
		await _wait(0.05)
	await _wait(2.0)
	_say("nine real hits, the fifth breaks a part")
	for i in 9:
		hit.call(i == 4)
		await _wait(0.05)
	await _wait(3.0)
	for first in [true, false]:
		Sfx._alert_ms.clear()
		if first:
			Sfx._alert_seen.clear()
		_say("hull alarm, %s, alone" % ("first" if first else "again"))
		Sfx.alert("alert_breach")
		await _wait(2.0)
		Sfx._alert_ms.clear()
		if first:
			Sfx._alert_seen.clear()
		_say("nine thuds, hull alarm %s with the fifth" % ("first" if first else "again"))
		for i in 9:
			if i == 4:
				Sfx.alert("alert_breach")
			Sfx.thud(-2.0, side)
			await _wait(0.05)
		await _wait(2.0)
	Sfx.stream("missile_launch_m")
	Sfx._streams["missile_launch_m"] = [Sfx._streams["missile_launch_m"][0]]   # one take, to compare
	seed(1)
	for row in [[250.0, false], [400.0, true], [400.0, false], [400.0, true], [400.0, false]]:
		_say("a missile leaves %.0f m away, %s" % [row[0], "for us" if row[1] else "for another"])
		Sfx.weapon("rocket_m", Ear.at(_s) + Vector3(row[0], 0, 0), 0.0, row[1])
		await _wait(3.0)
	_say("piled done")
	await _wait(1.0)


func _free() -> void:
	arena.request_seat.rpc_id(1, _s.ship_id, "helm")
	var foe: Node = arena.ships[arena.spawn_ship_at(1 - int(_s.team), "Vanguard", DesignLib.get_design("Vanguard"), _s.global_position + Vector3(150, 0, -300), 0.0, int(_s.system))]
	foe.set_meta("bots_gone", true)
	foe.set_meta("tutorial_safe", true)
	_s.set_meta("bots_gone", true)   # our own gunners would shoot over it
	_at = _s.global_position
	_beams = [[foe, ""], [_s, ""]]
	await _wait(4.0)
	for row: Array in [["it takes us", 0, true, 4.0], ["it lets go", 0, false, 4.0], ["it takes us", 0, true, 3.0], ["it slips", 0, false, 0.4], ["and has us again", 0, true, 3.0], ["it lets go", 0, false, 4.0],
			["we take it", 1, true, 4.0], ["we let go", 1, false, 4.0]]:
		_say(row[0])
		_beams[row[1]][1] = "ship:%d" % (_s if row[1] == 0 else foe).ship_id if row[2] else ""
		await _wait(row[3])
	_beams = []
	_say("the tractor pressed at nothing")
	arena.press_heard(1, arena.EMPTY)
	await _wait(2.0)
	_say("with their guns: it takes us, it lets go")
	_beams = [[foe, "ship:%d" % _s.ship_id]]
	for k in 60:
		if k == 30:
			_say("it lets go")
			_beams[0][1] = ""
		if k % 8 == 0:
			Sfx.weapon("cannon_m", _s.global_position + Vector3(0, 0, -_s.radius - 40.0))
		await _wait(0.1)


## Your ship grows at the dock (RefitYard): a gun, then a second reactor with its rooms, you at the helm.
func _grow() -> void:
	var e: Node = arena.economy
	var team: int = _s.team
	var base: Node = e.yard_of(team)
	var id: int = arena.spawn_design(team, "Ranger", base.global_position + Vector3(0, base.radius + 40.0, 0), 0.0, 0, {}, e.sys_of(base))
	arena.request_seat.rpc_id(1, id, "helm")
	e.set_materials(base, {"ferrite": 900.0, "volatiles": 200.0})
	await _wait(6.0)
	for n in [1, 2]:
		_say("ordered: %s" % GrowSteps.ADDS[n - 1][0])
		var why := RefitYard.order(e, 1, id, GrowSteps.drawing(n))
		if why != "":
			_say("REFUSED: " + why)
		var stood := -1
		var press := false
		var arm := false
		for k in 1200:
			await _wait(0.1)
			var s: Node = arena.ships[id]
			var up: int = range(s.types.size()).filter(func(i): return s.hp[i] > 0.0).size()
			var runs: bool = DockSound._yards.get(base.ship_id, {}).get("p") != null and is_instance_valid(DockSound._yards[base.ship_id].p)
			if up != stood or runs != press or is_instance_valid(DockSound._work) != arm:
				stood = up
				press = runs
				arm = is_instance_valid(DockSound._work)
				_say("%d of %d parts stand; press heard %s, dock's belt heard %s" % [up, s.types.size(), press, arm])
			if RefitYard.job_of(e, id) == null:
				break
		_say("the change is over")
		await _wait(5.0)
		_say("5 s later; press heard %s" % is_instance_valid(DockSound._yards.get(base.ship_id, {}).get("p")))


## This system begins to turn to strange matter, then its star has turned: from far off, then under our guns.
## This system begins to turn to strange matter, then its star has turned: from far off, then under our guns.
func _star_turn() -> void:
	var ph: Node = arena.galaxy.phenomena
	var sys := int(_s.system)
	var shoot := func(secs: int, guns: bool) -> void:
		for k in secs:
			if guns:
				for i in _s.types.size():
					if Defs.MODULES[_s.types[i]].has("weapon"):
						Sfx.weapon(_s.types[i], _s.to_global(_s.cell_pos(i)))
			await _wait(1.0)
	for guns in [false, true]:
		ph.seeds.erase(sys)
		ph._star_told.erase(sys)
		SpaceSound._inst._turning.erase(sys)
		await shoot.call(2, guns)
		_say("the system begins to turn%s" % (", our guns firing" if guns else ""))
		ph.seed_system(sys, -1)
		await shoot.call(4, guns)
		ph.seeds[sys].at = ph.clock() - float(ph.seeds[sys].dur) * 0.6
		_say("minutes later: its star has turned, %d km off" % int(_s.global_position.distance_to(arena.galaxy.system(sys).offset) / 1000.0))
		await shoot.call(6, guns)


## On foot: where a fire and a hole are, a part that works again, one that is gone.
func _on_foot() -> void:
	arena._put_on_foot(1, _s.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_s, "helm")))
	arena.crew[901] = {"team": _s.team, "ship": _s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}   # or an empty helm turns everything off
	arena._sync_crew.rpc(arena.crew)
	await _wait(2.0)
	var tiles: Array = _s.cells.filter(func(t): return ShipInterior.walkable(_s, t) and Ear.node.to_local(_s.to_global(ShipInterior.tile_center(t))).length() < 16.0)
	var side := func(t: Vector3i) -> float:
		var l: Vector3 = Ear.node.to_local(_s.to_global(ShipInterior.tile_center(t)))
		return l.x / l.length()
	tiles.sort_custom(func(a, b): return side.call(a) < side.call(b))
	for what in ["fires", "breaches"]:
		for t in [tiles[0], tiles[-1], tiles[tiles.size() / 2]]:
			var l: Vector3 = Ear.node.to_local(_s.to_global(ShipInterior.tile_center(t)))
			_say("%s in the %s, %.0f m away, %.0f degrees to the right" % [what, Clarity.part_name(_s.types[_s.cells.find(t)]), l.length(), rad_to_deg(atan2(l.x, -l.z))])
			for k in 60:
				_s.set(what, {t: 0.8 if what == "fires" else 0.1})   # held: nobody mends, nothing spreads
				await _wait(0.05)
			_s.set(what, {})
			await _wait(1.5)
	var gen: int = _s.types.find("shield")
	_say("the %s breaks: %.0f %%" % [Clarity.part_name(_s.types[gen]), 0.0])
	_s.set_module_hp.rpc(gen, 0.0)
	await _wait(3.0)
	_say("it is mended: works %s" % _s.is_online(gen))
	_s.set_module_hp.rpc(gen, _s.max_hp[gen] * 0.6)
	await _wait(3.0)
	_say("works %s" % _s.is_online(gen))
	var guns: Array = range(_s.types.size()).filter(func(i): return Defs.MODULES[_s.types[i]].has("weapon") and _s.is_online(i))
	for row in [["is hit by a %s and blown off" % Clarity.part_name("cannon"), guns[0], true], ["drifts away with its section", guns[1], false]]:
		var i: int = row[1]
		if row[2]:
			arena._impact(_s.to_global(_s.cell_pos(i)), arena.IMPACT_HULL, 9999, 1 - int(_s.team), "", _s.ship_id, i, 100.0, true, "cannon")
			_s._destroy_part.rpc(i)
		else:
			_s._break_away.rpc(PackedInt32Array([i]), -1, Vector3.UP * 3.0, Vector3.ZERO)
		_say("%s %s: gone %s" % [Clarity.part_name(_s.types[i]), row[0], _s.part_gone(i)])
		await _wait(3.0)


## Other people's hands: a friend who mends, a boarder who breaks, near, behind a wall,
## far, and the same boarder while we sit at the helm.
func _hands() -> void:
	# where the longest free view inside is
	var floor_tiles: Array = _s.cells.filter(func(t): return ShipInterior.walkable(_s, t))
	var stand: Vector3i = floor_tiles[0]
	var most := -1
	for f: Vector3i in floor_tiles:
		var n: int = floor_tiles.filter(func(t): return ShipInterior.line_of_sight(_s, ShipInterior.tile_center(f), ShipInterior.tile_center(t))).size()
		if n > most:
			most = n
			stand = f
	arena._put_on_foot(1, _s.ship_id, ShipInterior.tile_center(stand))
	arena.crew[901] = {"team": _s.team, "ship": _s.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	var ear: Vector3 = arena._ear_in(_s)
	var at := func(t: Vector3i) -> Vector3: return ShipInterior.tile_center(t)
	var rooms: Array = _s.cells.filter(func(t): return ShipInterior.walkable(_s, t) and ear.distance_to(at.call(t)) > 2.0)
	rooms.sort_custom(func(a, b): return ear.distance_to(at.call(a)) < ear.distance_to(at.call(b)))
	var sees := func(t: Vector3i) -> bool: return ShipInterior.line_of_sight(_s, ear, at.call(t))
	var open: Array = rooms.filter(sees)
	var shut: Array = rooms.filter(func(t): return not sees.call(t))
	var spots: Array = ([open[0], open[-1]] if not open.is_empty() else []) + [shut[0], shut[-1]]
	for who in [] if "--hands-bot" in OS.get_cmdline_user_args() else [[902, int(_s.team), "repair|REPAIRING THE %s|0.3"], [903, 1 - int(_s.team), "sabotage|BREAKING THE %s|0.3"]]:
		for t: Vector3i in spots:
			await _works(who, t, ear, "")
	# a bot of the crew at a hole, then at a fire, where the friend stood first
	_s.set_meta("dev_people", ["gun2"])   # a bot's crew aboard, as on an enemy ship we boarded
	if "--hands-foe" in OS.get_cmdline_user_args():   # we are a boarder on it: beside the hole, then two rooms away
		arena.crew[1].team = 1 - int(_s.team)
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.0)
		for t: Vector3i in [spots[0], spots[-1]]:
			var hole: Vector3i = ShipInterior.tile_of(at.call(t))
			_s.breaches[hole] = 0.1
			Hazards._set_fire(_s, hole, 1.0)
			_say("a boarder, a hole that burns, %.0f m away, %s" % [ear.distance_to(at.call(t)), "in sight" if sees.call(t) else "behind a wall"])
			await _wait(5.0)
			_s.breaches.erase(hole)
			Hazards._set_fire(_s, hole, 0.0)
			await _wait(3.0)
		print("NEWS CLIP DONE")
		get_tree().quit()
		return
	for job in ["seal", "fire"]:
		var hole: Vector3i = ShipInterior.tile_of(at.call(spots[0]))
		_s.breaches[hole] = 0.1
		if job == "fire":   # bots get up for a hole only, and put out what burns beside it first
			Hazards._set_fire(_s, hole, 1.0)
		_say("a hole%s, %.0f m from us" % [" that burns" if job == "fire" else "", ear.distance_to(at.call(spots[0]))])
		var told := false
		for k in 1500:
			await get_tree().physics_frame
			var o: Dictionary = _s.bot_out.get("gun2", {})
			if not told and o.get("job", "") == job and k > 20:
				told = true
				await _wait(0.3)
				var lp: Node = null
				for m in _s.interior._machines:
					if m != null and m.get("drone") != null and lp == null:
						lp = (m.drone as Node).get_node_or_null("WorkLoop")
				_say("a bot of the crew, job %s, %.0f m, %s: rings %s" % [job, ear.distance_to(o.at), "in sight" if ShipInterior.line_of_sight(_s, ear, o.at) else "behind a wall", lp.get_meta("name") if lp != null else "nothing"])
			if told and o.get("job", "") != job:
				_say("job %s is over" % job)
				break
		for k in 900:
			if _s.breaches.is_empty():
				break
			await get_tree().physics_frame
		_s.breaches.erase(hole)
		_s.fires.erase(hole)
		await _wait(3.0)
	arena._put_in_seat(1, _s.ship_id, "helm")
	await _wait(1.0)
	await _works([903, 1 - int(_s.team), "sabotage|BREAKING THE %s|0.3"], spots[0], ear, ", we sit at the helm")


func _works(who: Array, t: Vector3i, ear: Vector3, where: String) -> void:
	var at: Vector3 = ShipInterior.tile_center(t)
	var job: String = who[2] % Clarity.part_name(_s.types[_s.cells.find(t)]).to_upper()
	arena.crew[who[0]] = {"team": who[1], "ship": 0, "seat": "", "walk": _s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	for k in 60:
		arena.avatar_pos[who[0]] = [_s.ship_id, at, 0.0, job]
		await _wait(0.05)
		if k == 20:
			var a = arena._avatars.get(who[0])
			var lp = a.get_node_or_null("WorkLoop") if a != null and is_instance_valid(a) else null
			_say("%s %s, %.0f m, %s%s: rings %s" % ["a friend" if who[1] == _s.team else "a boarder", job.get_slice("|", 1), ear.distance_to(at),
				"in sight" if ShipInterior.line_of_sight(_s, ear, at) else "behind a wall", where, lp.get_meta("name") if lp != null else "nothing"])
	arena.crew.erase(who[0])
	arena.avatar_pos.erase(who[0])
	await _wait(1.0)


## Your own volley lands, near and far, on the hull and on the shield.
func _yours() -> void:
	var foe := _spawn(1 - int(_s.team), _s.global_position - _s.global_basis.z * 500.0)
	var i: int = foe.types.find("hull")
	await _wait(2.0)
	for far: float in [500.0, 300.0, 120.0]:
		foe.velocity = Vector3.ZERO
		foe.global_position = _s.global_position - _s.global_basis.z * far
		await _wait(0.3)
		for row in [["laser", "laser", arena.IMPACT_HULL], ["cannon", "cannon", arena.IMPACT_HULL], ["missile", "rocket", arena.IMPACT_HULL], ["shield", "laser", arena.IMPACT_SHIELD]]:
			assert(Defs.WEAPONS.has(row[1]))   # a name the game does not know rings as a shell
			_say("your volley of three lands at %d m on the %s: %s, rings %s" % [far, "shield" if row[2] == arena.IMPACT_SHIELD else "hull", Clarity.part_name(row[1]), "hit_shield" if row[2] == arena.IMPACT_SHIELD else Sfx.hit_sound(row[1])])
			for k in 3:
				arena._impact(foe.to_global(foe.cell_pos(i)), row[2], _s.ship_id, _s.team, "helm", foe.ship_id, i, 25.0, false, row[1])
				await _wait(0.08)
			await _wait(1.4)
	await _wait(1.0)


func _no_bridge(s: Node) -> void:
	s.set_meta("lab_crew", null)   # a ship of the test lab leaves no wreck
	for i in s.types.size():
		if Defs.family(s.types[i]) in Defs.BRAINS:
			s.damage_module(i, s.max_hp[i] * 2.0, 0.0, arena)


func _sides() -> void:
	var cam: Transform3D = Ear.node.global_transform
	var foe: Node = arena.ships.values().filter(func(o): return o.team != _s.team and o.alive)[0]
	var i: int = _s.types.find("hull")
	for row in [["ahead", -cam.basis.z], ["the right", cam.basis.x], ["behind, a little left", cam.basis.z - 0.4 * cam.basis.x], ["the left", -cam.basis.x]]:
		foe.velocity = Vector3.ZERO
		foe.global_position = _s.global_position + (row[1] as Vector3).normalized() * 400.0
		await _wait(0.3)
		_say("a shell hits us from %s" % row[0])
		arena._impact(_s.to_global(_s.cell_pos(i)), arena.IMPACT_HULL, foe.ship_id, foe.team, "helm", _s.ship_id, i, 60.0, false, "cannon")
		await _wait(2.2)
	_say("our shield goes down")
	arena._impact(_s.global_position, arena.IMPACT_SHIELD, foe.ship_id, foe.team, "helm", _s.ship_id, -1, 100.0, true, "cannon")
	for k in 240:
		for a in _s.shield_arc_hp.size():
			_s.shield_arc_hp[a] = 0.0
		_s.shield_hp = 0.0
		await get_tree().physics_frame
	var t := 4.0
	while t < 40.0 and not _s.shield_up():
		await _wait(0.1)
		t += 0.1
	_say("our shield is back after %.1f s" % t)
	await _wait(4.0)


## A Core loose in space and back with its owners, both sides; then a pilot, and a
## hired gunner, who die at their seats while I am on foot in their ship.
func _loose() -> void:
	var rules = arena.match_rules
	var mine := int(_s.team)
	_at = _s.global_position + Vector3(0, 9000, 0)   # not at home, or it goes straight into the vault
	await _wait(2.0)
	for t: int in [mine, 1 - mine]:
		var whose := "our" if t == mine else "their"
		var id: int = arena.spawn_ship_at(1 - t, "Ranger", DesignLib.get_design("Ranger"), _at + Vector3(0, 60, -500), 0.0, int(_s.system))
		var c: Dictionary = rules.cores[t]
		c.merge({"state": "carried", "carrier": id, "holder": 1 - t, "countdown": 200.0}, true)
		await _wait(2.0)
		_say("the ship that carries %s Core blows up 500 m off: %s Core is loose" % [whose, whose])
		var gone: Node = arena.ships[id]
		for i in gone.types.size():
			if gone.types[i] == "reactor":
				gone.hp[i] = 0.0
		gone._check_destroyed(arena)
		await _wait(5.0)
		c.state = "dropped"
		var ship: Node = _s
		if t != mine:
			ship = arena.ships[arena.spawn_ship_at(t, "Ranger", DesignLib.get_design("Ranger"), _at + Vector3(0, 3000, 0), 0.0, int(_s.system))]
		c.sys = int(_s.system)
		c.pos = ship.global_position
		_say("%s Core is back with its owners" % whose)
		await _wait(5.0)
	var van: Node = arena.ships[arena.spawn_ship_at(mine, "Vanguard", DesignLib.get_design("Vanguard"), _at + Vector3(0, -900, 0), 0.0, int(_s.system))]
	van.crew_drones = 2
	arena.crew[901] = {"team": mine, "ship": van.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena._put_on_foot(1, van.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(van, ShipInterior.seat_tile(van, "helm"))))
	arena._sync_crew.rpc(arena.crew)
	await _wait(2.0)
	CrewDrones.give(arena, van, 0, CrewDrones.guns(van)[0])
	await _wait(12.0)
	_say("on foot beside our pilot: they die at the helm")
	arena._kill(901, "fire")
	await _wait(3.0)
	var guns: Array = Array(van.hand_seats)
	if guns.is_empty():
		_say("NO HIRED GUNNER")
	else:
		arena._put_on_foot(1, van.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(van, ShipInterior.seat_tile(van, guns[0]))))
		await _wait(2.0)
		_say("beside the hired gunner: they die at the gun")
		arena.hurt_drone(van, guns[0], 999.0)
	await _wait(3.0)
	print("NEWS CLIP DONE")
	get_tree().quit()


## People and machines by ear: a player falls, a crewmate comes aboard, walks to a
## gun, dies there, one dies on their feet; a crewmate's pistol and a watch drone's,
## and a watch drone breaks.
func _mates() -> void:
	var mine := int(_s.team)
	_at = _s.global_position
	var van: Node = arena.ships[arena.spawn_ship_at(mine, "Vanguard", DesignLib.get_design("Vanguard"), _at + Vector3(0, -900, 0), 0.0, int(_s.system))]
	var gun: String = CrewDrones.guns(van)[0]
	var beside: Vector3 = ShipInterior.tile_center(ShipInterior.nearest_walkable(van, ShipInterior.seat_tile(van, gun)))
	arena._put_on_foot(1, van.ship_id, beside)
	arena._sync_crew.rpc(arena.crew)
	await _wait(6.0)
	_say("a player falls beside me")
	arena._floor_heard("crew_fall", van.ship_id, beside)
	await _wait(3.0)
	_say("a crewmate is hired")
	van.crew_drones = 1
	await _wait(3.0)
	_say("told to sit at %s, they walk there" % gun)
	CrewDrones.give(arena, van, 0, gun)
	var t := 0.0
	while not gun in van.hand_seats and t < 40.0:
		await _wait(0.5)
		t += 0.5
	_say("they sit after %.0f s" % t)
	await _wait(2.0)
	_say("they are shot at the gun")
	arena.hurt_drone(van, gun, 999.0)
	await _wait(3.0)
	_say("a second one is hired")
	van.crew_drones = 2
	await _wait(1.5)
	if van.house_drones.has(-2):
		var on := BayDrones._minds(van)
		var d2: Dictionary = van.house_drones[-2].duplicate()
		d2.at = beside + Vector3(1.5, 0, 0)
		BayDrones._put(van, -2, d2)
		on.erase(-2)
		await _wait(1.5)
		_say("they die on their feet beside me")
		BayDrones.hurt(arena, van, -2, 999.0, 0)
	await _wait(3.0)
	_say("a watch drone rolls by, ours")
	var f := WalkerArt.figure(mine, "watch")
	van.interior.add_child(f)
	for of: int in [mine, 1 - mine]:
		if of != mine:
			_say("the same as a boarder hears an enemy's")
			arena.crew[1].team = of
		var secs := 0.0
		while secs < 5.0:
			var dt := get_process_delta_time()
			secs += dt
			var was := f.position
			f.position = beside + Vector3(lerpf(6.0, 1.5, secs / 5.0), 0, 1.0)
			MateSound.rolls(van, f, {"at": f.position, "kind": "watch"}, was.distance_to(f.position), dt)
			WalkerArt.pose(f, "walk", secs, secs * 1.6, dt, true)
			await get_tree().process_frame
		arena.crew[1].team = mine
	f.queue_free()
	await _wait(1.0)
	for machine: bool in [false, true]:
		_say("a watch drone shoots twice" if machine else "a crewmate shoots twice")
		for k in 2:
			arena._hand_shot_fx.rpc(van.ship_id, beside + Vector3(0, 1, 0), beside + Vector3(2, 1, 0), mine, 0, 0, machine)
			await _wait(0.8)
		await _wait(1.0)
	_say("a watch drone breaks")
	arena.bay_drone_gone.rpc(van.ship_id, beside)
	await _wait(3.0)
	print("NEWS CLIP DONE")
	get_tree().quit()


## An Outpost's vault shuts as a frigate comes: once as the raider beside it, once as
## who stands inside their own.
func _vault() -> void:
	var mine := int(_s.team)
	for inside: bool in [false, true]:
		var base: Node = arena.match_rules.home_base(mine if inside else 1 - mine)
		var out_way: Vector3 = (base.global_position - (arena.galaxy.system(base.system).offset as Vector3)).normalized()
		var side := out_way.cross(Vector3.UP).normalized()
		if inside:
			arena._put_on_foot(1, base.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(base, base.cells[base.types.find("vault")])))
			arena._sync_crew.rpc(arena.crew)
		else:
			_s.set_meta("tutorial_safe", true)
			arena.galaxy.place(_s, int(base.system), base.global_position + side * (base.radius + _s.radius + 220.0))
			_at = _s.global_position
			_s.global_basis = Basis.looking_at((base.global_position - _at).normalized(), Vector3.UP)
			_s.target_id = base.ship_id
			_s.target_module = base.types.find("vault")
		await _wait(5.0)
		var id: int = arena.spawn_ship_at(1 - int(base.team), "Vanguard", DesignLib.get_design("Vanguard"), base.global_position + side * 420.0 + Vector3(0, 60, 150), 0.0, int(base.system))
		arena.ships[id].set_meta("tutorial_safe", true)
		_say("a frigate stands 450 m from %s Outpost, which can see it" % ("our" if inside else "their"))
		await _wait(8.0)
		arena.ships[id].global_position += side * 9000.0
		_say("it leaves; the vault opens 20 s later")
		await _wait(23.0)
		_say("open: %s" % [not BattleStations.on(base, arena)])
	print("NEWS CLIP DONE")
	get_tree().quit()


## The same from close by: the frames of the shutters meet, and the clank.
func _lid() -> void:
	var base: Node = arena.match_rules.home_base(1 - int(_s.team))
	var vault: Vector3 = base.to_global(base.cell_pos(base.types.find("vault")))
	var up: Vector3 = base.global_basis.y
	_s.set_meta("tutorial_safe", true)
	arena.galaxy.place(_s, int(base.system), vault + up * 45.0 + base.global_basis.z * 60.0)
	_at = _s.global_position
	var cam := Camera3D.new()
	arena.controller._split._subs[0].add_child(cam)
	cam.global_position = vault + up * 24.0 + base.global_basis.z * 34.0
	cam.look_at(vault, up)
	for c: Camera3D in cam.get_parent().find_children("*", "Camera3D", true, false):
		c.fov = 28.0   # the ship's own camera wins: closer by the lens
	cam.current = true
	var lid: Node = base._win.get_node("VaultLid")
	await _wait(5.0)
	var id: int = arena.spawn_ship_at(int(_s.team), "Vanguard", DesignLib.get_design("Vanguard"), vault + base.global_basis.x * 500.0, 0.0, int(base.system))
	arena.ships[id].set_meta("tutorial_safe", true)
	_say("a frigate stands 500 m off")
	while lid.shut < 1.0:
		await get_tree().process_frame
	_say("the frames meet, movie frame %d" % Engine.get_frames_drawn())
	await _wait(5.0)
	print("NEWS CLIP DONE")
	get_tree().quit()


## Whose steps one hears, and a watch drone's warning before its first shot.
func _steps() -> void:
	var mine := int(_s.team)
	_at = _s.global_position
	var van: Node = arena.ships[arena.spawn_ship_at(mine, "Vanguard", DesignLib.get_design("Vanguard"), _at + Vector3(0, -900, 0), 0.0, int(_s.system))]
	var beside: Vector3 = ShipInterior.tile_center(ShipInterior.nearest_walkable(van, ShipInterior.seat_tile(van, CrewDrones.guns(van)[0])))
	arena._put_on_foot(1, van.ship_id, beside)
	await _wait(6.0)
	var room: Vector3i = ShipInterior.tile_of(beside)
	var all: Array = ShipInterior.tiles(van).keys().filter(func(q: Vector3i) -> bool: return ShipInterior.walkable(van, q))
	all.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return ShipInterior.tile_center(a).distance_to(beside) < ShipInterior.tile_center(b).distance_to(beside))
	var hidden: Array = all.filter(func(q: Vector3i) -> bool: return q.y == room.y and not ShipInterior.line_of_sight(van, beside, ShipInterior.tile_center(q)))
	var below: Array = all.filter(func(q: Vector3i) -> bool: return q.y != room.y)
	var c := {"team": mine, "ship": 0, "seat": "", "walk": van.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[901] = "Anna"
	for row: Array in [["a friend walks beside me", beside, 0, false], ["a crewmate walks there", beside, 0, true], ["an enemy boarder walks there", beside, 1, false],
			["a friend behind the wall", null if hidden.is_empty() else ShipInterior.tile_center(hidden[0]), 0, false],
			["a friend a deck away", null if below.is_empty() else ShipInterior.tile_center(below[0]), 0, false]]:
		if row[1] == null:
			continue
		_say("%s (%.0f m)" % [row[0], (row[1] as Vector3).distance_to(beside)])
		arena.crew[901] = c.duplicate()
		arena.crew[901].team = mine if row[2] == 0 else 1 - mine
		if row[3]:
			arena.crew[901]["bot"] = BotBoard.mind()
		var secs := 0.0
		while secs < 4.0:
			secs += get_process_delta_time()
			var out := pingpong(secs * 4.0, 3.0)
			arena.avatar_pos[901] = [van.ship_id, row[1] + Vector3(1.0 + out if row[1] == beside else out - 1.5, 0, 0.8 if row[1] == beside else 0.0), PI / 2, ""]
			await get_tree().process_frame
		arena.crew.erase(901)
		arena.avatar_pos.erase(901)
		await _wait(1.0)
	# An enemy Vanguard with a watch drone, I board it.
	var foe: Node = arena.ships[arena.spawn_ship_at(1 - mine, "Vanguard", DesignLib.get_design("Vanguard"), _at + Vector3(0, -2500, 0), 0.0, int(_s.system))]
	for k in 3:
		arena.crew[910 + k] = {"team": 1 - mine, "ship": foe.ship_id, "seat": ["helm", "control", "gun1"][k], "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	var bay: int = range(foe.types.size()).filter(func(i: int) -> bool: return Defs.family(foe.types[i]) == "medbay")[0]
	foe.types[bay] = "drones_watch"
	arena._put_on_foot(1, foe.ship_id, beside)
	await _wait(2.0)
	for how: String in ["it sees me", "it heard me break its door"]:
		arena.crew[1].hp = 100.0
		foe.house_drones = {}
		BayDrones._minds(foe).erase(bay)
		foe.remove_meta("drone_turns")
		var stands := beside + Vector3(4, 0, 0)
		var me := beside
		var door := Vector4i.ZERO
		if how != "it sees me":
			for k: Vector4i in foe.doors.keys():
				var t2: Array = ShipInterior.door_tiles(k)
				if k.w < 2 and t2.all(func(q: Vector3i) -> bool: return ShipInterior.walkable(foe, q)):
					door = k
					stands = ShipInterior.tile_center(t2[0])
					me = ShipInterior.tile_center(t2[1])
		var hide: Array = all.filter(func(q: Vector3i) -> bool: return q.y != ShipInterior.tile_of(stands).y)
		arena._put_on_foot(1, foe.ship_id, ShipInterior.tile_center(hide[-1]))
		await _wait(1.0)
		var opens := door == Vector4i.ZERO
		if not opens:
			arena._set_door(foe, door, ShipInterior.DOOR_CLOSED)
			arena._put_on_foot(1, foe.ship_id, me)
			await _wait(1.0)
			_say("I break a door, a watch drone behind it")
		for q in ["drone_turn", "hand_shot_drone"]:
			Sfx._voices.erase(q)
		BayDrones._put(foe, bay, {"kind": "watch", "hp": BayDrones.HP.watch, "at": stands, "yaw": 0.0, "job": ""})
		if opens:
			arena._put_on_foot(1, foe.ship_id, me)
			_say("a watch drone: %s" % how)
		var at := {}
		var t := 0.0
		while t < 8.0 and not at.has("hand_shot_drone"):
			var step := get_physics_process_delta_time()
			t += step
			if not opens:
				foe.house_drones[bay].at = stands   # it waits there
				arena._work_door(arena.crew[1], foe, door, me, step)
				if foe.doors[door] == ShipInterior.DOOR_BROKEN:
					opens = true
					at["the door gives"] = t
			await get_tree().physics_frame
			for q in ["drone_turn", "hand_shot_drone"]:
				if not at.has(q) and not Sfx._voices.get(q, []).is_empty():
					at[q] = t
		print("NEWS drone %s: %s, the line '%s'" % [how, at, arena.controller.notice_now()])
		await _wait(1.5)
	print("NEWS CLIP DONE")
	get_tree().quit()

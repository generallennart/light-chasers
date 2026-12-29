extends Node
## Guard: a flare star's ash front (AshFront, vision 29 Dec). A ship rides it from
## the belt to its gate: seen at 400 m, unseen at 500 m all the way, to all for 5 s
## after a shot; the ash is no shade; the gates take turns, the warning's gate is
## the one it passes.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --seed=1 --system-types=common,flare,common --ash-guard

var rules: Node
var _bad := 0


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var ph: Node = g.phenomena
	var s: Dictionary = g.data.systems.filter(func(x): return AshFront.here(x))[0]
	ph._events["%d:flare" % s.id] = {"next": INF, "warned": false}   # no real flare in between
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--ash-ride="):
			await _by_hand(s, x.trim_prefix("--ash-ride="))
			get_tree().quit()
			return
	var n: int = s.jumps.size()
	var turns := {}
	for k in n * 3:
		turns[AshFront.gate(s, k)] = int(turns.get(AshFront.gate(s, k), 0)) + 1
	_check(turns.size() == n and turns.values().all(func(c): return c == 3), "three rounds pass every gate three times: %s" % [turns])
	_check(AshFront.at_time(s, ph.clock()).is_empty(), "no front before the first flare")
	var told := AshFront.next_gate(s)
	ph.blow_ash(s)
	await get_tree().physics_frame
	await _pass(AshFront.BORN_S)
	var f := AshFront.at_time(s, ph.clock())
	_check(0.9 * float(AshFront.at_time(s, float(s.ash.t0) + 60.0).half) / float(f.speed) >= 20.0, "from its middle it takes a standing ship at least 20 s to fall out: %.0f s" % (0.9 * float(AshFront.at_time(s, float(s.ash.t0) + 60.0).half) / float(f.speed)))
	_check(int(f.gate) == told, "it goes where the warning said: %s" % g.system(told).name)
	var a: Node = _ship(s, 0)
	var b: Node = _ship(s, 1)
	var id: int = b.ship_id
	for age in [20.0, 90.0, 170.0]:
		await _ride(s, a, b, 500.0, maxf(0.1, age - (ph.clock() - float(s.ash.t0))))
		for m in [400.0, 500.0]:
			await _ride(s, a, b, m, 1.5)
			_check((id in g.contacts[0]) == (m < 450.0), "%.0f s, %.0f km out, %.0f m off: %s" % [age, Vector2(b.global_position.x - s.offset.x, b.global_position.z - s.offset.z).length() / 1000.0, m, "seen" if id in g.contacts[0] else "unseen"])
		_check(AshFront.plate(g, b).begins_with("ASH FRONT · rolls past you in "), "told: '%s'" % AshFront.plate(g, b))
	b.set_meta("last_fire", Defs.game_time())
	await _ride(s, a, b, 2000.0, 1.2)
	_check(id in g.contacts[0], "a shot shows it 2 km off")
	_check(VoidSight.line(g, rules, b).begins_with("SEEN BY ALL · you fired, "), "told: '%s'" % VoidSight.line(g, rules, b))
	await _ride(s, a, b, 2000.0, 5.0)
	_check(not id in g.contacts[0], "5 s later it is unseen again")
	_check(not ph.in_shadow(s, b), "the ash is no shade from a flare")
	ph._alert(int(s.id), "flare", 30.0)
	_check("no shade" in AshFront.plate(g, b), "and says so: '%s'" % AshFront.plate(g, b))
	f = AshFront.at_time(s, ph.clock())
	var gate: Vector3 = s.jumps[int(f.gate)]
	_check(AshFront.at(s, gate, float(s.ash.t0) + AshFront.OUT_S) > 0.9, "at %.0f s its middle is at the gate" % AshFront.OUT_S)
	_check(AshFront.at_time(s, float(s.ash.t0) + 238.0).is_empty(), "gone before the next flare can come (240 s)")
	# What is heard at a place it rolls over: from the star's side, all round, off to the rim, nothing.
	var place := Vector3(cos(f.ang), 0.0, sin(f.ang)) * float(f.r)
	var t1: float = ph.clock()
	var w1 := 0.9 * float(f.half) / float(f.speed)
	var heard := []
	for before: float in [w1 + 16.0, w1 + 5.0, 0.0, 10.0 - w1, -w1 - 1.0]:   # s until its middle is here
		var a1: Array = SpaceSound.ash_over(s, place + place.normalized() * before * float(f.speed), t1)
		heard.append([snappedf(a1[0], 0.1), snappedf((a1[1] as Vector3).normalized().dot(place.normalized()), 0.1)])
	_check(heard[0][0] == 0.0 and heard[1][0] > 0.5 and heard[1][1] < -0.6 and heard[2] == [1.0, 0.0] and heard[3][0] == 0.5 and heard[3][1] > 0.6 and heard[4][0] == 0.0, "heard as it comes, is here and goes: %s" % [heard])
	print("ASH GUARD %s (front at %.0f m/s)" % ["PASS" if _bad == 0 else "FAIL (%d)" % _bad, f.speed])
	get_tree().quit(int(_bad > 0))


## A person rides it (--ash-ride=Ranger): out of the belt when the ash comes, the
## nose at the gate. Once W held all the way, once looking every 3 s: W while
## behind its middle, hands off while in front of it. How long is one hidden?
func _by_hand(s: Dictionary, who: String) -> void:
	var g: Node = rules.galaxy
	var ph: Node = g.phenomena
	ph.blow_ash(s)
	await _pass(2.0)
	var f := AshFront.at_time(s, ph.clock())
	var runs: Array = []
	for k in 3:
		var out := Vector3(cos(f.ang), 0.0, sin(f.ang)).rotated(Vector3.UP, 0.04 * (k - 1))
		var id: int = rules.arena.spawn_ship_at(0, who, {}, s.offset + out * float(f.r), 0.0, int(s.id))
		var me: Node = rules.arena.ships[id]
		g.place(me, s.id, s.offset + out * (float(f.r) + 1000.0))
		me.look_at(s.offset + s.jumps[int(f.gate)], Vector3.UP)
		runs.append({"me": me, "in": 0, "all": 0, "keys": 0, "go": true, "hop": false, "fast": 0.0, "hp": rules._hp_sum(me)})
	while ph.clock() - float(s.ash.t0) < AshFront.OUT_S:
		f = AshFront.at_time(s, ph.clock())
		for k in 3:
			var r: Dictionary = runs[k]
			if not is_instance_valid(r.me) or not r.me.alive:
				continue
			var local: Vector3 = r.me.global_position - s.offset
			var ahead: float = Vector2(local.x, local.z).length() - float(f.r)
			if k == 1 and int(r.all) % 180 == 0:
				var want: bool = ahead < 0.0 if absf(ahead) > 800.0 else r.go
				r.keys += int(want != r.go)
				r.go = want
			if k == 2 and int(r.all) % 30 == 0:   # hands off; SHIFT once it has rolled past, until in front of its middle
				var tap: bool = ahead < 1500.0 if r.hop else ahead < -2500.0
				r.keys += int(tap != r.hop)
				r.hop = tap
				r.go = tap
			r.all += 1
			r.in += int(AshFront.holds(g, r.me))
			r.fast = maxf(r.fast, r.me.velocity.length())
			r["ahead"] = ahead
			r.me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": (s.offset + s.jumps[int(f.gate)] - r.me.global_position).normalized(), "move": Vector3(0, 0, -1) if r.go else Vector3.ZERO, "volley": 0, "cruise": r.hop})
		await get_tree().physics_frame
	for k in 3:
		var r: Dictionary = runs[k]
		print("ASH RIDE seed %d %s, %s: hidden %.0f%% of %.0f s, %d changes of the key, top %.0f m/s (front %.0f), at the end %.1f km ahead of its middle, hull lost %.0f%%" % [int(g.data.seed), who, ["W held all the way", "a look every 3 s", "taps of SHIFT"][k], 100.0 * r.in / maxf(r.all, 1.0), r.all / 60.0, r.keys, r.fast, f.speed, float(r.get("ahead", 0.0)) / 1000.0,
			100.0 * (1.0 - (rules._hp_sum(r.me) if is_instance_valid(r.me) and r.me.alive else 0.0) / r.hp)])


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _pass(secs: float) -> void:
	for i in int(secs * 60.0):
		await get_tree().physics_frame


## b in the middle of the front, going with it, a so far beside it.
func _ride(s: Dictionary, a: Node, b: Node, off: float, secs: float) -> void:
	for i in int(secs * 60.0):
		var f := AshFront.at_time(s, rules.galaxy.phenomena.clock())
		var out := Vector3(cos(f.ang), 0.0, sin(f.ang))
		var at: Vector3 = s.offset + out * float(f.r)
		if i == 0:
			rules.galaxy.place(b, s.id, at)
			rules.galaxy.place(a, s.id, at + Vector3.UP * off)
		b.global_position = at
		a.global_position = at + Vector3.UP * off
		for x in [a, b]:
			x.velocity = out * float(f.speed)
		await get_tree().physics_frame


func _ship(s: Dictionary, team: int) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, "Dart", {}, s.offset + Vector3(0, 9000.0 * (team + 1), 0), 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	return me

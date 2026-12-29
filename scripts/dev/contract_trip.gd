extends Node
## Bench: what do contracts bring a minute to the second person of a small team?
## (specs/second-person-first-minutes-plan.md) One Wayfarer leaves home and for
## 15 minutes does the contracts that pay best for their time: deliveries and
## surveys; bounties are only counted, a person has to fly those.
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --economy \
##     --spectate --pirates=0 --no-bot-teams --seed=9 --contract-trip
## The board is read at the Exchange and at home (as if a row there showed it).
## A steady pilot flies; loading and reading are counted as HANDS s a stop.
## Goods from home count what the home market asks for them (1.5 of value).

const HANDS := 12.0
const DOCKING := 20.0
const LIMIT := 900.0
const SHIP := "Wayfarer"

var rules: Node
var arena: Node
var econ: Node
var g: Node
var s: Node
var team := 0
var t := 0.0
var busy := 0.0
var home_sys := 0
var paid := 0.0        # Scrip spent on goods
var job := {}          # {go, do, q, k}
var aim := Vector3.ZERO
var bag := {}          # contract id -> contract whose goods are aboard
var pressed := -99.0
var log_: Array = []
var seen := {}         # contract id -> kind
var done := {"deliver": 0, "survey": 0}


func _ready() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1


func _say(what: String) -> void:
	print("CONTRACT %5.1f min  %s" % [t / 60.0, what])


func _start() -> void:
	arena = rules.arena
	econ = arena.economy
	g = rules.galaxy
	var b := _base()
	home_sys = econ.sys_of(b)
	s = arena.ships[arena.spawn_design(team, SHIP, b.global_position + Vector3(0, b.radius + 60.0, 0), 0.0, 0, rules.with_jump_drive(DesignLib.get_design(SHIP)), home_sys)]
	for k in econ.merchants.stations.size():
		var st: Dictionary = econ.merchants.stations[k]
		_say("%s: %d jumps, wants %s" % [st.name, 0 if int(st.sys) == home_sys else g.route(home_sys, int(st.sys)).size(), st.want])
	for n in ["Wayfarer", "Ranger", "Vanguard", "Citadel"]:
		_say("a jump of a %s takes %d Volatiles" % [n, ceili(rules.with_jump_drive(DesignLib.get_design(n)).cells.size() / 10.0)])
	if econ.merchants.stations.is_empty():
		_end("no Exchange in this galaxy")
	econ.jumps_left[s.ship_id] = EconDefs.START_JUMPS
	for id in arena.ships.keys():   # the team's other ships stay out of it
		if arena.ships[id] != s and not econ.is_base(arena.ships[id]) and arena.ships[id].team < 8:
			arena.ships[id].set_meta("test_helm", {})


func _base() -> Node:
	return econ.team_bases(team)[0]


func _end(why: String) -> void:
	var got: float = done.get("won", 0.0)
	for id in bag:   # still aboard: the dock takes it back
		paid -= bag[id].n * 1.5 * float(EconDefs.MATERIALS[bag[id].item].value)
	print("CONTRACT END seed %d: %s | %.1f min, won %d, goods cost %d, net %.1f a min (%.1f with the goods at their value) | %s | offers %s | jumps %d" % [int(g.data.seed), why, t / 60.0,
		roundi(got), roundi(paid), (got - paid) / maxf(1.0, t / 60.0), (got - paid / 1.5) / maxf(1.0, t / 60.0), done, seen.values().reduce(func(a, x): a[x] = a.get(x, 0) + 1; return a, {}), done.get("jumps", 0)])
	set_physics_process(false)
	get_tree().quit()


func _hops(a: int, b: int) -> int:
	return 0 if a == b else (g.route(a, b).size() if not g.route(a, b).is_empty() else 99)


func _fly_s(a: int, b: int) -> float:
	return 60.0 + 110.0 * _hops(a, b)


## The best job from here: money a minute, by a person's rough reckoning.
func _choose() -> Dictionary:
	var m = econ.merchants
	var here: int = g.ship_system(s)
	var best := {}
	var top := 0.0
	for k in m.stations.size():
		var st: Dictionary = m.stations[k]
		for q in st.quests:
			seen[q.id] = q.kind
			var time := 0.0
			var gain := 0.0
			var go := ""
			if q.kind == "survey" and int(q.sys) != home_sys:
				time = _fly_s(here, int(q.sys)) + 40.0
				gain = q.reward
				go = "survey"
			elif q.kind == "deliver":
				var have: float = econ.store().count(s, q.item)
				if have >= q.n:
					time = _fly_s(here, int(st.sys))
					gain = q.reward
					go = "deliver"
				elif econ.store().room_for(s, q.item) + have >= q.n:
					time = _fly_s(here, home_sys) + _fly_s(home_sys, int(st.sys)) + HANDS
					gain = q.reward - q.n * 1.5 * float(EconDefs.MATERIALS[q.item].value)
					go = "fetch"
			if go == "" or econ.time + time > q.until or gain / time <= top:
				continue
			top = gain / time
			best = {"do": go, "q": q, "k": k}
	return best


func _physics_process(delta: float) -> void:
	if rules == null or rules.galaxy == null or rules.arena.economy == null:
		return
	if s == null:
		if rules.arena.economy.team_bases(team).is_empty() or rules.arena.economy.merchants == null or econ_time() < 3.0:
			return
		_start()
		return
	t += delta
	if int(t / 60.0) != int((t - delta) / 60.0) and "--contract-talk" in OS.get_cmdline_user_args():
		_say("   system %d, %.0f m/s, %s, %s, %.1f km to go, heading for %.1f km" % [g.ship_system(s), s.velocity.length(), job.get("do", "-"), econ.store().store(s.ship_id), aim.distance_to(s.global_position) / 1000.0, g.way_round(s, aim).distance_to(s.global_position) / 1000.0])
	if t > LIMIT:
		_end("time")
		return
	if not is_instance_valid(s) or not s.alive:
		_end("ship lost")
		return
	s.set_meta("test_helm", _helm(delta))


func econ_time() -> float:
	return rules.arena.economy.time


func _alive_q(q: Dictionary) -> bool:
	return econ.merchants.stations.any(func(st): return st.quests.any(func(x): return x.id == q.id))


func _hold() -> Dictionary:
	return {"move": s.global_basis.inverse() * (-s.velocity) * 0.3, "turn": Vector3.ZERO}


## Every delivery whose goods left the hold at the Exchange.
func _handed_in() -> void:
	for id in bag.keys():
		var q: Dictionary = bag[id]
		if not _alive_q(q):
			bag.erase(id)
			if id != job.q.id and econ.store().count(s, q.item) < q.n - 0.5:
				var now := job
				_won(q)
				job = now


func _won(q: Dictionary) -> void:
	done[q.kind] += 1
	done["won"] = done.get("won", 0.0) + q.reward
	_say("done: %s  +%d" % [q.text, roundi(q.reward)])
	job = {}
	busy = HANDS


func _helm(delta: float) -> Dictionary:
	busy -= delta
	if busy > 0.0:
		return _hold()
	if job.is_empty():
		job = _choose()
		if job.is_empty():
			# Nothing worth it: a person goes home and earns there.
			done["idle_s"] = done.get("idle_s", 0.0) + delta
			return _to(home_sys, _base().global_position + Vector3(0, _base().radius + 60.0, 0), 20.0)
		_say("takes: %s (%s)" % [job.q.text, job.do])
	var q: Dictionary = job.q
	if not _alive_q(q):
		_handed_in()
		if job.do == "deliver" and econ.store().count(s, q.item) < q.n - 0.5 or q.kind == "survey" and q.done.get(team, 0.0) >= q.n - 0.2:
			_won(q)
		else:
			_say("gone: %s" % q.text)
			done["gone"] = done.get("gone", 0) + 1
			job = {}
		return _hold()
	if job.do == "survey":
		var c: Vector3 = g.jump_point(int(q.sys), g.route(int(q.sys), home_sys)[0]) if int(q.sys) != home_sys else _base().global_position
		return _to(int(q.sys), c, 1500.0)
	if job.do == "fetch":
		var b := _base()
		if g.ship_system(s) == home_sys and s.global_position.distance_to(b.global_position) < b.radius + 100.0:
			for o in econ.merchants.stations[job.k].quests:   # whoever flies there takes all it asks for
				if o.kind == "deliver" and not o.id in s.get_meta("take_along_for", []) and econ.load_why(s, o.item, o.n) == "":
					var was: float = econ.store().count(s, o.item)
					econ.load_for(s, o)
					bag[o.id] = o
					paid += (econ.store().count(s, o.item) - was) * 1.5 * float(EconDefs.MATERIALS[o.item].value)
			job.do = "deliver"
			busy = HANDS
			if econ.store().count(s, q.item) + 0.01 < q.n:
				_say("no room: %s" % econ.store().store(s.ship_id))
				job = {}
			return _hold()
		return _to(home_sys, b.global_position + Vector3(0, b.radius + 60.0, 0), 20.0)
	var st: Dictionary = econ.merchants.stations[job.k]
	return _to(int(st.sys), st.pos + Vector3(0, 190, 0), 20.0)   # over it: haulers stand level with it


func _to(to: int, spot: Vector3, stop: float) -> Dictionary:
	var here: int = g.ship_system(s)
	if here != to:
		var way: Array = g.route(here, to)
		if way.is_empty():
			return _hold()
		var next: int = way[0]
		var gate: Vector3 = g.jump_point(here, next)
		if s.global_position.distance_to(gate) < g.JUMP_RANGE * 0.8:
			var dep: Array = g.depart_helm(s, next)
			if dep[1] and s.jump_charge <= 0.0 and t - pressed > 3.0:
				s.jump_target = next
				dep[0]["jump"] = s._jump_seen + 1
				pressed = t
			return dep[0]
		aim = gate
		return FarmBot.steer(s, arena, gate, 200.0)
	aim = spot
	# Near a base the bot goes by hand, at a station it swings to and fro; a person lets go of cruise and
	# is there in DOCKING s.
	if s.global_position.distance_to(spot) < 40.0:
		return _hold()
	if s.global_position.distance_to(spot) < 2600.0 and stop < 1000.0:
		s.global_position = spot
		s.velocity = Vector3.ZERO
		busy = DOCKING
		return _hold()
	return FarmBot.steer(s, arena, spot, stop)

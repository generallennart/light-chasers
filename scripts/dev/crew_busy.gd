extends "res://scripts/dev/duel_sim.gd"
## What each of 2 to 5 people aboard does in a real fight, and how long they
## stand with nothing to do (vision, 28 Dec: a plan where somebody is idle for
## more than a fifth of a fight). Side A is a ship of people: a pilot, gunners
## (bots with a person's hands play them in their seats), the rest on foot.
## Whoever is up fights fires, closes holes, carries to what runs dry and mends
## what is worst, over the real ways and times. A gunner gets up for the own
## gun only, when nobody on foot is free. Side B is the same ship with a bot crew.
##   --headless --fixed-fps 60 -- --offline --spectate --crew-busy=Vanguard,Citadel
##      [--busy-people=2,3,4,5] [--busy-n=4] [--busy-foe=NAME] [--busy-secs=240] [--busy-rise=4]
## --busy-rise: a gunner without a shot for so long gets up for work on foot and
## sits down again once the gun reaches the enemy or nothing is left to do.

const LOOK := 0.4       # s to turn and find the next thing
const LOW := 0.5        # store under this share is worth a trip
const DRY := 0.15       # a gunner gets up for the own gun
const SORE := 0.9       # health under this share is worth mending
const LATELY := 3.0     # s since the last shot: this gunner has something to do

var _ships: PackedStringArray = []
var _people: Array = [2, 3, 4, 5]
var _foe := ""
var _rise := INF
var _all := {}   # person's name -> sums


func _ready() -> void:
	Net.settings.bots = 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--crew-busy="):
			_ships = a.get_slice("=", 1).split(",")
		elif a.begins_with("--busy-people="):
			_people = Array(a.get_slice("=", 1).split(",")).map(func(x): return int(x))
		elif a.begins_with("--busy-n="):
			_n = int(a.get_slice("=", 1))
		elif a.begins_with("--busy-foe="):
			_foe = a.get_slice("=", 1)
		elif a.begins_with("--busy-rise="):
			_rise = float(a.get_slice("=", 1))
		elif a.begins_with("--busy-secs="):
			_limit = float(a.get_slice("=", 1))
	await _frames(3)
	for ship in _ships:
		for p: int in _people:
			await _fights(ship, p)
	print("CREW BUSY DONE")
	get_tree().quit(0)


func _fights(ship: String, people: int) -> void:
	_all = {}
	var ends := [0, 0, 0]
	var secs := 0.0
	var left := [0.0, 0.0]   # health left of both sides, 0 when lost
	for k in _n:
		await _clear()
		arena._projectiles.clear()
		var side := 1.0 if k % 2 == 0 else -1.0
		var s := _spawn(0, ship, Vector3(0, 400, side * _gap * 0.5), 0.0 if side > 0.0 else PI)
		var foe := _spawn(1, _foe if _foe != "" else ship, Vector3(0, 400, -side * _gap * 0.5), PI if side > 0.0 else 0.0)
		s.set_meta("crew_rule", true)
		s.set_meta("crew_start", 0)
		s.set_meta("dev_no_haul", true)
		var guns: Array = CrewDrones.guns(s)
		var crew := []
		for i in people:
			var seat: String = "helm" if i == 0 else (guns[i - 1] if i <= guns.size() else "")
			crew.append({"id": 90000 + i, "name": "pilot" if i == 0 else ("gunner %d" % i if seat != "" else "on foot %d" % (i - guns.size())), "seat": seat, "up": seat == "",
				"at": ShipInterior.tile_center(ShipInterior.seat_tile(s, seat if seat != "" else "helm")), "job": {}, "t": 0.0, "shot": -99.0, "cool": {}, "could": false, "dull": 0.0, "sum": {}})
		if k == 0:
			print("BUSY %s stations: %s, health of the parts %d" % [ship, ", ".join(s.seats().map(func(q): return "%s = %s" % [q, "+".join(range(s.types.size()).filter(func(i): return s.seat_of[i] == q and Defs.MODULES[s.types[i]].has("weapon")).map(func(i): return s.types[i]))])), Array(s.max_hp).reduce(func(a, b): return a + b)])
		_seats(s, crew)
		await _frames(2)
		var clock := Time.get_ticks_msec()
		var t0: float = arena._time
		var began := false
		var last: float = arena._time
		while arena._time - t0 < _limit and s.alive and foe.alive:
			await _frames(3)
			if not is_instance_valid(s) or not s.alive:
				break
			var dt: float = arena._time - last
			last = arena._time
			if not began:
				began = s.last_hit > t0 or s.last_fired > t0
				if not began:
					t0 = maxf(t0, arena._time - 60.0)
					continue
				t0 = arena._time
			for c: Dictionary in crew:
				_live(s, c, crew, dt)
			_seats(s, crew)
		secs += arena._time - t0
		for side_ship in [s, foe]:
			if is_instance_valid(side_ship) and side_ship.alive:
				left[int(side_ship == foe)] += Array(side_ship.hp).reduce(func(a, b): return a + b) / Array(side_ship.max_hp).reduce(func(a, b): return a + b) / _n
		print("  fight %d: %.0f s, counted %s, took %d s" % [k + 1, arena._time - t0, began, (Time.get_ticks_msec() - clock) / 1000])
		ends[0 if is_instance_valid(s) and s.alive and not (is_instance_valid(foe) and foe.alive) else 1 if not (is_instance_valid(s) and s.alive) else 2] += 1
		for c: Dictionary in crew:
			var to: Dictionary = _all.get_or_add(c.name, {})
			for w in c.sum:
				to[w] = float(to.get(w, 0.0)) + c.sum[w]
	print("BUSY %s, %d people: won %d, lost %d, open %d, %.0f s a fight, health left %.0f%% to %.0f%%" % [ship, people, ends[0], ends[1], ends[2], secs / _n, left[0] * 100.0, left[1] * 100.0])
	for who in _all:
		var m: Dictionary = _all[who]
		var all := 0.0
		for w in ["fly", "shoot", "wait", "off", "carry", "fire", "hole", "mend", "plate", "back", "idle"]:
			all += float(m.get(w, 0.0))
		var part := func(w: String) -> int: return roundi(100.0 * float(m.get(w, 0.0)) / maxf(all, 0.1))
		print("  %-10s idle %3d%% | flies %d shoots %d, no shot %d, gun off %d | carries %d, fires %d, holes %d, mends machines %d, plating %d %% | a minute: %.1f trips, %.0f health mended%s" % [who,
			part.call("idle") + part.call("wait") + part.call("off"), part.call("fly"), part.call("shoot"), part.call("wait"), part.call("off"), part.call("carry"), part.call("fire"), part.call("hole"),
			part.call("mend"), part.call("plate"), float(m.get("trips", 0.0)) / maxf(all, 0.1) * 60.0, float(m.get("health", 0.0)) / maxf(all, 0.1) * 60.0,
			" | no shot but work on foot: %d%%, got up %.1f times a minute, walks back %d%%" % [part.call("could"), float(m.get("rises", 0.0)) / maxf(all, 0.1) * 60.0, part.call("back")] + " | no shot because: " + ", ".join(m.keys().filter(func(w): return w.begins_with("why ")).map(func(w): return "%s %d%%" % [w.trim_prefix("why "), part.call(w)])) if who.begins_with("gunner") else ""])


## Who sits is played by a bot with a person's hands, who is up is counted aboard.
func _seats(s: Node, crew: Array) -> void:
	var sat := []
	for c: Dictionary in crew:
		if c.up:
			arena.crew[c.id] = {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos.erase(c.id)
		else:
			arena.crew.erase(c.id)
			sat.append(c.seat)
	s.set_meta("dev_people", sat)


func _live(s: Node, c: Dictionary, crew: Array, dt: float) -> void:
	var did := "idle"
	if not c.up:
		did = "fly"
		if c.seat != "helm":
			var mine: Array = range(s.types.size()).filter(func(i): return s.seat_of[i] == c.seat and Defs.MODULES[s.types[i]].has("weapon") and s.hp[i] > 0.0)
			for i in mine:   # a reload that began since the last look = it fired
				if s.cooldown[i] > c.cool.get(i, 0.0) or s._wind_t.has(i):
					c.shot = maxf(c.shot, arena._time + maxf(0.0, s.cooldown[i] - LATELY + 1.0))
				c.cool[i] = s.cooldown[i]
			did = "shoot" if arena._time - c.shot < LATELY else "off" if mine.is_empty() or mine.all(func(i): return not s.is_online(i)) else "wait"
			if did == "wait":   # why not: past the arc, nothing loaded, or slow and far
				var b := IdleGun.bears(arena, s, c.seat)
				var foe = arena.ships.get(s.target_id)
				var why := "past" if b == 0 else "empty" if mine.all(func(i): return not s.is_online(i) or not Supply.can_fire(s, i)) else "no enemy" if b < 0 else \
					"bears, %d00 m" % (int(foe.global_position.distance_to(s.global_position)) / 100)
				c.sum["why " + why] = float(c.sum.get("why " + why, 0.0)) + dt
			if did in ["wait", "off"]:   # would there be work on foot meanwhile?
				c.t -= dt
				if c.t <= 0.0:
					var kept: float = s.reactor_store
					c.could = not _pick(s, c, crew).is_empty()
					s.reactor_store = kept
					c.t = LOOK
				if c.could:
					c.sum["could"] = float(c.sum.get("could", 0.0)) + dt
				c.dull += dt
				if c.could and c.dull >= _rise:
					c.up = true
					c.t = 0.0
					c.dull = 0.0
					c.sum["rises"] = float(c.sum.get("rises", 0.0)) + 1.0
					c.sum[did] = float(c.sum.get(did, 0.0)) + dt
					return
			else:
				c.dull = 0.0
			var dry := mine.filter(func(i): return s.store_max[i] > 0.0 and s.store[i] / s.store_max[i] < DRY)
			if not dry.is_empty() and not crew.any(func(o): return o.seat == "" and (o.job.is_empty() or o.job.get("parts", {}).has(dry[0]))) \
					and not crew.any(func(o): return o.job.get("parts", {}).has(dry[0])):
				var trip := _load(s, ShipInterior.tile_center(ShipInterior.seat_tile(s, c.seat)), dry, [])
				if not trip.is_empty():
					var home := ShipInterior.tile_center(ShipInterior.seat_tile(s, c.seat))
					trip.left += CarryWalk.leg_home(s, trip.end, home)
					trip.end = home
					c.job = trip
					c.up = true
	else:
		c.t -= dt
		if c.job.is_empty() and c.t <= 0.0:
			if c.seat == "" or not _reaches(s, c.seat):
				c.job = _pick(s, c, crew)
			if c.job.is_empty() and c.seat != "":
				var home := ShipInterior.tile_center(ShipInterior.seat_tile(s, c.seat))
				c.job = {"what": "back", "left": CarryWalk.leg_home(s, c.at, home), "end": home}
			c.t = LOOK
		if not c.job.is_empty():
			did = c.job.what
			_work(s, c, dt)
	c.sum[did] = float(c.sum.get(did, 0.0)) + dt


## A gun of that station works and has the enemy in its arc.
func _reaches(s: Node, seat: String) -> bool:
	var foe = arena.ships.get(s.target_id)
	return foe != null and range(s.types.size()).any(func(i): return s.seat_of[i] == seat and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon") and s.is_online(i) \
		and Gunnery.in_arc(s, i, (foe.global_position - s.global_transform * s.cell_pos(i)).normalized()))


func _work(s: Node, c: Dictionary, dt: float) -> void:
	var j: Dictionary = c.job
	if j.left > 0.0:   # on the way; the last part of it is taking and plugging in
		j.left -= dt
		if j.left > 0.0:
			return
		if j.what == "carry":
			for i: int in j.parts:
				if s.hp[i] > 0.0:
					s.store[i] = minf(s.store_max[i], s.store[i] + j.parts[i])
			c.sum["trips"] = float(c.sum.get("trips", 0.0)) + 1.0
			c.at = j.end
			c.job = {}
			if c.seat != "" and _rise == INF:
				c.up = false
			return
		c.at = j.end
	if j.what == "back":
		c.job = {}
		c.up = false
		return
	if j.what in ["fire", "hole"]:
		var had: Dictionary = s.fires if j.what == "fire" else s.breaches
		if not had.has(j.tile) or not Hazards.work(s, c.at, dt):
			c.job = {}
		return
	var i: int = j.part
	if s.hp[i] >= s.max_hp[i] * 0.995 or s.part_gone(i):
		c.job = {}
		return
	var was: float = s.hp[i]
	s.heal_module(i, Defs.REPAIR_RATE * dt * Hulk.mend_rate(s, 0), 0)
	c.sum["health"] = float(c.sum.get("health", 0.0)) + s.hp[i] - was


## What a person on foot does next: fire, hole, what runs dry, what is worst.
func _pick(s: Node, c: Dictionary, crew: Array) -> Dictionary:
	var taken := crew.filter(func(o): return o != c and not o.job.is_empty()).map(func(o): return o.job)
	for what in ["fire", "hole"]:
		var near := [INF]
		for t in (s.fires if what == "fire" else s.breaches):
			if not t is Vector3i or taken.any(func(o): return o.get("tile") == t) or (what == "hole" and float(s.breaches[t]) >= 1.0) or not ShipInterior.walkable(s, t):
				continue
			var way = BayDrones.way(s, c.at, func(_p, q): return q == t)
			if way != null and way.size() < near[0]:
				near = [way.size(), t]
		if near[0] < INF:
			return {"what": what, "tile": near[1], "left": near[0] * FloorPlan.SPOT / Defs.WALK_SPEED + LOOK, "end": ShipInterior.tile_center(near[1])}
	var low := range(s.types.size()).filter(func(i): return s.store_max[i] > 0.0 and s.hp[i] > 0.0 and s.store[i] / s.store_max[i] < LOW and not taken.any(func(o): return o.get("parts", {}).has(i)))
	low.sort_custom(func(a, b): return s.store[a] / s.store_max[a] < s.store[b] / s.store_max[b])
	if not low.is_empty():
		var trip := _load(s, c.at, low, taken)
		if not trip.is_empty():
			return trip
	for plating in [false, true]:
		var worst := [INF, -1]
		for i in s.types.size():
			if s.ghost[i] or s.part_gone(i) or ShipInterior.is_structure(s.types[i]) != plating or taken.any(func(o): return o.get("part") == i):
				continue
			var f: float = s.hp[i] / s.max_hp[i]
			if f < SORE and f < worst[0] and CarryWalk.leg(s, c.at, i)[0] < 60.0:
				worst = [f, i]
		if worst[1] >= 0:
			var l := CarryWalk.leg(s, c.at, worst[1])
			return {"what": "plate" if plating else "mend", "part": worst[1], "left": l[0] + LOOK, "end": l[1]}
	return {}


## One trip with full arms to the driest parts of one kind. {} = no load ready.
func _load(s: Node, from: Vector3, low: Array, taken: Array) -> Dictionary:
	for first: int in low:
		var kind := CarryWalk._kind(s, first)
		var ready := int(s.reactor_store) if kind == "energy" else 99
		if ready < 1:
			continue
		var want: Array = [first] + range(s.types.size()).filter(func(i): return i != first and s.store_max[i] > 0.0 and s.hp[i] > 0.0 and CarryWalk._kind(s, i) == kind and s.store[i] / s.store_max[i] < 0.6 and not taken.any(func(o): return o.get("parts", {}).has(i)))
		var trip := CarryWalk._trip(s, from, kind, want, s.store_max, s.store, ready)
		if trip[0] > 200.0 or trip[1].is_empty():
			continue
		var end := from
		for i in trip[1]:
			end = CarryWalk.leg(s, end, i)[1]
		if kind == "energy":
			s.reactor_store -= trip[1].size()
		# _trip counts the way back to where it began: one on foot goes on from there.
		return {"what": "carry", "parts": trip[1], "left": maxf(1.0, trip[0] - CarryWalk.leg_home(s, end, from) - LOOK), "end": end}
	return {}

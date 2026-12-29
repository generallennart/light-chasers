class_name ClearWay
## CLEAR WAY (vision plan PASS 23 Dec, HUD agreed the placement): when a
## region stops the cruise (dust ahead) or holds it to a crawl for a few
## seconds (rock ring, standing belt, burning disc, the wind going inward), one warm arrow
## shows the way round: the first turning point of a route on a grid of what
## holds a cruise in this system (GalaxyGen.route_len's own grid is too
## coarse here: beside a cloud it found no way, and a straight line went
## through the dust).
## Goal order: the live objective (or its gate), the gate or Outpost the nose
## or the heading points at, else the far side of the region along the heading
## ("out of the dust"). Client side, from synced positions; body_warn draws
## the arrow, galaxy_hud the dashed map line.

const COL := Color("f0c080")       # way-back family (body_warn._draw_home)
const CRAWL_DELAY := 3.0           # s of crawl before the arrow shows
const NEXT_M := 300.0              # move on to the next point this close
const EVERY := 1.0                 # s between route updates
const GATE_COS := 0.82             # nose / heading within ~35 deg of a gate
const LINGER := 20.0               # s it stays after the key is let go (time to turn)
const OFF_WAY := 6.0               # s flying another way before it gives up
const N := 128                     # grid cells across the play disc
static var BUILD_MS := 1.5              # ms of a frame spent on the grid (ready before it is needed)
const COST_IN := 40.0              # a blocked cell costs this many free ones: only where no way round exists
const COST_STAR := 60.0            # by the star or between a pair: only to get out of there
const COST_NEAR := 3.0             # next to a blocked cell: keep a margin where there is room
## Plate words: round what is ahead, or out of what you are in (a ring, a
## disc and a wind only slow a ship that is already inside).
const ROUND := {"strange wind": "around the strange wind", "dust": "around the dust", "soot": "around the soot", "nebula": "around the nebula"}
const OUT := {"strange wind": "out of the strange wind", "nebula": "out of the nebula", "dust": "out of the dust", "soot": "out of the soot", "ring": "out of the rock ring",
	"belt": "out of the asteroid belt", "torn": "out of the debris", "shards": "out of the shattered belt", "split": "out of the planet's rock",
	"disc": "out of the burning disc", "wind": "out of the stellar wind", "arm": "out of the dust arm", "dust_ring": "out of the dust ring", "field": "out of the magnetic field", "tail": "out of the glowing nebula", "gas_ring": "out of the glowing nebula", "gas_disc": "out of the sun's gas disc"}
## The region's name in the stop and crawl lines (same kind as the plate).
const NAME := {"strange wind": "strange wind", "nebula": "nebula", "dust": "dust", "soot": "soot", "ring": "rock ring", "belt": "asteroid belt", "torn": "debris of a torn planet",
	"shards": "shattered belt", "split": "rock of a broken planet", "disc": "burning disc", "wind": "stellar wind", "arm": "dust arm", "dust_ring": "dust ring", "field": "magnetic field", "tail": "glowing nebula", "gas_ring": "glowing nebula", "gas_disc": "gas disc of a sun"}

static var active := false
static var kind := ""              # dust / soot / ring / belt / shards / disc / wind
static var crawl := false          # cruise slowed (not stopped)
static var inside := false         # you are in the region now
static var point := Vector3.ZERO   # world: where the arrow points now
static var goal := Vector3.ZERO    # world: where the way leads
static var goal_kind := ""         # goal / gate / out
static var path: Array = []        # world points, ship first (map line)
static var sys_id := -1
static var no_way := false         # a nebula holds you, and round it is not quicker
static var _next := 0.0
static var _crawl_t := -1.0
static var _off_t := -1.0
static var _seen := -100.0
static var _seen_in := -100.0      # when a region last held the cruise (_seen goes on while you follow the arrow)
static var shot := ""              # dev still: this region kind holds the cruise


## A lesson's way out (the hazard tour): the same arrow and plate, also where
## nothing holds the cruise. tutorial.gd sets both every frame; "" = none.
static var lesson_words := ""      # "out of the nebula"
static var lesson_point := Vector3.ZERO


static func plate() -> String:
	if not active:
		return ""
	if lesson_words != "":
		return "CLEAR WAY · " + lesson_words
	if not _over.is_empty():
		return "CLEAR WAY · %s the dust" % over_word(float(_over.get("up", signf(_over.h))))
	return "CLEAR WAY · " + str((OUT if inside or goal_kind == "out" else ROUND).get(kind, "around it"))


## As the pilot sees it, whose view rolls with the ship: 1 = towards their own up.
static func over_word(up: float) -> String:
	return "over" if up > 0.5 else "under" if up < -0.5 else "out of"


## Status line while the cruise crawls (the stop has its own note).
static func crawl_line() -> String:
	if no_way and Defs.game_time() - _seen_in <= 1.0:
		return "CRUISE SLOWED: " + str(NAME.get(kind, kind))
	if not active or not crawl or Defs.game_time() - _seen_in > 1.0:
		return ""   # out of it: the arrow may still lead round, but nothing slows you
	return "CRUISE SLOWED: %s. Clear way: follow the arrow" % NAME.get(kind, kind)


static func clear() -> void:
	active = false
	kind = ""
	crawl = false
	no_way = false
	_paper = {}
	_over = {}
	_try = {}
	path = []


## What is holding the cruise: "" or a region kind. Stopped by dust (the
## note is set by systems._step_dust), or crawling for CRAWL_DELAY s.
static func why(g, ship: Node) -> Array:
	var sid: int = g.ship_system(ship)
	var sy: Dictionary = g.system(sid)
	if sy.is_empty():
		return ["", false]
	var local: Vector3 = ship.global_position - sy.offset
	if shot != "":
		return [shot, shot != "dust"]
	# (The note stays while the key is held, also once the cruise runs again.)
	if ShipSystems.is_dust_note(ship.jump_note) and ship.cruise_state != 2:
		return ["strange wind" if ShipSystems.is_wind_note(ship.jump_note) else "dust", false]
	if not ship.get("cruise"):
		_crawl_t = -1.0
		return ["", false]
	var k := ""
	if not Phenomena.burn_ring_at(sy, local).is_empty():
		k = "disc"
	elif g.get("belts") and g.belts.in_disc_ring(sid, local):
		k = "ring"
	elif g.get("belts") and not g.belts.stand_at(sid, local).is_empty():
		k = _stand_kind(g.belts.stand_at(sid, local))
	elif WindArm.arm_at(sy, local, WindArm.clock) > 0.3:
		k = WindArm.word(sy)
	elif Phenomena.soot_in(sy, local, g.phenomena.clock()):
		k = "soot"
	elif Phenomena.in_shell_wind(sy, local) and (ship.velocity as Vector3).dot(Vector3(local.x, 0.0, local.z)) < 0.0:
		k = "wind"
	elif MagField.at(sy, local):
		k = "field"
	elif _nebula_at(sy, local) and not ShipSystems.in_fight(ship, g.arena):
		k = "nebula"
	if k == "":
		_crawl_t = -1.0
		return ["", false]
	var now := Defs.game_time()
	if _crawl_t < 0.0:
		_crawl_t = now
	return [k if now - _crawl_t >= CRAWL_DELAY else "", true]


## Free again but not round it yet: the arrow stays while you turn, and while
## you cruise from corner to corner. It goes once the goal lies straight
## ahead of you, or when you fly another way for OFF_WAY s.
static func _still_following(ship: Node, now: float) -> bool:
	# Who hides in a cloud, or fights in one, needs no way out of it.
	if kind == "nebula" and (not ship.get("cruise") or ShipSystems.in_fight(ship, ship.get("arena_node"))):
		return false
	if crawl and not ship.get("cruise"):
		return now - _seen < LINGER
	if path.size() <= 2:
		return false
	if not ship.get("cruise"):
		_off_t = -1.0
		return now - _seen < LINGER
	_seen = now
	var flat := Vector3(1, 0, 1) if _over.is_empty() else Vector3.ONE   # over a ring it goes straight up or down
	var to: Vector3 = (point - ship.global_position) * flat
	var v: Vector3 = (ship.velocity as Vector3) * flat
	# A heavy ship swings its nose round long before its flight follows: turning to
	# the arrow is following it (a Vanguard lost it every time it came out of a cloud).
	var nose: Vector3 = (-ship.global_basis.z * flat).normalized()
	if v.length() < 20.0 or v.normalized().dot(to.normalized()) > 0.5 or nose.dot(to.normalized()) > 0.7:
		_off_t = -1.0
	elif _off_t < 0.0:
		_off_t = now
	return _off_t < 0.0 or now - _off_t < OFF_WAY


## Inside a glowing, dark or charged cloud: it holds the cruise at its slowest,
## and nothing said so (a pilot spent five minutes in one, 28 Dec).
static func _nebula_at(sy: Dictionary, local: Vector3) -> bool:
	return sy.type != "tangle" and GalaxyGen.cloud_at(sy, local)


static func _stand_kind(f: Dictionary) -> String:
	return "split" if f.has("split") else "torn" if f.get("torn", false) else ("shards" if f.has("shards") else "belt")


static func blocked(g, k: String, sy: Dictionary, sid: int, local: Vector3, t: float) -> bool:
	match k:
		"strange wind":   # (a ship behind a raised shield is not stopped by it, its way still goes round)
			return local.length() < GalaxyGen.strange_wind(sy) * 1.02
		"dust":
			return Phenomena.grit_at(sy, local, t)
		"soot":
			return Phenomena.soot_in(sy, local, t)
		"ring":
			return g.get("belts") != null and g.belts.in_disc_ring(sid, local)
		"belt", "shards", "torn", "split":
			return g.get("belts") != null and not g.belts.stand_at(sid, local).is_empty() and _stand_kind(g.belts.stand_at(sid, local)) == k
		"disc":
			return not Phenomena.burn_ring_at(sy, local).is_empty()
		"wind":
			return Phenomena.in_shell_wind(sy, local)
		"nebula":
			return _nebula_at(sy, local)
		"arm", "dust_ring", "gas_ring", "gas_disc":
			return WindArm.arm_at(sy, local, t) > 0.3
	return false


## Per frame from body_warn (cheap: the route is redone every EVERY s).
static func update(arena: Node, ship: Node, hud = null, force := false) -> void:
	var g = arena.get("galaxy") if arena else null
	if g == null or ship == null or not is_instance_valid(ship) or not g.has_method("ship_system"):
		clear()
		return
	var sid0: int = g.ship_system(ship)
	var sy0: Dictionary = g.system(sid0)
	if sy0.is_empty() or not sy0.has("features") or str(sy0.get("type", "")) == "":   # nowhere yet: a friend who has just joined
		clear()
		return
	if not _over.is_empty():
		_over["up"] = ship.global_basis.y.y * signf(_over.h)
	var w: Array = why(g, ship)
	var compared := false
	if lesson_words != "":
		kind = str(w[0]) if w[0] != "" else "lesson"
		crawl = w[0] != "" and w[1]
		inside = true
		goal_kind = "out"
		sys_id = sid0
		point = lesson_point
		goal = lesson_point
		path = [ship.global_position, lesson_point]
		active = true
		return
	if kind == "lesson":
		clear()
	# Ready before it is needed; faster once the cruise is held.
	var ready: bool = build(g, sid0, sy0, g.phenomena.clock() if g.get("phenomena") else 0.0, BUILD_MS if w[0] == "" else BUILD_MS * 4.0)
	if active and ready and _climb_step(g, sid0, sy0, BUILD_MS):
		_next = 0.0
	var now := Defs.game_time()
	if w[0] != "":
		_seen = now
		_seen_in = now
		_off_t = -1.0
	elif active and sys_id == sid0 and (_still_following(ship, now) or now - _up_t < SHOWN and ship.get("cruise")):
		w = [kind, crawl]   # once up it stays a moment: no blinking as the nose swings over a cloud's edge
	elif early and ready:
		var run := _paper if not active else {}
		if active and _off_t >= 0.0 and now - _off_t >= OFF_WAY:   # you saw it and fly on: not again for the same goal
			_passed_at = _early_led
			_passed_t = now
		clear()
		_paper = run
		var k := _look_ahead(g, ship, sid0, sy0, hud, now)
		if k == "":
			return
		w = [k, false]
		compared = true
		_seen = now
		_off_t = -1.0
	else:
		clear()
		return
	if not ready:
		return
	var sid: int = sid0
	var sy: Dictionary = sy0
	var off: Vector3 = sy.offset
	var local: Vector3 = ship.global_position - off
	var t: float = g.phenomena.clock() if g.get("phenomena") else 0.0
	if no_way and kind == w[0] and sys_id == sid and not force and now < _next:
		return
	if active and kind == w[0] and sys_id == sid and not force:
		# Close to the turning point: on to the next one (no wait).
		if (point - ship.global_position).length() < NEXT_M and path.size() > 2:
			_next = 0.0
		if now < _next:
			return
	var comparing: bool = not _paper.is_empty() and not _paper.has("leads") and _paper.get("sys") == sid and w[1]
	if comparing and not _compare(g, sid, sy, BUILD_MS):
		return
	_next = now + EVERY
	# The way bends off, so the nose leaves the goal: it is kept while the
	# arrow is up (a main goal, the Core, may still move or replace it).
	var kept: bool = active and sys_id == sid and goal_kind in ["gate", "out"]
	kind = w[0]
	crawl = w[1]
	sys_id = sid
	inside = (crawl and _seen_in == now) or blocked(g, kind, sy, sid, local, t)
	# The goal.
	var gl = _goal_of(g, ship, sid, sy, hud)
	if not kept and now - _led_at < STILL_THERE and _led_sys == sid \
			and (gl == null or gl[1] == "gate" and _led.distance_to(ship.global_position) < (gl[0] as Vector3).distance_to(ship.global_position)):
		gl = [_led, "gate"]   # held once more short of where it was led: on there, not to a gate far behind or just "out"
	var gpos: Vector3
	if kept and (gl == null or gl[1] != "goal"):
		gpos = goal - off
	elif gl != null:
		gpos = gl[0] - off
		goal_kind = gl[1]
	else:
		gpos = _far_side(g, ship, sid, sy, local, t)
		goal_kind = "out"
	# The ways are open in the system's plane, and a gate lies up to some kilometres off
	# it: there a cloud can close what is free below (seed 5: a Vanguard 9 km up was led
	# into dust and crept there for good). So the way comes down at its first corner.
	if not kept or (gl != null and gl[1] == "goal"):
		_goal_y = gpos.y
	gpos.y = 0.0
	if active and kind == "nebula" and (gpos + off - goal).length() > 5000.0:
		active = false   # another goal: is round quicker there too?
	goal = gpos + off
	var pts := _way_over(g, sid, sy, local, gpos, t) if kind == "dust" else []
	if pts.size() == 1:
		_next = 0.0
		return
	if pts.is_empty():
		pts = _climb(g, sid, sy, _route(g, sid, sy, local, gpos, t), t)
	# What only slows is often crossed quicker than flown round (and in a nebula
	# nobody sees far): an arrow only where going round saves time. The way out of
	# a soot cloud led back to where the ship came from, again and again (map 11).
	var worth := not crawl or active or compared
	if not worth:
		if not comparing:
			_begin(sy, pts, kind)
			_paper["sys"] = sid
			if not _compare(g, sid, sy, BUILD_MS):
				_next = 0.0
				return
		worth = _paper.leads
		_paper = {}
	if not worth and inside:
		var seen_in := _seen_in
		var held := kind
		clear()
		kind = held
		sys_id = sid
		_seen_in = seen_in
		no_way = true
		_next = now + 5.0   # look again then
		return
	no_way = false
	var best := 1
	if (pts[1] as Vector3).distance_to(local) < NEXT_M and pts.size() > 2:
		best = 2
	point = (pts[best] as Vector3) + off
	if goal_kind == "gate":
		_led = gl[0] if gl != null and not kept else goal
		_led_at = now
		_led_sys = sid
	path = [ship.global_position]
	for i in range(best, pts.size()):
		path.append((pts[i] as Vector3) + off)
	if not active:
		_up_t = now
	active = true


## Before anything holds the cruise: a pilot who cruises at a gate or an Outpost
## through a region that will hold it sees the way round at once, not at its edge
## (29 Dec 2026: flying up to it and back again cost 20 to 50 s in every system).
const EARLY_COS := 0.94            # the nose within 20 deg of where it goes
const EARLY_FAR := 12000.0         # m: nearer than this just fly
static var early := true
const SHOWN := 4.0                 # s an arrow stays at least, while you cruise
static var _up_t := -1000.0
const PASSED := 45.0               # s without an early arrow to a goal after you flew on past one
static var _passed_at := Vector3.INF
static var _passed_t := -1000.0
const STILL_THERE := 60.0          # s after an arrow in which its goal, if nearer, counts before what the nose is on
static var _led := Vector3.INF
static var _led_at := -1000.0
static var _led_sys := -1              # places of all systems share one origin: a place means nothing without it
const EARLY_OTHER := 5.0           # s of flying at another place than the one it led to, before it speaks again
static var _early_next := 0.0
static var _early_led := Vector3.INF   # where the last early arrow led
static var _early_at := Vector3.INF    # what the nose is on, and since when
static var _early_t := 0.0
static var _early_sys := -1
static func _look_ahead(g, ship: Node, sid: int, sy: Dictionary, hud, now: float) -> String:
	if not ship.get("cruise") or ship.cruise_state != 2 or ShipSystems.in_fight(ship, g.arena):
		_paper = {}
		return ""
	if _paper.get("early", "") == "":
		_paper = {}
		if now < _early_next:
			return ""
		_early_next = now + 1.0
		var gl = _goal_of(g, ship, sid, sy, hud)
		if gl == null or _arriving(g, ship, sid, sy):
			return ""
		var a: Vector3 = (ship.global_position - sy.offset) * Vector3(1, 0, 1)
		var b: Vector3 = (gl[0] - sy.offset) * Vector3(1, 0, 1)
		var nose: Vector3 = (-ship.global_basis.z * Vector3(1, 0, 1)).normalized()
		if a.distance_to(b) < EARLY_FAR or nose.dot(a.direction_to(b)) < EARLY_COS:
			return ""
		if _early_at.distance_to(gl[0]) > 5000.0:
			_early_at = gl[0]
			_early_t = now
		if _early_sys == sid and _early_led.distance_to(gl[0]) > 5000.0 and now - _early_t < EARLY_OTHER:
			return ""   # turning past another gate is not flying at it
		if now - _passed_t < PASSED and _passed_at.distance_to(gl[0]) < 5000.0:
			return ""
		var k := _first_held(g, sid, sy, a, b)
		if k == "":
			return ""
		var pts := _route(g, sid, sy, a, b, g.phenomena.clock() if g.get("phenomena") else 0.0)
		if pts.size() <= 2:
			return ""
		_begin(sy, pts, k)
		_paper["early"] = k
		_paper["sys"] = sid
		if k == "dust":
			_paper["leads"] = true   # it stops the cruise: there is no other way
	if not _compare(g, sid, sy, BUILD_MS):
		return ""
	var kind_: String = _paper.early if _paper.leads else ""
	_paper = {}
	if kind_ == "":
		_early_next = now + 4.0
	else:
		_early_led = _early_at
		_early_sys = sid
	return kind_


## Coming up to a gate or an Outpost: the nose may cross another one far behind it.
static func _arriving(g, ship: Node, sid: int, sy: Dictionary) -> bool:
	var at: Array = sy.get("links", []).filter(func(to): return sy.jumps.has(to)).map(func(to): return (sy.jumps[to] as Vector3) + sy.offset)
	for b in g.arena.ships.values():
		if is_instance_valid(b) and b.alive and b != ship and MatchRules.is_base(b) and g.ship_system(b) == sid:
			at.append(b.global_position)
	for p: Vector3 in at:
		var to: Vector3 = p - ship.global_position
		if to.length() < EARLY_FAR and to.dot(ship.velocity) > 0.0:
			return true
	return false


## What holds a cruise first on the straight line ("" = nothing does).
static func _first_held(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3) -> String:
	var t: float = g.phenomena.clock() if g.get("phenomena") else 0.0
	var n := maxi(int(a.distance_to(b) / _cell(sy) * 2.0), 1)
	var first := ""
	for i in range(1, n):
		var p := a.lerp(b, float(i) / n)
		var c := _to_cell(sy, p)
		if _mask[c.y * N + c.x] == 0 or _mask[c.y * N + c.x] == 2:
			continue
		for k: String in _kinds:
			if blocked(g, k, sy, sid, p, t):
				if k == "dust":
					return k   # dust anywhere on it stops you: that counts most
				if first == "":
					first = k
	return first


## Roughly how long a way takes: slow through what holds a cruise; in the open as
## bots flew it (216 legs, 29 Dec 2026), corners and all.
const SLOW_MS := 800.0
static func saves(sy: Dictionary, pts: Array) -> bool:
	return _secs(sy, pts) < _secs(sy, [pts[0], pts[-1]]) * 0.8 - 5.0


## No arrow may lead to a slower way (vision 29 Dec 2026): before it comes up,
## both ways are flown on paper through all that slows a ship, not nebulae alone.
static func leads(g, sid: int, sy: Dictionary, pts: Array, ahead := "nebula") -> bool:
	_begin(sy, pts, ahead)
	while not _compare(g, sid, sy, 1000.0):
		pass
	return _paper.leads


## The comparison runs a little per frame, like the grid (whole it takes 25 ms).
const PAPER_TOP := 22.0   # m/s
static var _paper := {}   # {pts, runs: [round, straight], leads}
static func _begin(sy: Dictionary, pts: Array, ahead := "nebula") -> void:
	var run := func(way: Array) -> Dictionary: return {"way": way, "t": 0.0, "v": PAPER_TOP * 8.0, "pulse": 0.0, "seg": 0, "x": 0.0, "done": false}
	_paper = {"pts": pts, "runs": [run.call(pts), run.call([pts[0], pts[-1]])]}
	if ahead == "nebula" and not saves(sy, pts):   # (the quick guess knows clouds only: a belt is far slower)
		_paper["leads"] = false


static func _compare(g, sid: int, sy: Dictionary, ms: float) -> bool:
	if _paper.has("leads"):
		return true
	var t0 := Time.get_ticks_usec()
	for run: Dictionary in _paper.runs:
		while not run.done:
			var a: Vector3 = run.way[run.seg]
			var d := a.distance_to(run.way[run.seg + 1])
			if run.x >= d:
				run.x -= d
				run.seg += 1
				run.done = run.seg >= run.way.size() - 1
				continue
			var m: Array = g.cruise_speed_at(sid, sy, sy.offset + a.lerp(run.way[run.seg + 1], run.x / d), run.pulse)
			run.pulse = m[1] + 1.0
			run.v += (float(m[0]) * PAPER_TOP - run.v) * 0.31
			run.x += maxf(run.v, PAPER_TOP)
			run.t += 1.0
			if run.t >= 400.0:
				run.done = true
			if Time.get_ticks_usec() - t0 > ms * 1000.0:
				return false
	# (vision 29 Dec: worth an arrow is 20 s, and a fifth of the time)
	_paper["leads"] = _paper.runs[0].t <= minf(_paper.runs[1].t * 0.8, _paper.runs[1].t - 20.0)
	return true


static func _secs(sy: Dictionary, pts: Array) -> float:
	var held := 0.0
	var free := 0.0
	for i in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var d := a.distance_to(pts[i])
		var n := maxi(int(d / _cell(sy) * 2.0), 1)
		for k in n:
			var c := _to_cell(sy, a.lerp(pts[i], (k + 0.5) / n))
			if _mask[c.y * N + c.x] == 1:
				held += d / n
			else:
				free += d / n
	return held / SLOW_MS + 3.15 * pow(free / 1000.0, 0.907) * pow(GalaxyGen.radius_of(sy) / 1000.0, -0.449)


## The grid of a system: 1 where any region holds a cruise (all kinds, so a
## way round the dust never leads into a ring), built a little per frame.
static var _draft: AStarGrid2D   # the grid while its weights are laid
static var _grid_key := ""
static var _mask := PackedByteArray()
static var _grid_i := 0
static var _rim := PackedInt32Array()   # free by their middle, but a corner lies in a region
static var _kinds: Array = []
static var _dust := PackedByteArray()
static var _shut := {}                 # cells inside a closed dust ring: nobody cruises in or out in the plane
static var _shut_r := 0.0
static var _over := {}                 # the way out of one: {side, h, to}
static var _grid: AStarGrid2D = null


static func _cell(sy: Dictionary) -> float:
	return GalaxyGen.radius_of(sy) * 2.2 / N


static func _to_cell(sy: Dictionary, p: Vector3) -> Vector2i:
	var c := _cell(sy)
	return Vector2i(clampi(int(p.x / c + N * 0.5), 0, N - 1), clampi(int(p.z / c + N * 0.5), 0, N - 1))


static func _at_cell(sy: Dictionary, c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5 - N * 0.5) * _cell(sy), 0.0, (c.y + 0.5 - N * 0.5) * _cell(sy))


## The region kinds a system has at all (the others need no test).
static func kinds_in(sy: Dictionary) -> Array:
	var out: Array = ["strange wind"] if GalaxyGen.strange_wind(sy) > 0.0 else []
	for f in sy.features:
		var k := ""
		if Phenomena.grit_cloud(sy, f):
			k = "dust"
		elif f.kind == "soot":
			k = "soot"
		elif f.kind == "mag_field":
			k = "field"
		elif f.has("arm"):
			k = WindArm.word(sy)
		elif f.get("burn", false):
			k = "disc"
		elif f.get("disc_ring", false):
			k = "ring"
		elif f.get("stand", false):
			k = _stand_kind(f)
		elif f.get("shell", false):
			k = "wind"
		elif CloudShape.is_cloud(f) and f.has("pos") and not f.has("orbit") and not f.has("motion") and str(f.kind) != "radiation_belt":
			k = "nebula"
		if k != "" and not k in out:
			out.append(k)
	return out


## True when the grid of this system is ready.
static func build(g, sid: int, sy: Dictionary, t: float, ms: float) -> bool:
	var key := "%d|%d" % [g.get_instance_id(), sid]
	if key != _grid_key:
		_grid_key = key
		_mask.resize(N * N)
		_mask.fill(0)
		_dust.resize(N * N)
		_dust.fill(0)
		_shut.clear()
		_try = {}
		_shut_r = 0.0
		_over = {}
		_grid_i = 0
		_rim.clear()
		_grid = null
		_draft = null
		_kinds = kinds_in(sy)
	if _grid != null:
		return true
	var t0 := Time.get_ticks_usec()
	while _grid_i < N * N:
		var p := _at_cell(sy, Vector2i(_grid_i % N, _grid_i / N))
		if _in_any(g, sid, sy, p, t):
			_mask[_grid_i] = 1
			_dust[_grid_i] = int("dust" in _kinds and blocked(g, "dust", sy, sid, p, t))
		_grid_i += 1
		if _grid_i % 16 == 0 and Time.get_ticks_usec() - t0 > ms * 1000.0:
			return false
	# Second pass: a free cell beside a blocked one counts as blocked when a
	# region reaches into it (the way clipped a cloud's rim, seed 20).
	while _grid_i < N * N * 2:
		var i := _grid_i - N * N
		var c := Vector2i(i % N, i / N)
		if _mask[i] == 0 and _beside_blocked(c):
			var mid := _at_cell(sy, c)
			var h := _cell(sy) * 0.4
			for o: Vector3 in [Vector3(h, 0, h), Vector3(-h, 0, h), Vector3(h, 0, -h), Vector3(-h, 0, -h)]:
				if _in_any(g, sid, sy, mid + o, t):
					_rim.append(i)
					break
		_grid_i += 1
		if _grid_i % 16 == 0 and Time.get_ticks_usec() - t0 > ms * 1000.0:
			return false
	# Third: the weights, a row at a time too (all at once held a picture for 25 ms on every arrival).
	if _draft == null:
		for i in _rim:
			_mask[i] = 1
		_find_shut(sy)
		for i: int in _shut:
			_mask[i] = 1
		_draft = AStarGrid2D.new()
		_draft.region = Rect2i(0, 0, N, N)
		_draft.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
		_draft.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		_draft.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		_draft.update()
		if Time.get_ticks_usec() - t0 > ms * 1000.0:
			return false
	var R := GalaxyGen.radius_of(sy)
	# Clear of the star, a hole or a pair of them, and of their heat.
	var lo := maxf(GalaxyGen.inner_orbit(sy) * 0.6, GalaxyGen.star_reach(sy) * 1.3)
	while _grid_i < N * N * 3:
		var z := _grid_i / N - N * 2
		for x in N:
			var c := Vector2i(x, z)
			var rho := _at_cell(sy, c).length()
			if rho < lo:
				# Never closed: a wide pair's homes lie inside this reach, and
				# a ship walled in there got a straight line through the dust.
				# Dust in here still counts as dust (a ship beside a cloud was
				# led along its edge and held there, seed 1).
				_draft.set_point_weight_scale(c, COST_STAR * (COST_IN if _mask[z * N + x] == 1 else 1.0))   # (plus COST_IN only, the way cut through dust that stops a cruise, seed 9)
				_mask[z * N + x] = 3
			elif rho > R * 1.08:
				_draft.set_point_weight_scale(c, COST_NEAR)
				if _mask[z * N + x] == 1:
					_draft.set_point_weight_scale(c, COST_IN)
			elif _mask[z * N + x] == 1:
				_draft.set_point_weight_scale(c, COST_IN)
			else:
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q := c + d
					if q.x >= 0 and q.y >= 0 and q.x < N and q.y < N and _mask[q.y * N + q.x] == 1:
						_draft.set_point_weight_scale(c, COST_NEAR)
						_mask[z * N + x] = 2
						break
		_grid_i += N
		if Time.get_ticks_usec() - t0 > ms * 1000.0:
			return false
	_grid = _draft
	_draft = null
	return true


## Cells the dust shuts in: no way in the plane leads there from outside. (Not a
## large part of the system, nor one with a gate, an Outpost or an Exchange in it:
## people go there and the way in is theirs to find.)
const SHUT_MOST := 0.12
static func _find_shut(sy: Dictionary) -> void:
	if not "dust" in _kinds:
		return
	var seen := _dust.duplicate()
	_flood(seen, 0)
	var places: Array = sy.get("jumps", {}).values() + sy.get("outposts", {}).values()
	if sy.has("station"):
		places.append(sy.station)
	var used := {}
	for p: Vector3 in places:
		var c := _to_cell(sy, p)
		used[c.y * N + c.x] = true
	for i in N * N:
		if seen[i] != 0:
			continue
		var part := _flood(seen, i)
		if part.size() < N * N * SHUT_MOST and not used.keys().any(func(u): return part.has(u)):
			for k in part:
				_shut[k] = true
				_shut_r = maxf(_shut_r, _at_cell(sy, Vector2i(k % N, k / N)).length() + _cell(sy) * 3.0)


static func _flood(seen: PackedByteArray, from: int) -> PackedInt32Array:
	var part := PackedInt32Array([from])
	seen[from] = 1
	var at := 0
	while at < part.size():
		var i := part[at]
		at += 1
		for d: int in [1, -1, N, -N]:
			var j := i + d
			if j < 0 or j >= N * N or (absi(d) == 1 and j / N != i / N) or seen[j] != 0:
				continue
			seen[j] = 1
			part.append(j)
	return part


## Caught inside a closed dust ring (flown over its rim, seed 9): the way out is
## over or under it, where the cruise starts at once (vision, 29 Dec: the arrow
## never leads into the ring). [] = not caught.
static func _way_over(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3, t: float) -> Array:
	var ca := _to_cell(sy, a)
	var cb := _to_cell(sy, b)
	if _shut.is_empty() or _shut.has(cb.y * N + cb.x):
		_over = {}
		return []
	var caught: bool = _shut.has(ca.y * N + ca.x) or _dust[ca.y * N + ca.x] != 0 and Vector2(a.x, a.z).length() < _shut_r and not blocked(g, "dust", sy, sid, a, t)   # in it, or over its rim
	if _over.is_empty():
		if not caught:
			return []
		if not _search_over(g, sid, sy, a, b, t, BUILD_MS * 2.0):
			return [a]   # still looking
		if _over.is_empty():
			return []
	var to: Vector3 = _over.to
	if not caught and (_mask[ca.y * N + ca.x] != 1 or Vector2(a.x - to.x, a.z - to.z).length() < 2000.0):
		_over = {}   # past it
		return []
	var out: Array = [a]
	if absf(float(_over.h) - a.y) > 400.0 and caught and (float(_over.h) - a.y) * signf(_over.h) > 0.0:
		out.append(Vector3(a.x, _over.h, a.z))
	out.append(to)
	var rest := _route(g, sid, sy, to, b, t)
	return out + rest.slice(1)


## Looks for the way over a few points per frame (whole it takes up to 0.2 s): at
## its own height if that is over the dust, else the nearest one that is, towards
## the goal, else to either side of it. True when done; _over is empty if none is.
static var _try := {}
static func _search_over(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3, t: float, ms: float) -> bool:
	if _try.is_empty() or (_try.a as Vector3).distance_to(a) > 1500.0 or Vector2(_try.b.x - b.x, _try.b.z - b.z).length() > 5000.0:
		# (The cruise wants the next kilometres free, so the climb has to go on that far.)
		var top := GalaxyGen.radius_of(sy) * Galaxy.PLANE_H * 1.15
		var ends := [a.y, a.y]
		for k in 2:
			var up := 1.0 if k == 0 else -1.0
			while absf(ends[k]) < top + ShipSystems.DUST_LOOK_MIN and not blocked(g, "dust", sy, sid, Vector3(a.x, ends[k] + up * 500.0, a.z), t):
				ends[k] += up * 500.0
		var heights: Array = [a.y]
		for k in range(1, int(top / 1000.0) + 1):
			for h: float in [k * 1000.0, k * -1000.0]:
				if h > a.y and h <= ends[0] and ends[0] - a.y >= ShipSystems.DUST_LOOK_MIN or h < a.y and h >= ends[1] and a.y - ends[1] >= ShipSystems.DUST_LOOK_MIN:
					heights.append(h)
		heights.sort_custom(func(x, y): return absf(x - a.y) < absf(y - a.y))
		_try = {"a": a, "b": b, "h": heights, "i": 0}
	var t0 := Time.get_ticks_usec()
	var from: Vector3 = _try.a
	var line: Vector3 = (_try.b as Vector3) - from
	while _try.i < _try.h.size() * TURNS.size():
		var h: float = _try.h[int(_try.i) % int(_try.h.size())]
		var turn: float = TURNS[int(_try.i) / int(_try.h.size())]
		_try.i += 1
		var to := _past_ring(sy, from, from + line.rotated(Vector3.UP, turn), h)
		if _dust_free(g, sid, sy, Vector3(from.x, h, from.z), to, t):
			_over = {"h": h, "to": to}
			_try = {}
			return true
		if Time.get_ticks_usec() - t0 > ms * 1000.0:
			return false
	_try = {}
	return true


const TURNS := [0.0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4, PI]


## Where the line a -> b has left the ring, a cell of margin added.
static func _past_ring(sy: Dictionary, a: Vector3, b: Vector3, h: float) -> Vector3:
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	var n := maxi(int(flat.length() / _cell(sy) * 2.0), 1)
	var from := Vector3(a.x, h, a.z)
	var crossed := false
	for i in n:
		var p := from + flat * float(i) / n
		var c := _to_cell(sy, p)
		if _mask[c.y * N + c.x] == 1:
			crossed = true
		elif crossed:
			return from + flat * minf(float(i + 2) / n, 1.0)
	return from + flat


static func _dust_free(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3, t: float) -> bool:
	var n := maxi(int(a.distance_to(b) / 500.0), 1)
	for i in range(1, n + 1):
		if blocked(g, "dust", sy, sid, a.lerp(b, float(i) / n), t):
			return false
	return true


static func _beside_blocked(c: Vector2i) -> bool:
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var q := c + Vector2i(dx, dz)
			if q.x >= 0 and q.y >= 0 and q.x < N and q.y < N and _mask[q.y * N + q.x] == 1:
				return true
	return false


## Local points a -> b round everything that holds a cruise (build() first).
static func way(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3, t: float) -> Array:
	return _route(g, sid, sy, a, b, t)


## Local points a .. b round the regions, straight stretches pulled tight.
static func _route(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3, t: float) -> Array:
	var ca := _to_cell(sy, a)
	var cb := _to_cell(sy, b)
	var ids := _grid.get_id_path(ca, cb, true)
	var raw: Array = [a]
	for k in range(1, ids.size() - 1):
		raw.append(_at_cell(sy, ids[k]))
	raw.append(b)
	return _level(sy, _straighten(g, sid, sy, a, b, t, raw), t)


## The way lies in the plane, the ship may not: where coming down to the first corner
## would lead through dust, that corner is flown at the ship's height, or half of it.
static func _level(sy: Dictionary, pts: Array, t: float) -> Array:
	var a: Vector3 = pts[0]
	if absf(a.y) < 500.0 or pts.size() < 2 or not "dust" in _kinds or Phenomena.grit_at(sy, a, t):
		return pts
	var c: Vector3 = pts[1]
	for to: Vector3 in [c, Vector3(c.x, a.y * 0.5, c.z), Vector3(c.x, a.y, c.z)]:
		if _no_dust(sy, a, to, t):
			pts[1] = to
			return pts
	for k: float in [0.15, 0.3, 0.5, 0.7]:   # down first, then along
		var m := a.lerp(c, k) * Vector3(1, 0, 1)
		if _no_dust(sy, a, m, t) and _no_dust(sy, m, c, t):
			pts.insert(1, m)
			break
	return pts


## A gate may lie 20 km over the plane: with all corners in the plane the whole climb
## was left for the last leg (crew, 29 Dec: 38 km before the gate it went steeply up).
## So the corners rise evenly on the way there, where every leg stays free up there too.
static var _goal_y := 0.0
static func _climb(g, sid: int, sy: Dictionary, pts: Array, t: float) -> Array:
	if absf(_goal_y) < 2000.0 or pts.size() < 3:
		return pts
	var flat := Vector3(1, 0, 1)
	var all := 0.0
	for i in range(1, pts.size()):
		all += ((pts[i] - pts[i - 1]) * flat).length()
	var out: Array = [pts[0]]
	var gone := 0.0
	for i in range(1, pts.size()):
		gone += ((pts[i] - pts[i - 1]) * flat).length()
		out.append(Vector3(pts[i].x, lerpf(pts[0].y, _goal_y, gone / maxf(all, 1.0)), pts[i].z))
	# Looked at once for the same corners, a little per frame (whole it takes 5 to 25 ms).
	var key := [sid, pts.slice(1), signf(_goal_y)]
	if key != _climb_key or Defs.game_time() - _climb_t > 15.0 and _climb_todo.is_empty():
		var was: bool = _climb_free and _climb_key[0] == sid and (_climb_key[1] as Array).slice(-key[1].size()) == key[1]   # a corner behind you changes nothing
		_climb_key = key
		_climb_t = Defs.game_time()
		_climb_free = was
		_climb_todo = {"pts": pts, "out": out, "i": 1, "q": 1, "t": t}
	return out if _climb_free else pts


## True when the look is through and the way has changed by it.
static func _climb_step(g, sid: int, sy: Dictionary, ms: float) -> bool:
	if _climb_todo.is_empty() or _climb_key[0] != sid:
		return false
	var d := _climb_todo
	var t0 := Time.get_ticks_usec()
	while d.i < d.out.size():
		var a: Vector3 = d.out[d.i - 1]
		var b: Vector3 = d.out[d.i]
		var n := clampi(int((b - a).length() / 1000.0), 8, 80)
		while d.q <= n:
			var k := float(d.q) / n
			if _in_any(g, sid, sy, a.lerp(b, k), d.t) and not _in_any(g, sid, sy, (d.pts[d.i - 1] as Vector3).lerp(d.pts[d.i], k), d.t):
				var was: bool = _climb_free
				_climb_free = false
				_climb_todo = {}
				return was
			d.q += 1
			if Time.get_ticks_usec() - t0 > ms * 1000.0:
				return false
		d.i += 1
		d.q = 1
	_climb_todo = {}
	var new := not _climb_free
	_climb_free = true
	return new


static var _climb_todo := {}
static var _climb_key := []
static var _climb_t := -1000.0
static var _climb_free := false


static func _no_dust(sy: Dictionary, a: Vector3, b: Vector3, t: float) -> bool:
	for i in range(1, 61):
		if Phenomena.grit_at(sy, a.lerp(b, i / 60.0), t):
			return false
	return true


static func _straighten(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3, t: float, raw: Array) -> Array:
	var out: Array = [a]
	var at := 0
	if _in_any(g, sid, sy, a, t):
		# In it: straight to where the way leaves it, not slantwise through.
		for k in range(1, raw.size()):
			var c := _to_cell(sy, raw[k])
			if _mask[c.y * N + c.x] != 1 or k == raw.size() - 1:
				out.append(raw[k])
				at = k
				break
	while at < raw.size() - 1:
		var to := at + 1
		# With a cell of margin; in a narrow gap, without.
		for wide in [true, false]:
			while to + 1 < raw.size() and _seg_clear(g, sid, sy, raw[at], raw[to + 1], t, wide):
				to += 1
			if to > at + 1:
				break
		out.append(raw[to])
		at = to
	return out


## Straight a -> b clear? Your own cell may count as blocked although you
## stand beside the cloud (a cell is over a kilometre), so until the line
## first reaches a free cell the true shapes decide.
static func _seg_clear(g, sid: int, sy: Dictionary, a: Vector3, b: Vector3, t: float, wide: bool) -> bool:
	var n := maxi(int(a.distance_to(b) / _cell(sy) * 4.0), 2)
	var lead := true
	var eb := _to_cell(sy, b)
	for i in range(1, n + 1):
		var q := a.lerp(b, float(i) / n)
		var c := _to_cell(sy, q)
		var m: int = _mask[c.y * N + c.x]
		if m == 3:
			# By the star: only on the way out of there, or in to a goal there.
			var way: bool = (lead and q.length() >= a.length()) or (q.length() >= b.length() and _mask[eb.y * N + eb.x] == 3)
			if way and not _in_any(g, sid, sy, q, t):
				continue
			return false
		if m == 0:
			lead = false
		elif m == 1 and not lead or m == 2 and wide and not lead:
			return false
		elif _in_any(g, sid, sy, q, t):
			# Rim cells are free by their middle only: a line across the
			# cloud's edge there holds a stopped ship again and again.
			return false
		elif m == 2 and not wide:
			lead = false
	return true


static func _in_any(g, sid: int, sy: Dictionary, p: Vector3, t: float) -> bool:
	for k: String in _kinds:
		if blocked(g, k, sy, sid, p, t):
			return true
	return false


## Share of the way still ahead that lies in a region (guards).
static func share_blocked(g) -> float:
	if path.size() < 2:
		return 1.0
	var sy: Dictionary = g.system(sys_id)
	var bad := 0.0
	var all := 0.0
	for i in range(1, path.size()):
		var a: Vector3 = path[i - 1]
		var b: Vector3 = path[i]
		var n := maxi(int(a.distance_to(b) / 200.0), 1)
		for k in n:
			var q: Vector3 = a.lerp(b, (k + 0.5) / n) - sy.offset
			all += 1.0
			for kd in ["dust", "soot", "ring", "belt", "torn", "shards", "split", "disc", "wind", "arm", "field", "tail", "gas_ring", "gas_disc"]:
				if blocked(g, kd, sy, sys_id, q, g.phenomena.clock()):
					bad += 1.0
					break
	return bad / maxf(all, 1.0)


## [world pos, "goal"|"gate"] or null.
static func _goal_of(g, ship: Node, sid: int, sy: Dictionary, hud):
	if hud != null:
		var gs = hud.get("_goals")
		if gs is Array and not (gs as Array).is_empty() and (gs[0] as Dictionary).get("pos") != null:
			var g0: Dictionary = gs[0]
			var there: int = int(g0.get("sys", -1))
			if there < 0 or there == sid:
				return [g0.pos, "goal"]
			var rt: Array = g.route(sid, there)
			if not rt.is_empty():
				return [g.jump_point(sid, rt[0]), "goal"]
	var nose: Vector3 = -ship.global_basis.z
	var vel: Vector3 = ship.velocity
	var heads: Array = [Vector3(nose.x, 0, nose.z).normalized()]
	if vel.length() > 5.0:
		heads.append(Vector3(vel.x, 0, vel.z).normalized())
	var best = null
	var bd := GATE_COS
	for to in sy.get("links", []):
		if not sy.jumps.has(to):
			continue
		var gp: Vector3 = (sy.jumps[to] as Vector3) + sy.offset
		var dg: Vector3 = gp - ship.global_position
		dg.y = 0.0
		if dg.length() < 1.0:
			continue
		for h: Vector3 in heads:
			var c := h.dot(dg.normalized())
			if c > bd:
				bd = c
				best = [gp, "gate"]
	# An Outpost you fly at counts like a gate: in the enemy's home there is no
	# gate ahead, and the way "out" led 140 km back from it (QA R19).
	for id in g.arena.ships:
		var b = g.arena.ships[id]
		if not is_instance_valid(b) or not b.alive or not MatchRules.is_base(b) or g.ship_system(b) != sid:
			continue
		var db: Vector3 = b.global_position - ship.global_position
		db.y = 0.0
		if db.length() < 1.0:
			continue
		for h: Vector3 in heads:
			var c := h.dot(db.normalized())
			if c > bd:
				bd = c
				best = [b.global_position, "gate"]
	return best


## No goal: the far side of the region along the heading (vision); boxed in
## or never through it, the nearest way out, the heading's side first.
static func _far_side(g, ship: Node, sid: int, sy: Dictionary, local: Vector3, t: float) -> Vector3:
	var R := GalaxyGen.radius_of(sy)
	var vel: Vector3 = ship.velocity
	var h: Vector3 = Vector3(vel.x, 0, vel.z) if vel.length() > 5.0 else -ship.global_basis.z
	h.y = 0.0
	h = h.normalized() if h.length() > 0.01 else Vector3(0, 0, -1)
	var x := 0.0
	var seen := false
	while x < R * 1.2:
		var bl := blocked(g, kind, sy, sid, local + h * x, t)
		if bl:
			seen = true
		elif seen:
			return local + h * (x + 1500.0)
		x += 300.0
	# Nearest exit, ahead first (cost grows for directions behind).
	var best := local + h * 3000.0
	var bc := INF
	for k in 24:
		var a := TAU * k / 24.0
		var dv := Vector3(cos(a), 0, sin(a))
		var y := 0.0
		while y < R * 0.6 and blocked(g, kind, sy, sid, local + dv * y, t):
			y += 300.0
		if y >= R * 0.6:
			continue
		var c := (y + 1500.0) * (1.6 - 0.6 * dv.dot(h))
		if c < bc:
			bc = c
			best = local + dv * (y + 1500.0)
	return best

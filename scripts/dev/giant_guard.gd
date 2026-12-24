extends Node
## The giant asteroid is solid ground (specs/landmark-asteroid-plan.md, step 2):
##   bots  real bot crews bound for a point behind it get past it whole
##   cruise a pilot who holds cruise straight at it from its night side is not
##         flown into it; one who flies into it at full speed crashes
##   shots end at its ground, and a ship behind it is safe
## and what a pilot is told of it. Headless, about a minute:
##   --offline --galaxy --spectate --pirates=0 --no-bot-teams --systems=3 --seed=5 \
##   --giant-asteroid --giant-guard

const MOST := 90.0   # s a flight may take
const FAR := 9000.0
const SHIPS := ["Dart", "Ranger", "Citadel"]

var rules: Node
var _bad: Array = []
var _s: Dictionary
var _at: Transform3D


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var arena: Node = rules.arena
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return not GiantAsteroid.of(s).is_empty())
	list.sort_custom(func(a, b): return a.type != "rogue" and b.type == "rogue")   # seen best under a star
	if list.is_empty():
		_check("place", false, "no system holds one")
		_end()
		return
	_s = list[0]
	_at = GiantAsteroid.at(GiantAsteroid.of(_s))
	print("GIANT in %s (%s), seed %d" % [_s.name, _s.type, int(g.data.seed)])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--giant-look="):
			await _look(a.trim_prefix("--giant-look="))
			return
	var part := ""   # --giant-part=shots | bots | cruise: one of them alone, to run them side by side
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--giant-part="):
			part = a.trim_prefix("--giant-part=")
	_standing()
	if part in ["", "shots"]:
		await _shots(arena)
	if part in ["", "bots"]:
		await _flights(true)
	if part in ["", "cruise"]:
		await _flights(false)
	_end()


## A point in the asteroid's own space, as a place in the world.
func _world(p: Vector3) -> Vector3:
	return _s.offset + _at * p


func _gap(ship: Node) -> float:
	return GiantAsteroid.gap(_s, ship.global_position - _s.offset)


func _spawn(design: String, at: Vector3, to: Vector3, team := 0) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, design, {}, at, 0.0, int(_s.id))
	var ship: Node = rules.arena.ships[id]
	rules.galaxy.place(ship, _s.id, at)
	ship.look_at(to, Vector3.UP)
	return ship


## Stills from my own seat with the whole HUD: coming from far off, close by with
## the nose on it, passing it, and the system map. Not headless, no --spectate:
##   --offline --galaxy --economy --bots=0 --systems=3 --seed=5 --giant-asteroid
##   --giant-guard --giant-look=PREFIX
func _look(to: String) -> void:
	var arena: Node = rules.arena
	var peer: int = multiplayer.get_unique_id()
	var me: Node = _spawn("Gleaner", _world(Vector3(0, 9000, 0)), _world(Vector3.ZERO), int(arena.crew[peer].team))
	arena.crew[peer].ship = me.ship_id   # a miner, which is told TOO BIG TO MINE
	arena.crew[peer].walk = 0
	arena.crew[peer].seat = "helm"
	arena._sync_crew.rpc(arena.crew)
	rules.galaxy.known[int(arena.crew[peer].team)][int(_s.id)] = 1
	var sun: Vector3 = (-_at.origin).normalized()
	var side := sun.cross(Vector3.UP).normalized()
	for q: Array in [["far", 14000.0, 0.0], ["near", 800.0, 0.0], ["pass", 900.0, 900.0], ["night", -3000.0, 0.0]]:
		var from: Vector3 = _at.origin + (sun * 0.8 + side * 0.6).normalized() * float(q[1])
		var aim: Vector3 = _at.origin + side * float(q[2])
		for k in 8:
			rules.galaxy.place(me, _s.id, _s.offset + from)
			me.global_transform = Transform3D(Basis.looking_at(aim - from), _s.offset + from)
			me.velocity = Vector3.ZERO
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s%s.png" % [to, q[0]])
		print("GIANT look ", q[0])
	rules._hud.shot_sys = int(_s.id)
	rules._hud.map_mode = 1
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(to + "map.png")
	get_tree().quit()


## Nothing is offered as a place to stand where ground and solid differ.
func _standing() -> void:
	_check("stand rule", GiantAsteroid.stands(Vector3(194.8, -150.1, -77.5), 12.0) and not GiantAsteroid.stands(Vector3(-55, 170, 8), 60.0), "one good and one bad place are told apart")
	# Two level places, as like as two: a post's slab fits, and neither is walled in.
	var open: Array = []
	for f in GiantAsteroid.FLATS:
		_check("level place", GiantAsteroid.stands(f[0], PostGround.PAD), "ground and solid agree under the whole slab")
		var worst := 0.0
		for q in GiantAsteroid._ground:
			if q.distance_to(f[0]) < PostGround.PAD + 6.0:
				worst = maxf(worst, absf((q - (f[0] as Vector3)).dot(f[1])))
		_check("level place", worst < 0.5, "drawn ground at most %.2f m off level" % worst)
		var free := 0
		var top: Vector3 = f[0] + f[1] * (PostGround.HALF + PostGround.PAD_H)
		for k in 400:
			var y := 1.0 - 2.0 * (k + 0.5) / 400.0
			var way := Vector3(cos(k * 2.39996) * sqrt(1.0 - y * y), y, sin(k * 2.39996) * sqrt(1.0 - y * y))
			var shut := false
			for d in range(50, 1200, 15):
				shut = shut or GiantAsteroid.height(top + way * d) < 0.0
			free += int(not shut)
		open.append(free / 4.0)
	_check("level places", absf(open[0] - open[1]) < 4.0, "open to %.0f and %.0f %% of all ways" % open)
	var bad := 0
	var sites := 0
	for s in rules.galaxy.data.systems:
		var f := GiantAsteroid.of(s)
		if f.is_empty():
			continue
		for q in s.get("sites", []):
			var p: Vector3 = GiantAsteroid.at(f).affine_inverse() * (q.pos as Vector3)
			if p.length() < GiantAsteroid.REACH:
				sites += 1
				bad += int(not GiantAsteroid.stands(p, PostGround.PAD))
	_check("sites on it", bad == 0, "%d offered, %d where ground and solid differ by over 1 m" % [sites, bad])


## Shots from all round at its middle: where each ends against the ground.
func _shots(arena: Node) -> void:
	var gun: Node = _spawn("Dart", _world(Vector3(0, 3000, 0)), _world(Vector3.ZERO))
	gun.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": Vector3.UP, "move": Vector3.ZERO, "volley": 0, "cruise": false})
	var worst := 0.0
	var through := 0
	for k in 24:
		var y := 1.0 - 2.0 * (k + 0.5) / 24.0
		var way := Vector3(cos(k * 2.4) * sqrt(1.0 - y * y), y, sin(k * 2.4) * sqrt(1.0 - y * y))
		var middle: Vector3 = GiantAsteroid.BALLS[0 if k % 2 == 0 else 9][0]
		var from := middle + way * 900.0
		var before: Array = arena._projectiles.keys()
		arena.fire(gun, "cannon", _world(from), _at.basis * -way * 600.0)
		var id: int = arena._projectiles.keys().filter(func(i): return not i in before)[0]
		arena._projectiles[id].life = 3.0
		var last := from
		while arena._projectiles.has(id):
			last = _at.affine_inverse() * (arena._projectiles[id].pos - _s.offset)
			await get_tree().physics_frame
		var h := GiantAsteroid.height(last)
		through += 1 if h < -15.0 or (last - from).length() > 1500.0 else 0
		worst = maxf(worst, h)
	# (the last place seen is one step, 10 m, before the end)
	_check("shots", through == 0 and worst < 15.0, "24 shots from all sides: %d went through, the furthest ended %.0f m over the ground" % [through, worst])


func _flights(bots: bool) -> void:
	var sun: Vector3 = (_at.basis.inverse() * -_at.origin).normalized()   # from the asteroid to the star
	var runs: Array = []
	var side := sun.cross(Vector3.UP).normalized()
	var near := side * 3000.0   # close by: too short a way to be carried wide round it
	for k in SHIPS.size() if bots else 0:
		var up := (k - 1) * 110.0
		# Real bots, past its long side and through its night side.
		var a := _world(near + Vector3(0, up, 0))
		var b := _world(-near + Vector3(0, up, 0))
		var bot := _spawn(SHIPS[k], a, b, 8)   # pirates always have a crew
		bot.set_meta("steer_to", b)
		runs.append({"ship": bot, "what": "bot", "name": SHIPS[k], "to": b, "hp": rules._hp_sum(bot), "near": INF, "t": 0.0, "done": false, "top": 0.0})
	for k in 0 if bots else SHIPS.size():
		# A pilot with the nose on it and cruise held, out of the dark.
		var c := _world(-sun * FAR + side * (k - 1) * 260.0)
		var d := _world(side * (k - 1) * 260.0)
		var cr := _spawn(SHIPS[k], c, d)
		runs.append({"ship": cr, "what": "cruise", "name": SHIPS[k], "to": d + (d - c), "hp": rules._hp_sum(cr), "near": INF, "t": 0.0, "done": false, "top": 0.0, "say": {}})
	# One who does not stop: into the big lump at 150 m/s.
	var hit := _spawn("Dart", _world(Vector3(-290, 9000.0 if bots else 1200.0, 0)), _world(Vector3(-290, 0, 0)))
	if not bots:
		hit.velocity = _at.basis * Vector3(0, -150, 0)
		hit.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": _at.basis * Vector3.DOWN, "move": Vector3(0, 0, -1), "volley": 0, "cruise": false})
	var hit_hp: float = rules._hp_sum(hit)
	var deep := INF
	var t := 0.0
	while t < MOST and runs.any(func(r): return not r.done):
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		if is_instance_valid(hit) and hit.alive:
			deep = minf(deep, _gap(hit))
		for r in runs:
			if r.done:
				continue
			r.t = t
			if not is_instance_valid(r.ship) or not r.ship.alive:
				r.done = true
				r.died = true
				continue
			var ship: Node = r.ship
			r.near = minf(r.near, _gap(ship) - ship.radius)
			r.top = maxf(r.top, ship.velocity.length())
			if r.what == "cruise":
				var way: Vector3 = (r.to - ship.global_position).normalized()
				ship.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": way, "move": Vector3(0, 0, -1), "volley": 0, "cruise": true})
				var why := str(ship.get("jump_note"))
				if why != "" and why != "<null>":
					r.say[why] = true
			if fmod(t, 15.0) < dt:   # one that hangs shows where
				printerr("GIANT at %.0f s: %s %s %.0f m to go, %.0f m over the ground, %.0f m/s" % [t, r.what, r.name, ship.global_position.distance_to(r.to), _gap(ship), ship.velocity.length()])
			r.done = ship.global_position.distance_to(r.to) < (2500.0 if r.what == "cruise" else 1600.0)   # (a bot goes the last 1.5 km slowly, everywhere)
	for r in runs:
		if is_instance_valid(r.ship) and r.ship.alive:
			r.lost = 100.0 * (1.0 - rules._hp_sum(r.ship) / r.hp)
		var died: bool = r.get("died", false)
		var lost: float = 100.0 if died else float(r.lost)
		var there: bool = r.t < MOST - 1.0 and not died
		_check("%s %s" % [r.what, r.name], there and lost < 1.0, "%s after %.0f s, top %.0f m/s, nearest %.0f m from its ground, hull lost %.1f%% %s" % ["there" if there else "DIED" if died else "NOT THERE", r.t, r.top, r.near, lost, str(r.get("say", {}).keys())])
	if bots:
		for r in runs:
			if not r.get("died", false):
				# Out of the way: an enemy near stops a cruise.
				rules.galaxy.place(r.ship, _s.id, r.ship.global_position + Vector3.UP * 60000.0)
				r.ship.set_meta("steer_to", r.ship.global_position)
		return
	var gone: bool = not is_instance_valid(hit) or not hit.alive
	_check("crash", deep > -20.0 and (gone or rules._hp_sum(hit) < hit_hp), "at 150 m/s into it: %s, middle of the ship never deeper than %.0f m" % ["destroyed" if gone else "hull lost %.0f%%" % (100.0 * (1.0 - rules._hp_sum(hit) / hit_hp)), deep])


func _check(what: String, ok: bool, text: String) -> void:
	print("GIANT %s %s: %s" % ["ok  " if ok else "FAIL", what, text])
	if not ok:
		_bad.append(what)


func _end() -> void:
	print("GIANT GUARD %s" % ("PASS" if _bad.is_empty() else "FAIL: %s" % ", ".join(_bad)))
	get_tree().quit(0 if _bad.is_empty() else 1)

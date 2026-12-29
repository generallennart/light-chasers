extends Node
## Two people, two linked games: the host hunts, the friend mines in a stellar nursery's
## fog, with a star awake over the ore and without (vision, 29 Dec: does the light change
## who sees whom first?). Each decides by what their own game shows. tools/wake_lan.sh
## --wake-lan=host:STAR,STAR...  |  --wake-lan=client     env WAKES=1: the friend shoots it awake

var arena: Node
var role := ""
const REACT := 2.0
const LONGEST := 200.0
var volley := 0
var _shot := 0.0


var _ear := {}   # sound -> its player, already told


func _ready() -> void:
	if role.begins_with("host"):
		_host.call_deferred()
	else:
		_friend.call_deferred()


## What this game hears of the star, by the wall's clock, which both games share (needs a display).
func _process(_d: float) -> void:
	for q: String in ["sp_wake_count", "sp_wake_swell"]:
		for p in Sfx._voices.get(q, []):
			if not is_instance_valid(p) or _ear.get(q, []).has(p.get_instance_id()):
				continue
			_ear[q] = _ear.get(q, []) + [p.get_instance_id()]
			var ph: Node = arena.galaxy.phenomena
			var s := mine()
			var sy: Dictionary = arena.galaxy.system(arena.galaxy.ship_system(s))
			var w: Dictionary = sy.wake.filter(func(x): return float(x.t0) > WakeStar.ASLEEP)[0]
			print("WAKE EAR %s hears %s no. %d at %.2f, flare in %.2f s by its clock, %.1f km off" % ["host" if role.begins_with("host") else "friend", q, _ear[q].size(), fmod(Time.get_unix_time_from_system(), 10000.0), float(w.t0) - ph.clock(), s.global_position.distance_to(sy.offset + w.at) / 1000.0])


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func mine() -> Node:
	return arena.ships.get(int(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0)))


func seen(s: Node) -> Node:
	for id in arena.galaxy.contacts.get(s.team, []):
		var o: Node = arena.ships.get(id)
		if o != null and o.alive and arena.crew.values().any(func(c): return int(c.get("ship", 0)) == id):
			return o
	return null


func _stick(s: Node, to: Vector3, go: float, shift: bool) -> Dictionary:
	var way: Vector3 = (to - s.global_position).normalized()
	return {"pilot": 1, "lock": false, "heading": way, "move": Vector3(0, 0, go), "volley": volley, "cruise": shift and (-s.global_basis.z).dot(way) > 0.6, "jump": 0, "ejump": 0}


# --- The friend: cuts ore, leaves REACT s after seeing somebody -------------------------

func _friend() -> void:
	var was := 0
	var told := -1.0
	var way := Vector3.ZERO
	var t := 0.0
	while multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		await get_tree().physics_frame
		var s := mine()
		if s == null or not s.alive or arena.galaxy == null or arena.galaxy.phenomena == null:
			continue
		var g: Node = arena.galaxy
		var sy: Dictionary = g.system(g.ship_system(s))
		if not sy.has("wake"):
			continue   # still in the ship of the match's start
		if s.ship_id != was:
			was = s.ship_id
			told = -1.0
			way = Vector3.ZERO
			t = 0.0
			print("WAKE LAN friend ship %d: in my game %d of the stars are awake, fog here %s" % [was, sy.get("wake", []).filter(func(w): return WakeStar.reach(w, g.phenomena.clock()) > 0.0).size(), GalaxyGen.cloud_at(sy, s.global_position - sy.offset)])
		t += get_physics_process_delta_time()
		var o := seen(s)
		if told < 0.0 and o != null:
			told = t
			print("WAKE LAN friend ship %d: sees the hunter after %.0f s, %.1f km off; my line: %s" % [was, t, s.global_position.distance_to(o.global_position) / 1000.0, WakeStar.line(g, s)])
		if told >= 0.0 and t > told + REACT:
			var home: Vector3 = sy.jumps.values().reduce(func(x, y): return x if (sy.offset + x).distance_to(s.global_position) < (sy.offset + y).distance_to(s.global_position) else y)
			if o != null or way == Vector3.ZERO:
				var to_home: Vector3 = (sy.offset + home - s.global_position).normalized()
				var away: Vector3 = (s.global_position - o.global_position).normalized() if o != null else to_home
				way = to_home if to_home.dot(away) > -0.2 else away
			arena.controller.dev_input = _stick(s, s.global_position + way * 1000.0, -1.0, true)
		elif OS.get_environment("WAKES") == "1" and s.has_method("seats"):
			_wake(g, sy, s, t)
		else:
			arena.controller.dev_input = {"pilot": 1, "lock": false, "heading": -s.global_basis.z, "move": Vector3.ZERO, "volley": 0, "cruise": false}


func _wake(g: Node, sy: Dictionary, s: Node, t: float) -> void:
	var w: Dictionary = sy.wake.reduce(func(x, y): return x if (sy.offset + x.at).distance_to(s.global_position) < (sy.offset + y.at).distance_to(s.global_position) else y)
	if t > _shot and float(w.t0) <= WakeStar.ASLEEP:
		volley += 1
		_shot = t + 0.6
	elif t < 1.0:
		_shot = 0.0
	arena.controller.dev_input = _stick(s, sy.offset + w.at, 0.0, false)


# --- The host: the scene, and the hunter ------------------------------------------------

func _host() -> void:
	var t := 0.0
	while t < 90.0 and not arena.crew.keys().any(func(p): return p > 1):
		await _wait(0.5)
		t += 0.5
	await _wait(5.0)
	var g: Node = arena.galaxy
	var s: Dictionary = g.data.systems.filter(func(x): return x.has("wake"))[0]
	if OS.get_environment("WAKES") == "1":
		await _wake_test(g, s)
		get_tree().quit()
		return
	for one in role.get_slice(":", 1).split(","):
		for light: bool in ([true] if OS.get_environment("ONLY") == "light" else [true, false]):
			await _round(g, s, int(one), light)
	print("WAKE LAN END")
	await _wait(1.0)
	get_tree().quit()


func _put(k: int, design: String, at: Vector3, sys: int, look: Vector3) -> Node:
	var id: int = arena.spawn_ship_at(k, design, {}, at, 0.0, sys)
	var x: Node = arena.ships[id]
	arena.galaxy.place(x, sys, at)
	x.look_at(look)
	x.set_meta("lab_crew", "idle")
	x.set_meta("dev_people", x.seats().filter(func(q): return q.begins_with("gun")))
	var peer: int = [1, arena.crew.keys().filter(func(p): return p > 1)[0]][k]
	arena.crew[peer].team = k
	arena._put_in_seat(peer, id, "helm")
	return x


func _wake_test(g: Node, s: Dictionary) -> void:
	var at: Vector3 = s.offset + s.wake[0].at
	var h := _put(0, "Ranger", at + Vector3(9000, 0, 0), int(s.id), at)
	var m := _put(1, "Ranger", at + Vector3(0, 0, 450), int(s.id), at)
	arena._sync_crew.rpc(arena.crew)
	var t := 0.0
	while t < 45.0 and float(s.wake[0].t0) <= WakeStar.ASLEEP:
		await _wait(0.1)
		t += 0.1
	print("WAKE LAN host: the friend's shots woke it after %.1f s; the friend's hull %.0f %%" % [t, 100.0 * m.health_fraction()])
	await _wait(WakeStar.COUNT + WakeStar.OPEN + 1.0)
	print("WAKE LAN host: hunter 9 km off sees the friend: %s; fog where I am: %s; line: %s" % [m.ship_id in g.contacts[0], GalaxyGen.cloud_at(s, h.global_position - s.offset), WakeStar.line(g, h)])


func _round(g: Node, s: Dictionary, star: int, light: bool) -> void:
	for w in s.wake:
		w.t0 = WakeStar.ASLEEP
	for i in s.wake.size():
		g.phenomena.wake_rpc.rpc(int(s.id), i, WakeStar.ASLEEP)
	var gates: Array = s.jumps.values()
	var ore: Array = s.pockets.filter(func(p): return p.pos.distance_to(s.wake[star].at) < 12000.0 and GalaxyGen.cloud_at(s, p.pos))
	ore.sort_custom(func(x, y): return int(x.rich) * 100000.0 - x.pos.distance_to(s.wake[star].at) > int(y.rich) * 100000.0 - y.pos.distance_to(s.wake[star].at))
	if ore.is_empty():
		return
	var spot: Vector3 = s.offset + ore[0].pos
	var start: Vector3 = s.offset + 0.97 * (gates.reduce(func(x, y): return x if x.distance_to(ore[0].pos) > y.distance_to(ore[0].pos) else y) as Vector3)
	if light:
		g.phenomena.wake_rpc.rpc(int(s.id), star, g.phenomena.clock() - WakeStar.OPEN - 1.0)
	await _wait(0.5)
	var h := _put(0, "Ranger", start, int(s.id), spot)
	var m := _put(1, "Gleaner", spot + Vector3(0, 90, 0), int(s.id), s.offset)
	arena._sync_crew.rpc(arena.crew)
	var todo: Array = s.pockets.map(func(p): return s.offset + p.pos)
	var t := 0.0
	var first := {}
	var least := INF
	while t < LONGEST and h.alive and m.alive:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var d: float = h.global_position.distance_to(m.global_position)
		least = minf(least, d)
		for q in [["hunter", m.ship_id in g.contacts[0]], ["miner", h.ship_id in g.contacts[1]]]:
			if q[1] and not first.has(q[0]):
				first[q[0]] = "%.0f s at %.1f km" % [t, d / 1000.0]
		if first.has("miner") and d > 6000.0 and not m.ship_id in g.contacts[0] and least < 4000.0:
			break
		if h.global_position.distance_to(s.offset) > GalaxyGen.radius_of(s) * 1.3 or not is_instance_valid(m) or int(m.system) != int(s.id):
			break
		var o: Node = m if m.ship_id in g.contacts[0] else null
		if o == null:
			todo = todo.filter(func(p): return h.global_position.distance_to(p) > 700.0)
			if todo.is_empty():
				break
		var goal: Vector3 = o.global_position if o else todo.reduce(func(x, y): return x if h.global_position.distance_to(x) < h.global_position.distance_to(y) else y)
		if o and d < 800.0:
			if h.target_id != o.ship_id:
				arena.controller._call("lock_target", [h.ship_id, o.ship_id])
			if t > _shot:
				volley += 1
				_shot = t + 0.6
			arena.controller.dev_input = {"pilot": 1, "lock": h.target_id == o.ship_id, "face": Vector3.ZERO, "heading": (goal - h.global_position).normalized(), "move": Vector3(0, 0, -1), "volley": volley, "spot": Vector3.ZERO, "cruise": false}
		else:
			_shot = t
			arena.controller.dev_input = _stick(h, g.way_round(h, goal), -1.0, h.global_position.distance_to(goal) > h.velocity.length() * 1.2 + (300.0 if o else 100.0))
	print("WAKE LAN ROUND star %d %s ship %d: hunter sees the miner %s, miner sees the hunter %s, nearest %.0f m, %s after %.0f s, hull %.0f %%" % [star, "LIGHT %.0f km" % (WakeStar.light / 1000.0) if light else "DARK", m.ship_id, first.get("hunter", "never"), first.get("miner", "never"), least, "miner LOST" if not m.alive else "miner lives", t, 100.0 * m.health_fraction()])
	arena.controller.dev_input = {"pilot": 1, "lock": false, "heading": Vector3.FORWARD, "move": Vector3.ZERO, "volley": volley, "cruise": false}
	for x in [h, m]:   # out of the way of the next round
		if x.alive:
			g.place(x, int(s.id), s.offset + Vector3(0, 60000, 0))
	await _wait(1.5)

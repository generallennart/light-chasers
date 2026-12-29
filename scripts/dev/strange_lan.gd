extends Node
## LAN guard (vision 23 Dec): someone who joins while a strange warhead's zone
## is there gets it: same place, same system, same seconds left. Two games,
## started by tools/strange_lan.sh:
##   --strange-lan=host    makes a zone before anyone has joined
##   --strange-lan=client  joins later, stalls 5 s, and must have exactly that zone
## and tools/strange_lan.sh fly:
##   --strange-lan=flyhost, flyclient  the friend sits in a Shell in the wind: its
##   shield up, then its battery empty, then no shield; what the friend's plates say
## Both print where it is and when it was made (the machine's clock), and when
## the strange seed armed on the host's ship goes off.

var arena: Node
var role := ""


func _ready() -> void:
	if role == "fieldhost":
		_field_host.call_deferred()
	elif role == "fieldclient":
		_field_client.call_deferred()
	elif role.begins_with("carryhost"):
		_carry_host.call_deferred(role.get_slice(":", 1), role.get_slice(":", 2) if role.get_slice_count(":") > 2 else "", not role.ends_with(":stay"))
	elif role.begins_with("fight"):   # fighthost:MY SHIP:THEIR SHIP, fightclient
		var hand: Node = load("res://scripts/dev/strange_fight.gd").new()
		hand.arena = arena
		hand.who = "team 0" if role.begins_with("fighthost") else "team 1"
		add_child(hand)
		if role.begins_with("fighthost"):
			hand.stage.call_deferred(role.get_slice(":", 1), role.get_slice(":", 2))
		hand.fly.call_deferred()
	elif role == "carryclient":
		_carry_client.call_deferred()
	elif role == "flyhost":
		_fly_host.call_deferred()
	elif role == "flyclient":
		_fly_client.call_deferred()
	elif role == "host":
		_host.call_deferred()
	else:
		_client.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _say(who: String, z: StrangeZone) -> void:
	var p := z.global_position
	print("STRANGE %s sys %d at %d %d %d radius %d born %d speaks %s" % [who, z.sys, roundi(p.x), roundi(p.y), roundi(p.z), roundi(z.radius), roundi(Time.get_unix_time_from_system() - z.age), z.speaks()])


## The seed that is armed on any ship, as the time it goes off.
func _say_seed(who: String) -> void:
	for s: Node in arena.ships.values():
		var left := Boarding.seed_left(s, s.seed_part)
		if left >= 0.0:
			print("SEED %s ship %d part %d goes %d" % [who, s.ship_id, s.seed_part, roundi(Time.get_unix_time_from_system() + left)])
			return
	print("SEED %s none" % who)


## The system that turns to strange matter, as the time its wind begins, and who knows.
func _say_wind(who: String) -> void:
	var ph: Node = arena.galaxy.phenomena
	for sys: int in ph.seeds:
		print("WIND %s sys %d seen %s at %d" % [who, sys, ",".join(ph.seed_seen.keys()), roundi(Time.get_unix_time_from_system() + StrangeWarn.left(ph, sys))])
		return
	print("WIND %s none" % who)


func _host() -> void:
	await _wait(3.0)
	if arena.crew.size() > 1:
		print("STRANGE host FAIL: somebody joined before the zone was made")
	var s: Node = arena.ships.values()[0]
	arena.add_strange_cloud(s.global_position + Vector3(0, 900, 0), int(s.system) if arena.galaxy else -1)
	s.seed_part = 1   # no preset carries a seeder; the clock asks only for a part that stands
	s.seed_t = 600.0
	arena.galaxy.phenomena.seed_system(int(s.system), 1)
	await _wait(3.0)
	var t := 0.0
	var met := false
	while t < 90.0 and not (met and arena.crew.size() < 2):
		met = met or arena.crew.size() > 1
		_say("host", get_tree().get_nodes_in_group("strange_zones")[0])   # the last line before the client's counts
		_say_seed("host")
		_say_wind("host")
		await _wait(1.0)
		t += 1.0
	get_tree().quit()


func _client() -> void:
	var t := 0.0
	while t < 40.0 and get_tree().get_nodes_in_group("strange_zones").is_empty():
		await _wait(0.5)
		t += 0.5
	OS.delay_msec(5000)   # a slow PC: the game stands still and loses these seconds
	for i in 3:
		await get_tree().process_frame   # the stalled frame's length must not count as waiting
	await _wait(5.0)   # a second copy would have come by now, and the host's clock
	var zs := get_tree().get_nodes_in_group("strange_zones")
	if zs.size() != 1:
		print("STRANGE client FAIL: %d zones" % zs.size())
	else:
		_say("client", zs[0])
	_say_seed("client")
	_say_wind("client")
	get_tree().quit()


func _fly_host() -> void:
	var t := 0.0
	while t < 60.0 and not arena.crew.keys().any(func(p): return p > 1):
		await _wait(0.5)
		t += 0.5
	await _wait(3.0)
	var peer: int = arena.crew.keys().filter(func(p): return p > 1)[0]
	var c: Dictionary = arena.crew[peer]
	var g: Node = arena.galaxy
	var was: Node = arena.ships[int(c.ship)]
	var sys: int = was.system
	var id: int = arena.spawn_ship_at(int(c.team), "Shell", {}, was.global_position + Vector3(0, 400, 0), 0.0, sys)
	await _wait(1.0)
	var s: Node = arena.ships[id]
	c.merge({"ship": id, "seat": "helm", "walk": 0}, true)
	arena._sync_crew.rpc(arena.crew)
	g.phenomena.seed_system(sys, 1 - int(c.team))
	var e: Dictionary = g.phenomena.seeds[sys]
	e.at = g.phenomena.clock() - float(e.dur) * 0.58   # the star turns in some 13 s
	g.phenomena.tell_seeds(peer)
	for part in [["count", 1.0, 6.0, 8.0], ["held", 1.0, 6.0, 9.0], ["low", 1.0, 0.0, 6.0], ["bare", 0.0, 0.0, 60.0]]:
		print("FLY host %s" % part[0])
		t = 0.0
		var bitten := 0.0
		while t < float(part[3]) and is_instance_valid(s) and s.alive and bitten < 12.0:
			for i in s.shield_arc_hp.size():
				s.shield_arc_hp[i] = s.arc_max(i) * float(part[1])
				s.store[s.shield_mods[i]] = float(part[2])
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			bitten += get_physics_process_delta_time() if g.phenomena.eaten.has(id) else 0.0
		if part[0] != "bare" and g.phenomena.eaten.has(id):
			print("FLY host FAIL: bitten behind its shield")
	print("FLY host end, eaten %s" % g.phenomena.eaten.has(id))
	await _wait(3.0)
	get_tree().quit()


func _fly_client() -> void:
	var ctl: Node = null
	var last := ""
	var t := 0.0
	while t < 130.0 and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		ctl = arena.controller
		if ctl != null:
			var now := "%s | %s" % [wind_words(arena), bitten_words(arena)]
			if now != last:
				print("FLY client %s" % now)
				last = now
			if StrangeWarn.BITTEN in now:   # before the host leaves and takes this game with it
				break
		await _wait(0.25)
		t += 0.25
	get_tree().quit()


## I fly circles, the friend stands beside the shield and carries.
func _carry_host(ship: String, foe: String, breaks: bool) -> void:
	var t := 0.0
	while t < 60.0 and not arena.crew.keys().any(func(p): return p > 1):
		await _wait(0.5)
		t += 0.5
	await _wait(5.0)
	var peer: int = arena.crew.keys().filter(func(p): return p > 1)[0]
	var g: Node = arena.galaxy
	var was: Node = arena.ships[int(arena.crew[1].ship)]
	var sys: int = was.system
	var id: int = arena.spawn_ship_at(int(was.team), ship, {}, was.global_position + Vector3(0, 6000, 0), 0.0, sys)
	await _wait(1.0)
	var s: Node = arena.ships[id]
	arena.crew[peer].team = s.team
	arena._put_in_seat(1, id, "helm")
	var tile := ShipInterior.seat_tile(s, "gun1" if "gun1" in s.seats() else "helm")   # the friend comes from a gun
	arena._put_on_foot(peer, id, ShipInterior.open_spot(s, tile, ShipInterior.tile_center(tile) + Vector3(0.8, 0, 0.8)))
	arena._sync_crew.rpc(arena.crew)
	for i in s.shield_arc_hp.size():
		s.shield_arc_hp[i] = s.arc_max(i)
	g.phenomena.seed_system(sys, 1 - int(s.team))
	var enemy: Node = null
	if foe != "":
		enemy = arena.ships[arena.spawn_ship_at(1 - int(s.team), foe, {}, s.global_position + Vector3(0, 0, 700), 0.0, sys)]
		enemy.set_meta("lab_crew", "hostile")
	if enemy != null:   # hired hands at the other guns, as in a match: both sides shoot
		s.set_meta("dev_people", s.seats().filter(func(q): return q.begins_with("gun") and q != "gun1"))
	t = 0.0
	var worst := 99.0   # the clock's least, and how often I had to break off
	var offs := 0
	var runs := []
	var press := 0
	var pressed := -9.0
	if OS.has_environment("WIND_CLOCK"):
		Net.settings["strange_wind_clock"] = float(OS.get_environment("WIND_CLOCK"))
	var off := false
	var next := 0.0
	while t < 215.0 and is_instance_valid(s) and s.alive and arena.crew.size() > 1:
		g.phenomena.seeds[sys].at = g.phenomena.clock() - float(g.phenomena.seeds[sys].dur) * 0.97
		if t >= next:
			g.phenomena.tell_seeds(peer)
			next = t + 5.0
		var left: float = g.phenomena.bite_in(id)
		if left >= 0.0:
			worst = minf(worst, left)
			if left > 19.5 and (runs.is_empty() or t - float(runs[-1][0]) > 1.0):
				runs.append([roundi(t), "shield part %d" % Array(s.shield_mods).map(func(i): return s.hp[i]).max(), "%d m" % (enemy.global_position.distance_to(s.global_position) if enemy != null and is_instance_valid(enemy) else 0.0)])
		var run: bool = breaks and enemy != null and is_instance_valid(enemy) and (left >= 0.0 or off and Array(s.shield_arc_hp).max() < s.arc_max(0) * 0.9)
		offs += int(run and not off)
		if left >= 0.0 and s.jump_charge <= 0.0 and Array(s.shield_mods).all(func(i): return s.hp[i] <= 0.0) and t > pressed + 2.0:
			press += 1   # no shield part left to raise: SPACE held, away from here
			pressed = t
			runs.append([roundi(t), "SPACE", "%d s left" % left])
		if g.ship_system(s) != sys:
			print("CARRY host: OUT OF THE WIND after %.0f s with %.0f s left on the clock, eaten %s" % [t, g.phenomena.wind_clock() - g.phenomena.bare_secs(id), g.phenomena.eaten.has(id)])
			break
		off = run
		var way: Vector3 = (s.global_position - enemy.global_position).normalized() if run else Vector3(cos(t * 0.1), 0, sin(t * 0.1))
		s.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": way, "move": Vector3(0, 0, -1), "volley": 0, "ejump": press, "cruise": run and (-s.global_basis.z).dot(way) > 0.9})
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	if is_instance_valid(s):
		print("CARRY host: shield parts %s, shields %s, reboot %s, battery %s; clock ran %s" % [Array(s.shield_mods).map(func(i): return roundi(s.hp[i])), Array(s.shield_arc_hp).map(func(v): return roundi(v)), Array(s._arc_delay).map(func(v): return roundi(v)), Array(s.shield_mods).map(func(i): return snappedf(s.store[i], 0.1)), runs])
	print("CARRY host: %.0f s, broke off %d times, the clock's least %.0f s" % [t, offs, worst])
	print("CARRY host: %s, foe %s; hull %.0f %%, foe %s" % ["ALIVE" if is_instance_valid(s) and s.alive else "LOST", "none" if enemy == null else "never bitten" if not is_instance_valid(enemy) or not g.phenomena.eaten.has(enemy.ship_id) else "BITTEN too", 100.0 * s.health_fraction() if is_instance_valid(s) else 0.0, "none" if enemy == null else "alive" if is_instance_valid(enemy) and enemy.alive else "lost"])
	print("CARRY host: %s, eaten %s, others aboard %d" % [ship, g.phenomena.eaten.has(id), arena.crew.size()])
	get_tree().quit()


func _carry_client() -> void:
	var hands: Node = load("res://scripts/dev/strange_carry.gd").new()
	hands.arena = arena
	add_child(hands)
	await hands.carry()
	get_tree().quit()


## The YOU plate's wind line, from what this game knows (nothing is drawn headless).
static func wind_words(a: Node) -> String:
	var g: Node = a.galaxy
	var s: Node = StrangeWarn.mine(a, a.crew.get(a.multiplayer.get_unique_id(), {}))
	if s == null or g.phenomena == null or not "strangelets" in g.phenomena.effects(g.system(g.ship_system(s))):
		return ""
	return StrangeWarn.wind_line(g.phenomena, s)


static func bitten_words(a: Node) -> String:
	var s: Node = StrangeWarn.mine(a, a.crew.get(a.multiplayer.get_unique_id(), {}))
	return StrangeWarn.bitten(a, s).get_slice("\n", 0)


## What this game holds of the field that turned: the same in both, also for who joins later.
func _say_field(who: String) -> void:
	var f: Dictionary = arena.galaxy.phenomena.strange_field
	if f.is_empty():
		print("FIELD %s none" % who)
		return
	var left := {}
	for i in f.rocks:
		left[i] = [float(arena.rock_info[i].amount), str(arena.rock_info[i].material), arena.economy.asteroids.minable(i)]
	var others: int = range(arena.rock_info.size()).filter(func(i): return int(arena.rock_info[i].system) == int(f.sys) and int(arena.rock_info[i].pocket) == int(f.field) and not i in f.rocks and arena.economy.asteroids.minable(i)).size()
	print("FIELD %s sys %d field %d rocks %s, others with ore %d, known to both teams %s" % [who, f.sys, f.field, left, others, range(2).map(func(t): return arena.galaxy.ore_known(t, int(f.sys)).get(int(f.field), []))])


func _field_host() -> void:
	StrangeField.FLAG = true
	await _wait(3.0)
	var g: Node = arena.galaxy
	var econ: Node = arena.economy
	for sys in g.data.systems.size():   # both homes turn: only the first gets a field
		if not g.system(sys).homes.is_empty():
			g.phenomena.seed_system(sys, 0)
			g.phenomena.seeds[sys].at = g.phenomena.clock() - float(g.phenomena.seeds[sys].dur) * Phenomena.STAR_TURNS
			await _wait(1.0)
			_say_field("after sys %d" % sys)
	var f: Dictionary = g.phenomena.strange_field
	var before: int = econ.drift.pieces.size() if "pieces" in econ.drift else -1
	var i: int = f.rocks.keys()[0]
	var base: Node = arena.match_rules.home_base(0)
	print("FIELD host nearest base %.0f km, cutting one takes %.0f s with one laser" % [arena.ships.values().filter(func(b): return b.design.get("base", false) and g.ship_system(b) == int(f.sys)).map(func(b): return b.global_position.distance_to(arena.rocks[i][0]) / 1000.0).min(),
		Array(econ.asteroids.model(i).hp).max() / (EconDefs.CUT_RATE * econ.gather_mult())])
	var m: Dictionary = econ.asteroids.model(i)
	for j in m.pts.size():
		if m.ore[j] == 1 and m.alive[j] == 1:
			econ.asteroids._break(i, j)
	var t := 0.0
	var met := false
	while t < 80.0 and not (met and arena.crew.size() < 2):
		met = met or arena.crew.keys().any(func(p): return p > 1)
		await _wait(0.5)
		t += 0.5
	_say_field("host")
	get_tree().quit()


func _field_client() -> void:
	await _wait(9.0)
	_say_field("client")
	get_tree().quit()

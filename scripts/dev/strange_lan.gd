extends Node
## LAN guard (vision 23 Dec): someone who joins while a strange warhead's zone
## is there gets it: same place, same system, same seconds left. Two games,
## started by tools/strange_lan.sh:
##   --strange-lan=host    makes a zone before anyone has joined
##   --strange-lan=client  joins later, stalls 5 s, and must have exactly that zone
## Both print where it is and when it was made (the machine's clock), and when
## the strange seed armed on the host's ship goes off.

var arena: Node
var role := ""


func _ready() -> void:
	if role == "host":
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

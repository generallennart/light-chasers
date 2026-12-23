extends Node
## LAN guard (vision 23 Dec): someone who joins while a strange warhead's zone
## is there gets it: same place, same system, same seconds left. Two games,
## started by tools/strange_lan.sh:
##   --strange-lan=host    makes a zone before anyone has joined
##   --strange-lan=client  joins later and must have exactly that zone
## Both print where it is and when it was made (the machine's clock).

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


func _host() -> void:
	await _wait(3.0)
	if arena.crew.size() > 1:
		print("STRANGE host FAIL: somebody joined before the zone was made")
	var s: Node = arena.ships.values()[0]
	arena.add_strange_cloud(s.global_position + Vector3(0, 900, 0), int(s.system) if arena.galaxy else -1)
	await _wait(3.0)
	_say("host", get_tree().get_nodes_in_group("strange_zones")[0])
	var t := 0.0
	while t < 60.0 and arena.crew.size() < 2:
		await _wait(0.5)
		t += 0.5
	while t < 100.0 and arena.crew.size() > 1:
		await _wait(0.5)
		t += 0.5
	get_tree().quit()


func _client() -> void:
	var t := 0.0
	while t < 40.0 and get_tree().get_nodes_in_group("strange_zones").is_empty():
		await _wait(0.5)
		t += 0.5
	await _wait(2.0)   # a second copy would have come by now
	var zs := get_tree().get_nodes_in_group("strange_zones")
	if zs.size() != 1:
		print("STRANGE client FAIL: %d zones" % zs.size())
	else:
		_say("client", zs[0])
	get_tree().quit()

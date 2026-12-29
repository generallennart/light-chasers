extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: two people and one change at the dock (RefitBar, RefitYard), over
## the builder's own button. First the friend flies and changes the ship while
## the host stands in the room that goes; then the other way round.
## tools/refit_play_lan.sh runs both:
##   host:   --host --galaxy --together --refit-play=host
##   client: --play --refit-play=client

var _round := -1
var _heard := []
var _from := ""
var _to := ""


func _ready() -> void:
	name = "RefitPlay"
	host = "--refit-play=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("REFITPLAY %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(5.0 if host else 0.5)
	get_tree().quit(0 if why == "" else 1)


@rpc("authority", "call_local", "reliable")
func _begin(n: int, from: String, to: String) -> void:
	_from = from
	_to = to
	_round = n


@rpc("any_peer", "reliable")
func _said(why: String) -> void:
	_heard.append(why)


func _room(s: Node, t: String) -> int:
	return s.types.find(t)


## Whoever sits at the helm: opens the builder with this ship, changes one room, presses the button.
func _change() -> String:
	var me := multiplayer.get_unique_id()
	var s: Node = arena.ships[arena.crew[me].ship]
	var id: int = s.ship_id
	if not await _until(func(): return RefitBar.my_ship(arena) == s, 15.0):
		return "the pilot's game does not know it is docked at a yard"
	var mb := MatchBuilder.of(arena)
	if mb.open("", s) != "":
		return "the builder does not open: %s" % mb.refusal()
	await _wait(1.0)
	var b = mb.builder
	var bar: RefitBar = b.refit_bar
	if not bar.visible or not bar.q.get("same", false):
		return "the drawing is not the ship as it flies: %s" % bar.words.text
	var at: Vector3i = b.cells.keys().filter(func(c): return b.cells[c][0] == _from)[0]
	b.cells[at] = [_to, "", "", b.cells[at][3], false]
	b._rebuild_owner()
	b._rebuild()
	await _wait(1.5)
	print("REFITPLAY %s: %s | %s" % [bar.btn.text.strip_edges(), bar.price.text, bar.words.text])
	if bar.btn.disabled or not ("Keeps %d, loses 1 of %d" % [s.types.size() - 1, s.types.size()]) in bar.words.text:
		return "the button: %s" % bar.words.text
	b.fit_to_ship()
	var was := s.get_instance_id()
	if not await _until(func(): return RefitBar.in_queue(arena, id) or arena.ships[id].get_instance_id() != was, 10.0):
		return "the yard has no order: %s" % b._status.text
	if not await _until(func(): return arena.ships.has(id) and arena.ships[id].count_alive(_to) == 1 and not RefitBar.in_queue(arena, id), 40.0):
		return "never changed: %s | %s" % [mb.print_line(), b._status.text]
	await _wait(1.5)
	if arena.crew[me].ship != id or arena.crew[me].seat != "helm":
		return "the pilot lost the seat: %s" % [arena.crew[me]]
	if not bar.q.same or not "is changed" in mb.print_line():
		return "afterwards: %s | %s" % [bar.words.text, mb.print_line()]
	mb.close()
	return ""


## Whoever stands in the room that goes: is told who does it, stands on a floor afterwards.
func _stand() -> String:
	var me := multiplayer.get_unique_id()
	var id: int = arena.crew[me].walk
	var news := []
	arena.controller.said.connect(func(t): news.append(str(t)))
	if not await _until(func(): return arena.ships.has(id) and arena.ships[id].count_alive(_to) == 1, 70.0):
		return "the ship I stand in was never changed"
	await _wait(1.0)
	var here: Array = arena.avatar_pos.get(me, [0, Vector3.ZERO])
	print("REFITPLAY read aboard: %s" % [news])
	if arena.crew[me].walk != id or int(here[0]) != id or not ShipInterior.can_stand(arena.ships[id], here[1]):
		return "I do not stand in it any more: %s %s" % [arena.crew[me], here]
	if not news.any(func(t): return "ordered a change to this ship" in t):
		return "nobody told me who changes the ship: %s" % [news]
	return ""


func _host() -> void:
	if not await _until(func(): return _other() != 0 and arena.crew.has(_other()) and arena.economy != null, 80.0):
		await _end("nobody joined")
		return
	await _wait(3.0)
	var pal := _other()
	var e = arena.economy
	var team: int = arena.crew[1].team
	if arena.crew[pal].team != team:
		await _end("the two are in different teams")
		return
	var base: Node = e.yard_of(team)
	var id: int = arena.spawn_design(team, "Ranger", base.global_position + Vector3(0, base.radius + 40.0, 0), 0.0, 0, {}, e.sys_of(base))
	e.set_materials(base, {"ferrite": 900.0, "volatiles": 200.0})
	await _wait(1.0)
	for n in 2:
		var s: Node = arena.ships[id]
		var from := "medbay_s" if n == 0 else "scanner"
		var pilot := pal if n == 0 else 1
		var other := 1 if n == 0 else pal
		arena._put_on_foot(other, id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[_room(s, from)])))
		arena._put_in_seat(pilot, id, "helm")
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		_heard.clear()
		_begin.rpc(n, from, "scanner" if n == 0 else "medbay_s")
		var why: String = (await _stand()) if n == 0 else (await _change())
		if why != "" or not await _until(func(): return not _heard.is_empty(), 60.0) or _heard[0] != "":
			await _end("round %d: %s / the friend: %s" % [n, why, _heard])
			return
	await _end("")


func _client() -> void:
	for n in 2:
		if not await _until(func(): return _round == n, 120.0):
			await _end("round %d never began" % n)
			return
		var why: String = (await _change()) if n == 0 else (await _stand())
		_said.rpc_id(1, why)
		if why != "":
			await _end("round %d: %s" % [n, why])
			return
	await _end("")

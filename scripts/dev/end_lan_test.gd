extends Node
## LAN guard for the line after death (NearEnd.why): the ship of a player who
## joined loses its last reactor (whose blast takes the cockpit too) or its last
## cockpit on the host; the joined player's own screen names that part.
##   host:   --host --scenario=1 --bots=0 --my-ship=Ranger --enemy-ship=Ranger --end-test=heart|brain
##   client: --join=127.0.0.1 --end-test=heart|brain --end-guest
## tools/end_lan.sh runs both; the client prints "END CLIENT PASS" or "... FAIL".

var arena: Node
var kind := "heart"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--end-test="):
			kind = a.trim_prefix("--end-test=")
	if "--end-guest" in OS.get_cmdline_user_args():
		_client.call_deferred()
	else:
		_host.call_deferred()


func _until(check: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if check.call():
			return true
		await get_tree().create_timer(0.25, true, false, true).timeout
		t += 0.25
	return false


func _host() -> void:
	var guest := func() -> Node:
		for peer in arena.crew:
			if peer != 1 and not arena.crew[peer].has("bot") and arena.crew[peer].get("seat", "") == "helm":
				return arena.ships.get(arena.crew[peer].ship)
		return null
	if not await _until(func(): return guest.call() != null, 120.0):
		return
	await get_tree().create_timer(8.0, true, false, true).timeout   # the guest has the match on screen
	var s: Node = guest.call()
	s.set_meta("last_harm", "Cannon from Test Foe")
	var last: int = NearEnd.last_of(s, kind)
	print("END host: %s loses its last %s (%s)" % [s.display_name(), kind, s.types[last]])
	s.damage_module(last, 9999.0, 0.0, arena)
	print("END host: alive %s, cockpits left %d" % [s.alive, s.count_brains()])


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var ok: bool = await _until(func(): return arena.crew.has(me) and str(arena.crew[me].get("ended", "")) != "", 60.0)
	var said := ""
	var want := ""
	if ok:
		await get_tree().create_timer(0.5, true, false, true).timeout
		for c in arena.find_children("*", "", true, false):
			if c.has_method("_death_cause"):
				said = c._death_cause(arena.crew[me])
		want = "REACTOR" if kind == "heart" else "COCKPIT"
		ok = arena.crew[me].ended == kind and want in said.to_upper()
	print("END CLIENT %s: last %s lost, the screen says \"%s\"" % ["PASS" if ok else "FAIL", kind, said])
	get_tree().quit(0 if ok else 1)

extends Node
## LAN guard for passive Scrip (home_market.gd): a player who joined another
## computer's match stands in the base, earns, sees it, and trades there.
##   host:   --host --galaxy --passive-money --home-test=host
##   client: --play --home-test=client      (needs no switch of its own)
## tools/home_lan.sh runs both; the client judges what it sees and prints
## "HOME CLIENT PASS" or "HOME CLIENT FAIL".

var arena: Node
var role := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--home-test="):
			role = a.trim_prefix("--home-test=")
	if role == "client":
		_client.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _snap(key: String, team: int, fallback):
	return arena.economy.view.snap.get(key, {}).get(team, fallback)


func _scrip(team: int) -> float:
	return float(arena.economy.view.snap.get("merchants", {}).get("scrip", {}).get(team, 0.0))


func _done(ok: bool, what: String) -> void:
	print("HOME CLIENT %s: %s" % ["PASS" if ok else "FAIL", what])
	get_tree().quit(0 if ok else 1)


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var t := 0.0
	while t < 60.0 and (arena.economy == null or not arena.crew.has(me) or arena.economy.view.snap.is_empty()):
		await _wait(0.5)
		t += 0.5
	if arena.economy == null or not arena.crew.has(me):
		_done(false, "never got into the match")
		return
	await _wait(3.0)
	var team: int = arena.crew[me].team
	var bases: Array = arena.economy.team_bases(team)
	if bases.is_empty() or _snap("home", team, []).is_empty():
		_done(false, "no base or no market in the host's data (%s)" % [arena.economy.view.snap.get("home")])
		return
	print("HOME client: rate %d, home %s, Scrip %.1f" % [int(_snap("home", team, [])[0]), _snap("home", team, [])[1], _scrip(team)])
	arena.request_seat.rpc_id(1, bases[0].ship_id, "crew")
	t = 0.0
	while t < 60.0 and not me in _snap("home", team, [0, []])[1]:
		await _wait(0.5)
		t += 0.5
	if not me in _snap("home", team, [0, []])[1]:
		_done(false, "stands in the base but is not counted as home (%s)" % [arena.crew[me]])
		return
	print("HOME client: counted as home after %.1f s" % t)
	# By the host's clock: a busy machine runs a match slower than the wall clock.
	var s0 := _scrip(team)
	var t0 := float(arena.economy.view.snap.get("t", 0.0))
	await _wait(12.0)
	var rate := (_scrip(team) - s0) * 60.0 / maxf(1.0, float(arena.economy.view.snap.get("t", 0.0)) - t0)
	while _scrip(team) < 40.0:
		await _wait(1.0)
	var purse := _scrip(team)
	var left: float = _snap("home", team, [])[2]
	arena.economy.request_home_trade.rpc_id(1, "ferrite", 20.0, true)
	await _wait(1.0)
	var paid := purse - _scrip(team)
	var taken: float = left - float(_snap("home", team, [])[2])
	# Judged by the purse and the market's stock: the store itself also moves
	# with what is mined and printed meanwhile.
	_done(absf(rate - HomeMarket.TEAM_PER_MIN - HomeMarket.HOME_PER_MIN) < 5.0 and paid > 20.0 and paid < 31.0 and taken > 10.0,
		"earns about %d Scrip a minute; 20 Ferrite cost %.1f (income in between) and took %d value off the market" % [roundi(rate), paid, int(taken)])

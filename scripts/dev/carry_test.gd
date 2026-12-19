extends Node
## LAN guard (vision 2026-12-19, cold run 4): a client's own saved ship, one
## the host does not have, must get into the match. Two instances, each with
## its own designs folder:
##   host:   --host --galaxy --designs-dir=A --carry-test=host
##   client: --play --designs-dir=B --carry-test=client   (B holds the ship)
## The client asks the yard to print the ship; the host prints
## "CARRY PASS" when a ship of that design is afloat AND a broken ship the
## client also sends was refused with a reason, else "CARRY FAIL".
## tools/carry_lan.sh runs both.

const SHIP := "Carrier Test"
var arena: Node
var role := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--carry-test="):
			role = a.trim_prefix("--carry-test=")
	if role == "client":
		_client.call_deferred()
	elif role == "host-skirmish":
		_host_skirmish.call_deferred()
	elif role == "host":
		_host.call_deferred()
	else:   # client-skirmish: the arena sends the pick by itself
		get_tree().create_timer(95.0).timeout.connect(get_tree().quit)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _client() -> void:
	var t := 0.0
	while t < 40.0 and (arena.economy == null or not arena.crew.has(multiplayer.get_unique_id())):
		await _wait(0.5)
		t += 0.5
	await _wait(3.0)
	print("CARRY client: has %s locally %s, peer %d" % [SHIP, DesignLib.has(SHIP), multiplayer.get_unique_id()])
	arena.economy.ask_print(SHIP)
	print("CARRY client: asked the yard to print %s" % SHIP)
	# A ship with a must-fix fault: the host must refuse it with a reason.
	await _wait(2.0)
	var bad := {"name": "Broken Test", "cells": [["armor", 0, 0, 0, "", "", 0, false], ["armor", 1, 0, 0, "", "", 0, false]]}
	arena.economy.request_print_code.rpc_id(1, DesignLib.to_code(bad))
	print("CARRY client: sent a broken ship")
	await _wait(80.0)
	get_tree().quit(0)


func _host() -> void:
	print("CARRY host: has %s locally %s" % [SHIP, DesignLib.has(SHIP)])
	var t := 0.0
	while t < 110.0:
		await _wait(1.0)
		t += 1.0
		for id in arena.ships:
			var s = arena.ships[id]
			if s and str(s.design.get("name", "")) == SHIP and arena.economy.last_refused != "":
				print("CARRY PASS: %s afloat for team %d after %.0f s; broken ship refused: %s" % [SHIP, s.team, t, arena.economy.last_refused])
				get_tree().quit(0)
				return
	print("CARRY FAIL: %s afloat? prints %s; refusal '%s' after %.0f s" % [SHIP, arena.economy.prints.map(func(j): return j.design) if arena.economy else "no economy", arena.economy.last_refused if arena.economy else "", t])
	get_tree().quit(1)


## Skirmish: the client joins with --my-ship="Carrier Test" (offer) or also
## --bring-own. The host accepts an offer itself (as from the Esc menu), and
## passes when the ship is afloat with that player in its pilot seat.
func _host_skirmish() -> void:
	var t := 0.0
	while t < 90.0:
		await _wait(1.0)
		t += 1.0
		for peer in arena.offers.keys():
			print("CARRY host: %s offered %s; host picks it" % [arena.offers[peer][1], arena.offers[peer][0]])
			arena.bring_ship(peer, str(arena.offers[peer][0]))
		for id in arena.ships:
			var s = arena.ships[id]
			if s and str(s.design.get("name", "")) == SHIP:
				for p in arena.crew:
					if p != 1 and arena.crew[p].ship == id and arena.crew[p].seat == "helm":
						print("CARRY PASS skirmish: %s afloat for team %d, its builder flies it, after %.0f s" % [SHIP, s.team, t])
						get_tree().quit(0)
						return
	print("CARRY FAIL skirmish: no %s with its builder at the helm after %.0f s (offers %s)" % [SHIP, t, arena.offers])
	get_tree().quit(1)

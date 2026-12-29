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
	elif role == "host-show":
		_host_show.call_deferred()
	else:   # client-skirmish: the arena sends the pick by itself
		_client_skirmish.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


var _told := false


func _client() -> void:
	var t := 0.0
	while t < 40.0 and (arena.economy == null or not arena.crew.has(multiplayer.get_unique_id())):
		await _wait(0.5)
		t += 0.5
	await _wait(3.0)
	print("CARRY client: has %s locally %s, peer %d" % [SHIP, DesignLib.has(SHIP), multiplayer.get_unique_id()])
	# Printed from the builder over the match, as a player at the yard would
	# (MatchBuilder): the client keeps designing while the host prints.
	# A draft left on this machine would ask first and print itself instead.
	var cf := ConfigFile.new()
	cf.load(BuildGuide.SEEN_FILE)
	cf.set_value("builder", "draft_code", "")
	cf.save(BuildGuide.SEEN_FILE)
	var mb := MatchBuilder.of(arena)
	var why := mb.open(SHIP)
	mb.builder._print(true)
	print("CARRY client: builder open %s (%s), design %s" % [mb.is_open, why, mb.builder.design_name])
	print("CARRY client: asked the yard to print %s" % SHIP)
	# A ship that cannot be (two parts in one cell): the host must refuse it
	# with a reason. Any other fault is printed: a warning never blocks.
	await _wait(2.0)
	var bad := {"name": "Broken Test", "cells": [["armor", 0, 0, 0, "", "", 0, false], ["reactor", 0, 0, 0, "", "", 0, false]]}
	arena.economy.request_print_code.rpc_id(1, DesignLib.to_code(bad))
	print("CARRY client: sent a broken ship")
	# Client side too (net review): this client really sees the ship, with
	# every cell (plus the jump drive the yard fits), not a fallback design.
	var want: int = MatchRules.with_jump_drive(DesignLib.get_design(SHIP)).cells.size()
	t = 0.0
	while t < 100.0:
		await _wait(1.0)
		t += 1.0
		_told = _told or mb._news.any(func(x): return x.contains("can't print"))
		var id := _seen_id(want)
		if id >= 0:
			var told: bool = mb._news.any(func(x): return x.contains("can't print")) or _told
			var team_ship: bool = arena.economy.team_designs.get("Host Test", "") == "HostBot" and DesignLib.get_design("Host Test").cells.size() == DesignLib.get_design(SHIP).cells.size()
			if not mb.is_open or not told or not team_ship:
				print("CARRY FAIL: over the match: open %s, refusal on the strip %s, team design %s" % [mb.is_open, told, arena.economy.team_designs])
				get_tree().quit(1)
				return
			var ans: Array = arena.economy.view.answers
			if not (true in ans and false in ans):   # the order taken, the broken ship refused: a sound for each
				print("CARRY FAIL: the client was answered %s, not one yes and one no" % [ans])
				get_tree().quit(1)
				return
			mb.close()
			print("CARRY CLIENT PASS: sees %s with %d cells after %.0f s, from the builder over the match" % [SHIP, want, t])
			await _wait(14.0)
			get_tree().quit(0)
			return
	print("CARRY CLIENT FAIL: no %s with %d cells here (ships %s)" % [SHIP, want, _names()])
	get_tree().quit(1)


## Client, Skirmish: its own ship is in the match with the right cells and
## this player at its helm. Then it asks for a 2nd ship: the host must
## refuse (one brought ship each; the host counts).
func _client_skirmish() -> void:
	var want: int = DesignLib.get_design(SHIP).cells.size()
	var me := multiplayer.get_unique_id()
	print("CARRY client: waiting for my %s (%d cells)" % [SHIP, want])
	var t := 0.0
	while t < 90.0:
		await _wait(1.0)
		t += 1.0
		if int(t) % 10 == 0:
			print("CARRY client: %.0f s ships %s me %s" % [t, _names(), arena.crew.get(me)])
		var id := _seen_id(want)
		var c = arena.crew.get(me)
		if id >= 0 and c != null and c.ship == id and c.seat == "helm":
			print("CARRY CLIENT PASS: flies its own %s (%d cells) after %.0f s" % [SHIP, want, t])
			arena.offer_ship.rpc_id(1, DesignLib.to_code(DesignLib.get_design(SHIP)), true)
			print("CARRY client: asked for a second ship")
			await _wait(14.0)
			get_tree().quit(0)
			return
	print("CARRY CLIENT FAIL: not at the helm of a %d-cell %s (ships %s, me %s)" % [want, SHIP, _names(), arena.crew.get(me)])
	get_tree().quit(1)


func _seen_id(cells: int) -> int:
	for id in arena.ships:
		var s = arena.ships[id]
		if s and str(s.design.get("name", "")).begins_with(SHIP) and s.design.cells.size() == cells:
			return id
	return -1


func _names() -> Array:
	var out := []
	for id in arena.ships:
		if arena.ships[id]:
			out.append("%s/%d" % [arena.ships[id].design.get("name", "?"), arena.ships[id].design.cells.size()])
	return out


func _count_own() -> int:
	var n := 0
	for id in arena.ships:
		if arena.ships[id] and str(arena.ships[id].design.get("name", "")).begins_with(SHIP):
			n += 1
	return n


func _host() -> void:
	print("CARRY host: has %s locally %s" % [SHIP, DesignLib.has(SHIP)])
	var t := 0.0
	var seen_designing := false
	var shared := false
	while t < 110.0:
		await _wait(1.0)
		t += 1.0
		for p in arena.crew:
			if p == 1 or p < 0:
				continue
			seen_designing = seen_designing or bool(arena.crew[p].get("designing", false))
			if seen_designing and not shared:
				# A team mate's print shows up in the client's yard.
				shared = true
				var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/carry_ship.json"))
				d = DesignLib.normalize(d)
				d.name = "Host Test"
				DesignLib.add_remote(d)
				arena.economy._share_design(int(arena.crew[p].team), "Host Test", "HostBot", 1)
		for id in arena.ships:
			var s = arena.ships[id]
			if s and str(s.design.get("name", "")) == SHIP and arena.economy.last_refused != "":
				if not seen_designing:
					print("CARRY FAIL: the host never heard that the client designs")
				print("CARRY PASS: %s afloat for team %d after %.0f s; broken ship refused: %s" % [SHIP, s.team, t, arena.economy.last_refused])
				await _wait(10.0)   # the client checks its side, then closes the builder
				if not arena.economy.view.answers.is_empty():
					print("CARRY FAIL: the host hears the answer to a press of the client: %s" % [arena.economy.view.answers])
				if arena.crew.values().any(func(c): return c.get("designing", false)):
					print("CARRY FAIL: still 'designing' after the client closed the builder")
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
						await _wait(10.0)   # the client checks, then asks for a 2nd ship
						var n := _count_own()
						print("CARRY %s skirmish: %d %s in the match after a 2nd request (one each)" % ["PASS" if n == 1 else "FAIL", n, SHIP])
						get_tree().quit(0 if n == 1 else 1)
						return
	print("CARRY FAIL skirmish: no %s with its builder at the helm after %.0f s (offers %s)" % [SHIP, t, arena.offers])
	get_tree().quit(1)


## Dev, for the LAN cold-run clip (tools/coldrun_lan.sh): a windowed host
## that saves stills of what it sees (--carry-shots=DIR): the offer notice,
## its Esc menu with the Use button (pressed like a host would), the ship
## afloat. Runs until killed.
func _host_show() -> void:
	var dir := "/tmp/cr/lan"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--carry-shots="):
			dir = a.trim_prefix("--carry-shots=")
	DirAccess.make_dir_recursive_absolute(dir)
	var done_offer := false
	var done_ship := false
	var done_print := false
	while true:
		await _wait(0.5)
		if not done_offer and not arena.offers.is_empty():
			done_offer = true
			var delay := 2.5   # --carry-pick-delay=S: a recorded client runs slower than this host
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--carry-pick-delay="):
					delay = float(a.trim_prefix("--carry-pick-delay="))
			await _wait(delay)
			await _shot(dir + "/host-1-offer.png")
			var gm: Node = arena.get_node_or_null("GameMenu")
			if gm:
				gm.open()
				await _wait(1.5)
				await _shot(dir + "/host-2-menu.png")
				await _wait(1.5)
				for btn in gm._offer_btns:
					print("CARRY host: presses '%s'" % btn.text)
					btn.pressed.emit()
					break
		if not done_ship:
			for id in arena.ships:
				var s = arena.ships[id]
				if s and str(s.design.get("name", "")).begins_with("Hornet"):
					done_ship = true
					await _wait(3.0)
					await _shot(dir + "/host-3-ship.png")
					print("CARRY host: Hornet afloat for team %d" % s.team)
		if not done_print and arena.economy and not arena.economy.prints.is_empty():
			done_print = true
			await _wait(1.0)
			await _shot(dir + "/host-1-print.png")
			print("CARRY host: print queued %s" % [arena.economy.prints.map(func(j): return j.design)])


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("CARRY host: still %s" % path)

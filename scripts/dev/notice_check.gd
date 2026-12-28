extends RefCounted
## Two notices never print through each other, nor over the middle of the view,
## where you steer and aim (vision, 24 Dec). `guard` = a window guard with
## `arena`, _wait and _snap; places: "helm", "foot", "gun1".
## (Finds go in with _say: the word of your arrival gathers them first, hints guard _arrives.)


static func run(guard: Node, me: Node, places: Array) -> String:
	var arena: Node = guard.arena
	var small: Control = arena.economy.view.hud if arena.economy else null
	var bad := ""
	for place: String in places:
		if place == "foot":
			arena._put_on_foot(1, me.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(me, ShipInterior.seat_tile(me, "helm"))))
		else:
			arena._put_in_seat(1, me.ship_id, place)
		arena._sync_crew.rpc(arena.crew)
		await guard._wait(0.5)
		arena.controller._show_notice("SCOUTING: Survey of Kaniqu complete (+40 Survey Data)")
		if small:
			small.notice("CONTRACT DONE: Bring 40 Ferrite to the Outpost  +120 Scrip")
			small._say("FOUND in Kaniqu: a wreck worth 300 Scrip, it is on your map")
		await guard._wait(0.5)
		await guard._snap("notices_" + place)
		if arena.controller._incoming.text == "" and arena.controller._incoming_back.is_visible_in_tree():
			bad = "%s: nothing comes, and INCOMING's empty plate stands there" % place
		var all: Array = [Clarity.notice_now()] + (Clarity.side_notices if small else [])
		if all.size() != (3 if small else 1) or all.any(func(r): return r.size.x <= 0.0):
			bad = "%s: notices told, %s on the screen" % [place, all]
		var view: Vector2 = guard.get_viewport().get_visible_rect().size
		for i in all.size():
			for k in i:
				if (all[i] as Rect2).intersects(all[k]):
					bad = "%s: notice %s lies on %s" % [place, all[i], all[k]]
			if (all[i] as Rect2).intersects(Rect2(view * Vector2(0.35, 0.36), view * Vector2(0.3, 0.3))):
				bad = "%s: notice %s stands in the middle of the view" % [place, all[i]]
		if small and bad == "" and place == "helm":
			bad = await _panel_open(guard, small)
		if small:
			small._notices.clear()
		if bad != "":
			break
	arena._put_in_seat(1, me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await guard._wait(0.5)
	return bad


## The same find twice is one line that counts, and no line runs behind an open
## panel: it stands clear above it or waits (vision, 24 Dec).
static func _panel_open(guard: Node, small: Control) -> String:
	small._notices.clear()
	guard.arena.controller.plates.now = {}   # the big line would take the one strip above the panel
	guard.arena.controller._notice.modulate.a = 0.0
	small._panel.visible = true
	small._refresh_panel()
	for k in 2:
		small._say("FOUND in Kaniqu: a cache of drifting goods. Fly there and have a look")
	for k in 3:
		small.notice("CONTRACT DONE: Bring %d Ferrite to the Outpost  +120 Scrip" % (40 + k))
	await guard._wait(0.5)
	await guard._snap("notices_panel")
	var over: Array = Clarity.side_notices.filter(func(r): return r.intersects(Clarity.modal_rect))
	var bad := ""
	if small._notices.size() != 4 or small._notices[0][2] != 2:
		bad = "the same find twice is told in %d lines" % small._notices.size()
	elif Clarity.side_notices.is_empty() or not over.is_empty():
		bad = "a panel is open, and the news stands at %s" % [Clarity.side_notices]
	# The big line on how to win: whole above the window, or gone while it is open.
	small._notices.clear()
	guard.arena.controller._show_notice(Objectives.WIN)
	await guard._wait(0.5)
	await guard._snap("notices_panel_goal")
	if Clarity.notice_now().intersects(Clarity.modal_rect):
		bad = "the open window cuts the big line in half: %s on %s" % [Clarity.notice_now(), Clarity.modal_rect]
	small._panel.visible = false
	await guard._wait(0.2)
	return bad

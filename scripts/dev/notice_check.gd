extends RefCounted
## Two notices never print through each other, nor over the middle of the view,
## where you steer and aim (vision, 24 Dec). `guard` = a window guard with
## `arena`, _wait and _snap; places: "helm", "foot", "gun1".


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
			small.notice("FOUND in Kaniqu: a wreck worth 300 Scrip, it is on your map")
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
		if small:
			small._notices.clear()
		if bad != "":
			break
	arena._put_in_seat(1, me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await guard._wait(0.5)
	return bad

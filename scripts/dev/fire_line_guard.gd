extends Node
## Every attacker is named once: on its ship, on its edge arrow when it is off
## screen, or on the side line when neither can say it (vision, 23 Dec). Needs a display (xvfb):
##   --offline --test-mode --no-loading --lab-enemy-count=2 --enemy-ship=Ranger --my-ship=Dart --bots=3 --shot-firing --fire-line-guard[=DIR]
## Your ship turns once round; every drawn frame is checked.

var arena: Node
var dir := ""


func _ready() -> void:
	await get_tree().create_timer(3.0).timeout
	var ctl: Node = arena.controller
	var view: Node = ctl._split
	var me: Node = view.mine
	if me == null:
		return _end("no ship of yours in view")
	# Two ships of one name are told apart, the same way on every mark.
	var names := {}
	for id in view._attackers():
		names[arena.ships[id].mark_name()] = true
	if names.size() != view._attackers().size() or names.size() < 2:
		return _end("same-named attackers read alike: %s" % [names.keys()])
	var start: Basis = me.global_basis
	var marked := 0
	var listed := 0
	var edged := 0
	var behind_n := 0   # arrows of ships behind the target window
	var moves := 0
	var unplaced := 0
	var was := {}
	var covered := {}
	var shots := {}
	# The camera swings after the ship, and a plate is placed by the ship's outline
	# of a frame before: on a slow PC one such step is many pixels. A plate that
	# is wrong lies on every one of the last outlines.
	var owns: Array[Rect2] = []
	get_tree().process_frame.connect(func():
		owns.append(Clarity.own_ship_rect)
		if owns.size() > 4:
			owns.pop_front())
	for k in 121:
		me.global_basis = start.rotated(Vector3.UP, TAU * k / 120.0)
		if "angular" in me:
			me.angular = Vector3.ZERO
		var d: int = view.fire_drawn
		while view.fire_drawn < d + 2:
			await get_tree().process_frame
		if not me.alive:
			return _end("your ship died")
		for id in view._attackers():
			var on: bool = view.fire_marked.has(id)
			var side: bool = id in view.fire_listed
			if on == side:
				return _end("step %d, %s: %s" % [k, arena.ships[id].display_name(), "named twice" if on else "not named"])
			# Said to be out of view while it is plainly on screen: untrue.
			var se: Array = view._screen_or_edge(arena.ships[id].global_position, 40.0)
			if side and se[1] and not view._rects[1].grow(30.0).has_point(se[0]):
				unplaced += 1
				print("[guard] step %d: %s on screen at %s, on the side line" % [k, arena.ships[id].display_name(), se[0]])
			marked += int(on)
			listed += int(side)
			# On its arrow: the plate lies on screen, off every panel and name.
			var arrow: bool = view.fire_edged.has(id)
			if arrow:
				var pr: Rect2 = view.fire_edged[id]
				if not view._rects[0].encloses(pr):
					return _end("step %d: the arrow's plate %s runs off the screen" % [k, pr])
				# One frame of lag is fine: a panel moved, or the ship just came into view.
				var hid: bool = view._holders[1].visible and view._rects[1].grow(16.0).has_point(se[0])
				if (se[1] and not hid) or (hid and view._rects[1].intersects(pr)) or Clarity.under_hud(pr) or owns.all(func(o: Rect2) -> bool: return pr.intersects(o)):
					covered[id] = int(covered.get(id, 0)) + 1
					if covered[id] > 1:
						return _end("step %d: the arrow's plate %s of %s is covered or its ship is on screen (ship at %s seen %s, behind the window %s, window %s, own ship %s, under the HUD %s: %s)" % [k, pr, arena.ships[id].display_name(), se[0], se[1], hid, view._rects[1], Clarity.own_ship_rect, Clarity.under_hud(pr), Clarity.hud_blocks])
				else:
					covered[id] = 0
				for other in view.fire_edged:
					if other != id and pr.intersects(view.fire_edged[other]):
						return _end("step %d: two arrow plates overlap" % k)
			edged += int(arrow)
			if was.has(id) and was[id] != arrow:
				moves += 1
			was[id] = arrow
		var behind := 0
		for id in view.fire_edged:
			if view._holders[1].visible and view._rects[1].grow(16.0).has_point(view._screen_or_edge(arena.ships[id].global_position, 28.0)[0]):
				behind += 1
		behind_n += behind
		var kind := "%d_%d_%d%s" % [view.fire_marked.size() - view.fire_edged.size(), view.fire_edged.size(), view.fire_listed.size(), "_behind" if behind > 0 else ""]
		if dir != "" and not shots.has(kind):
			shots[kind] = true
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, kind])
	if unplaced > 0:
		return _end("%d times 'out of view' for a ship on screen" % unplaced)
	var seen := "%d on ships, %d on edge arrows (%d behind the target window), %d on the line, %d moves" % [marked - edged, edged, behind_n, listed, moves]
	if marked == edged or edged == 0 or behind_n == 0 or moves < 2 or listed * 20 > edged:
		return _end("saw " + seen)
	print("FIRE LINE GUARD PASS (%s)" % seen)
	get_tree().quit(0)


func _end(why: String) -> void:
	print("FIRE LINE GUARD FAIL: ", why)
	get_tree().quit(1)

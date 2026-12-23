extends Node
## Every attacker is named once: on its ship while it is on screen, on the side
## line while it is not (vision, 23 Dec). Needs a display (xvfb):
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
	var start: Basis = me.global_basis
	var marked := 0
	var listed := 0
	var moves := 0
	var unplaced := 0
	var was := {}
	var shots := {}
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
			if was.has(id) and was[id] != on:
				moves += 1
			was[id] = on
		var kind := "%d_%d" % [view.fire_marked.size(), view.fire_listed.size()]
		if dir != "" and not shots.has(kind):
			shots[kind] = true
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, kind])
	if unplaced > 0:
		return _end("%d times 'out of view' for a ship on screen" % unplaced)
	if marked == 0 or listed == 0 or moves < 2:
		return _end("saw %d marks, %d on the line, %d moves" % [marked, listed, moves])
	print("FIRE LINE GUARD PASS (%d marks, %d on the line, %d moves)" % [marked, listed, moves])
	get_tree().quit(0)


func _end(why: String) -> void:
	print("FIRE LINE GUARD FAIL: ", why)
	get_tree().quit(1)

extends Node
## Dev (--leader-guard): a world label stands where the target window opens.
## The window opens and closes a few times; no drawn frame may show the label
## across it (24 Dec: a dust cloud's name ran over the window as it opened).

signal done

const ROUNDS := 4

var arena: Node


func _ready() -> void:
	var g: Node = arena.galaxy
	var s: Node = arena.ships[arena.crew[multiplayer.get_unique_id()].ship]
	var split: Node = arena.controller._split
	var foe: int = arena.lab_spawn("Ranger", "enemy", "idle", s.global_position - s.global_basis.z * 260.0, 0.0)
	await get_tree().create_timer(1.0).timeout
	s.target_id = foe
	await get_tree().create_timer(1.0).timeout
	var bad: Array = []
	var opened := 0
	var shown := 0
	if split.windows().is_empty():
		bad.append("no target window opened")
	else:
		var win: Rect2 = split.windows()[0]
		var l := Label3D.new()
		l.text = "DUST CLOUD · slows you, grit hurts"
		l.font_size = 22
		l.fixed_size = true
		l.pixel_size = 0.001
		l.no_depth_test = true
		l.add_to_group("world_labels")
		arena.add_child(l)
		for k in ROUNDS * 2:
			Clarity.sheet_bare = k % 2 == 0   # no window; the next round it opens again
			var t0 := Defs.game_time()
			var was: bool = not split.windows().is_empty()
			while Defs.game_time() - t0 < (2.4 if k == 0 else 0.7):   # the labels are looked for every 2 s
				l.global_position = split._cams[0].project_position(Vector2(win.position.x, win.end.y - 8.0), 900.0)
				await RenderingServer.frame_post_draw
				var there: bool = not split.windows().is_empty()
				opened += int(there and not was)
				was = there
				shown += int(g.label_texts().any(func(t: String) -> bool: return t == l.text))
				for b in g.window_faults():
					if bad.size() < 3:
						bad.append(b)
		Clarity.sheet_bare = false
		l.queue_free()
	if bad.is_empty() and (opened < ROUNDS - 1 or shown < 5):
		bad.append("nothing tried: the window opened %d times, the label showed in %d frames" % [opened, shown])
	print("WINDOW LABEL GUARD %s" % ("PASS (%d openings, label in %d frames)" % [opened, shown] if bad.is_empty() else "FAIL: " + ", ".join(bad)))
	done.emit()
	queue_free()

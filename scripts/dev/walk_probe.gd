extends Node
## Dev: walk from a point in a direction through the real controller path
## and print where the body goes (QA "can't walk out of the bridge").
## --walk-probe=X,Z,DX,DZ[,SECS] (interior metres, deck of the start tile 0).

var arena: Node
var start := Vector3.ZERO
var dir := Vector2.ZERO
var secs := 2.0
var _t := 0.0
var _last := Vector3.ZERO
var _taps := []
var _placed := false
## --probe-delay=S: wait S s (game time) before placing and walking (recordings:
## --shot-inside stands you up a few seconds in).
var delay := 0.0


func _ready() -> void:
	var ctl: Node = arena.controller
	var me: Dictionary = arena.crew[multiplayer.get_unique_id()]
	var s = arena.ships[me.walk]
	ctl.bot_drive = true
	ctl._walk_pos = Vector3(start.x, Interior_y(s), start.z)
	ctl._walk_yaw = atan2(-dir.x, -dir.y)
	ctl.bot_move = Vector2(0, -1) if dir.length() > 0.01 else Vector2.ZERO
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--probe-delay="):
			delay = float(a.trim_prefix("--probe-delay="))
			ctl.bot_move = Vector2.ZERO
		# --probe-tap=ACTION@SECS presses a bound key through real input.
		if a.begins_with("--probe-tap="):
			_taps.append([a.trim_prefix("--probe-tap=").get_slice("@", 0), float(a.get_slice("@", 1))])
	print("[probe] start %s tile %s can_stand %s" % [ctl._walk_pos, ShipInterior.tile_of(ctl._walk_pos), ShipInterior.can_stand(s, ctl._walk_pos)])
	_last = ctl._walk_pos


func Interior_y(s: Node) -> float:
	return ShipInterior.tile_center(ShipInterior.tile_of(Vector3(start.x, 0, start.z))).y


func _physics_process(delta: float) -> void:
	_t += delta
	var ctl: Node = arena.controller
	# Re-place once after the scene's own placement (--shot-inside stands you up).
	if not _placed and _t > 0.3 + delay:
		_placed = true
		ctl.bot_drive = true
		ctl._walk_yaw = atan2(-dir.x, -dir.y)
		ctl.bot_move = Vector2(0, -1) if dir.length() > 0.01 else Vector2.ZERO
		ctl._walk_pos = Vector3(start.x, Interior_y(arena.ships[arena.crew[multiplayer.get_unique_id()].walk]), start.z)
		print("[probe] placed %s" % ctl._walk_pos)
	for tp in _taps.duplicate():
		if _t >= tp[1]:
			_taps.erase(tp)
			for down in [true, false]:
				var ev := InputEventKey.new()
				ev.physical_keycode = Keybinds.key(tp[0])
				ev.keycode = ev.physical_keycode
				ev.pressed = down
				Input.parse_input_event(ev)
			print("[probe] tapped %s at %.2f" % [tp[0], _t])
	var s = arena.ships[arena.crew[multiplayer.get_unique_id()].walk]
	var p: Vector3 = ctl._walk_pos
	if int(_t * 10.0) != int((_t - delta) * 10.0):
		var plan := FloorPlan.of_ship(s)
		var sp := FloorPlan.spot_of(p, ShipInterior.tile_of(p).y)
		var ahead := FloorPlan.spot_of(p + Vector3(dir.x, 0, dir.y) * 0.6, ShipInterior.tile_of(p).y)
		print("[probe] t=%.1f pos (%.2f, %.2f) tile %s spot %s '%s' ahead %s '%s' moved %.3f" % [_t, p.x, p.z, ShipInterior.tile_of(p), sp, plan.get(sp, "-"), ahead, plan.get(ahead, "-"), p.distance_to(_last)])
		_last = p
	if _t > secs:
		print("[probe] end %s" % p)
		get_tree().quit(0)

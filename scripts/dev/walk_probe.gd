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


func _ready() -> void:
	var ctl: Node = arena.controller
	var me: Dictionary = arena.crew[multiplayer.get_unique_id()]
	var s = arena.ships[me.walk]
	ctl.bot_drive = true
	ctl._walk_pos = Vector3(start.x, Interior_y(s), start.z)
	ctl._walk_yaw = atan2(-dir.x, -dir.y)
	ctl.bot_move = Vector2(0, -1)
	print("[probe] start %s tile %s can_stand %s" % [ctl._walk_pos, ShipInterior.tile_of(ctl._walk_pos), ShipInterior.can_stand(s, ctl._walk_pos)])
	_last = ctl._walk_pos


func Interior_y(s: Node) -> float:
	return ShipInterior.tile_center(ShipInterior.tile_of(Vector3(start.x, 0, start.z))).y


func _physics_process(delta: float) -> void:
	_t += delta
	var ctl: Node = arena.controller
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

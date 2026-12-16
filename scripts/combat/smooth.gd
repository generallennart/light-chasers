class_name Smooth
## Physics interpolation for ships (perf thread, v0.15 "lags all through
## cruising"): ships move on the 60 Hz physics tick, the screen draws at its
## own rate, so at cruise speed (25 m a tick) the world stepped unevenly past
## a camera locked to the ship. On the host (and offline) ships now draw
## interpolated between ticks; cameras follow the interpolated transform.
## Read Smooth.xf / Smooth.pos for anything drawn in _process that must sit
## exactly on a ship (cameras); game logic keeps global_transform.

static var on := false


## Turn interpolation on for this tree (arena start) or off (arena exit).
## Everything defaults to off; ships switch themselves on (combat_ship).
static func enable(tree: SceneTree, yes: bool) -> void:
	on = yes
	tree.physics_interpolation = yes
	tree.root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF if yes else Node.PHYSICS_INTERPOLATION_MODE_INHERIT


static func xf(n: Node3D) -> Transform3D:
	if on and n.is_inside_tree() and n.is_physics_interpolated_and_enabled():
		return n.get_global_transform_interpolated()
	return n.global_transform


static func pos(n: Node3D) -> Vector3:
	return xf(n).origin

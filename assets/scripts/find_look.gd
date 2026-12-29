class_name FindLook
extends Node3D
## An abandoned ship nobody has claimed (specs/finds-look-plan.md, passed by
## vision 29 Dec): cold and unpainted, no lamp, no window lit. Only the way in
## shines: pale warm light pouring out of the hatch, the sign a wreck that can
## be taken has (HulkLook), and it means the same: enter there.

var ship: Node


## Host and friends: called whenever the ship is painted for a viewer.
static func see(s: Node) -> void:
	var had: Node = s.get_node_or_null("FindLook")
	var wants: bool = s.team == Finds.TEAM and s.alive and s.wreck < 0.0
	if wants == (had != null):
		return
	if s._win:
		s._win.visible = wants == false
	if not wants:
		had.name = "FindLookGone"
		had.queue_free()
		return
	var f := FindLook.new()
	f.name = "FindLook"
	f.ship = s
	s.add_child(f)
	f.add_child(HulkLook.door_light(s, HulkLook.ways(s)))


## Shot to a wreck: that look has its own light.
func _process(_dt: float) -> void:
	if not ship.alive or ship.wreck >= 0.0:
		queue_free()

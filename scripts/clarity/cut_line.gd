extends Control
## The Halberd's cut before the click (vision, 23 Dec: "tell the player before
## the click"): a line over the target where the 12 m sweep will go, with an end
## tick on each side. Broken into dashes when the shield stops it.

const COL := Color("fffbe8")
const LEAST := 24.0   # px: far off the line stays long enough to see its slant

var arena: Node
var controller: Node
var drawn := []   # guard: [from, to] on the screen
var _plans := {}   # gun -> [physics frame, plan]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	visible = controller.my().get("seat", "") != "" and not Clarity.map_open and not Clarity.walking
	if visible:
		queue_redraw()


## The plan of Halberd g as it would fire now, with the aim help the shot gets.
func plan(g: int) -> Dictionary:
	var now := Engine.get_physics_frames()
	if _plans.has(g) and _plans[g][0] == now:
		return _plans[g][1]
	var ship = arena.ships.get(controller.my().get("ship", 0))
	var seat: String = controller.my().get("seat", "")
	var d: Vector3 = Gunnery.fire_dir(ship, g, -ship.global_basis.z if seat == "helm" else controller._aim_dir(ship))
	d = ship._assist(d, ship.global_transform * ship.cell_pos(g), Defs.WEAPONS.halberd, Defs.HELM_AIM_ASSIST if seat == "helm" else Defs.AIM_ASSIST, arena, "", true, Gunnery.by_nose(ship, g))
	var p := ShipSystems.halberd_plan(ship, g, d, arena)
	p["bears"] = Gunnery.can_bear(ship, g, d) == ""
	_plans[g] = [now, p]
	return p


func layers(g: int) -> int:
	return plan(g).layers


func _draw() -> void:
	drawn.clear()
	var ship = arena.ships.get(controller.my().get("ship", 0))
	var seat: String = controller.my().get("seat", "")
	var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	if ship == null or not ship.alive or cam == null:
		return
	for g in ship.types.size():
		if ship.types[g] != "halberd" or ship.hp[g] <= 0.0 or ship.seat_of[g] != seat:
			continue
		var p := plan(g)
		if p.ship == null or not p.bears or cam.is_position_behind(p.a) or cam.is_position_behind(p.b):
			continue
		var a := cam.unproject_position(p.a)
		var b := cam.unproject_position(p.b)
		if a.distance_to(b) < LEAST:
			var d := (b - a).normalized() if a.distance_to(b) > 0.5 else Vector2.RIGHT
			var m := (a + b) * 0.5
			a = m - d * LEAST * 0.5
			b = m + d * LEAST * 0.5
		var n := (b - a).normalized().orthogonal() * 6.0
		for ink in [[Color(0, 0, 0, 0.75), 4.0], [COL, 1.5]]:
			if p.layers == 2:
				draw_dashed_line(a, b, ink[0], ink[1], 6.0)
			else:
				draw_line(a, b, ink[0], ink[1])
			draw_line(a - n, a + n, ink[0], ink[1])
			draw_line(b - n, b + n, ink[0], ink[1])
		drawn.append([a, b])

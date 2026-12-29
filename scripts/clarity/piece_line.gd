extends Control
## The outline of the one piece of rock a person cuts by hand (vision and HUD,
## 29 Dec, specs/mining-alone-plan.md): thin white on a dark edge, its own shape,
## so it reads in grey. Only where the crosshair points, at the helm only on a
## bright piece. No mark on a rock in one piece still, nor on any other rock.

var arena: Node
var controller: Node
var said := []            # guard: [rock, piece] outlined now
var _line := PackedVector2Array()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	var had := not _line.is_empty()
	_line = PackedVector2Array()
	said = []
	var me: Dictionary = controller.my() if controller != null else {}
	var ship = arena.ships.get(me.get("ship", 0)) if arena != null else null
	var seat := str(me.get("seat", ""))
	var split: Control = controller._split if controller != null and controller._split_on() else null
	var cam: Camera3D = split._cams[0] if split != null else get_viewport().get_camera_3d()
	if ship != null and cam != null and seat in HandCut.SEATS and int(me.get("walk", 0)) == 0 and arena.economy != null and not Clarity.map_open \
			and not HandCut.lasers(ship, seat).is_empty():
		var at: Array = controller.click_cuts(ship, seat)
		if at.size() == 2 and at[0] is int and (seat != "helm" or HandCut.bright(arena.economy, at)):
			_line = arena.economy.asteroids.outline(at[0], at[1], cam)
			if split != null:   # the big view is a picture of its own size
				for k in _line.size():
					_line[k] = split.half_rect(0).position + _line[k] * split.half_rect(0).size / Vector2(split._subs[0].get_visible_rect().size)
			if not _line.is_empty():
				said = at
	if had or not _line.is_empty():
		queue_redraw()


func _draw() -> void:
	if _line.size() > 2:
		draw_polyline(_line, Color(0, 0, 0, 0.85), 5.0, true)
		draw_polyline(_line, Color.WHITE, 2.0, true)

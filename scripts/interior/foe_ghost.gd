class_name FoeGhost
## An enemy bot one step away, hidden by a door, a wall or by you: its outline
## shines through in its team's colour (QA round 45: its body was behind the
## door, its name on your own head). Only NEAR, on your deck, aboard the ship
## you walk in. A picture of every peer's own; nothing here decides anything.

const NEAR := 5.0      # m
const THICK := 0.95    # m a thing must stand before it: its own arms do not count

static var _mats := {}   # team colour -> material


static func _mat(tint: Color) -> ShaderMaterial:
	if not _mats.has(tint):
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/foe_ghost.gdshader")   # a file: FxWarm draws it while loading
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("thick", THICK)
		_mats[tint] = m
	return _mats[tint]


## Near enough to be shown through what hides it. me, it: spots in one ship.
static func shows(me: Vector3, it: Vector3) -> bool:
	return absf(me.y - it.y) < 1.5 and Vector2(me.x - it.x, me.z - it.z).length() < NEAR


static func put(body: Node3D, on: bool, tint: Color) -> void:
	if bool(body.get_meta("ghost", false)) == on:
		return
	body.set_meta("ghost", on)
	for m: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		m.material_overlay = _mat(tint) if on else null

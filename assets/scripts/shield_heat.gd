class_name ShieldHeat
## Star-heat sheen on a shield arc (sun-shield, vision 12-18). A next_pass on
## clarity's arc material (clarity keeps tint + hit flash); see
## shield_heat.gdshader for why it is a mix blend, not additive.

const SHADER := preload("res://assets/shaders/shield_heat.gdshader")


static func attach(mat: Material, half_rad: float, seed: float) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = SHADER
	sm.render_priority = 1
	sm.set_shader_parameter("half_ang", half_rad)
	sm.set_shader_parameter("seed", fmod(seed * 7.31, 97.0))
	mat.next_pass = sm
	return sm


## Per frame from clarity_fx._update_arcs. Failing has ONE definition:
## Clarity.sun_heat_state(ship, a) == 2 (clarity's); heat = raw ratio for
## brightness, frac = arc fill (cells drop out as it empties while failing).
static func update(mat: Material, s: Node, a: int, frac: float) -> void:
	var sm := mat.next_pass as ShaderMaterial
	if sm == null:
		return
	var heat := arc_heat(s, a)
	var state := 0
	if _has_state():
		state = int((Clarity as GDScript).call("sun_heat_state", s, a))
	elif heat > 0.0:
		state = 2 if heat >= 1.0 or frac < 0.3 else 1
	if state > 0:
		heat = maxf(heat, 0.25)   # a held arc still shows it takes the heat
	sm.set_shader_parameter("heat", heat if state > 0 else 0.0)
	sm.set_shader_parameter("fill", frac)
	sm.set_shader_parameter("failing", 1.0 if state == 2 else 0.0)


static var _state_fn := -1
static func _has_state() -> bool:
	if _state_fn < 0:
		_state_fn = 0
		for m in (Clarity as GDScript).get_script_method_list():
			if m.name == "sun_heat_state":
				_state_fn = 1
	return _state_fn == 1


## The heat this arc takes on ship s (reads weapons' synced fields).
static func arc_heat(s: Node, a: int) -> float:
	var arc = s.get("shield_heat_arc")
	if arc == null or int(arc) != a:
		return 0.0
	var h = s.get("shield_heat")
	return 0.0 if h == null else float(h)

class_name SkyBaker
extends Node
## Graphics Medium/Low: bakes the live space sky (assets/shaders/space_sky)
## into six face pictures per system and swaps the sky to a cheap lookup
## shader. High keeps the live sky. The art code never notices: it builds the
## sky as always; this node finds it, bakes it, and puts the live one back on
## High. The painted sun stays live in the baked shader (HDR, cheap).
##
## No hitches (v0.15, "lags while cruising"): the faces stay on the GPU
## (SubViewport textures, no read-back), one face is drawn per frame, and the
## next system's sky is baked ahead while you are near a jump point or an open
## wormhole mouth, so arriving swaps it at once.

const LIVE_SHADER := "space_sky.gdshader"
const BAKED := preload("res://assets/shaders/sky_baked.gdshader")
const LIVE_PARAMS := ["sun_dir", "sun_color", "sun_size", "sun_glow", "accretion", "band_dir", "star_density", "seed", "planet0", "planet1", "planet2"]
const KEEP := 3                  # baked skies kept (current + ahead)
const AHEAD_RANGE := 3000.0      # bake the far side of a jump point / mouth this close

## Faces: [forward, right, up] of the camera that draws each one. The baked
## shader (sky_baked.gdshader) picks a face by the major axis and projects
## with the same vectors.
const FACES := [
	[Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
	[Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
	[Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, -1)],
	[Vector3(0, -1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
]

var _clock := 0.0
var _sets := {}          # key -> {"mat", "vps", "todo", "used"}
var _swapped: Environment  # the env whose sky we replaced
var _live: ShaderMaterial  # its live material
var _ahead_sys := -2
var _view_key := 0
var _log := "--sky-log" in OS.get_cmdline_user_args()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Faces: the painted layers are soft, so 1024 (Medium) / 768 (Low) texels
## per 90 degrees hold them; stars are drawn live at full sharpness.
static func face_size() -> int:
	return 768 if Quality.low() else 1024


func _process(delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_draw_one_face()
	_clock += delta
	if _clock < 0.25:
		return
	_clock = 0.0
	var want := Quality.get_level() < Quality.HIGH
	if not want and _swapped == null:
		return   # High and nothing swapped: nothing to do (perf: no tree walk)
	var we := _env_node()
	if we == null or we.environment == null or we.environment.sky == null:
		return
	var env := we.environment
	var mat := env.sky.sky_material as ShaderMaterial
	if mat == null or mat.shader == null:
		return
	if mat.shader == BAKED:
		if not want and env == _swapped:
			env.sky.sky_material = _live   # back to the live sky on High
			_swapped = null
		return
	if mat.shader.resource_path.get_file() != LIVE_SHADER or not want:
		return
	var key := _key(mat)
	_view_key = key
	var fresh := not _sets.has(key)
	var set: Dictionary = _start(key, mat)
	set.used = Time.get_ticks_msec()
	if _log:
		print("[sky] system sky %d: %s" % [key, "new, baking" if fresh else ("ready" if set.todo.is_empty() else "baking")])

	if set.todo.is_empty():
		_swapped = env
		_live = mat
		env.sky.sky_material = set.mat
	_bake_ahead()


## Same look = same key (the art builds a fresh material per system).
static func _key(mat: ShaderMaterial) -> int:
	return hash(_dump(mat))   # printed values: float noise below print precision is not a new look


## A baked set for this live material (started if new): twelve SubViewports
## (six painted faces, six star-control faces at half size) drawn one per
## frame; the baked material reads their textures.
func _start(key: int, live: ShaderMaterial) -> Dictionary:
	if _sets.has(key):
		return _sets[key]
	_evict()
	var n := face_size()
	var m := ShaderMaterial.new()
	m.shader = BAKED
	for p in LIVE_PARAMS:
		m.set_shader_parameter(p, live.get_shader_parameter(p))
	var vps: Array = []
	var todo: Array = []
	for mode in [1, 2]:
		for f in 6:
			var vp := _face_viewport(live, mode, n if mode == 1 else n / 2, FACES[f])
			vps.append(vp)
			todo.append(vp)
			m.set_shader_parameter(("f%d" if mode == 1 else "c%d") % f, vp.get_texture())
	var set := {"mat": m, "vps": vps, "todo": todo, "used": Time.get_ticks_msec()}
	_sets[key] = set
	return set


func _face_viewport(live: ShaderMaterial, mode: int, n: int, face: Array) -> SubViewport:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(n, n)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	vp.msaa_3d = Viewport.MSAA_DISABLED
	var src := live.duplicate() as ShaderMaterial
	src.set_shader_parameter("sun_size", 0.0)   # the sun stays live (HDR)
	src.set_shader_parameter("bake_mode", mode)
	var sky := Sky.new()
	sky.sky_material = src
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = e
	vp.add_child(we)
	var cam := Camera3D.new()
	cam.fov = 90.0
	cam.near = 0.1
	cam.far = 10.0
	var fwd: Vector3 = face[0]
	cam.basis = Basis(face[1], face[2], -fwd)
	vp.add_child(cam)
	add_child(vp)
	cam.current = true
	return vp


## Faces still to draw (loading screen: wait until 0 so the first sky is baked).
func faces_left() -> int:
	var n := 0
	for key in _sets:
		n += _sets[key].todo.size()
	return n


## One face per frame: spreads the GPU work, and nothing is read back.
func _draw_one_face() -> void:
	var keys: Array = _sets.keys()
	if _sets.has(_view_key):
		keys.erase(_view_key)
		keys.push_front(_view_key)   # the sky in view first
	for key in keys:
		var todo: Array = _sets[key].todo
		if not todo.is_empty():
			var vp: SubViewport = todo.pop_front()
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			return


func _evict() -> void:
	while _sets.size() >= KEEP:
		var cur: Variant = _swapped.sky.sky_material if _swapped and _swapped.sky else null
		var old := -1
		var t := 1 << 62
		for k in _sets:
			if _sets[k].mat != cur and _sets[k].used < t:
				t = _sets[k].used
				old = k
		if old == -1:
			return
		for vp in _sets[old].vps:
			vp.queue_free()
		_sets.erase(old)


## Near a jump point or an open wormhole mouth: bake the far system's sky now.
func _bake_ahead() -> void:
	var arena := get_parent()
	var g = arena.get("galaxy") if arena else null
	if g == null or not g.has_method("sky_mood_args") or not arena.has_node("Controller"):
		return
	var me: Dictionary = arena.get_node("Controller").my()
	var sh = arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	if sh == null:
		return
	var to: int = g.ahead_system(sh, AHEAD_RANGE) if g.has_method("ahead_system") else -1
	if to < 0 or to == _ahead_sys:
		return
	_ahead_sys = to
	var holder := Node.new()
	var a: Array = g.sky_mood_args(to)
	WorldArt.set_mood(holder, a[0], a[1], Vector3.ZERO, a[2])
	for n in holder.get_children():
		if n is WorldEnvironment and n.environment and n.environment.sky:
			var mat := n.environment.sky.sky_material as ShaderMaterial
			if mat and mat.shader and mat.shader.resource_path.get_file() == LIVE_SHADER:
				_start(_key(mat), mat).used = Time.get_ticks_msec()
				if _log:
					print("[sky] baking ahead: system %d sky %d" % [to, _key(mat)])

	holder.free()


## The world's sky node. Cached; a fresh look (engine-side search, not a
## script walk of ~20k nodes) only when the cached one is gone or changed.
var _we_ref: WeakRef
func _env_node() -> WorldEnvironment:
	var we: WorldEnvironment = _we_ref.get_ref() if _we_ref else null
	if we and we.is_inside_tree() and we.environment and we.environment.background_mode == Environment.BG_SKY:
		return we
	we = null
	for n in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		if not (n.environment and n.environment.background_mode == Environment.BG_SKY):
			continue
		var vp := n.get_viewport()
		if vp is SubViewport and vp.own_world_3d:
			continue   # globe, builder preview, our own faces: their own little worlds
		we = n
		break
	_we_ref = weakref(we) if we else null
	return we


static func _dump(mat: ShaderMaterial) -> String:
	var out := ""
	for u in mat.shader.get_shader_uniform_list():
		var v: Variant = mat.get_shader_parameter(u.name)
		if v == null:   # unset = the shader's default (duplicate() fills them in)
			v = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), u.name)
		if u.name != "bake_mode":
			out += "%s=%s " % [u.name, v]
	return out

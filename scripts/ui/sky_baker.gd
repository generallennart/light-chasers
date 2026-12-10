class_name SkyBaker
extends Node
## Graphics Medium/Low: bakes the live space sky (assets/shaders/space_sky)
## into a cubemap once per system and swaps the sky to a one-lookup shader.
## High keeps the live sky. The art code never notices: it builds the sky as
## always; this node finds it, bakes it, and puts the live one back on High.
## The painted sun stays live in the baked shader (HDR, cheap).

const LIVE_SHADER := "space_sky.gdshader"
const BAKED := preload("res://assets/shaders/sky_baked.gdshader")
const LIVE_PARAMS := ["sun_dir", "sun_color", "sun_size", "sun_glow", "accretion", "band_dir", "star_density", "seed", "planet0", "planet1", "planet2"]

var _busy := false
var _clock := 0.0
var _env: Environment            # the one we swapped
var _live: ShaderMaterial        # its live material
var _baked: ShaderMaterial


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Faces: the painted layers are soft, so 1024 (Medium) / 768 (Low) texels
## per 90 degrees hold them; stars are drawn live at full sharpness.
static func face_size() -> int:
	return 768 if Quality.low() else 1024


func _process(delta: float) -> void:
	_clock += delta
	if _busy or _clock < 0.25:
		return
	_clock = 0.0
	if DisplayServer.get_name() == "headless":
		return
	var we := _find_env(get_tree().root)
	if we == null or we.environment == null or we.environment.sky == null:
		return
	var env := we.environment
	var mat := env.sky.sky_material as ShaderMaterial
	if mat == null or mat.shader == null:
		return
	var want_baked := Quality.get_level() < Quality.HIGH
	if mat == _baked:
		if not want_baked:
			env.sky.sky_material = _live   # back to the live sky on High
		return
	if mat.shader.resource_path.get_file() != LIVE_SHADER:
		return
	if want_baked:
		_bake(env, mat)


func _find_env(n: Node) -> WorldEnvironment:
	if n is WorldEnvironment and n.environment and n.environment.background_mode == Environment.BG_SKY:
		return n
	for c in n.get_children():
		if c is SubViewport and c.own_world_3d:
			continue   # globe, builder preview: their own little worlds
		var r := _find_env(c)
		if r:
			return r
	return null


## GL cube face order +X -X +Y -Y +Z -Z: forward, and the image's "right"
## (s axis). Rendered with right = -s and mirrored after (cube faces are
## left-handed as seen from inside).
const FACES := [
	[Vector3.RIGHT, Vector3.FORWARD, Vector3.UP],     # +X: s = -Z
	[Vector3.LEFT, Vector3.BACK, Vector3.UP],         # -X: s = +Z
	[Vector3.UP, Vector3.RIGHT, Vector3.FORWARD],     # +Y: s = +X, t = +Z (up = -t)
	[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],      # -Y: s = +X, t = -Z
	[Vector3.BACK, Vector3.RIGHT, Vector3.UP],        # +Z: s = +X
	[Vector3.FORWARD, Vector3.LEFT, Vector3.UP],      # -Z: s = -X
]


func _bake(env: Environment, live: ShaderMaterial) -> void:
	_busy = true
	var n := face_size()
	var col: Array[Image] = await _render_cube(live, 1, n)
	var ctl: Array[Image] = []
	if col.size() == 6:
		ctl = await _render_cube(live, 2, n / 2)
	_busy = false
	if ctl.size() != 6 or not is_instance_valid(live) or env.sky == null or env.sky.sky_material != live:
		return   # the system changed while we baked: the next check bakes the new one
	var cube := Cubemap.new()
	var cube2 := Cubemap.new()
	if cube.create_from_images(col) != OK or cube2.create_from_images(ctl) != OK:
		return
	var m := ShaderMaterial.new()
	m.shader = BAKED
	m.set_shader_parameter("baked", cube)
	m.set_shader_parameter("controls", cube2)
	for p in LIVE_PARAMS:
		m.set_shader_parameter(p, live.get_shader_parameter(p))
	_env = env
	_live = live
	_baked = m
	env.sky.sky_material = m


## Six faces of the live sky in bake_mode (1 painted layers, 2 star controls).
func _render_cube(live: ShaderMaterial, mode: int, n: int) -> Array[Image]:
	var images: Array[Image] = []
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(n, n)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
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
	vp.add_child(cam)
	add_child(vp)
	cam.current = true
	for f in FACES:
		var fwd: Vector3 = f[0]
		var s_axis: Vector3 = f[1]
		var up: Vector3 = f[2]
		cam.basis = Basis(-s_axis, up, -fwd)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_instance_valid(live):
			break
		var img := vp.get_texture().get_image()
		img.flip_x()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		images.append(img)
	vp.queue_free()
	return images

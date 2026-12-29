class_name WormholeTunnel
extends Node3D
## Wormhole transit look (art, G v0.15 "an animation through impossible
## spaces"; vision: not a hyperspace tunnel, not a pattern on the screen).
## v3 (vision r2): your own ship stays where it is, sharp, the whole ride.
## Around it space is folded: three echoes of your hull hang ahead (the
## nearest a third of your size on screen, turning when you turn, one
## upside down), copies of the real scenery (gate mouth, planets, rocks)
## stream past at different depths and angles, and far space behind them
## is nested, turning copies of the view (worm_fold shader on a depth-
## tested sphere, so nothing near is folded). After the swap (galaxy,
## p = 0.5) the copies are the destination. No flash, shake or strobing.
##
## Galaxy owns the timing (knob, ~6.5 s): add one with
## PhenomenaArt.wormhole_tunnel(host), call set_ship(ship) once,
## echo_scenery(nodes) with what is around (again with the destination's
## nodes at the swap), and set_progress(p) every frame with p 0..1; it
## frees itself at p = 1. Call before_swap() just before the swap.
##   0.00-0.22  space folds in, echoes and copies grow in
##   0.22-0.80  inside the fold: falling inward, copies stream past
##   0.80-1.00  space unfolds round the destination

const SH := preload("res://assets/shaders/worm_fold.gdshader")
const ECHOES := 3
const MAX_MESHES := 400
const SKY_R := 20000.0           # m: the fold sphere (far space only)
const PASSERS := 5                # scenery copies in flight at once
## Echo spots, in the view: x/y as a fraction of the half-height at that
## depth, d = depth in camera-to-ship distances (3 = a third of your size).
# Outside the centre third (|x| > 0.6), so your real ship always reads first.
const ECHO_AT := [Vector3(-0.8, 0.25, 1.9), Vector3(0.82, -0.08, 2.9), Vector3(0.7, 0.58, 4.4)]

var progress := 0.0
var camera: Camera3D = null       # optional: force a camera (tools)
var ship: Node3D = null
var _sky: MeshInstance3D
var _mat: ShaderMaterial
var _fall := 0.0
var _t := 0.0
var _echoes: Array = []           # Node3D copies of the ship's look
var _hidden: Array = []           # [node, was_visible]
var _copy: SubViewport = null     # the departure view (before_swap)
var _old_pic: Texture2D = null
var _veil: TextureRect = null     # the departure view, fading over the whole view
var _veil_t := 0.0
var _was_at := Vector3.INF
var _was_sys := -1
var _open := 1.0                  # how far the mouths stand open (see hide_while_inside)
var _span := 20.0                 # m: the ship's length
var _sources: Array = []          # [{meshes: Array, size: float}]
var _passers: Array = []          # [{root, src, d, x, y, spin: Vector3, size}]
var _rng := RandomNumberGenerator.new()
var _leap_t := -1.0               # when the ship was in the other place
const MOUTH_SHUT := 0.5           # s a mouth takes to close round you, and to open again
const SWAP_BLEND := 0.6           # s both skies show after the swap
const LEAP := 1000.0              # m in one frame: that was the swap


func _ready() -> void:
	_rng.seed = 7177
	_mat = ShaderMaterial.new()
	_mat.shader = SH
	_mat.render_priority = -100   # under every other see-through thing
	_sky = MeshInstance3D.new()
	_sky.name = "FoldSky"
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	_sky.mesh = sm
	_sky.material_override = _mat
	_sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sky.top_level = true
	_sky.layers = Clarity.LAYER_FAR   # the main view only, never the cards
	_sky.extra_cull_margin = 16384.0
	add_child(_sky)
	set_progress(progress)


## Lens quads (screen-reading shaders: mouths, holes) would paste the
## unfolded view into the fold as a flat rectangle: never copied.
static func _reads_screen(m: MeshInstance3D) -> bool:
	var mat := m.material_override
	if mat == null and m.mesh.get_surface_count() > 0:
		mat = m.get_active_material(0)
	return mat is ShaderMaterial and (mat as ShaderMaterial).shader != null and (mat as ShaderMaterial).shader.code.contains("hint_screen_texture")


static func _meshes_of(n: Node3D) -> Array:
	var out: Array = []
	if n is MeshInstance3D and (n as MeshInstance3D).mesh and not _reads_screen(n):
		out.append(n)
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh and _shown_under(m, n) and not _reads_screen(m):
			out.append(m)
			if out.size() >= MAX_MESHES:
				break
	return out


## Visible within src's own subtree. Not is_visible_in_tree(): with
## space-local only the viewed system's root is drawn, so the destination's
## scenery is hidden while we copy it at the swap.
static func _shown_under(m: Node3D, src: Node3D) -> bool:
	var n: Node = m
	while n != null and n != src:
		if n is Node3D and not (n as Node3D).visible:
			return false
		n = n.get_parent()
	return true


## A still copy of a node's look (its meshes, in its own frame), centred.
## Returns [root, size_m].
func _copy_look(src: Node3D, meshes: Array) -> Array:
	var inv := src.global_transform.affine_inverse()
	var box := AABB()
	for i in meshes.size():
		var m: MeshInstance3D = meshes[i]
		var b: AABB = (inv * m.global_transform) * m.get_aabb()
		box = b if i == 0 else box.merge(b)
	var root := Node3D.new()
	root.top_level = true
	add_child(root)
	var mid := Node3D.new()
	mid.position = -box.get_center()
	root.add_child(mid)
	for m: MeshInstance3D in meshes:
		if not is_instance_valid(m):
			continue
		var c := MeshInstance3D.new()
		c.mesh = m.mesh
		c.material_override = m.material_override
		for si in m.get_surface_override_material_count():
			c.set_surface_override_material(si, m.get_surface_override_material(si))
		c.transform = inv * m.global_transform
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.layers = Clarity.LAYER_FAR
		mid.add_child(c)
	return [root, maxf(box.get_longest_axis_size(), 0.1)]


## The traveller's ship: its echoes hang ahead in the folded space.
func set_ship(s: Node3D) -> void:
	ship = s
	for e in _echoes:
		if is_instance_valid(e):
			e.queue_free()
	_echoes.clear()
	if ship == null or not is_instance_valid(ship):
		return
	var meshes := _meshes_of(ship)
	if meshes.is_empty():
		return   # not built yet: _process tries again
	for k in ECHOES:
		var r: Array = _copy_look(ship, meshes)
		(r[0] as Node3D).name = "Echo%d" % k
		_span = clampf(float(r[1]), 6.0, 400.0)
		_echoes.append(r[0])


## What is around (gate mouths, planets, rocks): copies of these stream past
## at different depths and angles. Call again at the swap with the
## destination's nodes; copies in flight finish their pass.
func echo_scenery(nodes: Array) -> void:
	_sources.clear()
	for n in nodes:
		if n is Node3D and is_instance_valid(n):
			var ms := _meshes_of(n)
			if not ms.is_empty():
				_sources.append({"node": n, "meshes": ms})


## Nodes on the path (the wormhole mouths): they close softly round you as
## space folds and stay hidden inside.
func hide_while_inside(nodes: Array) -> void:
	for n in nodes:
		if n is Node3D and is_instance_valid(n):
			_hidden.append([n, (n as Node3D).visible])


func set_progress(p: float) -> void:
	progress = clampf(p, 0.0, 1.0)


## Call right before swapping the system (sky, light): the departure view
## is kept so copies of both skies show for a moment (no cut). Called by
## itself too, at p 0.36.
func before_swap() -> void:
	var cam := _cam()
	if cam == null or _leap_t >= 0.0:
		return
	if _copy != null:
		return
	# A running copy of the view, kept on the graphics card: the last frame
	# before the swap is what fades. (One picture taken early let everything
	# that drifts past hop back in the swap, and reading it back cost a frame.)
	var view := cam.get_viewport()
	_copy = SubViewport.new()
	_copy.disable_3d = true
	_copy.size = view.size   # its texture tells a wrong size for the window
	_copy.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var r := TextureRect.new()
	r.texture = view.get_texture()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_copy.add_child(r)
	add_child(_copy)
	_old_pic = _copy.get_texture()
	_mat.set_shader_parameter("old_tex", _old_pic)


func _cam() -> Camera3D:
	if camera and is_instance_valid(camera):
		return camera
	var mv := PhenomenaArt.main_view(self)
	if not mv.is_empty() and mv.get("cam"):
		return mv.cam
	return get_viewport().get_camera_3d()


func _process(delta: float) -> void:
	var cam := _cam()
	if cam == null:
		return
	var p := progress
	var fold := smoothstep(0.0, 0.22, p) * (1.0 - smoothstep(0.8, 1.0, p))
	_t += delta
	# Fall inward: slow at the ends, fastest mid-trip; a copy takes >= 1 s
	# to pass even at the peak (never strobing).
	_fall += delta * (0.15 + 0.6 * sin(PI * p))
	var vs := cam.get_viewport().get_visible_rect().size
	_sky.global_position = cam.global_position
	# Inside any sky dome or backdrop, beyond the near scenery.
	_sky.scale = Vector3.ONE * minf(cam.far * 0.5, SKY_R)
	_sky.visible = fold > 0.001
	_mat.set_shader_parameter("fold", fold)
	_mat.set_shader_parameter("fall", _fall)
	# Vision: leave normal space from the first second (ring a third wider
	# in the first half; r2 another third: 0.61 -> 0.81), calmer for the arrival.
	_mat.set_shader_parameter("RA", lerpf(0.81, 0.46, smoothstep(0.35, 0.55, p)))
	_mat.set_shader_parameter("twist", 0.6 * (p - 0.5))
	_mat.set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	# The way ahead drifts off the middle (no symmetry about the screen).
	_mat.set_shader_parameter("centre", Vector2(0.5 + 0.16 * sin(_t * 0.37 + 1.0), 0.46 + 0.1 * cos(_t * 0.29)))
	_blend_places(delta)
	# Early: a friend's computer may hear of the swap
	# sooner than its own ride gets there, and then there was no picture.
	if _leap_t < 0.0 and p >= 0.36:
		before_swap()
	if _leap_t < 0.0 and p >= 0.6:
		_leap_t = _t   # nobody told us the ship: the swap has surely happened
	var om := 0.0
	# At a gun the picture has the plates in it: folded, they would be smears.
	if _old_pic != null and _leap_t >= 0.0 and not PhenomenaArt.main_view(self).is_empty():
		om = 1.0 - smoothstep(0.0, SWAP_BLEND, _t - _leap_t)
	_mat.set_shader_parameter("old_mix", om * fold)
	if _echoes.is_empty() and ship != null and is_instance_valid(ship) and Engine.get_process_frames() % 10 == 0:
		set_ship(ship)
	var grow := smoothstep(0.2, 0.7, fold)
	_place_echoes(cam, grow)
	_fly_passers(cam, delta, grow)
	# Shut from the first moment, while it is still small; open again before the ride ends.
	_open = move_toward(_open, 1.0 if p > 0.5 and fold < 0.35 else 0.0, delta / MOUTH_SHUT)
	for h in _hidden:
		if is_instance_valid(h[0]):
			(h[0] as Node3D).visible = bool(h[1]) and _open > 0.0
			PhenomenaArt.wormhole_open(h[0], _open)
	if p >= 1.0:
		queue_free()


## Dust and clouds are drawn over the fold, so inside them the blend of the two
## skies never showed and the swap was a cut of the whole view (49 % of it in one
## frame). The departure view fades over everything instead.
func _blend_places(delta: float) -> void:
	if ship != null and is_instance_valid(ship):
		var at := ship.global_position
		# Over the network the word of the new system and the new place come apart.
		var sys: int = ship.system if "system" in ship else -1
		if _was_at != Vector3.INF and (sys != _was_sys or at.distance_to(_was_at) > LEAP) and _old_pic != null and _leap_t < 0.0:
			_leap_t = _t
			_copy.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_veil = TextureRect.new()
			_veil.texture = _old_pic
			_veil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(_veil)
			_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # a gunner's view has no split to sit in
			_veil_t = 0.0
		_was_at = at
		_was_sys = sys
	if _veil == null or not is_instance_valid(_veil):
		return
	PhenomenaArt.place_over_view(_veil, self)
	_veil.modulate.a = 1.0 - smoothstep(0.0, 1.0, _veil_t / SWAP_BLEND)
	_veil_t += delta
	if _veil_t > SWAP_BLEND:
		_veil.queue_free()


func _ship_dist(cam: Camera3D) -> float:
	if ship and is_instance_valid(ship):
		return maxf(cam.global_position.distance_to(ship.global_position), _span)
	return _span * 2.5


## Point in the view: x, y as fractions of the half-height at depth d (m).
func _view_point(cam: Camera3D, x: float, y: float, d: float) -> Vector3:
	var h := d * tan(deg_to_rad(cam.fov) * 0.5)
	var b := cam.global_transform.basis
	return cam.global_position - b.z * d + b.x * (x * h) + b.y * (y * h)


## Echoes of your hull ahead, at fixed spots in the view (they ride with
## you), sharing your ship's turn: one upside down, one end-on.
func _place_echoes(cam: Camera3D, grow: float) -> void:
	if ship == null or not is_instance_valid(ship) or _echoes.is_empty():
		return
	var gb := ship.global_transform.basis.orthonormalized()
	var dist := _ship_dist(cam)
	for k in _echoes.size():
		var e: Node3D = _echoes[k]
		var a: Vector3 = ECHO_AT[k]
		var sway := 0.06 * sin(_t * (0.5 + 0.17 * k) + k)
		var pos := _view_point(cam, a.x + sway, a.y + 0.5 * sway, dist * a.z)
		var turn := Basis()
		match k:
			1: turn = Basis(gb.z, PI)                              # upside down
			2: turn = Basis(gb.y, PI * 0.5 + 0.3 * sin(_t * 0.4))  # end-on, slowly turning
		e.global_transform = Transform3D(turn * gb, pos)
		e.visible = grow > 0.03
		e.scale = Vector3.ONE * maxf(grow, 0.01)


## Copies of the scenery fly past at different depths: near ones fast, far
## ones slow (real parallax), some upside down, each turning slowly.
func _fly_passers(cam: Camera3D, delta: float, grow: float) -> void:
	var dist := _ship_dist(cam)
	var speed := dist * 2.2
	for q in _passers.duplicate():
		q.d -= speed * delta
		if q.d < -q.size_m or not is_instance_valid(q.root):
			if is_instance_valid(q.root):
				q.root.queue_free()
			_passers.erase(q)
			continue
		var root: Node3D = q.root
		root.rotate(q.spin.normalized(), q.spin.length() * delta)
		# Fixed sideways offset in metres: near copies swing out of the
		# view as they pass you (parallax), never through the camera.
		var b := cam.global_transform.basis
		root.global_position = cam.global_position - b.z * q.d + b.x * q.x + b.y * q.y
		root.scale = Vector3.ONE * q.size * maxf(grow, 0.01)
		root.visible = grow > 0.03
	if _sources.is_empty() or grow < 0.05:
		return
	if _passers.size() < PASSERS and _rng.randf() < delta * 4.0:
		var src: Dictionary = _sources[_rng.randi() % _sources.size()]
		if not is_instance_valid(src.node):
			return
		# A mouth that closed round you still drifts past as an open one.
		PhenomenaArt.wormhole_open(src.node, 1.0)
		var r: Array = _copy_look(src.node, src.meshes.filter(func(m): return is_instance_valid(m)))
		if src.node.has_meta("mouth"):
			for m: MeshInstance3D in (r[0] as Node3D).find_children("*", "MeshInstance3D", true, false):
				if m.material_override:
					m.material_override = m.material_override.duplicate()
			PhenomenaArt.wormhole_open(src.node, _open if _hidden.any(func(h): return h[0] == src.node) else 1.0)
		var root: Node3D = r[0]
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		var size_m := _span * _rng.randf_range(1.0, 3.5)
		var d0 := dist * _rng.randf_range(9.0, 14.0)
		var h0 := d0 * tan(deg_to_rad(cam.fov) * 0.5)
		var ang := _rng.randf_range(-0.9, 0.9)
		var rad := maxf(_rng.randf_range(0.45, 0.95) * h0, size_m * 1.2 + dist * 0.6)
		var q := {
			"root": root,
			"d": d0,
			"size_m": size_m,
			"x": side * cos(ang) * rad * 1.4,
			"y": sin(ang) * rad,
			"spin": Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized() * _rng.randf_range(0.1, 0.35),
			# A planet passes as a boulder, a mouth as a ring: sized to
			# 1-3.5 ship lengths whatever it really is (impossible space).
			"size": size_m / float(r[1]),
		}
		root.rotation = Vector3(_rng.randf_range(0, TAU), _rng.randf_range(0, TAU), PI if _rng.randf() < 0.35 else 0.0)
		root.visible = false
		_passers.append(q)


func _exit_tree() -> void:
	if _veil != null and is_instance_valid(_veil):
		_veil.queue_free()
	for h in _hidden:
		if is_instance_valid(h[0]):
			PhenomenaArt.wormhole_open(h[0], 1.0)
			(h[0] as Node3D).visible = bool(h[1])

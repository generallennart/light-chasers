extends Node3D
class_name RcsPuffs
## Manoeuvring-jet puffs on a ship (art thread; vision r4: "thrusters should
## show when ships move"). Main thrusters already flare with forward thrust
## (ThrusterPlume); this shows everything else: strafing, braking and
## turning puff short white-blue jets from the hull's corners, on the side
## AWAY from where the ship is pushed, so you read the motion at a glance.
## Reads only the ship's synced motion (velocity, basis): no network data.
## Five emitters, each a few particles; idle ships cost one cheap _process.

const TINT := Color(0.82, 0.9, 1.0)

var ship: Node3D
var _jets := {}        # name -> CPUParticles3D
var _prev_vel := Vector3.ZERO
var _prev_at := Vector3.ZERO
var _prev_basis := Basis.IDENTITY
var _acc_s := Vector3.ZERO   # smoothed local acceleration
var _yaw_s := 0.0
static var _mesh: ArrayMesh
static var _mat: StandardMaterial3D


static func attach(s: Node3D) -> void:
	if DisplayServer.get_name() == "headless" or s.get_node_or_null("RcsPuffs"):
		return
	var r := RcsPuffs.new()
	r.name = "RcsPuffs"
	r.ship = s
	s.add_child(r)


func _ready() -> void:
	if _mesh == null:
		_mesh = _flame()
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.vertex_color_use_as_albedo = true
		var gt := GradientTexture2D.new()   # soft round puff, never a square
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(0.5, 0.0)
		gt.width = 32
		gt.height = 32
		var gg := Gradient.new()
		gg.set_color(0, Color(1, 1, 1, 1))
		gg.set_color(1, Color(1, 1, 1, 0))
		gg.add_point(0.45, Color(1, 1, 1, 0.45))
		gt.gradient = gg
		_mat.albedo_texture = gt
		_mat.disable_fog = true
		_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		_mat.distance_fade_min_distance = 2.0
		_mat.distance_fade_max_distance = 9.0
	var r: float = float(ship.get("radius")) if ship.get("radius") != null else 6.0
	var hx := r * 0.42
	var hz := r * 0.82
	# name: [position (ship local), outward direction]
	var spots := {
		"nl": [Vector3(-hx, 0, -hz), Vector3.LEFT],
		"nr": [Vector3(hx, 0, -hz), Vector3.RIGHT],
		"tl": [Vector3(-hx, 0, hz), Vector3.LEFT],
		"tr": [Vector3(hx, 0, hz), Vector3.RIGHT],
		"nf": [Vector3(0, 0, -hz * 1.05), Vector3.FORWARD],
	}
	for k in spots:
		var p := CPUParticles3D.new()
		p.mesh = _mesh
		p.material_override = _mat
		p.emitting = false
		p.amount = 8
		p.lifetime = 0.22
		p.local_coords = true   # they stay with the ship: at speed loose puffs hung in space as white balls
		p.particle_flag_align_y = true
		p.position = spots[k][0]
		p.direction = spots[k][1]
		p.spread = 9.0
		p.gravity = Vector3.ZERO
		p.initial_velocity_min = 2.0
		p.initial_velocity_max = 5.0
		p.damping_min = 6.0
		p.damping_max = 10.0
		p.scale_amount_min = r * 0.09
		p.scale_amount_max = r * 0.13
		var sc := Curve.new()
		sc.add_point(Vector2(0.0, 0.35))
		sc.add_point(Vector2(0.3, 1.0))
		sc.add_point(Vector2(1.0, 1.6))
		p.scale_amount_curve = sc
		var g := Gradient.new()
		g.set_color(0, Color(TINT.r, TINT.g, TINT.b, 0.55))
		g.set_color(1, Color(TINT.r, TINT.g, TINT.b, 0.0))
		p.color_ramp = g
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p)
		_jets[k] = p
	_prev_basis = ship.global_basis.orthonormalized()
	_root_at_hull.call_deferred(spots)


## Each jet sits on the part nearest to its corner, at that part's outer side:
## by the ship's radius alone they hung beside a small or narrow hull.
func _root_at_hull(spots: Dictionary) -> void:
	if not ship.has_method("cell_pos") or ship.get("types") == null:
		return
	var n: int = ship.types.size()
	for k: String in spots:
		var want: Vector3 = spots[k][0]
		var out: Vector3 = spots[k][1]
		var best := INF
		for i in n:
			var c: Vector3 = ship.cell_pos(i)
			# Outermost on its side first, then near the corner.
			var d := absf(c.z - want.z) + absf(c.y) * 0.5 - c.dot(out) * 1.5 if out.x != 0.0 else absf(c.x) + absf(c.y) * 0.5 - c.dot(out) * 1.5
			if d < best:
				best = d
				_jets[k].position = c + out * Unit.CELL * 0.45


func _process(delta: float) -> void:
	if delta <= 0.0 or not is_instance_valid(ship):
		return
	if not ship.get("alive"):
		for k in _jets:
			_jets[k].emitting = false
		set_process(false)
		return
	var vel: Vector3 = ship.get("velocity")
	var b := ship.global_basis.orthonormalized()
	# A jump, a dock or a new life moves it at once: that is no manoeuvre.
	if ship.global_position.distance_to(_prev_at) > maxf(400.0, vel.length() * delta * 4.0):
		_prev_vel = vel
		_prev_basis = b
	_prev_at = ship.global_position
	var acc := b.inverse() * ((vel - _prev_vel) / delta)
	_prev_vel = vel
	# Yaw rate from the basis change (rad/s, + = turning left).
	var f0 := -_prev_basis.z
	var f1 := -b.z
	var yaw := atan2(f0.cross(f1).dot(b.y), f0.dot(f1)) / delta
	_prev_basis = b
	var k := clampf(delta * 8.0, 0.0, 1.0)
	_acc_s = _acc_s.lerp(acc, k)
	_yaw_s = lerpf(_yaw_s, yaw, k)
	var side := _acc_s.x       # + = pushed right -> jets fire left
	var brake := _acc_s.z      # + = pushed backward -> nose jets fire forward
	var turn := _yaw_s
	var A := 2.0               # m/s^2 before a strafe/brake shows
	var T := 0.12              # rad/s before a turn shows
	_jets.nl.emitting = side > A or turn < -T
	_jets.tl.emitting = side > A or turn > T
	_jets.nr.emitting = side < -A or turn > T
	_jets.tr.emitting = side < -A or turn < -T
	_jets.nf.emitting = brake > A


## One jet: two long thin sheets crossed, so it is a streak from every side, rooted at the hull.
static func _flame() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ax: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			st.set_uv(c)
			st.add_vertex(ax * (c.x - 0.5) * 0.45 + Vector3.UP * c.y * 2.6)
	return st.commit()

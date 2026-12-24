class_name GrinderArt
extends Node3D
## The grinders of one ship as you see them (Grinder): a flared mouth at the
## front of the part with two toothed rollers that turn towards each other over
## a red glow, so somebody in a suit knows from afar where not to go (vision).

const SPIN := 2.2          # rad/s when it idles
const FAST := 9.0          # with somebody on the hook, or just after a bite
const CLEAR := 1.15        # m further out for the outline: the true rollers reach into the room and lay over its gear wheels
const R := 0.55            # m, a roller without its teeth
const HEARD := 120.0       # m: from here in, somebody in a suit hears the rollers
const RED := Color(1.0, 0.13, 0.08)

var ship: Node3D
var _all := {}             # part -> {root, rollers, glow, lamp, speed, fast}
var _loops := {}           # part -> its rollers' sound
static var _roller: ArrayMesh
static var _halo: GradientTexture2D


static func add(on: Node3D) -> void:
	var a := GrinderArt.new()
	a.ship = on
	a.name = "GrinderArt"
	on.add_child(a)


## Something went in (Fx.GROUND): the rollers race and spit sparks.
static func bite(on: Node3D, part: int, fx: Node) -> void:
	var a := on.get_node_or_null("GrinderArt") as GrinderArt
	if a == null or not a._all.has(part):
		return
	a._all[part].fast = 1.6
	var at: Vector3 = on.global_transform * Grinder.mouth(on, part)
	ArtFx.sparks(fx, at, 60, 14.0, 0.9, -on.global_basis.z, 55.0)
	Sfx.play("grinder_jam", at, 0.0, 0.06, on)


func _ready() -> void:
	var dark := Art.body_material(Color(0.2, 0.21, 0.25))
	var steel := Art.body_material(Color(0.3, 0.31, 0.34))
	var paint := Art.body_material(Clarity.hull(ship.team))
	var red := StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.albedo_color = RED
	for i in ship.types.size():
		if ship.types[i] != "grinder":
			continue
		var root := Node3D.new()
		root.position = Grinder.mouth(ship, i)
		add_child(root)
		_box(root, Vector3(2.7, 2.7, 0.2), Vector3(0, 0, 0.9), red)   # what glows behind the rollers
		for side in [1.0, -1.0]:   # the four lips, flared outwards
			_box(root, Vector3(3.7, 0.22, 1.9), Vector3(0, 1.6 * side, 0.1), paint, Vector3(0.24 * side, 0, 0))
			_box(root, Vector3(0.22, 3.4, 1.9), Vector3(1.6 * side, 0, 0.1), dark, Vector3(0, -0.24 * side, 0))
		var rollers := []
		for side in [1.0, -1.0]:
			var m := MeshInstance3D.new()
			m.mesh = _toothed()
			m.material_override = steel
			m.position = Vector3(0, 0.72 * side, 0.0)
			root.add_child(m)
			rollers.append(m)
		var glow := MeshInstance3D.new()   # keeps the mouth red from a fighting distance
		var q := QuadMesh.new()
		q.size = Vector2.ONE * 5.0
		glow.mesh = q
		glow.position = Vector3(0, 0, -1.1)
		glow.rotation = Vector3(0, PI, 0)
		var gm := StandardMaterial3D.new()
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		gm.albedo_texture = _soft()
		gm.albedo_color = Color(RED, 0.45)
		glow.material_override = gm
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(glow)
		var lamp := OmniLight3D.new()
		lamp.light_color = RED
		lamp.light_energy = 1.3
		lamp.omni_range = 9.0
		lamp.position = Vector3(0, 0, -1.6)
		root.add_child(lamp)
		# From inside the opened ship: the hood's edges and the rollers as lines.
		var near := [Vector3(-1.35, -1.35, 0.9), Vector3(1.35, -1.35, 0.9), Vector3(1.35, 1.35, 0.9), Vector3(-1.35, 1.35, 0.9)]
		var far := near.map(func(q): return Vector3(q.x * 1.4, q.y * 1.4, -0.85))
		var hood := LineGhost.closed(near) + LineGhost.closed(far)
		for k in 4:
			hood.append([near[k], far[k]])
		LineGhost.node(root, LineGhost.mesh(hood, 0.045), LineGhost.STEEL).position.z = -CLEAR
		var turning := []
		for side in [1.0, -1.0]:
			var bars := []
			var teeth := []
			for k in 4:
				var rim := Vector3(0, R + 0.3, 0).rotated(Vector3.RIGHT, TAU * k / 4.0)
				bars.append([rim - Vector3(1.25, 0, 0), rim + Vector3(1.25, 0, 0)])
				for t in 6:   # its teeth, out only while it would grind you
					var foot := Vector3(-1.25 + 0.5 * t, rim.y, rim.z)
					teeth.append([foot, foot + rim.normalized() * 0.3 + Vector3(0.1, 0, 0)])
			var l := LineGhost.node(root, LineGhost.mesh(bars, 0.05), LineGhost.STEEL)
			l.set_meta("calm", l.mesh)
			l.set_meta("runs", LineGhost.mesh(bars + teeth, 0.09))
			l.position = Vector3(0, 0.72 * side, -CLEAR)
			turning.append(l)
		_all[i] = {"lines": turning, "root": root, "rollers": rollers, "glow": glow, "lamp": lamp, "red": red, "speed": 0.0, "turn": 0.0, "fast": 0.0}


func _process(delta: float) -> void:
	for i in _all:
		var a: Dictionary = _all[i]
		a.root.visible = ship.hp[i] > 0.0 and not ship.ghost[i]
		_sound(i, a)
		if not a.root.visible:
			continue
		var on := Grinder.runs(ship, i)
		a.glow.visible = on
		a.lamp.visible = on
		for l: MeshInstance3D in a.lines:   # red, thick and toothed while it would grind you
			l.mesh = l.get_meta("runs" if on else "calm")
			(l.material_override as StandardMaterial3D).albedo_color = LineGhost.RED if on else LineGhost.STEEL
		a.red.albedo_color = RED if on else RED.darkened(0.85)
		a.fast = maxf(0.0, a.fast - delta)
		var want := 0.0 if not on else (FAST if a.fast > 0.0 or Grinder.hooked(ship) != 0 else SPIN)
		a.speed = move_toward(a.speed, want, FAST * delta)
		a.turn = fposmod(a.turn + a.speed * delta, TAU)
		(a.rollers[0] as Node3D).rotation.x = -a.turn
		(a.rollers[1] as Node3D).rotation.x = a.turn
		for k in 2:
			(a.lines[k] as Node3D).rotation.x = (a.rollers[k] as Node3D).rotation.x


## The rollers, for whoever could be drawn into them: only people in a suit hear
## them, and the faster they turn the higher and the louder.
func _sound(i: int, a: Dictionary) -> void:
	var man: Array = ship.arena_node._eva_view.get(multiplayer.get_unique_id(), []) if ship.arena_node else []
	var near: bool = not man.is_empty() and (man[0] as Vector3).distance_to((a.root as Node3D).global_position) < HEARD
	var lp = _loops.get(i)
	if not near or not a.root.visible or a.speed < SPIN * 0.2:
		if lp != null:
			Sfx._fade_out(lp, 0.4)
			_loops.erase(i)
		return
	if lp == null:
		lp = Sfx.loop("grinder_loop", a.root)
		if lp == null:
			return
		_loops[i] = lp
	var fast := clampf((a.speed - SPIN) / (FAST - SPIN), 0.0, 1.0)
	lp.pitch_scale = lerpf(0.85, 1.25, fast)
	lp.volume_db = Sfx.level("grinder_loop") + lerpf(-4.0, 0.0, fast)


func _box(on: Node3D, size: Vector3, at: Vector3, mat: Material, turn := Vector3.ZERO) -> void:
	var b := BoxMesh.new()
	b.size = size
	var m := MeshInstance3D.new()
	m.mesh = b
	m.material_override = mat
	m.position = at
	m.rotation = turn
	on.add_child(m)


## A roller along x with rows of pointed teeth, one mesh.
static func _toothed() -> ArrayMesh:
	if _roller:
		return _roller
	var st := SurfaceTool.new()
	var core := CylinderMesh.new()
	core.top_radius = R
	core.bottom_radius = R
	core.height = 2.9
	core.radial_segments = 12
	core.rings = 1
	st.append_from(core, 0, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO))
	var tooth := CylinderMesh.new()
	tooth.top_radius = 0.03
	tooth.bottom_radius = 0.2
	tooth.height = 0.5
	tooth.radial_segments = 4
	tooth.rings = 1
	for row in 6:
		for k in 6:
			var turn := Basis(Vector3.RIGHT, TAU * (k + 0.5 * (row % 2)) / 6.0)
			st.append_from(tooth, 0, Transform3D(turn, Vector3(-1.2 + 0.48 * row, 0, 0) + turn.y * (R + 0.18)))
	_roller = st.commit()
	return _roller


static func _soft() -> GradientTexture2D:
	if _halo == null:
		_halo = GradientTexture2D.new()
		_halo.fill = GradientTexture2D.FILL_RADIAL
		_halo.fill_from = Vector2(0.5, 0.5)
		_halo.fill_to = Vector2(1.0, 0.5)
		_halo.gradient = Gradient.new()
		_halo.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
		_halo.gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	return _halo

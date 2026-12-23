class_name FlyerArt
extends RefCounted
## The drones that fly outside a ship (specs/drones-look-plan.md, passed by
## vision 23 Dec). The same round eye as the walkers, about four times a missile:
##   guard  a ball, four plates spread like an open hand: it stops things
##   fight  an arrow with broad swept wings and two long barrels: a small craft
## Without power the eye and the tail light go dark and the plates or wings fold
## back. Models: make_drones.py, real metres, -Z ahead.
##   var f := FlyerArt.figure(team, "guard")
##   FlyerArt.pose(f, works, direction it looks, its velocity, delta)

const TAIL := {"guard": 1.32, "fight": 2.13}
const FLAME := {"guard": 0.7, "fight": 2.0}     # m of steady light behind it at full speed
const SIZE := 1.3                               # so that wings and plates hold at 150 m beside a heavy missile
const FOLD := 1.0                               # s
const NEST := 0.17                              # share of its size while it lies in its bay (BayRack)
const GROW := 1.4                               # s from the hull to full size, and back

static var _flames := {}


static func figure(team: int, kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Flyer"
	var suit := StandardMaterial3D.new()
	suit.vertex_color_use_as_albedo = true
	suit.albedo_color = Color(0.62, 0.62, 0.62).lerp(Clarity.hull(team), 0.12)
	suit.roughness = 0.6
	suit.metallic = 0.25
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.04, 0.05)
	glass.roughness = 0.12
	glass.metallic = 0.5
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.055, 0.06)
	var mats := {"": suit, "__p": Art.body_material(Clarity.hull(team)), "__g": Art.glow_material(team), "__v": glass}
	var ink := CrewArt._ink(team)
	var meshes := WalkerArt._load(kind)
	var lights: Array[MeshInstance3D] = []
	var put := func(part: String, label: String, at: Vector3) -> Node3D:
		var node := Node3D.new()
		node.name = label
		node.position = at
		root.add_child(node)
		for suf in mats:
			if not meshes.has(part + suf):
				continue
			var mi := MeshInstance3D.new()
			mi.mesh = meshes[part + suf]
			mi.material_override = mats[suf]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(mi)
			if suf in ["", "__p"]:
				CrewArt._outline(mi, ink, 0.05)
			if suf == "__g":
				lights.append(mi)
		return node
	put.call("body", "Body", Vector3.ZERO)
	put.call("light", "Light", Vector3(0, 0, TAIL[kind]))
	if kind == "guard":
		put.call("eye", "Eye", Vector3(0, 0, -0.72))
		for k in 4:
			put.call("plate", "Plate%d" % k, Vector3(0, 0, 0.1))
		for sx in [-1.0, 1.0]:
			put.call("barrel", "BarrelL" if sx < 0 else "BarrelR", Vector3(sx * 0.62, 0, -0.45))
	else:
		put.call("eye", "Eye", Vector3(0, 0, -1.72))
		put.call("wing_r", "WingR", Vector3(0.25, 0, 0))
		put.call("wing_l", "WingL", Vector3(-0.25, 0, 0))
		for sx in [-1.0, 1.0]:
			put.call("barrel", "BarrelL" if sx < 0 else "BarrelR", Vector3(sx * 0.72, -0.16, -0.3))
	for sx in ([0.0] if kind == "guard" else [-0.55, 0.55]):
		var fl := MeshInstance3D.new()
		fl.name = "Flame%d" % int(sx * 10.0)
		fl.mesh = _flame(team)
		fl.position = Vector3(sx, 0, TAIL[kind])
		fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(fl)
		root.set_meta("flames", root.get_meta("flames", []) + [fl])
	root.set_meta("kind", kind)
	root.set_meta("lights", lights)
	root.set_meta("glow", mats["__g"])
	root.set_meta("dark", dark)
	root.set_meta("fold", 0.0)
	_spread(root, 0.0)
	root.scale = Vector3.ONE * SIZE
	return root


## A short steady cone of the team's light, 1 m long: no trail, that would be a missile's.
static func _flame(team: int) -> Mesh:
	if not _flames.has(team):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var c := CylinderMesh.new()
		c.top_radius = 0.24
		c.bottom_radius = 0.03
		c.height = 1.0
		c.radial_segments = 10
		st.append_from(c, 0, Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 0, 0.5)))
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Clarity.glow(team).lerp(Color.WHITE, 0.35)
		var mesh := st.commit()
		mesh.surface_set_material(0, m)
		_flames[team] = mesh
	return _flames[team]


## fold 0 = spread, 1 = laid back along the body.
static func _spread(fig: Node3D, fold: float) -> void:
	if fig.get_meta("kind") == "guard":
		for k in 4:
			fig.get_node("Plate%d" % k).basis = Basis(Vector3.BACK, PI / 4.0 + k * PI / 2.0) * Basis(Vector3.UP, -0.12 - 1.15 * fold)
	else:
		fig.get_node("WingR").basis = Basis(Vector3.BACK, 0.06) * Basis(Vector3.UP, -0.75 * fold)
		fig.get_node("WingL").basis = Basis(Vector3.BACK, -0.06) * Basis(Vector3.UP, 0.75 * fold)


## Leaving its bay: small and folded as it lay there; pose() then lets it grow.
static func launch(fig: Node3D) -> void:
	fig.set_meta("size", 0.0)
	fig.set_meta("fold", 1.0)
	_spread(fig, 1.0)
	fig.scale = Vector3.ONE * SIZE * NEST


## in_ = it goes back into its bay: it folds and shrinks again.
static func pose(fig: Node3D, works: bool, ahead: Vector3, way: Vector3, delta: float, in_ := false) -> void:
	var size := move_toward(float(fig.get_meta("size", 1.0)), 0.0 if in_ else 1.0, delta / GROW)
	fig.set_meta("size", size)
	# Out of the hull it grows first and then opens.
	var fold := move_toward(float(fig.get_meta("fold")), 0.0 if works and not in_ and size > 0.45 else 1.0, delta / FOLD)
	if fold != fig.get_meta("fold"):
		fig.set_meta("fold", fold)
		_spread(fig, smoothstep(0.0, 1.0, fold))
	if works != fig.get_meta("lit", true):
		fig.set_meta("lit", works)
		for mi: MeshInstance3D in fig.get_meta("lights"):
			mi.material_override = fig.get_meta("glow" if works else "dark")
	var kind: String = fig.get_meta("kind")
	for fl: MeshInstance3D in fig.get_meta("flames"):
		fl.visible = works
		fl.scale.z = FLAME[kind] * lerpf(0.35, 1.0, clampf(way.length() / 45.0, 0.0, 1.0))
	if works and ahead.length() > 1.0:
		var to := Basis.looking_at(ahead, Vector3.UP if absf(ahead.normalized().y) < 0.95 else Vector3.BACK)
		var was := fig.basis.orthonormalized()
		fig.basis = was.slerp(to, 1.0 - exp(-5.0 * delta))
	fig.basis = fig.basis.orthonormalized().scaled(Vector3.ONE * SIZE * lerpf(NEST, 1.0, smoothstep(0.0, 1.0, size)))


## Shot down: it falls into its pieces, dark, no fire (that would read as a
## ship's damage). They drift on for 3 s and shrink away.
static func fall_apart(fig: Node3D, way: Vector3) -> void:
	for mi: MeshInstance3D in fig.get_meta("lights"):
		mi.material_override = fig.get_meta("dark")
	for fl: MeshInstance3D in fig.get_meta("flames"):
		fl.visible = false
	var at := fig.global_transform
	fig.top_level = true
	fig.global_transform = at
	var n := 0
	for part: Node3D in fig.get_children():
		n += 1
		var rnd := fmod(n * 0.618, 1.0)
		var out := part.position + part.basis.x * 0.8
		out = (out.normalized() if out.length() > 0.2 else Vector3.UP) + Vector3(rnd - 0.5, fmod(rnd * 7.0, 1.0) - 0.5, 0) * 0.8
		var tw := fig.create_tween().set_parallel()
		tw.tween_property(part, "position", part.position + out * (3.0 + 3.0 * rnd), 3.0).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(part, "rotation", part.rotation + Vector3(1.5, 2.0, 1.0) * (rnd + 0.4), 3.0)
		tw.tween_property(part, "scale", Vector3.ONE * 0.01, 0.6).set_delay(2.5)
	var end := fig.create_tween()
	end.tween_property(fig, "global_position", at.origin + way * 3.1, 3.1)
	end.tween_callback(fig.queue_free)

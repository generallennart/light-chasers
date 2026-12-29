class_name VaultLid
extends Node3D
## The shutters over an Outpost's vault (specs/vault-shutters-plan.md, passed by vision
## 29 Dec). Open: two frames stand up beside the court over the vault, one sees through
## them, and a pale cool light stands between. Shut, while an enemy frigate is near
## (BattleStations): the frames lie down to a low roof, their slats turn flat, and three
## pale bars lock across it, the sign the target window has (VaultWords.bars).
## Told by outline, in grey too. The light says nothing about the Core: it burns in
## every vault that is whole.
## The frames cover nothing, because no shot and no ship is stopped by them (vision:
## what looks solid is solid). A hit on the shut vault is seen on the lid (on_lid).

const WIDE := 5.0        # m from the middle to a hinge: the inner edge of the cargo roofs
const FROM := -3.0       # m along the base, from the vault's middle
const TO := 5.0
const HIGH := 3.1        # m over the vault's middle: just over the rooms beside it
const STAND := 1.75      # rad a frame turns up: a little past upright
const LIE := 0.28        # rad it keeps when shut: a low roof
const RIM := 0.6         # m. Heavy steel with slats, never a thin white frame: that means "click here"
const SLATS := 5
const BARS := [-2.4, 1.0, 4.4]   # m along the base
const BAR_WIDE := 1.5
const FALL := 1.6        # s for the frames, the bars follow
const LOCK := 0.7        # s for the bars
const POLL := 0.25
## The shut lid as one box, metres in the base's own space from the vault's middle
## (its ridge stands 0.4 m out, its eaves lie 1 m lower): what a shot bursts on.
const BOX := AABB(Vector3(-5.7, 2.4, -3.15), Vector3(11.4, 2.4, 8.3))
const COOL := Color(0.86, 0.90, 1.0)

static var _dark: StandardMaterial3D
static var _pale: StandardMaterial3D
static var _steel: StandardMaterial3D

var ship: Node
var part := -1
var shut := 0.0          # 0 the frames stand .. 1 they lie, .. 2 the bars are across
var _wants := false
var _whole := true
var _frames: Array[Node3D] = []
var _slats: Array[MultiMesh] = []
var _bars: MeshInstance3D
var _light: MeshInstance3D
var _t := 0.0


static func make(s: Node) -> VaultLid:
	var v := VaultLid.new()
	v.name = "VaultLid"
	v.ship = s
	v.part = s.types.find("vault")
	return v


func _ready() -> void:
	position = ship.cell_pos(part)
	if _dark == null:
		_dark = StandardMaterial3D.new()
		_dark.albedo_color = Color(0.3, 0.31, 0.33)
		_dark.roughness = 0.6
		_dark.metallic = 0.3
		Art.weather(_dark)
		_steel = _dark.duplicate()
		_steel.albedo_color = Color(0.6, 0.61, 0.64)
		_steel.emission_enabled = true
		_steel.emission = Color(0.5, 0.52, 0.58)
		_steel.emission_energy_multiplier = 0.45
		_pale = StandardMaterial3D.new()
		_pale.albedo_color = Color(0.86, 0.87, 0.9)
		_pale.roughness = 0.5
		Art.weather(_pale)
		_pale.emission_enabled = true   # read on the night side too
		_pale.emission = Color(0.8, 0.82, 0.86)
		_pale.emission_energy_multiplier = 0.4
	var rim := _rim()
	for side: float in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.position = Vector3(side * WIDE, HIGH, 0)
		hinge.scale.x = -side      # both are built reaching out along +x
		add_child(hinge)
		var turn := Node3D.new()
		hinge.add_child(turn)
		var r := MeshInstance3D.new()
		r.mesh = rim
		r.material_override = _steel
		turn.add_child(r)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var slat := BoxMesh.new()
		slat.size = Vector3((WIDE - RIM) / SLATS, 0.22, TO - FROM - RIM)
		mm.mesh = slat
		mm.instance_count = SLATS
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = _dark
		turn.add_child(mi)
		_frames.append(turn)
		_slats.append(mm)
	_bars = MeshInstance3D.new()
	_bars.mesh = _bar_mesh()
	_bars.material_override = _pale
	_bars.position.y = HIGH
	add_child(_bars)
	_light = MeshInstance3D.new()
	_light.mesh = _shaft()
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/vault_light.gdshader")
	m.set_shader_parameter("tint", COOL)
	_light.material_override = m
	_light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_light)
	_wants = BattleStations.on(ship, ship.arena_node)
	shut = 2.0 if _wants else 0.0
	_place()


static func _boxes(list: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e: Array in list:
		var b := BoxMesh.new()
		b.size = e[0]
		st.append_from(b, 0, Transform3D(Basis(), e[1]))
	return st.commit()


## Four beams, reaching from the hinge out along +x.
static func _rim() -> ArrayMesh:
	var long := TO - FROM
	var mid := (FROM + TO) * 0.5
	var out := []
	for end: float in [-1.0, 1.0]:
		out.append([Vector3(WIDE, RIM, RIM), Vector3(WIDE * 0.5, 0, mid + end * (long - RIM) * 0.5)])
	for x: float in [RIM * 0.5, WIDE - RIM * 0.5]:
		out.append([Vector3(RIM, RIM, long), Vector3(x, 0, mid)])
	return _boxes(out)


## Three bars that follow the low roof and grip over its edges, solid down to the
## rooms: seen from the front the first one is a pale gable.
static func _bar_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := RIM * 0.5 + 0.35
	var out := WIDE + 0.7
	var ridge := WIDE * tan(LIE) + top
	var ring := [Vector2(-out, -0.7), Vector2(-out, top), Vector2(0, ridge), Vector2(out, top), Vector2(out, -0.7)]
	var face := func(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		var p := [a, b, c] if (b - a).cross(c - a).dot(n) < 0.0 else [a, c, b]   # clockwise from outside
		for q: Vector3 in p:
			st.set_normal(n)
			st.add_vertex(q)
	for z: float in BARS:
		for e: float in [-1.0, 1.0]:
			var at := z + e * BAR_WIDE * 0.5
			for k in [1, 2, 3]:
				face.call(Vector3(ring[0].x, ring[0].y, at), Vector3(ring[k].x, ring[k].y, at), Vector3(ring[k + 1].x, ring[k + 1].y, at), Vector3(0, 0, e))
		for k in 4:
			var a: Vector2 = ring[k]
			var b: Vector2 = ring[k + 1]
			var n := Vector3(-(b.y - a.y), b.x - a.x, 0).normalized()
			var z0 := z - BAR_WIDE * 0.5
			var z1 := z + BAR_WIDE * 0.5
			face.call(Vector3(a.x, a.y, z0), Vector3(b.x, b.y, z0), Vector3(b.x, b.y, z1), n)
			face.call(Vector3(a.x, a.y, z0), Vector3(b.x, b.y, z1), Vector3(a.x, a.y, z1), n)
	return st.commit()


## The light that stands in the court: a soft round shaft, UV.y runs up it.
static func _shaft() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 16
	for k in seg:
		var a := Vector3(cos(TAU * k / seg), 0, sin(TAU * k / seg))
		var b := Vector3(cos(TAU * (k + 1) / seg), 0, sin(TAU * (k + 1) / seg))
		for q: Array in [[a, 0.0], [b, 0.0], [b, 1.0], [a, 0.0], [b, 1.0], [a, 1.0]]:
			st.set_uv(Vector2(0, q[1]))
			st.set_normal(q[0])
			st.add_vertex(q[0] * lerpf(2.6, 3.9, q[1]) + Vector3(0, 1.1 + 7.4 * float(q[1]), 1.0))
	return st.commit()


## Where a hit on the vault from above is seen while the lid is shut: on the lid.
static func on_lid(s: Node, i: int, pos: Vector3) -> Vector3:
	if s == null or i < 0 or i >= s.types.size() or s.types[i] != "vault" or not s._win:
		return pos
	var lid: VaultLid = s._win.get_node_or_null("VaultLid")
	if lid == null or lid.shut < 1.0:
		return pos
	var at := lid.to_local(pos)
	if at.y < 0.0:   # from below, through the hull
		return pos
	at.x = clampf(at.x, -WIDE, WIDE)
	return lid.to_global(Vector3(at.x, HIGH + RIM + (WIDE - absf(at.x)) * tan(LIE), clampf(at.z, FROM, TO)))


func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = POLL
		_wants = BattleStations.on(ship, ship.arena_node)
		var whole: bool = ship.hp[part] > 0.0
		if whole != _whole:
			_whole = whole
			_place()
	var to := 2.0 if _wants and _whole else 0.0
	if shut != to:
		shut = move_toward(shut, to, delta / (LOCK if shut > 1.0 or shut == 1.0 and to > 1.0 else FALL))
		_place()


func _place() -> void:
	var down := pow(minf(shut, 1.0), 2.0)   # they land with speed: the clank (VaultSound.LANDS = FALL)
	var wide := (WIDE - RIM * 2.0) / SLATS
	for k in 2:
		_frames[k].rotation.z = lerpf(STAND, LIE, down)
		for q in SLATS:   # stacked at the hinge while the frame stands: it plainly covers nothing
			var x := lerpf(RIM * 0.5 + 0.26 * q, RIM + (q + 0.5) * wide, down)
			_slats[k].set_instance_transform(q, Transform3D(Basis(Vector3.BACK, PI * 0.5 * (1.0 - down)), Vector3(x, 0, (FROM + TO) * 0.5)))
	_bars.visible = shut > 1.0
	_bars.scale.y = clampf(shut - 1.0, 0.01, 1.0)
	var lit := (1.0 - down) if _whole else 0.0
	_light.visible = lit > 0.0
	(_light.material_override as ShaderMaterial).set_shader_parameter("lit", lit)

class_name VaultLid
extends Node3D
## The shutters over an Outpost's vault (specs/vault-shutters-plan.md). Open: two
## leaves stand up beside the court over the vault, and light comes out between them.
## Shut, while an enemy frigate is near (BattleStations): the leaves lie flat, dark, and
## three pale bars lie across them, the sign the target window has (VaultWords.bars).
## Told by outline and by form, in grey too. The light says nothing about the Core: it
## burns in every vault that is whole.
## Only looks: a hit is the vault's own, whatever lies over it.

const WIDE := 5.0        # m from the middle to a hinge: the inner edge of the cargo roofs
const FROM := -3.0       # m along the base, from the vault's middle
const TO := 5.0
const HIGH := 3.1        # m over the vault's middle: just over the rooms beside it
const STAND := 1.75      # rad a leaf turns up: a little past upright
const THICK := 0.35
const BARS := [-1.7, 1.0, 3.7]   # m along the base
const BAR := Vector3(8.6, 0.55, 1.35)
const FALL := 1.6        # s for the leaves, the bars follow
const LOCK := 0.7        # s for the bars
const POLL := 0.25

static var _dark: StandardMaterial3D
static var _pale: StandardMaterial3D

var ship: Node
var part := -1
var shut := 0.0          # 0 the leaves stand .. 1 they lie, .. 2 the bars are across
var _wants := false
var _whole := true
var _leaves: Array[Node3D] = []
var _bars: MeshInstance3D
var _glow: MeshInstance3D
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
		_dark.albedo_color = Color(0.17, 0.175, 0.19)
		_dark.roughness = 0.6
		_dark.metallic = 0.3
		_pale = StandardMaterial3D.new()
		_pale.albedo_color = Color(0.86, 0.87, 0.9)
		_pale.roughness = 0.5
		_pale.emission_enabled = true   # read on the night side too
		_pale.emission = Color(0.8, 0.82, 0.86)
		_pale.emission_energy_multiplier = 0.22
	for side: float in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.position = Vector3(side * WIDE, HIGH, 0)
		add_child(hinge)
		var leaf := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(WIDE, THICK, TO - FROM)
		leaf.mesh = box
		leaf.material_override = _dark
		leaf.position = Vector3(-side * WIDE * 0.5, 0, (FROM + TO) * 0.5)
		hinge.add_child(leaf)
		_leaves.append(hinge)
	_bars = MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bar := BoxMesh.new()
	bar.size = BAR
	for z: float in BARS:
		st.append_from(bar, 0, Transform3D(Basis(), Vector3(0, 0, z)))
	_bars.mesh = st.commit()
	_bars.material_override = _pale
	_bars.position.y = HIGH + THICK * 0.5 + BAR.y * 0.5
	add_child(_bars)
	_glow = MeshInstance3D.new()
	_glow.mesh = _light()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glow.material_override = m
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glow)
	_wants = BattleStations.on(ship, ship.arena_node)
	shut = 2.0 if _wants else 0.0
	_place()


## The light: the vault's lit roof, and its shine on the inner side of both leaves,
## strongest at the bottom.
func _light() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := Color(0.93, 0.93, 1.0)
	var quad := func(a: Vector3, b: Vector3, up: Vector3, low: float, top: float) -> void:
		var p := [a, b, b + up, a + up]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(c, low if k < 2 else top))
			st.add_vertex(p[k])
	quad.call(Vector3(-1.6, 1.06, -1.6), Vector3(1.6, 1.06, -1.6), Vector3(0, 0, 3.2), 1.0, 1.0)
	for side: float in [-1.0, 1.0]:
		var out := Vector3(-side * cos(STAND), sin(STAND), 0) * WIDE
		var off := Vector3(-side * (THICK * 0.5 + 0.03), 0, 0)
		quad.call(Vector3(side * WIDE, HIGH, FROM + 0.3) + off, Vector3(side * WIDE, HIGH, TO - 0.3) + off, out, 0.95, 0.25)
	return st.commit()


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
	var down := smoothstep(0.0, 1.0, minf(shut, 1.0))
	for k in 2:
		_leaves[k].rotation.z = (-1.0 if k == 1 else 1.0) * STAND * (1.0 - down)
	_bars.visible = shut > 1.0
	_bars.scale.x = clampf(shut - 1.0, 0.01, 1.0)
	_glow.visible = _whole and shut < 0.02

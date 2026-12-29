class_name WindowSlots
extends Node3D
## Outside look of a room's window (rooms-alive viewports, crew owns which
## windows exist: ShipInterior.window_faces / window_version). A slim slot set
## into the hull side's team band: dark lip, recessed glass, a pale warm
## STEADY glow when the room has power (never orange, never flickering: it
## must not read as fire or damage), dark glass without. Power reads by
## brightness only. The glow fades out with distance so a ship at 300 m is
## not found by its windows. One batched mesh per ship (lip + recess) and one
## for the glass; rebuilt only when window_version changes.

const LEN := 1.1          # m, matches the inside pane
const LIP := 0.05         # m, dark frame width
const DEPTH := 0.045      # m, the lip stands this far proud of the glass (reads as an inset slot)
const POLL := 0.5         # s between window_version checks

var ship: Node
var force_power := -1   # dev stills: 0 / 1 overrides the room's power
var _ver := -1
var _t := 0.0
var _frame: MeshInstance3D
var _glass: MeshInstance3D

static var _frame_mat: StandardMaterial3D
static var _glass_mat: ShaderMaterial
static var _base_mat: ShaderMaterial   # a base's: lit from further off, it hides nowhere


static func make(s: Node) -> WindowSlots:
	var w := WindowSlots.new()
	w.name = "WindowSlots"
	w.ship = s
	return w


func _ready() -> void:
	if _frame_mat == null:
		_frame_mat = StandardMaterial3D.new()
		_frame_mat.albedo_color = Color(0.08, 0.085, 0.1)
		_frame_mat.roughness = 0.6
		_frame_mat.metallic = 0.3
		_glass_mat = ShaderMaterial.new()
		_glass_mat.shader = preload("res://assets/shaders/window_glass.gdshader")
		_base_mat = _glass_mat.duplicate()
		_base_mat.set_shader_parameter("glow_near", 200.0)
		_base_mat.set_shader_parameter("glow_far", 500.0)
	_frame = MeshInstance3D.new()
	_frame.material_override = _frame_mat
	_frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_frame)
	_glass = MeshInstance3D.new()
	_glass.material_override = _base_mat if Outpost.is_base(ship) else _glass_mat
	_glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glass)
	_t = randf() * POLL


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or ship == null or not is_instance_valid(ship):
		return
	_t = POLL
	var v := ShipInterior.window_version(ship)
	if v != _ver:
		_ver = v
		rebuild()


func rebuild() -> void:
	var cell: float = ShipInterior.TILE
	var h: float = ShipInterior.WINDOW_H
	var fr := SurfaceTool.new()
	fr.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gl := SurfaceTool.new()
	gl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for w in ShipInterior.window_faces(ship):
		var c: Vector3i = w[0]
		var idx: int = ship.cell_owner.get(c, -1) if "cell_owner" in ship else -1
		if idx >= 0 and ship.has_method("part_gone") and ship.part_gone(idx):
			continue   # the hull cell is gone: no window hanging in space
		var n := Vector3(HullSkin.DIRS[int(w[1])])
		var along := n.cross(Vector3.UP).normalized()
		# panel surface of a side face (HullSkin: face at 0.5, panel 0.025 in)
		var face := Vector3(c) * cell + n * cell * 0.475 + Vector3.UP * cell * ShipInterior.WINDOW_EYE
		var hl := LEN * 0.5
		var hh := h * 0.5
		# The hull panel cannot be cut, so the glass lies just on it and a
		# raised dark frame around it makes the inset.
		var glass_c := face + n * 0.006
		# glass, vertex colour r = powered
		var on: bool = bool(w[2]) if force_power < 0 else force_power == 1
		var col := Color(1.0 if on else 0.0, 0, 0)
		_quad(gl, glass_c, along * hl, Vector3.UP * hh, n, col)
		# inner walls of the frame (dark), glass up to the lip face
		for side in [[along, Vector3.UP, hl, hh], [Vector3.UP, along, hh, hl]]:
			for sg in [-1.0, 1.0]:
				var a: Vector3 = side[0]
				var b: Vector3 = side[1]
				var mid: Vector3 = glass_c + n * DEPTH * 0.5 + b * sg * float(side[3])
				_quad(fr, mid, a * float(side[2]), n * DEPTH * 0.5, -b * sg, Color.WHITE)
				var mo: Vector3 = glass_c + n * DEPTH * 0.5 + b * sg * (float(side[3]) + LIP)
				_quad(fr, mo, a * (float(side[2]) + LIP), n * DEPTH * 0.5, b * sg, Color.WHITE)
		# dark lip face
		var lip_c := glass_c + n * DEPTH
		for sg in [-1.0, 1.0]:
			_quad(fr, lip_c + Vector3.UP * sg * (hh + LIP * 0.5), along * (hl + LIP), Vector3.UP * LIP * 0.5, n, Color.WHITE)
			_quad(fr, lip_c + along * sg * (hl + LIP * 0.5), along * LIP * 0.5, Vector3.UP * hh, n, Color.WHITE)
		any = true
	_frame.mesh = fr.commit() if any else null
	_glass.mesh = gl.commit() if any else null


static func _quad(st: SurfaceTool, c: Vector3, hu: Vector3, hv: Vector3, n: Vector3, col: Color) -> void:
	var p := [c - hu - hv, c + hu - hv, c + hu + hv, c - hu + hv]
	# wind so the face looks along n
	var flip := (hu.cross(hv)).dot(n) < 0.0
	var order := [0, 2, 1, 0, 3, 2] if not flip else [0, 1, 2, 0, 2, 3]
	var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for k in order:
		st.set_normal(n)
		st.set_color(col)
		st.set_uv(uvs[k])
		st.add_vertex(p[k])

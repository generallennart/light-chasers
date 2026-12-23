class_name RespawnBed
extends Node3D
## The medbay as the ship's respawn station (respawn stations; the rules are
## crew's Respawn). Built by RoomArt on the medbay's first bed. An arch travels
## feet to head at the pace of the real timer, the body is solid behind it and
## faint ahead of it. On the floor beside the bed a slim frame marks where they
## get off (WAKE); in it lies one small lit figure per person still waiting,
## the next one at the foot end. Floor, not wall: a wall behind the bed is out
## of sight on the camera's side of the room. Broken: the arch hangs, all dark.

const REACH := 0.80        # m, the arch's way to each side of the middle
const TILT := 0.32
const MARKS := 5
const STEP := 0.31         # m between waiting figures
const WAKE := Vector3(0, 0, 1.08)   # in the bed's own frame
const WHITE := Color(0.90, 0.96, 1.0)

static var DEV_STATE := _dev_state()

## The waiting figures' row, 5 STEP wide. RoomArt moves it in narrow rooms:
## always upright on the screen's floor (head to the bow) and off the symbol.
var line: Node3D
var _arch: Node3D
var _body: MeshInstance3D
var _marks: Array[Node3D] = []
var _mats: Array[ShaderMaterial] = []
var _lamps: Array = []
var _p := -1.0
var _want := -1.0
var _working := true
var _power := 1.0
var _frame_mat: StandardMaterial3D


static func _dev_state() -> PackedStringArray:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--respawn="):
			return a.trim_prefix("--respawn=").split(",")
	return PackedStringArray()


## From the ship's respawn_state(): only the medbay that takes people shows
## them; the head of the line lies on the bed, the rest are the floor figures.
func follow(st: Dictionary, part: int, hp_frac: float, online: bool) -> void:
	var mine: bool = int(st.part) == part
	var forming: bool = mine and float(st.left) >= 0.0
	_power = 1.0 if online else 0.0
	show_state(hp_frac > 0.0, float(st.progress) if forming else -1.0,
		maxi(0, int(st.waiting) - (1 if forming else 0)) if mine else 0)


static func make(paint: Color) -> RespawnBed:
	var r := RespawnBed.new()
	r.name = "RespawnBed"
	var bed := RoomModels.make("respawn_bed", paint, WHITE)
	r.add_child(bed)
	r._arch = RoomModels.make("respawn_arch", paint, WHITE)
	r.add_child(r._arch)
	r._lamps = [bed, r._arch]
	for suf in ["__s", ""]:
		var mi := MeshInstance3D.new()
		mi.mesh = RoomModels._load("respawn_body").get(suf)
		var m := ShaderMaterial.new()
		m.shader = preload("res://assets/shaders/respawn_bed.gdshader")
		m.set_shader_parameter("body", suf == "")
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The trough leans toward the room, so the play camera sees the body.
		mi.rotation.x = TILT
		mi.position = Vector3(0, 0.60, 0) - Basis(Vector3.RIGHT, TILT) * Vector3(0, 0.515, 0)
		r.add_child(mi)
		r._mats.append(m)
		if suf == "":
			r._body = mi
	r._frame_mat = StandardMaterial3D.new()
	r._frame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for q: Array in [[Vector3(0, 0, 1.46), Vector3(1.76, 0.02, 0.05)], [Vector3(-0.855, 0, 1.12), Vector3(0.05, 0.02, 0.66)], [Vector3(0.855, 0, 1.12), Vector3(0.05, 0.02, 0.66)]]:
		_slab(r, q[0] + Vector3(0, 0.012, 0), q[1], r._frame_mat)
	var plate := StandardMaterial3D.new()
	plate.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plate.albedo_color = Color(0.075, 0.085, 0.10)
	r.line = Node3D.new()
	r.line.position = Vector3(0, 0, 0.76)
	r.add_child(r.line)
	for k in MARKS:
		var n := Node3D.new()
		n.position = Vector3(((MARKS - 1) * 0.5 - k) * STEP, 0.045, 0)   # over the painted room symbol
		r.line.add_child(n)
		_slab(n, Vector3(0, 0.01, 0), Vector3(STEP + 0.005, 0.02, 0.56), plate)
		var q := RoomModels.make("queue_mark", paint, WHITE)
		q.position.y = 0.022
		n.add_child(q)
		n.visible = false
		r._marks.append(n)
	r.show_state(true, -1.0, 0, true)
	return r


## working: the medbay is not broken. progress 0..1 of the person forming, -1 =
## nobody. waiting: people in line behind them.
func show_state(working: bool, progress: float, waiting: int, snap := false) -> void:
	_want = progress if working else -1.0
	# A new person starts at the feet again; between updates it glides.
	if snap or _want < 0.0 or _p < 0.0 or _want < _p - 0.05:
		_p = _want
	for k in _marks.size():
		_marks[k].visible = working and k < waiting
	if working:
		_arch.rotation = Vector3.ZERO
		_arch.position.y = 0.0
	else:
		# fallen off its track: one leg on the bed, leaning over the side
		_arch.position = Vector3(0.25, -0.22, 0.10)
		_arch.rotation = Vector3(0.30, 0.45, -0.30)
	_working = working
	power(_power)
	_apply()


static func _slab(to: Node3D, at: Vector3, size: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(mi)


## The room's light level (no energy = 0): crew's set_working passes it on.
func power(p: float) -> void:
	_power = p
	var q := p if _working else 0.0
	# At rest the bed is calm; the lamps go full only while someone forms.
	RoomModels.set_power(_lamps[0], q * (0.9 if _want >= 0.0 else 0.4))
	RoomModels.set_power(_lamps[1], q * (0.9 if _want >= 0.0 else 0.4))
	_mats[0].set_shader_parameter("power", q)
	_frame_mat.albedo_color = Color(0.16, 0.17, 0.19).lerp(Color(0.80, 0.87, 0.92), q)


func _process(dt: float) -> void:
	if _want >= 0.0 and _p != _want:
		_p = move_toward(_p, _want, maxf(absf(_want - _p) * 3.0, 0.01) * dt)
		_apply()


func _apply() -> void:
	var on := _p >= 0.0
	var x := lerpf(REACH, -REACH, clampf(_p, 0.0, 1.0)) if on else REACH
	_body.visible = on
	if _arch.rotation == Vector3.ZERO:
		_arch.position.x = x
	for m in _mats:
		m.set_shader_parameter("forming", on)
		m.set_shader_parameter("cut", x)

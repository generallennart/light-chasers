class_name SawArt
extends Node3D
## The saw arms of one ship as you see them (Saws): an arm out of the front of
## the part and a toothed disc at its end. It turns while the ship says so,
## throws sparks where it cuts and grinds, louder aboard the ship it is in.

const R := 1.5             # m, the disc
const SPIN := 22.0         # rad/s
const WIND_UP := 0.35      # s to full speed

var ship: Node3D
var _arms := {}            # part -> {arm, disc, speed}
var _loop: AudioStreamPlayer3D
var _spark := 0.0


static func add(on: Node3D) -> void:
	var a := SawArt.new()
	a.ship = on
	a.name = "SawArt"
	on.add_child(a)


func _ready() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.62, 0.65, 0.7)
	steel.metallic = 0.8
	steel.roughness = 0.35
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.22, 0.24, 0.28)
	dark.metallic = 0.5
	dark.roughness = 0.6
	var warn := StandardMaterial3D.new()
	warn.albedo_color = Color(0.9, 0.62, 0.1)
	warn.roughness = 0.6
	for i in ship.types.size():
		if ship.types[i] != "saw":
			continue
		var arm := Node3D.new()
		arm.position = Saws.disc(ship, i)
		add_child(arm)
		var long: float = Saws.REACH * ship.CELL
		for x in [-0.38, 0.38]:   # a fork, the disc between its two arms
			_box(arm, Vector3(0.16, 0.3, long - 0.4), Vector3(x, 0, long * 0.5 - 0.1), dark)
		_box(arm, Vector3(1.0, 0.55, 0.7), Vector3(0, 0, long - ship.CELL * 0.45), warn)
		var disc := Node3D.new()
		arm.add_child(disc)
		var plate := CylinderMesh.new()
		plate.top_radius = R * 0.86
		plate.bottom_radius = R * 0.86
		plate.height = 0.14
		plate.radial_segments = 28
		var p := _mesh(disc, plate, steel)
		p.rotation.z = PI * 0.5
		var hub := CylinderMesh.new()
		hub.top_radius = 0.32
		hub.bottom_radius = 0.32
		hub.height = 0.9
		hub.radial_segments = 12
		_mesh(disc, hub, warn).rotation.z = PI * 0.5
		for t in 14:
			var a := TAU * t / 14.0
			var tooth := _box(disc, Vector3(0.12, 0.42, 0.36), Vector3(0, cos(a), sin(a)) * R * 0.92, steel)
			tooth.rotation.x = a + 0.5
		_arms[i] = {"arm": arm, "disc": disc, "speed": 0.0}


func _mesh(on: Node3D, m: Mesh, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	on.add_child(n)
	return n


func _box(on: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var n := _mesh(on, b, mat)
	n.position = at
	return n


func _process(delta: float) -> void:
	var cuts := false
	var turning := {}
	for n in range(0, ship.saws.size(), 3):
		turning[ship.saws[n]] = ship.saws[n + 1] != 0
	_spark -= delta
	for i in _arms:
		var a: Dictionary = _arms[i]
		a.arm.visible = ship.hp[i] > 0.0 and not ship.ghost[i]
		a.speed = move_toward(a.speed, SPIN if turning.has(i) else 0.0, SPIN * delta / WIND_UP)
		(a.disc as Node3D).rotation.x -= a.speed * delta
		if turning.get(i, false):
			cuts = true
			if _spark <= 0.0:
				var tip: Vector3 = (a.arm as Node3D).global_position - ship.global_basis.z * R * 0.6
				ArtFx.sparks(ship.get_parent(), tip, 7, 16.0, 0.5, ship.global_basis.y, 55.0, 0.8)
	if _spark <= 0.0:
		_spark = 0.06
	if cuts and _loop == null:
		_loop = Sfx.loop("door_pry_loop", self, 6.0)
		if _loop:
			_loop.pitch_scale = 1.7
	elif not cuts and _loop != null:
		_loop.queue_free()
		_loop = null

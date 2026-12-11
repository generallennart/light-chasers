extends Node3D
## Per-ship visuals for workstream D systems, drawn on every peer from synced
## ship state: tractor tether, beam array beam, jump charge ring (a tell the
## enemy sees too) and hacking probes stuck to the hull.

var ship: Node
var _tether: MeshInstance3D
var _hook_line: MeshInstance3D
var _hook_claw: MeshInstance3D
var _array: MeshInstance3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _probes: Dictionary = {}   # type -> Node3D
var _arena: Node


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_arena = ship.get_parent().get_parent() if ship.get_parent() else null
	# Grapple line: a thin amber cable, a claw where it bites (art may restyle).
	_hook_line = ShipSystems._beam_mesh(Color("ffb74d"), 0.1)
	_hook_line.top_level = true
	_hook_line.visible = false
	add_child(_hook_line)
	_hook_claw = MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.55
	cone.height = 1.2
	cone.radial_segments = 4
	_hook_claw.mesh = cone
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.albedo_color = Color("ffe0b2")
	_hook_claw.material_override = cm
	_hook_claw.top_level = true
	_hook_claw.visible = false
	add_child(_hook_claw)
	_tether = ShipSystems._beam_mesh(Color("80deea"), 0.18)
	_tether.top_level = true
	_tether.visible = false
	add_child(_tether)
	_array = ShipSystems._beam_mesh(Color("ffe082"), 0.4)
	_array.top_level = true
	_array.visible = false
	add_child(_array)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = ship.radius + 1.5
	tm.outer_radius = ship.radius + 2.6
	tm.rings = 48
	_ring.mesh = tm
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(0.85, 0.8, 1.0, 0.0)
	_ring.material_override = _ring_mat
	_ring.visible = false
	add_child(_ring)


func _process(_delta: float) -> void:
	if ship == null or _arena == null:
		return
	var alive: bool = ship.alive
	# Tractor: a pale cyan tether, pulsing toward the side it pulls.
	var end = ShipSystems.tractor_end_pos(ship, _arena) if alive and ship.tractor_on != "" else null
	if end != null and ship.tractor_mod >= 0:
		var from: Vector3 = ship.global_transform * ship.cell_pos(ship.tractor_mod)
		ShipSystems.place_beam(_tether, from, end)
		var k := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 120.0)
		_tether.material_override.emission_energy_multiplier = 1.5 + 2.0 * k
	else:
		_tether.visible = false
	# Hook: the cable glows brighter while taut (holding), dim while slack.
	var he: Array = ShipSystems.hook_ends(ship, _arena) if alive and ship.hook_on != "" else []
	if not he.is_empty():
		ShipSystems.place_beam(_hook_line, he[0], he[1])
		var taut: bool = he[0].distance_to(he[1]) >= ship.hook_len * 0.97 and ship.hook_len > 0.0
		_hook_line.material_override.emission_energy_multiplier = 5.0 if taut else 1.5
		var dir: Vector3 = (he[1] - he[0]).normalized()
		_hook_claw.visible = true
		var x := dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
		_hook_claw.global_transform = Transform3D(Basis(x, dir, x.cross(dir)), he[1] - dir * 0.6)
	else:
		_hook_line.visible = false
		_hook_claw.visible = false
	# Beam array: thick, steady, in the shooter's relation colour.
	if alive and ship.array_on and ship.array_mod >= 0 and ship.array_mod < ship.cells.size():
		var from2: Vector3 = ship.global_transform * ship.cell_pos(ship.array_mod)
		var rel: int = _arena.relation(ship.ship_id, ship.team, ship.seat_of[ship.array_mod])
		var col: Color = _arena.shot_color(rel, ship.team)
		var mat: StandardMaterial3D = _array.material_override
		mat.albedo_color = col
		mat.emission = col
		ShipSystems.place_beam(_array, from2, ship.array_end)
		mat.emission_energy_multiplier = 3.5 + 1.0 * sin(Time.get_ticks_msec() / 30.0)
	else:
		_array.visible = false
	# Jump charge: drawn by art's JumpSpinup on the ship itself (drive glow,
	# light drawn in at the end); a flat ring read as "just circles" (G).
	_ring.visible = false
	# Hacking probes: a violet spike on the hull at each hacked part.
	for k in _probes.keys():
		if not ship.hacks.has(k):
			_probes[k].queue_free()
			_probes.erase(k)
	for k in ship.hacks:
		var m: int = ship.hacks[k][3]
		if not _probes.has(k) and m < ship.cells.size():
			var p := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3(0.5, 1.0, 0.5)
			p.mesh = pm
			var mt := StandardMaterial3D.new()
			mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mt.albedo_color = Color("d9a6e6")
			p.material_override = mt
			p.position = ship.cell_pos(m) + Vector3(0, 0.6 * ship.CELL, 0)
			p.scale = Vector3.ONE * ship.CELL * 0.6
			add_child(p)
			_probes[k] = p
		if _probes.has(k):
			var on: bool = ship.hacks[k][6] > 0.0
			_probes[k].rotation.y += 0.15 if on else 0.03
			_probes[k].material_override.albedo_color = Color("f3d1fa") if on else Color("8e6a99")

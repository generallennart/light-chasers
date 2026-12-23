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
var _wards := []               # parts that are bomb wards, [-1] = none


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
	if _arena and _arena.has_signal("hook_freed"):
		_arena.hook_freed.connect(_on_hook_freed)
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


## The hook let go (every peer): on a tear or a snap the harpoon rips out
## and flies loose, tumbling, with a hit flash at both ends; let go /
## broken parts just drop the line.
func _on_hook_freed(ship_id: int, from: Vector3, to: Vector3, why: int) -> void:
	if ship == null or int(ship.get("ship_id")) != ship_id:
		return
	if why != ShipSystems.HookFree.TORN and why != ShipSystems.HookFree.SNAPPED:
		return
	var world: Node = _arena if _arena else get_parent()
	var hot := Color(1.0, 0.92, 0.78)
	ArtFx.impact_flash(world, to, hot, 2.2, 0.32)
	ArtFx.impact_flash(world, from, hot, 1.6, 0.28)
	ArtFx.sparks(world, to, 14, 22.0, 0.5, (from - to).normalized(), 70.0)
	# The loose harpoon: flies back past the line's path, spinning, fades.
	var claw := MeshInstance3D.new()
	claw.mesh = _hook_claw.mesh
	var cm: StandardMaterial3D = (_hook_claw.material_override as StandardMaterial3D).duplicate()
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	claw.material_override = cm
	claw.top_level = true
	world.add_child(claw)
	var dir := (from - to).normalized() if from.distance_to(to) > 0.1 else Vector3.UP
	claw.global_position = to
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
	var vel := dir * 28.0 + side * 9.0
	var spin := side * 9.0
	# A short loose end of cable whipping after it.
	var tail := ShipSystems._beam_mesh(Color("ffb74d"), 0.1)
	tail.top_level = true
	world.add_child(tail)
	var life := 1.3
	var tw := claw.create_tween()
	tw.tween_method(func(t: float):
		if not is_instance_valid(claw):
			return
		var p := to + vel * t * life * (1.0 - 0.35 * t)
		claw.global_transform = Transform3D(Basis(spin.normalized(), spin.length() * t * life) * Basis(side, dir, side.cross(dir)), p)
		cm.albedo_color.a = 1.0 - smoothstep(0.55, 1.0, t)
		if is_instance_valid(tail):
			ShipSystems.place_beam(tail, p, p - (vel.normalized() + side * 0.6 * sin(t * 14.0)).normalized() * 6.0 * (1.0 - t))
			(tail.material_override as StandardMaterial3D).albedo_color.a = 1.0 - t
			tail.visible = t < 0.85
		, 0.0, 1.0, life)
	tw.tween_callback(func():
		if is_instance_valid(claw):
			claw.queue_free()
		if is_instance_valid(tail):
			tail.queue_free())


## The bomb ward's ring of pylons glows while it can stop a bomb and is dark
## while it recharges.
func _show_ward() -> void:
	if _wards.is_empty():
		for i in ship.types.size():
			if Defs.MODULES[ship.types[i]].get("ward", false):
				_wards.append(i)
		if _wards.is_empty():
			_wards.append(-1)
	for i in _wards:
		if i >= 0 and ship.hp[i] > 0.0 and ship._parts[i].glow:
			ship._parts[i].glow.visible = ship.is_online(i) and ShipSystems.ward_left(ship, i) <= 0.0


func _process(_delta: float) -> void:
	if ship == null or _arena == null:
		return
	var alive: bool = ship.alive
	HullLeaks.tend(ship)
	_show_ward()
	# Walking inside this ship (cutaway on): its tether and hook line start
	# on a deck above your head and crossed the whole interior view as a
	# wide bright band. Like the hull they then show only in the OUTSIDE
	# window (clarity, vision 18 Dec).
	var opened: bool = ship.get("_cutaway") != null and ship._cutaway != -999
	# The same from the other end: a boarder inside the ship we hold saw our
	# hook line as a wide band across its rooms.
	for held: String in [str(ship.tractor_on), str(ship.hook_on)]:
		var bits := held.split(":")
		if bits.size() >= 2 and bits[0] == "ship":
			var other = _arena.ships.get(int(bits[1]))
			if other != null and other.get("_cutaway") != null and other._cutaway != -999:
				opened = true
	var lay: int = Clarity.LAYER_OUTSIDE if opened else 1
	if _tether.layers != lay:
		_tether.layers = lay
		_hook_line.layers = lay
		_hook_claw.layers = lay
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
		# Strain (art): the cable draws tighter and hotter as the pull grows,
		# thicker and brighter toward white, steady (no shake or flicker).
		var strain: float = clampf(float(ship.get("hook_strain") if ship.get("hook_strain") != null else 0.0), 0.0, 1.0)
		var taut: bool = he[0].distance_to(he[1]) >= ship.hook_len * 0.97 and ship.hook_len > 0.0
		var hm: StandardMaterial3D = _hook_line.material_override
		var hot := Color("ffb74d").lerp(Color(1.0, 0.95, 0.85), strain * strain)
		hm.albedo_color = hot
		hm.emission = hot
		hm.emission_energy_multiplier = (2.5 if taut else 1.2) + 6.0 * strain
		var wk := 1.0 + 2.2 * strain
		_hook_line.global_transform.basis = _hook_line.global_transform.basis.scaled_local(Vector3(wk, 1.0, wk))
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

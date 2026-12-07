extends Node3D
## A crewed, modular ship. The host simulates everything; clients only draw.
##
## Modules sit on a 1 m grid. Each has its own hit points: hits break the
## module they land on (and splash nearby ones), so ships lose guns,
## thrusters or shields long before they die.

signal destroyed(ship: Node)

const CELL := 1.0

var ship_id := 0
var team := 0
var design_name := ""
var design: Dictionary

# Module data, index-aligned.
var types: PackedStringArray = []
var cells: Array[Vector3i] = []
var seat_of: PackedStringArray = []
var hp: PackedFloat32Array = []
var max_hp: PackedFloat32Array = []
var cooldown: PackedFloat32Array = []

# Synced state.
var shield_hp := 0.0
var shield_max := 0.0
var alive := true
var aim_gun1 := Vector3.FORWARD
var aim_gun2 := Vector3.FORWARD
## Ship the pilot has locked, shown to the whole crew (0 = none).
var target_id := 0
## Reactor fuel. Firing and shield regeneration burn it; crew refill it by
## working at the reactor. Small ships make the pilot leave the seat for this.
var fuel := 100.0

# Host-only simulation state.
var velocity := Vector3.ZERO
var ang_velocity := Vector3.ZERO  # local: x pitch, y yaw, z roll
var shield_delay := 0.0
var radius := 4.0
## seat -> latest input dictionary (set by Arena from players or bots)
var inputs: Dictionary = {}

var _meshes: Array[Node3D] = []
var _mats: Array[StandardMaterial3D] = []
var _outline: StandardMaterial3D
var _tag: Label3D
var _view_team := -1
var _barrels: Array[Node3D] = []
var _shield_mesh: MeshInstance3D
var _shield_mat: StandardMaterial3D


func setup(data: Dictionary) -> void:
	ship_id = data.id
	team = data.team
	design_name = data.design
	design = Designs.ALL[design_name]
	name = "Ship%d" % ship_id
	position = data.pos
	if data.has("yaw"):
		rotation.y = data.yaw
	for c in design.cells:
		types.append(c[0])
		cells.append(Vector3i(c[1], c[2], c[3]))
		seat_of.append(c[4])
		var m: float = Defs.MODULES[c[0]].hp
		hp.append(m)
		max_hp.append(m)
		cooldown.append(randf() * 0.3)
		if c[0] == "shield":
			shield_max += Defs.MODULES.shield.shield_hp
		radius = maxf(radius, Vector3(c[1], c[2], c[3]).length() + 1.5)
	shield_hp = shield_max
	_build_visuals()
	_build_sync()


func display_name() -> String:
	return "%s %s" % [design["class"], design.name]


func seats() -> Array:
	return design.seats


# --- Visuals ------------------------------------------------------------------

func _build_visuals() -> void:
	var team_color: Color = [Color("4fc3f7"), Color("ff7043")][team % 2]
	for i in types.size():
		var def: Dictionary = Defs.MODULES[types[i]]
		var node := Node3D.new()
		node.position = Vector3(cells[i]) * CELL
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * CELL * 0.94
		box.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = def.color.lerp(team_color, 0.25)
		if types[i] in ["helm", "reactor", "shield", "clone", "thruster"]:
			mat.emission_enabled = true
			mat.emission = def.color * 0.5
		box.material_override = mat
		_mats.append(mat)
		node.add_child(box)
		if def.has("weapon") or def.has("point_defense"):
			var barrel := Node3D.new()
			var tube := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.12
			cm.bottom_radius = 0.16
			cm.height = 1.4
			tube.mesh = cm
			tube.rotation_degrees.x = -90
			tube.position.z = -0.7
			var tm := StandardMaterial3D.new()
			tm.albedo_color = def.color
			tube.material_override = tm
			barrel.add_child(tube)
			node.add_child(barrel)
			_barrels.append(barrel)
		else:
			_barrels.append(null)
		add_child(node)
		_meshes.append(node)

	_shield_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius + 1.0
	sm.height = (radius + 1.0) * 2.0
	_shield_mesh.mesh = sm
	_shield_mat = StandardMaterial3D.new()
	_shield_mat.albedo_color = Color(0.5, 0.4, 1.0, 0.10)
	_shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shield_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shield_mesh.material_override = _shield_mat
	_shield_mesh.visible = shield_max > 0.0
	add_child(_shield_mesh)

	_tag = Label3D.new()
	_tag.text = display_name()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position = Vector3(0, radius * 0.6 + 2.0, 0)
	_tag.font_size = 64
	_tag.modulate = team_color
	add_child(_tag)

	# Glowing outline around every block; its colour says friend or foe.
	_outline = StandardMaterial3D.new()
	_outline.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outline.cull_mode = BaseMaterial3D.CULL_FRONT
	_outline.grow = true
	_outline.grow_amount = 0.07
	for m in _mats:
		m.next_pass = _outline


const FRIEND_HULL := Color("2f7cff")
const FRIEND_GLOW := Color("38d0ff")
const ENEMY_HULL := Color("e0281c")
const ENEMY_GLOW := Color("ff4a1c")


## Colours ships by how the local player sees them: your team is blue with a
## cyan outline, the enemy is red with an orange-red outline, on every screen.
func set_view_team(my_team: int) -> void:
	if my_team == _view_team or _mats.is_empty():
		return
	_view_team = my_team
	var friend := team == my_team
	var hull := FRIEND_HULL if friend else ENEMY_HULL
	var glow := FRIEND_GLOW if friend else ENEMY_GLOW
	for i in _mats.size():
		var base: Color = Defs.MODULES[types[i]].color
		var is_system: bool = types[i] in ["hull", "armor"]
		_mats[i].albedo_color = hull.lerp(base, 0.08 if is_system else 0.35)
		_mats[i].emission_enabled = true
		_mats[i].emission = hull
		_mats[i].emission_energy_multiplier = 0.35
	_outline.albedo_color = glow
	_tag.modulate = glow


func _build_sync() -> void:
	var sync := MultiplayerSynchronizer.new()
	var cfg := SceneReplicationConfig.new()
	for p in [":position", ":quaternion", ":shield_hp", ":alive", ":aim_gun1", ":aim_gun2", ":fuel", ":target_id"]:
		cfg.add_property(NodePath("." + p))
	sync.replication_config = cfg
	sync.replication_interval = 1.0 / 30.0
	add_child(sync)


func _process(_delta: float) -> void:
	if _shield_mesh.visible != (shield_hp > 1.0 and alive):
		_shield_mesh.visible = shield_hp > 1.0 and alive
	if shield_max > 0.0:
		_shield_mat.albedo_color.a = 0.02 + 0.06 * shield_hp / shield_max
	for i in _barrels.size():
		var b := _barrels[i]
		if b == null:
			continue
		var aim := _aim_for(seat_of[i])
		if aim != Vector3.ZERO:
			var local := (global_basis.inverse() * aim).normalized()
			if local.length() > 0.1 and absf(local.dot(Vector3.UP)) < 0.98:
				b.basis = Basis.looking_at(local, Vector3.UP)


func _aim_for(seat: String) -> Vector3:
	match seat:
		"gun1": return aim_gun1
		"gun2": return aim_gun2
		"helm": return -global_basis.z
	return Vector3.ZERO


# --- Module state -------------------------------------------------------------

func module_alive(i: int) -> bool:
	return hp[i] > 0.0


func count_alive(type: String) -> int:
	var n := 0
	for i in types.size():
		if types[i] == type and hp[i] > 0.0:
			n += 1
	return n


func has_power() -> bool:
	return count_alive("reactor") > 0 and fuel > 0.0


## Deck the crew walks on: top of the main layer, in local space.
func deck_y() -> float:
	return 0.5 * CELL


func deck_bounds() -> Rect2:
	var r := Rect2(Vector2(cells[0].x, cells[0].z), Vector2.ZERO)
	for c in cells:
		if c.y == 0:
			r = r.expand(Vector2(c.x, c.z))
	return r.grow(0.45)


func nearest_module(local_pos: Vector3, max_dist: float) -> int:
	var best := -1
	var best_d := max_dist
	for i in cells.size():
		var d := Vector3(cells[i]).distance_to(local_pos - Vector3(0, 0.9, 0))
		if d < best_d:
			best_d = d
			best = i
	return best


func heal_module(i: int, amount: float) -> void:
	var rate := amount if hp[i] > 0.0 else amount * 0.4
	if hp[i] < max_hp[i]:
		set_module_hp.rpc(i, minf(max_hp[i], hp[i] + rate))


func health_fraction() -> float:
	var total := 0.0
	var cur := 0.0
	for i in hp.size():
		total += max_hp[i]
		cur += hp[i]
	return cur / total if total > 0.0 else 0.0


@rpc("authority", "call_local", "reliable")
func set_module_hp(i: int, value: float) -> void:
	hp[i] = value
	if i < _meshes.size():
		_meshes[i].visible = value > 0.0
		var box := _meshes[i].get_child(0) as MeshInstance3D
		var mat := box.material_override as StandardMaterial3D
		var frac := value / max_hp[i]
		mat.albedo_color = mat.albedo_color.lerp(Color(0.15, 0.1, 0.1), 0.0 if frac > 0.6 else 0.3)


# --- Host simulation ------------------------------------------------------------

func simulate(delta: float, arena: Node) -> void:
	if not alive:
		return
	var helm: Dictionary = inputs.get("helm", {})
	var mass := float(types.size())
	var thrusters := count_alive("thruster")
	var can_steer := count_alive("helm") > 0
	var thrust := 0.0
	for i in types.size():
		if types[i] == "thruster" and hp[i] > 0.0:
			thrust += Defs.MODULES.thruster.thrust
	var accel := thrust / mass * 6.0
	if can_steer and not helm.is_empty():
		var move: Vector3 = helm.get("move", Vector3.ZERO)
		velocity += global_basis * move.limit_length(1.0) * accel * delta
		var turn: Vector3 = helm.get("turn", Vector3.ZERO)
		var turn_rate := Defs.BASE_TURN * clampf(float(thrusters) / 3.0, 0.2, 1.0) * (12.0 / maxf(mass, 12.0)) ** 0.5
		ang_velocity += turn.limit_length(1.0) * turn_rate * 4.0 * delta
	velocity = velocity.move_toward(Vector3.ZERO, Defs.DAMPING * delta * velocity.length())
	ang_velocity = ang_velocity.move_toward(Vector3.ZERO, Defs.ANGULAR_DAMPING * delta * maxf(ang_velocity.length(), 0.2))
	position += velocity * delta
	rotate_object_local(Vector3.RIGHT, ang_velocity.x * delta)
	rotate_object_local(Vector3.UP, ang_velocity.y * delta)
	rotate_object_local(Vector3.FORWARD, ang_velocity.z * delta)
	quaternion = quaternion.normalized()

	# Shields regenerate after a pause, only with power.
	shield_max = Defs.MODULES.shield.shield_hp * count_alive("shield")
	shield_delay -= delta
	if has_power() and shield_delay <= 0.0 and shield_max > 0.0 and shield_hp < shield_max:
		var regen: float = Defs.MODULES.shield.regen * count_alive("shield") * delta
		shield_hp = minf(shield_max, shield_hp + regen)
		fuel = maxf(0.0, fuel - regen * Defs.FUEL_PER_SHIELD_HP)
	if shield_max <= 0.0 or not has_power():
		shield_hp = 0.0

	# Aim and weapons.
	var g1: Dictionary = inputs.get("gun1", {})
	var g2: Dictionary = inputs.get("gun2", {})
	if g1.has("aim"):
		aim_gun1 = g1.aim
	if g2.has("aim"):
		aim_gun2 = g2.aim
	if not has_power():
		return
	var spread := Defs.HELM_SPREAD_PER_MODULE * mass
	for i in types.size():
		cooldown[i] -= delta
		if hp[i] <= 0.0 or cooldown[i] > 0.0:
			continue
		var def: Dictionary = Defs.MODULES[types[i]]
		if def.has("point_defense"):
			if arena.point_defense(self, i):
				cooldown[i] = Defs.PD_COOLDOWN
			continue
		if not def.has("weapon"):
			continue
		var seat := seat_of[i]
		var inp: Dictionary = inputs.get(seat, {})
		if not inp.get("fire", false):
			continue
		var w: Dictionary = Defs.WEAPONS[def.weapon]
		var dir: Vector3
		var cd: float = w.cooldown
		if seat == "helm":
			dir = -global_basis.z
			dir = (dir + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spread).normalized()
			cd *= Defs.HELM_COOLDOWN_MULT
		else:
			dir = (aim_gun1 if seat == "gun1" else aim_gun2).normalized()
			# Turrets cannot shoot through their own ship's back.
			if (global_basis.inverse() * dir).dot(Vector3(cells[i]).normalized()) < -0.7:
				continue
		cooldown[i] = cd
		fuel = maxf(0.0, fuel - w.fuel)
		var muzzle := global_transform * (Vector3(cells[i]) * CELL) + dir * 1.2
		arena.fire(self, def.weapon, muzzle, dir * w.speed + velocity)


## Returns true if the point (world space) is inside the shield bubble.
func shield_up() -> bool:
	return shield_hp > 1.0 and alive


func shield_radius() -> float:
	return radius + 1.0


## Finds the alive module cell hit by a segment (world space), or -1.
func raycast_module(from: Vector3, to: Vector3) -> int:
	var inv := global_transform.affine_inverse()
	var a := inv * from
	var b := inv * to
	var steps := int(ceil(a.distance_to(b) / 0.35)) + 1
	for s in steps + 1:
		var p := a.lerp(b, float(s) / float(steps))
		var c := Vector3i(roundi(p.x / CELL), roundi(p.y / CELL), roundi(p.z / CELL))
		var idx := cells.find(c)
		if idx >= 0 and hp[idx] > 0.0:
			return idx
	return -1


func damage_module(i: int, amount: float, splash: float, arena: Node) -> void:
	_hurt(i, amount, arena)
	if splash > 0.0:
		var center := Vector3(cells[i])
		for j in cells.size():
			if j != i and hp[j] > 0.0:
				var d := Vector3(cells[j]).distance_to(center)
				if d <= splash:
					_hurt(j, amount * 0.5 * (1.0 - d / (splash + 0.01)), arena)
	_check_destroyed(arena)


func damage_shield(amount: float) -> void:
	shield_hp = maxf(0.0, shield_hp - amount)
	shield_delay = Defs.MODULES.shield.regen_delay


func _hurt(i: int, amount: float, arena: Node) -> void:
	if hp[i] <= 0.0:
		return
	var v := maxf(0.0, hp[i] - amount)
	set_module_hp.rpc(i, v)
	if v <= 0.0:
		arena.log_event("module_destroyed", {"ship": display_name(), "team": team, "module": types[i]})


func _check_destroyed(arena: Node) -> void:
	if not alive:
		return
	if health_fraction() < 0.35 or (count_alive("helm") == 0 and count_alive("reactor") == 0):
		alive = false
		arena.log_event("ship_destroyed", {"ship": display_name(), "team": team})
		destroyed.emit(self)

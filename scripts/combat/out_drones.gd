class_name OutDrones
extends RefCounted
## The drones that fly OUTSIDE a ship (specs/drones-plan.md, "Weapons").
## Start, call back, bodies and power are the bay's (BayDrones); this file is
## the flight, what they shoot and how they are shot.
##   guard  rides a ring round its own hull, on the side of the nearest
##          missile, bomb, pod or enemy drone, and works as point defence from
##          there. It never shoots at ships.
## A drone's "at" is in its own ship's frame, so host and client draw it in
## the same spot of the ship.

const KINDS := ["guard"]
const RING := 12.0          # m beyond the ship's own reach
const SPEED := 45.0         # m/s along the ring
const PATROL := 6.0         # m/s with nothing to do
const BODY := 1.6           # m: a shot this close to it hits
const THINK := 0.25         # s between looks for the nearest threat
const SEES := 420.0         # m: it takes the side of a threat this far off


static func is_out(kind: String) -> bool:
	return kind in KINDS


static func ring(s: Node) -> float:
	return s.radius + RING


static func world(s: Node, d: Dictionary) -> Vector3:
	return s.global_transform * (d.at as Vector3)


## Where a body leaves the hull: straight out from its bay.
static func gate(s: Node, i: int) -> Vector3:
	var c: Vector3 = s.cell_pos(i)
	var out := Vector3(c.x, 0.0, c.z)
	return c + (out.normalized() if out.length() > 0.5 else Vector3.BACK) * s.CELL


## Everything point defence may shoot, seen from ship s: [world position].
static func threats(arena: Node, s: Node) -> Array:
	var out := []
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.team != s.team and Defs.WEAPONS[p.weapon].has("hp") and p.hp > 0.0 and arena._shot_in(p, s):
			out.append(p.pos)
	for peer in arena._pods:
		var pod: Dictionary = arena._pods[peer]
		if pod.team != s.team and arena._shot_in(pod, s):
			out.append(pod.pos)
	for e in foes(arena, s):
		out.append(world(e[0], e[0].house_drones[e[1]]))
	return out


## Enemy drones flying in the same system: [[ship, bay part]].
static func foes(arena: Node, s: Node) -> Array:
	var out := []
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == s.team or o.house_drones.is_empty() or not arena.same_system(o, s):
			continue
		for i: int in o.house_drones:
			if is_out(o.house_drones[i].kind):
				out.append([o, i])
	return out


## Host, every tick, for a guard drone with power.
static func guard(arena: Node, s: Node, i: int, d: Dictionary, m: Dictionary, delta: float) -> void:
	if m.think <= 0.0:
		m.think = THINK
		var at := world(s, d)
		var best: float = SEES + s.radius
		m.erase("side")
		for t: Vector3 in threats(arena, s):
			# The one nearest the ship, not nearest the drone: that hits first.
			var far: float = t.distance_to(s.global_position)
			if far < best and t.distance_to(at) < SEES * 2.0:
				best = far
				m["side"] = s.global_transform.affine_inverse() * t
	var r := ring(s)
	var here: Vector3 = d.at
	if m.has("side"):
		d.at = _along(here, m.side, r, SPEED * delta)
		d.job = "guard"
	else:
		var flat := Vector3(here.x, 0.0, here.z)
		if flat.length() < 1.0:
			flat = Vector3.RIGHT
		d.at = _along(here, flat.rotated(Vector3.UP, 0.5), r, (PATROL if absf(here.length() - r) < 2.0 else SPEED * 0.5) * delta)
	var step: Vector3 = d.at - here
	if step.length() > 0.001:
		d.yaw = atan2(-step.x, -step.z)
	if m.shot <= 0.0:
		m.shot = arena.point_defense(s, i, world(s, d))
		if m.shot > 0.0:
			d.job = "shoot"


## One step of `far` metres toward the ring's point in direction `to`, round
## the hull and never through it.
static func _along(from: Vector3, to: Vector3, r: float, far: float) -> Vector3:
	var a := from.normalized() if from.length() > 0.1 else Vector3.RIGHT
	var b := to.normalized() if to.length() > 0.1 else a
	var out := move_toward(from.length(), r, far)
	var ang := a.angle_to(b)
	var turn := minf(ang, far / maxf(r, 1.0))
	if ang > 0.001:
		var axis := a.cross(b)
		a = a.rotated(axis.normalized() if axis.length() > 0.001 else Vector3.UP, turn)
	return a * out


## Called back: round to its bay, then in. True once it is on the rack.
static func homeward(s: Node, i: int, d: Dictionary, delta: float) -> bool:
	var g := gate(s, i)
	var at: Vector3 = d.at
	if at.normalized().angle_to(g.normalized()) > 0.15:
		d.at = _along(at, g, ring(s), SPEED * delta)
	else:
		d.at = at.move_toward(g, SPEED * 0.5 * delta)
	return (d.at as Vector3).distance_to(g) < 0.5


## Does this enemy shot meet a drone on its way? It hits the drone and stops.
static func shot_meets(arena: Node, p: Dictionary, from: Vector3, to: Vector3) -> bool:
	for id in arena.ships:
		var s = arena.ships[id]
		if s.house_drones.is_empty() or s.team == p.team or not arena._shot_in(p, s):
			continue
		for i: int in s.house_drones:
			var d: Dictionary = s.house_drones[i]
			if not is_out(d.kind):
				continue
			var at := world(s, d)
			if Geometry3D.get_closest_point_to_segment(at, from, to).distance_to(at) <= BODY:
				arena._impact.rpc(at, arena.IMPACT_ROCK, p.owner, p.team, p.seat, 0, -1, 0.0, false)
				BayDrones.hurt(arena, s, i, maxf(float(Defs.WEAPONS[p.weapon].damage), 10.0), 0)
				return true
	return false


## Would a guard drone have work: an enemy ship within its weapons' reach.
static func wanted(arena: Node, s: Node) -> bool:
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and o.team != s.team and not o.stowed and arena.same_system(o, s) and o.global_position.distance_to(s.global_position) < 1000.0:
			return true
	return false


# --- What you see (every peer with a screen) ---------------------------------------

## Stand-in until art's flying body: the round-eyed drone, larger, with a
## steady light in the team's colour.
static func look(s: Node) -> void:
	var figs: Dictionary = s.get_meta("out_figs", {})
	if figs.is_empty() and s.house_drones.is_empty():
		return
	for i in figs.keys():
		if not s.house_drones.has(i) or not is_instance_valid(figs[i]):
			if is_instance_valid(figs[i]):
				figs[i].queue_free()
			figs.erase(i)
	for i: int in s.house_drones:
		var d: Dictionary = s.house_drones[i]
		if not is_out(d.kind):
			continue
		var f: Node3D = figs.get(i)
		if f == null:
			f = _figure(s.team)
			f.position = d.at
			s.add_child(f)
			figs[i] = f
		f.position = f.position.lerp(d.at, 0.35) if f.position.distance_to(d.at) < 10.0 else d.at
		f.rotation.y = lerp_angle(f.rotation.y, float(d.yaw), 0.2)
		(f.get_node("Lamp") as Node3D).visible = d.job != "off"
	s.set_meta("out_figs", figs)


static func _figure(team: int) -> Node3D:
	var root := Node3D.new()
	var body := RoomArt.drone_figure(team)
	body.scale = Vector3.ONE * 2.0
	root.add_child(body)
	var lamp := MeshInstance3D.new()
	lamp.name = "Lamp"
	var ball := SphereMesh.new()
	ball.radius = 0.35
	ball.height = 0.7
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Clarity.glow(team)
	ball.material = m
	lamp.mesh = ball
	lamp.position = Vector3(0, 2.4, 0)
	root.add_child(lamp)
	return root


## The drone's shot: a bright line, white inside, gone after 0.16 s. Its width
## grows with the distance to the eye, so it is there at 60 m as at 25 m.
static func streak(root: Node, a: Vector3, b: Vector3) -> void:
	if DisplayServer.get_name() == "headless" or a.distance_to(b) < 0.5:
		return
	var cam := root.get_viewport().get_camera_3d()
	if Clarity.shot_cam:
		cam = Clarity.shot_cam
	var eye: Vector3 = cam.global_position if cam else a
	var near := Geometry3D.get_closest_point_to_segment(eye, a, b).distance_to(eye)
	var wide := clampf(near * 0.006, 0.3, 1.5)
	var d := (b - a).normalized()
	for part in [[wide, Color(0.3, 1.0, 0.85, 0.45)], [wide * 0.45, Color(0.9, 1.0, 0.98, 1.0)]]:
		var line := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(part[0], part[0], a.distance_to(b))
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = part[1]
		box.material = m
		line.mesh = box
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(line)
		line.look_at_from_position((a + b) / 2.0, b, Vector3.RIGHT if absf(d.y) > 0.95 else Vector3.UP)
		var t := line.create_tween()
		t.tween_interval(0.08)
		t.tween_property(m, "albedo_color:a", 0.0, 0.08)
		t.tween_callback(line.queue_free)

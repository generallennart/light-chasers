class_name WarheadArt
extends Node3D
## What an antimatter warhead looks like, on every screen, from what Warhead
## syncs (vision 24 Dec, specs/warhead-look-plan.md):
##   - from the open doors on: its way as creeping dashes to the target; for the
##     crew that fires it and whoever stands too near also four arcs as wide as
##     the blast where it will go off
##   - the launcher's roof opens in two halves, violet light stands out of it
##   - in flight: a dark casing in two halves with the light between them
##   - shot down or a dud: the halves part, the light goes out. No ball
##   - the blast: a smooth pale ball that is exactly as wide as it reaches
## Violet round a white heart is the sign of antimatter and of nothing else.
## Nothing outside tells of a warhead whose launcher is shut.

const CLEAR_VIEW := 120.0   # m of its way the gunner at the open launcher does not see drawn
const VIOLET := Color(0.62, 0.30, 1.0)
const OPEN := 1.8          # s the halves take; they stop hard (the sound's moment)
const SHUT := 0.8
const WIDE := 115.0        # degrees each half turns: both together stand in a V
const LOOK := 0.1          # s between two looks at the way
const PX := 3.0            # the line for the crews it concerns ...
const PX_BY := 1.6         # ... and for everybody else who sees the ship
const POINT := 0.15        # s: everything draws to one point, the sound's silence
const GROW := 0.12         # s, then the ball stops dead
const SWELL := 0.32        # s its light takes to come up
const BALL := 0.75          # s the ball takes to thin out
const HANG := 2.5          # s until the last thread is gone

var arena: Node
var _ways := {}            # key -> {line, marks, next, seen}
var _doors := {}           # ship id -> {root, halves, part, open, light, cone, ball, barrel}
static var _quad: QuadMesh
static var _unit: SphereMesh


## Once per physics tick, not headless.
static func step(on: Node) -> void:
	var a = on.get_meta("warhead_art") if on.has_meta("warhead_art") else null
	if a == null or not is_instance_valid(a):
		if not on.ships.values().any(func(s): return is_instance_valid(s) and s.doors_part >= 0) \
				and not on._proj_nodes.values().any(func(m): return m.get_meta("weapon", "") == Warhead.WEAPON):
			return   # nothing is there while no warhead shows
		a = WarheadArt.new()
		a.name = "WarheadArt"
		a.arena = on
		on.set_meta("warhead_art", a)
		on._fx_root.add_child(a)
	a._step(on.get_physics_process_delta_time())


func _step(delta: float) -> void:
	var now := {}
	for id in arena.ships:
		var s = arena.ships[id]
		if not is_instance_valid(s):
			continue
		if s.doors_part >= 0 or _doors.has(id):
			_door(s, delta)
		if s.doors_part >= 0 and _sees(s):
			now["d%d" % id] = {"owner": s, "target": s.target_id, "way": func(): return Warhead.doors_way(arena, s)}
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") != Warhead.WEAPON or m.get_meta("ended", false) or m.get_meta("stopped", false) or not m.visible:
			continue
		now["f%d" % m.get_instance_id()] = {"owner": arena.ships.get(int(m.get_meta("owner", 0))), "target": int(m.get_meta("target", 0)), "from": m, "way": func(): return _way_of(m)}
	for key in _ways.keys():
		if not now.has(key):
			(_ways[key].root as Node3D).queue_free()   # stopped or gone off: at once
			_ways.erase(key)
	for key in now:
		_draw_way(key, now[key], delta)


func _way_of(m: Node3D) -> PackedVector3Array:
	var t = arena.ships.get(int(m.get_meta("target", 0)))
	if t == null or not t.alive:
		return PackedVector3Array()
	return Warhead.way(arena, m.position, m.get_meta("vel"), float(m.get_meta("age", 0.0)), t, int(m.get_meta("module", -1)), m.get_meta("bow", Vector3.UP))


## A ship nobody here can see gives nothing away, not even that its doors stand open.
func _sees(s: Node) -> bool:
	if arena._aboard() == s.ship_id:
		return true
	var ear = Ear.at(arena)
	return ear != null and arena.in_view_system(int(s.system)) and Clarity.fog_sees(ear, s)


# --- Its way ------------------------------------------------------------------------

## Where it will go off: the shield or hull its way ends at.
static func place(on: Node, by: Node, t: Node, way: PackedVector3Array) -> Vector3:
	var last := way[way.size() - 1]
	if by == null or way.size() < 2:
		return last
	var w: Dictionary = Defs.WEAPONS[Warhead.WEAPON]
	var hit = on.visual_stop(by.ship_id, by.team, way[way.size() - 2], last, w)
	if hit == null:
		hit = on.visual_stop(by.ship_id, by.team, last, t.global_position, w)
	return last if hit == null else hit


func _draw_way(key: String, it: Dictionary, delta: float) -> void:
	var g: Dictionary = _ways.get(key, {})
	if g.is_empty():
		g = {"root": Node3D.new(), "line": MeshInstance3D.new(), "marks": MeshInstance3D.new(), "next": 0.0, "mesh": ArrayMesh.new()}
		add_child(g.root)
		g.line.mesh = g.mesh
		g.line.material_override = _mat("line")
		g.marks.mesh = _flat()
		g.marks.material_override = _mat("marks")
		for n: MeshInstance3D in [g.line, g.marks]:
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.extra_cull_margin = 16384.0
			g.root.add_child(n)
		_ways[key] = g
	g.next -= delta
	if g.next > 0.0:
		return
	g.next = LOOK
	var way: PackedVector3Array = it.way.call()
	var t = arena.ships.get(it.target)
	# Too near it cannot turn in and would only circle: no line for a way that never arrives.
	g.root.visible = way.size() > 1 and t != null and way[way.size() - 1].distance_to(t.global_position) <= t.radius * 1.05
	if not g.root.visible:
		return
	var by = it.owner
	var at := place(arena, by, t, way)
	way[way.size() - 1] = at
	var me: int = arena._aboard()
	var mine = arena.ships.get(me)
	# How far it reaches: for the crew that fires it and whoever stands so close
	# that it takes them too. From the target's own seat the arcs would be half
	# off the screen and tell nothing (vision 24 Dec).
	var marks: bool = me != int(it.target) and ((by != null and me == by.ship_id) \
			or (mine != null and mine.alive and arena.same_system(mine, t) and mine.global_position.distance_to(at) < Warhead.REACH + mine.radius))
	var team: int = by.team if by != null else -1
	var col: Color = arena.shot_color(arena.relation(by.ship_id if by != null else 0, team, ""), team)
	var lm: ShaderMaterial = g.line.material_override
	lm.set_shader_parameter("color", col)
	lm.set_shader_parameter("width_px", PX if marks or me == int(it.target) else PX_BY)
	g.marks.material_override.set_shader_parameter("color", col)
	g.marks.visible = marks
	g.marks.position = at
	# It leaves right past the eye of the gunner who sends it: his line begins
	# farther out, or it is a bar across what he aims at.
	if by != null and by.doors_part >= 0 and at_its_gun(by, by.doors_part):
		var eye: Vector3 = way[0]
		while way.size() > 2 and way[0].distance_to(eye) < CLEAR_VIEW:
			way.remove_at(0)
	_ribbon(g.mesh, way)
	for n: MeshInstance3D in [g.line, g.marks]:   # who walks inside sees it in the OUTSIDE window only
		n.layers = Clarity.LAYER_OUTSIDE if Clarity.walking else 1


static func _ribbon(mesh: ArrayMesh, way: PackedVector3Array) -> void:
	var left := PackedFloat32Array()
	left.resize(way.size())
	for k in range(way.size() - 2, -1, -1):
		left[k] = left[k + 1] + way[k].distance_to(way[k + 1])
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	for k in way.size():
		var dir := (way[mini(k + 1, way.size() - 1)] - way[maxi(k - 1, 0)]).normalized()
		for side in 2:
			v.append(way[k])
			n.append(dir)
			uv.append(Vector2(left[k], side))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)


# --- The launcher's roof ------------------------------------------------------------

func _door(s: Node, delta: float) -> void:
	var g: Dictionary = _doors.get(s.ship_id, {})
	if g.is_empty() or not is_instance_valid(g.root):
		g = _make_door(s, s.doors_part) if s.doors_part >= 0 else {}
		if g.is_empty():
			_doors.erase(s.ship_id)
			return
		_doors[s.ship_id] = g
	var i: int = g.part
	var away: bool = not Warhead.loaded(s, i)
	g.open = move_toward(g.open, 1.0 if s.doors_part == i else 0.0, delta / (OPEN if s.doors_part == i else SHUT))
	g.lit = move_toward(g.lit, 0.0 if away or s.doors_part != i else smoothstep(0.1, 0.9, g.open), delta * (8.0 if away else 1.4))
	var barrel = s._barrels[i] if i < s._barrels.size() else null
	if g.open <= 0.0 or s.hp[i] <= 0.0 or not s.alive:
		if barrel != null and s.hp[i] > 0.0 and not s.part_gone(i):
			barrel.visible = true
		(g.root as Node3D).queue_free()
		_doors.erase(s.ship_id)
		return
	if barrel != null:
		barrel.visible = false   # the normal tubes lie folded away under the open roof
	var turn := deg_to_rad(WIDE) * (1.0 - pow(1.0 - float(g.open), 1.6))
	g.halves[0].rotation.z = -turn   # the +x half swings out to +x
	g.halves[1].rotation.z = turn
	g.war.visible = not away
	g.war.position.y = lerpf(-0.9, 0.7, smoothstep(0.3, 1.0, g.open))
	g.light.material_override.set_shader_parameter("power", g.lit)
	g.light.visible = g.lit > 0.01
	if g.cone != null:
		g.cone.material_override.set_shader_parameter("power", g.lit)
		g.cone.visible = g.lit > 0.01
	# Doors, light and nose would fill the view of whoever aims it (QA round 50).
	var lay: int = 0 if at_its_gun(s, i) else (Clarity.LAYER_OUTSIDE if s._cutaway != -999 else 1)
	for n in g.root.find_children("*", "VisualInstance3D", true, false):
		n.layers = lay


## Does the person at this screen sit at that launcher and look out of it?
func at_its_gun(s: Node, i: int) -> bool:
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	return int(me.get("ship", 0)) == s.ship_id and me.get("seat", "") == s.seat_of[i] and s.seat_of[i] != "helm" and int(me.get("walk", 0)) == 0


func _make_door(s: Node, i: int) -> Dictionary:
	var c: float = s.CELL
	var size := Vector3(s.sizes[i]) * c
	var root := Node3D.new()
	root.name = "WarheadDoors"
	root.position = s.cell_pos(i)
	s.add_child(root)
	var hull := Art.body_material(Clarity.hull(s.team).lerp(Color(0.35, 0.37, 0.42), 0.35))
	var steel := Art.body_material(Color(0.24, 0.26, 0.31))
	var inside := StandardMaterial3D.new()
	inside.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inside.albedo_color = Color(0.20, 0.09, 0.36)
	var roof := c * 0.06
	var halves := []
	for side in [1.0, -1.0]:
		var hinge := Node3D.new()
		hinge.position = Vector3(side * size.x * 0.48, roof, 0)
		root.add_child(hinge)
		var leaf := Vector3(size.x * 0.48, 0.16, size.z * 0.94)
		_box(hinge, leaf, Vector3(-side * leaf.x * 0.5, 0.08, 0), hull)
		_box(hinge, Vector3(leaf.x * 0.86, 0.04, leaf.z * 0.9), Vector3(-side * leaf.x * 0.5, -0.02, 0), inside)
		for z in [-0.3, 0.3]:   # ribs, so a shut half is no blank plate
			_box(hinge, Vector3(leaf.x, 0.12, 0.22), Vector3(-side * leaf.x * 0.5, 0.2, z * leaf.z), steel)
		halves.append(hinge)
	_box(root, Vector3(size.x * 0.9, 0.04, size.z * 0.9), Vector3(0, roof - 0.02, 0), inside)
	for q: Array in [[Vector3(0, roof, size.z * 0.46), Vector3(size.x * 0.96, 0.3, 0.2)], [Vector3(0, roof, -size.z * 0.46), Vector3(size.x * 0.96, 0.3, 0.2)]]:
		_box(root, q[1], q[0], steel)
	var war := Node3D.new()
	root.add_child(war)
	war.rotation.x = PI   # nose up
	casing(war, 0.75, 3.0, steel, Clarity.glow(s.team))
	var light := _light(4.5, 14.0)
	light.position = Vector3(0, 1.2, 0)
	root.add_child(light)
	var cone: MeshInstance3D = null
	if not Quality.low():
		var cyl := CylinderMesh.new()
		cyl.top_radius = 4.0
		cyl.bottom_radius = 1.2
		cyl.height = 14.0
		cyl.radial_segments = 20
		cyl.rings = 1
		cyl.cap_top = false
		cyl.cap_bottom = false
		cone = MeshInstance3D.new()
		cone.mesh = cyl
		cone.position = Vector3(0, roof + 7.0, 0)
		cone.material_override = _mat("cone")
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(cone)
	return {"root": root, "halves": halves, "part": i, "open": 0.0, "lit": 0.0, "light": light, "cone": cone, "war": war}


# --- The thing itself ---------------------------------------------------------------

## A casing in two halves with the light between them, upright on `on`: +y = the
## tail. r, h in metres. Returns [front half, rear half, light].
static func casing(on: Node3D, r: float, h: float, dark: Material, team: Color, gap := 0.16) -> Array:
	var halves := []
	var heart := h * gap   # half the length the light shows between the halves
	for way in [-1.0, 1.0]:
		var half := Node3D.new()
		on.add_child(half)
		var long := h * 0.5 - heart
		_turned(half, r, r, long * 0.62, way * (heart + long * 0.31), dark)
		_turned(half, r * 1.12, r * 1.12, h * 0.05, way * heart, dark)
		if way < 0.0:
			_turned(half, r, r * 0.35, long * 0.38, -(heart + long * 0.81), dark)
		else:
			_turned(half, r * 0.7, r, long * 0.38, heart + long * 0.81, dark)
			var paint := StandardMaterial3D.new()
			paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			paint.albedo_color = team
			_turned(half, r * 1.05, r * 1.05, h * 0.05, heart + long * 0.5, paint)
			for a in 2:
				var fin := _box(half, Vector3(r * 3.6, h * 0.16, 0.08), Vector3(0, h * 0.42, 0), dark)
				fin.rotation.y = a * PI * 0.5
		halves.append(half)
	for a in 3:   # rods that hold the halves together
		_box(on, Vector3(0.09, heart * 2.0, 0.09), Vector3(cos(a * TAU / 3.0), 0, sin(a * TAU / 3.0)) * r * 0.95, dark)
	var ball := MeshInstance3D.new()
	ball.mesh = _ball()
	ball.scale = Vector3.ONE * minf(r * 1.05, heart * 0.98)
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/antimatter.gdshader")
	ball.material_override = m
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	on.add_child(ball)
	halves.append(ball)
	return halves


## The shot's own picture (ShotLook "warhead"): larger than any rocket.
static func shot(root: MeshInstance3D, col: Color) -> void:
	var steel := Art.body_material(Color(0.24, 0.26, 0.31))
	var c := CylinderMesh.new()   # an axle through it: the arena reads the length off this mesh
	c.top_radius = 0.12
	c.bottom_radius = 0.12
	c.height = 4.4
	c.radial_segments = 6
	root.mesh = c
	root.material_override = steel
	casing(root, 0.95, 4.4, steel, col)
	var light := _light(3.2, 10.0)
	light.material_override.set_shader_parameter("flies", 1.0)
	root.add_child(light)


# --- It ends ------------------------------------------------------------------------

## Shot down or a dud: two dark halves drift apart, the light shrinks to nothing.
static func crack(on: Node, at: Vector3, team: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var root := Node3D.new()
	on._fx_root.add_child(root)
	root.global_position = at
	root.basis = Basis.from_euler(Vector3(0.9, at.x, 0.4))
	var parts := casing(root, 0.95, 4.4, Art.body_material(Color(0.24, 0.26, 0.31)), Clarity.glow(team))
	var light := _light(3.2, 10.0)
	root.add_child(light)
	(parts[2] as Node3D).visible = false
	var tw := root.create_tween()
	tw.tween_method(func(t: float) -> void:
		light.material_override.set_shader_parameter("power", maxf(0.0, 1.0 - t / 0.2))
		light.material_override.set_shader_parameter("min_px", 10.0 * maxf(0.0, 1.0 - t / 0.2))
		light.material_override.set_shader_parameter("size", 3.2 * maxf(0.01, 1.0 - t / 0.2))
		for k in 2:
			var way := -1.0 if k == 0 else 1.0
			parts[k].position.y = way * 5.0 * t
			parts[k].rotation = Vector3(way * 1.6 * t, 0, 0.9 * t)
			parts[k].scale = Vector3.ONE * clampf((3.0 - t) * 2.0, 0.01, 1.0), 0.0, 3.0, 3.0)
	tw.tween_callback(root.queue_free)


## It goes off. held = ships whose raised shield took it: behind that shield is nothing.
static func blast(on: Node, at: Vector3, reach: float, sys: int, held: Array) -> void:
	if DisplayServer.get_name() == "headless" or not on.in_view_system(sys):
		return
	for s in on.ships.values():   # the ball is the picture, not every part of a ship in white
		if is_instance_valid(s) and s.global_position.distance_to(at) < s.radius + reach:
			s.set_meta("blast_until", Time.get_ticks_msec() + 400)
	var root := Node3D.new()
	on._fx_root.add_child(root)
	root.global_position = at
	var light := _light(5.0, 12.0)
	root.add_child(light)
	var b := MeshInstance3D.new()
	b.mesh = _ball()
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.extra_cull_margin = reach
	var m := _mat("ball")
	b.material_override = m
	b.visible = false
	root.add_child(b)
	var n := 0
	for id in held:
		var s = on.ships.get(id)
		if s == null or n >= 2:
			continue
		var way: Vector3 = s.global_position - at
		var hit: Array = s.shield_blocks(at - way.normalized() * 2.0, s.global_position)
		var gap: float = maxf(0.0, (hit[0].point as Vector3).distance_to(at)) if not hit.is_empty() else 0.0
		way = way.normalized()
		m.set_shader_parameter(["cut_a", "cut_b"][n], Vector4(way.x, way.y, way.z, clampf((gap + 0.5) / reach, 0.0, 1.0)))
		n += 1
	var tw := root.create_tween()
	tw.tween_method(func(t: float) -> void:
		var draw := clampf(t / POINT, 0.0, 1.0)
		light.material_override.set_shader_parameter("size", lerpf(6.0, 0.6, draw))
		light.material_override.set_shader_parameter("min_px", lerpf(14.0, 5.0, draw))
		light.visible = t < POINT + 0.04
		var g := clampf((t - POINT) / GROW, 0.0, 1.0)
		b.visible = g > 0.0
		b.scale = Vector3.ONE * reach * maxf(0.01, g)
		var after := t - POINT - GROW
		# Its size is there at once, its light comes up a little slower: from 60 m
		# it fills a third of the view and must not flash (tools/flash_check.py).
		m.set_shader_parameter("body", lerpf(0.27, 1.0, clampf(after / SWELL, 0.0, 1.0)) * (1.0 - smoothstep(SWELL, BALL, after)))
		m.set_shader_parameter("threads", clampf(after / SWELL, 0.0, 1.0) * (1.0 - smoothstep(0.5, HANG, after))),
		0.0, POINT + GROW + HANG, POINT + GROW + HANG)
	tw.tween_callback(root.queue_free)


# --- Small parts --------------------------------------------------------------------

static func _mat(kind: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/warhead_%s.gdshader" % kind)
	if kind == "ball" and Quality.level < Quality.HIGH:   # there it may cost no more than a charge's blast (vision)
		m.set_shader_parameter("plain", true)
	return m


static func _flat() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(2, 2)
	return _quad


static func _ball() -> SphereMesh:
	if _unit == null:
		_unit = SphereMesh.new()
		_unit.radius = 1.0
		_unit.height = 2.0
		_unit.radial_segments = 64
		_unit.rings = 32
	return _unit


static func _light(size: float, min_px: float) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = _flat()
	var m := _mat("light")
	m.set_shader_parameter("size", size)
	m.set_shader_parameter("min_px", min_px)
	n.material_override = m
	n.extra_cull_margin = 16.0
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


static func _box(on: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _put(on, b, at, mat)


## A turned piece round y: r0 at its -y end, r1 at its +y end ... seen as front, back.
static func _turned(on: Node3D, r1: float, r0: float, h: float, y: float, mat: Material) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r1
	c.bottom_radius = r0
	c.height = h
	c.radial_segments = 14
	c.rings = 1
	return _put(on, c, Vector3(0, y, 0), mat)


static func _put(on: Node3D, mesh: Mesh, at: Vector3, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.position = at
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	on.add_child(n)
	return n

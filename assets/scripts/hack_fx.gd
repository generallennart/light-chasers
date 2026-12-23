class_name HackFx
extends Node3D
## Hacking probes on a ship (claws hold on): the probe grips the OUTER wall
## nearest to the part it took, never an inner part, and cables run from it
## over the plating to every part it reaches. Drawn from ship.hacks.

const MOST := 4            # probes with cables drawn per ship
const WIDE := 0.22         # m, half of a cable's width
const PROBE := 0.75        # m, a probe's body radius (probe II is bigger)

static var _mat_shader := preload("res://assets/shaders/hack_cable.gdshader")

var ship: Node
var arena: Node
var _probes := {}          # hack key -> {node, on, pull}
var _cables: MeshInstance3D
var _mat: ShaderMaterial
var _built := -1


## Call every frame; costs nothing until a probe lands.
static func tend(s: Node, a: Node) -> void:
	if s.hacks.is_empty() or s.has_meta("hack_fx"):
		return
	var h := HackFx.new()
	h.name = "HackFx"
	h.ship = s
	h.arena = a
	s.set_meta("hack_fx", h)
	s.add_child(h)


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = _mat_shader
	_cables = MeshInstance3D.new()
	_cables.material_override = _mat
	_cables.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cables)


func _process(_dt: float) -> void:
	var hacks: Dictionary = ship.hacks if ship.alive else {}
	var sig := 0
	for k in hacks:
		sig = hash([sig, k, hacks[k][3], hacks[k][4], hacks[k][5]])
	if not hacks.is_empty():
		for i in ship.types.size():   # a wall blown away moves the probe to what is left
			if ship.part_gone(i):
				sig = hash([sig, i])
	if sig != _built:
		_built = sig
		_build(hacks)
	var on := PackedFloat32Array([0, 0, 0, 0])
	var n := 0
	for k in hacks:
		if n >= MOST:
			break
		on[n] = 1.0 if hacks[k][6] > 0.0 else 0.0
		n += 1
		var p: Dictionary = _probes.get(k, {})
		if p.is_empty():
			continue
		# The crew inside pulls at it: it leans over further and further, shaking.
		p.pull = lerpf(p.pull, clampf(hacks[k][1], 0.0, 1.0), 0.2)
		var t := Time.get_ticks_msec() / 1000.0
		p.node.rotation = Vector3(0.6 * p.pull, 0.0, 0.10 * p.pull * sin(t * 23.0))
		p.node.position.y = 0.25 * p.pull
	_mat.set_shader_parameter("on", on)
	# Seen from inside (cutaway) it belongs to the OUTSIDE window only.
	var lay: int = Clarity.LAYER_OUTSIDE if ship.get("_cutaway") != null and ship._cutaway != -999 else 1
	_cables.layers = lay
	for k in _probes:
		_probes[k].node.layers = lay


func _build(hacks: Dictionary) -> void:
	for k in _probes.keys():
		if not hacks.has(k):
			_let_go(_probes[k])
			_probes.erase(k)
	var full := HullLeaks._standing(ship)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tints := PackedVector3Array()
	var n := 0
	for k in hacks:
		if n >= MOST:
			break
		var h: Array = hacks[k]
		var owner = arena.ships.get(h[4])
		var team: int = owner.team if owner else 1 - ship.team
		var col := Clarity.glow(team)
		tints.append(Vector3(col.r, col.g, col.b))
		var from := _wall_of(full, h[3])
		if not _probes.has(k):
			var seat := Node3D.new()
			add_child(seat)
			var mi := MeshInstance3D.new()
			var heavy: bool = h[5].size() > 1
			var u := PROBE * (1.35 if heavy else 1.0)
			mi.mesh = ShotLook.probe_mesh(u, heavy, true)
			mi.material_override = ShotLook._solid(col, 1.3, u * 2.2, 11.0)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 10.0
			seat.add_child(mi)
			_probes[k] = {"seat": seat, "node": mi, "pull": 0.0}
		var way := Vector3(from[1])
		var up := Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT
		_probes[k].seat.transform = Transform3D(Basis(way.cross(up), way, up), _face_point(from))
		for j: int in h[5]:
			_cable(st, _route(full, from, _wall_of(full, j)), n)
		n += 1
	tints.resize(MOST)
	_mat.set_shader_parameter("tint", tints)
	st.generate_normals()
	_cables.mesh = st.commit() if n > 0 else null


## The outer wall nearest to part i: [cell, way out]. Up and down count too.
func _wall_of(full: Dictionary, i: int) -> Array:
	var best := []
	var least := INF
	for c: Vector3i in ship.cells_of(i):
		for way: Vector3i in [Vector3i.UP, Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK, Vector3i.FORWARD, Vector3i.DOWN]:
			var last := c
			var steps := 0
			for q in range(1, 40):
				if full.has(c + way * q):
					last = c + way * q
					steps = q
			if steps < least:
				least = steps
				best = [last, way]
	return best


## The middle of a wall, on its plating.
func _face_point(f: Array) -> Vector3:
	var at := (Vector3(f[0]) + Vector3(f[1]) * 0.5) * Unit.CELL
	var i: int = ship.cell_owner.get(f[0], -1)
	return HullMarks.sunk(ship, i, at, Vector3(f[1])) if i >= 0 else at


## The shortest way over the outside of the hull from one wall to another:
## the points a cable is laid through, with the way out at each.
func _route(full: Dictionary, a: Array, b: Array) -> Array:
	var came := {a: null}
	var q := [a]
	var at := 0
	while at < q.size() and not came.has(b) and at < 6000:
		var f: Array = q[at]
		at += 1
		var c: Vector3i = f[0]
		var way: Vector3i = f[1]
		for d: Vector3i in [Vector3i.UP, Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK, Vector3i.FORWARD, Vector3i.DOWN]:
			if d == way or d == -way:
				continue
			var to: Array
			if full.has(c + way + d):
				to = [c + way + d, -d]     # up a wall
			elif full.has(c + d):
				to = [c + d, way]          # straight on
			else:
				to = [c, d]                # round the edge
			if not came.has(to):
				came[to] = f
				q.append(to)
	if not came.has(b):
		return []
	var walls := [b]
	while came[walls[-1]] != null:
		walls.append(came[walls[-1]])
	walls.reverse()
	var pts := []
	for k in walls.size():
		var f: Array = walls[k]
		if k > 0:   # over the seam between two walls
			var g: Array = walls[k - 1]
			var seam: Vector3
			if f[1] == g[1]:
				seam = (_face_point(f) + _face_point(g)) * 0.5
				# Two heights: the cable stays on the higher one up to the seam.
				var ax := Vector3(f[1]).abs().max_axis_index()
				seam[ax] = maxf(_face_point(f)[ax] * f[1][ax], _face_point(g)[ax] * f[1][ax]) * f[1][ax]
			else:
				# Round an edge of the same cell, or to the foot of a wall.
				var turn := Vector3(f[1]) if f[0] == g[0] else -Vector3(f[1])
				seam = (Vector3(g[0]) + (Vector3(g[1]) + turn) * 0.5) * Unit.CELL
			pts.append([seam, (Vector3(f[1]) + Vector3(g[1])).normalized()])
		pts.append([_face_point(f), Vector3(f[1])])
	return pts


## A flat, slightly raised strip through the points, UV.x in metres.
func _cable(st: SurfaceTool, pts: Array, who: int) -> void:
	var run := 0.0
	for k in pts.size() - 1:
		var a: Vector3 = pts[k][0] + pts[k][1] * 0.08
		var b: Vector3 = pts[k + 1][0] + pts[k + 1][1] * 0.08
		var l := a.distance_to(b)
		if l < 0.01:
			continue
		var up: Vector3 = (pts[k][1] + pts[k + 1][1]).normalized()
		var side := (b - a).cross(up).normalized() * WIDE
		var lift := up * 0.12
		for q: Array in [[-1.0, 0.0], [0.0, 1.0]]:   # a low roof: two slopes
			var s0: Vector3 = side * q[0] + (lift if q[0] == 0.0 else Vector3.ZERO)
			var s1: Vector3 = side * q[1] + (lift if q[1] == 0.0 else Vector3.ZERO)
			for v: Array in [[a, s0, 0, q[0]], [a, s1, 0, q[1]], [b, s1, 1, q[1]], [a, s0, 0, q[0]], [b, s1, 1, q[1]], [b, s0, 1, q[0]]]:
				st.set_uv(Vector2(run + l * v[2], v[3]))
				st.set_uv2(Vector2(who, 0))
				st.add_vertex(v[0] + v[1])
		run += l


## Torn off, or its part is gone: it pops off the wall and drifts away as scrap.
func _let_go(p: Dictionary) -> void:
	var seat: Node3D = p.seat
	var mi: MeshInstance3D = p.node
	mi.material_override = ShotLook._solid(Color(0.08, 0.08, 0.09), 1.0, 1.2, 0.0)   # its lamp is out
	var xf: Transform3D = seat.global_transform
	remove_child(seat)
	arena._fx_root.add_child(seat)
	seat.global_transform = xf
	var way := xf.basis.y * 5.0 + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 2.0
	var start: Vector3 = xf.origin
	var drift: Vector3 = ship.velocity
	var spin := Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 9.0
	var tw := seat.create_tween()
	tw.tween_method(func(t: float) -> void:
		seat.global_position = start + (way + drift) * t
		mi.rotation = spin * t
		mi.scale = Vector3.ONE * (1.0 - smoothstep(3.0, 4.0, t)), 0.0, 4.0, 4.0)
	tw.tween_callback(seat.queue_free)

class_name HoleEdge
extends MultiMeshInstance3D
## Where a part was lost the hull is torn: every wall that faces the hole gets
## a charred sheet with ragged bright steel along its edges, and the plates
## round the hole are sooted (HullDamage.set_holes). Without it a ship with
## holes read as one built that way (vision 24 Dec). One draw call per ship,
## made with its first hole. The ship calls mark() whenever a part goes or
## comes back.

const WAYS := [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.UP, Vector3i.DOWN, Vector3i.BACK, Vector3i.FORWARD]
const TOOTH := 0.75     # m, a long tooth
const SOOT := 1.35      # cells from the middle of a lost cell to where its soot ends
const COOL := 14.0      # s an edge glows after the part went

static var _sheet: ArrayMesh
static var _shader: Shader

var ship: Node
var count := 0          # torn walls now (guard)
var _born := {}         # lost part -> the clock when it went
var _now := 0.0
var _dirty := false


static func mark(s: Node, i: int) -> void:
	var e: HoleEdge = s.get_meta("hole_edge") if s.has_meta("hole_edge") else null
	if e == null:
		if not s.part_gone(i):
			return
		e = HoleEdge.new()
		e.name = "HoleEdge"
		e.ship = s
		# Lost while somebody walks in the opened ship: only the window outside sees it.
		e.layers = Clarity.LAYER_OUTSIDE if s.get("_cutaway") != null and s._cutaway != -999 else 1
		s.set_meta("hole_edge", e)
		if s.is_node_ready():
			s.add_child(e)
		else:
			s.add_child.call_deferred(e)   # a ship that arrives with holes in it (a late joiner, a refit)
	if s.part_gone(i) != e._born.has(i):
		if e._born.has(i):
			e._born.erase(i)
		else:
			e._born[i] = e._now
		e._dirty = true
		e.set_process(true)


## One torn wall by itself, for the loading cover to draw once (FxWarm).
static func sample() -> HoleEdge:
	var e := HoleEdge.new()
	e._show([[Transform3D.IDENTITY, 0.0, 15, 15]])
	e.set_process(false)
	return e


func _init() -> void:
	if _shader == null:
		_shader = load("res://assets/shaders/hole_edge.gdshader")
		_sheet = _make_sheet()
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("cool", COOL)
	if Quality.level == 0:   # Low: too coarse for teeth far off, there the hole is plain black
		m.set_shader_parameter("teeth_to", 110.0)
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(delta: float) -> void:
	_now += delta
	if _dirty:   # once for all parts that went in this frame
		_dirty = false
		_build()
	material_override.set_shader_parameter("now", _now)
	if _born.values().all(func(t: float) -> bool: return _now - t > COOL):
		set_process(false)


func _build() -> void:
	var unit: float = ship.CELL
	var walls: Array = []   # [transform, born, its torn edges, where it ends]
	var holes: Array = []   # Vector4: middle and reach of the soot, ship space
	for i: int in _born:
		for c: Vector3i in ship.cells_of(i):
			var open := false
			for w: Vector3i in WAYS:
				var j: int = ship.cell_owner.get(c + w, -1)
				if j < 0 or j == i or ship.ghost[j]:
					continue
				open = true
				var t := _wall(c + w, -w, j, unit)
				walls.append([t, _born[i], _rim(c, w, t.basis), _ends(c, w, t.basis)])
			if open:
				var p := Vector3(c) * unit
				holes.append(Vector4(p.x, p.y, p.z, SOOT * unit))
	_show(walls)
	HullDamage.of(ship).set_holes(holes)


func _show(walls: Array) -> void:
	count = walls.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _sheet
	mm.instance_count = count
	for k in count:
		mm.set_instance_transform(k, walls[k][0])
		mm.set_instance_custom_data(k, Color(walls[k][1], walls[k][2], fposmod(k * 0.618, 1.0), walls[k][3]))
	multimesh = mm


## Is there still a part in that cell?
func _stands(c: Vector3i) -> bool:
	var j: int = ship.cell_owner.get(c, -1)
	return j >= 0 and not ship.part_gone(j) and not ship.ghost[j]


## Which of a wall's four edges are the hole's own rim (one bit each, in the
## order of _make_sheet). Where the same wall goes on in the next cell, or
## meets another one in a corner, the steel is not torn: a lost gun of nine
## cells is one hole, not nine (29 Dec).
func _rim(c: Vector3i, w: Vector3i, b: Basis) -> int:
	return _edges(b, func(d: Vector3i) -> bool: return not _stands(c + d) and not _goes_on(c + d, w))


## Which edges the wall ends at, torn or in a corner: only there broken beams
## stick out. The middle stays open: a person goes in through it (vision, 29 Dec).
func _ends(c: Vector3i, w: Vector3i, b: Basis) -> int:
	return _edges(b, func(d: Vector3i) -> bool: return not _goes_on(c + d, w))


func _edges(b: Basis, yes: Callable) -> int:
	var bits := 0
	var ways := [-b.y, b.x, b.y, -b.x]
	for e in 4:
		if yes.call(Vector3i((ways[e] as Vector3).normalized().round())):
			bits |= 1 << e
	return bits


func _goes_on(c: Vector3i, w: Vector3i) -> bool:
	return _lost(c) and _stands(c + w)


func _lost(c: Vector3i) -> bool:
	return _born.has(ship.cell_owner.get(c, -1))


## The wall of part j's cell c that faces `out`, as far up and down as the part
## itself stands there.
func _wall(c: Vector3i, out: Vector3i, j: int, unit: float) -> Transform3D:
	var z := Vector3(out)
	var up := Vector3.UP if out.y == 0 else Vector3.BACK
	var x := up.cross(z)
	var mid := Vector3(c) * unit + z * (unit * 0.5 + 0.02)
	var high := unit
	if out.y == 0:
		var box: AABB = FarHull._box_of(ship, j) * AABB(Vector3.ONE * -0.5, Vector3.ONE)
		var lo := maxf(box.position.y, mid.y - unit * 0.5)
		var hi := minf(box.end.y + FarHull.TOP_GAP, mid.y + unit * 0.5)
		if hi - lo > 0.2:
			high = hi - lo
			mid.y = (hi + lo) * 0.5
	var flip := -1.0 if absi(hash(c * 7 + out)) % 2 else 1.0   # not the same teeth on every wall
	return Transform3D(Basis(x * unit * flip, up * high, z), mid)


## One wall, 1 x 1 in x and y: a flat sheet and teeth along its four edges
## that stand out of it (z, metres), bent a little outward.
static func _make_sheet() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad := [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.BACK)
		st.set_uv(Vector2(0.0, 0.5))
		st.set_uv2(Vector2(-1.0, 0.0))
		st.add_vertex(Vector3(quad[k].x, quad[k].y, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for e in 4:
		var a: Vector2 = quad[e]
		var b: Vector2 = quad[(e + 1) % 4]
		var outward := (a + b).normalized()
		var n := Vector3(outward.x, outward.y, 0.35).normalized()
		var at := 0.0
		while at < 0.98:
			var wide := rng.randf_range(0.10, 0.27)
			var to := minf(1.0, at + wide)
			var tip := lerpf(at, to, rng.randf_range(0.1, 0.9))
			var far := TOOTH * rng.randf_range(0.35, 1.0)
			var bend := outward * rng.randf_range(-0.05, 0.09)
			var pts := [[a.lerp(b, at), 0.0, 0.0], [a.lerp(b, to), 0.0, 0.0], [a.lerp(b, tip) + bend, far, 1.0]]
			for p in pts:
				st.set_normal(n)
				st.set_uv(Vector2(p[2], rng.randf()))
				st.set_uv2(Vector2(e, 0.0))
				st.add_vertex(Vector3(p[0].x, p[0].y, p[1]))
			at = to
	return st.commit()

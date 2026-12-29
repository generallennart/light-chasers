class_name DockLights
extends Node3D
## The way home (specs/quiet-part-looks-plan.md, 4). Two rows of small steady
## lights round a base's deck come on when a ship of YOUR team is near. Docked,
## the lamps on the side nearest your ship close up to one tight row along the
## edge you lie at, and all others go dark. That means "docked" and nothing else. Only the base's own team sees any of it.
## One small mesh, one draw.

const NEAR := 700.0      # m from the base's hull: the lights come on
const COME := 1.2        # s to light up
const JOIN := 0.6        # s for the lamps to close up
const PROUD := 0.12      # m outside the hull
const OVER := 0.15       # m over the deck's edge and under it
const POLL := 0.25       # s
const STAY := 1.2        # another side must be so much nearer to take the row over
const SIDES := [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]

static var _shader: Shader = preload("res://assets/shaders/dock_lights.gdshader")

var ship: Node
var berth := -1          # the side with the closed row, -1 = you are not docked here
var lit := false
var _half := Vector3.ZERO
var _mid := Vector3.ZERO
var _on := Vector4.ZERO     # a number a side
var _shut := Vector4.ZERO
var _rows: MeshInstance3D
var _mat: ShaderMaterial
var _gone := -1
var _t := 0.0


static func make(s: Node) -> DockLights:
	var d := DockLights.new()
	d.name = "DockLights"
	d.ship = s
	return d


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_rows = MeshInstance3D.new()
	_rows.material_override = _mat
	_rows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rows.visible = false
	add_child(_rows)
	_t = randf() * POLL


func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = POLL
		_look()
	var on := _on
	var shut := _shut
	for k in 4:
		on[k] = move_toward(on[k], 1.0 if lit and (berth < 0 or k == berth) else 0.0, delta / COME)
		shut[k] = move_toward(shut[k], 1.0 if lit and k == berth else 0.0, delta / JOIN)
	if on == _on and shut == _shut:
		return
	_on = on
	_shut = shut
	_rows.visible = on != Vector4.ZERO
	_mat.set_shader_parameter("lit", on)
	_mat.set_shader_parameter("tight", shut)


## Who looks, who is near, who is docked.
func _look() -> void:
	lit = false
	var arena: Node = ship.arena_node if is_instance_valid(ship) else null
	var econ := Economy.current
	if arena == null or econ == null or not ship.alive or ship.count_alive("dock") == 0 or not arena.is_inside_tree():
		berth = -1
		return
	var id: int = arena.multiplayer.get_unique_id()
	var me: Dictionary = arena.crew.get(id, {})
	var team: int = arena.eyes(id)
	if (team if team >= 0 else int(me.get("team", -1))) != ship.team:
		berth = -1
		return
	for s in arena.ships.values():
		if s.team == ship.team and s != ship and s.alive and not Outpost.is_base(s) and Economy.same_sys(econ.sys_of(s), econ.sys_of(ship)) \
				and s.global_position.distance_to(ship.global_position) < NEAR + ship.radius:
			lit = true
			break
	if lit:
		_build()
	var mine = arena.ships.get(int(me.get("ship", 0)) if int(me.get("ship", 0)) != 0 else int(me.get("walk", 0)))
	if mine == null or mine == ship or econ.docked_base(mine) != ship:
		berth = -1
		return
	var at: Vector3 = ship.to_local(mine.global_position) - _mid
	var best := -1
	var far := -INF
	for k in 4:
		var d: float = at.dot(SIDES[k]) / maxf(1.0, _half.dot(SIDES[k].abs()))
		if k == berth and d > 0.0:
			d *= STAY
		if d > far:
			far = d
			best = k
	if berth != best:
		_mat.set_shader_parameter("low", 1.0 if at.y < 0.0 else 0.0)
	berth = best


## The rows run round the deck the dock stands on. Built again when a part goes or comes back.
func _build() -> void:
	var gone := 0
	for i in ship.types.size():
		if ship.part_gone(i):
			gone = hash([gone, i])
	if gone == _gone:
		return
	_gone = gone
	var deck := 1 << 20
	for i in ship.types.size():
		if ship.types[i] == "dock":
			for c: Vector3i in ship.cells_of(i):
				deck = mini(deck, c.y)
	var lo := Vector3i(1 << 20, deck, 1 << 20)
	var hi := Vector3i(-(1 << 20), deck, -(1 << 20))
	var stands := {}   # cell -> it still stands
	for i in ship.types.size():
		if ship.ghost[i] and not ship.part_gone(i):
			continue   # planned, never built
		for c: Vector3i in ship.cells_of(i):
			if c.y == deck:
				lo = Vector3i(mini(lo.x, c.x), deck, mini(lo.z, c.z))
				hi = Vector3i(maxi(hi.x, c.x), deck, maxi(hi.z, c.z))
				stands[c] = not ship.part_gone(i)
	var cell: float = Unit.CELL
	_mid = (Vector3(lo) + Vector3(hi)) * 0.5 * cell
	_half = (Vector3(hi - lo) + Vector3.ONE) * 0.5 * cell
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		var out: Vector3 = SIDES[k]
		var along: Vector3 = out.cross(Vector3.UP).abs()
		var up := Vector3.UP * (cell * 0.5 + OVER)
		var n := roundi(_half.dot(along) * 2.0 / cell)
		var deep := roundi(_half.dot(out.abs()) * 2.0 / cell)
		var rim := _mid + out * (_half.dot(out.abs()) - cell * 0.5) - along * (n - 1) * 0.5 * cell
		# A ragged deck (a field post) has its edge further in here and there: the
		# row stays straight, on the line where most of the edge is.
		var edge := {}   # column -> how far in its hull begins
		var most := {}
		for j in n:
			for q in deep:
				if stands.has(Vector3i(((rim + along * j * cell - out * q * cell) / cell).round())):
					edge[j] = q
					most[q] = int(most.get(q, 0)) + 1
					break
		var line := 0
		for q in most:
			if most[q] > int(most.get(line, 0)):
				line = q
		for j in edge:
			var at: Vector3 = rim + along * j * cell - out * edge[j] * cell
			if stands[Vector3i((at / cell).round())]:
				var a: Vector3 = at + out * ((edge[j] - line + 0.5) * cell + PROUD) - along * cell * 0.5
				for s: float in [-1.0, 1.0]:
					_line(st, a + up * s, a + along * cell + up * s, j * cell, Color(1.0 if s < 0.0 else 0.0, k / 3.0, 0))
	_rows.mesh = st.commit()


static func _line(st: SurfaceTool, a: Vector3, b: Vector3, from: float, what: Color) -> void:
	var to := from + a.distance_to(b)
	for p: Array in [[a, from, -1.0], [b, to, -1.0], [b, to, 1.0], [a, from, -1.0], [b, to, 1.0], [a, from, 1.0]]:
		st.set_normal((b - a).normalized())
		st.set_color(what)
		st.set_uv(Vector2(p[1], p[2]))
		st.add_vertex(p[0])

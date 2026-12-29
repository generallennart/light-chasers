class_name DockLights
extends Node3D
## The way home (specs/quiet-part-looks-plan.md, 4). Two rows of small steady
## lights round a base's deck come on when a ship of YOUR team is near. Docked,
## the lamps on the side nearest your ship close up to one tight row round it and
## the other sides go dark. That means "docked" and nothing else. Only the base's own team sees any of it.
## Four small meshes, one a side; a side that is dark is not drawn.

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
var _on := [0.0, 0.0, 0.0, 0.0]
var _shut := [0.0, 0.0, 0.0, 0.0]
var _rows: Array[MeshInstance3D] = []
var _gone := -1
var _t := 0.0


static func make(s: Node) -> DockLights:
	var d := DockLights.new()
	d.name = "DockLights"
	d.ship = s
	return d


func _ready() -> void:
	for k in 4:
		var m := MeshInstance3D.new()
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		add_child(m)
		_rows.append(m)
	_t = randf() * POLL


func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = POLL
		_look()
	for k in 4:
		var shut := move_toward(_shut[k], 1.0 if k == berth and lit else 0.0, delta / JOIN)
		var on := move_toward(_on[k], 1.0 if lit and (berth < 0 or k == berth) else 0.0, delta / COME)
		if on == _on[k] and shut == _shut[k]:
			continue
		_shut[k] = shut
		_on[k] = on
		_rows[k].visible = on > 0.0 or shut > 0.0
		var mat: ShaderMaterial = _rows[k].material_override
		mat.set_shader_parameter("on", on)
		mat.set_shader_parameter("shut", shut)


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
	var stands := {}
	for i in ship.types.size():
		for c: Vector3i in ship.cells_of(i):
			if c.y == deck:
				lo = Vector3i(mini(lo.x, c.x), deck, mini(lo.z, c.z))
				hi = Vector3i(maxi(hi.x, c.x), deck, maxi(hi.z, c.z))
				if not ship.part_gone(i):
					stands[c] = true
	var cell: float = Unit.CELL
	_mid = (Vector3(lo) + Vector3(hi)) * 0.5 * cell
	_half = (Vector3(hi - lo) + Vector3.ONE) * 0.5 * cell
	for k in 4:
		var out: Vector3 = SIDES[k]
		var along: Vector3 = out.cross(Vector3.UP).abs()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var face: Vector3 = _mid + out * (_half.dot(out.abs()) + PROUD)
		var up := Vector3.UP * (cell * 0.5 + OVER)
		var n := roundi(_half.dot(along) * 2.0 / cell)
		for j in n:
			var a := face + along * (j - n * 0.5) * cell
			var c := Vector3i(((a + along * cell * 0.5 - out * (cell * 0.5 + PROUD)) / cell).round())
			var has := 1.0 if stands.has(c) else 0.0
			for s: float in [-1.0, 1.0]:
				_line(st, a + up * s, a + along * cell + up * s, has, j * cell, s < 0.0)
		for s: float in [-1.0, 1.0]:
			var e := face + along * _half.dot(along) * s
			_line(st, e - up, e + up, 0.0, 0.0)
		_rows[k].mesh = st.commit()


static func _line(st: SurfaceTool, a: Vector3, b: Vector3, dots: float, from: float, low := false) -> void:
	var to := from + a.distance_to(b)
	for p: Array in [[a, from, -1.0], [b, to, -1.0], [b, to, 1.0], [a, from, -1.0], [b, to, 1.0], [a, from, 1.0]]:
		st.set_normal((b - a).normalized())
		st.set_color(Color(dots, 1.0 if low else 0.0, 0))
		st.set_uv(Vector2(p[1], p[2]))
		st.add_vertex(p[0])

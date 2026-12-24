class_name CloneTank
extends Node3D
## The clone tank on the outside of a clone cockpit (respawn stations): a ship
## without a medbay grows one on its cockpit, and everybody can see it. An
## upright glass capsule in a dark clamp, cold pale white, no barrel, no dish:
## not a gun and not a shield generator. Looks: clone_glass.gdshader.
##
## Crew owns the rules (Respawn.clone_cockpit, Respawn.station_state); the ship
## hands the state on as respawn_state(). spot() is the one place that says
## where the tank stands, for the picture and for its hit shape (a hit on the
## tank is a hit on the cockpit; it stands R x TALL, times its scale).

const R := 0.62           # m, glass
const FOOT := 0.42        # m, clamp height below the glass
const GLASS := 1.95       # m, glass height, dome included
const TALL := FOOT + GLASS
const SEG := 20
## The bigger cockpits sit on much bigger ships: the tank grows with them.
const SCALE := {"helm": 1.0, "bridge": 1.35, "command": 1.8}
const OFF_LIMITS := ["laser", "cannon", "rocket", "pd", "thruster", "shield", "hatch"]
const DARK := Color(0.085, 0.092, 0.105)
const STEEL := Color(0.30, 0.31, 0.335)

var ship: Node
var _glass: MeshInstance3D
var _frame: MeshInstance3D
var _mat: ShaderMaterial
var _up := 1.0
var _bracket := false
var _p := -1.0
var _hollow := false
var manual := false                  # dev stills set the state themselves
static var DEV_ALWAYS := false       # dev stills: a tank on any design

static var _shader: Shader
static var _frame_mat: StandardMaterial3D
static var _cache := {}


## The cockpit that has the tank, -1 = none.
static func brain(s: Node) -> int:
	for i in s.types.size():
		if Defs.family(s.types[i]) in Defs.BRAINS:
			return i
	return -1


## Where the tank stands: {"part": cockpit index, "pos": foot in ship space (m),
## "dir": side of the cockpit, "scale": k}. Top of the cockpit if the space over
## it is free, else underneath, else a free side, never in a gun's line. {} = no
## cockpit or no free face at all.
static func spot(s: Node) -> Dictionary:
	var cell: float = s.CELL
	var guns := []
	for i in s.types.size():
		if Defs.family(s.types[i]) in Art.GUN_FAMILIES:
			guns.append([s.cell_pos(i) / cell, Art.part_facing(s, i).normalized()])
	var best := {}
	var best_cost := INF
	var pit := brain(s)
	if pit < 0:
		return {}
	var pit_at: Vector3 = s.cell_pos(pit) / cell
	# Every cell but guns and engines is a candidate; the ones off the cockpit cost so much
	# that they only win for a cockpit walled in on all sides (Mosquito).
	for i in s.types.size():
		if i != pit and Defs.family(s.types[i]) in OFF_LIMITS:
			continue
		var c0: Vector3i = s.cells[i]
		var sz: Vector3i = s.sizes[i]
		var mid := Vector3(c0) + Vector3(sz - Vector3i.ONE) * 0.5
		for d: Vector3i in [Vector3i.UP, Vector3i.DOWN, Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK]:
			for x in sz.x:
				for y in sz.y:
					for z in sz.z:
						var c := c0 + Vector3i(x, y, z)
						var n := c + d
						if s.cell_owner.has(n):
							continue
						var cost := 0.0 if i == pit else 1000.0 + (Vector3(c) - pit_at).length() * 30.0
						match d:
							Vector3i.UP: pass
							Vector3i.DOWN: cost += 10.0
							_: cost += 20.0
						# a hull roof further on: the tank would stand in a slot
						for k in range(2, 4):
							if s.cell_owner.has(c + d * k):
								cost += 15.0
						for g in guns:
							var to: Vector3 = Vector3(n) - g[0]
							var along := to.dot(g[1])
							if along > 0.3 and (to - g[1] * along).length() < 0.95:
								cost += 100.0
							elif to.length() < 1.2:
								cost += 4.0
						# behind the middle: the way ahead stays clear for the pilot
						cost += absf(c.x - mid.x) + maxf(0.0, mid.z - c.z) * 1.5 + absf(c.x - pit_at.x) * 0.1
						if cost < best_cost:
							best_cost = cost
							best = {"part": i, "cell": c, "dir": Vector3(d)}
	if best.is_empty():
		return {}
	var k2: float = SCALE.get(Defs.family(s.types[pit]), 1.0)
	var at: Vector3 = Vector3(best.cell) * cell
	var dir: Vector3 = best.dir
	if absf(dir.y) > 0.5:
		at += dir * cell * 0.5
	else:
		at += dir * (cell * 0.5 + (R + 0.42) * k2) - Vector3.UP * TALL * 0.5 * k2
	best["part"] = pit   # wherever it stands, a hit on it is a hit on the cockpit
	best["pos"] = at
	best["scale"] = k2
	return best


static func make(s: Node) -> CloneTank:
	var sp := spot(s)
	if sp.is_empty():
		return null
	var t := CloneTank.new()
	t.name = "CloneTank"
	t.ship = s
	t.position = sp.pos
	t.scale = Vector3.ONE * sp.scale
	var dir: Vector3 = sp.dir
	if dir.y < -0.5:
		t.basis = Basis(Vector3.RIGHT, PI) * t.basis
		t._up = -1.0
	elif absf(dir.y) < 0.5:
		t.basis = Basis.looking_at(dir, Vector3.UP) * t.basis   # -z = away from the hull
		t._bracket = true
	return t


func _ready() -> void:
	if _shader == null:
		_shader = preload("res://assets/shaders/clone_glass.gdshader")
		_frame_mat = StandardMaterial3D.new()
		_frame_mat.vertex_color_use_as_albedo = true
		_frame_mat.metallic = 0.3
		_frame_mat.roughness = 0.5
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter("height", GLASS)
	_mat.set_shader_parameter("up", _up)
	_mat.set_shader_parameter("hollow", _hollow)
	_frame = MeshInstance3D.new()
	_frame.material_override = _frame_mat
	add_child(_frame)
	_glass = MeshInstance3D.new()
	_glass.position.y = FOOT
	_glass.material_override = _mat
	_glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glass)
	_frame.mesh = _cached("frame%d" % int(_bracket))
	_glass.mesh = _cached("glass")


func _process(dt: float) -> void:
	if manual or ship == null or not is_instance_valid(ship):
		return
	var st: Dictionary = ship.respawn_state()
	var want: float = st.progress if float(st.left) >= 0.0 else -1.0
	# The state comes twice a second: glide between, jump for a new person.
	if want < 0.0 or _p < 0.0 or want < _p - 0.05:
		_p = want
	else:
		_p = move_toward(_p, want, maxf(absf(want - _p) * 3.0, 0.01) * dt)
	set_state(st.why != "broken", _p, st.why != "unpowered")


## Seen from inside, the empty tank shows where a person will stand. Call it
## before the tank enters the tree.
func hollow() -> void:
	_hollow = true


## progress: 0..1 = someone is forming, -1 = nobody.
func set_state(working: bool, progress: float, energy := true) -> void:
	_mat.set_shader_parameter("broken", not working)
	_mat.set_shader_parameter("lit", 1.0 if energy else 0.0)
	_mat.set_shader_parameter("progress", clampf(progress, 0.0, 1.0) if working and progress >= 0.0 else -1.0)


static func _cached(key: String) -> Mesh:
	if not _cache.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if key.begins_with("glass"):
			_build_glass(st)
		else:
			_build_frame(st, key.ends_with("1"))
		_cache[key] = st.commit()
	return _cache[key]


static func _build_glass(st: SurfaceTool) -> void:
	var cyl := GLASS - R
	var prof: Array[Vector2] = [Vector2(R, 0.0), Vector2(R, cyl)]
	for a in range(1, 8):
		var t := a / 7.0 * PI / 2.0
		prof.append(Vector2(cos(t) * R, cyl + sin(t) * R))
	_lathe(st, prof, Color.WHITE)


static func _build_frame(st: SurfaceTool, bracket: bool) -> void:
	# The clamp: a wide dark foot, a paler collar that holds the glass.
	_lathe(st, [Vector2(R + 0.34, -0.10), Vector2(R + 0.34, 0.14), Vector2(R + 0.22, 0.26)] as Array[Vector2], DARK)
	_lathe(st, [Vector2(R + 0.22, 0.26), Vector2(R + 0.12, 0.28), Vector2(R + 0.12, FOOT + 0.06), Vector2(R - 0.02, FOOT + 0.06)] as Array[Vector2], STEEL)
	# Three claws up the glass and a hoop where the dome starts.
	var y := FOOT + GLASS - R
	for k in 3:
		var a := TAU * k / 3.0 + PI / 6.0
		var d := Vector3(cos(a), 0, sin(a)) * (R + 0.05)
		_bar(st, d + Vector3.UP * FOOT, d + Vector3.UP * y, 0.075, STEEL)
	_lathe(st, [Vector2(R + 0.01, y - 0.09), Vector2(R + 0.10, y - 0.07), Vector2(R + 0.10, y + 0.07), Vector2(R + 0.01, y + 0.09)] as Array[Vector2], STEEL)
	if bracket:
		for y2 in [0.10, 0.95]:
			_bar(st, Vector3(0, y2, R * 0.7), Vector3(0, y2, R + 0.60), 0.20, DARK)


## Surface of revolution round Y, profile from foot to top (outside face).
static func _lathe(st: SurfaceTool, prof: Array[Vector2], col: Color) -> void:
	for i in prof.size() - 1:
		var a := prof[i]
		var b := prof[i + 1]
		var t := (b - a).normalized()
		var n2 := Vector2(t.y, -t.x)
		for k in SEG:
			var q := []
			for w in [[a, k], [a, k + 1], [b, k + 1], [b, k]]:
				var an: float = TAU * float(w[1]) / SEG
				var dir := Vector3(cos(an), 0, sin(an))
				q.append([dir * w[0].x + Vector3.UP * w[0].y, (dir * n2.x + Vector3.UP * n2.y).normalized()])
			for j in [0, 1, 2, 0, 2, 3]:
				st.set_color(col)
				st.set_normal(q[j][1])
				st.add_vertex(q[j][0])


## A square bar from a to b, w wide.
static func _bar(st: SurfaceTool, a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var f := (b - a).normalized()
	var u := f.cross(Vector3.UP if absf(f.y) < 0.9 else Vector3.RIGHT).normalized() * w * 0.5
	var v := f.cross(u).normalized() * w * 0.5
	var ring := [u + v, -u + v, -u - v, u - v]
	for k in 4:
		var c0: Vector3 = ring[k]
		var c1: Vector3 = ring[(k + 1) % 4]
		var n := (c0 + c1).normalized()
		for p in [a + c0, b + c1, a + c1, a + c0, b + c0, b + c1]:
			st.set_color(col)
			st.set_normal(n)
			st.add_vertex(p)
	for p in [b + ring[0], b + ring[2], b + ring[1], b + ring[0], b + ring[3], b + ring[2]]:
		st.set_color(col)
		st.set_normal(f)
		st.add_vertex(p)

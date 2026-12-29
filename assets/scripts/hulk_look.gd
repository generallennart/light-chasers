class_name HulkLook
extends Node3D
## How a dead ship looks (specs/hulk-look-plan.md, passed by vision 23 Dec).
## Three readings, each told by shape and lightness, never by hue alone:
##   light pouring out of an opening   take it, and that opening is the way in
##   one dark piece                    the reactor lives but there is no way in
##   dark pieces drifting apart        the reactor is gone: scrap only
## On top of the first two, while the reactor runs hot (ship.wreck > 0): the
## plates round it glow and swell, quicker toward the blast. Shut down, the
## glow dies and only a calm, weaker light stands in the way in.
## A part rebuilt on a wreck shows as bare steel by itself.
## The rules are crew's. They call wear(ship, ways) on a wreck in one piece,
## set_ways() when a breach is cut, take_off(cockpit) after the change of team when somebody takes it, and
## char_all(node) on the pieces of a wreck without a reactor (groups()).

const SHAFT := 3.2          # cells, the length of the light outside
const SEG := 14
const SWELL := 1.2          # s, light coming up in a new opening
const COOL := 1.5           # s, the reactor's glow dying after the shut down
const SAFE_LIGHT := 0.6     # the light in the way in once safe (hot = 1)
const HOT_WAY := Color(1.0, 0.78, 0.55)     # light at the way in: hot
const SAFE_WAY := Color(1.0, 0.965, 0.90)   # and safe
const TAKE_TIME := 2.0      # s, the new team's colour runs over the hull

var ship: Node
var _open: MeshInstance3D
var _edge: MultiMeshInstance3D
var _shafts: MeshInstance3D
var _dead: Array[bool] = []   # parts already lost when it became a wreck
var _charred: PackedByteArray = []   # while the new colour runs: 1 = not reached yet
var _lit := 0.0
var glow := 1.0               # crew's rule (Hulk): swells while the reactor runs hot, 1 = steady
var _shown := -1.0
var _heat: MultiMeshInstance3D   # hull plates glowing round the reactor
var _halos: Array[MeshInstance3D] = []
var _hot := 0.0               # 0..1, comes and goes over COOL s
var _t := -1.0
var _from := Vector3.ZERO
var _far := 1.0

static var _mats := {}


static func wear(s: Node, way_list: Array) -> HulkLook:
	var h := HulkLook.new()
	h.name = "HulkLook"
	h.ship = s
	s.add_child(h)
	s._hulk = h
	for i in s.types.size():
		h._dead.append(s.ghost[i] == 1 or s.hp[i] <= 0.0)
	for n in s._meshes:
		char_all(n)
	if s._win:
		s._win.visible = false
	if s._sign:
		s._sign.redraw()
	if s._tank:
		char_all(s._tank)
	var whole := PackedInt32Array()
	for i in s.types.size():
		if not s.ghost[i]:
			whole.append(i)
	h._edge = FarHull.edge(s, whole)
	h.add_child(h._edge)
	h._make_heat(whole)
	if s._far_hull:
		s._far_hull.mark_all()
	h.set_ways(way_list)
	return h


## Only the light in the ways in, calm, on a ship that is no wreck (FindLook).
## It is no beacon: never seen from farther off than the ship (vision, 29 Dec).
const DOOR_FADES := Vector2(600.0, 1100.0)   # m
const DOOR_SPILL := 2.0   # cells: a longer one read as an engine burning (vision, 29 Dec)
static func door_light(s: Node, way_list: Array) -> HulkLook:
	var h := HulkLook.new()
	h.name = "DoorLight"
	h.ship = s
	for w: Dictionary in way_list:
		w["no_spill"] = Vector3i(w.dir) == Vector3i.BACK   # beside the engines it would be one
	h.set_ways(way_list)
	for mi: MeshInstance3D in [h._open, h._shafts]:
		var m := mi.material_override as ShaderMaterial
		m.shader = _in_fog(m.shader)
		m.set_shader_parameter("fades", DOOR_FADES)
	(h._open.material_override as ShaderMaterial).set_shader_parameter("min_px", 6.0)
	var spill := h._shafts.material_override as ShaderMaterial
	spill.set_shader_parameter("min_px", 0.0)
	spill.set_shader_parameter("keep", DOOR_SPILL / SHAFT)
	spill.set_shader_parameter("strength", 1.0)
	return h


## The same light, but dust and clouds swallow it as they do the ship.
static var _fogged := {}
static func _in_fog(from: Shader) -> Shader:
	if not _fogged.has(from):
		var s := Shader.new()
		s.code = from.code.replace("fog_disabled, ", "")
		_fogged[from] = s
	return _fogged[from]


## Both of them, for FxWarm: drawn once while the game loads.
static func fogged() -> Array:
	return [_in_fog(_shader_mat("res://assets/shaders/hulk_opening.gdshader").shader), _in_fog(_shader_mat("res://assets/shaders/hulk_shaft.gdshader").shader)]


## The reactors' glow: one draw call for the plates, one per reactor for the
## light round them (four at most).
func _make_heat(whole: PackedInt32Array) -> void:
	var hearts: Array[Vector4] = []
	for i in whole:
		if Defs.family(ship.types[i]) == "reactor" and ship.hp[i] > 0.0 and hearts.size() < 4:
			var at: Vector3 = ship.cell_pos(i)
			hearts.append(Vector4(at.x, at.y, at.z, clampf(ship.radius * 0.6, ship.CELL * 2.0, ship.CELL * 4.5)))
	if hearts.is_empty():
		return
	_heat = FarHull.edge(ship, whole)
	_heat.name = "Heat"
	var m: ShaderMaterial = _shader_mat("res://assets/shaders/hulk_heat.gdshader").duplicate()
	var hv := PackedVector4Array(hearts)
	while hv.size() < 4:
		hv.append(Vector4.ZERO)
	m.set_shader_parameter("heart", hv)
	_heat.material_override = m
	_heat.visible = false
	add_child(_heat)
	for h in hearts:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2, 2)
		q.mesh = qm
		var hm: ShaderMaterial = _shader_mat("res://assets/shaders/hulk_halo.gdshader").duplicate()
		hm.set_shader_parameter("size", h.w * 0.9)
		hm.set_shader_parameter("ship_r", ship.radius)
		q.material_override = hm
		q.position = Vector3(h.x, h.y, h.z)
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.extra_cull_margin = 60.0
		q.visible = false
		add_child(q)
		_halos.append(q)


## Every frame: the glow follows the clock, and is gone COOL s after the
## reactor is shut down.
func _show_heat(dt: float) -> void:
	var was := _hot
	_hot = move_toward(_hot, 1.0 if ship.wreck > 0.0 and _t < 0.0 else 0.0, dt / COOL)
	if _hot <= 0.0 and was <= 0.0:
		return
	var k := smoothstep(0.0, 1.0, _hot)
	var beat := k * (glow if ship.wreck > 0.0 else 1.0)
	for mi in [_heat] + _halos:
		if mi:
			mi.visible = k > 0.0
			(mi.material_override as ShaderMaterial).set_shader_parameter("lit", beat)
	for mi in [_open, _shafts]:
		(mi.material_override as ShaderMaterial).set_shader_parameter("warm_white", SAFE_WAY.lerp(HOT_WAY, k))


## Ways in, as [{"cell": Vector3i, "dir": Vector3i, "torn": bool}]: the ship's
## outer hatches and its open breaches that reach the outside.
static func ways(s: Node) -> Array:
	var out := []
	for k: Vector4i in ShipInterior.door_edges(s):
		if ShipInterior.is_hatch(k):
			out.append({"cell": Vector3i(k.x, k.y, k.z), "dir": ShipInterior.hatch_dir(k), "torn": false})
	for t: Vector3i in s.breaches:
		if s.breaches[t] >= 1.0:
			continue
		for d: Vector3i in [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK, Vector3i.FORWARD, Vector3i.UP, Vector3i.DOWN]:
			if not s.cell_owner.has(t + d):
				out.append({"cell": t, "dir": d, "torn": true})
				break
	return out


## The pieces a wreck without a reactor falls into: what still hangs together
## once the cells round the dead reactor are gone, or, if that leaves it whole,
## the two sides of a cut across its longest axis through the reactor.
static func groups(s: Node) -> Array:
	var heart := Vector3.ZERO
	var n_r := 0
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for i in s.types.size():
		var at: Vector3 = s.cell_pos(i)
		lo = lo.min(at)
		hi = hi.max(at)
		if Defs.family(s.types[i]) == "reactor":
			heart += at
			n_r += 1
	heart = heart / n_r if n_r > 0 else (lo + hi) * 0.5
	var ax := 2 if hi.z - lo.z >= hi.x - lo.x else 0
	# Never a sliver: each side keeps at least a third of the parts.
	var along := []
	for i in s.types.size():
		if not s.ghost[i]:
			along.append(s.cell_pos(i)[ax])
	along.sort()
	if along.size() >= 3:
		heart[ax] = clampf(heart[ax], along[along.size() / 3], along[along.size() * 2 / 3])
	var out := [PackedInt32Array(), PackedInt32Array()]
	for i in s.types.size():
		if s.ghost[i] or Defs.family(s.types[i]) == "reactor":
			continue
		var at2: Vector3 = s.cell_pos(i)
		# a ragged cut, not a saw's
		var across := at2.x if ax == 2 else at2.z
		var jag: float = sin(across * 1.9 + at2.y * 2.3) * 0.8 * float(s.CELL)
		out[0 if at2[ax] + jag < heart[ax] else 1].append(i)
	return out.filter(func(g): return g.size() > 0)


## Paint, lights and engines gone: charred plating in three close shades.
static func char_all(n: Node) -> void:
	if n is ThrusterPlume:
		_hide(n)
		return
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		mi.material_overlay = null   # the glowing cracks of a fresh hit are long cold
		var m := mi.material_override
		if m is BaseMaterial3D and (m as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			_hide(n)   # planned or lost parts, glass, glows
		elif m is BaseMaterial3D and (m as BaseMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
			_hide(n)   # lamps and glow strips
		elif m is ShaderMaterial and not mi.has_meta("hulk_was"):
			_hide(n)
		elif not mi.has_meta("hulk_was"):
			mi.set_meta("hulk_was", m)
			mi.material_override = _char_mat(absi(hash(mi.get_path())) % 3)
	elif n is GPUParticles3D or n is CPUParticles3D or n is Light3D:
		_hide(n)
	for c in n.get_children():
		char_all(c)


static func _hide(n: Node) -> void:
	if n is Node3D and (n as Node3D).visible:
		n.set_meta("hulk_hid", true)
		(n as Node3D).visible = false


static func _undo(n: Node) -> void:
	if n.has_meta("hulk_hid"):
		(n as Node3D).visible = true
		n.remove_meta("hulk_hid")
	if n.has_meta("hulk_was"):
		(n as MeshInstance3D).material_override = n.get_meta("hulk_was")
		n.remove_meta("hulk_was")
	for c in n.get_children():
		_undo(c)


## The ship painted part i afresh (its health changed): char it again, or show
## a part somebody rebuilt on the wreck in bare new steel, no paint, no lamp.
func repainted(i: int) -> void:
	if _t >= 0.0 or i >= ship._meshes.size():
		return
	char_all(ship._meshes[i])
	if _dead[i] and ship.hp[i] > 0.0 and ship.ghost[i] == 0:
		_steel(ship._meshes[i])
	if ship._far_hull:
		ship._far_hull.mark(i)


func _steel(n: Node) -> void:
	if n.has_meta("hulk_was"):
		(n as MeshInstance3D).material_override = _char_mat(3)
	for c in n.get_children():
		_steel(c)


static func _char_mat(k: int) -> StandardMaterial3D:
	if not _mats.has(k):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.albedo_color = [Color(0.105, 0.10, 0.098), Color(0.145, 0.14, 0.137), Color(0.19, 0.185, 0.18), Color(0.56, 0.57, 0.58)][k]
		m.roughness = 0.95 if k < 3 else 0.5
		m.metallic = 0.0 if k < 3 else 0.4
		Art.weather(m)
		_mats[k] = m
	return _mats[k]


static func _shader_mat(path: String) -> ShaderMaterial:
	if not _mats.has(path):
		var m := ShaderMaterial.new()
		m.shader = load(path)
		_mats[path] = m
	return _mats[path]


## The light swells up when the first way in appears (a breach cut into a
## closed wreck), so nothing flashes.
func set_ways(list: Array) -> void:
	if _open == null:
		_open = MeshInstance3D.new()
		_open.material_override = _shader_mat("res://assets/shaders/hulk_opening.gdshader").duplicate()
		_shafts = MeshInstance3D.new()
		_shafts.material_override = _shader_mat("res://assets/shaders/hulk_shaft.gdshader").duplicate()
		for mi in [_open, _shafts]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	if _open.mesh == null:
		_lit = 0.0
	_open.mesh = null
	_shafts.mesh = null
	if list.is_empty():
		return
	var cell: float = ship.CELL
	var op := SurfaceTool.new()
	op.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sh := SurfaceTool.new()
	sh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for w in list:
		var n := Vector3(w.dir)
		var u := n.cross(Vector3.UP if absf(n.y) < 0.5 else Vector3.RIGHT).normalized()
		var v := u.cross(n).normalized()
		var at: Vector3 = (Vector3(w.cell) + n * 0.5) * cell
		var col := Color(1.0 if w.torn else 0.0, fposmod(Vector3(w.cell).dot(Vector3(0.37, 0.61, 0.19)), 1.0), 0)
		var h := cell * 0.5
		var c := at + n * 0.07
		var p := [c - u * h - v * h, c + u * h - v * h, c + u * h + v * h, c - u * h + v * h]
		var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for k in [0, 2, 1, 0, 3, 2]:
			op.set_color(col)
			op.set_uv(uv[k])
			op.set_normal(n)
			op.set_tangent(Plane(u, 1.0 if n.cross(u).dot(v) > 0.0 else -1.0))
			op.add_vertex(p[k])
		if w.get("no_spill", false):
			continue
		# The shaft opens slowly; its sides are soft, so it needs no cap.
		var r0 := cell * 0.26
		var r1 := cell * 0.80
		var ln := cell * SHAFT
		for k in SEG:
			var ring := []
			for kk in [k, k + 1]:
				var a: float = TAU * kk / SEG
				ring.append(u * cos(a) + v * sin(a))
			var q := [[ring[0], 0.0], [ring[1], 0.0], [ring[1], 1.0], [ring[0], 1.0]]
			for j in [0, 1, 2, 0, 2, 3]:
				var t: float = q[j][1]
				sh.set_uv(Vector2(0, t))
				sh.set_normal(q[j][0])
				sh.set_tangent(Plane(n, 1.0))   # the shaft's own direction
				sh.add_vertex(at + n * (0.05 + ln * t) + q[j][0] * lerpf(r0, r1, t))
	_open.mesh = op.commit()
	_shafts.mesh = sh.commit()


## Taken: the light goes, and the ship's own colours (the new team's by now)
## run over the hull from `from` (the cockpit) outward, once.
func take_off(from: Vector3) -> void:
	for n in ship._meshes:
		char_all(n)   # the change of team lit the lamps again
	ship._hulk = null
	_charred.resize(ship._meshes.size())
	_charred.fill(1)
	_open.visible = false
	_shafts.visible = false
	_edge.visible = false
	_from = from
	_far = 1.0
	for n in ship._meshes:
		_far = maxf(_far, (n as Node3D).position.distance_to(from))
	_t = 0.0


func _process(dt: float) -> void:
	if _lit < 1.0 and _open.mesh != null:
		_lit = minf(1.0, _lit + dt / SWELL)
	_show_heat(dt)
	var now := smoothstep(0.0, 1.0, _lit) * glow * lerpf(SAFE_LIGHT, 1.0, smoothstep(0.0, 1.0, _hot))
	if _open.mesh != null and absf(now - _shown) > 0.004:
		_shown = now
		for mi in [_open, _shafts]:
			(mi.material_override as ShaderMaterial).set_shader_parameter("lit", now)
	if _t < 0.0:
		return
	_t += dt
	var reach := _far * _t / TAKE_TIME
	for i in ship._meshes.size():
		var n: Node3D = ship._meshes[i]
		if _charred[i] and (n.position.distance_to(_from) <= reach or _t >= TAKE_TIME):
			_charred[i] = 0
			_undo(n)
			ship._paint(i)   # its true state again: colour, damage, cracks
	if _t >= TAKE_TIME:
		if ship._win:
			ship._win.visible = true
		if ship._tank:
			_undo(ship._tank)
		queue_free()

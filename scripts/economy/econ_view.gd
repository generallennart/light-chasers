extends Node
## What every machine sees of the economy: mining beams, shrinking rocks,
## wrecks, the storage HUD and the shipyard panel (Y). Fed by the host's
## snapshots (Economy._snapshot) a few times a second.

const ShipScript := preload("res://scripts/combat/combat_ship.gd")
const EconHud := preload("res://scripts/economy/econ_hud.gd")

var econ: Node                     # Economy
var snap: Dictionary = {}
var _beam_nodes: Array = []
var _wreck_nodes: Dictionary = {}  # id -> Node3D
var _adopted: Dictionary = {}      # ids whose node Scrap moves
var _rock_dull: StandardMaterial3D
var _rock_mats: Dictionary = {}
var _rocks_dressed := false
var hud: Control
var _layer: CanvasLayer
var _headless := DisplayServer.get_name() == "headless"


func _ready() -> void:
	name = "View"
	if _headless:
		return
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	hud = EconHud.new()
	hud.view = self
	_layer.add_child(hud)
	_rock_dull = StandardMaterial3D.new()
	_rock_dull.albedo_color = Color("2c2a28")
	_rock_dull.roughness = 1.0
	for m in EconDefs.MATERIALS:
		var col: Color = EconDefs.MATERIALS[m].color
		_rock_mats[m] = WorldArt.rock_material(Color("6d6258").lerp(col, 0.35), Color.BLACK, false)
	_dress_rocks.call_deferred()
	var names := FindTags.new()
	names.view = self
	add_child(names)


## The host tells who unloaded what the load paid for (LoadPicture).
@rpc("authority", "call_remote", "reliable")
func load_paid(told: Array) -> void:
	if hud != null and told.size() == 3:
		hud.load_picture.show_load(told)


## What the team's store is short of for the next ship that fights (NextShip).
func next_ship(team: int) -> Dictionary:
	return NextShip.told(snap, team)


func arena() -> Node:
	return econ.arena


var _stud_mats := {}     # material -> its look and shape, one for all rocks
var _stud_meshes := {}
var _faces := {}        # a rock's mesh -> its faces, to stand the ore on
const RARE_PIECES := 11  # on a rock of rare matter
const RARE_BIG := 2.2    # so much bigger than a common stud
const CLUMPS := 5       # on a common rock
const CLUMP := 4        # pieces in each


## Rocks get a material look: Ferrite rocks carry little square studs, ice
## rocks small droplets and an amber tint. Shape is the cue, the muted tint
## only backs it up. Rock nodes are unit rocks scaled by their radius.
func _dress_rocks() -> void:
	var nodes: Array = arena().get("rock_nodes") if "rock_nodes" in arena() else []
	if nodes.size() != econ.rock_info.size():
		return
	_rocks_dressed = true
	for i in nodes.size():
		var rock: Node3D = nodes[i]
		var m: String = econ.rock_info[i].material
		if not EconDefs.MATERIALS.has(m) and not Items.is_rare(m):
			continue
		if m == "volatiles":
			for c in rock.get_children():
				if c is MeshInstance3D:
					c.material_override = _rock_mats[m]
		rock.set_meta("r0", rock.scale)
		var rng := RandomNumberGenerator.new()
		rng.seed = 77 + i
		dress(rock, m, float(arena().rocks[i][1]), rng)


## The ore on one rock.
func dress(rock: Node3D, m: String, radius: float, rng: RandomNumberGenerator) -> void:
	# Galaxy rocks hold a model with its own size and proportions; elsewhere
	# the node itself is a unit rock scaled by its radius.
	var body: Node3D = rock.get_child(0) if rock.get_child_count() > 0 else null
	var skin: Basis = body.transform.basis if body != null and body.name == "Rock" else Basis.IDENTITY
	var r: float = maxf(radius, 0.1)
	var unit: float = maxf(rock.scale.x, 0.1)
	# A rare rock wears a crown of big bright pieces, standing straight out, each
	# in the form of its sign in the store (OreForms): its outline alone tells it
	# from a common one, and from every other rare one.
	var rare: bool = Items.is_rare(m)
	var size := clampf(r * 0.22, 0.8, 3.0) / unit   # in the rock's own space
	var at: Array[Transform3D] = []
	if rare:
		# Spread evenly, so from any side some stand on the rim and some face you.
		var turn := rng.randf() * TAU
		for k in RARE_PIECES:
			var h := 1.0 - 2.0 * (k + 0.5) / RARE_PIECES
			var around := turn + k * 2.39996
			var spot: Vector3 = skin * Vector3(sqrt(1.0 - h * h) * cos(around), h, sqrt(1.0 - h * h) * sin(around)) * 0.92
			var stand := Basis(Quaternion(Vector3.UP, spot.normalized())) * Basis(Vector3.UP, rng.randf() * TAU)
			at.append(Transform3D(stand * Basis.from_scale(Vector3.ONE * size * RARE_BIG * (1.15 if k % 3 == 0 else rng.randf_range(0.7, 0.95))), spot))
	else:
		# Ore grows out of the stone in clumps: a big one half sunk in, small
		# ones leaning out round its foot, the bare stone between them.
		for k in CLUMPS:
			var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
			var foot := _ground(body, skin, dir)
			var up := foot.basis.y
			var turn := rng.randf() * TAU
			for q in CLUMP:
				var a := turn + TAU * q / (CLUMP - 1) + rng.randf_range(-0.4, 0.4)
				var out := (foot.basis.x * cos(a) + foot.basis.z * sin(a)) * (0.0 if q == 0 else 1.0)
				var big := size * (1.2 if q == 0 else rng.randf_range(0.45, 0.8))
				var lean := (up + out * rng.randf_range(0.3, 0.7)).normalized()
				var stand := Basis(Quaternion(Vector3.UP, lean)) * Basis(Vector3.UP, rng.randf() * TAU)
				var tall := 1.25 if q == 0 else 1.0
				at.append(Transform3D(stand * Basis.from_scale(Vector3(big, big * tall, big)), foot.origin + out * size * 1.15 + lean * big * 0.05))
	rock.add_child(_studs(m, at, size * unit * (4.0 if rare else 1.4)))


## Bright ore, on the uncut rock and in its pieces (Asteroids).
static func stud_look(m: String, cut := false) -> Material:
	if Items.is_rare(m):
		var c: Color = EconDefs.ore_info(m).color.srgb_to_linear()
		var rare := ShaderMaterial.new()
		rare.shader = preload("res://assets/shaders/rare_ore.gdshader")
		var pale: Color = EconDefs.ore_info(m).color.lightened(0.2).srgb_to_linear()
		rare.set_shader_parameter("colour", Vector3(pale.r, pale.g, pale.b))
		rare.set_shader_parameter("glow", Vector3(c.r, c.g, c.b))
		rare.set_shader_parameter("cut", 1.0 if cut else 0.0)
		return rare
	if cut:   # pale whatever its hue: an eye that sees no hue finds it on every rock
		var stud := ShaderMaterial.new()
		stud.shader = preload("res://assets/shaders/ore_stud.gdshader")
		stud.set_shader_parameter("colour", EconDefs.ore_info(m).color)
		return stud
	var mat := StandardMaterial3D.new()
	mat.albedo_color = EconDefs.ore_info(m).color.lightened(0.1)
	mat.emission_enabled = true
	mat.emission = EconDefs.ore_info(m).color
	mat.emission_energy_multiplier = 0.15
	return mat


## Where the stone's face is in that direction, in the rock's own space; its
## normal is the basis' y.
func _ground(body: Node3D, skin: Basis, dir: Vector3) -> Transform3D:
	var at: Vector3 = skin * dir * 0.9
	var up := at.normalized()
	var stone: MeshInstance3D = body as MeshInstance3D
	if stone == null and body != null and body.get_child_count() > 0:
		stone = body.get_child(0) as MeshInstance3D   # a galaxy rock holds its model one level down
	if stone != null and stone.mesh != null:
		var mesh: Mesh = stone.mesh
		if not _faces.has(mesh):
			_faces[mesh] = mesh.generate_triangle_mesh()
		var far := mesh.get_aabb().size.length()
		var hit: Dictionary = (_faces[mesh] as TriangleMesh).intersect_ray(dir * far, -dir) if _faces[mesh] != null else {}
		if not hit.is_empty():
			at = body.transform * (hit.position as Vector3)
			up = (body.transform.basis.inverse().transposed() * (hit.normal as Vector3)).normalized()
			if up.dot(at) < 0.0:
				up = -up
			up = (up + at.normalized()).normalized()   # never flat along a steep face
	return Transform3D(Basis(Quaternion(Vector3.UP, up)), at)


## A rock's studs in one piece. One by one they were 800 pieces to draw in an
## ordinary system. From so far off that the longest is under a pixel they rest.
func _studs(m: String, at: Array[Transform3D], longest: float) -> MultiMeshInstance3D:
	if not _stud_mats.has(m):
		_stud_mats[m] = stud_look(m)
		var mesh: Mesh
		if m == "ferrite":
			mesh = BoxMesh.new()
			mesh.size = Vector3.ONE
		elif Items.is_rare(m):
			mesh = OreForms.of(m)
		else:
			mesh = SphereMesh.new()
			mesh.radius = 0.5
			mesh.height = 1.4
			mesh.radial_segments = 12
			mesh.rings = 6
		_stud_meshes[m] = mesh
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _stud_meshes[m]
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i])
	var studs := MultiMeshInstance3D.new()
	studs.multimesh = mm
	studs.material_override = _stud_mats[m]
	studs.visibility_range_end = longest * 2500.0
	studs.name = "Studs"
	studs.set_meta("stud", true)
	return studs


## What changed of the host's snapshot (Economy.view_part).
@rpc("authority", "call_remote", "reliable")
func receive_part(part: Dictionary) -> void:
	receive(snap.merged(part, true))


## Snapshot from the host (Economy._snapshot).
func receive(data: Dictionary) -> void:
	snap = data
	if not multiplayer.is_server():
		econ.refresh_rock_info()
		PostGround.take_ruins(arena(), data.get("ruins", []))
		WarheadDock.told = "on" if data.get("war", {}).get("on", false) else "off"
		var fabs: Dictionary = data.get("fabs", {})
		for id in arena().ships:
			var fs: Node = arena().ships[id]
			if fabs.has(id):
				fs.set_meta("fabs", fabs[id])
			elif fs.has_meta("fabs"):
				fs.remove_meta("fabs")
			FabGear.unpack(fs, data.get("gear", {}).get(id, []))
		var amounts: PackedFloat32Array = data.get("rocks", PackedFloat32Array())
		for i in mini(amounts.size(), econ.rock_info.size()):
			econ.rock_info[i].amount = amounts[i]
	_update_rocks()
	FieldPosts.receive(arena().ships, data)
	Roof.receive(arena().ships, data)
	_run_crates(data.get("crates", {}))
	if not _headless:
		for id in arena().ships:
			FabGear.show(arena().ships[id])


var crates := {}       # ship -> its CrateRun, or null without a screen, while its load goes ashore
var crates_seen := 0   # runs so far (tests)

## A ship's load goes ashore: crates cross for as long as the host says so.
func _run_crates(now: Dictionary) -> void:
	for id in crates.keys():
		if not now.has(id):
			if is_instance_valid(crates[id]):
				crates[id].stop()
			crates.erase(id)
	for id in now:
		if crates.has(id):
			continue
		var s: Node = arena().ships.get(id)
		var b: Node = arena().ships.get(now[id][0])
		if s != null and b != null:
			crates_seen += 1
			if "--crates-test=client" in OS.get_cmdline_user_args():
				print("CRATES run of %s (%d) t %.1f %s" % [s.design.name, id, snap.t, now[id]])
			crates[id] = null if _headless else CrateRun.start(s, b, now[id][1])


func _update_rocks() -> void:
	if _headless or not _rocks_dressed:
		return
	var nodes: Array = arena().rock_nodes
	for i in nodes.size():
		var r: Dictionary = econ.rock_info[i]
		var rock: Node3D = nodes[i]
		var start: float = float(r.get("start", r.get("max_amount", r.amount)))
		if start <= 0.0 or rock == null or rock.has_meta("chunked"):
			continue
		var frac: float = clampf(r.amount / start, 0.0, 1.0)
		# Mined rocks shrink, and an empty one turns dull and loses its studs.
		rock.scale = rock.get_meta("r0", Vector3.ONE) * lerpf(0.55, 1.0, pow(frac, 0.5))
		if frac <= 0.001 and not rock.has_meta("dull"):
			rock.set_meta("dull", true)
			for c in rock.get_children():
				if c.has_meta("stud"):
					c.visible = false
				elif c is MeshInstance3D:
					c.material_override = _rock_dull


func _process(_delta: float) -> void:
	if _headless:
		return
	_draw_beams()
	for id in _wreck_nodes:
		if not _adopted.has(id):
			_wreck_nodes[id].rotate_y(0.02 * _delta)


# --- Mining beams ---------------------------------------------------------------

## The beam itself, 1 m long along its Y axis; "color" on its material is the light's.
static func beam_look() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0   # mining_beam.gdshader gives it its width
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 8
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/shaders/mining_beam.gdshader")
	mi.material_override = mat
	return mi


func _draw_beams() -> void:
	var list: Array = snap.get("beams", [])
	while _beam_nodes.size() < list.size():
		var mi := beam_look()
		# A few chips drift off where it bites, slowly: fast sparks mean a hit.
		var fx := CPUParticles3D.new()
		fx.local_coords = false
		fx.amount = 8
		fx.lifetime = 1.8
		fx.spread = 50.0
		fx.direction = Vector3.UP
		fx.initial_velocity_min = 1.5
		fx.initial_velocity_max = 3.5
		fx.gravity = Vector3.ZERO
		fx.angle_max = 360.0
		fx.scale_amount_min = 0.5
		fx.scale_amount_max = 1.2
		var small := Curve.new()
		small.add_point(Vector2(0.0, 1.0))
		small.add_point(Vector2(0.6, 0.9))
		small.add_point(Vector2(1.0, 0.0))
		fx.scale_amount_curve = small
		var pm := PrismMesh.new()
		pm.size = Vector3(0.34, 0.3, 0.26)
		var pmat := StandardMaterial3D.new()
		pmat.vertex_color_use_as_albedo = true
		pmat.roughness = 1.0
		pmat.emission_enabled = true
		pmat.emission = Color(0.25, 0.25, 0.25)
		pm.material = pmat
		fx.mesh = pm
		add_child(fx)
		mi.set_meta("fx", fx)
		add_child(mi)
		_beam_nodes.append(mi)
	for k in _beam_nodes.size():
		var mi: MeshInstance3D = _beam_nodes[k]
		_beam_one(k, mi, list)
		var spark: CPUParticles3D = mi.get_meta("fx")
		if spark.emitting != mi.visible:
			spark.emitting = mi.visible
	_draw_bites()


func _beam_one(k: int, mi: MeshInstance3D, list: Array) -> void:
	var fx: CPUParticles3D = mi.get_meta("fx")
	if k >= list.size():
		mi.visible = false
		return
	var b: Array = list[k]
	var s = arena().ships.get(b[0])
	if s == null or b[1] >= s.cells.size():
		mi.visible = false
		return
	var from: Vector3 = s.global_transform * s.cell_pos(b[1])
	var to: Vector3
	var col: Color
	if b[2] == "rock":
		if b[3] >= arena().rocks.size():
			mi.visible = false
			return
		to = arena().rocks[b[3]][0]
		to = to + (from - to).normalized() * arena().rocks[b[3]][1] * 0.8
		if b.size() > 4:
			to = b[4]   # the chunk being cut
		col = EconDefs.ore_info(econ.rock_info[b[3]].material).color
	else:
		if not _wreck_nodes.has(b[3]):
			mi.visible = false
			return
		to = _wreck_nodes[b[3]].global_position
		col = Color("d8d4c8")
	var len := from.distance_to(to)
	if len < 0.5:
		mi.visible = false
		return
	mi.visible = true
	# Steady and muted, grains of ore run home along it: a weapon's never do.
	var mat: ShaderMaterial = mi.material_override
	mat.set_shader_parameter("color", Color(col.lightened(0.35), 0.5))
	mat.set_shader_parameter("len", len)
	mi.global_position = (from + to) * 0.5
	var up := (to - from).normalized()
	var side := up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
	mi.global_basis = Basis(side, up * len, side.cross(up))
	fx.global_position = to
	fx.direction = (from - to).normalized()
	fx.color = col.lightened(0.35)
	_bite(mi, to + (from - to).normalized() * 0.5)


## The hot spots: [where, heat 0..1]. One under each beam, and those it has moved
## on from, which cool where they are.
const BITES := 48
const COOL := 1.6      # s
var _bites: Array = []
var _bite_mm: MultiMesh


func _bite(mi: Node, at: Vector3) -> void:
	var b: Array = mi.get_meta("bite", [])
	if b.is_empty() or b[1] <= 0.0 or (b[0] as Vector3).distance_to(at) > 1.0:
		b = [at, 0.05]
		mi.set_meta("bite", b)
		_bites.append(b)
		if _bites.size() > BITES:
			_bites.pop_front()
	b[0] = at
	b[1] = minf(b[1] + get_process_delta_time() * (1.0 / COOL + 2.0), 1.0 + get_process_delta_time() / COOL)


func _draw_bites() -> void:
	if _bites.is_empty() and (_bite_mm == null or _bite_mm.visible_instance_count == 0):
		return
	if _bite_mm == null:
		_bite_mm = MultiMesh.new()
		_bite_mm.transform_format = MultiMesh.TRANSFORM_3D
		_bite_mm.use_custom_data = true
		var q := QuadMesh.new()
		q.size = Vector2.ONE * 2.0
		_bite_mm.mesh = q
		_bite_mm.instance_count = BITES
		var node := MultiMeshInstance3D.new()
		node.multimesh = _bite_mm
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://assets/shaders/mining_bite.gdshader")
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 16384.0
		add_child(node)
	for b: Array in _bites:
		b[1] -= get_process_delta_time() / COOL
	_bites = _bites.filter(func(b): return b[1] > 0.0)
	_bite_mm.visible_instance_count = _bites.size()
	for i in _bites.size():
		_bite_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, _bites[i][0]))
		_bite_mm.set_instance_custom_data(i, Color(_bites[i][1], 0, 0, 0))


# --- Wrecks ----------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func wreck_added(id: int, pos: Vector3, radius: float, cells: Array, basis: Basis, hull := "", sys := -1) -> void:
	if hull != "":
		FindBody.add(econ.arena, id, Transform3D(basis, pos), hull, sys)
	if _headless or _wreck_nodes.has(id):
		return
	var root := Node3D.new()
	root.name = "Wreck%d" % id
	add_child(root)
	root.global_position = pos
	root.global_basis = basis
	root.set_meta("radius", radius)   # HandCut looks for it under the crosshair
	# Broken ship parts, not crates (vision): real part models, half of them
	# the charred, bitten wreck stub and half a scorched grey body (its paint
	# burnt off), plus a torn plate or spar here and there. Silhouettes say
	# "ship": nozzles, gun drums, plating.
	var rng := RandomNumberGenerator.new()
	rng.seed = id
	if hull != "":   # a find: the ship it was, in two halves, and a few bits round them
		root.add_child(BrokenHull.make(hull, id))
		cells = _bits_round(radius, rng)
	var whole := 20 if hull == "" else 0   # so many pieces are drawn with all their parts
	var loose := cells.is_empty()
	if loose:
		# No hull given (spilled cargo, drill scrap): a small knot of torn parts.
		cells.append(Vector3i.ZERO)
		for k in 4:
			cells.append(Vector3i(rng.randi_range(-1, 1), rng.randi_range(-1, 1), rng.randi_range(-1, 1)))
	var n_c := 0
	for c in cells:
		n_c += 1
		if n_c > 2 and rng.randf() < 0.3:
			continue  # Bits of the ship are simply gone.
		var at: Vector3 = (Vector3(c) * 1.15 + Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3))) * ShipScript.CELL
		var rot := Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		# Every wreck shows at least one engine and one gun: the shapes that say
		# "this was a ship" at a glance.
		var type: String = "thruster" if n_c == 1 else ("cannon" if n_c == 2 else _scrap_type(rng))
		# The real part (body, bare metal, gun barrel), team paint gone: what is
		# left of a ship. Past the first two, half are the charred wreck stub.
		# Big wrecks (finds): past 20 pieces each one is a single charred stub
		# mesh (draw calls), the first 20 already say what it was.
		var holder: Node3D
		if n_c > whole:
			var st := MeshInstance3D.new()
			var ms: Dictionary = Art.meshes(type)
			st.mesh = ms.wreck if ms.wreck else ms.body
			st.material_override = _charred()
			holder = st
		else:
			var part: Dictionary = Art.make_part(type, -1, _scorched_metal(), Vector3.ZERO, Art.native(type), false)
			holder = part.root
			if part.glow:
				part.glow.visible = false   # dead: no lights
			if part.get("wreck") and n_c > 2 and rng.randf() < 0.5:
				Art.set_wrecked(part, true)
				part.wreck.material_override = _charred()
		holder.position = at
		holder.rotation = rot
		# One cell across at most, whatever the part's native size (a 2x2 hold
		# would otherwise read as one huge blank box).
		var nat: Vector3i = Art.native(type)
		holder.scale = Vector3.ONE * ShipScript.CELL * rng.randf_range(0.85, 1.0) / float(maxi(nat.x, maxi(nat.y, nat.z)))
		root.add_child(holder)
		if n_c <= whole and rng.randf() < 0.45:
			# A torn hull plate or a bent frame spar hanging off it.
			var pl := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var spar := rng.randf() < 0.4
			bm.size = (Vector3(0.12, 0.12, rng.randf_range(0.9, 1.5)) if spar else Vector3(rng.randf_range(0.6, 1.0), 0.06, rng.randf_range(0.5, 0.9))) * ShipScript.CELL
			pl.mesh = bm
			pl.material_override = _scorched_metal()
			pl.position = at + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * ShipScript.CELL
			pl.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
			root.add_child(pl)
	var tag := wreck_tag(radius)
	root.add_child(tag)
	# In a galaxy match the declutter shows it (flat, placed) from its next
	# rescan; until then it waits hidden, never raw over another ship.
	var gx = econ.arena.get("galaxy") if econ and econ.get("arena") else null
	if gx and gx.get("_label_scan_t") != null:
		tag.visible = false
		tag.set_meta("declutter_hidden", true)
		gx._label_scan_t = -10.0
	_wreck_nodes[id] = root


## Cells for a few loose parts round a broken hull, in its own space.
static func _bits_round(radius: float, rng: RandomNumberGenerator) -> Array:
	var out := []
	for k in 3:
		var way := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)).normalized()
		out.append(Vector3i((way * radius * rng.randf_range(0.35, 0.7) / ShipScript.CELL / 1.15).round()))
	return out


## The wreck's name tag: on the wreck itself (QA r16: high above it, it
## stood over your own ship next to it), a world label the galaxy declutter
## places clear of ship plates and the HUD like any other.
static func wreck_tag(radius: float) -> Label3D:
	var tag := Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, radius * 0.25, 0)
	tag.font_size = 48
	tag.modulate = Color("d8d4c8", 0.8)
	tag.name = "Tag"
	tag.text = "SCRAP"   # WRECK = a hull you can take (hud-voice)
	tag.add_to_group("world_labels")   # galaxy declutter places it (clarity)
	return tag


## The tag of the wreck nearest to a place, null when none is that near.
func tag_near(at: Vector3, reach: float) -> Label3D:
	var best: Node3D = null
	for n: Node3D in _wreck_nodes.values():
		var d := n.global_position.distance_to(at)
		if d < reach and n.has_node("Tag"):
			reach = d
			best = n
	return best.get_node("Tag") if best != null else null


const SCRAP_MACHINES := ["thruster", "reactor", "cannon", "laser", "rocket", "shield", "pd", "scanner"]


func _scrap_type(rng: RandomNumberGenerator) -> String:
	# Machines first: nozzles, gun drums and shield rings say "ship" from any
	# side; plain hull and armour blocks read as crates on their own.
	var r := rng.randf()
	if r < 0.22:
		return "hull"
	if r < 0.32:
		return "armor"
	return SCRAP_MACHINES[rng.randi() % SCRAP_MACHINES.size()]


static var _char_mat: StandardMaterial3D
## The wreck stub's char, grey (not brown), a faint ember in its bite.
static func _charred() -> StandardMaterial3D:
	if _char_mat == null:
		_char_mat = StandardMaterial3D.new()
		_char_mat.vertex_color_use_as_albedo = true
		_char_mat.albedo_color = Color(0.3, 0.3, 0.31)
		_char_mat.roughness = 0.9
		_char_mat.emission_enabled = true
		_char_mat.emission = Color(1.0, 0.4, 0.12)
		_char_mat.emission_energy_multiplier = 0.08
	return _char_mat


static var _scorch_mat: StandardMaterial3D
## Bare grey metal, paint burnt off, sooty: reads as ship metal (not rock,
## not crate brown) in colour and in grey.
static func _scorched_metal() -> StandardMaterial3D:
	if _scorch_mat == null:
		_scorch_mat = StandardMaterial3D.new()
		_scorch_mat.vertex_color_use_as_albedo = true
		_scorch_mat.albedo_color = Color(0.42, 0.43, 0.45)
		_scorch_mat.roughness = 0.6
		_scorch_mat.metallic = 0.35
		# A little self-light: the shadow side still shows its shape (space has
		# one sun), like the old wreck boxes had.
		_scorch_mat.emission_enabled = true
		_scorch_mat.emission = Color("d8d4c8")
		_scorch_mat.emission_energy_multiplier = 0.06
		_scorch_mat.rim_enabled = true
		_scorch_mat.rim = 0.4
		Art.weather(_scorch_mat)
	return _scorch_mat


@rpc("authority", "call_local", "reliable")
func wreck_removed(id: int) -> void:
	FindBody.drop(econ.arena, id)
	if not econ.arena.scraps.is_empty():
		Scrap.drop_wreck(econ.arena, id)
	if _wreck_nodes.has(id):
		_wreck_nodes[id].queue_free()
		_wreck_nodes.erase(id)
		_adopted.erase(id)


## A piece of a dead ship (Scrap) is this wreck's picture.
func adopt_wreck(id: int, node: Node3D) -> void:
	_wreck_nodes[id] = node
	_adopted[id] = true


func wreck_value(id: int) -> float:
	var w = snap.get("wrecks", {}).get(id)
	return w[2] if w else 0.0


var answers: Array[bool] = []   # guard: what this PC was answered
signal answered(done: bool, why: String)   # why: the host's words when refused
var _last_notice := ""


## A press of yours was carried out, or refused.
@rpc("authority", "call_local", "reliable")
func pressed(done: bool) -> void:
	answers.append(done)
	if done:
		Sfx.ui("deal_done", Sfx.level("deal_done") + 4.0)   # ui() takes 4 off
	else:
		Sfx.refused()
	answered.emit(done, "" if done else _last_notice)
	_last_notice = ""


@rpc("authority", "call_local", "reliable")
func unnotice(text: String) -> void:
	var ctl = econ.arena.controller
	if ctl:
		ctl.plates.drop(text)


@rpc("authority", "call_local", "reliable")
func notice(text: String) -> void:
	_last_notice = text
	var ctl = econ.arena.controller
	if ctl:
		ctl.said.emit(text)   # the strip over the builder says it too
	if hud:
		hud.notice(text)

class_name BuilderArt
## Builder visuals (art thread): parts seen with their roof off, deck-slice
## looks and thruster exhaust cones. All nodes are in UNIT CELLS like
## Art.make_part, so the builder scales them by its cell size the same way.
##
##   BuilderArt.cutaway(type, team, facing, footprint) -> Node3D
##       the part as a room: deck plating, low walls, its machinery and
##       floor icon (same look as the in-game interiors).
##   BuilderArt.deck_look(node, state)   0 current, 1 above (ghost), 2 below (dim)
##   BuilderArt.deck_material(state)     the material deck_look uses
##   BuilderArt.exhaust_cone(length_cells, blocked) -> Node3D (along +Z)

const T := Unit.CELL   # interior tile in metres (one unit: CombatShip.CELL)
const LOW_WALL := 0.75  # walls cut at hip height, so you see into the room

static var _wall_mat: StandardMaterial3D
static var _floor_mats: Dictionary = {}
static var _deck_mats: Dictionary = {}


static func cutaway(type: String, team: int, facing := Vector3.ZERO, footprint := Vector3i.ONE) -> Node3D:
	var root := Node3D.new()
	root.name = "Cutaway"
	var inner := Node3D.new()            # metres; scaled to unit cells below
	inner.scale = Vector3.ONE / T
	root.add_child(inner)
	var fx := maxi(footprint.x, 1)
	var fz := maxi(footprint.z, 1)
	var f := Defs.family(type)
	if f in ["hull", "armor"]:
		# Structure: a solid block, cut at hip height (armour = heavy plates).
		var sk := HullSkin.meshes("armor" if f == "armor" else "hull", HullSkin.SQUARE if HullSkin.sloped else 0, 0)
		for k in 2:
			var mi := MeshInstance3D.new()
			mi.mesh = sk[k]
			mi.material_override = Art.body_material(Clarity.hull(team)) if k == 0 else Art.metal_material(team)
			mi.scale = Vector3(T * fx, LOW_WALL + 0.3, T * fz)
			mi.position.y = -T / 2.0 + (LOW_WALL + 0.3) / 2.0
			inner.add_child(mi)
		return root
	var y0 := -T / 2.0                    # floor of the cell
	var acc: Color = RoomArt.accent(type)
	# deck plating, one tile per cell
	for i in fx:
		for j in fz:
			var fl := MeshInstance3D.new()
			fl.mesh = InteriorSkin.floor_plates(T, i + j)
			fl.material_override = _floor_mat(acc)
			fl.position = Vector3((i - (fx - 1) / 2.0) * T, y0, (j - (fz - 1) / 2.0) * T)
			inner.add_child(fl)
	# low walls around the footprint, with the team trim on top
	var hx := fx * T / 2.0
	var hz := fz * T / 2.0
	for side in [[Vector3(0, y0, -hz + 0.06), fx * T, 0.0], [Vector3(0, y0, hz - 0.06), fx * T, 0.0],
			[Vector3(-hx + 0.06, y0, 0), fz * T, PI / 2.0], [Vector3(hx - 0.06, y0, 0), fz * T, PI / 2.0]]:
		var wl := MeshInstance3D.new()
		wl.mesh = InteriorSkin.wall(side[1], LOW_WALL)
		wl.material_override = _wall()
		wl.position = side[0]
		wl.rotation.y = side[2]
		inner.add_child(wl)
		var trim := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(side[1], 0.05, 0.14)
		trim.mesh = bm
		trim.material_override = _trim(team)
		trim.position = side[0] + Vector3(0, LOW_WALL + 0.025, 0)
		trim.rotation.y = side[2]
		inner.add_child(trim)
	# the machinery, turned with the part
	var turned := absf(facing.x) > 0.5 and absf(facing.x) > absf(facing.z)
	var foot := Vector2i(fz, fx) if turned else Vector2i(fx, fz)
	var mach: Dictionary = RoomArt.machine(type, foot, RoomArt.metal(team), Clarity.hull(team))
	var node: Node3D = mach.root
	node.position.y = y0
	if facing.length() > 0.5 and absf(facing.y) < 0.9:
		node.rotation.y = atan2(-facing.x, -facing.z)
	if foot == Vector2i(1, 1):
		node.scale = Vector3.ONE * 1.12
	inner.add_child(node)
	var icon: Dictionary = RoomArt.floor_icon(type, 1.25 if fx * fz == 1 else 2.0)
	icon.root.name = "FloorSign"
	icon.root.position = Vector3(-T * 0.18 * fx, y0 + 0.02, T * 0.22 * fz)
	inner.add_child(icon.root)
	return root


## Deck slicing: 0 = the deck you edit (as is), 1 = a deck above (faint
## see-through ghost, so it never hides the deck you work on), 2 = a deck
## below (dimmed and desaturated, still readable as context).
static func deck_material(state: int) -> Material:
	if _deck_mats.has(state):
		return _deck_mats[state]
	var m: StandardMaterial3D = null
	match state:
		1:
			m = StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color = Color(0.75, 0.85, 1.0, 0.12)
			m.cull_mode = BaseMaterial3D.CULL_BACK
			m.no_depth_test = false
			m.render_priority = 1
			var edge := StandardMaterial3D.new()        # outline so ghost parts keep their shape
			edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			edge.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			edge.albedo_color = Color(0.75, 0.85, 1.0, 0.35)
			edge.cull_mode = BaseMaterial3D.CULL_FRONT
			edge.grow = true
			edge.grow_amount = 0.02
			m.next_pass = edge
		2:
			m = StandardMaterial3D.new()
			m.vertex_color_use_as_albedo = true
			m.albedo_color = Color(0.32, 0.33, 0.36)
			m.roughness = 0.9
		_:
			return null
	_deck_mats[state] = m
	return m


## Applies a deck look to every mesh under node (state 0 restores).
static func deck_look(node: Node, state: int) -> void:
	var mat := deck_material(state)
	for mi in node.find_children("*", "GeometryInstance3D", true, false):
		if mi is MeshInstance3D or mi is Sprite3D or mi is Label3D:
			if mi is MeshInstance3D:
				if state == 0:
					if mi.has_meta("own_mat"):
						mi.material_override = mi.get_meta("own_mat")
				else:
					if not mi.has_meta("own_mat"):
						mi.set_meta("own_mat", mi.material_override)
					mi.material_override = mat
			else:
				mi.visible = state != 1
		if mi is GeometryInstance3D:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if state == 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for l in node.find_children("*", "Light3D", true, false):
		l.visible = state == 0


## Exhaust cone of a thruster, pointing along +Z from the nozzle (unit cells).
## Allowed: warm translucent flame. Blocked: cold blue-white with dark stripes
## (not colour alone: the stripes say "blocked" to every eye).
static func exhaust_cone(length_cells: float, blocked := false) -> Node3D:
	var root := Node3D.new()
	root.name = "Exhaust"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 14
	var rings := 8
	var r0 := 0.32
	var r1 := 0.5
	for k in rings:
		var z0 := length_cells * k / rings
		var z1 := length_cells * (k + 1) / rings
		var a0 := 1.0 - float(k) / rings
		var a1 := 1.0 - float(k + 1) / rings
		var stripe := blocked and k % 2 == 1
		for s in seg:
			var t0 := TAU * s / seg
			var t1 := TAU * (s + 1) / seg
			var ra := lerpf(r0, r1, float(k) / rings)
			var rb := lerpf(r0, r1, float(k + 1) / rings)
			var p := [Vector3(cos(t0) * ra, sin(t0) * ra, z0), Vector3(cos(t1) * ra, sin(t1) * ra, z0),
				Vector3(cos(t1) * rb, sin(t1) * rb, z1), Vector3(cos(t0) * rb, sin(t0) * rb, z1)]
			var c0 := Color(1, 1, 1, a0 * 0.55)
			var c1 := Color(1, 1, 1, a1 * 0.55)
			if stripe:
				c0 = Color(0.05, 0.05, 0.08, 0.7)
				c1 = c0
			for v in [[p[0], c0], [p[1], c0], [p[2], c1], [p[0], c0], [p[2], c1], [p[3], c1]]:
				st.set_color(v[1])
				st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(0.7, 0.85, 1.0) if blocked else Color(1.0, 0.72, 0.38)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	if blocked:   # a bold X where the exhaust hits the hull
		for a in [PI / 4.0, -PI / 4.0]:
			var bar := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.9, 0.12, 0.04)
			bar.mesh = bm
			var xm := StandardMaterial3D.new()
			xm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			xm.albedo_color = Color(0.95, 0.97, 1.0)
			xm.no_depth_test = true
			bar.material_override = xm
			bar.position = Vector3(0, 0, length_cells)
			bar.rotation.z = a
			root.add_child(bar)
	return root


static func _floor_mat(acc: Color) -> StandardMaterial3D:
	var key := acc.to_html()
	if not _floor_mats.has(key):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.albedo_color = Color(0.4, 0.39, 0.37).lerp(acc, 0.18)
		m.roughness = 0.6
		m.metallic = 0.3
		_floor_mats[key] = m
	return _floor_mats[key]


static func _wall() -> StandardMaterial3D:
	if _wall_mat == null:
		_wall_mat = StandardMaterial3D.new()
		_wall_mat.vertex_color_use_as_albedo = true
		_wall_mat.albedo_color = Color(0.34, 0.35, 0.37)
		_wall_mat.roughness = 0.7
	return _wall_mat


static func _trim(team: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Clarity.hull(team)
	m.emission_enabled = true
	m.emission = Clarity.glow(team)
	m.emission_energy_multiplier = 0.4
	return m

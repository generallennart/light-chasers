extends Control
class_name Globe
## SENSOR GLOBE: a real 3D snow globe that gives a camera-free overview of the
## fight. Your ship is the white dart in the middle of a glass sphere. The disc
## through it is the system plane (level, north marked). The globe turns with
## your ship's heading, never with your camera, so gunners, pilots and players
## who struggle with 3D cameras all read the same picture: ahead is the far
## side, behind is the near side, above/below hang on stems to the plane.
##
## Rendered in its own little 3D world (own_world_3d SubViewport), lit, with
## glass and depth, so it reads as an object on your console.
##
## Colour-blind safe (deuteranopia/protanopia): team is shown by SHAPE first
## (allies balls, enemies spiky octahedra, you a white dart), colour second
## (sky blue vs orange). Above the plane = solid stem, below = dotted stem.
## Lock = yellow ring + LOCK text. Aim lines are beads flowing toward their
## target with a cone at the end. Click a contact to lock it.
## F8: small / big. F9: heading-up / north-up.

const RANGE := 600.0          # m shown inside the sphere; farther = on the glass
const SENSOR_RANGE := 1500.0  # what our ship detects (scanners/nebulae later)
const ELEV := 0.68            # radians the globe is seen from above
const ALLY := Color("56b4e9")
const ENEMY := Color("e66a00")
const LOCK := Clarity.TARGET
const WARN := Color("ffffff")
const BEADS := 600
const LABEL_PX := 0.0022              # size of one font pixel in the globe

static var big := false
## SIMPLE view starts without the globe (one view per job); F8 brings it.
static var off_in_simple := false
static var north_up := false

var arena: Node
var controller: Node
var _taken: Array[Rect2] = []   # screen boxes of the words already placed in this frame
var _hits: Array = []         # [screen pos, radius, ship] for clicks
var _mine: Node

var _box: SubViewportContainer
var _vp: SubViewport
var _cam: Camera3D
var _root: Node3D
var _you: MeshInstance3D
var _sun: MeshInstance3D
var _beads: MultiMeshInstance3D
var _caption: Label
var _zones: Array = []         # rings of strange warheads' zones
var _contacts := {}           # ship_id -> {node, body, ring, label, stem, pad, mat}
var _letters: Array = []      # Label3D of N, E, S, W
var _cones: Array = []
var _oct: ArrayMesh
var _ghosts: Array = []       # extra radar copies of enemies in Tangled space
var _ball: SphereMesh


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box = SubViewportContainer.new()
	_box.stretch = true
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_2X   # laptop budget (G: LoL-on-low machines)
	if Quality.low():
		_vp.msaa_3d = Viewport.MSAA_DISABLED
	_box.add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var sun_light := DirectionalLight3D.new()
	sun_light.rotation = Vector3(-0.9, 0.5, 0.0)
	sun_light.light_energy = 1.1
	_vp.add_child(sun_light)
	_cam = Camera3D.new()
	_cam.fov = 34.0
	_cam.position = Vector3(0.0, sin(ELEV), cos(ELEV)) * 3.6
	_vp.add_child(_cam)
	_cam.look_at(Vector3.ZERO, Vector3.UP)
	_build_glass()
	_root = Node3D.new()
	_vp.add_child(_root)
	_build_plane()
	_you = MeshInstance3D.new()
	var dart := PrismMesh.new()
	dart.size = Vector3(0.06, 0.11, 0.025)
	_you.mesh = dart
	_you.material_override = _mat(Color.WHITE, 0.6)
	_root.add_child(_you)
	_sun = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	_sun.mesh = sm
	var sun_mat := StandardMaterial3D.new()
	sun_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sun_mat.albedo_color = Color(1, 0.95, 0.7)
	sun_mat.no_depth_test = true
	sun_mat.render_priority = 10
	_sun.material_override = sun_mat
	_root.add_child(_sun)
	_beads = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := SphereMesh.new()
	bm.radius = 0.012
	bm.height = 0.024
	bm.radial_segments = 8
	bm.rings = 4
	mm.mesh = bm
	mm.instance_count = BEADS
	mm.visible_instance_count = 0
	_beads.multimesh = mm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.vertex_color_use_as_albedo = true
	_beads.material_override = bmat
	_root.add_child(_beads)
	_oct = _octahedron()
	_ball = SphereMesh.new()
	_ball.radius = 1.0
	_ball.height = 2.0
	_caption = Label.new()
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	_caption.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_caption.add_theme_constant_override("outline_size", 4)
	# On a dark plate: over a star the outline alone was thin.
	var cap_plate := StyleBoxFlat.new()
	cap_plate.bg_color = Color(0.02, 0.03, 0.06, 0.82)
	cap_plate.content_margin_left = 5
	cap_plate.content_margin_right = 5
	cap_plate.content_margin_top = 1
	cap_plate.content_margin_bottom = 2
	cap_plate.set_corner_radius_all(3)
	_caption.add_theme_stylebox_override("normal", cap_plate)
	add_child(_caption)


func _mat(col: Color, glow: float, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = glow
	m.roughness = 0.35
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _shader_mat(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


func _build_glass() -> void:
	# Dark inside (back faces) so contacts read against any background.
	var inner := MeshInstance3D.new()
	var s1 := SphereMesh.new()
	s1.radius = 1.0
	s1.height = 2.0
	inner.mesh = s1
	inner.material_override = _shader_mat("shader_type spatial; render_mode unshaded, cull_front, depth_draw_never;\nvoid fragment(){ ALBEDO = vec3(0.0,0.03,0.07); ALPHA = 0.72; }")
	_vp.add_child(inner)
	# Glass shell: fresnel rim, nearly clear in the middle.
	var glass := MeshInstance3D.new()
	var s2 := SphereMesh.new()
	s2.radius = 1.02
	s2.height = 2.04
	glass.mesh = s2
	glass.material_override = _shader_mat("shader_type spatial; render_mode unshaded, cull_back, depth_draw_never;\nvoid fragment(){ float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5); ALBEDO = vec3(0.75,0.9,1.0); ALPHA = 0.03 + 0.55 * f; }")
	glass.sorting_offset = 10.0
	_vp.add_child(glass)
	# Foot: the globe sits on a little stand.
	var foot := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.32
	cy.bottom_radius = 0.42
	cy.height = 0.08
	foot.mesh = cy
	foot.position = Vector3(0, -1.03, 0)
	var fm := _mat(Color(0.12, 0.13, 0.16), 0.0)
	fm.roughness = 1.0
	fm.metallic_specular = 0.0
	foot.material_override = fm
	_vp.add_child(foot)


func _build_plane() -> void:
	var disc := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.98
	cy.bottom_radius = 0.98
	cy.height = 0.004
	cy.radial_segments = 64
	disc.mesh = cy
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.albedo_color = Color(0.55, 0.75, 1.0, 0.09)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc.material_override = dm
	_root.add_child(disc)
	for r in [0.98, 0.66, 0.33]:
		var ring := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = r - 0.006
		t.outer_radius = r + 0.006
		t.rings = 64
		ring.mesh = t
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.albedo_color = Color(1, 1, 1, 0.45 if r > 0.9 else 0.2)
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring.material_override = rm
		_root.add_child(ring)
	# Cross lines N-S and E-W on the plane.
	for yaw in [0.0, PI / 2.0]:
		var bar := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(0.006, 0.003, 1.96)
		bar.mesh = bx
		bar.rotation.y = yaw
		var m2 := StandardMaterial3D.new()
		m2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m2.albedo_color = Color(1, 1, 1, 0.14)
		m2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bar.material_override = m2
		_root.add_child(bar)
	for e in [["N", Vector3(0, 0, -1)], ["E", Vector3(1, 0, 0)], ["S", Vector3(0, 0, 1)], ["W", Vector3(-1, 0, 0)]]:
		var l := Label3D.new()
		l.text = e[0]
		var is_n: bool = e[0] == "N"
		l.font_size = 56 if is_n else 36
		l.pixel_size = 0.0022
		l.outline_size = 14
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 20
		l.outline_render_priority = 19
		l.modulate = Color(1, 1, 1, 1.0 if is_n else 0.6)
		l.position = e[1] * 0.86 + Vector3(0, 0.01, 0)
		_root.add_child(l)
		_letters.append(l)


## Octahedron (spiky diamond) for enemies, flat shaded.
func _octahedron() -> ArrayMesh:
	var v := [Vector3(0, 1.3, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(0, -1.3, 0)]
	var faces := [[0, 2, 1], [0, 3, 2], [0, 4, 3], [0, 1, 4], [5, 1, 2], [5, 2, 3], [5, 3, 4], [5, 4, 1]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in faces:
		for i in f:
			st.add_vertex(v[i])
	st.generate_normals()
	return st.commit()


func diameter() -> float:
	var d := (520.0 if big else 300.0) * clampf(Clarity.panel_scale(), 0.8, 1.5) / 1.15
	if big and is_inside_tree():
		# Never cover your HUD and the ship bar underneath.
		var h := get_viewport().get_visible_rect().size.y
		d = minf(d, h - 290.0 * Clarity.panel_scale() - 130.0)
		if Clarity.bar_h > 0.0:
			d = minf(d, h - Clarity.bar_h - 12.0 - (12.0 + Clarity.top_reserved) - 6.0)
		return maxf(d, small_diameter(h))
	if not big and is_inside_tree():
		return small_diameter(get_viewport().get_visible_rect().size.y)
	return maxf(d, 200.0)


## The normal globe. Laptop screens (1280x720, 1366x768): it shrinks with the
## screen height so the left column still fits. The ship bar ends under it.
static func small_diameter(h: float, scale := Clarity.panel_scale()) -> float:
	return maxf(minf(300.0 * clampf(scale, 0.8, 1.5) / 1.15, h * 0.34), 200.0)


## Ships our sensors see. For now everything within SENSOR_RANGE; later
## stealth, nebulae and scanner modules change this list.
func sensed() -> Array:
	var out := []
	for id in arena.ships:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		if s.alive and s != _mine and (Clarity.in_sight(_mine, s) or _tangle_seen(s)):
			out.append(s)
	return out


## Wrecks our sensors see (vision 23 Dec: near a wreck the globe is where you
## look). In a galaxy the team's shared list, else the globe's own range.
func wrecks() -> Array:
	var gal = arena.get("galaxy")
	if gal != null:
		return gal.wrecks_seen.get(_mine.team, []).map(func(id: int): return arena.ships.get(id)).filter(func(w): return Hulk.is_wreck(w) and w != _mine and Clarity.here(w))
	return arena.ships.values().filter(func(w): return Hulk.is_wreck(w) and w != _mine and Clarity.in_sight(_mine, w) and w.global_position.distance_to(_mine.global_position) <= SENSOR_RANGE)


const HEX_R := 0.085
var _hex: ArrayMesh
var _map_hud: GDScript = load("res://scripts/galaxy/galaxy_hud.gd")   # loaded late: it leans on the match, which leans on this

## The map's two half outlines, turned to the viewer: a dark line, a grey one on it.
func _hex_mesh() -> ArrayMesh:
	if _hex != null:
		return _hex
	_hex = ArrayMesh.new()
	for ink in [[Color(0, 0, 0), 0.052, 11], [Hulk.MARK_COL.lightened(0.2), 0.024, 12]]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for half: PackedVector2Array in _map_hud.wreck_halves(Vector2.ZERO, 8.0):
			for poly in Geometry2D.offset_polyline(half, ink[1] * 0.5 * 8.0 / HEX_R, Geometry2D.JOIN_MITER, Geometry2D.END_BUTT):
				for i in Geometry2D.triangulate_polygon(poly):
					st.add_vertex(Vector3(poly[i].x, -poly[i].y, 0.0) * HEX_R / 8.0)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = ink[0]
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = true
		m.render_priority = ink[2]
		st.set_material(m)
		st.commit(_hex)
	return _hex


## Where your team saw a cloaked ship last (CloakWords): a pale ring, no ship.
var _lost := {}   # ship id -> ring with its words

func _draw_lost() -> void:
	var there := {}
	for l in CloakWords.lost(arena, _mine.team):
		var id: int = l[0].ship_id
		there[id] = true
		if not _lost.has(id):
			var ring := MeshInstance3D.new()
			var tor := TorusMesh.new()
			tor.inner_radius = 0.8
			tor.outer_radius = 0.75
			ring.mesh = tor
			ring.material_override = _mat(CloakWords.INK, 0.9)
			_root.add_child(ring)
			var lab := Label3D.new()
			lab.pixel_size = 0.0022
			lab.outline_size = 12
			lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lab.no_depth_test = true
			lab.top_level = true
			lab.modulate = CloakWords.INK
			lab.render_priority = 30
			lab.outline_render_priority = 29
			ring.add_child(lab)
			_lost[id] = ring
		var n: MeshInstance3D = _lost[id]
		n.visible = true
		n.position = _place((l[1] as Vector3) - _mine.global_position)
		n.global_basis = _up_to((_cam.global_position - n.global_position).normalized()).scaled(Vector3.ONE * 0.1)
		var words: Label3D = n.get_child(0)
		words.text = CloakWords.last(l[0], l[3]) if big else "LAST SEEN"
		words.font_size = 34 if big else 38
		words.global_transform = Transform3D(Basis.IDENTITY, n.global_position)
		words.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_set_words(words, n.global_position, 58.0, false)
	for id in _lost:
		if not there.has(id):
			_lost[id].visible = false


## Tangled space: sensors pick up every ship in the same tangle (G: easy
## to spot, but shown 0-8 times).
func _tangle_seen(s: Node) -> bool:
	var gal = arena.get("galaxy")
	return gal != null and gal.contact_echoes(_mine.global_position, s) != null


## Globe frame: yaw from your heading (or north), plane always level.
func _frame() -> Basis:
	if north_up:
		return Basis.IDENTITY
	var fwd: Vector3 = -_mine.global_basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	return Basis.looking_at(fwd.normalized(), Vector3.UP)


## World offset from your ship -> point in the unit globe (world axes;
## _root turns it into heading-up). Distance is square-root compressed so
## near ships get room. Beyond RANGE: on the glass.
func _place(rel: Vector3) -> Vector3:
	var d := rel.length()
	if d < 0.01:
		return Vector3.ZERO
	return rel / d * sqrt(minf(d / RANGE, 1.0)) * 0.92


func _process(_delta: float) -> void:
	var me: Dictionary = controller.my()
	_mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0), controller.watched()))
	visible = _mine != null and me.get("walk", 0) == 0 and not (Clarity.simple() and off_in_simple) \
		and not (Clarity.modal_rect.size.x > 0.0 and Clarity.modal_rect.intersects(get_global_rect()))   # whole or not at all beside the yard
	if not visible:
		return
	var d := diameter()
	size = Vector2(d, d + 20.0)
	_box.position = Vector2.ZERO
	_box.size = Vector2(d, d)
	_caption.position = Vector2(1, d)
	_caption.visible = Clarity.informed   # focused HUD: key hints on Tab
	_caption.text = "SENSORS %s   F8 %s   F9 %s" % [Clarity.metres(RANGE), "smaller" if big else "bigger", "heading-up" if north_up else "north-up"]
	_update_scene()


func _update_scene() -> void:
	var frame := _frame()
	_root.basis = frame.inverse()
	_you.basis = _mine.global_basis.orthonormalized() * Basis(Vector3.RIGHT, -PI / 2.0)
	var to_sun: Vector3 = -_mine.global_position
	to_sun.y = 0.0
	_sun.visible = to_sun.length() > 1.0
	if _sun.visible:
		_sun.position = to_sun.normalized() * 1.13
	var t := Time.get_ticks_msec() / 1000.0
	var my_team: int = _mine.team
	var locked = arena.ships.get(_mine.target_id)
	var cards: Array = controller._split.cards if controller._split else []
	var shooters: Dictionary = controller._fx.shooters
	var contacts := sensed()
	var seen := {}
	var pos_of := {_mine.ship_id: Vector3.ZERO}
	var mm := _beads.multimesh
	var nb := 0
	_hits.clear()
	var gal = arena.get("galaxy")
	var ng := 0
	for s in contacts:
		# Tangled space folds the sensors: the same enemy shows 0-8 times.
		var echoes = null
		if gal != null and s.team != my_team:
			echoes = gal.contact_echoes(_mine.global_position, s)
		if echoes != null and (echoes as Array).is_empty():
			continue
		seen[s.ship_id] = true
		var c: Dictionary = _contact(s)
		var rel: Vector3 = s.global_position - _mine.global_position
		if echoes != null:
			rel = (echoes[0] as Vector3) - _mine.global_position
			for k in range(1, echoes.size()):
				var gh := _ghost(ng)
				ng += 1
				gh.visible = true
				gh.position = _place((echoes[k] as Vector3) - _mine.global_position)
				gh.scale = Vector3.ONE * (0.06 + clampf(s.radius, 3.0, 40.0) * 0.002)
				gh.rotation.y = t * 1.2
				var gm: StandardMaterial3D = gh.material_override
				gm.albedo_color = Clarity.ship_glow(s)
				gm.emission = Clarity.ship_glow(s)
		var p := _place(rel)
		var rim := rel.length() > RANGE
		pos_of[s.ship_id] = p
		var friend: bool = s.team == my_team
		var col := Clarity.ship_glow(s)
		var node: Node3D = c.node
		node.position = p
		var sz: float = 0.06 + clampf(s.radius, 3.0, 40.0) * 0.002
		var body: MeshInstance3D = c.body
		var trader := Sides.is_trader(s)   # unarmed: a hollow dot
		body.mesh = _ball if friend else _hollow() if trader else _oct
		body.material_override = c.mat   # a rebuilt wreck is a ship again
		body.scale = Vector3.ONE * sz
		body.rotation = Vector3(0.0, 0.0 if friend else t * 1.2, 0.0)
		if trader:
			body.global_basis = _up_to((_cam.global_position - node.global_position).normalized()).scaled(Vector3.ONE * sz)
		var mat: StandardMaterial3D = c.mat
		mat.albedo_color = Color(col, 0.45 if rim else 1.0)
		mat.emission = col
		mat.emission_energy_multiplier = 0.35 if rim else 0.9
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if rim else BaseMaterial3D.TRANSPARENCY_DISABLED
		# Lock: a thick yellow ring that spins, plus the word LOCK.
		var ring: MeshInstance3D = c.ring
		ring.visible = s == locked
		ring.scale = Vector3.ONE * (sz * 2.4)
		if ring.visible:
			# Always a full circle facing you (a flat ring seen edge-on vanishes).
			var to_cam: Vector3 = (_cam.global_position - node.global_position).normalized()
			ring.global_basis = _up_to(to_cam).scaled(Vector3.ONE * (sz * 2.4))
		# Nearly lost: the broken ring of its name plate. Never on an echo.
		var crack: MeshInstance3D = c.crack
		crack.visible = cracked(_mine, s, echoes)
		if crack.visible:
			crack.mesh = _crack_mesh(friend)
			crack.global_basis = _up_to((_cam.global_position - node.global_position).normalized()).scaled(Vector3.ONE * sz)
		nb = _stem(c, p, rim, col, nb)
		# Label: card number, ! for ships shooting at you, details when big.
		var lab: Label3D = c.label
		var n_card := cards.find(s)
		var tag := str(n_card + 1) if n_card >= 0 else ""
		if big:
			tag = ("%s %s · %s" % [tag, Sides.named(s), Clarity.metres(rel.length())]).strip_edges()
		if shooters.has(s.ship_id):
			tag = "! " + tag
		if s == locked:
			tag = (tag + "  LOCK") if big else tag.get_slice(" ", 0) if shooters.has(s.ship_id) else ""   # small: the ring says it
		lab.text = tag
		lab.position = Vector3.ZERO
		lab.modulate = Color(1, 1, 1, 0.75 + 0.25 * sin(t * 10.0)) if shooters.has(s.ship_id) else Color(1, 1, 1, 0.9)
		lab.font_size = 34 if big else 40
		node.visible = true
		var sp := _cam.unproject_position(node.global_position)
		_hits.append([sp, maxf(16.0, sz * 260.0 * (diameter() / 300.0)), s])
	# Wrecks: the system map's broken grey hexagon and the same words.
	for w in wrecks():
		seen[w.ship_id] = true
		var cw: Dictionary = _contact(w)
		var relw: Vector3 = w.global_position - _mine.global_position
		var pw := _place(relw)
		cw.node.position = pw
		cw.node.visible = true
		cw.crack.visible = false
		var hex: MeshInstance3D = cw.body
		hex.mesh = _hex_mesh()
		hex.material_override = null
		hex.scale = Vector3.ONE
		hex.rotation = Vector3.ZERO
		var ringw: MeshInstance3D = cw.ring
		ringw.visible = w == locked
		if ringw.visible:
			ringw.global_basis = _up_to((_cam.global_position - cw.node.global_position).normalized()).scaled(Vector3.ONE * HEX_R * 1.7)
		nb = _stem(cw, pw, relw.length() > RANGE, Hulk.MARK_COL, nb)
		var labw: Label3D = cw.label
		labw.text = (_map_hud.wreck_words(w) + "  " + Clarity.metres(relw.length()) if big else Hulk.word(w)) \
			+ ("  LOCK" if w == locked else "")   # small: its mark in the world has the clock
		labw.position = Vector3.ZERO
		labw.modulate = Hulk.MARK_COL.lightened(0.35)
		labw.font_size = 38 if big else 46
		_hits.append([_cam.unproject_position(cw.node.global_position), 16.0, w])
	# Words never lie on each other: ships first (they stand first in _hits), then wrecks, then places last seen.
	_taken.clear()
	for h in _hits:
		var c2: Dictionary = _contacts[h[2].ship_id]
		var signs: Array[Rect2] = []   # the others' signs: words lie on them only when a ship has no other place
		for q in _hits:
			if q[2] != h[2]:
				signs.append(Rect2(q[0], Vector2.ZERO).grow(11.0))
		_set_words(c2.label, c2.node.global_position, 58.0 if Hulk.is_wreck(h[2]) else 26.0, h[2] == locked or not Hulk.is_wreck(h[2]), signs)
	_draw_lost()
	for k in range(ng, _ghosts.size()):
		(_ghosts[k] as Node3D).visible = false
	# Hide contacts that are gone.
	for id in _contacts.keys():
		if not seen.has(id):
			(_contacts[id].node as Node3D).visible = false
	_draw_zones()
	# Aim lines: beads flowing from shooter to target, cone at the end.
	var nc := 0
	for s in [_mine] + contacts:
		var tid: int = s.target_id
		if tid == 0 or not pos_of.has(tid) or not pos_of.has(s.ship_id):
			continue
		var at_me: bool = tid == _mine.ship_id
		var mine_line: bool = s == _mine
		if not big and not at_me and not mine_line:
			continue
		var col := LOCK if mine_line else (WARN if at_me else Clarity.ship_glow(s))
		var a: Vector3 = pos_of[s.ship_id]
		var b: Vector3 = pos_of[tid]
		var len := a.distance_to(b)
		if len < 0.05:
			continue
		var dir := (b - a) / len
		var end := b - dir * 0.08
		var gap := 0.06
		var phase := fposmod(t * 0.25, gap)
		var w := 1.0 if (at_me or mine_line) else 0.6
		var x := phase
		while x < len - 0.1 and nb < BEADS:
			mm.set_instance_transform(nb, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * w), a + dir * x))
			mm.set_instance_color(nb, col)
			nb += 1
			x += gap
		var cone := _cone(nc)
		nc += 1
		cone.visible = true
		cone.position = end
		cone.basis = _up_to(dir).scaled(Vector3.ONE * w)
		(cone.material_override as StandardMaterial3D).albedo_color = col
	for k in range(nc, _cones.size()):
		(_cones[k] as Node3D).visible = false
	mm.visible_instance_count = nb


## Stem to the plane: solid above, dotted below; pad where it meets.
## Returns how many beads are used.
func _stem(c: Dictionary, p: Vector3, rim: bool, col: Color, nb: int) -> int:
	var stem: MeshInstance3D = c.stem
	var pad: MeshInstance3D = c.pad
	var h := p.y
	var show_stem: bool = not rim and absf(h) > 0.02
	pad.visible = show_stem
	stem.visible = show_stem and h > 0.0
	if not show_stem:
		return nb
	pad.position = Vector3(0, -h, 0)
	(pad.material_override as StandardMaterial3D).albedo_color = col
	stem.scale = Vector3(1, absf(h), 1)
	stem.position = Vector3(0, -h / 2.0, 0)
	(stem.material_override as StandardMaterial3D).albedo_color = col
	if h < 0.0:
		for k in int(absf(h) / 0.045):
			if nb >= BEADS:
				break
			_beads.multimesh.set_instance_transform(nb, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.7), p + Vector3(0, 0.045 * (k + 1), 0)))
			_beads.multimesh.set_instance_color(nb, col)
			nb += 1
	return nb


## Basis whose +Y points along dir.
func _up_to(dir: Vector3) -> Basis:
	var side := dir.cross(Vector3.FORWARD if absf(dir.z) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(side, dir, side.cross(dir)).orthonormalized()


func _cone(i: int) -> MeshInstance3D:
	while _cones.size() <= i:
		var m := MeshInstance3D.new()
		var cy := CylinderMesh.new()
		cy.top_radius = 0.0
		cy.bottom_radius = 0.035
		cy.height = 0.08
		cy.radial_segments = 10
		m.mesh = cy
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.material_override = mat
		_root.add_child(m)
		_cones.append(m)
	return _cones[i]


func _ghost(i: int) -> MeshInstance3D:
	while _ghosts.size() <= i:
		var g := MeshInstance3D.new()
		g.mesh = _oct
		g.material_override = _mat(Color.WHITE, 0.9)
		_root.add_child(g)
		_ghosts.append(g)
	return _ghosts[i]


## Strange warheads' zones: a ring where each one is, as wide as it is from
## here, in the haze's violet; round you while you are inside.
func _draw_zones() -> void:
	var zs: Array = StrangeZone.near(_mine, StrangeZone.NEAR)
	while _zones.size() < zs.size():
		var m := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.84
		tor.outer_radius = 0.75
		m.mesh = tor
		m.material_override = _mat(ArtFx.STRANGE_TINT, 1.0)
		_root.add_child(m)
		_zones.append(m)
	for i in _zones.size():
		var m: MeshInstance3D = _zones[i]
		m.visible = i < zs.size()
		if not m.visible:
			continue
		var rel: Vector3 = zs[i].global_position - _mine.global_position
		var d := rel.length()
		var r: float = zs[i].radius
		var dir := rel / d if d > 0.01 else Vector3.FORWARD
		m.position = _place(rel) if d > r else Vector3.ZERO
		var wide := maxf((_place(dir * (d + r)).length() - _place(dir * maxf(d - r, 0.0)).length()) * 0.5, 0.07) if d > r else _place(dir * r).length()
		m.global_basis = _up_to((_cam.global_position - m.global_position).normalized()).scaled(Vector3.ONE * wide)


## Its own eyes see it, at its true place: an echo tells nobody how a ship fares.
static func cracked(mine: Node, s: Node, echoes: Variant) -> bool:
	return echoes == null and NearEnd.weak(s) and Clarity.in_sight(mine, s)


var _ring_dot: TorusMesh
func _hollow() -> TorusMesh:
	if _ring_dot == null:
		_ring_dot = TorusMesh.new()
		_ring_dot.inner_radius = 0.42
		_ring_dot.outer_radius = 0.75
		_ring_dot.rings = 20
		_ring_dot.ring_segments = 8
	return _ring_dot


const CRACK_WIDE := 1.4   # times the ship's sign (vision, 24 Dec: rings three times as wide made one white knot)
var _cracks := {}

## NearEnd.broken as a flat mesh, facing +Y; your own team's is heavier.
func _crack_mesh(own: bool) -> ArrayMesh:
	if _cracks.has(own):
		return _cracks[own]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := 0.12 if own else 0.08
	var mid := CRACK_WIDE - half_w - 0.05   # its outer edge; the lock's ring outside it stays the heaviest
	for half in 2:
		var from := NearEnd.CRACK + PI * half + NearEnd.GAP
		var off := Vector2.from_angle(NearEnd.CRACK + PI / 2.0 + PI * half) * 0.05
		for k in 12:
			var a := from + (PI - 2.0 * NearEnd.GAP) * k / 12.0
			var b := from + (PI - 2.0 * NearEnd.GAP) * (k + 1) / 12.0
			var q := []
			for e: Array in [[a, mid - half_w], [a, mid + half_w], [b, mid + half_w], [b, mid - half_w]]:
				var v: Vector2 = off + Vector2.from_angle(e[0]) * e[1]
				q.append(Vector3(v.x, 0.0, v.y))
			for i in [0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2]:   # both faces
				st.set_normal(Vector3.UP)
				st.add_vertex(q[i])
	_cracks[own] = st.commit()
	return _cracks[own]


func _contact(s: Node) -> Dictionary:
	if _contacts.has(s.ship_id):
		return _contacts[s.ship_id]
	var node := Node3D.new()
	_root.add_child(node)
	var body := MeshInstance3D.new()
	var mat := _mat(Color.WHITE, 0.9)
	body.material_override = mat
	node.add_child(body)
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.86
	tor.outer_radius = 0.75
	ring.mesh = tor
	ring.material_override = _mat(LOCK, 1.2)
	node.add_child(ring)
	var crack := MeshInstance3D.new()
	crack.visible = false
	crack.material_override = _mat(NearEnd.SIGN_INK, 0.9)
	node.add_child(crack)
	var stem := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.006
	cy.bottom_radius = 0.006
	cy.height = 1.0
	cy.radial_segments = 6
	stem.mesh = cy
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stem.material_override = sm
	node.add_child(stem)
	var pad := MeshInstance3D.new()
	var pt := TorusMesh.new()
	pt.inner_radius = 0.022
	pt.outer_radius = 0.032
	pad.mesh = pt
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pad.material_override = pm
	node.add_child(pad)
	var lab := Label3D.new()
	lab.pixel_size = 0.0022
	lab.outline_size = 12
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.no_depth_test = true
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.offset = Vector2(26, 10)
	lab.render_priority = 30
	lab.outline_render_priority = 29
	lab.font_size = 40
	node.add_child(lab)
	var c := {"node": node, "body": body, "ring": ring, "crack": crack, "stem": stem, "pad": pad, "label": lab, "mat": mat}
	_contacts[s.ship_id] = c
	return c


## Where words drawn in the globe lie on screen. Offset in font pixels, y up,
## as Label3D counts it; centred for the compass letters.
func text_box(at: Vector3, txt: String, fs: int, off: Vector2, centred: bool) -> Rect2:
	var depth: float = -(_cam.global_transform.affine_inverse() * at).z
	var k: float = _box.size.y / (2.0 * tan(deg_to_rad(_cam.fov) * 0.5) * maxf(depth, 0.1)) * LABEL_PX
	var w: float = ThemeDB.fallback_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var h: float = fs * 0.76   # height of capitals and digits
	var x: float = off.x - (w * 0.5 if centred else 0.0)
	return Rect2(_cam.unproject_position(at) + Vector2(x, -off.y - h * 0.5) * k, Vector2(w, h) * k)


## Screen boxes of N, E, S and W as they stand now.
func letter_boxes() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for l: Label3D in _letters:
		out.append(text_box(_root.global_transform * l.position, l.text, l.font_size, Vector2.ZERO, true))
	return out


## The places a sign's words may stand in, best first: right of it, further
## right, left, then up to three rows up or down.
func _places(txt: String, fs: int, dx: float) -> Array[Vector2]:
	var left: float = -2.0 * dx - ThemeDB.fallback_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var out: Array[Vector2] = [Vector2.ZERO, Vector2(84, 0), Vector2(left, 0)]
	for row in [-1, 1, -2, 2, -3, 3]:
		out.append(Vector2(0, 46 * row))
		out.append(Vector2(left, 46 * row))
	return out


## Number of the first place on the globe's picture that is clear of the
## compass letters (audit 23 Dec, "1 LOCK" over N) and of the words in
## `taken`; `was` is tried first, so words do not hop about. -1 = no room.
func label_place(at: Vector3, txt: String, fs: int, dx: float, taken: Array[Rect2], was := 0) -> int:
	var places := _places(txt, fs, dx)
	var picture: Rect2 = _cam.get_viewport().get_visible_rect()
	var closed := letter_boxes() + taken
	for n: int in [was] + range(places.size()):
		var box := text_box(at, txt, fs, Vector2(dx, 10) + places[n], false).grow(1.0)
		if picture.encloses(box) and not closed.any(func(r: Rect2) -> bool: return r.intersects(box)):
			return n
	return -1


func label_offset(at: Vector3, txt: String, fs: int, dx := 26.0, taken: Array[Rect2] = []) -> Vector2:
	return Vector2(dx, 10) + _places(txt, fs, dx)[maxi(label_place(at, txt, fs, dx, taken), 0)]


## Puts a sign's words in their place. With no room a wreck or a place last
## seen keeps only its sign; `must` = a ship's or your target's words stay.
func _set_words(lab: Label3D, at: Vector3, dx: float, must: bool, signs: Array[Rect2] = []) -> void:
	lab.visible = lab.text != ""
	if not lab.visible:
		return
	var was := int(lab.get_meta("place", 0))
	var n := label_place(at, lab.text, lab.font_size, dx, _taken + signs, was)
	if n < 0 and must:
		n = label_place(at, lab.text, lab.font_size, dx, _taken, was)
	lab.visible = n >= 0 or must
	lab.set_meta("place", maxi(n, 0))
	if lab.visible:
		lab.offset = Vector2(dx, 10) + _places(lab.text, lab.font_size, dx)[maxi(n, 0)]
		_taken.append(text_box(at, lab.text, lab.font_size, lab.offset, false))


## Click a contact: lock it (anyone aboard). Returns true if handled.
func click(screen: Vector2) -> bool:
	if not visible:
		return false
	var local := screen - global_position
	var best = null
	var best_d := INF
	for h in _hits:
		var dd: float = local.distance_to(h[0])
		if dd <= h[1] and dd < best_d and h[2].team != _mine.team:
			best = h[2]
			best_d = dd
	if best != null:
		controller._call("lock_target", [_mine.ship_id, best.ship_id])
		return true
	return false

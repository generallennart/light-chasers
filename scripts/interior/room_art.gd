class_name RoomArt
## FTL-style rooms (G 2026-12-09: "having a thruster in the thruster room is
## not quite correct, look at how FTL does this and copy it"). A room shows
## the MACHINERY that runs its system, never the part as seen from outside:
## the engine room has a drive block with pipes, a gun room its loader and
## ammo rack, the shield room an emitter orb. A big FTL-style ICON on the
## floor names the system and shows its state:
##   OK      system icon in the system's colour
##   BROKEN  white WRENCH, blinking, blue-white sparks (no orange: that is fire)
##   FIRE    orange FLAME, flames and black smoke
##   BREACH  light-blue CRACK, a hole with the air rushing out
## Shapes differ as well as colours (deutan / protan safe, G's rule).
##
## Units are interior metres (a cell is ShipInterior.TILE = 3 m wide, the
## body 1.8 m tall); a machine stands on the floor (y = 0) at the middle of
## its footprint and keeps under the 1.5 m cut-away wall height so the
## raised camera sees into the room. Look per the art thread: weathered
## gunmetal (Art.metal_material), team colour only on small panels and
## lights, glow only on lights and screens.
##
## Want a Blender model instead? Swap one _family function for a .glb load.

const ICON_DIR := "res://assets/icons/rooms/"
const ICONS := {"helm": "helm", "bridge": "helm", "command": "helm", "reactor": "reactor", "thruster": "engine",
	"shield": "shield", "laser": "laser", "cannon": "cannon", "rocket": "rocket", "pd": "pd", "medbay": "medbay",
	"clone": "clone", "pod": "pod", "o2": "o2", "scanner": "scanner", "deep_scanner": "scanner", "extinguisher": "extinguisher",
	"hatch": "hatch", "cargo": "cargo", "jump": "jump", "jump_l": "jump", "vault": "reactor"}
## Cosmoteer-like room colours (floor accent + icon): warm reactor, orange
## drives, violet shields, steel-red guns, sky-blue air, pink medical.
## Picked from the Okabe-Ito set where it matters; icons carry the meaning.
const ACCENT := {"helm": Color("56b4e9"), "reactor": Color("f0e442"), "thruster": Color("e69f00"), "shield": Color("a58cff"),
	"laser": Color("ff7a6b"), "cannon": Color("c8ccd2"), "rocket": Color("ffb000"), "pd": Color("7fd6c8"),
	"medbay": Color("f4a3c8"), "clone": Color("cc79a7"), "pod": Color("4db6ac"), "o2": Color("8fd3ff"),
	"scanner": Color("2ec4a0"), "extinguisher": Color("e69f00"), "hatch": Color("b0bec5"), "cargo": Color("b08d6e"),
	"jump": Color("b39ddb"), "vault": Color("e8e0ff")}
const OK_WHITE := Color(0.92, 0.95, 1.0)
const BROKEN_COL := Color(1, 1, 1)
const FIRE_COL := Color("ff9a1f")
const BREACH_COL := Color("7fd0ff")

static var _tex: Dictionary = {}
static var _metal: Dictionary = {}


## Machinery metal: the art thread's weathered gunmetal, a shade darker
## indoors so lit screens and cores read against it.
static func metal(team: int) -> StandardMaterial3D:
	if not _metal.has(team):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.31, 0.33, 0.37)
		m.roughness = 0.55
		m.metallic = 0.25
		_metal[team] = m
	return _metal[team]


static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		var p := ICON_DIR + name + ".png"
		_tex[name] = load(p) if ResourceLoader.exists(p) else null
	return _tex[name]


static func icon_name(type: String) -> String:
	var f := Defs.family(type)
	if ICONS.has(type):
		return ICONS[type]
	if ICONS.has(f):
		return ICONS[f]
	if DesignLib.is_weapon(type):
		return "laser"
	return "gear"


static func accent(type: String) -> Color:
	var f := Defs.family(type)
	if ACCENT.has(f):
		return ACCENT[f]
	if f in ["bridge", "command"]:
		return ACCENT.helm
	if f == "deep_scanner":
		return ACCENT.scanner
	if DesignLib.is_weapon(type):
		return ACCENT.laser
	return Defs.MODULES.get(type, {}).get("color", Color.GRAY)


## A flat icon lying on the floor: dark disc + white glyph (tinted by state).
## Returns {"root", "glyph": Sprite3D, "disc": Sprite3D}.
static func floor_icon(type: String, size_m: float) -> Dictionary:
	var root := Node3D.new()
	root.name = "FloorIcon"
	var disc := _flat_sprite(tex("disc"), size_m * 1.08)
	disc.position.y = 0.015
	root.add_child(disc)
	var g := _flat_sprite(tex("icon_" + icon_name(type)), size_m)
	g.position.y = 0.03
	g.modulate = accent(type).lightened(0.25)
	root.add_child(g)
	return {"root": root, "glyph": g, "disc": disc, "type": type}


static func _flat_sprite(t: Texture2D, size_m: float) -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = t
	s.rotation_degrees.x = -90.0
	s.pixel_size = size_m / 128.0
	s.shaded = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	s.transparent = true
	s.double_sided = false
	s.no_depth_test = false
	s.render_priority = 1
	return s


## Show a room's state on its icon. state: "ok", "damaged", "broken", "fire", "breach".
static func set_icon_state(icon: Dictionary, state: String, now: float) -> void:
	var g: Sprite3D = icon.glyph
	var want := "icon_" + icon_name(icon.type)
	var col: Color = accent(icon.type).lightened(0.25)
	var blink := 1.0
	match state:
		"damaged":
			col = Color("f0e442")
		"broken":
			want = "icon_wrench"
			col = BROKEN_COL
			blink = 0.55 + 0.45 * absf(sin(now * 4.0))
		"fire":
			want = "icon_flame"
			col = FIRE_COL
			blink = 0.75 + 0.25 * absf(sin(now * 9.0))
		"breach":
			want = "icon_crack"
			col = BREACH_COL
			blink = 0.7 + 0.3 * absf(sin(now * 3.0))
	if g.get_meta("tex", "") != want:
		g.texture = tex(want)
		g.set_meta("tex", want)
	col.a = blink
	g.modulate = col
	(icon.disc as Sprite3D).modulate = Color(1, 1, 1, 1.0 if state == "ok" else 1.0)


# --- Machinery -----------------------------------------------------------------------

## Build the machinery of one part. foot = footprint in cells (x, z), metal =
## the team's gunmetal, team_col = team colour for small panels. Returns
## {"root", "lights": [materials that glow while the part works], "metal": [...]}.
static func machine(type: String, foot: Vector2i, metal: Material, team_col: Color) -> Dictionary:
	var b := {"root": Node3D.new(), "lights": [], "metal": metal, "team": team_col, "acc": accent(type)}
	b.root.name = "Machinery"
	var f := Defs.family(type)
	var span := Vector2(foot.x, foot.y) * ShipInterior.TILE
	match f:
		"helm", "bridge", "command":
			_helm(b, span)
		"reactor", "vault":
			_reactor(b, span)
		"thruster":
			_engine(b, span)
		"shield":
			_shield(b, span)
		"laser", "ion", "emp", "stunner", "halberd", "emitter", "prism", "aperture", "probe", "probe2":
			_laser_room(b, span)
		"cannon":
			_cannon_room(b, span)
		"rocket", "firebomb", "breachbomb":
			_missile_room(b, span)
		"pd":
			_pd_room(b, span)
		"medbay":
			_medbay(b, span)
		"clone":
			_clone(b, span)
		"pod":
			_pod(b, span)
		"o2":
			_o2(b, span)
		"scanner", "deep_scanner":
			_scanner(b, span)
		"extinguisher":
			_extinguisher(b, span)
		"hatch":
			_hatch(b, span)
		"cargo", "refinery", "dock", "yard", "mining":
			_cargo(b, span)
		"jump":
			_jump(b, span)
		_:
			_console(b, Vector3(0, 0, -span.y * 0.3), 0.0)
			_box(b, Vector3(span.x * 0.25, 0.4, -span.y * 0.25), Vector3(0.7, 0.8, 0.7))
	return b


static func _mat_light(col: Color, energy := 1.4) -> StandardMaterial3D:
	# Kept low: with the GL Compatibility renderer bright emission clips to white
	# and the colour (the room's identity) is lost.
	energy *= 0.55
	var m := StandardMaterial3D.new()
	col = col.darkened(0.15)
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.set_meta("energy", energy)
	m.set_meta("col", col)
	return m


static func _mat_flat(col: Color, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = 0.15
	return m


static func _mesh(b: Dictionary, mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.rotation = rot
	(b.root as Node3D).add_child(m)
	return m


static func _box(b: Dictionary, pos: Vector3, size: Vector3, mat: Material = null, rot := Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _mesh(b, bm, pos, mat if mat else b.metal, rot)


static func _cyl(b: Dictionary, pos: Vector3, r: float, h: float, mat: Material = null, rot := Vector3.ZERO, r2 := -1.0, seg := 12) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r if r2 < 0.0 else r2
	c.bottom_radius = r
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return _mesh(b, c, pos, mat if mat else b.metal, rot)


static func _sphere(b: Dictionary, pos: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 16
	s.rings = 8
	return _mesh(b, s, pos, mat)


static func _light(b: Dictionary, col: Color, energy := 1.4) -> StandardMaterial3D:
	var m := _mat_light(col, energy)
	b.lights.append(m)
	return m


## A crew console: angled desk with a glowing screen and a team-colour strip.
static func _console(b: Dictionary, pos: Vector3, yaw: float, with_chair := false) -> void:
	var rot := Vector3(0, yaw, 0)
	var basis := Basis(Vector3.UP, yaw)
	_box(b, pos + basis * Vector3(0, 0.45, 0), Vector3(1.1, 0.9, 0.5), null, rot)
	_box(b, pos + basis * Vector3(0, 0.98, 0.06), Vector3(1.0, 0.06, 0.55), null, Vector3(0.45, yaw, 0))
	_box(b, pos + basis * Vector3(0, 1.0, 0.07), Vector3(0.82, 0.02, 0.42), _light(b, Color("2f86b8"), 0.7), Vector3(0.45, yaw, 0))
	_box(b, pos + basis * Vector3(0, 0.6, 0.26), Vector3(0.9, 0.06, 0.02), _light(b, b.team, 1.0), rot)
	if with_chair:
		var c := pos + basis * Vector3(0, 0, 0.95)
		if not b.has("seat"):
			b["seat"] = [c, yaw]
		_cyl(b, c + Vector3(0, 0.22, 0), 0.06, 0.44)
		_box(b, c + Vector3(0, 0.48, 0), Vector3(0.55, 0.1, 0.5), _mat_flat(Color(0.18, 0.2, 0.24)))
		_box(b, c + basis * Vector3(0, 0.82, 0.24), Vector3(0.55, 0.62, 0.08), _mat_flat(Color(0.18, 0.2, 0.24)), rot)


static func _pipe(b: Dictionary, a: Vector3, c: Vector3, r := 0.07, mat: Material = null) -> void:
	var d := c - a
	var m := _cyl(b, (a + c) * 0.5, r, d.length(), mat, Vector3.ZERO, -1.0, 8)
	if d.length() > 0.001:
		var up := d.normalized()
		var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
		m.basis = Basis(side, up, side.cross(up)).orthonormalized()


static func _helm(b: Dictionary, span: Vector2) -> void:
	# The pilot's wrap-around console against the bow wall (-z); the pilot
	# sits in front of it, facing the bow.
	_console(b, Vector3(0, 0, -span.y * 0.5 + 0.5), 0.0, true)
	_console(b, Vector3(-0.95, 0, -span.y * 0.5 + 0.75), 0.5)
	_console(b, Vector3(0.95, 0, -span.y * 0.5 + 0.75), -0.5)
	if span.x > ShipInterior.TILE * 1.5:
		# Bridge / command deck: side stations.
		_console(b, Vector3(-span.x * 0.32, 0, -span.y * 0.1), PI * 0.5)
		_console(b, Vector3(span.x * 0.32, 0, -span.y * 0.1), -PI * 0.5)
		_box(b, Vector3(0, 0.35, span.y * 0.1), Vector3(1.4, 0.7, 0.9))   # holo table
		_box(b, Vector3(0, 0.72, span.y * 0.1), Vector3(1.2, 0.04, 0.7), _light(b, Color("56b4e9"), 0.9))


static func _reactor(b: Dictionary, span: Vector2) -> void:
	# A glowing core in a cage of rings and struts; coolant pipes to the floor.
	var k := clampf(minf(span.x, span.y) / ShipInterior.TILE, 1.0, 1.6)
	var c := Vector3(0, 0, -0.3)
	_cyl(b, c + Vector3(0, 0.1, 0), 0.7 * k, 0.2, null, Vector3.ZERO, 0.6 * k, 8)
	_cyl(b, c + Vector3(0, 0.68, 0), 0.26 * k, 0.9, _light(b, b.acc, 2.6), Vector3.ZERO, -1.0, 16)
	for y in [0.26, 0.68, 1.1]:
		_cyl(b, c + Vector3(0, y, 0), 0.36 * k, 0.06, null, Vector3.ZERO, -1.0, 16)
	for a in 4:
		var d := Vector3(cos(a * PI / 2.0 + PI / 4.0), 0, sin(a * PI / 2.0 + PI / 4.0))
		_box(b, c + d * 0.36 * k + Vector3(0, 0.68, 0), Vector3(0.06, 0.9, 0.06))
		_pipe(b, c + d * 0.55 * k + Vector3(0, 0.2, 0), c + d * 1.05 * k + Vector3(0, 0.02, 0), 0.07)
	_cyl(b, c + Vector3(0, 1.16, 0), 0.42 * k, 0.08, null, Vector3.ZERO, 0.3 * k, 8)
	_console(b, Vector3(span.x * 0.32, 0, span.y * 0.22), -PI * 0.5)


static func _engine(b: Dictionary, span: Vector2) -> void:
	# FTL engine room: a drive block (turbine housings with ribs and glowing
	# vents on top) fed by fuel lines into the back wall, where the nozzle
	# sits OUTSIDE on the hull, and a control panel.
	var n := maxi(1, roundi(span.x / ShipInterior.TILE)) * 2
	var vent := _light(b, b.acc, 2.0)
	for k in n:
		var x := (float(k) + 0.5) / n * span.x * 0.8 - span.x * 0.4
		var c := Vector3(x, 0.5, -0.55)
		_box(b, Vector3(x, 0.1, -0.55), Vector3(0.7, 0.2, 1.4))
		_cyl(b, c, 0.34, 1.2, null, Vector3(PI / 2.0, 0, 0), -1.0, 14)
		for z in [-0.45, 0.0, 0.45]:
			_cyl(b, c + Vector3(0, 0, z), 0.39, 0.07, null, Vector3(PI / 2.0, 0, 0), -1.0, 14)
		for z in [-0.22, 0.22]:
			_box(b, c + Vector3(0, 0.33, z), Vector3(0.3, 0.03, 0.16), vent)
		_cyl(b, c + Vector3(0, 0, 0.62), 0.25, 0.06, null, Vector3(PI / 2.0, 0, 0), -1.0, 14)
		_pipe(b, c + Vector3(0, 0.15, -0.6), c + Vector3(0, 0.15, -0.98), 0.11)
	_box(b, Vector3(0, 1.05, -1.3), Vector3(span.x * 0.8, 0.12, 0.2))
	_console(b, Vector3(span.x * 0.3, 0, span.y * 0.28), -PI * 0.5)


static func _shield(b: Dictionary, span: Vector2) -> void:
	var k := clampf(minf(span.x, span.y) / ShipInterior.TILE, 1.0, 1.6)
	var c := Vector3(0, 0, -0.3)
	_cyl(b, c + Vector3(0, 0.15, 0), 0.6 * k, 0.3, null, Vector3.ZERO, 0.45 * k)
	_cyl(b, c + Vector3(0, 0.4, 0), 0.12, 0.3)
	_sphere(b, c + Vector3(0, 0.85, 0), 0.32 * k, _light(b, b.acc, 2.0))
	var ring := TorusMesh.new()
	ring.inner_radius = 0.48 * k
	ring.outer_radius = 0.56 * k
	_mesh(b, ring, c + Vector3(0, 0.85, 0), b.metal, Vector3(PI / 2.0, 0, 0))
	for a in 3:
		var d := Vector3(cos(a * TAU / 3.0), 0, sin(a * TAU / 3.0))
		_pipe(b, c + d * 0.55 * k + Vector3(0, 0.3, 0), c + d * 0.52 * k + Vector3(0, 0.85, 0), 0.04)
	_console(b, Vector3(span.x * 0.32, 0, span.y * 0.25), -PI * 0.5)


static func _laser_room(b: Dictionary, span: Vector2) -> void:
	# Capacitor bank (glowing tubes) and the gunner's station.
	var glow := _light(b, b.acc, 2.2)
	for k in 3:
		var x := -0.75 + k * 0.5
		_cyl(b, Vector3(x, 0.6, -0.95), 0.12, 0.8, glow)
		for y in [0.18, 1.02]:
			_cyl(b, Vector3(x, y, -0.95), 0.17, 0.16)
		_cyl(b, Vector3(x, 0.6, -0.95), 0.16, 0.05)
	_box(b, Vector3(-0.25, 0.05, -0.95), Vector3(1.6, 0.1, 0.5))
	_pipe(b, Vector3(-0.75, 1.1, -0.95), Vector3(0.25, 1.1, -0.95), 0.05)
	_console(b, Vector3(0.6, 0, 0.1), PI, true)


static func _cannon_room(b: Dictionary, span: Vector2) -> void:
	# Breech loader + shell rack (the built-in magazine).
	_box(b, Vector3(-0.55, 0.45, -0.85), Vector3(0.9, 0.9, 0.9))
	_cyl(b, Vector3(-0.55, 0.65, -0.3), 0.2, 0.5, null, Vector3(PI / 2.0, 0, 0))
	var shell := _mat_flat(Color("c9a227"), 0.4)
	_box(b, Vector3(0.65, 0.5, -1.05), Vector3(0.9, 1.0, 0.35))
	for r in 2:
		for k in 4:
			_cyl(b, Vector3(0.38 + k * 0.18, 0.32 + r * 0.42, -0.85), 0.07, 0.32, shell)
	_box(b, Vector3(-0.55, 0.92, -0.85), Vector3(0.5, 0.04, 0.3), _light(b, b.team, 0.8))
	_console(b, Vector3(0.6, 0, 0.35), PI, true)


static func _missile_room(b: Dictionary, span: Vector2) -> void:
	# Missile rack: rockets lying in cradles, a loading arm.
	var body := _mat_flat(Color(0.82, 0.84, 0.86), 0.5)
	var tip := _light(b, b.acc, 0.9)
	for k in 3:
		var y := 0.3 + k * 0.32
		_box(b, Vector3(-0.2, y - 0.13, -1.0), Vector3(1.8, 0.05, 0.5))
		_cyl(b, Vector3(-0.2, y, -1.0), 0.1, 1.3, body, Vector3(0, 0, PI / 2.0))
		_cyl(b, Vector3(0.6, y, -1.0), 0.1, 0.3, tip, Vector3(0, 0, -PI / 2.0), 0.0)
	_pipe(b, Vector3(-1.0, 0.0, -0.5), Vector3(-0.6, 1.1, -0.8), 0.06)
	_console(b, Vector3(0.6, 0, 0.35), PI, true)


static func _pd_room(b: Dictionary, span: Vector2) -> void:
	var box := _mat_flat(Color(0.3, 0.36, 0.3))
	for k in 3:
		_box(b, Vector3(-0.8 + k * 0.42, 0.2, -1.0), Vector3(0.36, 0.4, 0.5), box)
	_box(b, Vector3(-0.38, 0.45, -1.0), Vector3(0.3, 0.1, 0.3), box)
	_console(b, Vector3(0.5, 0, -0.6), PI)


static func _medbay(b: Dictionary, span: Vector2) -> void:
	var sheet := _mat_flat(Color(0.9, 0.92, 0.95), 0.8)
	for x in [-0.7, 0.7]:
		_box(b, Vector3(x, 0.3, -0.5), Vector3(0.75, 0.6, 1.7))
		_box(b, Vector3(x, 0.64, -0.5), Vector3(0.68, 0.08, 1.6), sheet)
		_box(b, Vector3(x, 0.72, -1.15), Vector3(0.5, 0.1, 0.3), sheet)
		_box(b, Vector3(x, 1.1, -1.32), Vector3(0.5, 0.35, 0.06), _light(b, b.acc, 1.4))


static func _clone(b: Dictionary, span: Vector2) -> void:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.55, 0.85, 1.0, 0.25)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.emission_enabled = true
	glass.emission = Color(0.4, 0.8, 1.0)
	glass.emission_energy_multiplier = 0.4
	_cyl(b, Vector3(0, 0.1, -0.5), 0.55, 0.2)
	_cyl(b, Vector3(0, 0.7, -0.5), 0.45, 1.0, glass)
	_cyl(b, Vector3(0, 1.25, -0.5), 0.55, 0.12)
	_cyl(b, Vector3(0, 0.55, -0.5), 0.12, 0.6, _light(b, b.acc, 1.2))


static func _pod(b: Dictionary, span: Vector2) -> void:
	# Launch tube in the floor with a hatch ring and the pod's nose showing.
	var ring := TorusMesh.new()
	ring.inner_radius = 0.6
	ring.outer_radius = 0.78
	_mesh(b, ring, Vector3(0, 0.05, -0.4), b.metal)
	_cyl(b, Vector3(0, 0.02, -0.4), 0.6, 0.04, _mat_flat(Color(0.05, 0.06, 0.08)))
	_cyl(b, Vector3(0, 0.35, -0.4), 0.42, 0.6, _mat_flat(Color(0.75, 0.78, 0.8)), Vector3.ZERO, 0.1)
	_box(b, Vector3(0, 0.05, -0.4), Vector3(1.7, 0.04, 0.12), _light(b, Color("ffb000"), 0.7))
	_console(b, Vector3(0.95, 0, 0.5), -PI * 0.5)


static func _o2(b: Dictionary, span: Vector2) -> void:
	# Two air tanks, a big fan and pipes into the floor.
	for x in [-0.75, -0.25]:
		_cyl(b, Vector3(x, 0.6, -1.0), 0.22, 1.2, _mat_flat(Color(0.75, 0.82, 0.88)))
		_cyl(b, Vector3(x, 1.22, -1.0), 0.1, 0.08)
		_pipe(b, Vector3(x, 1.22, -1.0), Vector3(x + 0.3, 1.0, -0.45), 0.05)
	_box(b, Vector3(0.6, 0.55, -1.05), Vector3(1.0, 1.1, 0.35))
	var fan := _cyl(b, Vector3(0.6, 0.6, -0.86), 0.38, 0.06, _light(b, b.acc, 1.2), Vector3(PI / 2.0, 0, 0), -1.0, 6)
	fan.name = "Fan"
	_box(b, Vector3(0.6, 0.6, -0.82), Vector3(0.8, 0.05, 0.02), null)
	_box(b, Vector3(0.6, 0.6, -0.82), Vector3(0.05, 0.8, 0.02), null)


static func _scanner(b: Dictionary, span: Vector2) -> void:
	_cyl(b, Vector3(-0.4, 0.4, -0.7), 0.1, 0.8)
	var dish := _cyl(b, Vector3(-0.4, 0.95, -0.7), 0.5, 0.18, null, Vector3(0.5, 0, 0), 0.15)
	dish.name = "Dish"
	_sphere(b, Vector3(-0.4, 1.0, -0.62), 0.08, _light(b, b.acc, 2.0))
	_console(b, Vector3(0.6, 0, 0.2), PI)


static func _extinguisher(b: Dictionary, span: Vector2) -> void:
	# Wall cabinet with one extinguisher (hidden while someone carries it).
	_box(b, Vector3(0, 0.75, -1.3), Vector3(0.7, 1.1, 0.3))
	_box(b, Vector3(0, 0.75, -1.14), Vector3(0.6, 1.0, 0.02), _mat_flat(Color(0.1, 0.1, 0.12)))
	var bottle := _cyl(b, Vector3(0, 0.6, -1.12), 0.13, 0.55, _light(b, Color("e69f00"), 0.5))
	bottle.name = "Bottle"
	_box(b, Vector3(0, 1.36, -1.14), Vector3(0.6, 0.06, 0.03), _light(b, Color("e69f00"), 1.2))


static func _hatch(b: Dictionary, _span: Vector2) -> void:
	# The airlock door itself is drawn by the door code; here: hazard stripes
	# and a red-lit control box.
	var y := _mat_flat(Color("e6b800"), 0.7)
	var k := _mat_flat(Color(0.08, 0.08, 0.08))
	for i in 6:
		_box(b, Vector3(-0.75 + i * 0.3, 0.012, 0.9), Vector3(0.15, 0.02, 0.5), y if i % 2 == 0 else k, Vector3(0, 0.5, 0))
	_box(b, Vector3(0.95, 0.9, -1.0), Vector3(0.35, 0.45, 0.2))
	_box(b, Vector3(0.95, 0.95, -0.89), Vector3(0.2, 0.12, 0.02), _light(b, Color("e69f00"), 1.4))


static func _cargo(b: Dictionary, span: Vector2) -> void:
	var crate := _mat_flat(Color(0.42, 0.36, 0.3), 0.85)
	var nx := maxi(1, roundi(span.x / ShipInterior.TILE))
	var nz := maxi(1, roundi(span.y / ShipInterior.TILE))
	for i in nx:
		for j in nz:
			var o := Vector3((i + 0.5) / nx * span.x - span.x * 0.5, 0, (j + 0.5) / nz * span.y - span.y * 0.5)
			_box(b, o + Vector3(-0.5, 0.35, -0.6), Vector3(0.75, 0.7, 0.75), crate)
			_box(b, o + Vector3(0.4, 0.3, -0.7), Vector3(0.65, 0.6, 0.65), crate, Vector3(0, 0.3, 0))
			_box(b, o + Vector3(-0.45, 0.95, -0.6), Vector3(0.55, 0.5, 0.55), crate, Vector3(0, -0.2, 0))


static func _jump(b: Dictionary, span: Vector2) -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.55
	ring.outer_radius = 0.75
	_mesh(b, ring, Vector3(0, 0.8, -0.6), b.metal, Vector3(PI / 2.0, 0, 0))
	_sphere(b, Vector3(0, 0.8, -0.6), 0.25, _light(b, b.acc, 2.2))
	_box(b, Vector3(0, 0.1, -0.6), Vector3(1.2, 0.2, 0.5))
	_console(b, Vector3(0.75, 0, 0.5), -PI * 0.5)


## Lights on while the part works; off and dark when it is broken.
static func set_working(m: Dictionary, frac: float, online: bool, now: float) -> void:
	for mat: StandardMaterial3D in m.lights:
		var e: float = mat.get_meta("energy", 1.4)
		var c: Color = mat.get_meta("col", Color.WHITE)
		mat.albedo_color = c if frac > 0.0 else c.darkened(0.8)
		if frac <= 0.0:
			mat.emission_energy_multiplier = 0.0
		elif not online:
			mat.emission_energy_multiplier = e * 0.15
		elif frac < 0.5:
			# Damaged: the lights stutter.
			mat.emission_energy_multiplier = e * (0.35 if fmod(now * 5.3 + mat.get_instance_id() * 0.01, 1.0) < 0.2 else 1.0)
		else:
			mat.emission_energy_multiplier = e
	var fan: Node3D = (m.root as Node3D).get_node_or_null("Fan")
	if fan and frac > 0.0 and online:
		fan.rotate_object_local(Vector3.UP, 0.25)
	var dish: Node3D = (m.root as Node3D).get_node_or_null("Dish")
	if dish and frac > 0.0 and online:
		dish.rotation.y = now * 0.8


# --- Trouble effects ------------------------------------------------------------------

static func _soft_mat(texname: String, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = tex(texname)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _quad(mat: Material, size := 1.0) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	q.material = mat
	return q


## BROKEN: blue-white electric sparks spitting from the machine in bursts and
## thin grey wisps. Never orange (that's fire).
static func sparks() -> Node3D:
	var root := Node3D.new()
	root.name = "Sparks"
	var p := CPUParticles3D.new()
	p.local_coords = true   # rides along with the ship
	p.name = "Spark"
	p.amount = 16
	p.lifetime = 0.45
	p.explosiveness = 0.85
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.25
	p.direction = Vector3.UP
	p.spread = 70.0
	p.gravity = Vector3(0, -9.0, 0)
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.0
	p.scale_amount_min = 0.03
	p.scale_amount_max = 0.06
	p.mesh = _quad(_soft_mat("soft_glow", true), 1.0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(0.4, 0.7, 1.0, 0))
	p.color_ramp = g
	p.position.y = 0.9
	root.add_child(p)
	var w := CPUParticles3D.new()
	w.local_coords = true   # rides along with the ship
	w.amount = 10
	w.lifetime = 2.2
	w.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	w.emission_sphere_radius = 0.3
	w.direction = Vector3.UP
	w.spread = 10.0
	w.gravity = Vector3(0, 0.5, 0)
	w.initial_velocity_min = 0.2
	w.initial_velocity_max = 0.5
	w.scale_amount_min = 0.5
	w.scale_amount_max = 0.9
	w.mesh = _quad(_soft_mat("smoke_puff", false), 1.0)
	var wg := Gradient.new()
	wg.set_color(0, Color(0.45, 0.47, 0.5, 0.18))
	wg.set_color(1, Color(0.5, 0.52, 0.56, 0.0))
	w.color_ramp = wg
	w.position.y = 0.8
	root.add_child(w)
	var light := OmniLight3D.new()
	light.name = "Flash"
	light.light_color = Color(0.7, 0.85, 1.0)
	light.omni_range = 1.8
	light.light_energy = 0.0
	light.position.y = 1.0
	root.add_child(light)
	return root


## FIRE: soft additive flames rising off the floor and black smoke above.
static func fire(size_m: float) -> Node3D:
	var root := Node3D.new()
	var f := CPUParticles3D.new()
	f.local_coords = true   # rides along with the ship
	f.name = "Flames"
	f.amount = 46
	f.lifetime = 0.8
	f.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	f.emission_box_extents = Vector3(size_m * 0.4, 0.05, size_m * 0.4)
	f.direction = Vector3.UP
	f.spread = 12.0
	f.gravity = Vector3(0, 3.0, 0)
	f.initial_velocity_min = 0.4
	f.initial_velocity_max = 1.2
	f.scale_amount_min = 0.5
	f.scale_amount_max = 1.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 0.2))
	f.scale_amount_curve = curve
	f.mesh = _quad(_soft_mat("soft_glow", true), 1.0)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray([Color(1.0, 0.95, 0.6, 1.0), Color(1.0, 0.55, 0.1, 0.9), Color(0.7, 0.12, 0.02, 0.0)])
	f.color_ramp = g
	root.add_child(f)
	var s := CPUParticles3D.new()
	s.local_coords = true   # rides along with the ship
	s.name = "Smoke"
	s.amount = 18
	s.lifetime = 2.6
	s.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	s.emission_box_extents = Vector3(size_m * 0.3, 0.1, size_m * 0.3)
	s.direction = Vector3.UP
	s.spread = 20.0
	s.gravity = Vector3(0, 0.8, 0)
	s.initial_velocity_min = 0.4
	s.initial_velocity_max = 0.8
	s.scale_amount_min = 0.9
	s.scale_amount_max = 1.6
	s.mesh = _quad(_soft_mat("smoke_puff", false), 1.0)
	var sg := Gradient.new()
	sg.set_color(0, Color(0.08, 0.07, 0.07, 0.75))
	sg.set_color(1, Color(0.15, 0.14, 0.14, 0.0))
	s.color_ramp = sg
	s.position.y = 1.0
	root.add_child(s)
	return root


## BREACH: a torn black hole in the floor with jagged lips and air streaming
## into it, plus a crack decal.
static func breach(size_m: float) -> Node3D:
	var root := Node3D.new()
	var hole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.7
	cm.bottom_radius = 0.7
	cm.height = 0.04
	cm.radial_segments = 9
	hole.mesh = cm
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.0, 0.0, 0.0)
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hole.material_override = hm
	hole.position.y = 0.025
	root.add_child(hole)
	# Bent plates around the rim.
	var lip := StandardMaterial3D.new()
	lip.albedo_color = Color(0.35, 0.36, 0.38)
	for k in 7:
		var a := k * TAU / 7.0 + 0.3
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.35, 0.04, 0.18)
		m.mesh = bm
		m.material_override = lip
		m.position = Vector3(cos(a), 0, sin(a)) * 0.75 + Vector3(0, 0.06, 0)
		m.rotation = Vector3(0.5, -a, 0.2)
		root.add_child(m)
	var crack := _flat_sprite(tex("icon_crack"), size_m * 0.9)
	crack.modulate = Color(0, 0, 0, 0.85)
	crack.position.y = 0.02
	root.add_child(crack)
	var p := CPUParticles3D.new()
	p.local_coords = true   # rides along with the ship
	p.amount = 40
	p.lifetime = 0.7
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = size_m * 0.5
	p.gravity = Vector3.ZERO
	p.radial_accel_min = -14.0
	p.radial_accel_max = -9.0
	p.scale_amount_min = 0.06
	p.scale_amount_max = 0.14
	p.mesh = _quad(_soft_mat("soft_glow", false), 1.0)
	var g := Gradient.new()
	g.set_color(0, Color(0.7, 0.88, 1.0, 0.0))
	g.set_color(1, Color(0.85, 0.95, 1.0, 0.55))
	p.color_ramp = g
	p.position.y = 0.7
	root.add_child(p)
	return root


# --- Crew figures ----------------------------------------------------------------------

## A little crew member in a team-coloured suit (1.8 m): legs, torso, arms,
## helmet with a lit visor and a backpack. Origin = body centre (0.9 m up),
## as the walking code stores it. Animate with crew_pose().
static func crew_figure(team_col: Color) -> Node3D:
	var root := Node3D.new()
	var suit := _mat_flat(team_col.lightened(0.15), 0.7)
	var dark := _mat_flat(Color(0.12, 0.13, 0.16), 0.6)
	var visor := _mat_light(team_col.lightened(0.5), 1.2)
	var b := {"root": root, "lights": [], "metal": dark}
	var y0 := -0.9
	for side in [-1, 1]:
		var hip := Node3D.new()
		hip.name = "Leg%d" % side
		hip.position = Vector3(0.11 * side, y0 + 0.85, 0)
		root.add_child(hip)
		var leg := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.17, 0.82, 0.2)
		leg.mesh = lm
		leg.material_override = suit
		leg.position = Vector3(0, -0.41, 0)
		hip.add_child(leg)
		var boot := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.18, 0.12, 0.28)
		boot.mesh = bm
		boot.material_override = dark
		boot.position = Vector3(0, -0.8, -0.04)
		hip.add_child(boot)
		var sh := Node3D.new()
		sh.name = "Arm%d" % side
		sh.position = Vector3(0.29 * side, y0 + 1.42, 0)
		root.add_child(sh)
		var arm := MeshInstance3D.new()
		var am := BoxMesh.new()
		am.size = Vector3(0.12, 0.6, 0.14)
		arm.mesh = am
		arm.material_override = suit
		arm.position = Vector3(0, -0.28, 0)
		sh.add_child(arm)
		var glove := MeshInstance3D.new()
		var gm := BoxMesh.new()
		gm.size = Vector3(0.13, 0.12, 0.15)
		glove.mesh = gm
		glove.material_override = dark
		glove.position = Vector3(0, -0.62, 0)
		sh.add_child(glove)
	var torso := _box(b, Vector3(0, y0 + 1.15, 0), Vector3(0.46, 0.62, 0.28), suit)
	torso.name = "Torso"
	_box(b, Vector3(0, y0 + 1.2, 0.2), Vector3(0.34, 0.44, 0.14), dark)      # backpack
	_box(b, Vector3(0, y0 + 0.86, 0), Vector3(0.44, 0.1, 0.27), dark)        # belt
	_sphere(b, Vector3(0, y0 + 1.6, 0), 0.16, suit)                          # helmet
	_box(b, Vector3(0, y0 + 1.61, -0.12), Vector3(0.24, 0.1, 0.1), visor)    # visor (faces -z)
	_box(b, Vector3(0, y0 + 1.3, -0.15), Vector3(0.2, 0.06, 0.02), visor)    # chest light
	return root


## Pose a crew figure: "walk" swings arms and legs with the stride (speed in
## m/s, t = time), "sit" bends the legs forward at a console, "work" swings
## the arms as when fixing something.
static func crew_pose(fig: Node3D, pose: String, speed: float, t: float) -> void:
	var swing := 0.0
	if pose == "walk":
		swing = sin(t * 9.0) * clampf(speed / 4.0, 0.0, 1.0) * 0.7
	for side in [-1, 1]:
		var leg: Node3D = fig.get_node_or_null("Leg%d" % side)
		var arm: Node3D = fig.get_node_or_null("Arm%d" % side)
		if leg == null:
			continue
		if pose == "sit":
			leg.rotation.x = PI / 2.0
			arm.rotation.x = PI / 3.0
		elif pose == "work":
			leg.rotation.x = 0.0
			arm.rotation.x = 1.2 + sin(t * 10.0 + side) * 0.35
		else:
			leg.rotation.x = swing * side
			arm.rotation.x = -swing * side * 0.8

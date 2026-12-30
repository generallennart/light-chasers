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
	"hatch": "hatch", "cargo": "cargo", "jump": "jump", "jump_l": "jump", "vault": "reactor", "control": "control",
	# r5 (vision passed): every room type its own symbol.
	"teleporter": "teleporter", "emitter": "emitter", "prism": "prism", "ward": "ward", "dock": "dock",
	"yard": "yard", "gun_desk": "gun_desk", "drones": "bay_mend", "drones_watch": "bay_watch", "drones_guard": "bay_guard", "drones_fight": "bay_fight", "charge": "charge", "mines": "mines", "saw": "saw", "grinder": "grinder", "cloak": "cloak", "ram": "ram", "dock_spike": "dock_spike",
	"collector": "collector", "refinery": "refinery", "fabricator": "fabricator", "mining": "mining", "strange_seeder": "seeder",
	"tractor": "tractor", "hook": "hook", "booster": "booster", "ion": "ion", "emp": "emp", "stunner": "stunner",
	"aperture": "aperture", "firebomb": "firebomb", "breachbomb": "breachbomb", "probe": "probe", "probe2": "probe2"}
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


## Bar / card icon (vision r5): the room's glyph without its floor ring,
## filling the tile. Falls back to the ringed icon if no bare copy exists.
static func bar_icon(type: String) -> Texture2D:
	var path := ICON_DIR + "bare_" + icon_name(type) + ".png"
	if ResourceLoader.exists(path):
		return load(path)
	return load(ICON_DIR + "icon_" + icon_name(type) + ".png")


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


## The room's identity, painted big on the floor under the machinery (art,
## v0.15 style sheet: one large symbol per room, about 60% of the room's
## width, in the room's colour at low brightness, so you name a room at a
## glance from the crew camera). The small floor icon keeps telling state.
static func floor_mark(type: String, size_m: float) -> Sprite3D:
	var g := _flat_sprite(bar_icon(type) if RoomLook.calm else tex("icon_" + icon_name(type)), size_m * (0.6 if RoomLook.calm else 1.0))
	g.name = "FloorMark"
	# Above the floor plates of the machine spots (0.03), under everything
	# else; full strength (vision r2: a clear value step over the floor in
	# grey too, nothing dark painted over it).
	g.position.y = 0.045
	g.render_priority = 0
	g.modulate = mark_color(type)
	return g


## FTL reference boards (vision polish): pale calm room floors with dark
## room symbols, the FTL value scheme. --dark-floors = the old look.
static var pale_floors := not "--dark-floors" in OS.get_cmdline_user_args()


static func floor_color(type: String, room := true) -> Color:
	if RoomLook.calm:
		return Color(0.44, 0.44, 0.45).lerp(accent(type), 0.12) if room else Color(0.17, 0.175, 0.19)
	if pale_floors:
		return Color(0.56, 0.55, 0.53).lerp(accent(type), 0.06) if room else Color(0.4, 0.41, 0.43)
	return Color(0.36, 0.35, 0.33).lerp(accent(type), 0.14) if room else Color(0.38, 0.39, 0.41)


static func mark_color(type: String, on_top := false) -> Color:
	var c := accent(type).lightened(0.12)
	if pale_floors and not on_top:
		# Medbay (respawn station, vision r1: most inviting room) keeps a
		# clear rose cross instead of a near-maroon one.
		c = accent(type).darkened(0.45 if Defs.family(type) == "medbay" else 0.74)
	return Color(c.r, c.g, c.b, 0.95)


## The state mark of a room symbol: a child sprite over the symbol's lower
## corner (0.62 of its size), bright, with a dark outline of eight offset
## copies drawn under it.
static func _state_sprite(mk: Sprite3D) -> Sprite3D:
	# A SIBLING, not a child: Sprite3D modulate carries down to children,
	# and the dimmed room symbol would dim its own trouble mark.
	var st0 = mk.get_meta("state_node") if mk.has_meta("state_node") else null
	if st0 is Sprite3D and is_instance_valid(st0):
		return st0
	var size_m := mk.pixel_size * 128.0
	var st := Sprite3D.new()
	st.name = "State"
	st.pixel_size = mk.pixel_size * 0.62
	st.shaded = false
	st.transparent = true
	st.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	st.render_priority = mk.render_priority + 2
	st.transform = mk.transform * Transform3D(Basis(), Vector3(0.26 * size_m, -0.26 * size_m, 0.006))   # a hair above: same-plane sprites fight in depth
	st.visible = false
	if mk.get_parent():
		mk.get_parent().add_child(st)
	else:
		mk.add_child(st)
	mk.set_meta("state_node", st)
	var ss := size_m * 0.62
	for o in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1), Vector2(0.7, 0.7), Vector2(-0.7, -0.7), Vector2(0.7, -0.7), Vector2(-0.7, 0.7)]:
		var e := Sprite3D.new()
		e.pixel_size = st.pixel_size
		e.shaded = false
		e.transparent = true
		e.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		e.render_priority = mk.render_priority + 1
		e.modulate = Color(0.05, 0.05, 0.06, 0.95)
		e.position = Vector3(o.x * ss * 0.03, o.y * ss * 0.03, -0.004)
		st.add_child(e)
	return st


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
	# All is well, as last time: only the marks' ink again (it is faded under a panel).
	if state == "ok" and icon.has("well"):
		for w: Array in icon.well:
			if is_instance_valid(w[0]):
				(w[0] as Sprite3D).modulate = w[1]
		return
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
	# Vision r2: the small icon only speaks up when something is wrong; the
	# big floor symbol carries the state too (steady, no blinking).
	# The big outlined state mark on the room symbol says it now; the small
	# floor icon would only double it.
	(icon.root as Node3D).visible = not icon.has("mark") and state != "ok"
	for key in ["mark", "mark2"]:
		_mark_state(icon, icon.get(key), state)
	icon.erase("well")
	if state == "ok":
		icon["well"] = ["mark", "mark2"].filter(func(k: String) -> bool: return icon.get(k) is Sprite3D and is_instance_valid(icon[k])).map(func(k: String) -> Array: return [icon[k], icon[k].modulate])


static func _mark_state(icon: Dictionary, mk, state: String) -> void:
	if mk is Sprite3D and is_instance_valid(mk):
		var top: bool = mk.get_meta("on_top", false)
		var mt := ""
		var mc := Color.WHITE
		# Vision: identity is quiet ink; TROUBLE is the loudest thing on the
		# floor: bright saturated fill with a dark edge (reads on the pale
		# floor and in grey). Broken stays calmer than fire and breach.
		var trouble := true
		match state:
			"broken":
				mt = "icon_wrench"
				mc = Color(0.95, 0.93, 0.86, 0.9)
			"fire":
				mt = "icon_flame"
				mc = Color(FIRE_COL.r, FIRE_COL.g, FIRE_COL.b, 1.0)
			"breach":
				mt = "icon_crack"
				mc = Color(BREACH_COL.r, BREACH_COL.g, BREACH_COL.b, 1.0)
			_:
				trouble = false
		# Vision: the room's own symbol stays (dimmed) so the crew still
		# reads WHICH room is burning; the state mark sits over its lower
		# corner, louder.
		var ident: Color = mk.get_meta("ink") if mk.has_meta("ink") else mark_color(icon.type, top)
		mk.modulate = Color(ident.r, ident.g, ident.b, 0.4) if trouble else ident
		var st := _state_sprite(mk)
		st.visible = trouble
		if trouble:
			if st.get_meta("tex", "") != mt:
				st.texture = tex(mt)
				st.set_meta("tex", mt)
				for e in st.get_children():
					(e as Sprite3D).texture = st.texture
			st.modulate = mc


# --- Machinery -----------------------------------------------------------------------

## Build the machinery of one part. foot = footprint in cells (x, z), metal =
## the team's gunmetal, team_col = team colour for small panels. Returns
## {"root", "lights": [materials that glow while the part works], "metal": [...]}.
static func machine(type: String, foot: Vector2i, metal: Material, team_col: Color) -> Dictionary:
	var b := {"root": Node3D.new(), "lights": [], "models": [], "metal": metal, "team": team_col, "acc": accent(type), "type": type}
	b.root.name = "Machinery"
	var f := Defs.family(type)
	_room_mood(b, f)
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
		"cargo", "refinery", "dock", "yard", "mining", "collector":
			_cargo(b, span)
		"jump":
			_jump(b, span)
		"control":
			_control_room(b, span)
		_:
			_console(b, Vector3(0, 0, -span.y * 0.3), 0.0)
			_box(b, Vector3(span.x * 0.25, 0.4, -span.y * 0.25), Vector3(0.7, 0.8, 0.7))
	# Energy you can see (v1): reactors and cores keep their ready batteries in
	# a rack by the left wall; every system that runs on a battery has a socket
	# on its back wall showing its segments (and pulsing when it wants yours).
	if Defs.MODULES.get(type, {}).has("power_out"):
		var rack := Art.cell_rack(int(Supply.REACTOR_STORE))
		rack.position = Vector3(-span.x * 0.5 + 0.28, 0, minf(0.2, span.y * 0.5 - 0.9))
		rack.rotation.y = -PI / 2.0
		b.root.add_child(rack)
		b["rack"] = rack
	elif Supply.kind(type) == "energy" or f == "pod":
		var seg: int = maxi(1, roundi(Supply.capacity(type))) if Supply.kind(type) == "energy" else 1
		var sock := Art.cell_socket(seg)
		sock.position = Vector3(span.x * 0.5 - 0.45, 1.05, -span.y * 0.5 + (0.2 if foot == Vector2i(1, 1) else 0.08))
		sock.rotation.y = PI
		b.root.add_child(sock)
		b["socket"] = sock
		b["segments"] = seg
	return b


## Floor rectangles (x, z in the machine's own space) you cannot walk
## through: every solid piece standing on the floor, waist high or more,
## not thinner than 15 cm; chairs ("soft") excluded.
static func solids(root: Node3D) -> Array:
	var out := []
	for c in root.get_children():
		if c.get_meta("solid", false) and c is Node3D:
			# A model: its meshes' box on the floor, in root space.
			var mb := AABB()
			var first := true
			for mi in c.find_children("*", "MeshInstance3D", true, false):
				var ab: AABB = (mi as MeshInstance3D).mesh.get_aabb()
				mb = ab if first else mb.merge(ab)
				first = false
			var bb2: AABB = (c as Node3D).transform * mb
			out.append(Rect2(bb2.position.x, bb2.position.z, bb2.size.x, bb2.size.z).grow(-0.04))
			continue
		var m := c as MeshInstance3D
		if m == null or m.mesh == null or m.get_meta("soft", false):
			continue
		var bb: AABB = m.transform * m.mesh.get_aabb()
		if bb.size.y < 0.5 or bb.position.y > 0.45 or minf(bb.size.x, bb.size.z) < 0.15:
			continue
		out.append(Rect2(bb.position.x, bb.position.z, bb.size.x, bb.size.z))
	return out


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
	if RoomModels.has("console"):
		_console_model(b, pos, yaw, with_chair)
		return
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
		# Chairs are walk-through (you sit in them); see solids().
		_cyl(b, c + Vector3(0, 0.22, 0), 0.06, 0.44).set_meta("soft", true)
		_box(b, c + Vector3(0, 0.48, 0), Vector3(0.55, 0.1, 0.5), _mat_flat(Color(0.18, 0.2, 0.24))).set_meta("soft", true)
		_box(b, c + basis * Vector3(0, 0.82, 0.24), Vector3(0.55, 0.62, 0.08), _mat_flat(Color(0.18, 0.2, 0.24)), rot).set_meta("soft", true)


## Blender console + chair (rooms-allin): same footprint and seat spot as
## the box console it replaces.
static func _console_model(b: Dictionary, pos: Vector3, yaw: float, with_chair: bool) -> void:
	var con := _model(b, "console", b.team, b.acc, pos, yaw)
	con.set_meta("solid", true)
	if with_chair:
		var basis := Basis(Vector3.UP, yaw)
		var c := pos + basis * Vector3(0, 0, 0.95)
		if not b.has("seat"):
			b["seat"] = [c, yaw]
		# Chairs are walk-through (you sit in them); see solids().
		_model(b, "chair", b.team, b.acc, c, yaw).set_meta("soft", true)


## Place a RoomModels model under the machine root; its screens follow the
## part's state (set_working).
static func _stock(b: Dictionary, shelf: StockShelf) -> void:
	(b.root as Node3D).add_child(shelf)
	b["stock"] = shelf
	if not b.has("models"):
		b["models"] = []
	for m in shelf.frame:
		(b.models as Array).append(m)


static func _model(b: Dictionary, name: String, paint: Color, accent: Color, pos: Vector3, yaw := 0.0, scale := 1.0) -> Node3D:
	var glow: Color = accent if name == "reactor" else b.get("glow", accent)
	var n := RoomModels.make(name, paint, glow, b.get("screen", RoomModels.SCREEN_COL))
	n.position = pos
	n.rotation.y = yaw
	n.scale = Vector3.ONE * scale
	(b.root as Node3D).add_child(n)
	if not b.has("models"):
		b["models"] = []
	(b.models as Array).append(n)
	return n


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
	_cyl(b, c + Vector3(0, 0.75, 0), 0.34 * k, 1.1, _light(b, b.acc, 3.0), Vector3.ZERO, -1.0, 16)
	_sphere(b, c + Vector3(0, 1.32, 0), 0.22 * k, _light(b, b.acc.lightened(0.3), 3.2))
	for y in [0.26, 0.68, 1.1]:
		_cyl(b, c + Vector3(0, y, 0), 0.42 * k, 0.06, null, Vector3.ZERO, -1.0, 16)
	for a in 4:
		var d := Vector3(cos(a * PI / 2.0 + PI / 4.0), 0, sin(a * PI / 2.0 + PI / 4.0))
		_box(b, c + d * 0.36 * k + Vector3(0, 0.68, 0), Vector3(0.06, 0.9, 0.06))
		_pipe(b, c + d * 0.55 * k + Vector3(0, 0.2, 0), c + d * 1.05 * k + Vector3(0, 0.02, 0), 0.07)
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
		_cyl(b, c + Vector3(0, 0, 0.62), 0.25, 0.06, _light(b, b.acc, 1.6), Vector3(PI / 2.0, 0, 0), -1.0, 14)
		_pipe(b, c + Vector3(0, 0.15, -0.6), c + Vector3(0, 0.15, -0.98), 0.11)
	_box(b, Vector3(0, 1.05, -1.3), Vector3(span.x * 0.8, 0.12, 0.2))
	_console(b, Vector3(span.x * 0.3, 0, span.y * 0.28), -PI * 0.5)


static func _shield(b: Dictionary, span: Vector2) -> void:
	var k := clampf(minf(span.x, span.y) / ShipInterior.TILE, 1.0, 1.6)
	var c := Vector3(0, 0, -0.3)
	_cyl(b, c + Vector3(0, 0.15, 0), 0.6 * k, 0.3, null, Vector3.ZERO, 0.45 * k)
	_cyl(b, c + Vector3(0, 0.4, 0), 0.12, 0.3)
	_sphere(b, c + Vector3(0, 0.85, 0), 0.32 * k, _light(b, b.acc, 2.4))
	# Glass dome over the emitter: the shield room's silhouette.
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(b.acc.r, b.acc.g, b.acc.b, 0.22)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.emission_enabled = true
	glass.emission = b.acc
	glass.emission_energy_multiplier = 0.25
	var dome := SphereMesh.new()
	dome.radius = 0.62 * k
	dome.height = 0.62 * k
	dome.is_hemisphere = true
	dome.radial_segments = 20
	dome.rings = 6
	_mesh(b, dome, c + Vector3(0, 0.3, 0), glass)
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
	# Missile magazine (FTL launcher bay): an upright rack against the back
	# wall, three rockets standing in it with lit warheads, hazard-striped
	# base. Nothing lies flat on the floor (flat white rockets read as a ladder).
	var body := _mat_flat(Color(0.86, 0.87, 0.88), 0.5)
	var dark := _mat_flat(Color(0.16, 0.17, 0.19), 0.7)
	var tip := _light(b, b.acc, 0.9)
	var cx := -0.45
	_box(b, Vector3(cx, 0.72, -1.22), Vector3(1.6, 1.44, 0.1), dark)            # back plate
	for x in [cx - 0.78, cx + 0.78]:
		_box(b, Vector3(x, 0.72, -1.0), Vector3(0.1, 1.44, 0.5))                # side posts
	_box(b, Vector3(cx, 1.47, -1.0), Vector3(1.66, 0.08, 0.52))                 # top beam
	_box(b, Vector3(cx, 0.08, -1.0), Vector3(1.66, 0.16, 0.56), _stripe_mat())  # base
	for k in 3:
		var x := cx - 0.5 + k * 0.5
		_cyl(b, Vector3(x, 0.62, -1.0), 0.15, 0.92, body)                       # rocket body
		_cyl(b, Vector3(x, 1.2, -1.0), 0.15, 0.26, tip, Vector3.ZERO, 0.0)      # warhead cone
		_box(b, Vector3(x, 0.26, -1.0), Vector3(0.4, 0.18, 0.05), dark)         # fins
		_box(b, Vector3(x, 0.26, -1.0), Vector3(0.05, 0.18, 0.4), dark)
	_console(b, Vector3(0.8, 0, 0.5), PI, true)


## Yellow/black hazard stripes (one shared texture).
static var _stripe_m: StandardMaterial3D
static func _stripe_mat() -> StandardMaterial3D:
	if _stripe_m == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
		for y in 32:
			for x in 32:
				img.set_pixel(x, y, Color(0.95, 0.72, 0.1) if int((x + y) / 8.0) % 2 == 0 else Color(0.08, 0.08, 0.08))
		_stripe_m = StandardMaterial3D.new()
		_stripe_m.albedo_texture = ImageTexture.create_from_image(img)
		_stripe_m.uv1_scale = Vector3(6, 1, 1)
		_stripe_m.roughness = 0.7
	return _stripe_m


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
	# Two squat air tanks on a base against the back wall (painted, banded,
	# valve on top, so they read as tanks, not loose rollers) and a big fan.
	var paint := _mat_flat(Color(0.24, 0.36, 0.46), 0.8)
	var band := _mat_flat(Color(0.75, 0.77, 0.8), 0.8)
	_box(b, Vector3(-0.5, 0.06, -1.05), Vector3(1.05, 0.12, 0.6))
	for x in [-0.75, -0.25]:
		_cyl(b, Vector3(x, 0.55, -1.05), 0.24, 0.86, paint, Vector3.ZERO, -1.0, 16)
		_cyl(b, Vector3(x, 0.99, -1.05), 0.24, 0.04, paint, Vector3.ZERO, 0.17, 16)   # domed shoulder
		_cyl(b, Vector3(x, 0.75, -1.05), 0.245, 0.08, band, Vector3.ZERO, -1.0, 16)
		_cyl(b, Vector3(x, 1.06, -1.05), 0.06, 0.1)                                     # valve
	_pipe(b, Vector3(-0.25, 1.1, -1.05), Vector3(0.15, 1.1, -1.05), 0.04)
	_box(b, Vector3(0.6, 0.55, -1.05), Vector3(1.0, 1.1, 0.35))
	var fan := _cyl(b, Vector3(0.6, 0.6, -0.86), 0.38, 0.06, _light(b, b.acc, 1.2), Vector3(PI / 2.0, 0, 0), -1.0, 6)
	fan.name = "Fan"
	_box(b, Vector3(0.6, 0.6, -0.82), Vector3(0.8, 0.05, 0.02), null)
	_box(b, Vector3(0.6, 0.6, -0.82), Vector3(0.05, 0.8, 0.02), null)


## Control room (G answer 28): one seat facing a wall of monitors (doors,
## cameras, drones, scanners), side desks on the big one.
static func _control_room(b: Dictionary, span: Vector2) -> void:
	var back := -span.y * 0.5 + 0.35
	var wall := _mat_flat(Color(0.1, 0.12, 0.15))
	# Monitor wall flush with the back wall, kept below wall height.
	var n := 3 if span.x > ShipInterior.TILE * 1.5 else 2
	var w := minf(0.95, (span.x - 0.6) / n)
	for k in n:
		var x := (k - (n - 1) * 0.5) * (w + 0.06)
		_box(b, Vector3(x, 1.0, back - 0.08), Vector3(w, 0.62, 0.08), wall)
		_box(b, Vector3(x, 1.0, back - 0.035), Vector3(w - 0.1, 0.5, 0.02), _light(b, Color("56b4e9") if k % 2 == 0 else b.acc, 0.8))
	_console(b, Vector3(0, 0, back + 0.45), 0.0, true)
	if span.x > ShipInterior.TILE * 1.5:
		_console(b, Vector3(-span.x * 0.32, 0, 0.0), PI * 0.5)
		_console(b, Vector3(span.x * 0.32, 0, 0.0), -PI * 0.5)


static func _scanner(b: Dictionary, span: Vector2) -> void:
	_cyl(b, Vector3(-0.4, 0.4, -0.7), 0.1, 0.8)
	var dish := _cyl(b, Vector3(-0.4, 0.95, -0.7), 0.5, 0.18, null, Vector3(0.5, 0, 0), 0.15)
	dish.name = "Dish"
	_sphere(b, Vector3(-0.4, 1.0, -0.62), 0.08, _light(b, b.acc, 2.0))
	_console(b, Vector3(0.6, 0, 0.2), PI)


static func _extinguisher(b: Dictionary, span: Vector2) -> void:
	# Upright wall cabinet flush with the back wall: steel frame, dark recess,
	# one painted bottle on a bracket (hidden while someone carries it), a
	# small amber lamp on top. Nothing emissive and big, so from the high
	# camera it reads as a cabinet, not a glowing slab.
	var frame := _mat_flat(Color(0.5, 0.52, 0.55), 0.4)
	var recess := _mat_flat(Color(0.07, 0.07, 0.08))
	var paint := _mat_flat(Color("c8511f"), 0.35)
	_box(b, Vector3(0, 0.8, -1.36), Vector3(0.72, 1.2, 0.18), frame)
	_box(b, Vector3(0, 0.78, -1.265), Vector3(0.56, 1.0, 0.02), recess)
	_box(b, Vector3(0, 0.22, -1.2), Vector3(0.72, 0.06, 0.32), frame)            # sill
	var bottle := _cyl(b, Vector3(0, 0.66, -1.15), 0.12, 0.62, paint)
	bottle.name = "Bottle"
	_cyl(b, Vector3(0, 1.03, -1.15), 0.05, 0.12, frame)                          # valve
	_box(b, Vector3(0.08, 1.08, -1.1), Vector3(0.16, 0.04, 0.04), recess)        # handle
	_box(b, Vector3(0, 1.43, -1.3), Vector3(0.2, 0.08, 0.08), _light(b, Color("e69f00"), 1.0))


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


## The cloak generator's lamps: `lit` of five (CloakArt), the same as on its blades.
static func set_veil(m: Dictionary, lit: float) -> void:
	for n: Node in m.get("models", []):
		if n.has_meta("veil"):
			(n.get_meta("veil") as ShaderMaterial).set_shader_parameter("lit", lit)


## Lights on while the part works; off and dark when it is broken.
static func set_working(m: Dictionary, frac: float, online: bool, now: float) -> void:
	for n in m.get("models", []):
		var p := 1.0
		if frac <= 0.0:
			p = 0.0
		elif not online:
			p = 0.0   # rooms-alive r2: no power = screens off
		elif frac < 0.5:
			# Damaged: screens show static and drop out now and then.
			p = 0.05 if fmod(now * 3.1 + (n as Node).get_instance_id() * 0.013, 1.0) < 0.18 else 0.5
		RoomModels.set_power(n, p)
		RoomModels.set_state(n, frac)
	for mat: StandardMaterial3D in m.lights:
		var e: float = mat.get_meta("energy", 1.4)
		var c: Color = mat.get_meta("col", Color.WHITE)
		mat.albedo_color = c if frac > 0.0 else c.darkened(0.8)
		if frac <= 0.0:
			mat.emission_energy_multiplier = 0.0
		elif not online:
			mat.emission_energy_multiplier = 0.0
		elif frac < 0.5:
			# Damaged: the lights stutter.
			mat.emission_energy_multiplier = e * (0.35 if fmod(now * 5.3 + mat.get_instance_id() * 0.01, 1.0) < 0.2 else 1.0)
		else:
			mat.emission_energy_multiplier = e
	_drive_key(m, frac, online, now)
	var fan: Node3D = (m.root as Node3D).get_node_or_null("Fan")
	if fan and frac > 0.0 and online:
		fan.rotate_object_local(Vector3.UP, 0.25)
	var fz: Node3D = (m.root as Node3D).get_node_or_null("FanZ")
	if fz and frac > 0.0 and online:
		fz.rotate_object_local(Vector3.BACK, 0.3)
	var dish: Node3D = (m.root as Node3D).get_node_or_null("Dish")
	if dish and frac > 0.0 and online:
		dish.rotation.y = now * 0.8


# --- Room mood (rooms-allin r2) ---------------------------------------------------------
# Each room has its own screen colour, lamp colour, wall dressing and ONE
# key light from its hero (vision r1: lit screens are the room's light
# sources; dark corners allowed). Graphics Low keeps only the floor glow.

const SCREEN_COOL := Color(0.45, 0.78, 1.0)
const SCREEN_AMBER := Color(1.0, 0.64, 0.24)
const SCREEN_MED := Color(0.72, 1.0, 0.86)
const SCREEN_GUN := Color(1.0, 0.5, 0.32)
const SCREEN_SHIELD := Color(0.42, 0.95, 0.95)
static var _key_tex: GradientTexture2D


## Roll-out (vision r3): every other room family by the reactor standard:
## [screen/glow colour, wall dressing, one-spot hero, cluster hero, spin part].
const ROOM_KIT := {
	"o2": [Color(0.55, 0.85, 1.0), "coolant", "o2_unit", "o2_unit", "o2_fan"],
	"scanner": [Color(0.3, 1.0, 0.72), "cabinet", "scope", "scope", ""],
	"deep_scanner": [Color(0.3, 1.0, 0.72), "cabinet", "scope", "scope", ""],
	"pd": [Color(1.0, 0.5, 0.32), "ammo", "pd_mount", "pd_mount", ""],
	"rocket": [Color(1.0, 0.62, 0.25), "ammo", "breech", "rocket_rack", ""],
	"strange_launcher": [Color(0.86, 0.90, 0.96), "coolant", "breech", "rocket_rack", ""],   # one warhead, no stacks of rounds on its walls
	"clone": [Color(1.0, 0.62, 0.86), "medcab", "clone_vat", "clone_vat", ""],
	"pod": [Color(0.45, 0.95, 0.85), "cabinet", "pod_tube", "pod_tube", ""],
	"teleporter": [Color(0.56, 0.91, 0.96), "capbank", "", "", ""],   # the light blue of its part; the pad: TelePad
	"tractor": [Color(1.0, 0.85, 0.32), "cabinet", "winch", "winch", ""],
	"hook": [Color(1.0, 0.85, 0.32), "cabinet", "winch", "winch", ""],
	"mining": [Color(1.0, 0.62, 0.28), "cabinet", "refinery", "refinery", ""],
	"collector": [Color(1.0, 0.62, 0.28), "cabinet", "refinery", "refinery", ""],
	"refinery": [Color(1.0, 0.62, 0.28), "coolant", "refinery", "refinery", ""],
	"fabricator": [Color(1.0, 0.86, 0.66), "cabinet", "", "", ""],
	"drones": [Color(0.45, 0.95, 0.85), "tool_wall", "drone_bay", "drone_bay", ""],
	"drones_watch": [Color(1.0, 0.5, 0.32), "boot_rack", "drone_bay", "drone_bay", ""],
	"drones_fight": [Color(1.0, 0.62, 0.42), "ammo_drums", "drone_bay", "drone_bay", ""],
	"drones_guard": [Color(0.5, 0.9, 0.85), "flak_drums", "drone_bay", "drone_bay", ""],
	"dock": [Color(1.0, 0.85, 0.32), "cabinet", "clamp", "clamp", ""],
	"dock_spike": [Color(1.0, 0.85, 0.32), "cabinet", "clamp", "clamp", ""],
	"yard": [Color(1.0, 0.85, 0.32), "cabinet", "clamp", "clamp", ""],
	"gun_desk": [Color(1.0, 0.5, 0.32), "capbank", "", "", ""],   # the guns' red; its desk: _gun_desk
	"jump": [Color(0.74, 0.6, 1.0), "capbank", "jump_core", "jump_core", "jump_ring"],
	"jump_l": [Color(0.74, 0.6, 1.0), "capbank", "jump_core", "jump_core", "jump_ring"],
	"strange_seeder": [Color(0.86, 0.90, 0.96), "capbank", "", "", ""],   # strange matter is black with white cracks: SeedStand
	"ward": [Color(0.42, 0.95, 0.95), "capbank", "capbank", "capbank", ""],   # its ring hangs over the middle: WardRing
	"grinder": [Color(0.86, 0.90, 0.96), "gear_wall", "gear_wall", "", ""],
	"saw": [Color(0.86, 0.90, 0.96), "pulley_wall", "pulley_wall", "", ""],
	"cloak": [CloakWords.INK, "mirror_wall", "veil", "veil", ""],
	"mines": [Color(0.86, 0.90, 0.96), "blast_wall", "blast_wall", "", ""],
	"charge": [Color(1.0, 0.64, 0.24), "capbank", "capbank", "capbank", ""],
	"ram": [Color(1.0, 0.64, 0.24), "capbank", "capbank", "capbank", ""],
	"booster": [Color(1.0, 0.64, 0.24), "coolant", "capbank", "capbank", ""],
	"prism": [Color(1.0, 0.5, 0.32), "prism_stand", "breech", "gun_laser", ""],
	"emitter": [Color(1.0, 0.5, 0.32), "capbank", "breech", "gun_laser", ""],
	# r5: small gun rooms carry their identity on the wall pieces (the
	# gunner hides the breech): coil, fork, cradle, tube, lens, spark gap.
	"ion": [Color(0.45, 0.75, 1.0), "ion_coil", "breech", "gun_laser", ""],
	"emp": [Color(0.85, 1.0, 0.5), "emp_fork", "breech", "gun_laser", ""],
	"stunner": [Color(1.0, 0.6, 0.9), "stun_coil", "breech", "gun_laser", ""],
	"aperture": [Color(1.0, 0.88, 0.65), "lens_wall", "breech", "gun_laser", ""],
	"firebomb": [Color(1.0, 0.5, 0.22), "bomb_cradle", "breech", "rocket_rack", ""],
	"breachbomb": [Color(0.7, 0.82, 0.95), "clamp", "breech", "rocket_rack", ""],
	"probe": [Color(0.45, 0.95, 0.85), "cabinet", "breech", "rocket_rack", ""],
	"probe2": [Color(0.45, 0.95, 0.85), "cabinet", "breech", "rocket_rack", ""],
	"control": [Color(0.45, 0.78, 1.0), "cabinet", "", "holo_table", ""],
	"cargo": [Color(1.0, 0.78, 0.45), "cabinet", "crates", "crates", ""],
	"hatch": [Color(1.0, 0.85, 0.32), "", "locker", "", ""],
	"thruster": [Color(1.0, 0.62, 0.25), "coolant", "", "engine_block", ""],
	"extinguisher": [Color(1.0, 0.5, 0.35), "", "foam_tank", "", ""],
}


static func _room_mood(b: Dictionary, f: String) -> void:
	var own: String = b.get("type", "")   # a type's own kit goes before its family's
	if ROOM_KIT.has(f) or ROOM_KIT.has(own):
		var kit: Array = ROOM_KIT[own if ROOM_KIT.has(own) else f]
		b["screen"] = kit[0]
		b["glow"] = kit[0]
		b["dress"] = kit[1]
		if kit[2] != "":
			b["hero_model"] = kit[2]
		b["kit"] = kit
		return   # the kit is the whole mood (weapons must keep their own dressing)
	match f:
		"helm", "bridge", "command", "control":
			b["screen"] = SCREEN_COOL
			b["glow"] = SCREEN_COOL
		"reactor", "vault", "core_s":
			b["screen"] = SCREEN_AMBER
			b["glow"] = SCREEN_AMBER
			b["dress"] = "coolant"
			b["paint2"] = Color(0.85, 0.66, 0.18)
		"medbay":
			b["screen"] = SCREEN_MED
			b["glow"] = SCREEN_MED
			b["dress"] = "medcab"
			b["paint2"] = Color(0.86, 0.55, 0.66)
		"shield":
			b["screen"] = SCREEN_SHIELD
			b["glow"] = SCREEN_SHIELD
			b["dress"] = "capbank"
			b["hero_model"] = "emitter"
		_:
			if DesignLib.is_weapon(b.get("type", "")):
				b["screen"] = SCREEN_GUN
				b["glow"] = SCREEN_GUN
				b["dress"] = "ammo"
				b["paint2"] = Color(0.8, 0.3, 0.2)
				b["hero_model"] = {"cannon": "gun_cannon_s", "laser": "gun_laser_s"}.get(f, "breech")


## The room's key light (+ a soft floor glow that also stands in for it on
## Graphics Low). Positions in the machine root's spot units.
static func _key_light(b: Dictionary, f: String, w: int, h: int) -> void:
	var pos := Vector3.ZERO
	var col := Color.WHITE
	var energy := 1.0
	var rng := 3.0
	var pulse := 0.0
	var glow_mul := 1.0
	match f:
		"reactor", "vault", "core_s":
			pos = b.get("hero_pos", Vector3.ZERO) + Vector3(0, 1.05, 0)
			col = Color(1.0, 0.86, 0.6).lerp(b.acc, 0.2)
			energy = 1.5
			rng = maxf(w, h) * 0.72
			pulse = 0.3
		"helm", "bridge", "command", "control":
			var seat: Array = b.get("seat", [Vector3.ZERO, 0.0])
			pos = (seat[0] as Vector3) + Vector3(0, 1.25, -0.55)
			col = SCREEN_COOL.lerp(Color.WHITE, 0.35)
			energy = 1.3
			rng = maxf(w, h) * 0.85
		"medbay":
			pos = Vector3(0, 1.35, 0)
			col = SCREEN_MED.lerp(Color.WHITE, 0.3)
			energy = 1.7
			rng = maxf(w, h) * 0.9
		"shield":
			if not b.has("hero_pos"):
				return
			pos = (b.hero_pos as Vector3) + Vector3(0, 1.2, 0)
			# Soft and coloured: a white key bleached the small shield rooms'
			# floor symbol (vision r3).
			col = SCREEN_SHIELD.lerp(Color.WHITE, 0.08)
			energy = 0.7
			rng = maxf(w, h) * 0.7
			pulse = 0.15
			glow_mul = 0.4
		_:
			if b.has("kit") and b.has("hero_pos"):
				# Roll-out rooms: a soft key in the room's own hue.
				pos = (b.hero_pos as Vector3) + Vector3(0, 1.15, 0.3)
				col = (b.kit[0] as Color).lerp(Color.WHITE, 0.25)
				energy = 1.0
				rng = maxf(w, h) * 0.8
				glow_mul = 0.6
			elif DesignLib.is_weapon(b.get("type", "")) and b.has("hero_pos"):
				pos = (b.hero_pos as Vector3) + Vector3(0, 1.1, 0.3)
				col = SCREEN_GUN.lerp(Color.WHITE, 0.45)
				energy = 1.3
				rng = maxf(w, h) * 0.85
			else:
				return
	var light := OmniLight3D.new()
	light.name = "Key"
	light.position = pos
	light.light_color = col
	if RoomLook.calm:   # the floor has a light of its own: people must not bleach in this one
		energy *= 0.7
	light.light_energy = energy
	light.omni_range = rng
	light.omni_attenuation = 1.4
	light.visible = Quality.level != Quality.LOW
	(b.root as Node3D).add_child(light)
	if _key_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))   # before the point between them: after it, 1 is that point
		g.add_point(0.45, Color(1, 1, 1, 0.45))
		_key_tex = GradientTexture2D.new()
		_key_tex.gradient = g
		_key_tex.fill = GradientTexture2D.FILL_RADIAL
		_key_tex.fill_from = Vector2(0.5, 0.5)
		_key_tex.fill_to = Vector2(1.0, 0.5)
		_key_tex.width = 64
		_key_tex.height = 64
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dm.albedo_texture = _key_tex
	dm.disable_receive_shadows = true
	var q := QuadMesh.new()
	q.orientation = PlaneMesh.FACE_Y
	q.size = Vector2.ONE * rng * 1.1
	var decal := MeshInstance3D.new()
	decal.name = "KeyGlow"
	decal.mesh = q
	decal.material_override = dm
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal.position = Vector3(pos.x, 0.02, pos.z)
	(b.root as Node3D).add_child(decal)
	b["key"] = {"light": light, "mat": dm, "col": col, "energy": energy, "pulse": pulse, "glow_a": (0.36 if Quality.level != Quality.LOW else 0.5) * glow_mul}


## Key light by state: steady (reactor breathes), damaged = stuttering and
## dimmer with a smoke wisp, broken = dead dark with smoke, offline = low.
static func _drive_key(m: Dictionary, frac: float, online: bool, now: float) -> void:
	if not m.has("key"):
		return
	var k: Dictionary = m.key
	var light: OmniLight3D = k.light
	var p := 1.0
	if frac <= 0.0:
		p = 0.0
	elif not online:
		p = 0.0   # rooms-alive r2: a room without power is dark
	elif frac < 0.5:
		var r := fmod(now * 6.7 + light.get_instance_id() * 0.37, 1.0)
		p = 0.08 if r < 0.25 else (0.35 if r < 0.4 else 0.6)
	else:
		p = 1.0 + float(k.pulse) * sin(now * 1.6)
	# The machine's own light sinks with the room's lamps: a ship in a fight,
	# thin air. It is most of the light on a floor, and used to hide both.
	p *= float(m.get("room_light", 1.0))
	light.light_energy = float(k.energy) * p
	var c: Color = k.col
	(k.mat as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, float(k.glow_a) * clampf(p, 0.0, 1.3))
	# Smoke wisp over the hero while damaged or broken.
	var hurt := frac < 0.5
	var wisp: Node3D = (m.root as Node3D).get_node_or_null("Wisp")
	if hurt and wisp != null and wisp.get_meta("heavy") != (frac <= 0.0):
		wisp.name = "OldWisp"   # damaged first, broken now: it kept the thin one
		wisp.queue_free()
		wisp = null
	if hurt and wisp == null:
		wisp = _wisp(frac <= 0.0)
		wisp.name = "Wisp"
		wisp.set_meta("heavy", frac <= 0.0)
		# Out of the top, not inside the machine; a damaged one's beside the
		# plate and the bar over it, which would hide so little smoke.
		wisp.position = Vector3(light.position.x + (0.0 if frac <= 0.0 else 0.75), 1.25, light.position.z)
		(m.root as Node3D).add_child(wisp)
	if wisp != null:
		wisp.visible = hurt


## A thin grey smoke thread rising from a hurt machine (thicker when broken).
static func _wisp(heavy: bool) -> Node3D:
	var w := CPUParticles3D.new()
	w.local_coords = true
	w.amount = 22 if heavy else 18
	w.lifetime = 2.6
	w.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	w.emission_sphere_radius = 0.15
	w.direction = Vector3.UP
	w.spread = 12.0
	w.gravity = Vector3(0, 0.35, 0)
	w.initial_velocity_min = 0.2
	w.initial_velocity_max = 0.35
	w.scale_amount_min = 1.2 if heavy else 1.0
	w.scale_amount_max = 2.0 if heavy else 1.6
	var grow := Curve.new()   # a thread at the machine, wider as it goes up
	grow.add_point(Vector2(0, 0.4))
	grow.add_point(Vector2(1, 1.0))
	w.scale_amount_curve = grow
	w.mesh = _quad(_soft_mat("smoke_puff", false), 1.0)
	# Dark: the floors and the machines are pale. It thins out to nothing.
	var wg := Gradient.new()
	wg.set_color(0, Color(0.16, 0.16, 0.18, 0.0))
	wg.set_color(1, Color(0.30, 0.31, 0.34, 0.0))   # first, or it ends in solid white
	wg.add_point(0.12, Color(0.16, 0.16, 0.18, 0.95))
	wg.add_point(0.6, Color(0.24, 0.25, 0.28, 0.8))
	w.color_ramp = wg
	w.preprocess = 2.0
	return w


# --- Trouble effects ------------------------------------------------------------------

static func _soft_mat(texname: String, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	# Without this the particle scale is ignored and every spark drew a
	# full metre wide (rooms-allin r2: the "powered-up" white bloom).
	m.billboard_keep_scale = true
	m.albedo_texture = tex(texname)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _quad(mat: Material, size := 1.0) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	q.material = mat
	return q


## Real work at the tool tip (lift 2, vision: only real work shows): a few
## small pale grey flecks, emitting only while the job really moves forward
## (part HP rising). Short, cool and few: never the hot burst of a BROKEN
## part, never fire orange. Same material kind as sparks() (no new shader).
static func work_sparks() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "WorkSparks"
	p.local_coords = false   # flecks stay where they flew while the hand moves
	p.emitting = false
	p.amount = 12
	p.lifetime = 0.3
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.03
	p.direction = Vector3.UP
	p.spread = 75.0
	p.gravity = Vector3(0, -7.0, 0)
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.8
	p.scale_amount_min = 0.04
	p.scale_amount_max = 0.07
	p.mesh = _quad(_soft_mat("soft_glow", true), 1.0)
	var g := Gradient.new()
	g.set_color(0, Color(0.92, 0.94, 0.96, 1.0))
	g.set_color(1, Color(0.55, 0.58, 0.62, 0.0))
	p.color_ramp = g
	return p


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
	# Hot orange-white sparks fading to ember (a failure, not power).
	g.set_color(0, Color(1.0, 0.85, 0.55, 1))
	g.set_color(1, Color(1.0, 0.35, 0.1, 0))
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
	light.light_color = Color(1.0, 0.6, 0.3)
	light.omni_range = 1.8
	light.light_energy = 0.0
	light.position.y = 1.0
	root.add_child(light)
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
	# Escaping air is ArtFx.air_streaks (interior._make_breach): no glow emitter here, the hole stays dark.
	return root


# --- Crew figures ----------------------------------------------------------------------

## A crew member: the art thread's spacer (Art.avatar, 1.8 m, faces -Z,
## origin at the body centre as the walking code stores it).
## race: a key of Skill.RACES.
static func crew_figure(team: int, race := "human") -> Node3D:
	var av: Dictionary = Art.avatar(team, race)
	var root: Node3D = av.root
	root.set_meta("av", av)
	root.set_meta("race", race)
	return root


## The figure becomes somebody of another race; the node, its place and what
## else hangs on it (a name tag) stay.
static func figure_race(fig: Node3D, team: int, race: String) -> void:
	if fig.get_meta("race", "human") == race:
		return
	var now := crew_figure(team, race)
	var old: Dictionary = fig.get_meta("av", {})
	for k in ["upper", "leg_l", "leg_r"]:
		(old[k] as Node3D).free()
	for ch in now.get_children():
		now.remove_child(ch)
		fig.add_child(ch)
	var av: Dictionary = now.get_meta("av")
	av.root = fig
	fig.set_meta("av", av)
	fig.set_meta("race", race)
	now.free()


## The figure's last move: down on its side, then gone (it frees itself).
static func crew_fall(fig: Node3D, floor_y: float, aside := Vector3.ZERO) -> void:
	CrewArt.fall(fig, floor_y, aside)


## An NPC crew drone (not a person; art DroneArt): same origin and facing
## as crew_figure, for the seat. drone_pose(fig, "work"|"broken", t).
static func drone_figure(team: int) -> Node3D:
	var f := DroneArt.figure(team)
	RoomLook.in_shade_too(f)
	return f


static func drone_pose(fig: Node3D, state: String, t: float) -> void:
	DroneArt.pose(fig, state, t)


## Pose a crew figure with art's modes: pose "walk"/"idle" (speed in m/s),
## "sit", "work" (repair), "carry", "plug" (amount = push depth 0..1) or
## "extinguish". t = time in seconds.
static func crew_pose(fig: Node3D, pose: String, speed: float, t: float, amount := -1.0) -> void:
	var av: Dictionary = fig.get_meta("av", {})
	if av.is_empty():
		return
	if fig.has_meta("kneel_y"):
		# Back up from a kneel (seal) before any other pose.
		fig.position.y = float(fig.get_meta("kneel_y"))
		fig.remove_meta("kneel_y")
	if pose == "sit_work":
		_sit_work(fig, av, t, maxf(amount, -1.0))
		return
	if pose in ["reach", "seal", "spray"]:
		_stand_work(fig, av, pose, t)
		return
	var walk := clampf(speed / 4.0, 0.0, 1.0)
	var mode: String = {"walk": "", "idle": "", "work": "repair"}.get(pose, pose)
	Art.avatar_pose(av, t * 9.0, amount if amount >= 0.0 else (walk if mode in ["", "carry"] else 0.0), mode)


## Crew at work (rooms-alive r2, vision: "readable from the play camera,
## still calm"). A seated figure runs a slow loop of big, held beats, each
## one readable at play distance: hands sweep the desk, one arm reaches up to
## the screen, then the whole upper body turns to a crewmate and holds.
## since_hit = game seconds since a hit on the room (<0 none): the whole
## upper body is thrown back and settles over SIT_FLINCH_T. Only the upper
## body and arms move: the figure never leaves its seat or its tile.
const SIT_LOOP := 9.0
const SIT_FLINCH_T := 0.8

static func _beat(u: float, a: float, b: float, ramp := 0.08) -> float:
	return smoothstep(a, a + ramp, u) * (1.0 - smoothstep(b - ramp, b, u))

static func _sit_work(fig: Node3D, av: Dictionary, t: float, since_hit: float) -> void:
	Art.avatar_pose(av, 0.0, 0.0, "sit")
	var id := fig.get_instance_id()
	var o := float(id % 997) * 0.37
	var side := 1.0 if (id / 7) % 2 == 0 else -1.0     # which crewmate it turns to
	var u := fposmod(t / SIT_LOOP + o * 0.13, 1.0)
	var type_k := _beat(u, 0.0, 0.36) + _beat(u, 0.94, 1.1)
	var reach := _beat(u, 0.36, 0.6, 0.07)
	var turn := _beat(u, 0.62, 0.94, 0.06)
	var up: Node3D = av.upper
	# Typing: both hands sweep side to side over the desk, the body follows.
	var sweep := sin(t * 1.4 + o)
	var ax_l := 1.0 + 0.14 * sin(t * 2.8 + o)
	var ax_r := 1.0 + 0.14 * sin(t * 2.8 + o + 2.4)
	var fl := 0.45
	var fr := 0.45
	var z_l := 0.1 + 0.32 * sweep * type_k
	var z_r := -0.1 + 0.32 * sweep * type_k
	var rx := -0.12
	var ry := 0.2 * sweep * type_k
	var rz := -0.08 * sweep * type_k
	# Reach: right arm up and out to the screen, the body leans in after it.
	ax_r = lerpf(ax_r, 1.95, reach)
	fr = lerpf(fr, 0.0, reach)
	z_r = lerpf(z_r, -0.25, reach)
	rx = lerpf(rx, -0.36, reach)
	ry = lerpf(ry, -0.3, reach)
	rz = lerpf(rz, -0.16, reach)
	# Turn: the whole upper body swings round to a crewmate and holds, the
	# near hand open towards them; the other rests on the desk.
	ry = lerpf(ry, 0.85 * side, turn)
	rx = lerpf(rx, 0.04, turn)
	rz = lerpf(rz, 0.14 * side, turn)
	var near_ax := 1.2
	var near_f := 0.55
	if side > 0.0:
		ax_l = lerpf(ax_l, near_ax, turn); fl = lerpf(fl, near_f, turn); z_l = lerpf(z_l, 0.35, turn)
		ax_r = lerpf(ax_r, 0.8, turn); fr = lerpf(fr, 0.9, turn); z_r = lerpf(z_r, -0.1, turn)
	else:
		ax_r = lerpf(ax_r, near_ax, turn); fr = lerpf(fr, near_f, turn); z_r = lerpf(z_r, -0.35, turn)
		ax_l = lerpf(ax_l, 0.8, turn); fl = lerpf(fl, 0.9, turn); z_l = lerpf(z_l, 0.1, turn)
	# Flinch: thrown back fast, arms up to the face, a small overshoot, settle.
	if since_hit >= 0.0 and since_hit < SIT_FLINCH_T:
		var s := since_hit
		var k := s / 0.1 if s < 0.1 else exp(-(s - 0.1) * 5.5) * cos((s - 0.1) * 7.0)
		rx += 0.6 * k
		rz += 0.2 * side * maxf(k, 0.0)
		var arms := clampf(k, 0.0, 1.0)
		ax_l = lerpf(ax_l, 1.35, arms)
		ax_r = lerpf(ax_r, 1.35, arms)
		fl = lerpf(fl, 1.5, arms)
		fr = lerpf(fr, 1.5, arms)
		z_l = lerpf(z_l, 0.3, arms)
		z_r = lerpf(z_r, -0.3, arms)
	up.rotation = Vector3(rx, ry, rz)
	for k2 in [["arm_l", ax_l, z_l], ["arm_r", ax_r, z_r], ["fore_l", fl, 0.0], ["fore_r", fr, 0.0]]:
		var n: Node3D = av.get(k2[0])
		if n:
			n.rotation.x = k2[1]
			if k2[0].begins_with("arm"):
				n.rotation.z = k2[2]
	CrewArt.fit_race(av)


## Hands-on work while R is held (rooms-alive r2, vision: "put the reach
## where it is true"). reach = leaning into the open panel of the part being
## repaired, the tool hand deep inside, the other hand braced on the casing;
## seal = bent low over a breach, both hands smearing the patch side to side;
## spray = the extinguisher stance, the nozzle swept across the fire. Upper
## body and arms only: the feet stay on their tile, the helmet stays in view.
const KNEEL_DROP := 0.3

static func _stand_work(fig: Node3D, av: Dictionary, pose: String, t: float) -> void:
	var o := float(fig.get_instance_id() % 997) * 0.37
	var up: Node3D = av.upper
	match pose:
		"reach":
			Art.avatar_pose(av, t * 9.0, 0.0, "repair")
			up.rotation = Vector3(-0.42, 0.18 + 0.06 * sin(t * 0.8 + o), 0)
			_arm(av, "r", 1.75 + 0.14 * sin(t * 3.4 + o), 0.05 + 0.1 * maxf(0.0, sin(t * 3.4 + o)), -0.12)
			_arm(av, "l", 1.15, 0.85, 0.3)
		"seal":
			Art.avatar_pose(av, t * 9.0, 0.0, "repair")
			var sw := sin(t * 1.9 + o)
			# Down on one knee at the hole (reads from above: the figure
			# drops low and the legs fold), body bent over the patch.
			up.rotation = Vector3(-0.55, 0.22 * sw, 0)
			fig.set_meta("kneel_y", fig.position.y)
			fig.position.y -= KNEEL_DROP * fig.scale.y
			for k3 in [["leg_r", PI / 2.0], ["shin_r", -PI / 2.0], ["leg_l", 0.15], ["shin_l", -1.45]]:
				var n3: Node3D = av.get(k3[0])
				if n3:
					n3.rotation.x = k3[1]
			_arm(av, "r", 1.3 + 0.08 * sw, 0.5, -0.12 + 0.3 * sw)
			_arm(av, "l", 1.3 - 0.08 * sw, 0.5, 0.12 + 0.3 * sw)
		"spray":
			Art.avatar_pose(av, t * 9.0, 0.0, "extinguish")
			up.rotation.y = 0.28 * sin(t * 1.5 + o)
			up.rotation.x = -0.12
	CrewArt.fit_race(av)


static func _arm(av: Dictionary, side: String, ax: float, fore: float, z: float) -> void:
	var a: Node3D = av.get("arm_" + side)
	var f: Node3D = av.get("fore_" + side)
	if a:
		a.rotation.x = ax
		a.rotation.z = z
	if f:
		f.rotation.x = fore


## Puts prop (or null) in the figure's hands: socket "carry" (both hands,
## chest), "hand_r" or "hand_l".
static func crew_hold(fig: Node3D, prop: Node3D, socket := "carry") -> void:
	var av: Dictionary = fig.get_meta("av", {})
	if not av.is_empty():
		Art.avatar_hold(av, prop, socket)


# --- Machinery on the floor plan (layouts) -----------------------------------
## G (v1): "paths unclear... builder must show internals". FloorPlan splits
## every cell into 1 m spots: "x" machine (solid), "." floor, "s" the station
## where crew stand to work the part. PLAN_ART draws machinery ONLY on "x"
## spots, consoles face the "s" spot from the next machine spot, and seats
## stand on it, so what you see is exactly what blocks you and what the
## builder shows. Knob: false = the older free-placed rooms.
const PLAN_ART := true
const SPOT := 1.0

## plan = FloorPlan.of_part(...) ({Vector2i(i, k): char}), w x h spots, in
## the room's own space centred on the footprint (no extra scale).
## Knob (art v0.15 style sheet): only the hero machine stands; other
## machine spots are kerbs. false = the old cabinet on every spot.
const ONE_HERO := true


static func _largest(clusters: Array) -> int:
	var best := 0
	for k in clusters.size():
		if (clusters[k] as Array).size() > (clusters[best] as Array).size():
			best = k
	return best


const MEDBED_SHEET := Color(0.6, 0.64, 0.68)   # not blown out under the key light (vision r2)
static var _kerb_mat: StandardMaterial3D
static var _kerb_top: StandardMaterial3D
static var _wall_mat: StandardMaterial3D
static var _plate_mat: StandardMaterial3D


## Vision r2: the other machine spots become ONE long low unit along each
## wall (spots side by side merge: every piece fills its spot's full length)
## and a flat floor plate in the open, so the room's middle stays clear and
## the painted symbol shows. wall = the outward side (Vector2i) or ZERO.
const UNIT_DIM := 0.2   # wall units in a room with a seat: the seat's own screen is the one lit thing at hand height

static func _wall_unit(b: Dictionary, pos: Vector3, wall: Vector2i) -> void:
	if _wall_mat == null:
		_wall_mat = _mat_flat(Color(0.46, 0.48, 0.52), 0.55)
		_plate_mat = _mat_flat(Color(0.3, 0.31, 0.34), 0.8)
	if wall == Vector2i.ZERO:
		# Open-floor spots stay bare deck (vision r6: the flat grey plate
		# read as a missing texture next to the symbol).
		return
	var out := Vector3(wall.x, 0, wall.y)
	if RoomModels.has("cabinet"):
		var dress: String = b.get("dress", "cabinet")
		if dress == "":
			dress = "cabinet"
		if not RoomModels.has(dress):
			dress = "cabinet"
		var unit := _model(b, dress, b.get("paint2", b.team), b.acc, pos + out * 0.27, atan2(-out.x, -out.z))
		unit.set_meta("solid", true)
		if b.get("seated", false):
			unit.set_meta("dim", UNIT_DIM)
			RoomModels.set_power(unit, 1.0)
		return
	var along_x := wall.y != 0
	var size := Vector3(1.0, 0.62, 0.46) if along_x else Vector3(0.46, 0.62, 1.0)
	var c := pos + out * 0.27
	_box(b, c + Vector3(0, 0.31, 0), size, _wall_mat)
	# A lit strip along the front top edge in the room's colour, continuous
	# from spot to spot: the unit reads as one long console bank.
	var strip := Vector3(1.0, 0.04, 0.04) if along_x else Vector3(0.04, 0.04, 1.0)
	_box(b, c - out * 0.22 + Vector3(0, 0.6, 0), strip, _light(b, b.acc, 1.0))


## A machine spot with no machine: a low dark kerb with a floor grate, so
## nobody tries to walk there (the plan keeps it blocked) and the floor
## symbol shows through.
static func _kerb(b: Dictionary, pos: Vector3) -> void:
	if _kerb_mat == null:
		_kerb_mat = _mat_flat(Color(0.17, 0.18, 0.2), 0.7)
		_kerb_top = _mat_flat(Color(0.26, 0.27, 0.3), 0.6)
	# Outline only: the floor (and its painted symbol) shows inside.
	for e in [Vector3(0, 0, -0.43), Vector3(0, 0, 0.43)]:
		_box(b, pos + e + Vector3(0, 0.08, 0), Vector3(0.94, 0.16, 0.08), _kerb_mat)
	for e in [Vector3(-0.43, 0, 0), Vector3(0.43, 0, 0)]:
		_box(b, pos + e + Vector3(0, 0.08, 0), Vector3(0.08, 0.16, 0.78), _kerb_mat)
	for i in 3:
		_box(b, pos + Vector3(-0.22 + i * 0.22, 0.02, 0), Vector3(0.05, 0.02, 0.78), _kerb_top)


## Clusters of machine spots (4-neighbour), in reading order.
static func _clusters(plan: Dictionary) -> Array:
	var seen := {}
	var out := []
	for sp: Vector2i in plan:
		if plan[sp] != "x" or seen.has(sp):
			continue
		var cl := []
		var todo := [sp]
		seen[sp] = true
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			cl.append(c)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if plan.get(n, ".") == "x" and not seen.has(n):
					seen[n] = true
					todo.append(n)
		out.append(cl)
	return out


## The side of a two-spot bank its wall is on (ZERO = no wall behind it).
static func _bank_wall(plan: Dictionary, bank: Array) -> Vector2i:
	var wall := Vector2i.ZERO
	for c: Vector2i in bank:
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			if not plan.has(c + d):
				wall = d
	return wall


## Where a respawned person gets off the medbay's respawn bed (the marked
## frame beside it), ship-local metres on the floor. Vector3.INF = this part
## has no such bed. Pure plan maths: the host asks without any visuals.
static func wake_spot(ship: Node, part: int) -> Vector3:
	var type: String = ship.types[part]
	if Defs.family(type) != "medbay" or not PLAN_ART:
		return Vector3.INF
	var size: Vector3i = ship.sizes[part]
	var base: Vector3i = Defs.MODULES.get(type, {}).get("size", Vector3i.ONE)
	var rot := 1 if size != base and size == Vector3i(base.z, base.y, base.x) else 0
	var plan := FloorPlan.of_part(type, size, rot, ship.facing_of[part] if part < ship.facing_of.size() else "")
	for cl: Array in _clusters(plan):
		if cl.size() != (4 if mini(size.x, size.z) == 2 else 2):
			continue
		var at := Vector2.ZERO
		if cl.size() == 4:   # the big medbay's stands free in the middle, its front to the stern
			at = Vector2(size.x * FloorPlan.SPOTS - 1, size.z * FloorPlan.SPOTS - 1) * 0.5 + Vector2(0, RespawnBed.WAKE.z / FloorPlan.SPOT)
		else:
			at = (Vector2(cl[0]) + Vector2(cl[1])) * 0.5 - Vector2(_bank_wall(plan, cl)) * 1.0
		at -= Vector2(size.x * FloorPlan.SPOTS - 1, size.z * FloorPlan.SPOTS - 1) * 0.5
		var mid := Vector3.ZERO
		var tiles: Array = ship.cells_of(part)
		for t: Vector3i in tiles:
			mid += ShipInterior.tile_center(t)
		return mid / tiles.size() + Vector3(at.x, 0, at.y) * FloorPlan.SPOT
	return Vector3.INF


## manned = somebody can sit at it: a gun the pilot fires has no seat, so it gets
## no chair and no lit stand either.
static func plan_machine(type: String, plan: Dictionary, w: int, h: int, metal: Material, team_col: Color, manned := true, ladders: Array[Vector2i] = []) -> Dictionary:
	var b := {"root": Node3D.new(), "lights": [], "models": [], "metal": metal, "team": team_col, "acc": accent(type), "type": type}
	b.root.name = "Machinery"
	var f := Defs.family(type)
	_room_mood(b, f)
	var at := func(sp: Vector2i) -> Vector3:
		return Vector3((sp.x - (w - 1) * 0.5) * SPOT, 0.0, (sp.y - (h - 1) * 0.5) * SPOT)
	var is_x := func(sp: Vector2i) -> bool:
		return plan.get(sp, ".") == "x"
	var clusters := _clusters(plan)
	var stations := []
	for sp: Vector2i in plan:
		if plan[sp] == "s":
			stations.append(sp)
	stations.sort()
	if f in ["extinguisher", "hatch"]:
		# Wall-mounted parts: no machine spots, the cabinet / hatch sits in
		# the wall itself.
		if f == "extinguisher":
			_extinguisher(b, Vector2(w, h) * SPOT)
		else:
			_hatch(b, Vector2(w, h) * SPOT)
		# Roll-out: one dressing hero in a corner (corners never hold a
		# door), back to the -Z wall: suit locker by the hatch, foam tank
		# at the fire station.
		if b.has("hero_model") and RoomModels.has(b.hero_model):
			var corner := Vector2i(0, 0) if f == "hatch" else Vector2i(w - 1, 0)
			var hp: Vector3 = at.call(corner)
			b["hero_pos"] = hp
			_model(b, b.hero_model, b.acc, b.acc, hp, 0.0).set_meta("solid", true)
		_key_light(b, f, w, h)
		return b
	if f == "pod":   # the pod and its battery post: PodStand, set in by the interior
		b["models"] = []
		for c in [Vector2i(0, 0), Vector2i(w - 1, h - 1)]:
			_wall_unit(b, at.call(c), Vector2i(0, -1 if c.y == 0 else 1) if h > w else Vector2i(-1 if c.x == 0 else 1, 0))
		b["hero_pos"] = Vector3.ZERO
		_key_light(b, f, w, h)
		return b
	if type == "gun_desk":   # two switch cabinets, a cable from each to the desk that shows the guns (ChartTable, set in by the interior)
		b["hero_pos"] = at.call(Vector2i(1, 2)) + Vector3(0, 0, -0.10)
		var desk := {"root": Node3D.new(), "metal": metal, "acc": b.acc, "lights": b.lights}
		_hero_monitors(desk, Vector2(0.92, 0.92))
		desk.root.position = b.hero_pos
		desk.root.set_meta("solid", true)
		b.root.add_child(desk.root)
		b["chart_r"] = desk.chart_r
		var rubber := _mat_flat(Color(0.07, 0.07, 0.08), 0.8)
		for q: int in [0, 2]:
			var c: Vector3 = at.call(Vector2i(q, 0))
			_wall_unit(b, c, Vector2i(q - 1, 0))
			var to: Vector3 = b.hero_pos + Vector3((q - 1) * 0.30, 0, -0.10)
			var from := Vector3(c.x + (q - 1) * 0.10, 0, c.z + 0.30)
			_box(b, Vector3(from.x, 0.03, (from.z + to.z) * 0.5), Vector3(0.09, 0.06, to.z - from.z), rubber)
			_box(b, Vector3((from.x + to.x) * 0.5, 0.03, to.z), Vector3(absf(from.x - to.x) + 0.09, 0.06, 0.09), rubber)
		_key_light(b, f, w, h)
		return b
	if f == Fabricator.PART:
		FabArt.build(b, w, h)
		_key_light(b, f, w, h)
		return b
	# Station consoles: on the machine spot next to the station (front
	# first), facing the crew member who stands on it. Seat parts get a chair
	# on the station spot itself.
	var seat_part: bool = f in ["helm", "bridge", "command", "control"] or (DesignLib.is_weapon(type) and manned)
	b["seated"] = seat_part
	# Only the bow row of a bridge is the flight deck (one canopy each);
	# stations further back get standing terminals (vision r2: no desk piles).
	var front_row := 1 << 20
	for s0: Vector2i in stations:
		front_row = mini(front_row, s0.y)
	var used := {}
	var bare := false   # a work spot nobody works at: the feeds dress the room instead
	var socket_spot := Vector2i(-1, -1)
	for s: Vector2i in stations:
		var dir := Vector2i.ZERO
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			if is_x.call(s + d) and not used.has(s + d):
				dir = d
				break
		var sp3: Vector3 = at.call(s)
		if dir != Vector2i.ZERO:
			used[s + dir] = true
			if socket_spot.x < 0:
				socket_spot = s + dir
			var d3 := Vector3(dir.x, 0, dir.y)
			# Console yaw: its +z (the side the crew faces) points at the station.
			var yaw := atan2(-d3.x, -d3.z)
			_console(b, sp3 + d3 * 0.62, yaw, seat_part and b.get("seat", null) == null)
			if seat_part and b.has("seat"):
				b.seat = [sp3 + d3 * 0.12, yaw]
		elif f in ["helm", "bridge", "command"] and s.y == front_row and RoomModels.has("console") and _cockpit(b, plan, s, sp3, at, used, is_x, f != "helm", w):
			pass
		elif seat_part and not b.has("seat"):
			# No machine beside it: a standing terminal at the spot's front edge.
			# Only at the seat: a lit stand says "work here" (vision 24 Dec), so
			# no other spot of a room has one.
			_model(b, "terminal", b.team, b.acc, sp3 + Vector3(0, 0, -0.42), 0.0).set_meta("solid", true)
			b["seat"] = [sp3, 0.0]
		else:
			bare = true
	# Hero machine on the biggest cluster (3+ spots), small units elsewhere.
	var works: bool = type in ["grinder", "saw", "mines"]   # its machine is a RoomWorks, set in by the interior
	if works:
		b["hero_pos"] = Vector3.ZERO
	var hero := -1
	for k in clusters.size():
		var cl2: Array = clusters[k]
		if not works and cl2.size() >= 3 and (hero < 0 or cl2.size() > (clusters[hero] as Array).size()):
			hero = k
	if f in ["bridge", "command"] and hero >= 0:
		# The captain's table stands clear of a ladder, whose rails hid its bow.
		var clear := func(k: int) -> bool: return not ladders.any(func(c: Vector2i) -> bool: return c in clusters[k])
		if not clear.call(hero):
			for k in clusters.size():
				if (clusters[k] as Array).size() == (clusters[hero] as Array).size() and clear.call(k):
					hero = k
					break
	if f == "rocket" and hero >= 0:
		# Several as big: the one nearest the middle, where the rounds are lifted.
		var off := func(k: int) -> float:
			var m := Vector2.ZERO
			for c: Vector2i in clusters[k]:
				m += Vector2(c)
			return (m / clusters[k].size() - Vector2(w - 1, h - 1) * 0.5).length()
		for k in clusters.size():
			if (clusters[k] as Array).size() == (clusters[hero] as Array).size() and off.call(k) < off.call(hero) - 0.01:
				hero = k
	var rack_spot := Vector2i(-1, -1)
	var power: bool = Defs.MODULES.get(type, {}).has("power_out")
	for k in clusters.size():
		var cl3: Array = clusters[k]
		var i0 := 1 << 20
		var k0 := 1 << 20
		var i1 := -i0
		var k1 := -k0
		for c: Vector2i in cl3:
			i0 = mini(i0, c.x)
			k0 = mini(k0, c.y)
			i1 = maxi(i1, c.x)
			k1 = maxi(k1, c.y)
		if f == "medbay" and cl3.size() == 4:
			var rb := RespawnBed.make(b.team)
			rb.position = (at.call(Vector2i(i0, k0)) + at.call(Vector2i(i1, k1))) * 0.5
			rb.set_meta("solid", true)
			b.root.add_child(rb)
			b["respawn_bed"] = rb
			b["hero_pos"] = rb.position
			continue
		if f == "medbay" and cl3.size() == 2 and RoomModels.has("medbed"):
			# Medbay hero (rooms-allin): a bed with a scanner arch on each
			# two-spot bank, along the wall, crew side to the room.
			var a0: Vector3 = at.call(cl3[0])
			var a1: Vector3 = at.call(cl3[1])
			var mid := (a0 + a1) * 0.5
			var along := (a1 - a0).normalized()
			var wall := _bank_wall(plan, cl3)
			var out := Vector3(wall.x, 0, wall.y)
			if out == Vector3.ZERO:
				out = Vector3(along.z, 0, -along.x)
			# Model: length on x, crew side +z -> +z points away from the wall.
			var yaw := atan2(-out.x, -out.z)
			if mini(w, h) == 3 and not b.has("respawn_bed"):
				# The first bed is the respawn bed (respawn stations).
				var rb := RespawnBed.make(b.team)
				rb.position = mid + out * 0.08
				rb.rotation.y = yaw
				rb.set_meta("solid", true)
				b.root.add_child(rb)
				b["respawn_bed"] = rb
				# 1x2 room: the symbol fills the middle, the line lies in
				# the clear floor past it, on the side away from the station.
				var free := Vector3(0, 0, 1.55) if w == 3 else Vector3(1.75, 0, 0)
				rb.line.transform = rb.transform.affine_inverse() * Transform3D(Basis.IDENTITY, free)
				continue
			_model(b, "medbed", MEDBED_SHEET, b.acc, mid + out * 0.08, yaw).set_meta("solid", true)
			continue
		if k == hero and type == "storage_l":
			# What is really in it, tray by tray.
			b["hero_pos"] = (at.call(Vector2i(i0, k0)) + at.call(Vector2i(i1, k1))) * 0.5
			_stock(b, StockShelf.rack(b.hero_pos, b.acc, b.get("glow", b.acc), SPOT / FloorPlan.SPOT))
			continue
		if type == "cargo":
			if b.has("stock"):
				continue   # all its corners are on it already
			var corners: Array = plan.keys().filter(is_x)
			corners.sort()
			_stock(b, StockShelf.bins(corners.map(func(c): return at.call(c)), b.acc, b.get("glow", b.acc), SPOT / FloorPlan.SPOT))
			continue
		if k == hero and f in ["rocket", "strange_seeder"]:
			b["hero_pos"] = (at.call(Vector2i(i0, k0)) + at.call(Vector2i(i1, k1))) * 0.5   # its rounds (RoundRack) or its seed (SeedStand), set in by the interior
			continue
		if k == hero:
			var sub := Node3D.new()
			sub.position = (at.call(Vector2i(i0, k0)) + at.call(Vector2i(i1, k1))) * 0.5
			b.root.add_child(sub)
			b["hero_pos"] = sub.position
			if not b.has("models"):
				b["models"] = []   # shared with b2 (shallow copy), so states reach hero models
			var b2 := b.duplicate()
			b2.root = sub
			b2.erase("seat")
			# Which side of the cluster faces the hull (most cells with no
			# room tile beyond): big-gun heroes point their barrel there.
			var votes := {}
			for c: Vector2i in cl3:
				for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
					if not plan.has(c + d):
						votes[d] = int(votes.get(d, 0)) + 1
			var best_d := Vector2i(0, -1)
			for d: Vector2i in votes:
				if int(votes[d]) > int(votes.get(best_d, 0)):
					best_d = d
			b2["wall_yaw"] = atan2(-float(best_d.x), -float(best_d.y))
			_hero(b2, f, type, Vector2((i1 - i0 + 1) * SPOT, (k1 - k0 + 1) * SPOT), cl3, Vector2i(i0, k0), at)
			if b2.has("chart_r"):
				b["chart_r"] = b2.chart_r
			continue
		for c: Vector2i in cl3:
			if used.has(c) or (cl3.size() == 1 and ladders.has(c)):
				continue   # nothing stands on a hatch or in front of a ladder
			if power and rack_spot.x < 0:
				rack_spot = c
				continue
			if socket_spot.x < 0 and (Supply.kind(type) == "energy" or f == "pod"):
				socket_spot = c
			# FTL read (art v0.15): one hero machine per room; the other
			# machine spots are low kerbs with a grate, so the painted room
			# symbol shows and the room reads as symbol + one silhouette +
			# console. A room with no hero keeps one unit as its machine.
			if ONE_HERO and (works or hero >= 0 or c != cl3[0] or k != _largest(clusters)):
				var wall := Vector2i.ZERO
				for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
					if not plan.has(c + d):
						wall = d
						break
				_wall_unit(b, at.call(c), wall)
			elif b.has("hero_model") and RoomModels.has(b.hero_model):
				# Rooms without a big machine cluster (small guns, shields):
				# the family's hero model on this spot, back to the wall.
				var wall2 := Vector2i.ZERO
				for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
					if not plan.has(c + d):
						wall2 = d
						break
				var yaw2 := _face_open(plan, c, at)
				if wall2 != Vector2i.ZERO:
					yaw2 = atan2(-float(wall2.x), -float(wall2.y))
				var hp: Vector3 = at.call(c)
				b["hero_pos"] = hp
				# 2 x 2 m heroes (crates) shrink onto one spot.
				var kh: float = 0.62 if b.hero_model in ["crates", "rocket_rack", "holo_table"] else 1.0
				var paint_h: Color = b.acc if b.has("kit") or b.hero_model.begins_with("gun_") else b.team
				_model(b, b.hero_model, paint_h, b.acc, hp, yaw2, kh).set_meta("solid", true)
				var spin: String = "emitter_ring" if b.hero_model == "emitter" else (b.kit[4] if b.has("kit") else "")
				if spin != "" and RoomModels.has(spin):
					_spin_part(b, spin, hp, yaw2, 1.0)
			else:
				_unit(b, f, type, at.call(c), _face_open(plan, c, at))
	if bare and b.has("hero_pos"):
		_feeds(b, plan, w, h)
	_key_light(b, f, w, h)
	# Energy you can see: the reactor's battery rack on a machine spot,
	# the system's socket on the console beside its station.
	if power:
		var rack := Art.cell_rack(int(Supply.REACTOR_STORE))
		var rp: Vector3 = at.call(rack_spot) if rack_spot.x >= 0 else at.call(stations[0] if not stations.is_empty() else Vector2i(1, 1)) + Vector3(0, 0, -0.45)
		rack.position = rp
		rack.rotation.y = _face_open(plan, rack_spot, at) if rack_spot.x >= 0 else 0.0
		b.root.add_child(rack)
		b["rack"] = rack
	elif Supply.kind(type) == "energy" or f == "pod":
		var seg: int = maxi(1, roundi(Supply.capacity(type))) if Supply.kind(type) == "energy" else 1
		var sock := Art.cell_socket(seg)
		var spt: Vector2i = socket_spot if socket_spot.x >= 0 else (stations[0] if not stations.is_empty() else Vector2i(w / 2, h / 2))
		sock.position = at.call(spt) + Vector3(0, 1.15, 0)
		sock.rotation.y = _face_open(plan, spt, at) + PI
		b.root.add_child(sock)
		b["socket"] = sock
		b["segments"] = seg
	return b


## What feeds the big machine: pipes up the bare walls. Unlit, no screen, nothing to stand at, so
## nobody takes them for something to use. They fill the gaps between the wall
## units; one that would stand in a doorway carries "wall_cell" and "wall_dir"
## and the interior takes it out (as with the cockpit's canopies).
const BAND_GREY := Color(0.3, 0.31, 0.34)   # the band on the pipes is dull paint, never taken for a lamp

static func _feeds(b: Dictionary, plan: Dictionary, w: int, h: int) -> void:
	if not RoomModels.has("feed_riser"):
		return
	var mid := Vector2((w - 1) * 0.5, (h - 1) * 0.5)
	for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var cells := (w if d.x == 0 else h) / FloorPlan.SPOTS
		for c in cells:
			# Between this cell and the next no door can be; else its middle.
			for u: float in ([c * 3 + 2.5, c * 3 + 1.0] if c < cells - 1 else [c * 3 + 1.0]):
				var edge := Vector2(u, 0.0 if d.y < 0 else h - 1.0) if d.x == 0 else Vector2(0.0 if d.x < 0 else w - 1.0, u)
				var side := Vector2(0.5, 0) if d.x == 0 else Vector2(0, 0.5)
				var between := fmod(u, 1.0) > 0.1
				var spots := [Vector2i(edge - side), Vector2i(edge + side)] if between else [Vector2i(edge)]
				if spots.any(func(q): return plan.get(q, "x") == "x"):
					continue
				if not between and Defs.family(b.type) in ShipInterior.WINDOW_ROOMS:
					continue   # a window may sit there
				var out := Vector3(d.x, 0, d.y)
				var at := Vector3(edge.x - mid.x, 0, edge.y - mid.y) * SPOT
				var pipes := _model(b, "feed_riser", Color(b.get("paint2", b.acc)).lerp(BAND_GREY, 0.55), b.acc, at + out * 0.32, atan2(-out.x, -out.z))
				if not between:
					pipes.set_meta("wall_cell", Vector2i(edge) / FloorPlan.SPOTS)
					pipes.set_meta("wall_dir", d)
				break


## A seat station with machine spots at its front corners (the helm's
## "x.x / .s."): two angled consoles wrap round a chair facing the bow,
## the middle stays open for a door. False when the corners are not free.
static func _cockpit(b: Dictionary, plan: Dictionary, s: Vector2i, sp3: Vector3, at: Callable, used: Dictionary, is_x: Callable, outer_only := false, w := 3) -> bool:
	var corners := []
	for c in [s + Vector2i(-1, -1), s + Vector2i(1, -1)]:
		if is_x.call(c) and not used.has(c):
			corners.append(c)
	if corners.size() < 2:
		return false
	for c: Vector2i in corners:
		used[c] = true
		# Wide bridges: a desk only on the outer side of each seat, the
		# inner corners stay open between the canopies.
		if outer_only and absf(c.x - (w - 1) * 0.5) < absf(s.x - (w - 1) * 0.5):
			continue
		var cp: Vector3 = at.call(c)
		var to := (sp3 - cp)
		to.y = 0.0
		# Pulled toward the station so the pair reads as one wrap-round desk.
		var pos := cp + to.normalized() * 0.12
		_model(b, "console", b.team, b.acc, pos, atan2(to.x, to.z)).set_meta("solid", true)
	if not b.has("seat"):
		b["seat"] = [sp3 + Vector3(0, 0, 0.05), 0.0]
	_model(b, "chair", b.team, b.acc, sp3 + Vector3(0, 0, 0.05), 0.0).set_meta("soft", true)
	if RoomModels.has("canopy"):
		# Vision r2: a tall curved, lit front screen round the pilot on the
		# bow side, readable from the play camera. Interior keeps the full
		# arc, or the split one where a door opens in the bow wall.
		var o := sp3 + Vector3(0, 0, -0.5)
		var full := _model(b, "canopy", b.team, b.acc, o, 0.0)
		var split := _model(b, "canopy_split", b.team, b.acc, o, 0.0)
		split.visible = false
		full.set_meta("canopy_split", split)
		full.set_meta("cell_x", s.x / FloorPlan.SPOTS)
	return true


## A spinning part of a hero (rings, fans): named "Fan" so set_working
## turns it while the system works. The O2 fan spins round its own hub (z).
static func _spin_part(b: Dictionary, name: String, pos: Vector3, yaw: float, k: float) -> void:
	if name == "o2_fan":
		var hub := Vector3(0, 0.5, 0.33)
		var pivot := Node3D.new()
		pivot.name = "FanZ"
		pivot.position = pos + (hub * k).rotated(Vector3.UP, yaw)
		pivot.rotation.y = yaw
		(b.root as Node3D).add_child(pivot)
		var fan := _model(b, name, b.team, b.acc, Vector3.ZERO, 0.0, k)
		fan.reparent(pivot, false)
		fan.position = -hub * k
		return
	var ring := _model(b, name, b.team, b.acc, pos, yaw, k)
	ring.name = "Fan"


## Yaw that turns a unit on spot c to face its nearest open neighbour (its
## front = +z toward the walkway).
static func _face_open(plan: Dictionary, c: Vector2i, _at: Callable) -> float:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		if plan.has(c + d) and plan[c + d] != "x":
			return atan2(float(d.x), float(d.y))
	return 0.0


## The big machine of a part, filling its main machine cluster (span in m,
## centred on b.root).
static func _hero(b: Dictionary, f: String, type: String, span: Vector2, cl: Array, origin: Vector2i, at: Callable) -> void:
	if b.has("kit") and RoomModels.has(b.kit[3]):
		# Roll-out heroes: models built for 2 x 2 m stand at k = span / 2;
		# one-spot models (about 1 m) grow with the cluster.
		var big2: bool = b.kit[3] in ["crates", "rocket_rack", "holo_table", "gun_laser", "gun_cannon"]
		var k := clampf(minf(span.x, span.y) / (2.0 if big2 else 1.0), 0.6, 1.6)
		if b.kit[3] == "drone_bay":
			k = SPOT / FloorPlan.SPOT   # true size: bodies at crew scale hang from it (BayRack)
		var yaw := 0.0 if b.kit[3] == "drone_bay" else float(b.get("wall_yaw", 0.0))
		var hm := _model(b, b.kit[3], b.acc, b.acc, Vector3.ZERO, yaw, k)
		hm.set_meta("solid", true)
		if b.kit[3] == "drone_bay":
			hm.scale.y = 1.0   # the room is squeezed on the floor only
		if b.kit[3] == "engine_block":
			# The engine fills its nozzle cluster (stretched, not scaled).
			var across := span.x if absf(sin(yaw)) < 0.5 else span.y
			var along := span.y if absf(sin(yaw)) < 0.5 else span.x
			hm.scale = Vector3((across - 0.1) / 2.0, 1.0, (along - 0.1) / 2.0)
		if b.kit[4] != "" and RoomModels.has(b.kit[4]):
			_spin_part(b, b.kit[4], Vector3.ZERO, yaw, k)
		return
	match f:
		"reactor", "vault", "core_s":
			_hero_reactor(b, span)
		"thruster":
			_hero_engine(b, span)
		"shield":
			_hero_shield(b, span)
		"scanner", "deep_scanner":
			_hero_dish(b, span)
		"laser", "ion", "emp", "stunner", "halberd", "emitter", "prism", "aperture", "probe", "probe2", "cannon", "rocket", "pd", "firebomb", "breachbomb":
			_hero_gun(b, span, f)
		"mining":
			_hero_gun(b, span, f)
		"cargo":
			_hero_crates(b, span)
		"helm", "bridge", "command", "control":
			_hero_monitors(b, span)
		"medbay":
			for c: Vector2i in cl:
				_unit(b, f, type, at.call(c) - b.root.position, 0.0)
		_:
			_hero_block(b, span, b.acc, false)


static func _hero_reactor(b: Dictionary, span: Vector2) -> void:
	var k := clampf(minf(span.x, span.y) / 2.0, 0.6, 1.6)
	if RoomModels.has("reactor"):
		_model(b, "reactor", b.acc, b.acc, Vector3.ZERO, 0.0, k).set_meta("solid", true)
		(b.root as Node3D).add_child(RoomLook.hazard_ring(0.9 * k, 1.06 * k))
		return
	_cyl(b, Vector3(0, 0.1, 0), 0.75 * k, 0.2, null, Vector3.ZERO, 0.65 * k, 8)
	_cyl(b, Vector3(0, 0.72, 0), 0.36 * k, 1.05, _light(b, b.acc, 3.0), Vector3.ZERO, -1.0, 16)
	_sphere(b, Vector3(0, 1.3, 0), 0.22 * k, _light(b, b.acc.lightened(0.3), 3.2))
	for y in [0.26, 0.68, 1.1]:
		_cyl(b, Vector3(0, y, 0), 0.46 * k, 0.06, null, Vector3.ZERO, -1.0, 16)
	for a in 4:
		var d := Vector3(cos(a * PI / 2.0 + PI / 4.0), 0, sin(a * PI / 2.0 + PI / 4.0)) * 0.62 * k
		_box(b, d + Vector3(0, 0.7, 0), Vector3(0.1, 1.4, 0.1))


static func _hero_engine(b: Dictionary, span: Vector2) -> void:
	# The engine block: a ribbed housing across the nozzle cells with the
	# combustion chamber glowing through a slot (the bell is outside).
	_box(b, Vector3(0, 0.6, 0), Vector3(span.x - 0.1, 1.2, span.y - 0.1))
	var ribs := maxi(2, int(span.y / 0.6))
	for r in ribs:
		var z := -span.y * 0.5 + (r + 0.5) * span.y / ribs
		_box(b, Vector3(0, 1.22, z), Vector3(span.x - 0.02, 0.06, 0.12))
	_box(b, Vector3(0, 0.75, -span.y * 0.5 + 0.02), Vector3(span.x * 0.6, 0.25, 0.04), _light(b, b.acc, 2.2))
	_cyl(b, Vector3(-span.x * 0.3, 0.2, -span.y * 0.5 - 0.1), 0.08, 0.4)
	_cyl(b, Vector3(span.x * 0.3, 0.2, -span.y * 0.5 - 0.1), 0.08, 0.4)


static func _hero_gun(b: Dictionary, span: Vector2, f: String) -> void:
	# Vision r2: each weapon kind has its own outline from the crew camera.
	var long_x := span.x >= span.y
	var L := maxf(span.x, span.y) - 0.2
	var W := minf(span.x, span.y) - 0.2
	var axis := Vector3(0, 0, PI / 2.0) if long_x else Vector3(PI / 2.0, 0, 0)
	var dirv := Vector3(1, 0, 0) if long_x else Vector3(0, 0, 1)
	var sidev := Vector3(0, 0, 1) if long_x else Vector3(1, 0, 0)
	# Rooms-allin roll-out: big guns get a modelled hero, barrel to the hull.
	# Cannon = shells and a breech, laser family = lens and coolant (vision r3).
	var big := "gun_cannon" if f in ["cannon", "pd"] else ("" if f in ["rocket", "firebomb", "breachbomb", "mining"] else "gun_laser")
	if big != "" and RoomModels.has(big) and minf(span.x, span.y) >= 1.2:
		# Vision r6: a bit smaller and pushed toward the hull it fires
		# through, so the painted floor symbol shows beside it.
		var k := clampf(minf(span.x, span.y) / 2.0, 0.75, 1.3) * 0.82
		var wy := float(b.get("wall_yaw", 0.0))
		var toward := Vector3(-sin(wy), 0, -cos(wy)) * minf(span.x, span.y) * 0.3
		k = 1.0   # the landmarks are drawn at their true size
		toward = Vector3.ZERO
		var gun := _model(b, big, b.acc, b.acc, toward, wy, k)
		gun.set_meta("solid", true)
		if b.get("seated", false):
			gun.set_meta("dim_screen", UNIT_DIM)
			RoomModels.set_power(gun, 1.0)
		return
	if f in ["rocket", "firebomb", "breachbomb"]:
		# A rack of upright launch tubes, open at the top, hazard-striped.
		_box(b, Vector3(0, 0.12, 0), Vector3(span.x - 0.15, 0.24, span.y - 0.15))
		var nx := maxi(2, int(span.x / 0.55))
		var nz := maxi(2, int(span.y / 0.55))
		for i in nx:
			for j in nz:
				var o := Vector3((i + 0.5) * (span.x - 0.3) / nx - (span.x - 0.3) * 0.5, 0, (j + 0.5) * (span.y - 0.3) / nz - (span.y - 0.3) * 0.5)
				_cyl(b, o + Vector3(0, 0.7, 0), 0.19, 0.95, _stripe_mat(), Vector3.ZERO, -1.0, 10)
				_cyl(b, o + Vector3(0, 1.18, 0), 0.13, 0.02, _mat_flat(Color(0.06, 0.06, 0.07)), Vector3.ZERO, -1.0, 10)
	elif f in ["cannon", "pd"]:
		# A fat drum breech on its side, a short thick barrel, shells racked.
		_box(b, Vector3(0, 0.25, 0), Vector3(span.x - 0.15, 0.5, span.y - 0.15))
		_cyl(b, -dirv * L * 0.18 + Vector3(0, 0.85, 0), minf(0.5, W * 0.45), minf(0.9, W * 0.8), null, Vector3(0, 0, PI / 2.0) if not long_x else Vector3(PI / 2.0, 0, 0), -1.0, 16)
		_cyl(b, dirv * L * 0.2 + Vector3(0, 0.85, 0), 0.26, L * 0.55, null, axis, -1.0, 12)
		_cyl(b, dirv * L * 0.47 + Vector3(0, 0.85, 0), 0.32, 0.14, null, axis, -1.0, 12)
		for k in 4:
			_cyl(b, sidev * (W * 0.5 - 0.1) + dirv * (k - 1.5) * 0.22 + Vector3(0, 0.75, 0), 0.07, 0.5, _light(b, Color(0.85, 0.7, 0.4), 0.5))
	else:
		# Lasers and beams: a long slim barrel through lit focusing rings,
		# a capacitor block behind.
		_box(b, -dirv * L * 0.32 + Vector3(0, 0.5, 0), (Vector3(L * 0.3, 1.0, W * 0.8) if long_x else Vector3(W * 0.8, 1.0, L * 0.3)))
		_box(b, -dirv * L * 0.32 + Vector3(0, 0.6, 0) + sidev * W * 0.41, (Vector3(L * 0.22, 0.1, 0.02) if long_x else Vector3(0.02, 0.1, L * 0.22)), _light(b, b.acc, 1.6))
		_cyl(b, dirv * L * 0.12 + Vector3(0, 0.95, 0), 0.1, L * 0.75, null, axis, -1.0, 10)
		for k in 3:
			_cyl(b, dirv * (L * (-0.05 + 0.18 * k)) + Vector3(0, 0.95, 0), 0.24, 0.06, _light(b, b.acc, 1.8), axis, -1.0, 16)
		for e in [-1.0, 1.0]:
			_box(b, dirv * L * 0.12 + Vector3(0, 0.45, 0) + sidev * e * 0.18, Vector3(0.08, 0.9, 0.08))


## Shield generator: an upright ring round a glowing core (vision r2: its
## own outline, not a box).
static func _hero_shield(b: Dictionary, span: Vector2) -> void:
	var r := clampf(minf(span.x, span.y) * 0.5 - 0.1, 0.45, 1.0)
	_cyl(b, Vector3(0, 0.1, 0), r * 0.9, 0.2, null, Vector3.ZERO, r * 0.8, 16)
	var tm := TorusMesh.new()
	tm.inner_radius = r * 0.78
	tm.outer_radius = r * 0.95
	tm.rings = 24
	tm.ring_segments = 8
	var yaw := 0.0 if span.x >= span.y else PI / 2.0
	_mesh(b, tm, Vector3(0, r + 0.25, 0), b.metal, Vector3(PI / 2.0, yaw, 0))
	# The lit inner ring spins (set_working turns "Fan") and carries three
	# beads so the motion reads; the core stays a small, coloured glow so
	# the ring is what the eye takes (vision r3: no blank white egg).
	var fan := Node3D.new()
	fan.name = "Fan"
	fan.position = Vector3(0, r + 0.25, 0)
	(b.root as Node3D).add_child(fan)
	var lit := _mesh(b, tm, Vector3.ZERO, _light(b, b.acc, 1.1), Vector3(PI / 2.0, 0, 0))
	lit.reparent(fan, false)
	lit.scale = Vector3(0.82, 0.5, 0.82)
	var bead_m := _light(b, SCREEN_SHIELD, 1.6)
	for a in 3:
		var ang := a * TAU / 3.0
		var bead := _sphere(b, Vector3(cos(ang), sin(ang), 0) * r * 0.71, 0.06, bead_m)
		bead.reparent(fan, false)
	fan.rotation.y = yaw
	_sphere(b, Vector3(0, r + 0.25, 0), r * 0.2, _light(b, SCREEN_SHIELD.darkened(0.25), 0.8))
	for e in [-1.0, 1.0]:
		_box(b, Vector3(e * r * 0.9, r * 0.5 + 0.1, 0).rotated(Vector3.UP, yaw), Vector3(0.1, r + 0.2, 0.14))


## Scanners: a dish on a mast, tipped up.
static func _hero_dish(b: Dictionary, span: Vector2) -> void:
	var r := clampf(minf(span.x, span.y) * 0.5 - 0.1, 0.45, 1.1)
	_cyl(b, Vector3(0, 0.12, 0), r * 0.6, 0.24, null, Vector3.ZERO, r * 0.5, 12)
	_cyl(b, Vector3(0, 0.55, 0), 0.09, 0.7)
	var dish := _cyl(b, Vector3(0, 1.0, 0), 0.12, 0.32, null, Vector3(-0.55, 0, 0), r, 20)
	dish.name = "Dish"
	_cyl(b, Vector3(0, 1.0, 0) + Vector3(0, 0.3, 0.16), 0.03, 0.55, null, Vector3(-0.55, 0, 0))
	_sphere(b, Vector3(0, 1.32, 0.32), 0.07, _light(b, b.acc, 2.2))


static func _hero_crates(b: Dictionary, span: Vector2) -> void:
	var crate := _mat_flat(Color(0.42, 0.36, 0.3), 0.85)
	var nx := maxi(1, int(span.x / SPOT))
	var nz := maxi(1, int(span.y / SPOT))
	for i in nx:
		for j in nz:
			var o := Vector3((i + 0.5) * SPOT - span.x * 0.5, 0, (j + 0.5) * SPOT - span.y * 0.5)
			_box(b, o + Vector3(0, 0.35, 0), Vector3(0.8, 0.7, 0.8), crate, Vector3(0, 0.15 * ((i + j) % 3 - 1), 0))
			if (i + j) % 2 == 0:
				_box(b, o + Vector3(0, 0.95, 0), Vector3(0.6, 0.5, 0.6), crate, Vector3(0, -0.2, 0))


## A desk of screens across the cluster (bridges, control rooms).
## The captain's table: a square with its corners cut, so a ship from above
## fills it, on a foot and lit round its glass. The ship that lies on it as light
## is ChartTable, set in by the interior.
static func _hero_monitors(b: Dictionary, span: Vector2) -> void:
	var r := minf(span.x, span.y) * 0.5
	var dark := _mat_flat(Color(0.12, 0.13, 0.155), 0.5)
	_cut_block(b, 0.0, 0.10, r * 0.66, r * 0.60, dark)
	_cut_block(b, 0.10, 0.65, r * 0.40, r * 0.46, b.metal)
	_cut_block(b, 0.65, 0.75, r * 0.80, r, b.metal)
	_cut_block(b, 0.75, 0.78, r, r, _light(b, b.acc, 0.8))
	_cut_block(b, 0.78, 0.80, r * 0.95, r * 0.95, _mat_flat(Color(0.045, 0.07, 0.10), 0.25))
	b["chart_r"] = r * 0.95


## A block from y0 to y1, half as wide as low below and as high above, seen from
## above a square with its corners cut (ChartTable.CUT). No bottom.
static func _cut_block(b: Dictionary, y0: float, y1: float, low: float, high: float, mat: Material) -> void:
	var c := ChartTable.CUT - 1.0
	var ring := [Vector2(-c, -1), Vector2(c, -1), Vector2(1, -c), Vector2(1, c), Vector2(c, 1), Vector2(-c, 1), Vector2(-1, c), Vector2(-1, -c)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var at := func(n: int, up: bool) -> Vector3:
		var p: Vector2 = ring[n % 8] * (high if up else low)
		return Vector3(p.x, y1 if up else y0, p.y)
	for n in 8:
		for v: Vector3 in [at.call(n, true), at.call(n + 1, true), at.call(n, false), at.call(n + 1, true), at.call(n + 1, false), at.call(n, false)]:
			st.add_vertex(v)
		if n > 1:
			for v: Vector3 in [at.call(0, true), at.call(n - 1, true), at.call(n, true)]:
				st.add_vertex(v)
	st.generate_normals()
	_mesh(b, st.commit(), Vector3.ZERO, mat)


static func _hero_block(b: Dictionary, span: Vector2, col: Color, orb: bool) -> void:
	_box(b, Vector3(0, 0.5, 0), Vector3(span.x - 0.15, 1.0, span.y - 0.15))
	_box(b, Vector3(0, 1.02, 0), Vector3(span.x - 0.4, 0.04, span.y - 0.4), _light(b, col, 1.2))
	if orb:
		_sphere(b, Vector3(0, 1.3, 0), 0.22, _light(b, col, 1.2))


## One machine spot (1 m) in the part's style; yaw turns its front to the
## walkway.
static func _unit(b: Dictionary, f: String, type: String, p: Vector3, yaw: float) -> void:
	var rot := Vector3(0, yaw, 0)
	var basis := Basis(Vector3.UP, yaw)
	match f:
		"reactor", "vault", "core_s":
			# Capacitor column: light painted steel (QA r3: dark ones read as
			# black blobs from the close camera), lit cap and ring.
			var cap_m := _mat_flat(Color(0.62, 0.64, 0.68), 0.45)
			_cyl(b, p + Vector3(0, 0.08, 0), 0.32, 0.16, null, Vector3.ZERO, 0.28, 10)
			_cyl(b, p + Vector3(0, 0.6, 0), 0.24, 1.0, cap_m, Vector3.ZERO, -1.0, 12)
			_cyl(b, p + Vector3(0, 0.62, 0), 0.25, 0.1, _light(b, b.acc, 1.6), Vector3.ZERO, -1.0, 12)
			_cyl(b, p + Vector3(0, 1.13, 0), 0.2, 0.06, _light(b, b.acc, 1.2), Vector3.ZERO, -1.0, 12)
		"thruster":
			# Fuel tank, banded.
			_cyl(b, p + Vector3(0, 0.55, 0), 0.3, 1.0, _mat_flat(Color(0.5, 0.36, 0.2), 0.7), Vector3.ZERO, -1.0, 12)
			_cyl(b, p + Vector3(0, 0.75, 0), 0.31, 0.07, _stripe_mat(), Vector3.ZERO, -1.0, 12)
		"shield":
			# Emitter pylon.
			_cyl(b, p + Vector3(0, 0.6, 0), 0.12, 1.2)
			_sphere(b, p + Vector3(0, 1.25, 0), 0.13, _light(b, b.acc, 1.1))
			_cyl(b, p + Vector3(0, 0.08, 0), 0.32, 0.16, null, Vector3.ZERO, 0.24, 8)
		"medbay":
			# Bed, head against the machine side.
			var sheet := _mat_flat(Color(0.9, 0.92, 0.95), 0.8)
			_box(b, p + Vector3(0, 0.3, 0), Vector3(0.8, 0.6, 0.9), null, rot)
			_box(b, p + Vector3(0, 0.64, 0), Vector3(0.72, 0.08, 0.84), sheet, rot)
			_box(b, p + basis * Vector3(0, 1.0, -0.42), Vector3(0.5, 0.3, 0.05), _light(b, b.acc, 1.4), rot)
		"cargo":
			var crate := _mat_flat(Color(0.42, 0.36, 0.3), 0.85)
			_box(b, p + Vector3(0, 0.35, 0), Vector3(0.8, 0.7, 0.8), crate, Vector3(0, 0.2, 0))
			_box(b, p + Vector3(0, 0.95, 0), Vector3(0.55, 0.5, 0.55), crate, Vector3(0, -0.15, 0))
		"o2":
			var paint := _mat_flat(Color(0.24, 0.36, 0.46), 0.8)
			_cyl(b, p + Vector3(0, 0.5, 0), 0.3, 0.9, paint, Vector3.ZERO, -1.0, 16)
			_cyl(b, p + Vector3(0, 0.97, 0), 0.3, 0.05, paint, Vector3.ZERO, 0.2, 16)
			_cyl(b, p + Vector3(0, 0.7, 0), 0.305, 0.08, _mat_flat(Color(0.75, 0.77, 0.8), 0.8), Vector3.ZERO, -1.0, 16)
		"scanner", "deep_scanner":
			_cyl(b, p + Vector3(0, 0.45, 0), 0.1, 0.9)
			_cyl(b, p + Vector3(0, 1.0, 0), 0.42, 0.14, null, Vector3(0.5, yaw, 0), 0.12)
			_sphere(b, p + Vector3(0, 1.05, 0), 0.07, _light(b, b.acc, 2.0))
		"clone":
			_cyl(b, p + Vector3(0, 0.1, 0), 0.4, 0.2)
			_cyl(b, p + Vector3(0, 0.7, 0), 0.32, 1.0, _light(b, b.acc, 0.6))
		"helm", "bridge", "command", "control":
			_box(b, p + Vector3(0, 0.5, 0), Vector3(0.85, 1.0, 0.85), null, rot)
			_box(b, p + basis * Vector3(0, 0.95, 0.3), Vector3(0.7, 0.4, 0.04), _light(b, Color("56b4e9"), 0.8), rot)
		"pod":
			var ring := TorusMesh.new()
			ring.inner_radius = 0.3
			ring.outer_radius = 0.42
			_mesh(b, ring, p + Vector3(0, 0.06, 0), b.metal)
			_cyl(b, p + Vector3(0, 0.45, 0), 0.25, 0.8, _mat_flat(Color(0.75, 0.78, 0.8)), Vector3.ZERO, 0.08)
		_:
			if DesignLib.is_weapon(type) or f == "mining":
				# Ammo locker with a hazard stripe.
				_box(b, p + Vector3(0, 0.55, 0), Vector3(0.8, 1.1, 0.8), null, rot)
				_box(b, p + basis * Vector3(0, 0.8, 0.41), Vector3(0.7, 0.08, 0.02), _stripe_mat(), rot)
			else:
				# Equipment cabinet with a status strip.
				_box(b, p + Vector3(0, 0.55, 0), Vector3(0.8, 1.1, 0.8), null, rot)
				_box(b, p + basis * Vector3(0, 0.95, 0.41), Vector3(0.6, 0.06, 0.02), _light(b, b.acc, 1.2), rot)

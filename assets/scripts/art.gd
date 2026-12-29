class_name Art
## Ship part models (made in Blender by assets/src/blender/make_parts.py).
##
## Every part is a 1x1x1 cell model: scale it by the ship's CELL. The body mesh
## carries a grey-scale shading mask in its vertex colours, so a material with
## vertex_color_use_as_albedo and the team colour as albedo paints it (the
## ship's existing damage and offline painting keeps working). Glow meshes are
## emissive accents in a pale team colour. Unknown types fall back to a box.
##
## Silhouette is the cue: every type reads by shape alone, in any team colour.

const PART_DIR := "res://assets/models/parts/"
const KEYS := ["body", "metal", "glow", "barrel", "barrel_metal", "barrel_glow", "wreck"]
## Footprint (cells x, y, z) each model was built for; others are 1x1x1.
## Keep in step with FOOTPRINT in assets/src/blender/make_parts.py.
const NATIVE := {"mining": Vector3i(1, 1, 2), "mines": Vector3i(1, 1, 2), "halberd": Vector3i(1, 1, 3), "tractor": Vector3i(3, 1, 3),
	"storage_l": Vector3i(2, 1, 2), "jump_l": Vector3i(2, 2, 2), "bridge": Vector3i(2, 1, 2), "command": Vector3i(3, 1, 3),
	"laser_m": Vector3i(1, 1, 2), "cannon_m": Vector3i(1, 1, 2), "rocket_m": Vector3i(1, 1, 2), "pd_l": Vector3i(1, 1, 2),
	"laser_l": Vector3i(2, 1, 2), "cannon_l": Vector3i(2, 1, 2), "rocket_l": Vector3i(2, 1, 2), "control_l": Vector3i(2, 1, 2),
	# multi-cell rooms (builder-3d sizes): one model spans the whole footprint
	"reactor": Vector3i(2, 1, 2), "reactor_l": Vector3i(3, 1, 3), "thruster": Vector3i(1, 1, 2), "thruster_l": Vector3i(2, 1, 2),
	"shield": Vector3i(1, 1, 2), "shield_l": Vector3i(2, 1, 2), "cloak": Vector3i(2, 1, 2), "medbay": Vector3i(2, 1, 2),
	"pod": Vector3i(1, 1, 2), "deep_scanner": Vector3i(1, 1, 2), "strange_seeder": Vector3i(2, 1, 2), "strange_launcher": Vector3i(2, 1, 3),
	"hook": Vector3i(1, 1, 2), "booster": Vector3i(1, 1, 2), "drones_guard": Vector3i(2, 1, 2), "drones_fight": Vector3i(2, 1, 2), "drones_watch": Vector3i(2, 1, 2), "fabricator": Vector3i(2, 1, 2)}
## Open machines on a low plate: their edges are never cut (PartBevel).
const OPEN := ["hook", "o2", "extinguisher", "hatch", "booster", "booster_s", "drones_guard", "drones_fight", "drones_watch", "fabricator"]
## What a ship is FOR stands on a plate in the team's paint, so it is the first
## thing one sees of a ship: every weapon, shields, and the one big machine.
## Rooms and engines stay bare.
const PADS := ["laser", "laser_lite", "laser_rapid", "laser_m", "laser_l", "cannon", "cannon_lite", "cannon_m", "cannon_l",
	"rocket", "rocket_lite", "rocket_m", "rocket_l", "pd", "pd_l", "ion", "emp", "stunner", "firebomb", "breachbomb", "halberd",
	"ward", "shield", "shield_l", "cloak", "teleporter", "teleporter_l", "jump_l", "strange_seeder", "hook", "tractor", "prism", "probe2"]
const GUNNERY := "res://scripts/combat/gunnery.gd"
const GUN_SCALE := 1.3
const GUN_FAMILIES := ["laser", "cannon", "rocket", "pd"]
## Weathered bare metal for frames, machinery and trim.
const BARE := -2      # "team" of a part whose colours went out (TakeLook): pale plates, lamps off
# Bare and painted metal catch the star: a clear highlight on the lit side.
const SHEEN := 0.46     # roughness
const METAL := 0.3
const BARE_STEEL := Color(0.86, 0.88, 0.90)
# Neutral metal goes with the sloped edges: one look, one switch (HullSkin.sloped).
static var GUNMETAL := Color(0.56, 0.56, 0.56) if HullSkin.sloped else Color(0.52, 0.51, 0.49)   # weathered steel, no hue: warm leans to the yellow team, cool to the blue one
## How much of a ship wears its team colour: 0 = only the painted panels,
## 1 = the bare metal is painted too. Vision keeper's start value 0.35 (hull
## paint question is with G); change it here or call set_coverage().
static var coverage := 0.12
## Ship look being compared (art audit, v1): 0 = team-coloured machines (v0.13),
## 1 = Cosmoteer: neutral weathered machines, team paint on hull/armour/bands,
## 2 = dark gunmetal machines, team paint on hull/armour/bands. --ship-style=N
static var ship_style := 1
static var _style_read := false
const GRIME := preload("res://assets/textures/materials/metal_grime.png")
static var _metal_mats: Dictionary = {}

static var _cache: Dictionary = {}       # type -> {key: Mesh}
static var _glow_mats: Dictionary = {}   # team -> material


## A part's model file, "" when it has none.
static func model_path(type: String) -> String:
	# size variants borrow their family's model
	for n: String in [str(Defs.MODULES.get(type, {}).get("model", type))] + ([] if PartShapes.shape_of(type) != "" else [Defs.family(type)]):
		if ResourceLoader.exists(PART_DIR + n + ".glb"):
			return PART_DIR + n + ".glb"
	return ""


## All meshes of one part type: {"body", "glow", "barrel", "barrel_glow",
## "wreck"}; missing keys are null.
static func meshes(type: String) -> Dictionary:
	if _cache.has(type):
		return _cache[type]
	var out := {}
	for k in KEYS:
		out[k] = null
	var path := model_path(type)
	if path == "" and PartShapes.shape_of(type) != "":
		out.body = PartShapes.prism(PartShapes.shape_of(type))   # wedge / nose
		_cache[type] = out
		return out
	if path != "":
		var scene: PackedScene = load(path)
		var root := scene.instantiate()
		for k in KEYS:
			var n := root.find_child(k, true, false)
			if n is MeshInstance3D:
				out[k] = n.mesh
		root.free()
	if out.body == null:
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * 0.94
		out.body = bm
	if HullSkin.sloped and not type in OPEN:
		PartBevel.slope(type, path.get_file().get_basename(), out)
	_cache[type] = out
	return out


## The body mesh alone, in its native footprint (see NATIVE), cell units.
static func part_mesh(type: String, _footprint := Vector3i.ONE) -> Mesh:
	return meshes(type).body


static func native(type: String) -> Vector3i:
	return NATIVE.get(type, Vector3i.ONE)


## A ship changed hands: its parts' shared paints (plating, bare metal, lamps,
## engine plumes) become the new team's. A part a wreck look has covered
## (HulkLook, meta "hulk_was") changes underneath.
static func reteam(n: Node, from: int, to: int) -> void:
	if n is ThrusterPlume:
		(n as ThrusterPlume).set_team(to)
		return
	if n.is_in_group("part_light"):
		(n as MeshInstance3D).material_override = _part_light_paint(to)
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var under := mi.has_meta("hulk_was")
		var was = mi.get_meta("hulk_was") if under else mi.material_override
		var now: Material = null
		if was == glow_material(from):
			now = glow_material(to)
		elif was == metal_material(from):
			now = metal_material(to)
		elif was == hull_paint(from):
			now = hull_paint(to)
		if now != null:
			if under:
				mi.set_meta("hulk_was", now)
			else:
				mi.material_override = now
	for c in n.get_children():
		reteam(c, from, to)


## Bare-metal material per team (shared): gunmetal, tinted toward the team
## colour by `coverage`.
## The paint a hull cell of this team gets (team band on machine skirts).
static var _hull_paints: Dictionary = {}
static func hull_paint(team: int) -> StandardMaterial3D:
	if not _hull_paints.has(team):
		var c: Color = Defs.MODULES.hull.color
		if team >= 0:
			c = c.lerp(Clarity.glow(team), 0.25)
		elif team == BARE:
			c = BARE_STEEL
		var m := body_material(c)
		weather(m)
		_hull_paints[team] = m
	return _hull_paints[team]


static func metal_material(team: int) -> StandardMaterial3D:
	if not _metal_mats.has(team):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = SHEEN if HullSkin.sloped else 0.55
		m.metallic = METAL if HullSkin.sloped else 0.15
		weather(m)
		_metal_mats[team] = m
		_tint_metal(team)
	return _metal_mats[team]


static func _tint_metal(team: int) -> void:
	var hull := Clarity.hull(team) if team >= 0 else GUNMETAL
	_metal_mats[team].albedo_color = GUNMETAL.lerp(hull, coverage) if team != BARE else BARE_STEEL


## Change how much of every ship is team-painted (0..1), live.
static func set_coverage(v: float) -> void:
	coverage = clampf(v, 0.0, 1.0)
	for t in _metal_mats:
		_tint_metal(t)


## Which way a part looks, as a basis: shields and guns face -Z in the model,
## thrusters push from a nozzle on +Z (the stern). dir is ship-local.
static func facing_basis(dir: Vector3) -> Basis:
	if dir.length() < 0.01 or dir.normalized().is_equal_approx(Vector3.FORWARD):
		return Basis.IDENTITY
	var f := dir.normalized()
	var up := Vector3.UP if absf(f.dot(Vector3.UP)) < 0.99 else Vector3.BACK
	return Basis.looking_at(f, up)


## Material for a body mesh: the colour you set as albedo_color is shaded by
## the model's panel mask.
static func body_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	m.roughness = SHEEN if HullSkin.sloped else 0.7
	m.metallic = METAL if HullSkin.sloped else 0.25
	return m


## Emissive accent material (canopies, reactor cores, shield rings), pale
## team colour so a ship's lights say its team too.
static func glow_material(team: int) -> StandardMaterial3D:
	if _glow_mats.has(team):
		return _glow_mats[team]
	if team == BARE:
		_glow_mats[team] = metal_material(BARE).duplicate()   # its own copy: reteam tells the paints apart
		return _glow_mats[team]
	var col := Clarity.glow(team).lerp(Color.WHITE, 0.45) if team >= 0 else Color(0.9, 0.92, 1.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 1.6
	_glow_mats[team] = m
	return m


## Parts that show the round they hold, a model of its own, only while it is
## really there (CombatShip._show_rounds): what is dangerous is seen, and an
## empty launcher shows an empty cradle (vision, 24 Dec).
const ROUND_ABOARD := {"strange_launcher": "strange_round"}
const ROUND_SIGN := 4.2     # cells across
static var _sign_mat: ShaderMaterial
static func round_sign() -> ShaderMaterial:
	if _sign_mat == null:
		_sign_mat = ShaderMaterial.new()
		_sign_mat.shader = preload("res://assets/shaders/strange_sign.gdshader")
	return _sign_mat


static var _round_mat: StandardMaterial3D
static func round_material() -> StandardMaterial3D:
	if _round_mat == null:
		_round_mat = StandardMaterial3D.new()
		_round_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_round_mat.vertex_color_use_as_albedo = true
		_round_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _round_mat


## Parts whose light is white whoever owns them: strange matter's cracks.
const WHITE_GLOW := ["strange_seeder"]
static var _white_glow: StandardMaterial3D
static func white_glow() -> StandardMaterial3D:
	if _white_glow == null:
		_white_glow = StandardMaterial3D.new()
		_white_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_white_glow.albedo_color = Color(0.95, 0.96, 1.0)
		_white_glow.cull_mode = BaseMaterial3D.CULL_DISABLED   # flat strips on the crystal
	return _white_glow


## A whole part, ready to add under a ship: returns
## {"root": Node3D, "body": MeshInstance3D, "glow": MeshInstance3D or null,
##  "barrel": Node3D or null (aim it; -Z is the muzzle), "wreck": MeshInstance3D}
## body_mat is applied to the body (pass the ship's per-module material).
## Scale the returned root by the ship's CELL only: footprint (cells) fits
## the model to the part, turning it 90 degrees for a turned part and
## stretching only models that have no native version of that size.
## skin_mask >= 0 (HullSkin.mask_of) turns hull and armour into the
## continuous plated skin; skin_variant picks the panel pattern.
static func style() -> int:
	if not _style_read:
		_style_read = true
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--ship-style="):
				ship_style = int(a.substr(13))
	return ship_style


## Colour of a part's body (before damage darkening): hull/armour carry the
## team paint; machines are neutral metal with a hint of their type colour.
static func part_albedo(hull: Color, base: Color, structure: bool) -> Color:
	match style():
		1:
			if structure:
				return _worn(hull)
			var grey := 0.49 if HullSkin.sloped else 0.47
			return Color(grey, grey, grey).lerp(base, 0.07).lerp(hull, 0.08)
		2:
			if structure:
				return _worn(hull)
			return Color(0.3, 0.31, 0.33).lerp(base, 0.1).lerp(hull, 0.06)
	return hull.lerp(base, 0.08 if structure else 0.18)


## Team paint on worn metal: a touch less saturated and darker than the flag.
static func _worn(c: Color) -> Color:
	var g := c.get_luminance()
	return c.lerp(Color(g, g, g), 0.25).darkened(0.12)


## Weathered-metal detail (grime, scratches, plate seams) multiplied over a
## material, mapped triplanar in model space: one tile per ship cell.
static func weather(m: Material) -> void:
	var b := m as BaseMaterial3D
	if b == null or style() == 0 or b.albedo_texture != null:
		return
	b.albedo_texture = GRIME
	b.uv1_triplanar = true
	b.uv1_triplanar_sharpness = 4.0
	b.uv1_scale = Vector3.ONE
	b.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


static var _part_lights: Dictionary = {}   # team -> paint


static func _part_light_paint(team: int) -> StandardMaterial3D:
	if _part_lights.has(team):
		return _part_lights[team]
	var soft := Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 0.95))
	soft.set_color(1, Color(1, 1, 1, 0))
	soft.add_point(0.3, Color(1, 1, 1, 0.42))
	var pic := GradientTexture2D.new()
	pic.gradient = soft
	pic.fill = GradientTexture2D.FILL_RADIAL
	pic.fill_from = Vector2(0.5, 0.5)
	pic.fill_to = Vector2(0.5, 0.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.albedo_texture = pic
	m.albedo_color = Clarity.glow(team).lerp(Color.WHITE, 0.35) if team >= 0 else Color(0.9, 0.92, 1.0)
	# Beside the ship you see the part itself: no fog over it.
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 18.0
	m.distance_fade_max_distance = 75.0
	_part_lights[team] = m
	return m


## The light round a part that works, which says at 200 to 300 m what the ship is:
## one on the Hacker's tower, one at the end of each mine rack. The parts
## themselves are ten pixels wide there. It goes out with the part's lamps (off,
## hacked, broken). Light, not a thing: nothing to hit. [cells across, where]
const PART_LIGHT := {"probe": [3.4, Vector3(0, 0.4, 0)], "probe2": [3.4, Vector3(0, 0.4, 0)], "mines": [2.7, Vector3(0, 0, 0.8)]}
static func _part_light(team: int, across: float, at: Vector3) -> MeshInstance3D:
	var l := MeshInstance3D.new()
	var card := QuadMesh.new()
	card.size = Vector2.ONE * across
	l.mesh = card
	l.material_override = _part_light_paint(team)
	l.add_to_group("part_light")
	l.position = at
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return l


static func make_part(type: String, team: int, body_mat: Material, facing := Vector3.ZERO, footprint := Vector3i.ONE, fx := true, skin_mask := -1, skin_variant := 0) -> Dictionary:
	# Small two-way thrusters: the side nozzle points to the facing's side
	# (left model, or its mirror image for the right); the back one stays back.
	# Spike plates are armour plating with steel points on every outer side.
	var spiked: bool = Defs.MODULES.get(type, {}).get("spiked", false)
	if spiked:
		type = "armor"
	var side_r := -1
	var nozzle_roll := 0.0
	if Defs.MODULES.get(type, {}).get("side_nozzle", false):
		side_r = 1 if facing.x > 0.5 else 0
		# Up / down nozzles: the left model rolled about the ship's length.
		if absf(facing.y) > 0.5:
			nozzle_roll = -PI / 2.0 if facing.y > 0.0 else PI / 2.0
		facing = Vector3.ZERO
	var ms := meshes(type + "_r" if side_r == 1 else type)
	if skin_mask >= 0 and type in ["hull", "armor"]:
		var sk := HullSkin.meshes(type, skin_mask, skin_variant)
		ms = ms.duplicate()
		ms.body = sk[0]
		ms.metal = sk[1]
	var root := Node3D.new()
	root.name = type
	# Machines sit in the ship's hull: plating on their outward sides and belly.
	if skin_mask >= 0 and not type in ["hull", "armor"] and footprint == Vector3i.ONE \
			and Defs.family(type) != "thruster" and not Defs.MODULES.get(type, {}).has("shape"):
		var sk2 := HullSkin.skirt(skin_mask, skin_variant)
		var sm := MeshInstance3D.new()
		sm.mesh = sk2[1]
		sm.material_override = metal_material(team)
		root.add_child(sm)
		var sp := MeshInstance3D.new()
		sp.mesh = sk2[0]
		sp.material_override = hull_paint(team)
		root.add_child(sp)
	var holder := Node3D.new()      # turns with the facing, never with aim
	var nat := native(str(Defs.MODULES.get(type, {}).get("model", type)))
	var vertical := absf(facing.normalized().y) > 0.9
	# Guns facing up sit flat with the barrel raised; facing down hang upside down.
	var b := Basis.IDENTITY if vertical else facing_basis(facing)
	if vertical and facing.y < 0.0:
		b = Basis(Vector3.BACK, PI)
	var turned := (b * Vector3(nat)).abs().round()
	var fp := Vector3(footprint)
	if not turned.is_equal_approx(fp):
		if Vector3(turned.z, turned.y, turned.x).is_equal_approx(fp):
			b = b * Basis(Vector3.UP, PI / 2.0)
		else:
			# Stretch along the ship's axes (never by 1/0: a diagonal facing
			# rounds an axis to 0).
			b = Basis.from_scale(fp / turned.max(Vector3.ONE)) * b
	holder.basis = b * Basis(Vector3.BACK, nozzle_roll) if nozzle_roll != 0.0 else b
	root.add_child(holder)
	var out := {"root": root, "body": null, "glow": null, "barrel": null, "wreck": null, "holder": holder}
	var body := MeshInstance3D.new()
	body.mesh = ms.body
	body.material_override = body_mat
	weather(body_mat)
	holder.add_child(body)
	out.body = body
	out["metal"] = null
	if ms.metal:
		var mm := MeshInstance3D.new()
		mm.mesh = ms.metal
		mm.material_override = metal_material(team)
		holder.add_child(mm)
		out.metal = mm
	if spiked:
		var pts := MeshInstance3D.new()
		pts.mesh = SpikePlates.points(maxi(skin_mask, 0))
		pts.material_override = SpikePlates.steel()
		holder.add_child(pts)
		out["points"] = pts
	if ms.glow:
		var g := MeshInstance3D.new()
		g.mesh = ms.glow
		g.material_override = white_glow() if type in WHITE_GLOW else glow_material(team)
		holder.add_child(g)
		out.glow = g
		if PART_LIGHT.has(type):
			g.add_child(_part_light(team, PART_LIGHT[type][0], PART_LIGHT[type][1]))
	if type in ROUND_ABOARD:
		var r := MeshInstance3D.new()
		r.name = "Round"
		r.mesh = meshes(ROUND_ABOARD[type]).glow
		r.material_override = round_material()
		r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		r.add_to_group("round_aboard")
		r.visibility_range_end = 58.0
		var sign := MeshInstance3D.new()
		var card := QuadMesh.new()
		card.size = Vector2.ONE
		sign.mesh = card
		sign.scale = Vector3.ONE * ROUND_SIGN
		sign.position = Vector3(0, 0.3, 0)
		sign.material_override = round_sign()
		sign.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sign.extra_cull_margin = 4.0
		sign.visibility_range_begin = 44.0
		sign.add_to_group("round_aboard")
		var load := Node3D.new()
		load.name = "Load"
		load.add_child(r)
		load.add_child(sign)
		holder.add_child(load)
		out["round"] = load
	if ms.barrel:
		var barrel := Node3D.new()
		var bmi := MeshInstance3D.new()
		bmi.mesh = ms.barrel
		bmi.material_override = body_mat
		barrel.add_child(bmi)
		if ms.barrel_metal:
			var bmm := MeshInstance3D.new()
			bmm.mesh = ms.barrel_metal
			bmm.material_override = metal_material(team)
			barrel.add_child(bmm)
		if ms.barrel_glow:
			var bg := MeshInstance3D.new()
			bg.mesh = ms.barrel_glow
			bg.material_override = glow_material(team)
			barrel.add_child(bg)
		# Turrets drawn a size up so the weapon reads at combat range
		# (250-450 m); the aim code turns `barrel`, so scale its children.
		if Defs.family(type) in GUN_FAMILIES:
			for ch in barrel.get_children():
				ch.scale = Vector3.ONE * GUN_SCALE
		barrel.basis = facing_basis(facing)
		root.add_child(barrel)
		out.barrel = barrel
	if fx and Defs.family(type) == "thruster":
		var plume := ThrusterPlume.new()
		plume.team = team
		plume.position = Vector3(0, 0, 0.47)
		if nat.z >= 2:   # engine room: the bell sits at the +Z end of the footprint
			plume.position = Vector3(0 if nat.x < 2 else -0.48, 0, nat.z * 0.5 + 0.2)
			if nat.x >= 2:
				var p2 := ThrusterPlume.new()
				p2.team = team
				p2.position = Vector3(0.48, 0, nat.z * 0.5 + 0.2)
				holder.add_child(p2)
				out["plume2"] = p2
		if side_r >= 0:   # small two-way thruster: back nozzle + side nozzle
			plume.position = Vector3(-0.1 if side_r == 1 else 0.1, -0.12, 0.5)
			plume.scale = Vector3.ONE * 0.55
			var side := ThrusterPlume.new()
			side.team = team
			side.scale = Vector3.ONE * 0.45
			side.position = Vector3(0.47 if side_r == 1 else -0.47, -0.12, -0.08)
			side.rotation.y = PI / 2.0 if side_r == 1 else -PI / 2.0
			holder.add_child(side)
			out["plume_side"] = side
		holder.add_child(plume)
		out["plume"] = plume
		holder.set_meta("part_type", type)
	if fx and Defs.family(type) == "booster":
		var bp := ThrusterPlume.new()
		bp.team = team
		bp.booster = true
		bp.position = Vector3(0, 0.12, nat.z * 0.5 + 0.1)   # BOOST_Y in make_parts.py
		holder.add_child(bp)
		out["plume"] = bp
	if ms.wreck:
		var w := MeshInstance3D.new()
		w.mesh = ms.wreck
		w.material_override = wreck_material()
		w.visible = false
		holder.add_child(w)
		out.wreck = w
	return out


## A part's meshes hang straight on `node` from here on, without the empty root
## and holder between them (its size and its facing, both fixed once it is
## built): each move of a ship goes through every node on it. A gun keeps them,
## its barrel turns inside the root.
static func fold(part: Dictionary, node: Node3D) -> void:
	if part.barrel:
		return
	var root: Node3D = part.root
	var holder: Node3D = part.holder
	part["fit"] = fit(part)
	for old: Node3D in [root, holder]:
		var at: Transform3D = root.transform if old == root else part.fit
		for c: Node3D in old.get_children():
			if c == holder:
				continue
			var xf := at * c.transform
			old.remove_child(c)
			node.add_child(c)
			c.transform = xf
	for k in holder.get_meta_list():
		node.set_meta(k, holder.get_meta(k))
	part.root = null
	part.holder = null
	root.free()   # the holder hangs on it


## From a part's model to the middle of its place in the ship.
static func fit(part: Dictionary) -> Transform3D:
	return part.fit if part.has("fit") else part.root.transform * part.holder.transform


## Switch a part made by make_part() between whole and wrecked (charred stub
## with a blown-out bite; stays visible so everyone sees what was lost).
## Another material on a part's plates (PADS); a charred wreck keeps its look.
static func paint_pad(part: Dictionary, m: Material) -> void:
	var body: MeshInstance3D = part.body
	if body.has_meta("hulk_was"):
		body.set_meta("hulk_was", m)
	else:
		body.material_override = m


static func set_wrecked(part: Dictionary, wrecked: bool) -> void:
	if part.wreck == null:
		return
	part.wreck.visible = wrecked
	part.body.visible = not wrecked
	if part.get("metal"):
		part.metal.visible = not wrecked
	if part.get("points"):
		part.points.visible = not wrecked
	if part.glow:
		part.glow.visible = not wrecked
	if part.get("plume"):
		part.plume.visible = not wrecked
	if part.barrel:
		part.barrel.visible = not wrecked


## Switched off from outside (ion, EMP): lamps out and the trim near black.
## The part keeps its shape and size, unlike a broken one.
static func set_off(part: Dictionary, off: bool) -> void:
	var metal = part.get("metal")
	if metal:
		if off and not metal.has_meta("on_mat"):
			metal.set_meta("on_mat", metal.material_override)
			metal.material_override = off_material()
		elif not off and metal.has_meta("on_mat"):
			metal.material_override = metal.get_meta("on_mat")
			metal.remove_meta("on_mat")
	if off:
		for k in ["glow", "plume"]:
			if part.get(k):
				part[k].visible = false


static var _off_mat: StandardMaterial3D
static func off_material() -> StandardMaterial3D:
	if _off_mat == null:
		_off_mat = StandardMaterial3D.new()
		_off_mat.vertex_color_use_as_albedo = true
		_off_mat.albedo_color = Color(0.13, 0.14, 0.17)
		_off_mat.roughness = 0.9
	return _off_mat


static var _wreck_mat: StandardMaterial3D
static func wreck_material() -> StandardMaterial3D:
	if _wreck_mat == null:
		_wreck_mat = StandardMaterial3D.new()
		_wreck_mat.vertex_color_use_as_albedo = true
		_wreck_mat.albedo_color = Color(0.16, 0.14, 0.13)
		_wreck_mat.roughness = 1.0
		_wreck_mat.emission_enabled = true
		_wreck_mat.emission = Color(1.0, 0.35, 0.08)
		_wreck_mat.emission_energy_multiplier = 0.12
	return _wreck_mat


## The same part as a machine inside its room: identical silhouette, shrunk to
## stand in the lower 40% of the cell with walking room around it. Unit cell
## space, floor at y = -0.5; scale with the ship's CELL like the outside part.
static func machine(type: String, team: int, body_mat: Material = null, facing := Vector3.ZERO) -> Dictionary:
	if body_mat == null:
		body_mat = body_material(Clarity.hull(team) if team >= 0 else Color(0.6, 0.62, 0.66))
	var nat := native(type)
	var p := make_part(type, team, body_mat, facing, nat, false)
	# A big part's machine is a scale model too, about one and a half cells
	# across at most, so its room keeps walking space.
	var s := 0.42 * minf(1.0, 1.5 / float(maxi(nat.x, nat.z)))
	p.root.scale = Vector3.ONE * s
	p.root.position = Vector3(0, -0.5 + 0.47 * float(nat.y) * s, 0)
	return p


## Which way module i of a ship faces (ship-local), for make_part/machine:
## shields face their arc (builder facing, or outward from the centre, like
## CombatShip.arc_dir); everything else keeps the model's own orientation.
static func part_facing(ship: Node, i: int) -> Vector3:
	var fam := Defs.family(ship.types[i])
	var f: String = ship.facing_of[i] if i < ship.facing_of.size() else ""
	if Defs.MODULES.get(ship.types[i], {}).get("side_nozzle", false):
		# The side nozzle points where DesignLib.nozzles says (auto = outward),
		# never into the ship.
		var e := [ship.types[i], ship.cells[i].x, ship.cells[i].y, ship.cells[i].z, "", f, 0]
		for n in DesignLib.nozzles(e):
			if n != Vector3i(0, 0, 1):
				return Vector3(n)
		return Vector3.LEFT
	if fam == "thruster":
		# Cosmoteer: thrusters push the way they face; the model's nozzle (+z)
		# ends up opposite the push.
		var push := Vector3(DesignLib.thruster_push([ship.types[i], 0, 0, 0, "", f, 0]))
		return Vector3.ZERO if push.is_equal_approx(Vector3.FORWARD) else push
	if PartShapes.shape_of(ship.types[i]) != "":
		return DesignLib.FACING_DIRS.get(f, Vector3.FORWARD)
	if fam != "shield":
		# Guns turn their base toward the side they cover; unset = forward.
		if not (fam in GUN_FAMILIES or fam in DesignLib.WEAPONS):
			return Vector3.ZERO
		if ResourceLoader.exists(GUNNERY):     # weapons thread's rule ("" = outward)
			var d: Vector3 = load(GUNNERY).gun_dir(ship, i)
			return Vector3.ZERO if d.is_equal_approx(Vector3.FORWARD) else d
		return DesignLib.FACING_DIRS.get(f, Vector3.ZERO)
	if DesignLib.FACING_DIRS.has(f):
		return DesignLib.FACING_DIRS[f]
	# Unset shield = outward along the main axis (ship.arc_dir, builder arc).
	var c: Vector3 = ship.cell_pos(i) / Unit.CELL if ship.has_method("cell_pos") else Vector3(ship.cells[i])
	c.y = 0.0
	if c.length() < 0.1:
		return Vector3.FORWARD
	return Vector3(signf(c.x), 0, 0) if absf(c.x) > absf(c.z) else Vector3(0, 0, signf(c.z))


# --- crew avatar and props (implementation in CrewArt) -------------------------

## Crew are drawn a little larger than life so they read from the cutaway camera.
const AVATAR_SCALE := CrewArt.AVATAR_SCALE


## A crew member (1.8 m, origin at the body centre, faces -Z): work suit with
## team plates, wraparound visor, elbows and knees. Returns {root, upper,
## torso, arm_l/r, fore_l/r, leg_l/r, shin_l/r, hand_l, hand_r, carry}.
static func avatar(team: int, race := "human") -> Dictionary:
	return CrewArt.avatar(team, race)


## Walk / work cycle. mode "" | "carry" | "shoulder" | "plug" | "repair" | "extinguish" | "sit".
static func avatar_pose(av: Dictionary, phase: float, amount: float, mode := "") -> void:
	CrewArt.avatar_pose(av, phase, amount, mode)


## Hold a prop in "hand_r", "hand_l", "carry" or "shoulder" (null = empty hands).
static func avatar_hold(av: Dictionary, p: Node3D, socket := "carry") -> void:
	CrewArt.avatar_hold(av, p, socket)


## Props: cell, extinguisher, repair_tool, ammo_shell, ammo_rocket, core, crate.
static func prop(name: String, tint := Color(0, 0, 0, 0)) -> Node3D:
	return CrewArt.prop(name, tint)


static func prop_set_charge(p: Node3D, charge: float) -> void:
	CrewArt.prop_set_charge(p, charge)


static func cell_rack(slots := 4) -> Node3D:
	return CrewArt.cell_rack(slots)


static func rack_set(rack: Node3D, states: Array) -> void:
	CrewArt.rack_set(rack, states)


static func cell_socket(segments := 4) -> Node3D:
	return CrewArt.cell_socket(segments)


static func socket_set(sock: Node3D, filled: int, max_segments: int, wants: bool) -> void:
	CrewArt.socket_set(sock, filled, max_segments, wants)


# --- Builder looks (thin wrappers; implementation in BuilderArt) ---
## Part cut open from above: floor, low walls, machinery, room icon. Unit cells.
static func cutaway(type: String, team: int, facing := Vector3.ZERO, footprint := Vector3i.ONE) -> Node3D:
	return BuilderArt.cutaway(type, team, facing, footprint)

## Deck look: 0 = active (own materials), 1 = ghost (above/below), 2 = dim.
static func deck_material(state: int) -> Material:
	return BuilderArt.deck_material(state)

static func deck_look(node: Node, state: int) -> void:
	BuilderArt.deck_look(node, state)

## Thruster exhaust cone along +Z; blocked = cold blue with an X.
static func exhaust_cone(length_cells: float, blocked := false) -> Node3D:
	return BuilderArt.exhaust_cone(length_cells, blocked)

## 128 px top-down icon for a part type (null if missing).
static func part_icon(type: String) -> Texture2D:
	var p := "res://assets/textures/builder_icons/%s.png" % type
	return load(p) if ResourceLoader.exists(p) else null


# --- UI ---------------------------------------------------------------------------
static var _ui_theme: Theme

## Shared look for menus: clearly visible check boxes on dark panels (an
## unchecked box is a bright outline, a checked one a filled energy-blue box).
static func ui_theme() -> Theme:
	if _ui_theme == null:
		_ui_theme = Theme.new()
		var off: Texture2D = load("res://assets/textures/ui/check_off.png")
		var on: Texture2D = load("res://assets/textures/ui/check_on.png")
		for cls in ["CheckBox", "CheckButton"]:
			_ui_theme.set_icon("unchecked", cls, off)
			_ui_theme.set_icon("checked", cls, on)
			_ui_theme.set_icon("unchecked_disabled", cls, off)
			_ui_theme.set_icon("checked_disabled", cls, on)
	return _ui_theme


## Escalating damage on a live part (G: read a fight from "red or smoking or
## cracked tiles"): frac 1..0.65 clean, then dark cracks spread, below 0.3
## the cracks glow and pulse (about to go). Smoke/fire puffs are clarity's.
## frac = hp fraction of a live part; for a broken part (frac 0) doom 0..1
## says how close it is to being destroyed (weapons' ruin_frac). ship = the
## CombatShip (its HullDamage overlay carries the look).
static func set_damage(holder: Node3D, frac: float, doom := -1.0, ship: Node3D = null) -> void:
	if holder == null:
		return
	var amount := 0.0
	var heat := 0.0
	if frac <= 0.0 and doom >= 0.0:
		# Broken: cracked through and charring; only near the end does it
		# glow (G prefers darkening to glowing).
		amount = 1.0
		heat = 0.15 + 0.6 * doom * doom
	elif frac > 0.0 and frac < 0.98:
		# Gradual (G 2026-12-10): any damage shows some soot, spreading as hp
		# drops; it stays until the part is repaired. Stepped by 0.05 so a
		# trickle of damage does not rewrite uniforms every frame.
		amount = snappedf(0.12 + 0.73 * smoothstep(0.98, 0.15, frac), 0.05)
		if frac < 0.3:
			heat = snappedf(0.25 * (1.0 - frac / 0.3), 0.05)
	elif frac >= 1.0 and ship and ship.get_node_or_null("HullDamage"):
		# Fully repaired: wash the hit soot off this part.
		HullDamage.of(ship).heal(ship.global_transform * holder.position, float(ship.get("CELL") if ship.get("CELL") != null else 2.0) * 0.8)
	# Quantised to a few shared materials per ship (no instance uniforms:
	# Compatibility caps them at 4096 slots and big break-ups blew past it).
	amount = snappedf(amount, 0.125)
	heat = snappedf(heat, 0.15)
	var key := Vector2(amount, heat)
	if holder.has_meta("crack2") and holder.get_meta("crack2") == key:
		return
	holder.set_meta("crack2", key)
	if ship == null and holder.get_parent() is Node3D and holder.get_parent().get_node_or_null("HullDamage"):
		ship = holder.get_parent()
	if ship == null or (amount <= 0.0 and ship.get_node_or_null("HullDamage") == null):
		return
	HullDamage.of(ship).set_level(holder, amount, heat)

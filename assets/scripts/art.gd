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
const KEYS := ["body", "glow", "barrel", "barrel_glow", "wreck"]

static var _cache: Dictionary = {}       # type -> {key: Mesh}
static var _glow_mats: Dictionary = {}   # team -> material


## All meshes of one part type: {"body", "glow", "barrel", "barrel_glow",
## "wreck"}; missing keys are null.
static func meshes(type: String) -> Dictionary:
	if _cache.has(type):
		return _cache[type]
	var out := {}
	for k in KEYS:
		out[k] = null
	var path := PART_DIR + type + ".glb"
	if not ResourceLoader.exists(path):
		path = PART_DIR + Defs.family(type) + ".glb"   # size variants borrow their family's model
	if ResourceLoader.exists(path):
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
	_cache[type] = out
	return out


## The body mesh alone (unit cell). footprint is for multi-cell parts; until a
## part has its own big model it is stretched to fill the footprint.
static func part_mesh(type: String, _footprint := Vector3i.ONE) -> Mesh:
	return meshes(type).body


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
	m.roughness = 0.7
	m.metallic = 0.25
	return m


## Emissive accent material (canopies, reactor cores, shield rings), pale
## team colour so a ship's lights say its team too.
static func glow_material(team: int) -> StandardMaterial3D:
	if _glow_mats.has(team):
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


## A whole part, ready to add under a ship: returns
## {"root": Node3D, "body": MeshInstance3D, "glow": MeshInstance3D or null,
##  "barrel": Node3D or null (aim it; -Z is the muzzle), "wreck": MeshInstance3D}
## body_mat is applied to the body (pass the ship's per-module material).
static func make_part(type: String, team: int, body_mat: Material, facing := Vector3.ZERO, footprint := Vector3i.ONE, fx := true) -> Dictionary:
	var ms := meshes(type)
	var root := Node3D.new()
	root.name = type
	var holder := Node3D.new()      # turns with the facing, never with aim
	holder.basis = facing_basis(facing)
	if footprint != Vector3i.ONE:
		holder.scale = Vector3(footprint)
	root.add_child(holder)
	var out := {"root": root, "body": null, "glow": null, "barrel": null, "wreck": null, "holder": holder}
	var body := MeshInstance3D.new()
	body.mesh = ms.body
	body.material_override = body_mat
	holder.add_child(body)
	out.body = body
	if ms.glow:
		var g := MeshInstance3D.new()
		g.mesh = ms.glow
		g.material_override = glow_material(team)
		holder.add_child(g)
		out.glow = g
	if ms.barrel:
		var barrel := Node3D.new()
		var bmi := MeshInstance3D.new()
		bmi.mesh = ms.barrel
		bmi.material_override = body_mat
		barrel.add_child(bmi)
		if ms.barrel_glow:
			var bg := MeshInstance3D.new()
			bg.mesh = ms.barrel_glow
			bg.material_override = glow_material(team)
			barrel.add_child(bg)
		root.add_child(barrel)
		out.barrel = barrel
	if fx and Defs.family(type) == "thruster":
		var plume := ThrusterPlume.new()
		plume.team = team
		plume.position = Vector3(0, 0, 0.47)
		holder.add_child(plume)
		out["plume"] = plume
	if ms.wreck:
		var w := MeshInstance3D.new()
		w.mesh = ms.wreck
		w.material_override = wreck_material()
		w.visible = false
		holder.add_child(w)
		out.wreck = w
	return out


## Switch a part made by make_part() between whole and wrecked (charred stub
## with a blown-out bite; stays visible so everyone sees what was lost).
static func set_wrecked(part: Dictionary, wrecked: bool) -> void:
	if part.wreck == null:
		return
	part.wreck.visible = wrecked
	part.body.visible = not wrecked
	if part.glow:
		part.glow.visible = not wrecked
	if part.get("plume"):
		part.plume.visible = not wrecked
	if part.barrel:
		part.barrel.visible = not wrecked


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
	var p := make_part(type, team, body_mat, facing, Vector3i.ONE, false)
	var s := 0.42
	p.root.scale = Vector3.ONE * s
	p.root.position = Vector3(0, -0.5 + 0.47 * s, 0)
	return p


## Which way module i of a ship faces (ship-local), for make_part/machine:
## shields face their arc (builder facing, or outward from the centre, like
## CombatShip.arc_dir); everything else keeps the model's own orientation.
static func part_facing(ship: Node, i: int) -> Vector3:
	if Defs.family(ship.types[i]) != "shield":
		return Vector3.ZERO
	var f: String = ship.facing_of[i] if i < ship.facing_of.size() else ""
	if DesignLib.FACING_DIRS.has(f):
		return DesignLib.FACING_DIRS[f]
	var c := Vector3(ship.cells[i])
	c.y = 0.0
	return c.normalized() if c.length() > 0.1 else Vector3.FORWARD

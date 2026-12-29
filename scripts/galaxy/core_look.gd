class_name CoreLook
extends RefCounted
## The match Core as a thing one sees (specs/core-seen-plan.md, vision 30 Dec 2026):
## one crystal everywhere. In its vault it stands on a cradle, aboard a ship it is
## strapped down in a storage room, loose in space it is a stone of 6 m.
##
## What nobody may learn from it (guard: --core-seen-test, --core-seen-look):
##   - a ship or an Outpost looks the same from outside, with a Core or without: all of
##     this lies on Clarity.LAYER_ROOMS, which only the view of who walks inside draws;
##   - whoever walks inside learns what lies there from the host (MatchRules.lying_in),
##     for that one ship and as long as they are in it;
##   - a loose one is a small thing one finds when one is there: no halo that keeps its
##     size on the screen, and nothing past the dust's sight.

const ROOM_SIZE := 1.25     # the crystal of the carrier's pack, times this
const SPACE_M := 6.0        # height of a loose one, m
const PACK_M := 0.9         # height of the pack
const WALL := 0.56          # m from the room's middle to a place at its wall
const TURN := 0.25          # rad/s, loose


## The empty place in a vault: a low ring with the team's sign, two clamps standing open.
static func cradle(team: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Cradle"
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.13, 0.14, 0.17)
	dark.metallic = 0.4
	dark.roughness = 0.6
	var ring := MeshInstance3D.new()
	var plate := CylinderMesh.new()
	plate.top_radius = 0.34
	plate.bottom_radius = 0.38
	plate.height = 0.12
	plate.radial_segments = 8
	ring.mesh = plate
	ring.material_override = dark
	ring.position.y = 0.06
	root.add_child(ring)
	var rim := MeshInstance3D.new()
	var hoop := TorusMesh.new()
	hoop.inner_radius = 0.27
	hoop.outer_radius = 0.32
	hoop.rings = 24
	rim.mesh = hoop
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = Clarity.glow(team)
	rim.material_override = pale
	rim.position.y = 0.125
	root.add_child(rim)
	for k: float in [-1.0, 1.0]:
		var arm := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.09, 0.62, 0.14)
		arm.mesh = box
		arm.material_override = dark
		arm.position = Vector3(0.42 * k, 0.33, 0.0)
		arm.rotation.z = -0.22 * k
		root.add_child(arm)
	return root


## The crystal as it stands in a room.
static func stowed(team: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Core%d" % team
	var p := CrewProps.core_pack(team)
	p.scale = Vector3.ONE * ROOM_SIZE
	p.position.y = 0.12
	root.add_child(p)
	if Quality.level == Quality.LOW:   # rooms have no lamps there
		for l in root.find_children("*", "OmniLight3D", true, false):
			(l as OmniLight3D).visible = false
	return root


## The crystal loose in space.
static func loose(team: int) -> Node3D:
	var root := Node3D.new()
	root.name = "LooseCore%d" % team
	var k := SPACE_M / PACK_M
	var p := CrewProps.core_pack(team)
	p.scale = Vector3.ONE * k
	p.position.y = -SPACE_M * 0.5
	root.add_child(p)
	for h in p.get_children():
		if h is MeshInstance3D and h.material_override is ShaderMaterial and (h as MeshInstance3D).mesh is QuadMesh and h.name != "core_pack__g":
			(h.material_override as ShaderMaterial).set_shader_parameter("size", 1.5 * k)
			(h.material_override as ShaderMaterial).set_shader_parameter("least", 0.0)
	for l in root.find_children("*", "OmniLight3D", true, false):
		(l as OmniLight3D).visible = false
	return root


## Every mesh and lamp of a thing in a room: only for who walks inside.
static func inside_only(n: Node) -> void:
	for v: VisualInstance3D in n.find_children("*", "VisualInstance3D", true, false):
		v.layers = Clarity.LAYER_ROOMS


## Where Cores stand in ship `s`, in its interior's metres: the vault of an Outpost, else
## the first whole storage room, else the first corridor. The places at the walls without
## a door, the one across from the door first, then the corners.
static func places(s: Node) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var room := room_of(s)
	if room.x == 1 << 20:
		return out
	var walls: Array[Vector3i] = []
	for d: Vector3i in ShipInterior.FLAT:
		if not ShipInterior.connected(s, room, room + d):
			walls.append(d)
	walls.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return _across(s, room, a) and not _across(s, room, b))
	var mid := ShipInterior.tile_center(room) - Vector3(0, ShipInterior.BODY_Y, 0)
	for d in walls:
		out.append(mid + Vector3(d) * WALL)
	for q: Vector3 in [Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3(-1, 0, -1), Vector3(1, 0, -1)]:
		out.append(mid + q * WALL)
	return out


static func _across(s: Node, room: Vector3i, d: Vector3i) -> bool:
	return ShipInterior.connected(s, room, room - d)


static func room_of(s: Node) -> Vector3i:
	var hall := Vector3i(1 << 20, 0, 0)
	for want: String in ["vault", "cargo", ""]:
		for i: int in s.types.size():
			if s.hp[i] <= 0.0 or want != "" and Defs.family(s.types[i]) != want:
				continue
			for t: Vector3i in s.cells_of(i):
				if ShipInterior.walkable(s, t):
					return t
	return hall


## The Cores in the ship I walk in, drawn: called by its interior a few times a second.
## lying = whose Cores stand there; null = I am not inside, and nothing may be told.
static func show_in(inside: Node3D, s: Node, lying) -> void:
	var vault: int = s.types.find("vault")
	var whole: bool = vault >= 0 and s.hp[vault] > 0.0
	var key := [lying, room_of(s), whole]
	if inside.get_meta("cores_key", []) == key:
		return
	inside.set_meta("cores_key", key)
	var old = inside.get_meta("cores_node") if inside.has_meta("cores_node") else null
	if is_instance_valid(old):
		old.free()
	if inside.has_meta("cores_node"):
		inside.remove_meta("cores_node")
	var at := places(s)
	if lying == null or at.is_empty():
		return
	var root := Node3D.new()
	root.name = "Cores"
	inside.set_meta("cores_node", root)
	if whole:
		var c := cradle(s.team)
		c.position = at[0]
		root.add_child(c)
	var k := int(whole)   # the first place in a vault is its own Core's
	for t: int in lying:
		var stone := stowed(t)
		stone.position = at[0 if whole and t == s.team else mini(k, at.size() - 1)]
		k += int(not (whole and t == s.team))
		root.add_child(stone)
	inside._deck(room_of(s).y).add_child(root)
	inside_only(root)

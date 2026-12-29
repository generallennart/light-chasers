class_name CrewArt
## Crew avatar v2 (elbows, knees, hand sockets, work poses), hand props and
## supply fixtures (cell rack, cell socket). Called through the Art wrappers.
## Models: assets/models/crew/crew.glb (make_crew.py), assets/models/props/
## (make_props.py). Metres, -Z = forward.

const CREW_PATH := "res://assets/models/crew/crew.glb"
const PROP_DIR := "res://assets/models/props/"
const AVATAR_SCALE := 1.0   # human-sized (1.8 m) in 2 m cells; was 1.2 at 3 m
const ENERGY := Color("8ccbff")       # same as the supply bars
const WANT := Color("f0b030")         # amber "needs one" (never red/green)
const PULSE_SHADER := preload("res://assets/shaders/pulse_glow.gdshader")

# Absolute pivots from make_crew.py (Godot axes, body centre = origin).
const PIVOTS := {
	"torso": Vector3.ZERO,
	"arm_l": Vector3(-0.29, 0.42, 0), "arm_r": Vector3(0.29, 0.42, 0),
	"fore_l": Vector3(-0.29, 0.13, 0), "fore_r": Vector3(0.29, 0.13, 0),
	"leg_l": Vector3(-0.1, -0.2, 0), "leg_r": Vector3(0.1, -0.2, 0),
	"shin_l": Vector3(-0.1, -0.55, 0), "shin_r": Vector3(0.1, -0.55, 0),
}
const PARENT := {"torso": "upper", "arm_l": "upper", "arm_r": "upper",
	"fore_l": "arm_l", "fore_r": "arm_r", "leg_l": "root", "leg_r": "root",
	"shin_l": "leg_l", "shin_r": "leg_r", "tail": "shin_l", "stalks": "torso"}
## Arms that are not built like a human's: [upper arm, forearm, which way the
## elbow points]. Poses turn invisible human arms (guides) and the real arm
## reaches for the same hand, so every pose holds for them too.
const LONG_ARMS := {"mantis": [0.34, 0.6, Vector3(0.75, 1.0, 0.2)]}
## Half the width and half the depth of each figure, metres (standing). What
## keeps it out of walls (Interior.stand_clear) and what a hand shot can hit.
const GIRTH := {"human": Vector2(0.4, 0.37), "engi": Vector2(0.36, 0.2), "mantis": Vector2(0.55, 0.37),
	"zoltan": Vector2(0.42, 0.2), "slug": Vector2(0.38, 0.37), "lanius": Vector2(0.48, 0.37),
	"rock": Vector2(0.54, 0.37), "crystal": Vector2(0.52, 0.37)}
const UPPER_PIVOT := Vector3(0, -0.15, 0)   # waist: leaning bends here

static var _crew: Dictionary = {}     # race -> {name: mesh}
static var _joints: Dictionary = {}   # race -> {part: pivot}, read from its model
static var _props: Dictionary = {}    # prop -> {suffix: mesh}


## The race's meshes and joints ("human" = crew.glb, the others <race>.glb,
## make_races.py). A race without a model yet comes as a human.
static func _load_crew(race: String) -> String:
	var path := CREW_PATH if race == "human" else CREW_PATH.get_base_dir() + "/%s.glb" % race
	if not ResourceLoader.exists(path):
		return _load_crew("human") if race != "human" else race
	if not _crew.has(race):
		_crew[race] = {}
		_joints[race] = PIVOTS.duplicate()
		var sc: Node = (load(path) as PackedScene).instantiate()
		for n in sc.find_children("*", "MeshInstance3D", true, false):
			_crew[race][str(n.name)] = n.mesh
			_joints[race][str(n.name).get_slice("__", 0)] = (n as Node3D).position
		sc.free()
	return race


static var _outlines: Dictionary = {}   # mesh -> outline mesh


## Dark ink shell: an outline mesh with merged normals (Mesh.create_outline),
## so flat-shaded boxes get one closed line instead of broken shards.
static func _ink(team: int) -> StandardMaterial3D:
	if RoomLook.calm and _inks.has(team):
		return _inks[team]
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.cull_mode = BaseMaterial3D.CULL_BACK   # create_outline flips winding
	ink.albedo_color = Clarity.hull(team).darkened(0.7)
	if RoomLook.calm:   # pale: the suit is a middle grey and so is many a floor, this line is lighter than either
		ink.albedo_color = Clarity.hull(team).lerp(Color.WHITE, 0.7)
		_inks[team] = ink
		_side_line(team)
	return ink


## Whose side somebody is on, told without colour (vision, 29 Dec): the pale line
## round your own people is whole, round everybody else's it is broken.
static var _inks := {}      # team -> its line, one for all of them
static var _mine := -1      # the team of whoever looks, -1 = nobody's: every line whole
static var _broken: Texture2D
const DASH := 0.17          # m, a light or a dark piece of a broken line

static func seen_by(team: int) -> void:
	if team == _mine:
		return
	_mine = team
	for t: int in _inks:
		_side_line(t)


static func _side_line(team: int) -> void:
	var ink: StandardMaterial3D = _inks[team]
	var foe := _mine >= 0 and team != _mine
	if foe and _broken == null:
		var img := Image.create(64, 64, false, Image.FORMAT_L8)
		for y in 64:
			for x in 64:
				img.set_pixel(x, y, Color.WHITE if posmod(x + y / 2, 64) < 34 else Color(0.03, 0.03, 0.03))
		_broken = ImageTexture.create_from_image(img)
	ink.albedo_texture = _broken if foe else null
	ink.uv1_triplanar = foe
	ink.uv1_scale = Vector3.ONE / (DASH * 2.0)


static func _outline(mi: MeshInstance3D, ink: Material, margin := 0.018) -> void:
	if not _outlines.has(mi.mesh):
		_outlines[mi.mesh] = Coarser.of(ink_shell(mi.mesh, margin * (1.35 if RoomLook.calm else 1.0)))
	var o := MeshInstance3D.new()
	o.name = "ink"
	o.mesh = _outlines[mi.mesh]
	o.material_override = ink
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_child(o)


## Mesh.create_outline, right way round. It takes some shapes for inside out
## (a player's thighs) and then lays the ink over the part like paint, inward
## and facing you: those are made outward again and turned.
static func ink_shell(of: Mesh, margin: float) -> Mesh:
	var m := of.create_outline(margin)
	if m == null or _room(m) >= 0.0:
		return m
	var a := of.create_outline(-margin).surface_get_arrays(0)
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	for k in range(0, idx.size(), 3):
		var was := idx[k]
		idx[k] = idx[k + 1]
		idx[k + 1] = was
	a[Mesh.ARRAY_INDEX] = idx
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return out


## Six times the room inside; below 0 when its faces look out, not in.
static func _room(m: Mesh) -> float:
	var a := m.surface_get_arrays(0)
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var sum := 0.0
	for k in range(0, idx.size(), 3):
		sum += at[idx[k]].dot(at[idx[k + 1]].cross(at[idx[k + 2]]))
	return sum


## race: Skill.RACES key; every race has the same parts and sockets, so poses
## and loads work alike (specs/races-look-plan.md).
## Returns {root, upper, torso, torso_metal, visor, arm_l/r, fore_l/r, leg_l/r,
## shin_l/r, hand_l, hand_r, carry, shoulder}. hand_*, carry and shoulder are Marker3D sockets:
## add a prop as a child to hold it (Art.avatar_hold does that).
static func avatar(team: int, race := "human") -> Dictionary:
	race = _load_crew(race)
	var meshes: Dictionary = _crew[race]
	var piv: Dictionary = _joints[race]
	var ink := _ink(team)
	var suit := StandardMaterial3D.new()
	suit.vertex_color_use_as_albedo = true
	suit.albedo_color = Color(0.6, 0.6, 0.6).lerp(Clarity.hull(team), 0.18)
	suit.roughness = 0.8
	if race == "mate":   # its cloth and skin as they are; the team shows in cap, braces and sign
		suit.albedo_color = Color.WHITE
	var plates := Art.body_material(Clarity.hull(team))
	var glow := Art.glow_material(team)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.05, 0.07, 0.1)
	glass.metallic = 0.7
	glass.roughness = 0.12
	glass.rim_enabled = true
	glass.rim = 0.6
	glass.emission_enabled = true
	glass.emission = Clarity.glow(team) * 0.25
	var root := Node3D.new()
	root.name = "Crew"
	root.scale = Vector3.ONE * AVATAR_SCALE
	root.position.y = 0.9 * (AVATAR_SCALE - 1.0)
	var upper := Node3D.new()
	upper.name = "upper"
	upper.position = UPPER_PIVOT
	root.add_child(upper)
	var out := {"root": root, "upper": upper, "race": race}
	var abs_of := {"root": Vector3.ZERO, "upper": UPPER_PIVOT}
	for part in ["torso", "arm_l", "arm_r", "fore_l", "fore_r", "leg_l", "leg_r", "shin_l", "shin_r", "tail", "stalks"]:
		if part in ["tail", "stalks"] and not piv.has(part):
			continue
		var node := Node3D.new()
		node.name = part
		var par: String = PARENT[part]
		node.position = piv[part] - abs_of[par]
		abs_of[part] = piv[part]
		(out[par] as Node3D).add_child(node)
		out[part] = node
		for suf in ["", "__p", "__g", "__v"]:
			if not meshes.has(part + suf):
				continue
			var mi := MeshInstance3D.new()
			mi.name = part + suf
			mi.mesh = meshes[part + suf]
			mi.material_override = {"": suit, "__p": plates, "__g": glow, "__v": glass}[suf]
			node.add_child(mi)
			if suf in ["", "__p"]:
				_outline(mi, ink)
			mi.mesh = Coarser.of(mi.mesh)   # after its outline: that one is made from the full shape
	if race in LONG_ARMS:
		_add_guides(out)
	_team_plates(out.torso, team, race)
	# Old names (avatar v1 callers bob these): torso = plates, visor = glow.
	out["torso_metal"] = out.torso
	out["visor"] = out.torso
	for side in ["l", "r"]:
		var h := Marker3D.new()
		h.name = "hand_" + side
		h.position = Vector3(0, -0.33, -0.04)
		(out["fore_" + side] as Node3D).add_child(h)   # a guide's hand is where the long arm's claw closes
		out["hand_" + side] = h
	var carry := Marker3D.new()
	carry.name = "carry"
	carry.position = Vector3(0, 0.28, -0.36)    # in front of the chest, under "upper"
	upper.add_child(carry)
	out["carry"] = carry
	# Load on the right shoulder, beside the helmet: reads from behind and above
	# (the close crew camera), like Cosmoteer crew carrying their load up high.
	var sh := Marker3D.new()
	sh.name = "shoulder"
	sh.position = Vector3(0.27, 0.86, 0.04)
	upper.add_child(sh)
	out["shoulder"] = sh
	# Piles (up to 4 loads) ride on the carry frame behind the pack: the
	# socket is the shelf's top centre, stack upward and back from it.
	var pile := Marker3D.new()
	pile.name = "pile"
	pile.position = Vector3(0, 0.045, 0.47)   # abs y -0.105: two battery layers end below the helmet
	upper.add_child(pile)
	out["pile"] = pile
	# The carry frame shows only while a load rides on it (vision 12-18):
	# empty-handed = slim pack, no tubes off the silhouette; the frame itself
	# is the "is carrying" cue at play distance. avatar_hold toggles it.
	_load_crew("human")   # every race carries on the same frame
	if _crew.get("human", {}).has("frame"):
		var fr := MeshInstance3D.new()
		fr.name = "frame"
		fr.mesh = _crew.human["frame"]
		fr.material_override = suit
		_outline(fr, ink)
		fr.visible = false
		(out.torso as Node3D).add_child(fr)
		out["frame"] = fr
	RoomLook.in_shade_too(root)
	return out


## Where a race wears its team's patches: how far back the one on the back lies
## and how high; how far out, how high and how far back the two on the shoulders.
const PLATES := {"human": [0.365, 0.17, 0.375, 0.45, -0.04], "engi": [0.135, 0.2, 0.33, 0.45, -0.02],
	"mantis": [0.335, 0.2, 0.37, 0.46, -0.03], "zoltan": [0.185, 0.17, 0.37, 0.44, -0.04], "slug": [0.345, 0.17, 0.36, 0.41, -0.04],
	"lanius": [0.245, 0.16, 0.44, 0.46, -0.08], "rock": [0.31, 0.2, 0.47, 0.55, -0.11], "crystal": [0.3, 0.17, 0.44, 0.48, -0.04],
	"mate": [0.175, 0.17, 0.29, 0.39, -0.03]}
const BACK_PLATE := 0.175  # m, half the patch on the back
const SIDE_PLATE := 0.14   # m, half the patch on a shoulder
const BACK_LEAN := 0.35    # rad, the most the back's patch looks up too
const BACK_END := 0.385    # m behind the middle; past 0.4 somebody stands through a closing door
const SIDE_LEAN := 0.28    # rad, how far a shoulder's patch looks up: the room's camera stands high
const SIDE_TURN := 0.55    # rad, and how far it looks ahead: from the front there is no other
const EDGE := 0.018        # m, its sloping edge
const PLATE_BACK := Color(0.3, 0.31, 0.34)   # steel: black ones read as wings from behind
static var _plates := {}   # [team, race] -> mesh
static var _plate_ink: StandardMaterial3D


## The team's shape on the back and both shoulders, a crewmate's on the cap
## too: one of them faces the camera whichever way somebody turns (vision,
## 29 Dec). One mesh, pale on dark, so it is told in grey.
static func _team_plates(torso: Node3D, team: int, race: String) -> void:
	if TeamSign.points(team).is_empty():
		return
	if not _plates.has([team, race]):
		var at: Array = PLATES.get(race, PLATES.human)
		var lean := clampf((BACK_END - at[0]) / (BACK_PLATE * 1.8), 0.0, BACK_LEAN)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_patch(st, team, Transform3D(Basis(Vector3.RIGHT, -lean), Vector3(0, at[1], at[0] + BACK_PLATE * sin(lean) * 0.8)), BACK_PLATE)
		for s: float in [-1.0, 1.0]:
			_patch(st, team, Transform3D(Basis(Vector3.UP, (PI / 2.0 + SIDE_TURN) * s) * Basis(Vector3.RIGHT, -SIDE_LEAN), Vector3(at[2] * s, at[3], at[4])), SIDE_PLATE)
		if race == "mate":
			_shape(st, team, Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0, 0.66, 0.015)), 0.085)
		_plates[[team, race]] = st.commit()
	if _plate_ink == null:
		_plate_ink = StandardMaterial3D.new()
		_plate_ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_plate_ink.vertex_color_use_as_albedo = true
		_plate_ink.vertex_color_is_srgb = true
		_plate_ink.cull_mode = BaseMaterial3D.CULL_DISABLED
	var q := MeshInstance3D.new()
	q.name = "sign"
	q.mesh = _plates[[team, race]]
	q.material_override = _plate_ink
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	torso.add_child(q)


## A round patch, facing +z of `at`: dark, its shape in pale, its edge in the
## suit's paint. Round = whose; a square plate is a room's sign (vision, 29 Dec).
static func _patch(st: SurfaceTool, team: int, at: Transform3D, r: float) -> void:
	var out := r
	var paint := Clarity.hull(team)
	for k in 20:
		var a := Vector2.from_angle(TAU * k / 20.0)
		var b := Vector2.from_angle(TAU * (k + 1) / 20.0)
		st.set_color(TeamSign.DARK)
		for v: Vector2 in [Vector2.ZERO, a, b]:
			st.add_vertex(at * Vector3(v.x * out, v.y * out, 0.0))
		st.set_color(paint.darkened(0.25))   # the sloping edge, down to the suit
		var c := [Vector3(a.x * out, a.y * out, 0), Vector3(b.x * out, b.y * out, 0), Vector3(b.x * (out + EDGE), b.y * (out + EDGE), -0.03), Vector3(a.x * (out + EDGE), a.y * (out + EDGE), -0.03)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(at * c[i])
		st.set_color(PLATE_BACK)
		for v: Vector2 in [Vector2.ZERO, a, b]:
			st.add_vertex(at * Vector3(v.x * (out + EDGE), v.y * (out + EDGE), -0.03))
	var fit := TeamSign.fit(team)
	_shape(st, team, at.translated_local(Vector3(-fit[0].x, fit[0].y, 0.0) * r * fit[1] + Vector3(0, 0, 0.006)), r * fit[1])


static func _shape(st: SurfaceTool, team: int, at: Transform3D, r: float) -> void:
	var p := TeamSign.points(team)
	st.set_color(TeamSign.PALE)
	for i in Geometry2D.triangulate_polygon(p):
		st.add_vertex(at * Vector3(p[i].x * r, -p[i].y * r, 0.0))
	st.set_color(TeamSign.DARK)
	for h: Array in TeamSign.holes(team):   # the skull's eyes
		for k in 10:
			for v: Vector2 in [Vector2.ZERO, Vector2.from_angle(TAU * k / 10.0), Vector2.from_angle(TAU * (k + 1) / 10.0)]:
				var q: Vector2 = h[0] + v * float(h[1])
				st.add_vertex(at * Vector3(q.x * r, -q.y * r, 0.004))


const FALL_T := 0.6      # seconds to the floor
const LIE_T := 3.0       # it lies there, then it is gone

## A person who dies: the knees give, it goes down on its side, lies still for
## LIE_T and is gone. No husk and no sparks: those are a machine's. Takes the
## figure over and frees it. floor_y: the floor in its parent's space; aside:
## where it comes to lie from where it is (off a chair, to the free side).
static func fall(fig: Node3D, floor_y: float, aside := Vector3.ZERO) -> void:
	var av: Dictionary = fig.get_meta("av", {})
	if av.is_empty() or not fig.is_inside_tree():
		fig.queue_free()
		return
	avatar_hold(av, null)
	for n in fig.find_children("*", "Label3D", true, false):
		n.visible = false
	var from := fig.position
	var yaw := fig.rotation.y
	var seated := (av.leg_l as Node3D).rotation.x > 1.2
	var side := 1.0
	if aside.length() > 0.01:
		side = -signf((Basis(Vector3.UP, yaw).x).dot(aside))
	elif fig.get_instance_id() % 14 < 7:
		side = -1.0
	var was := {}
	for k in ["leg_l", "leg_r", "shin_l", "shin_r", "arm_l", "arm_r", "fore_l", "fore_r", "upper"]:
		was[k] = (av[k] as Node3D).rotation
	var tw := fig.create_tween()
	tw.tween_method(func(u: float): _fall_at(fig, av, was, u, from, floor_y, aside, yaw, side, seated), 0.0, 1.0, FALL_T)
	tw.tween_interval(LIE_T)
	tw.tween_property(fig, "position:y", floor_y - 0.4, 0.6)
	tw.tween_callback(fig.queue_free)


static func _fall_at(fig: Node3D, av: Dictionary, was: Dictionary, u: float, from: Vector3, floor_y: float, aside: Vector3, yaw: float, side: float, seated: bool) -> void:
	var sink := 1.0 if seated else smoothstep(0.0, 0.5, u)       # onto the knees
	var over := smoothstep(0.25, 1.0, u) if not seated else smoothstep(0.0, 1.0, u)
	over *= over                                                  # slow, then heavy
	var end := {"leg_l": Vector3(0.75, 0, 0), "leg_r": Vector3(0.35, 0, 0), "shin_l": Vector3(-1.1, 0, 0), "shin_r": Vector3(-0.6, 0, 0),
		"arm_l": Vector3(0.9, 0, 0.1), "arm_r": Vector3(0.5, 0, -0.1), "fore_l": Vector3(0.6, 0, 0), "fore_r": Vector3(0.9, 0, 0), "upper": Vector3(-0.25, 0, 0)}
	var knee := {"leg_l": Vector3(0.55, 0, 0), "leg_r": Vector3(0.45, 0, 0), "shin_l": Vector3(-1.75, 0, 0), "shin_r": Vector3(-1.65, 0, 0), "upper": Vector3(-0.35, 0, 0)}
	for k: String in end:
		var a: Vector3 = was[k]
		if not seated:
			a = a.lerp(knee.get(k, was[k]), sink)
		(av[k] as Node3D).rotation = a.lerp(end[k], over)
	var y := lerpf(from.y, floor_y + 0.62, sink) if not seated else from.y
	fig.position = Vector3(from.x, lerpf(y, floor_y + 0.2, over), from.z) + aside * over
	fig.rotation = Vector3(0, yaw, side * PI * 0.48 * over)


## phase: radians, advance by speed * delta * 7 (also drives work motions).
## amount: walk 0..1 (legs swing), except mode "plug" where it is how far
## the arm has pushed the cell in (0..1) and the legs stand.
## modes: "" (walk/idle), "carry" (both hands on the carry socket), "plug",
## "repair" (tool in hand_r, working at chest height), "extinguish", "sit",
## "shoulder" (load on the right shoulder socket, right hand steadying it).
static func avatar_pose(av: Dictionary, phase: float, amount: float, mode := "") -> void:
	if not av.has("upper"):
		return
	var walk := 0.0 if mode in ["plug", "sit"] else clampf(amount, 0.0, 1.0)
	var s := sin(phase) * 0.6 * walk
	var c := cos(phase)
	_rx(av, "leg_l", s)
	_rx(av, "leg_r", -s)
	_rx(av, "shin_l", -0.85 * walk * maxf(0.0, c) - 0.05)
	_rx(av, "shin_r", -0.85 * walk * maxf(0.0, -c) - 0.05)
	var up: Node3D = av.upper
	up.position = UPPER_PIVOT + Vector3(0, absf(sin(phase)) * 0.035 * walk, 0)
	up.rotation = Vector3(-0.05 * walk, 0, 0)
	# arms: default swing
	var arm_l := -s * 0.8
	var arm_r := s * 0.8
	var fore_l := 0.25 + 0.2 * walk
	var fore_r := fore_l
	var z_l := 0.0
	var z_r := 0.0
	match mode:
		"carry":
			arm_l = 0.5; arm_r = 0.5; fore_l = 1.1; fore_r = 1.1
			z_l = 0.14; z_r = -0.14
		"shoulder":
			# right hand up steadying the load, left arm swings with the walk
			arm_r = 2.75; fore_r = 1.25; z_r = -0.08
			arm_l = -s * 0.8
		"plug":
			var k := clampf(amount, 0.0, 1.0)
			up.rotation.x = -0.12 - 0.28 * k
			arm_r = 0.9 + 0.55 * k; fore_r = 0.75 * (1.0 - k) + 0.05
			arm_l = 0.6; fore_l = 1.0; z_l = 0.14; z_r = -0.08
		"repair":
			up.rotation.x = -0.14
			arm_r = 1.05 + sin(phase * 1.6) * 0.12; fore_r = 0.55
			arm_l = 0.7 + sin(phase * 1.6 + 1.2) * 0.06; fore_l = 1.0; z_l = 0.1; z_r = -0.06
		"extinguish":
			up.rotation.x = -0.08
			up.rotation.y = sin(phase * 0.5) * 0.3
			arm_r = 0.95; fore_r = 0.45; arm_l = 0.35; fore_l = 1.25; z_l = 0.18; z_r = -0.05
		"sit":
			_rx(av, "leg_l", PI / 2.0)
			_rx(av, "leg_r", PI / 2.0)
			_rx(av, "shin_l", -PI / 2.0)
			_rx(av, "shin_r", -PI / 2.0)
			arm_l = 0.8; arm_r = 0.8; fore_l = 0.7; fore_r = 0.7
	_rx(av, "arm_l", arm_l)
	_rx(av, "arm_r", arm_r)
	_rx(av, "fore_l", fore_l)
	_rx(av, "fore_r", fore_r)
	(av.arm_l as Node3D).rotation.z = z_l
	(av.arm_r as Node3D).rotation.z = z_r
	fit_race(av, phase, walk)


## Long arms: the parts posed by everybody ("arm_l" ...) become bare guides on
## human joints, the visible arms move to "real_arm_l" ...
static func _add_guides(av: Dictionary) -> void:
	for side in ["l", "r"]:
		var arm: Node3D = av["arm_" + side]
		var fore: Node3D = av["fore_" + side]
		arm.remove_child(fore)
		(av.upper as Node3D).add_child(fore)
		av["real_arm_" + side] = arm
		av["real_fore_" + side] = fore
		var g := Node3D.new()
		g.position = PIVOTS["arm_" + side] - UPPER_PIVOT
		(av.upper as Node3D).add_child(g)
		var f := Node3D.new()
		f.position = PIVOTS["fore_" + side] - PIVOTS["arm_" + side]
		g.add_child(f)
		av["arm_" + side] = g
		av["fore_" + side] = f


## What a race's build adds to the pose just set. Every pose ends with this.
static func fit_race(av: Dictionary, phase := 0.0, walk := 0.0) -> void:
	var race: String = av.get("race", "human")
	if race in LONG_ARMS:
		var how: Array = LONG_ARMS[race]
		for side in ["l", "r"]:
			var g: Node3D = av["arm_" + side]
			var f: Node3D = av["fore_" + side]
			var arm: Node3D = av["real_arm_" + side]
			var fore: Node3D = av["real_fore_" + side]
			var ft: Transform3D = g.transform * f.transform
			var hand: Vector3 = ft * Vector3(0, -0.33, 0)
			var out_x := -1.0 if side == "l" else 1.0
			# Hanging arms are held ready instead: hands higher, further out and
			# forward. Hands at work stay where the pose puts them.
			var idle := smoothstep(0.2, 0.0, hand.y)
			var ready := Vector3(0.12 * out_x, 0.1, -0.12) * idle
			hand += ready
			(av["hand_" + side] as Node3D).position = Vector3(0, -0.33, -0.04) + ft.basis.inverse() * ready
			var d := hand - arm.position
			var l1: float = how[0]
			var l2: float = how[1]
			var r := clampf(d.length(), absf(l1 - l2) + 0.02, l1 + l2 - 0.01)
			d = d.normalized()
			var pole: Vector3 = (how[2] as Vector3).lerp(Vector3(0.55, 0.15, 0.75), idle)   # at rest the elbows sink
			pole.x *= out_x
			pole = (pole - d * pole.dot(d)).normalized()
			var c := (l1 * l1 + r * r - l2 * l2) / (2.0 * l1 * r)
			var elbow := arm.position + (d * c + pole * sqrt(maxf(0.0, 1.0 - c * c))) * l1
			arm.basis = _hang(elbow - arm.position, pole)
			fore.position = elbow
			fore.basis = _hang(arm.position + d * r - elbow, pole)
	if race == "slug":
		# One foot: it leans a little and ripples along, the tail follows.
		if (av.leg_r as Node3D).rotation.x < 1.0 and absf((av.shin_l as Node3D).rotation.x) < 1.2:
			(av.leg_l as Node3D).rotation.x = -0.07 * walk
			(av.shin_l as Node3D).rotation.x = 0.07 * walk
		elif (av.leg_l as Node3D).rotation.x < 1.0:   # the kneel of others: the foot folds under
			(av.leg_l as Node3D).rotation.x = 1.4
			(av.shin_l as Node3D).rotation.x = -1.4
		var w := sin(phase) * walk
		(av.shin_l as Node3D).scale = Vector3(1.0 - 0.05 * w, 1.0, 1.0 + 0.09 * w)
		# Seated it sinks low over its seat and the eyes lean to the console.
		var seated := (av.leg_r as Node3D).rotation.x >= 1.0 and (av.leg_l as Node3D).rotation.x > 1.5
		if seated:
			(av.upper as Node3D).position.y = UPPER_PIVOT.y - 0.17
		(av.stalks as Node3D).rotation.x = -1.15 if seated else -0.12 * walk + 0.05 * w
		if av.has("tail"):
			(av.tail as Node3D).rotation.y = 0.22 * cos(phase * 0.5) * walk
			# Out behind it only while it moves, where it has just been itself.
			av["tail_out"] = lerpf(float(av.get("tail_out", walk)), walk, 0.12)
			(av.tail as Node3D).scale.z = lerpf(0.42, 1.0, av.tail_out) - 0.14 * w


## A limb modelled hanging down (-Y), turned to run along dir, its back (+Z)
## towards `back`.
static func _hang(dir: Vector3, back: Vector3) -> Basis:
	var y := -dir.normalized()
	var z := (back - y * back.dot(y)).normalized()
	return Basis(y.cross(z), y, z)


static func _rx(av: Dictionary, k: String, v: float) -> void:
	var n: Node3D = av.get(k)
	if n:
		n.rotation.x = v


## Put a prop in a socket ("hand_r", "hand_l", "carry"); null clears it.
static func avatar_hold(av: Dictionary, prop: Node3D, socket := "carry") -> void:
	for k in ["hand_l", "hand_r", "carry", "shoulder", "pile"]:
		var m: Node3D = av.get(k)
		if m == null:
			continue
		for ch in m.get_children():
			if ch != prop:
				ch.queue_free()
	var fr: Node3D = av.get("frame")
	if fr:
		fr.visible = prop != null and socket == "pile"
	if prop == null:
		return
	var m: Node3D = av.get(socket, av.get("carry"))
	if prop.get_parent():
		prop.get_parent().remove_child(prop)
	m.add_child(prop)
	prop.transform = Transform3D.IDENTITY
	if socket == "shoulder":
		prop.rotation.z = -0.25 if prop.get_meta("prop", "") in ["ammo_rocket", "ammo_shell", "cell"] else 0.0
	if socket == "carry" and prop.get_meta("prop", "") == "extinguisher":
		prop.position = Vector3(0.08, -0.22, 0.06)   # canister at the hip, nozzle forward
	if socket.begins_with("hand") and prop.get_meta("prop", "") == "repair_tool":
		prop.rotation.x = -PI / 2.0    # barrel along the forearm, out of the fist


# --- props ------------------------------------------------------------------------

const ACCENT := {
	"cell": Color(0.36, 0.5, 0.66), "extinguisher": Color(0.82, 0.2, 0.1),
	"repair_tool": Color(0.95, 0.68, 0.16), "ammo_shell": Color(0.8, 0.62, 0.3),
	"ammo_rocket": Color(0.9, 0.58, 0.2), "core": Color(0.95, 0.85, 0.55),
	"crate": Color(0.55, 0.5, 0.4), "cell_rack": Color(0.36, 0.5, 0.66),
	"cell_socket": Color(0.36, 0.5, 0.66),
}
const GLOW := {
	"repair_tool": Color(1.0, 0.75, 0.4), "ammo_shell": Color("e8d9a8"),
	"ammo_rocket": Color("e8d9a8"), "core": Color(1.0, 0.9, 0.6), "core_pack": Color(1.0, 0.95, 0.86), "extinguisher": Color(1, 1, 1),
}
const CELL_FILL_BOTTOM := -0.095


static func _prop_meshes(name: String) -> Dictionary:
	if _props.has(name):
		return _props[name]
	var d := {}
	var p := PROP_DIR + name + ".glb"
	if ResourceLoader.exists(p):
		var sc: Node = (load(p) as PackedScene).instantiate()
		for n in sc.find_children("*", "MeshInstance3D", true, false):
			var nm := str(n.name)
			d[nm.substr(name.length())] = n.mesh
		sc.free()
	_props[name] = d
	return d


static func glow_mat(col: Color, level := 1.6, pulse := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PULSE_SHADER
	m.set_shader_parameter("color", col)
	m.set_shader_parameter("level", level)
	m.set_shader_parameter("pulse", pulse)
	return m


## name: cell, extinguisher, repair_tool, ammo_shell, ammo_rocket, core, crate.
## tint replaces the accent colour (crates by cargo kind).
static func prop(name: String, tint := Color(0, 0, 0, 0)) -> Node3D:
	var d := _prop_meshes(name)
	var root := Node3D.new()
	root.name = name
	root.set_meta("prop", name)
	var body := Art.body_material(Color(0.62, 0.64, 0.68))
	body.metallic = 0.45
	body.roughness = 0.5
	var acc := Art.body_material(tint if tint.a > 0.0 else ACCENT.get(name, Color.GRAY))
	for suf in d:
		var mi := MeshInstance3D.new()
		mi.name = name + suf
		mi.mesh = d[suf]
		match suf:
			"": mi.material_override = body
			"__p": mi.material_override = acc
			"__g": mi.material_override = glow_mat(GLOW.get(name, ENERGY), 1.8)
			"__fill":
				mi.position.y = CELL_FILL_BOTTOM   # glb fill spans 0..0.19 above its origin
				mi.material_override = glow_mat(ENERGY, 1.8)
				root.set_meta("fill", mi)
		root.add_child(mi)
	if name == "cell":
		prop_set_charge(root, 1.0)
	return root


## Charge 0..1: the window fills and brightens (empty = dark slit).
static func prop_set_charge(p: Node3D, charge: float) -> void:
	var f: MeshInstance3D = p.get_meta("fill", null)
	if f == null:
		return
	var v := clampf(charge, 0.0, 1.0)
	f.visible = v > 0.01
	f.scale.y = maxf(v, 0.02)
	var m: ShaderMaterial = f.material_override
	m.set_shader_parameter("level", 0.9 + 1.2 * v)
	m.set_shader_parameter("color", ENERGY.lerp(Color(0.92, 0.97, 1.0), 0.6 * v) if v >= 0.999 else ENERGY)


# --- cell rack --------------------------------------------------------------------

const RACK_X := [-0.3, -0.1, 0.1, 0.3]


## 4-slot charging rack (0.9 x 0.4 m, 1.2 m tall), origin on the floor, front -Z.
## Lamps on the top cap and the front say each slot's state from above too.
static func cell_rack(slots := 4) -> Node3D:
	var d := _prop_meshes("cell_rack")
	var root := Node3D.new()
	root.name = "CellRack"
	var body := Art.body_material(Color(0.5, 0.53, 0.58))
	body.metallic = 0.4
	for suf in d:
		var mi := MeshInstance3D.new()
		mi.mesh = d[suf]
		mi.material_override = body if suf == "" else Art.body_material(ACCENT.cell_rack)
		root.add_child(mi)
	var cells := []
	var lamps := []
	for i in mini(slots, 4):
		var c := prop("cell")
		c.position = Vector3(RACK_X[i], 0.29, -0.01)
		root.add_child(c)
		cells.append(c)
		var lamp := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.15, 0.02, 0.3)
		lamp.mesh = bm
		lamp.position = Vector3(RACK_X[i], 1.21, 0)
		lamp.material_override = glow_mat(ENERGY, 0.2)
		root.add_child(lamp)
		var front := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.12, 0.05, 0.02)
		front.mesh = fm
		front.position = Vector3(RACK_X[i], 0.42, -0.205)
		front.material_override = lamp.material_override
		root.add_child(front)
		lamps.append(lamp)
	root.set_meta("cells", cells)
	root.set_meta("lamps", lamps)
	rack_set(root, [])
	return root


## states[i]: < 0 or missing = empty slot, 0..1 = charging, 1 = ready.
static func rack_set(rack: Node3D, states: Array) -> void:
	var cells: Array = rack.get_meta("cells", [])
	var lamps: Array = rack.get_meta("lamps", [])
	for i in cells.size():
		var s: float = states[i] if i < states.size() else -1.0
		var c: Node3D = cells[i]
		c.visible = s >= 0.0
		if s >= 0.0:
			prop_set_charge(c, s)
		var m: ShaderMaterial = (lamps[i] as MeshInstance3D).material_override
		if s < 0.0:
			m.set_shader_parameter("color", ENERGY)
			m.set_shader_parameter("level", 0.15)
			m.set_shader_parameter("pulse", 0.0)
		elif s < 0.999:
			m.set_shader_parameter("color", ENERGY)
			m.set_shader_parameter("level", 1.0 + s)
			m.set_shader_parameter("pulse", 1.0)
		else:
			m.set_shader_parameter("color", Color(0.9, 0.97, 1.0))
			m.set_shader_parameter("level", 2.2)
			m.set_shader_parameter("pulse", 0.0)


# --- cell socket ------------------------------------------------------------------

## Wall/console socket, 0.35 m wide, origin on the mounting face, faces -Z.
## Segment lamps show stored shots; an amber ring pulses when it wants a cell.
static func cell_socket(segments := 4) -> Node3D:
	var d := _prop_meshes("cell_socket")
	var root := Node3D.new()
	root.name = "CellSocket"
	var body := Art.body_material(Color(0.42, 0.45, 0.5))
	for suf in d:
		var mi := MeshInstance3D.new()
		mi.mesh = d[suf]
		mi.material_override = body if suf == "" else Art.body_material(ACCENT.cell_socket)
		root.add_child(mi)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.1
	tm.outer_radius = 0.125
	tm.rings = 16
	tm.ring_segments = 6
	ring.mesh = tm
	ring.rotation.x = PI / 2.0
	ring.position = Vector3(0, -0.04, -0.09)
	ring.material_override = glow_mat(WANT, 2.0, 1.0)
	root.add_child(ring)
	root.set_meta("ring", ring)
	root.set_meta("segs", [])
	socket_set(root, 0, segments, false)
	return root


static func socket_set(sock: Node3D, filled: int, max_segments: int, wants: bool) -> void:
	var segs: Array = sock.get_meta("segs", [])
	if segs.size() != max_segments:
		for s in segs:
			(s as Node).queue_free()
		segs = []
		var w := 0.28 / maxf(1.0, max_segments)
		for i in max_segments:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(w * 0.8, 0.05, 0.02)
			mi.mesh = bm
			mi.position = Vector3(-0.14 + w * (i + 0.5), 0.12, -0.065)
			mi.material_override = glow_mat(ENERGY, 0.2)
			sock.add_child(mi)
			segs.append(mi)
		sock.set_meta("segs", segs)
	for i in segs.size():
		var m: ShaderMaterial = (segs[i] as MeshInstance3D).material_override
		m.set_shader_parameter("level", 1.9 if i < filled else 0.18)
	(sock.get_meta("ring") as Node3D).visible = wants

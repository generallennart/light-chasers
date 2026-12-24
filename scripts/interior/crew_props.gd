class_name CrewProps
## What a crew member holds, as a model in their hands (v1: "actually see
## when you hold something"). One prop per kind:
##   cell (battery from the reactor; its segments show the charge),
##   extinguisher, shell / rocket (rounds from storage), core (the match
##   Core), and any other storage goods as a tinted crate.
## Models are art's (Art.prop); this file maps game kinds to them.

## Kind held by crew entry c ("" = empty hands).
static func held_kind(c: Dictionary) -> String:
	if c.get("carry", 0) > 0:
		return "cell"
	return str(c.get("item", {}).get("kind", ""))


## How many loads are in the arms (batteries, or hand loads of goods;
## G answer 9: players carry lots at once). 0 = empty hands.
static func held_count(c: Dictionary) -> int:
	if c.get("carry", 0) > 0:
		return int(c.get("carry", 0))
	var it: Dictionary = c.get("item", {})
	var kind := str(it.get("kind", ""))
	if kind == "":
		return 0
	if kind in ["extinguisher", "core"]:
		return 1
	return maxi(1, ceili(float(it.get("n", 1.0)) / maxf(Items.per_hand(kind), 0.0001) - 0.001))


const PILE_H := 0.62   # m, below the head
const PILE_D := 0.36   # m behind the back
const PILE_W := 0.6    # m across, three side by side

## A pile of n props (n > 1), stacked so every load is visible: two side by
## side, then the next layer on top.
static func make_stack(kind: String, n: int) -> Node3D:
	if n <= 1:
		return make(kind)
	var root := Node3D.new()
	var first := make(kind)
	var box := _aabb(first, Transform3D.IDENTITY)
	var w: float = clampf(box.size.x, 0.12, 0.6) + 0.03
	var h: float = clampf(box.size.y, 0.12, 0.6) + 0.02
	var d: float = clampf(box.size.z, 0.12, 0.6) + 0.01
	# More than four stand two deep (a Zoltan's eight): the head above the load
	# tells the race, so a pile never grows over it.
	var deep := 2 if n > 4 else 1
	# More than eight also stand three wide: more has to look like more.
	var cols := 3 if n > 8 else 2
	for k in n:
		var p := first if k == 0 else make(kind)
		var col := k % cols
		var row := k / (cols * deep)
		p.position = Vector3((col - (cols - 1) * 0.5) * w, row * h, (k / cols % deep) * d)
		root.add_child(p)
	# Big loads are packed smaller, so that crew and pile fit one block (each
	# prop, not the root: a socket resets the root's transform).
	var rows := ceilf(float(n) / (cols * deep))
	var k_in := minf(1.0, minf(PILE_H / (rows * h), PILE_D / (deep * d) if deep > 1 else 1.0))
	if cols == 3:
		k_in = minf(k_in, PILE_W / (cols * w))
	for p: Node3D in root.get_children():
		p.position *= k_in
		p.scale *= k_in
	return root


static func _aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var have := false
	if n is VisualInstance3D:
		out = xf * (n as VisualInstance3D).get_aabb()
		have = true
	for ch in n.get_children():
		if ch is Node3D:
			var b := _aabb(ch, xf * (ch as Node3D).transform)
			if b.size != Vector3.ZERO:
				out = b if not have else out.merge(b)
				have = true
	return out


## The match Core as it rides on a carrier's back: a tall crystal
## in an open cage. Whose it is stands on the sign below as the team's first
## letter (G is colour-blind) with a rim in its colour; the light is nobody's.
const CORE_LIGHT := Color(1.0, 0.95, 0.86)

static func core_pack(team: int) -> Node3D:
	var p := Art.prop("core_pack", Clarity.hull(team))
	var tilt := Basis(Vector3.RIGHT, -PI / 4.0)
	var dark := MeshInstance3D.new()   # black under the letter in any light
	var dq := QuadMesh.new()
	dq.size = Vector2(0.35, 0.31)
	dark.mesh = dq
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.albedo_color = Color(0.03, 0.03, 0.045)
	dark.material_override = dm
	dark.transform = Transform3D(tilt, Vector3(0, 0.0905, 0.3625))
	p.add_child(dark)
	var sign := Label3D.new()
	sign.text = str(Clarity.TEAM_NAMES[team % 4]).left(1)
	sign.font_size = 96
	sign.outline_size = 0
	sign.pixel_size = 0.0036
	sign.modulate = Color(0.95, 0.96, 1.0)
	sign.double_sided = false
	sign.position = Vector3(0, 0.094, 0.366)
	sign.basis = tilt
	p.add_child(sign)
	var stone := ShaderMaterial.new()
	stone.shader = preload("res://assets/shaders/core_crystal.gdshader")
	(p.get_node("core_pack__g") as MeshInstance3D).material_override = stone
	# A soft halo, so that it reads as the lit thing in the room from any side.
	var halo := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE   # the shader sizes it
	halo.mesh = q
	halo.position = Vector3(0, 0.45, 0.06)
	var hm := ShaderMaterial.new()
	hm.shader = preload("res://assets/shaders/core_halo.gdshader")
	halo.material_override = hm
	halo.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(halo)
	var l := OmniLight3D.new()
	l.light_color = CORE_LIGHT
	l.light_energy = 0.7
	l.omni_range = 3.2
	l.shadow_enabled = false
	l.position = Vector3(0, 0.75, 0.45)
	p.add_child(l)
	return p


## Carried at the chest with both hands (else in the right hand).
static func two_hands(kind: String) -> bool:
	return kind not in ["extinguisher", "repair_tool"]


## Builds the prop (art's models; origin = where the hands grip it).
static func make(kind: String) -> Node3D:
	if kind in FabArt.ITEMS:
		return FabArt.item(kind)   # the same thing in your hands and in the tray
	var name: String = {"cell": "cell", "battery": "cell", "extinguisher": "extinguisher", "repair_tool": "repair_tool",
		"shell": "ammo_shell", "rocket": "ammo_rocket", "core": "core"}.get(kind, "crate")
	var tint := Color(0, 0, 0, 0)
	if name == "crate":
		tint = Items.KINDS.get(kind, {}).get("color", Color(0.5, 0.45, 0.38))
	var p := Art.prop(name, tint)
	if name == "cell":
		Art.prop_set_charge(p, 1.0)
	return p

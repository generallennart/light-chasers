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


## The match Core as it rides on a carrier's back. Stand-in until art's look.
static func core_pack(team: int) -> Node3D:
	var p := Art.prop("core", Clarity.hull(team))
	p.position.y = 0.3   # between the shoulders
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

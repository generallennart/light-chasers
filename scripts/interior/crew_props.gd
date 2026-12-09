class_name CrewProps
## What a crew member holds, as a model in their hands (v1: "actually see
## when you hold something"). One prop per kind:
##   cell (battery from the reactor; its segments show the charge),
##   extinguisher, shell / rocket (rounds from storage), core (the match
##   Core), and any other storage goods as a tinted crate.
## Models are art's (Art.prop); this file maps game kinds to them.

## Kind held by crew entry c ("" = empty hands).
static func held_kind(c: Dictionary) -> String:
	if c.get("carry", 0) == 1:
		return "cell"
	return str(c.get("item", {}).get("kind", ""))


## Carried at the chest with both hands (else in the right hand).
static func two_hands(kind: String) -> bool:
	return kind not in ["extinguisher", "repair_tool"]


## Builds the prop (art's models; origin = where the hands grip it).
static func make(kind: String) -> Node3D:
	var name: String = {"cell": "cell", "battery": "cell", "extinguisher": "extinguisher", "repair_tool": "repair_tool",
		"shell": "ammo_shell", "rocket": "ammo_rocket", "core": "core"}.get(kind, "crate")
	var tint := Color(0, 0, 0, 0)
	if name == "crate":
		tint = Items.KINDS.get(kind, {}).get("color", Color(0.5, 0.45, 0.38))
	var p := Art.prop(name, tint)
	if name == "cell":
		Art.prop_set_charge(p, 1.0)
	return p

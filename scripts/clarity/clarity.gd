class_name Clarity
## Switchable readability options, so different ways of showing a 3D fight
## can be compared in game. F1 shows the list; F2..F6 change one option each.
## Every option draws the REAL world (what you see is what you play): no
## fake 2D stand-ins.

enum View { SPLIT, SPLIT_FLY, CHASE }
const VIEW_NAMES := ["DUEL SPLIT: both ships side-on (FTL style)", "DUEL SPLIT, left half behind your ship", "CHASE: behind your ship (v0.5)"]
const PANEL_NAMES := ["small", "medium", "large"]

## Camera layout. SPLIT: left half your ship, right half your target, both
## big and seen from the same side, so shots fly left to right across the
## screen like FTL. SPLIT_FLY: same, but the left half sits behind your ship
## (easier to fly). CHASE: the old single view behind the ship.
static var view := View.SPLIT
## Damaged parts smoke, badly damaged parts burn, broken parts glow black.
static var damage_fx := true
## Glowing trails behind every shot and pins that stay on hit tiles.
static var trails := true
## Red warning when an enemy volley is fired at your ship.
static var incoming := true
## Size of the panels (ship maps, target window).
static var panel_size := 1


static func split() -> bool:
	return view != View.CHASE


static func panel_scale() -> float:
	return [0.8, 1.15, 1.5][panel_size]


static func describe() -> String:
	return "\n".join([
		"F2  View: %s" % VIEW_NAMES[view],
		"F3  Damage smoke and fire on parts: %s" % _on(damage_fx),
		"F4  Shot trails and hit pins: %s" % _on(trails),
		"F5  Incoming volley warning: %s" % _on(incoming),
		"F6  Panel size: %s" % PANEL_NAMES[panel_size],
	])


static func _on(b: bool) -> String:
	return "ON" if b else "OFF"

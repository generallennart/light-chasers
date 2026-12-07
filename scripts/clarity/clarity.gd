class_name Clarity
## Switchable readability options, so different ways of showing a 3D fight
## can be compared in game. F1 shows the list; F2..F6 change one option each.
## Every option draws the REAL world (what you see is what you play): no
## fake 2D stand-ins.

enum View { SPLIT, SPLIT_SIDE, CHASE }
const VIEW_NAMES := ["DUEL SPLIT: pilot flies from behind, gunners see both ships side-on",
	"DUEL SIDE: both ships side-on for everyone (pure FTL)",
	"CHASE: one camera behind your ship (v0.5)"]
const PANEL_NAMES := ["small", "medium", "large"]
## Shot speed multipliers (host setting, F7). Slower shots are easier to
## follow and to dodge, like FTL's visible projectiles. Range stays the same.
## Defaults (v0.6.1) are 2/3 of the v0.5 speeds, so volleys can be read and
## answered by turning; "fast" brings back the v0.5 speeds.
const SPEEDS := [1.0, 0.6, 1.5]
const SPEED_NAMES := ["normal", "slower", "fast (v0.5 speeds)"]

## Camera layout. SPLIT: left half your ship, right half your target, both
## big and seen from the same side, so shots fly left to right across the
## screen like FTL; the pilot's left half sits behind the ship instead, so
## flying stays natural. SPLIT_SIDE: side-on for the pilot too. CHASE: the
## old single view behind the ship.
static var view := View.SPLIT
## Damaged parts smoke, badly damaged parts burn, broken parts glow black.
static var damage_fx := true
## Glowing trails behind every shot and pins that stay on hit tiles.
static var trails := true
## Red warning when an enemy volley is fired at your ship.
static var incoming := true
## Size of the panels (ship maps, target window).
static var panel_size := 1


static func speed(w: Dictionary) -> float:
	return w.speed * float(Net.settings.get("shot_speed", 1.0))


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
		"F7  Shot speed (host, for everyone): %s" % SPEED_NAMES[maxi(0, SPEEDS.find(float(Net.settings.get("shot_speed", 1.0))))],
	])


static func _on(b: bool) -> String:
	return "ON" if b else "OFF"

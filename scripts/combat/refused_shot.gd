class_name RefusedShot
extends RefCounted
## One dry click for every shot that is refused, always the same one (vision 24
## Dec, specs/sound-silent-plan.md): the fire button was pressed and no gun of the
## seat will answer it, now or when it has reloaded. The words stand on screen as
## before. Heard by whoever pressed, nobody else. Guns still reloading refuse nothing.

const VolleyBar := preload("res://scripts/clarity/volley_bar.gd")
const AGAIN := 0.2   # s
static var _last := -INF


## A person at `seat` pressed fire.
static func press(ship: Node, seat: String) -> void:
	if ship == null or not ship.alive or why(ship, seat) == "":
		return
	click()


## The sound itself, for a press refused elsewhere too (a pod that has no way out).
static func click() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last < AGAIN:
		return
	_last = now
	Sfx.ui("dry_click", Sfx.level("dry_click") + 4.0)   # ui() takes 4 off


## Why no gun of this seat can fire, "" = one can, or there is none.
static func why(ship: Node, seat: String) -> String:
	var guns := range(ship.types.size()).filter(func(i): return ship.hp[i] > 0.0 and Defs.MODULES[ship.types[i]].has("weapon") \
			and ControlLinks.gun_seat(ship, i, ship.control_guns) == seat)
	if ShipSystems.stunned(ship, seat):
		return "STUNNED"
	var out := VolleyBar.seat_out(ship, seat)
	if out != "":
		return out
	if guns.is_empty():
		return ""
	var aim := Gunnery.seat_aim(ship, seat)
	var said := ""
	for i in guns:
		if VolleyBar.dry_word(ship, i) != "" or ShipSystems.off_secs(ship, i) > 0:
			continue
		var no := Gunnery.can_bear(ship, i, Gunnery.fire_dir(ship, i, aim))
		if no == "" and Warhead.armed(ship, i) and ship.doors_part == i and ship.doors_bow in [Warhead.CLOSE, Warhead.NO_WAY]:
			no = Warhead.tile_word(ship, i)
		if no == "":
			return ""
		said = no
	return said

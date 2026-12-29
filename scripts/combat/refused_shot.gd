class_name RefusedShot
extends RefCounted
## One dry click for every shot that is refused, always the same one (vision 24
## Dec, specs/sound-silent-plan.md): the fire button was pressed and no gun of the
## seat will answer it, now or when it has reloaded. The words stand on screen as
## before. Heard by whoever pressed, nobody else. Guns still reloading refuse nothing.

const VolleyBar := preload("res://scripts/clarity/volley_bar.gd")
const AGAIN := 0.2   # s
const EMPTY := ["NO BATTERY", "NO MISSILES", "NO BOMBS", "NO SHELLS"]
const UNASKED := 5.0   # dB: nobody listens for it
static var _last := -INF
static var _seat := []      # [ship id, seat] watched
static var _full := false   # it could fire since you sat down or since it was last told


static var refused := 0   # guard: presses that clicked

## A person at `seat` pressed fire. far_ore: their mining lasers read TOO FAR; that is
## a refusal only where no gun answers the same button.
static func press(ship: Node, seat: String, far_ore := false) -> void:
	if ship == null or not ship.alive or why(ship, seat) == "" and not (far_ore and ControlLinks.guns_at(ship, seat).is_empty()):
		return
	_refuse()


## A person at `seat` pressed on ore or a wreck, to cut it by hand: no laser of theirs
## can answer (OFF, STUNNED) or nothing more goes aboard (vision, 29 Dec).
static func cut(ship: Node, seat: String, full: bool) -> void:
	if not full and not ShipSystems.stunned(ship, seat) and HandCut.lasers(ship).any(func(i: int) -> bool: return ship.is_online(i)):
		return
	_refuse()


static func _refuse() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last < AGAIN:
		return
	_last = now
	refused += 1
	click()


static func click(db := 0.0) -> void:
	Sfx.ui("dry_click", Sfx.level("dry_click") + 4.0 + db)   # ui() takes 4 off


## Each frame for the station you sit at: the moment its last gun runs empty, or the
## cockpit's battery does at the helm, the click comes twice, unasked (vision, 28 Dec).
## Then not again before it could fire. True = told now.
static func watch(ship: Node, seat: String) -> bool:
	if ship == null or not ship.alive or seat == "":
		_seat = []
		return false
	if _seat != [ship.ship_id, seat]:
		_seat = [ship.ship_id, seat]
		_full = false
	var out := "NO BATTERY" if seat == "helm" and Supply.helm_dry(ship) else VolleyBar.seat_out(ship, seat)
	if out == "":
		_full = true
	if not _full or not out in EMPTY:
		return false
	_full = false
	_twice()
	return true


static var _room := 0       # this hold of the button: 0 not cutting, 1 cut with room aboard, 2 told
static var hold_told := 0   # guard

## Each frame: the hold fills while you hold the button on ore. The same two clicks,
## at that moment and not again until you let go (vision, 29 Dec).
static func watch_hold(cutting: bool, full: bool) -> void:
	if not cutting:
		_room = 0
	elif _room == 0:
		_room = 2 if full else 1   # full from the start: the press itself clicked
	elif _room == 1 and full:
		_room = 2
		hold_told += 1
		_twice()


static func _twice() -> void:
	click(UNASKED)
	(Engine.get_main_loop() as SceneTree).create_timer(0.17).timeout.connect(click.bind(UNASKED))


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

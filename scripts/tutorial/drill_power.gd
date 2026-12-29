extends "res://scripts/tutorial/act_fight.gd"
## TRAINING: POWER AND SUPPLY (G 2026-12-18, aspect list with vision).
## Aboard a Ranger: fire the pilot lasers until the cockpit's battery is
## empty, stand up, take a battery at the reactor and plug it into the
## cockpit, then carry shells from storage to the cannon. Nothing refills by
## itself (G 2026-12-09): the crew carries it. About two minutes (reading pace).

const SHIP := "Ranger"
## Flight School keeps cockpit and thruster batteries above half; this drill
## runs one flat on purpose (act_mine reads it).
var lets_run_dry := true
const LOW_SEGS := 2.0
## Something to shoot at (pilot guns hold fire with nothing ahead): no guns,
## no engines, safe (never breaks).
const DUMMY := {
	"name": "Practice target", "category": "Pirates", "size": "S",
	"note": "Training: a target that never breaks.",
	"layers": {0: [
		"h h H h h ",
		"h h * h h ",
	]},
}


func setup_host() -> void:
	var old := my_ship()
	if old == null:
		return
	var p: Vector3 = old.global_position + Vector3(0, 0, -150).rotated(Vector3.UP, old.rotation.y)
	var s := spawn("me", old.team, SHIP, tut.world(Vector3.ZERO), old.rotation.y, true)
	if s == null:
		return
	place(s, p)
	s.velocity = Vector3.ZERO
	arena.request_seat(s.ship_id, "helm")


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if s == my_ship():
		s.velocity = s.velocity.move_toward(Vector3.ZERO, 2.0)


func _cp() -> int:
	return first_part(my_ship(), "helm")


func _gun() -> int:
	return first_part(my_ship(), "cannon")


func _cockpit_low() -> void:
	var s := my_ship()
	var f: Vector3 = -s.global_basis.z
	f.y = 0.0
	var p: Vector3 = s.global_position + f.normalized() * 140.0
	var d := _spawn_pirate("dummy", DUMMY, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
	s.store[_cp()] = minf(s.store[_cp()], LOW_SEGS)
	s.reactor_store = maxf(s.reactor_store, 2.0)


func _cockpit_empty() -> bool:
	var s := my_ship()
	return s != null and s.store[_cp()] < 1.0


func _cockpit_full() -> bool:
	var s := my_ship()
	return s != null and s.store[_cp()] >= s.store_max[_cp()] - 0.05


func _carrying_battery() -> bool:
	return int(me().get("carry", 0)) >= 1


func _empty_cannon() -> void:
	var s := my_ship()
	if _gun() >= 0:
		s.store[_gun()] = 0.0
	if Storage.current:
		Storage.current.put(s, "shell", 20.0)
	# Who held E a moment longer still carries a battery, and with one in the arms the
	# storage gives no shells: the lesson takes it back.
	var c = arena.crew.get(multiplayer.get_unique_id())
	if c:
		c.carry = 0


func _holding_shells() -> bool:
	return str(me().get("item", {}).get("kind", "")) == "shell"


func _cannon_loaded() -> bool:
	var s := my_ship()
	return s != null and _gun() >= 0 and s.store[_gun()] >= 1.0


## The storage room that really gives shells: the Ranger has several, and the first
## holds something else (29 Dec: the arrow led there, and E at its door locked it).
func _store_part() -> int:
	var s := my_ship()
	if s and Storage.current:
		for i in s.types.size():
			if s.types[i] == "cargo" and Storage.current.can_pick_up(s, i) == "shell":
				return i
	return first_part(s, "cargo")


func _at(i: int) -> Variant:
	return part_world(my_ship(), i) if i >= 0 else null


func _use_at(i: int, done: Callable) -> void:
	await walk_to(my_ship(), i, 25.0)
	key(Keybinds.key("use"), true)
	await until(done, 8.0)
	key(Keybinds.key("use"), false)


func steps() -> Array:
	return no_seat_arrow(_steps_all())


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "POWER AND SUPPLY",
			"text": "Guns, shields and thrusters run on batteries and magazines. Nothing refills by itself: somebody carries batteries from the reactor and shells from storage. Nothing here can hurt you."},
		{"id": "drain", "sheet_out": [{"box": [16, 512, 292, 657]}], "sheet": 1.5, "text": "Your lasers fire from the **cockpit's** battery. Lock on to the target ({RIGHT CLICK}) and hold {CLICK} until the battery runs out.",
			"enter": _cockpit_low,
			"sheet_focus": func(): return [hud_rect("ship_bar")],
			"check": _cockpit_empty,
			"hint": "Each block on the battery bar is one volley.",
			"marker": func(): return _mark("dummy"), "label": "TARGET",
			"solve": func():
				await wait(0.8)
				await _lock_solve("dummy")
				await _hold_fire_until(_cockpit_empty, 30.0),
			"limit": 60.0},
		{"id": "stand", "text": "Empty. Stand up with {MAN} to fetch a battery.",
			"quiet": ["job_battery"],
			"check": walking,
			"solve": func(): await tap(Keybinds.key("man")); await until(walking, 5.0)},
		{"id": "take", "sheet_out": [{"box": [460, 140, 1100, 500]}], "sheet": 1.0, "sheet_keep": ["keys"], "text": "Walk to the **reactor** and hold {USE} to take a battery.",
			"sheet_scale": 1.5, "sheet_focus": func(): return [[Clarity.head_rect, -1.0], [_at(first_part(my_ship(), "reactor")), -1.0]],
			"check": _carrying_battery,
			"marker": func(): return _at(first_part(my_ship(), "reactor")), "label": "REACTOR: BATTERIES",
			"hint": "The reactor makes a new battery every few seconds and keeps a few ready.",
			"solve": func(): await _use_at(first_part(my_ship(), "reactor"), _carrying_battery), "limit": 50.0},
		{"id": "plug", "sheet_out": [{"box": [440, 120, 1000, 435]}], "sheet": 1.0, "sheet_keep": ["keys"], "text": "Carry it to the **cockpit** and hold {USE} to plug it in.",
			"sheet_scale": 1.5, "sheet_focus": func(): return [[Clarity.head_rect, -1.0], [_at(_cp()), -1.0]],
			"check": _cockpit_full,
			"marker": func(): return _at(_cp()), "label": "COCKPIT",
			"hint": "One battery fills one system completely.",
			"solve": func(): await _use_at(_cp(), _cockpit_full), "limit": 50.0},
		{"id": "shells", "sheet": 1.0, "sheet_keep": ["keys"], "text": "The cannon's magazine is empty. Hold {USE} in the **storage room** to pick up shells.",
			"enter": _empty_cannon,
			"sheet_scale": 1.5, "sheet_focus": func(): return [[Clarity.head_rect, -1.0], [_at(_store_part()), -1.0]],
			"check": _holding_shells,
			"marker": func(): return _at(_store_part()), "label": "STORAGE: SHELLS",
			"hint": "Cannons and rocket launchers fire rounds from storage, not batteries. Shells are bought or made from ore.",
			"solve": func(): await _use_at(_store_part(), _holding_shells), "limit": 50.0},
		{"id": "load", "sheet_out": [{"box": [455, 240, 965, 475]}], "sheet": 1.5, "sheet_keep": ["keys"], "text": "Carry them up to the **cannon** and hold {USE} to load it.",
			"sheet_focus": func(): return [_at(_gun())],
			"quiet": ["econ_put@cargo"],   # QA r11: the storage's own "into the CARGO" contradicted the card
			"check": _cannon_loaded,
			"marker": func(): return _at(_gun()), "label": "CANNON",
			"hint": "{UP} climbs the ladder to the deck above.",
			"solve": func(): await _use_at(_gun(), _cannon_loaded), "limit": 60.0},
		{"id": "back", "text": "All fed. Back to the cockpit and take the seat with {MAN}.",
			"check": func(): return seated("helm"),
			"marker": func(): return _at(_cp()), "label": "COCKPIT",
			"solve": func():
				await walk_to(my_ship(), _cp(), 25.0)
				await tap(Keybinds.key("man"))
				await until(func(): return seated("helm"), 5.0),
			"limit": 50.0},
	]

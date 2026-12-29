extends "res://scripts/tutorial/drill_gunnery.gd"
## TRAINING: FABRICATOR (plan specs/fabricator-lesson-plan.md, passed by vision
## 29 Dec 2026). You are alone aboard: carry heavy metals to the machine, take
## the dense shells it makes, load and fire them yourself at a drone behind an
## armour wall, then press a neutronium plate and bolt it on at the bow.
## The machine takes its real time. About four minutes.

const ABOARD := {
	"name": "Fabricator Ranger", "category": "Training", "size": "M",
	"note": "Training: a Ranger with a fabricator where its second store was.",
	"facings": {"0,1,-1": "front"},
	"more_doors": [[-1, 0, 0, 1], [0, 0, 1, 0], [1, 0, 0, 1], [1, 0, 0, 6], [1, 0, 1, 1], [2, 0, -2, 1]],
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . C1+ . . ",
			". . . + + . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Tb^fTb. . ",
			". Lp+ # + Lp. ",
			". + h @ + + . ",
			"TrR + + + h Tl",
			"+ + + H h h + ",
			"~ h h h Bt+ # ",
			"# QaQah m i # ",
			"T QaQah _ + T ",
			"+ . J Qb+ + + ",
		],
	},
}
## A wall of armour with rooms right behind it, no guns, no engines.
const WALL := {
	"name": "Armoured drone", "category": "Pirates", "size": "S",
	"note": "Training: a target behind an armour wall.",
	"layers": {0: [
		"# # # # # ",
		"h h H h h ",
		"h h * h h ",
	]},
}
const METAL := "heavy_metals"
const DARK := "neutronium"
const WALL_DIST := 110.0

var _room0 := 0.0          # hp of the rooms behind the wall before you fired


func setup_host() -> void:
	var old := my_ship()
	if old == null:
		return
	var p: Vector3 = old.global_position + Vector3(0, 0, -150).rotated(Vector3.UP, old.rotation.y)
	var s := spawn("me", old.team, ABOARD, tut.world(Vector3.ZERO), old.rotation.y, true)
	if s == null:
		return
	place(s, p)
	s.velocity = Vector3.ZERO
	arena.request_seat(s.ship_id, "helm")
	_stock(METAL, 1.0)


## Only this and Ferrite in the hold, so that the key takes what the card names.
func _stock(kind: String, n: float) -> void:
	var s := my_ship()
	Economy.current.clear_materials(s)
	for k in Economy.current.store().store(s.ship_id).keys():
		Economy.current.store().take(s, k, 1e6)
	Economy.current.store().put(s, kind, n)
	Economy.current.store().put(s, "ferrite", 60.0)


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if tut.lesson == self and not tut.free_play and s == ship_of("drone"):
		s.velocity = Vector3.ZERO


# --- The machine -----------------------------------------------------------------

func _fab() -> int:
	return first_part(my_ship(), Fabricator.PART)


func _job() -> Dictionary:
	return Fabricator.state(my_ship(), _fab())


func _gun() -> int:
	return first_part(my_ship(), "cannon")


func _bow() -> int:
	var s := my_ship()
	var best := -1
	for i in parts(s, "armor"):
		if best < 0 or s.cells[i].z < s.cells[best].z:
			best = i
	return best


func _store_with(kind: String) -> int:
	for i in parts(my_ship(), "cargo"):
		if kind in Economy.current.store().kinds_at(my_ship(), i):
			return i
	return first_part(my_ship(), "cargo")


func _at(i: int) -> Variant:
	return part_world(my_ship(), i) if i >= 0 else null


func _hands(kind: String) -> int:
	var it: Dictionary = me().get("item", {})
	return int(it.get("n", 0)) if str(it.get("kind", "")) == kind else 0


func _fed(kind: String) -> bool:
	var j := _job()
	return str(j.get("kind", "")) == kind and (float(j.get("left", 0.0)) > 0.0 or int(j.get("out", 0)) > 0)


func _pressed() -> float:
	var j := _job()
	return 1.0 if int(j.get("out", 0)) > 0 else clampf(1.0 - float(j.get("left", 0.0)) / Fabricator.JOB_TIME, 0.0, 1.0) if float(j.get("left", 0.0)) > 0.0 else 0.0


# --- The wall --------------------------------------------------------------------

func _put_wall() -> void:
	var p := _clear_spot(WALL_DIST, 0.0) + Vector3.UP * 14.0
	var d := _spawn_pirate("drone", WALL, p, _face_me(p), 1.0)
	if d == null:
		return
	d.set_meta("tutorial_safe", true)
	_room0 = _rooms(d)


func _rooms(d: Node) -> float:
	var n := 0.0
	for i in d.types.size():
		if Defs.family(d.types[i]) != "armor":
			n += d.hp[i]
	return n


func _broke_through() -> bool:
	var d := ship_of("drone")
	return d != null and str(d.get_meta("last_harm", "")).begins_with("DENSE") and _rooms(d) < _room0 - 1.0


func _dense_on() -> bool:
	return FabGear.armed(my_ship(), _gun())


# --- Autoplay --------------------------------------------------------------------

func _use_at(i: int, done: Callable) -> void:
	await walk_to(my_ship(), i, 25.0)
	key(Keybinds.key("use"), true)
	await until(done, 8.0)
	key(Keybinds.key("use"), false)


func _sit_at_gun() -> void:
	await walk_to(my_ship(), _gun(), 25.0)
	await step_to_seat(SEAT)
	await tap(Keybinds.key("man"))
	await until(func(): return seated(SEAT), 5.0)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if no_paths > 0:
		out.append("end/%d times there was no way to walk to the part the step names" % no_paths)
	if not _broke_through():
		out.append("end/no dense shell went through the wall")
	if FabGear.plates(my_ship()) != 1:
		out.append("end/the plate is not on the bow")
	return out


func steps() -> Array:
	return no_seat_arrow([
		{"id": "intro", "card": true, "title": "FABRICATOR",
			"text": "This room makes gear out of rare matter. No menu: **what you bring decides** what it makes. You are alone aboard, and nothing here can hurt you."},
		{"id": "metal", "text": "Stand up with {MAN}. **Heavy metals** lie in the storage room: hold {USE} there.",
			"check": func(): return _hands(METAL) > 0,
			"skip": func(): Economy.current.store()._set_item(multiplayer.get_unique_id(), {"kind": METAL, "n": 1.0}),
			"marker": func(): return _at(_store_with(METAL)), "label": "HEAVY METALS",
			"hint": "Rare matter comes out of rich asteroids, wrecks and pirate nests.",
			"solve": func():
				if not walking():
					await tap(Keybinds.key("man"))
					await until(walking, 5.0)
				await _use_at(_store_with(METAL), func(): return _hands(METAL) > 0), "limit": 60.0},
		{"id": "feed", "text": "Carry them to the **fabricator** and hold {USE}.",
			"quiet": ["econ_put@cargo"],
			"check": func(): return _fed(METAL),
			"skip": func(): Fabricator.bring(my_ship(), _fab(), METAL, 1),
			"marker": func(): return _at(_fab()), "label": "FABRICATOR",
			"hint": "It also needs Ferrite, and takes that by itself from a storage room beside it.",
			"solve": func(): await _use_at(_fab(), func(): return _fed(METAL)), "limit": 60.0},
		{"id": "press", "text": "It works: %d s, the line at the machine counts down. Then hold {USE} for your **dense shells**." % int(Fabricator.JOB_TIME),
			"check": func(): return _hands(FabGear.DENSE) > 0,
			"progress": _pressed,
			"skip": func(): Economy.current.store()._set_item(multiplayer.get_unique_id(), {"kind": FabGear.DENSE, "n": 6.0}),
			"marker": func(): return _at(_fab()), "label": "FABRICATOR",
			"hint": "In a match you fly on meanwhile. A hit on this room loses what is still inside.",
			"solve": func():
				await until(func(): return int(_job().get("out", 0)) > 0, Fabricator.JOB_TIME + 10.0)
				await _use_at(_fab(), func(): return _hands(FabGear.DENSE) > 0), "limit": 80.0},
		{"id": "load", "text": "Armour doesn't stop these. Up the ladder ({UP}) to the **cannon**: hold {USE} to load them.",
			"quiet": ["econ_put@cargo"],
			"check": func(): return FabGear.dense(my_ship(), _gun()) > 0,
			"skip": func(): FabGear.load_dense(my_ship(), _gun(), 6),
			"marker": func(): return _at(_gun()), "label": "CANNON",
			"hint": "They lie beside the normal shells, which stay where they are.",
			"solve": func(): await _use_at(_gun(), func(): return FabGear.dense(my_ship(), _gun()) > 0), "limit": 60.0},
		{"id": "arm", "enter": _put_wall, "text": "Sit down at the gun with {MAN}, then press {SHELLS}: it switches to **dense shells**.",
			"check": func(): return seated(SEAT) and _dense_on(),
			"skip": func():
				arena._put_in_seat(multiplayer.get_unique_id(), my_ship().ship_id, SEAT)
				arena._sync_crew.rpc(arena.crew)
				FabGear.switch_seat(my_ship(), SEAT),
			"marker": func(): return _at(_gun()) if not seated(SEAT) else null, "label": "CANNON",
			"hint": "{SHELLS} again goes back to normal shells. Dense ones are never fired unasked.",
			"solve": func():
				await _sit_at_gun()
				await wait(0.5)
				await tap(Keybinds.key("shells"))
				await until(_dense_on, 3.0), "limit": 50.0},
		{"id": "fire", "text": "That drone hides behind a wall of **armour**. {CLICK} to fire: a dense shell goes through and hits the room behind.",
			"check": _broke_through,
			"marker": _drone_at, "label": "DRONE",
			"hint": "Shields stop dense shells, and so does a Neutronium plate. You make one next.",
			"solve": func(): await _fire_until(_broke_through, _lead_point, 50.0), "limit": 80.0},
		{"id": "dark", "enter": func(): _stock(DARK, 2.0), "text": "THROUGH ARMOUR. Now a plate for yourself: stand up, take **2 Neutronium** out of the storage room.",
			"check": func(): return _hands(DARK) >= 2,
			"skip": func(): Economy.current.store()._set_item(multiplayer.get_unique_id(), {"kind": DARK, "n": 2.0}),
			"marker": func(): return _at(_store_with(DARK)), "label": "NEUTRONIUM",
			"hint": "Hold {USE} until you have both. {DOWN} climbs the ladder down.",
			"solve": func():
				await tap(Keybinds.key("man"))
				await until(walking, 5.0)
				await _use_at(_store_with(DARK), func(): return _hands(DARK) >= 2), "limit": 80.0},
		{"id": "plate", "text": "Feed the **fabricator** with it, wait, and take the plate out.",
			"quiet": ["econ_put@cargo"],
			"check": func(): return _hands(FabGear.PLATE) > 0,
			"progress": _pressed,
			"skip": func(): Economy.current.store()._set_item(multiplayer.get_unique_id(), {"kind": FabGear.PLATE, "n": 1.0}),
			"marker": func(): return _at(_fab()), "label": "FABRICATOR",
			"hint": "Hold {USE} to feed it. %d s later hold {USE} again." % int(Fabricator.JOB_TIME),
			"solve": func():
				await _use_at(_fab(), func(): return _fed(DARK))
				await until(func(): return int(_job().get("out", 0)) > 0, Fabricator.JOB_TIME + 10.0)
				await _use_at(_fab(), func(): return _hands(FabGear.PLATE) > 0), "limit": 110.0},
		{"id": "bolt", "text": "Carry it to the **armour at the bow** and hold {USE}: that block is now twice as strong.",
			"quiet": ["econ_put@cargo"],
			"check": func(): return FabGear.plates(my_ship()) > 0,
			"skip": func(): FabGear.fit(my_ship(), _bow()),
			"marker": func(): return _at(_bow()), "label": "ARMOUR",
			"hint": "Bolt plates on where you get hit first. %d on one ship is the most." % FabGear.MAX_PLATES,
			"solve": func(): await _use_at(_bow(), func(): return FabGear.plates(my_ship()) > 0), "limit": 70.0},
		{"id": "end", "card": true, "title": "GEAR OF YOUR OWN",
			"text": "Heavy metals make shells, Neutronium makes plates, strange matter a warhead (keep a shield up). Six dense shells are a help in one fight, so save them for armour."},
	])

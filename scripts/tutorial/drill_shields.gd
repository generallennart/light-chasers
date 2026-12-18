extends "res://scripts/tutorial/drill_flying.gd"
## TRAINING: SHIELDS AND DAMAGE (G 2026-12-18, aspect list with vision).
## In your Gleaner, out in open space (drill_flying's start): a practice
## target with a shield on its front and no guns. Break the shield, see it
## come back, hit the hull until parts glow red, smoke and crack, then break
## its cockpit. A last card: broken (crew can repair) vs gone (breaks off,
## rebuilt later). About three minutes.

const TARGET := {
	"name": "Practice target", "category": "Pirates", "size": "S",
	"note": "Training: a shield on its front, no guns, no engines.",
	"layers": {0: [
		". Sf. ",
		"# H # ",
		"h * h ",
	]},
}

var _shield0 := 0.0


func _spawn_target() -> void:
	var p := _clear_spot(150.0, 0.0)
	var d := _spawn_pirate("target", TARGET, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)   # whole until the shield lesson


func _shield_left() -> float:
	var d := ship_of("target")
	return float(d.shield_hp) if d else 0.0


func _shield_down() -> bool:
	var d := ship_of("target")
	return d != null and float(d.shield_max) > 0.0 and float(d.shield_hp) < 1.0


func _arm_target() -> void:
	var d := ship_of("target")
	if d:
		d.remove_meta("tutorial_safe")
	_shield0 = maxf(1.0, _shield_left())


## A part of the target is badly hurt (cracked: under 30%) but still there.
func _cracked() -> bool:
	var d := ship_of("target")
	if d == null or not d.alive:
		return true
	for i in d.types.size():
		if Defs.family(d.types[i]) != "shield" and d.max_hp[i] > 0.0 and d.hp[i] < d.max_hp[i] * 0.3:
			return true
	return false


func _fire_at_target(cond: Callable, limit: float) -> void:
	if not _locked_on("target"):
		await _lock_solve("target")
	await _hold_fire_until(cond, limit)


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "SHIELDS AND DAMAGE",
			"text": "How ships take hits: shields first, then the parts behind them, which glow, smoke and crack before they break. A practice target waits ahead; nothing here can hurt you."},
		{"id": "lock", "text": "Lock on to the target: {RMB}.",
			"enter": _spawn_target,
			"check": func(): return _locked_on("target"),
			"marker": func(): return _mark("target"), "label": "TARGET",
			"solve": func(): await wait(0.8); await _lock_solve("target")},
		{"id": "shield", "sheet": 1.5, "text": "Its **shield** catches your shots first. Hold {LMB} until the shield breaks.",
			"enter": _arm_target,
			"sheet_focus": func(): return [[_mark("target"), 60.0]],
			"check": _shield_down,
			"progress": func(): return 1.0 - _shield_left() / _shield0,
			"marker": func(): return _mark("target"), "label": "SHIELD",
			"hint": "The bubble flashes where it's hit. A shield draws on its own battery, so it fails sooner when that runs low.",
			"solve": func(): await _fire_at_target(_shield_down, 60.0), "limit": 80.0},
		{"id": "hull", "sheet": 2.0, "text": "Down: a broken shield comes back after a few seconds. Keep firing: watch its parts turn **red**, smoke and **crack**.",
			"sheet_focus": func(): return [[_mark("target"), 60.0]],
			"check": _cracked,
			"marker": func(): return _mark("target"), "label": "TARGET",
			"hint": "Cracked parts are close to breaking. Your own ship shows its damage the same way.",
			"solve": func(): await _fire_at_target(_cracked, 60.0), "limit": 80.0},
		{"id": "break", "sheet": 1.0, "text": "Break its **cockpit**: a ship is out when its cockpit or core breaks.",
			"enter": func(): _aim_at_part("target", "helm"),
			"sheet_focus": func(): return [[_part_mark("target"), 40.0]],
			"check": func(): return _dead("target"),
			"progress": func(): return 1.0 - _health("target"),
			"marker": func(): return _part_mark("target"), "label": "COCKPIT",
			"solve": func(): await _fire_at_target(func(): return _dead("target"), 80.0), "limit": 100.0},
		{"id": "stages", "card": true, "title": "BROKEN OR GONE",
			"text": "A part at zero is BROKEN: it stops working but stays, and the crew can fix it by hand. Hit it more and it is GONE: it breaks off and leaves a hole, rebuilt with materials once the fight is over."},
	]

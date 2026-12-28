extends "res://scripts/tutorial/drill_disrupt.gd"
## TRAINING: HACKER (vision 25 Dec 2026, specs/next-lessons-plan.md).
## You choose what the probe goes for, land it on the gun that shoots at you,
## and tear one off your own reactor. About two minutes.

var _on_me := -1           # the part of yours the probe sat on
var _torn := false


func setup_host() -> void:
	_take_ship("Hacker", "helm")


func _gun_named() -> bool:
	var s := my_ship()
	return _locked_on("drone") and s.target_module == _part("laser")


func _landed() -> bool:
	var d := ship_of("drone")
	return d != null and ShipSystems.hacked(d, _part("laser"))


## One of theirs on your reactor: it works like yours.
func _hack_me() -> void:
	_shoots = false
	var me := my_ship()
	_on_me = Array(me.types).find("reactor")
	var d := ship_of("drone")
	ShipSystems.hack(arena, me, _on_me, {"weapon": "probe", "owner": d.ship_id, "team": d.team, "seat": "helm"})


func _off_me() -> bool:
	var me := my_ship()
	if _on_me >= 0 and me and not ShipSystems.probed(me, _on_me) and tut._t_step > 1.0:
		_torn = true
	return _torn


func tick(_delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	if _shoots and tut._t_step > READ:
		_volleys = int(Defs.game_time())
	# It would fall off by itself after its third round: here it waits for you.
	var me := my_ship()
	if tut.step().get("id", "") == "yours" and me and me.hacks.has(_on_me):
		me.hacks[_on_me][2] = minf(me.hacks[_on_me][2], 5.0)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if not _seen.has("land"):
		out.append("end/the probe never switched the gun off")
	if not _torn:
		out.append("end/no probe was torn off")
	return out


func _choose_solve() -> void:
	await _lock_solve("drone")
	for k in 8:
		if _gun_named():
			return
		await tap(Keybinds.key("shells"))
		await wait(0.4)


## Where you have to stand for it: a big reactor is in reach from places where
## the probe is not.
func _probe_tile() -> Variant:
	var me := my_ship()
	return me.hacks[_on_me][0] if me and me.hacks.has(_on_me) else null


func _to_probe() -> void:
	var t = _probe_tile()
	if t == null or my_local() == null:
		return
	var path := tile_path(my_ship(), Interior.tile_of(my_local()), t)
	key(KEY_W, true)
	for next: Vector3i in path:
		var from: Vector3i = Interior.tile_of(my_local())
		if next.y != from.y:
			key(KEY_W, false)
			await tap(Keybinds.key("ladder_up") if next.y > from.y else Keybinds.key("ladder_down"))
			await wait(0.7)
			key(KEY_W, true)
		await until(func():
			var l = my_local()
			if l == null or not ShipSystems.crew_job(my_ship(), l).is_empty():
				return true
			var d: Vector3 = Interior.tile_center(next) - (l as Vector3)
			ctl()._walk_yaw = atan2(-d.x, -d.z)
			return Vector2(d.x, d.z).length() < 0.5, 4.0)
	key(KEY_W, false)


func _steps_all() -> Array:
	return no_seat_arrow([
		{"id": "intro", "card": true, "title": "HACKER",
			"text": "A probe sticks to an enemy ship and **switches off the part you choose**. Then one sticks to yours. Nothing here can kill you."},
		{"id": "choose", "enter": func(): _put_prey(EMP_AT); _shoots = true,
			"text": "It shoots at you. {RIGHT CLICK} locks on. Then press {SHELLS} until the line at the bottom names its **gun**.",
			"check": _gun_named,
			"marker": func(): return _part_at(_part("laser")), "label": "ITS GUN",
			"hint": "Each press goes on to the next: cockpit, reactor, best gun, thrusters, shield.",
			"solve": _choose_solve, "limit": 40.0},
		{"id": "land", "enter": _ready_gun,
			"text": "{CLICK}: the probe flies off by itself. When it lands, that gun is off for %d s: your moment to strike, or to fetch batteries." % int(Defs.HACK_ON_TIME),
			"check": func(): return _saw("land", _landed()),
			"marker": func(): return _part_at(_part("laser")), "label": "ITS GUN",
			"hint": "A standing shield throws it off and point defence shoots it down. This ship has neither up.",
			"solve": func(): await _hold_fire_until(func(): return not _shots_of(my_ship()).is_empty() or _landed(), 20.0); await until(_landed, 20.0), "limit": 60.0},
		{"id": "yours", "enter": _hack_me,
			"text": "Now one sits on **your reactor**. Stand up with {MAN}, walk to it and hold {FIX} for %d s: it comes off." % int(Defs.HACK_TIME),
			"check": _off_me,
			"marker": func(): return my_ship().to_global(Interior.tile_center(_probe_tile())) if _probe_tile() != null else null, "label": "PROBE",
			"hint": "Left alone it switches the reactor off again, three times in all.",
			"solve": func():
				if seated():
					await tap(Keybinds.key("man"))
					await until(walking, 5.0)
				await _to_probe()
				key(Keybinds.key("fix"), true)
				await until(_off_me, 20.0)
				key(Keybinds.key("fix"), false), "limit": 60.0},
		{"id": "end", "card": true, "title": "HACKER",
			"text": "Click again while it sticks: the part goes off once more, three times in all. Alone aboard, use that time to fetch batteries. A probe on you: go there at once."},
	])

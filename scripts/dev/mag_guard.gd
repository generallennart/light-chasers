extends Node
## Guard: a magnetar's field (MagField, vision 24 Dec). Outside everything runs;
## inside shields, lasers and beams are dead and say so, cannons and rockets
## work; the plate says it before you fly in; no gate and no Exchange in it.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --seed=1 --system-types=common,magnetar,common --mag-guard

var rules: Node
var _bad := 0


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return not MagField.of(s).is_empty())
	if list.is_empty():
		print("MAG GUARD FAIL: no magnetar on this map")
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	var R: float = float(MagField.of(s).radius)
	for to in s.jumps:
		_check(not MagField.at(s, s.jumps[to]), "a gate stands outside (%d of %d km)" % [(s.jumps[to] as Vector3).length() / 1000.0, R / 1000.0])
	if s.has("station"):
		_check((s.station as Vector3).length() > R + 3000.0, "the Exchange stands outside")
	# A free place at the rim, away from worlds and rock.
	var dir := Vector3.RIGHT
	for k in 24:
		var d := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 24.0)
		if [0.8, 1.0, 1.15].all(func(q): return g.phenomena.shadow_why(s.offset + d * R * q, s.id) in ["", "magnetic field"]):
			dir = d
			break
	var ship: Node = _ship(s, dir * R * 1.15, 8, "Vanguard")   # team 8 has a crew
	await _hold([ship], 2.0)
	_check(ship.shield_hp > 0.0 and not ship.mag_dead, "outside its shield is up (%d)" % ship.shield_hp)
	_check(OffMarks.status(ship) == "", "and nothing is said")
	_check(MagField.line(s, dir * (R + 5000.0), -dir * 1000.0).begins_with("MAGNETIC FIELD ahead"), "5 s before it, the plate warns")
	_check(MagField.line(s, dir * (R + 5000.0), dir * 1000.0) == "", "flying away, it does not")
	g.place(ship, s.id, s.offset + dir * R * 0.8)
	await _hold([ship], 1.0)
	_check(ship.mag_dead and ship.shield_hp <= 0.0, "inside its shield is gone after 1 s (%d)" % ship.shield_hp)
	for i in ship.types.size():
		var fam := Defs.family(ship.types[i])
		if fam in ["laser", "shield"]:
			_check(ShipSystems.mag_dead(ship, i), "%s is dead" % ship.types[i])
		elif fam in ["cannon", "rocket", "reactor", "thruster", "helm", "pd"]:
			_check(not ShipSystems.mag_dead(ship, i), "%s works" % ship.types[i])
	for t in ["laser_l", "halberd", "aperture", "shield_l"]:
		_check(MagField.kills(t), "the field kills %s" % t)
	for t in ["cannon_l", "rocket_m", "hook", "firebomb", "pd"]:
		_check(not MagField.kills(t), "and leaves %s" % t)
	_check(OffMarks.status(ship).begins_with("SHIELD DEAD") and OffMarks.status(ship).ends_with("DEAD · " + MagField.CAUSE), "the target window: '%s'" % OffMarks.status(ship))
	_check(MagField.line(s, dir * R * 0.8, Vector3.ZERO) == MagField.LINE, "the plate: '%s'" % MagField.line(s, dir * R * 0.8, Vector3.ZERO))
	_check(ship.offline_note() == "", "no line about missing crew ('%s')" % ship.offline_note())
	g.place(ship, s.id, s.offset + dir * R * 1.15)
	await _hold([ship], 1.0)
	_check(not ship.mag_dead and OffMarks.status(ship) == "", "outside again it all comes back")
	var way: Array = GalaxyGen.clear_way(s, s.jumps.values()[0], s.jumps.values()[-1])
	_check(way.size() > 1 and way.all(func(p): return not MagField.at(s, p)), "the clear way goes round it (%d corners)" % way.size())
	print("MAG GUARD %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(int(_bad > 0))


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _hold(ships: Array, secs: float) -> void:
	for i in int(secs * 60.0):
		for s in ships:
			s.velocity = Vector3.ZERO
		await get_tree().physics_frame


func _ship(s: Dictionary, local: Vector3, team: int, design: String) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, design, {}, s.offset + local, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	rules.galaxy.place(me, s.id, s.offset + local)
	return me

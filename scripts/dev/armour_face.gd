extends "res://scripts/dev/whole_fight.gd"
## Is turning the armoured side to the enemy a job for the pilot? The whole
## fight of whole_fight.gd, flown by one of these pilots (--armour-pilot=X):
##   A  never minds the side: the lock keeps the nose on the enemy
##   B  shows the side that has most before the bridge, the nose apart (or --armour-side=1..5,
##      CombatShip.STANCE_FACES from 1), whatever happens to it
##   C  starts nose on and turns the worn side away by hand: when the side shown has lost half of
##      its strength and another is stronger, a mouse drag to that one
##   E  nose on until the bridge is down to 60 % (the screen says so), then the
##      side with most before the bridge, to live on
##   T  nose on as A, until a fifth of what stands before the bridge is gone (the best
##      sign a tile could give; the plates alone never came in time): then S and
##      SHIFT until the shields are back up (20 s at most), again whenever they
##      are down
##   L  as T, but leaves for good at that sign
##   F  the attacker: nose on as A, but circles one way without end to get
##      round to another side of the enemy (their_side in the report)
## Counted from the first hit: what the damage lands on, when the first system
## breaks, how many guns bear, and which side of the enemy the pilot gets to see.
## Scenario armour_turns: quarter and half turns, free and locked on.

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const WORN := 0.5        # share of a side's first strength at which C turns
const LAST_STAND := 0.6  # share of the bridge at which E turns
const HAND := 0.6        # s a drag takes
const ArmourSides := preload("res://scripts/clarity/armour_sides.gd")
const WARNED := 0.8      # share of what stood before the bridge at which T and L go
const SEEN := 0.7        # s until a person has read the tile
const LOOK := 1.0        # s between C's looks at the ship

var who := "A"
var side := 0            # index into STANCE_FACES that B and C show
var _busy := false
var _began := -1.0       # s of the first hit
var _hp: Array = []
var _shield := 0.0
var _side0: Array = []
var _next := 0.0
var _look := 0.0
var _hits := {"shield": 0.0, "armour": 0.0, "hull": 0.0, "system": 0.0}
var _broke: Array = []   # [s after the first hit, part, side the enemy was on]
var _bear: Array = []    # share of the guns still whole that bear, twice a second
var _whole: Array = []   # guns still whole, as a share of the first count
var _guns := 0
var _shown := {}         # samples per side shown to the enemy
var _seen := {}          # samples per side of the enemy the pilot has before it
var _turned: Array = []
var _log: Array = []     # [s, front lines covered, their armour, cover of the bridge, armour before it, bridge, shield, cover without the shield]
var _plates0 := 0.0
var _arcs0 := 0.0
var _open_at := -1.0     # when the tile first said OPEN
var _off_at := -1.0      # when the pilot last began to back off
var _offs: Array = []    # [began, ended, metres then]
var _parts := {}         # damage per kind of part
var _brain_hits: Array = []   # [s, damage to a bridge, what stood before it then]


func run(gun: bool) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--armour-pilot="):
			who = a.trim_prefix("--armour-pilot=")
		elif a.begins_with("--armour-side="):
			side = int(a.trim_prefix("--armour-side=")) - 1
	Gunnery.tracing = true
	if who == "F":
		flip_every = INF
	if not "--alone" in OS.get_cmdline_user_args():
		var s = pt.ship()   # as many people aboard as the enemy: bots play them
		s.set_meta("dev_people", Array(s.seats()).filter(func(x): return x != "helm"))
		s._ctl_key = []
		await pt.frames(3)
	await super(gun)


static func face_to(s: Node, p: Vector3) -> int:
	var d: Vector3 = s.global_basis.inverse() * (p - s.global_position).normalized()
	var best := 0
	for k in CombatShip.STANCE_FACES.size():
		if d.dot(CombatShip.STANCE_FACES[k][1]) > d.dot(CombatShip.STANCE_FACES[best][1]):
			best = k
	return best if d.dot(CombatShip.STANCE_FACES[best][1]) >= d.dot(Vector3.BACK) else -1


static func face_word(k: int) -> String:
	return "STERN" if k < 0 else str(CombatShip.STANCE_FACES[k][0])


## What a person sees of a side: how much still stands between it and the
## bridge (hit points on the straight lines to each of its cells, the mean),
## and the shield arcs that guard it.
static func cover(s: Node, d: Vector3) -> float:
	var step := Vector3i(roundi(d.x), roundi(d.y), roundi(d.z))
	var sum := 0.0
	var n := 0
	for c in s.cell_owner:
		var own: int = s.cell_owner[c]
		if not s.types[own] in Defs.BRAINS or s.hp[own] <= 0.0:
			continue
		n += 1
		var met := {own: true}
		for k in range(1, 24):
			var i: int = s.cell_owner.get(c + step * k, -1)
			if i >= 0 and not met.has(i) and not s.ghost[i]:
				met[i] = true
				sum += maxf(s.hp[i], 0.0)
	var arcs := 0.0
	for a in mini(s.shield_mods.size(), s.shield_arc_hp.size()):
		if s.arc_dir(a).dot(d) >= cos(deg_to_rad(Defs.SHIELD_ARC_DEG)):
			arcs += s.shield_arc_hp[a]
	return sum / maxf(n, 1.0) + arcs


## The shield's part of cover().
static func _arcs(s: Node) -> float:
	var sum := 0.0
	for a in mini(s.shield_mods.size(), s.shield_arc_hp.size()):
		if s.arc_dir(a).dot(Vector3.FORWARD) >= cos(deg_to_rad(Defs.SHIELD_ARC_DEG)):
			sum += s.shield_arc_hp[a]
	return sum


static func bridge_left(s: Node) -> float:
	var best := 0.0
	for i in s.types.size():
		if s.types[i] in Defs.BRAINS:
			best = maxf(best, s.hp[i] / maxf(s.max_hp[i], 1.0))
	return best


static func strengths(s: Node) -> Array:
	return CombatShip.STANCE_FACES.map(func(f): return cover(s, f[1]))


static func kind(type: String) -> String:
	if type == "armor" or Defs.MODULES[type].get("family", "") == "armor":
		return "armour"
	return "hull" if type in ["hull", "hatch", "corridor"] else "system"


func _each(at: float, t: Node) -> void:
	var s = pt.ship()
	if _hp.is_empty():
		_arcs0 = _arcs(s)
		_plates0 = _bridge_plates(s)
		_hp = Array(s.hp)
		_shield = s.shield_hp
		_side0 = strengths(s)
		_guns = _bearing(s, t)[1]
		if who in ["B", "C"]:
			if side == 0 and who == "B":
				var others: Array = _side0.slice(1)
				side = 1 + others.find(others.max())
			if side != 0:
				_drag(side, at)
	var lost := {"shield": maxf(_shield - s.shield_hp, 0.0), "armour": 0.0, "hull": 0.0, "system": 0.0}
	_shield = s.shield_hp
	var now_side := face_to(s, t.global_position)
	for i in mini(_hp.size(), s.hp.size()):
		if s.hp[i] < _hp[i]:
			var k := kind(s.types[i])
			lost[k] += _hp[i] - s.hp[i]
			_parts[s.types[i]] = _parts.get(s.types[i], 0.0) + _hp[i] - s.hp[i]
			if s.types[i] in Defs.BRAINS:
				_brain_hits.append([snappedf(at, 0.1), roundi(_hp[i] - s.hp[i]), roundi(cover(s, CombatShip.STANCE_FACES[maxi(now_side, 0)][1]))])
			if _began < 0.0:
				_began = at
			if s.hp[i] <= 0.0 and k == "system":
				_broke.append([snappedf(at - _began, 0.1), s.types[i], face_word(now_side)])
		_hp[i] = s.hp[i]
	if _began < 0.0 and lost.shield > 0.0:
		_began = at
	if _began < 0.0:
		return
	for k in lost:
		_hits[k] += lost[k]
	if at >= _next:
		_next = at + 0.5
		var sl: Array = ArmourSides.left(s)[0]
		_log.append([snappedf(at, 0.1), snappedf(sl[0], 0.01), snappedf(sl[1], 0.01), snappedf(cover(s, Vector3.FORWARD) / maxf(_side0[0], 1.0), 0.01), snappedf(_bridge_plates(s) / maxf(_plates0, 1.0), 0.01), snappedf(bridge_left(s), 0.01), roundi(s.shield_hp), snappedf((cover(s, Vector3.FORWARD) - _arcs(s)) / maxf(_side0[0] - _arcs0, 1.0), 0.01)])
		var b := _bearing(s, t)
		_bear.append(float(b[0]) / maxf(b[1], 1.0))
		_whole.append(float(b[1]) / maxf(_guns, 1.0))
		var mine := face_word(now_side)
		_shown[mine] = _shown.get(mine, 0) + 1
		var theirs := face_word(face_to(t, s.global_position))
		_seen[theirs] = _seen.get(theirs, 0) + 1
	if who == "E" and side == 0 and not _busy and bridge_left(s) < LAST_STAND:
		var rest := strengths(s)
		side = 1 + rest.slice(1).find(rest.slice(1).max())
		_drag(side, at)
	if who == "C" and at >= _look and not _busy:
		_look = at + LOOK
		var st := strengths(s)
		var best: int = st.find(st.max())
		if best != side and st[side] < _side0[side] * WORN and st[best] > st[side] * 1.2:
			side = best
			_drag(best, at)


## [guns that bear on the target now, guns still whole], everybody's.
func _bearing(s: Node, t: Node) -> Array:
	var bear := 0
	var n := 0
	var to: Vector3 = (t.global_position - s.global_position).normalized()
	for i in s.types.size():
		if s.hp[i] > 0.0 and not s.ghost[i] and Defs.MODULES[s.types[i]].has("weapon"):
			n += 1
			bear += 1 if Gunnery.can_bear(s, i, to) == "" else 0
	return [bear, n]


## A mouse drag, and a shorter one after it, until that side is shown.
func _drag(k: int, at: float) -> void:
	_busy = true
	var c: Node = pt.ctl()
	var pose: Vector3 = CombatShip.STANCE_FACES[k][2]
	for hand in 4:
		var off := Vector2(wrapf(pose.y - c._face_raw.y, -PI, PI), pose.x - c._face_raw.x)
		if off.length() < 0.08:
			break
		await pt.mouse(-off / c.FACE_SENS, HAND if hand == 0 else HAND / 2.0)
		await pt.wait(0.1)
	var s = pt.ship()
	var t = pt.target()
	var t0 := now()
	while s.alive and is_instance_valid(t) and t.alive and face_to(s, t.global_position) != k and now() - t0 < 30.0:
		await pt.get_tree().physics_frame
	_turned.append([snappedf(at, 0.1), face_word(k), snappedf(now() - t0, 0.1)])
	if _turned.size() <= 3:
		await still("turned%d" % _turned.size())
	_busy = false


func _away(at: float, t: Node) -> bool:
	var s = pt.ship()
	var k := ArmourSides.side_to(s, t.global_position)
	if _open_at < 0.0 and k == 0 and not _side0.is_empty() and cover(s, Vector3.FORWARD) - _arcs(s) < WARNED * (_side0[0] - _arcs0):
		_open_at = at
	if not who in ["T", "L"] or _open_at < 0.0 or at < _open_at + SEEN:
		return false
	var up: float = s.shield_hp / maxf(s.shield_max, 1.0)
	if _off_at < 0.0:
		if who == "L" or _offs.is_empty() or up < 0.1:
			_off_at = at
			_offs.append([snappedf(at, 0.1), -1, -1])
	elif who == "T" and (up > 0.8 or at > _off_at + 20.0):
		_off_at = -1.0
		_offs[-1][1] = snappedf(at, 0.1)
		_offs[-1][2] = roundi(pt.dist())
	return _off_at >= 0.0


## Armour on the straight lines from the bow to the bridge, one cell wider all round.
func _bridge_plates(s: Node) -> float:
	var met := {}
	for c: Vector3i in s.cell_owner:
		if not s.types[s.cell_owner[c]] in Defs.BRAINS:
			continue
		for x in [-1, 0, 1]:
			for y in [-1, 0, 1]:
				for k in range(1, 24):
					var i: int = s.cell_owner.get(c + Vector3i(x, y, -k), -1)
					if i >= 0 and not s.ghost[i] and Defs.family(s.types[i]) == "armor":
						met[i] = maxf(s.hp[i], 0.0)
	var sum := 0.0
	for i in met:
		sum += met[i]
	return sum


func _extra() -> Dictionary:
	var sum: float = _hits.values().reduce(func(a, b): return a + b, 0.0)
	var share := {}
	for k in _hits:
		share[k] = snappedf(_hits[k] / maxf(sum, 1.0), 0.01)
	var mean := func(v: Array) -> float: return snappedf(v.reduce(func(a, b): return a + b, 0.0) / maxf(v.size(), 1.0), 0.01)
	for k in _parts:
		_parts[k] = roundi(_parts[k])
	return {"parts": _parts, "bridge_hits": _brain_hits.slice(0, 12), "pilot": who, "first_hit_s": snappedf(_began, 0.1), "damage": roundi(sum), "damage_on": share, "first_system": _broke.slice(0, 4),
		"systems_lost": _broke.size(), "guns": _guns, "guns_bear": mean.call(_bear), "guns_whole": mean.call(_whole),
		"cover0": _side0.map(func(v): return roundi(v)), "shown": _shown, "their_side": _seen,
		"turned": _turned, "open_s": snappedf(_open_at, 0.1), "backed": _offs, "log": _log, "bridge_shots": Gunnery.trace, "me": pt.ship().ship_id}


## How long the ship takes for a quarter and a half turn: free with the mouse
## and with A/D, locked on with the mouse and with R back to the nose.
func turns() -> void:
	RenderingServer.render_loop_enabled = _drawn()
	var s = pt.ship()
	var out := {"ship": s.display_name(), "parts": s.types.size()}
	for deg in [90.0, 180.0]:
		out["D %d" % deg] = await _free(deg, true)
		out["mouse %d" % deg] = await _free(deg, false)
	await pt.click(MOUSE_BUTTON_RIGHT)
	await pt.frames(3)
	out["locked"] = pt.ctl().pilot_locked()
	await _settle(pt.ctl().pilot_face(), 40.0)
	for k in [1, 2, 3, 4]:
		var yaw_px: Vector3 = CombatShip.STANCE_FACES[k][2]
		var name := face_word(k)
		await pt.mouse(-Vector2(yaw_px.y, yaw_px.x) / pt.ctl().FACE_SENS, HAND)
		out["lock " + name] = await _settle(yaw_px, 40.0)
		await still("lock_%s" % name.to_lower().replace(" ", "_"))
		await pt.tap(KEY_R)
		out["R from " + name] = await _settle(Vector3.ZERO, 40.0)
	pt.report("armour_turns", out)
	RenderingServer.render_loop_enabled = true


## Seconds until the ship shows that pose to within 10 degrees.
func _settle(pose: Vector3, most: float) -> float:
	var s = pt.ship()
	var t0 := now()
	while now() - t0 < most:
		await pt.get_tree().physics_frame
		var t = pt.target()
		if t == null:
			return -1.0
		var d: Vector3 = s.global_basis.inverse() * (t.global_position - s.global_position).normalized()
		if d.angle_to(Basis.from_euler(pose).inverse() * Vector3.FORWARD) < deg_to_rad(10.0):
			return snappedf(now() - t0, 0.1)
	return -1.0


## Free flight: [seconds, drags] until the nose has come round that far.
func _free(deg: float, by_key: bool) -> Array:
	var s = pt.ship()
	await pt.wait(2.0)
	var was: Vector3 = -s.global_basis.z
	var turned := 0.0
	var t0 := now()
	var hands := 0
	if by_key:
		pt.key(KEY_D, true)
	while turned < deg_to_rad(deg) and now() - t0 < 60.0:
		if by_key:
			await pt.get_tree().physics_frame
		else:
			hands += 1
			await pt.mouse(Vector2(500, 0), HAND)
		var f: Vector3 = -s.global_basis.z
		turned += was.angle_to(f)
		was = f
	if by_key:
		pt.key(KEY_D, false)
	var took := snappedf(now() - t0, 0.1)
	await pt.wait(6.0)
	return [took, hands]

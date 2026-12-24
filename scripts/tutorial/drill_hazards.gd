extends "res://scripts/tutorial/drill_flying.gd"
## TRAINING: HAZARDS, a tour (vision 23 Dec 2026, specs/training-next-drills.md
## section B). A saved galaxy (hazard_map.gd): system RING has a rock ring and a dust edge, TOUR a nebula, an ion
## storm and a meteor field, TOUR_B a radiation belt and an asteroid belt. In a
## small corvette (front shield, point defence): read the map,
## go round to the ring's opening, meet a dust edge in cruise, then one stop
## per hazard. The drill moves the ship between stops; inside a stop all is
## flown, and every stop ends with the way out. Your parts can't break.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const CloudShape := preload("res://scripts/galaxy/cloud_shape.gd")
## A Pathfinder with a front shield and point defence where its scanner sat:
## the shielded presets crawl at 8 m/s with one aboard (a stop would take
## minutes), this one flies at shuttle speed.
const SHIP := {
	"name": "Pathfinder S", "category": "Training", "size": "S",
	"note": "Training: a scout corvette with a front shield and point defence.",
	"layers": {0: [
		". TbLp^fLpTb. ",
		". + + H + + . ",
		"TrSf+ h h m Tl",
		"+ + + h QaQa+ ",
		"~ + + h QaQa# ",
		"# h R + i h # ",
		"T T + + J T T ",
		"+ + . . . + + ",
	]},
}
const RING := 3             # system ids in the course's galaxy
const TOUR := 1             # nebula, ion storm, meteor field
const BELT_IN := 900.0        # m of rock between the belt stop and its opening, at least
const TOUR_B := 4           # radiation belt, asteroid belt, the star
const OFF := 250.0          # a stop starts this far outside its hazard
const STAR_OFF := 900.0     # the star leg starts this far from the surface (CAUTION at once, DANGER in ~20 s)
const LANE := 3500.0        # dust-free beyond a hazard's edge (cruise looks 2.5 km ahead)
const LOOK := 400.0         # step of the coarse search for a hazard's edge

var _star_c := Vector3.ZERO
var _star_r := 0.0
var _warn: Node = null
var _calm := false   # after the star: fires stay out until free play
var _hud: Control = null
# The stop's hazard: is this world point inside it, and which way is out.
var _inside := Callable()
var _out_dir := Vector3.ZERO
var _lane_faults := 0
var _no_exit := PackedStringArray()   # stops whose hazard has no clear way out on this map
var _exit := Vector3.ZERO
var _exit_t := -1.0
var _was_in := false
var _hit := false           # a rock struck you at this stop
var _guard := 0.0           # shields + parts a moment ago
var _drone_go := Vector3.ZERO
var _gap_out := Vector3.ZERO
var _gap_edge := Vector3.ZERO   # outer corner of the rock beside that opening
var _gap_in := Vector3.ZERO
var _gap_seen := false


func _gal() -> Node:
	return arena.get("galaxy")


func _sys() -> Dictionary:
	return _gal().system(tut.home_sys)


func _local(p: Vector3) -> Vector3:
	return p - (_sys().offset as Vector3)


func _feature(kind: String) -> Dictionary:
	for f in _sys().features:
		if str(f.kind).begins_with(kind):
			return f
	return {}


func _feature_at(f: Dictionary) -> Vector3:
	return tut.world(Gen.feature_pos(f, _gal().phenomena.clock()))


# --- Where the hazards are (the same tests the game uses) --------------------

func _in_nebula(p: Vector3) -> bool:
	return _gal().phenomena.nebula_at(p, tut.home_sys) != ""


func _in_dust(p: Vector3) -> bool:
	return Phenomena.grit_at(_sys(), _local(p), _gal().phenomena.clock())


func _in_ion(p: Vector3) -> bool:
	var f := _feature("ion_storm")
	return not f.is_empty() and CloudShape.inside(f, p - _feature_at(f))


func _in_radiation(p: Vector3) -> bool:
	for f in _sys().features:
		if str(f.kind) == "radiation_belt" and CloudShape.belt_inside(f, p - _feature_at(f)):
			return true
	return false


func _in_belt(p: Vector3) -> bool:
	return _gal().belts.in_band(tut.home_sys, _local(p))


func _in_meteors(p: Vector3) -> bool:
	return not _gal().storm_at(p, tut.home_sys).is_empty()


func _hazard_at(p: Vector3) -> String:
	for h in [["nebula", _in_nebula], ["dust", _in_dust], ["ion storm", _in_ion], ["radiation", _in_radiation], ["belt", _in_belt], ["meteors", _in_meteors]]:
		if (h[1] as Callable).call(p):
			return h[0]
	return ""


## The end guard (autoplay): the hazard your ship is in, or "".
func hazard_now() -> String:
	var s := my_ship()
	return _hazard_at(s.global_position) if s else ""


## First point outside the stop's hazard, going `dir` from `from`.
func _edge(from: Vector3, dir: Vector3, reach := 60000.0) -> Vector3:
	var d := 0.0
	while d < reach and _inside.call(from + dir * d):
		d += LOOK
	var lo := maxf(0.0, d - LOOK)
	while d - lo > 20.0:
		var m := (d + lo) * 0.5
		if _inside.call(from + dir * m):
			lo = m
		else:
			d = m
	return from + dir * d


func _open_at(p: Vector3) -> bool:
	if _hazard_at(p) != "":
		return false
	for r in arena.rocks_near(p, tut.home_sys):
		if (r[0] as Vector3).distance_to(p) < float(r[1]) + 200.0:
			return false
	return true


func _need_exit(stop: String) -> void:
	if _out_dir == Vector3.ZERO:
		push_error("hazard tour: no clear way out of the %s" % stop)
		_no_exit.append(stop)


## No dust from `mid` through the edge `e` and LANE beyond it: cruise looks that
## far ahead and stops for dust, so a way out into dust is no way out.
func _lane_free(mid: Vector3, e: Vector3, dir: Vector3) -> bool:
	var end := e.distance_to(mid) + LANE
	var d := 0.0
	while d <= end:
		if _in_dust(mid + dir * d):
			return false
		d += 200.0
	return true


## The shortest way out of the hazard from `mid` that ends in open space.
func _find_exit(mid: Vector3, dirs: Array) -> void:
	var best := INF
	_out_dir = Vector3.ZERO   # never the last stop's way out
	for d in dirs:
		var e := _edge(mid, d)
		var l := e.distance_to(mid)
		if l < best and _open_at(e + d * OFF) and _open_at(e + d * OFF * 3.0) \
				and _lane_free(mid, e, d):
			best = l
			_out_dir = d
			_exit = e


## A point well inside a cloud: its middle can be empty space between lobes.
func _heart(c: Vector3, r: float) -> Vector3:
	for k in [0.0, 0.15, 0.3, 0.45, 0.6]:
		for d in _level_dirs():
			var p: Vector3 = c + d * r * k
			if _inside.call(p) and _inside.call(p + d * 500.0) and _inside.call(p - d * 500.0):
				return p
	return c


func _level_dirs() -> Array:
	return range(16).map(func(k): return Vector3(cos(TAU * k / 16.0), 0.0, sin(TAU * k / 16.0)))


## The way out from where you are now (lobes turn and storms drift, so it is
## looked up again twice a second).
func _way_out() -> Variant:
	var s := my_ship()
	if s == null or _out_dir == Vector3.ZERO:
		return null
	var now := Defs.game_time()
	if now - _exit_t > 0.5 or now < _exit_t:
		_exit_t = now
		_exit = _edge(s.global_position, _out_dir)
	return _exit + _out_dir * OFF


var _seen_t := -1.0
var _seen_in := false
var _seen_haz := ""

## Cloud tests are costly: your ship's place is tested five times a second.
func _look_now() -> void:
	var s := my_ship()
	var now := Defs.game_time()
	if s == null or (_seen_t >= 0.0 and absf(now - _seen_t) < 0.2):
		return
	_seen_t = now
	_seen_in = _inside.is_valid() and bool(_inside.call(s.global_position))
	_seen_haz = "" if _seen_in else hazard_now()


func _in_now() -> bool:
	_look_now()
	return _seen_in


## Out: past the edge and in no other hazard either.
func _clear_now() -> bool:
	return _was_in and not _in_now() and _seen_haz == ""


# --- Stops -------------------------------------------------------------------

func setup_host() -> void:
	var old := my_ship()
	if old == null:
		return
	var s := spawn("me", old.team, SHIP, tut.world(Vector3.ZERO), 0.0, true)
	if s == null:
		return
	place(s, old.global_position + Vector3(0, 0, -150).rotated(Vector3.UP, old.rotation.y))
	arena.request_seat(s.ship_id, "helm")
	_ring_start()


## The ship whole, full and at rest at a point, nose on `look`.
func _stop_at(pos: Vector3, look: Vector3) -> void:
	if tut.autoplay:
		print("[tour] stop at %s, hazard there '%s', edge %.0f m away" % [_local(pos).round(), _hazard_at(pos), pos.distance_to(_exit)])
	var s := my_ship()
	if s == null:
		return
	place(s, pos)
	s.velocity = Vector3.ZERO
	s.cruise_state = 0
	s.cruise = false
	s.set_meta("pulse_t", 0.0)
	var d := look - pos
	s.rotation = Vector3(asin(clampf(d.normalized().y, -1.0, 1.0)), atan2(-d.x, -d.z), 0.0)
	if ctl() and ctl().has_method("_set_heading_from"):
		ctl()._set_heading_from(s)
	s.fires = {}
	for i in s.types.size():
		if not s.ghost[i] and s.max_hp[i] > 0.0:
			if s.hp[i] < s.max_hp[i]:
				s.set_module_hp.rpc(i, s.max_hp[i])
			s.ion_t[i] = 0.0
			s.store[i] = s.store_max[i]
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = s.arc_max(a)
	_was_in = false
	_hit = false
	_guard = 0.0
	_exit_t = -1.0
	_seen_t = -1.0


func _look_star() -> void:
	var st: Array = _gal().phenomena.stars(_sys())
	if not st.is_empty():
		_star_c = tut.world(st[0][0])
		_star_r = float(st[0][1].r)


## Is there dust on the straight way from `p` to the star? The step after the
## ring needs it: the disc keeps its dust off some of these lines.
func _dust_to_star(p: Vector3) -> bool:
	var way := _star_c - p
	var far: float = minf(way.length() - _star_r, 40000.0)
	var d := 0.0
	while d < far:
		if _in_dust(p + way.normalized() * d):
			return true
		d += 200.0
	return false


## Outside the rock ring, a little to the side of an opening. The opening
## whose way in stays clear of worlds and meteors is taken, with dust behind it.
func _ring_start() -> void:
	tut.home_sys = RING
	_look_star()
	var f: Dictionary = {}
	for x in _sys().features:
		if x.get("disc_ring", false):
			f = x
	if f.is_empty():
		push_error("hazard tour: no rock ring in system %d" % RING)
		return
	var arcs: Array = f.arcs
	for k in arcs.size():
		var a0: float = float(arcs[k][0]) + float(arcs[k][1])
		var gap: float = fposmod(float(arcs[(k + 1) % arcs.size()][0]) - a0, TAU)
		var mid := a0 + gap * 0.5
		var dir := Vector3(cos(mid), 0.0, sin(mid))
		_gap_out = tut.world(dir * (float(f.radius) + 2500.0))
		_gap_in = tut.world(dir * (float(f.inner) - 4000.0))
		var side := Vector3(cos(mid + gap * 0.5 + 0.05), 0.0, sin(mid + gap * 0.5 + 0.05))
		var ok := true
		for r in range(12):
			var p: Vector3 = tut.world(dir * lerpf(35000.0, float(f.radius) + 3000.0, r / 11.0))
			if _in_meteors(p):
				ok = false
			for pl in _sys().planets:
				if tut.world(pl[0]).distance_to(p) < float(pl[1]) * 4.0:
					ok = false
		if ok and _dust_to_star(_gap_in):
			_gap_edge = tut.world(Vector3(cos(mid + gap * 0.5), 0.0, sin(mid + gap * 0.5)) * float(f.radius))
			_stop_at(tut.world(side * (float(f.radius) + 3000.0)), _gap_out)
			return
	push_error("hazard tour: no clear opening with dust between it and the star")
	_no_exit.append("ring")


func _rho() -> float:
	var l := _local(my_ship().global_position)
	return Vector2(l.x, l.z).length()


func _through_ring() -> bool:
	return my_ship() != null and _rho() < Vector2(_local(_gap_in).x, _local(_gap_in).z).length() + 2500.0


## The opening's mouth first, then its inner end.
func _gap_mark() -> Vector3:
	var s := my_ship()
	if s and s.global_position.distance_to(_gap_out) < 3500.0:
		_gap_seen = true
	return _gap_in if _gap_seen else _gap_out


func _dust_stopped() -> bool:
	var s := my_ship()
	return s != null and (s.has_meta("dust_brake") or s.jump_note == ShipSystems.dust_note())


## Along the dust's edge and a little outward: the way round.
func _way_round() -> Vector3:
	var s := my_ship()
	var out: Vector3 = s.global_position - _star_c
	out.y = 0.0
	out = out.normalized()
	return s.global_position + (out.rotated(Vector3.UP, 1.1)) * 9000.0


func _nebula_start() -> void:
	tut.home_sys = TOUR
	_look_star()
	_inside = _in_nebula
	var f := _feature("nebula")
	_find_exit(_heart(_feature_at(f), float(f.radius)), _level_dirs())
	_need_exit("nebula")
	_stop_at(_exit + _out_dir * OFF, _exit)


## A drone just ahead in the murk; it drifts off deeper and is swallowed.
func _nebula_drone() -> void:
	var s := my_ship()
	var p: Vector3 = s.global_position - _out_dir * 380.0
	# Nobody's foe (a trader's team): your gunner would spend his rockets on it.
	var d := spawn("drone", 9, DRONE, p, _face_me(p))
	if d:
		_drone_go = -_out_dir * 45.0


func _drone_lost() -> bool:
	var d := ship_of("drone")
	var s := my_ship()
	return d == null or s == null or (tut._t_step > 3.0 and s.global_position.distance_to(d.global_position) > Phenomena.EMISSION_SIGHT + 40.0)


func _drone_away() -> void:
	_drone_go = Vector3.ZERO
	var d := ship_of("drone")
	if d:
		d.velocity = Vector3.ZERO
		_gal().place(d, 2, _gal().to_world(2, Vector3(0.0, 9000.0, 60000.0)))


func _ion_start() -> void:
	tut.home_sys = TOUR
	_drone_away()
	_inside = _in_ion
	var f := _feature("ion_storm")
	_find_exit(_heart(_feature_at(f), float(f.radius)), _level_dirs())
	_need_exit("ion storm")
	_stop_at(_exit + _out_dir * OFF, _exit)


## A part the ship bar names is switched off (hull tiles get hit too, unseen).
func _ion_off() -> bool:
	var s := my_ship()
	if s:
		for i in s.ion_t.size():
			if s.ion_t[i] > 0.0 and Defs.family(s.types[i]) in ["helm", "thruster", "laser", "shield", "reactor", "cargo", "medbay", "pd"]:
				return true
	return false


var _rad_mid := Vector3.ZERO
var _rad_world := Vector3.ZERO

## Where the "YOU are in ..." plate stands now (it steps down for a notice).
func _you_plate() -> Array:
	var w := get_viewport().get_visible_rect().size.x
	for r: Rect2 in Clarity._extra + Clarity._extra_prev:
		if absf(r.get_center().x - w * 0.5) < 3.0 and r.size.x > 200.0 and r.position.y > 150.0 and r.end.y < 300.0:
			return [r.position.x, r.position.y - 2.0, r.end.x, r.end.y + 2.0]
	return [495, 191, 785, 223]


## The sheet's still: one of the two lasers hit (a strike picks any part).
func _ion_pose() -> void:
	var s := my_ship()
	for i in s.types.size():
		if Defs.family(s.types[i]) == "laser" and s.hp[i] > 0.0:
			ShipSystems.ion(s, i, 6.0)
			break
	await wait(0.4)


## The sheet's still: in the middle of the belt, its world ahead, a quarter
## of the shield gone (the crossing itself is over in a few frames).
func _rad_pose() -> void:
	var s := my_ship()
	_stop_at(_rad_mid, _rad_world)
	for k in 2:
		for a in s.shield_arc_hp.size():
			s.shield_arc_hp[a] = s.arc_max(a) * 0.76
		await wait(0.5)
		place(s, _rad_mid)
	await frames(2)


## A straight line through the belt that stays clear of the world inside it.
func _radiation_start() -> void:
	tut.home_sys = TOUR_B
	_inside = _in_radiation
	var f := _feature("radiation_belt")
	var c := _feature_at(f)
	_look_star()
	var side: Vector3 = (c - _star_c).normalized()
	var near := INF
	for pl in _sys().planets:
		var d: float = tut.world(pl[0]).distance_to(c)
		if d > 500.0 and d < near:
			near = d
			side = c - tut.world(pl[0])
	side.y = 0.0
	side = side.normalized()
	var along := side.cross(Vector3.UP)
	var mid := c + side * lerpf(float(f.inner), float(f.radius), 0.75)
	_out_dir = along
	_rad_mid = mid
	_rad_world = c
	var from := _edge(mid, -along)
	_stop_at(from - along * OFF, mid)


## Among the boulders near the broken end of an arc, facing along the belt:
## the standing rock reaches past the plane limit, so an opening is the way.
func _belt_start() -> void:
	tut.home_sys = TOUR_B
	_inside = _in_belt
	var f := _feature("belt")
	var s := my_ship()
	# Of all such places the one with the most boulders in view ahead.
	var most := 0
	var at := Vector3.ZERO
	for arc in f.get("arcs", []):
		for end in [[float(arc[0]), -1.0], [float(arc[0]) + float(arc[1]), 1.0]]:
			for back in range(4, 12):
				var a: float = end[0] - end[1] * back * BELT_IN * 0.25 / float(f.mid)
				var dir := Vector3(cos(a), 0.0, sin(a))
				var along: Vector3 = Vector3(-sin(a), 0.0, cos(a)) * float(end[1])
				var p: Vector3 = tut.world(dir * float(f.mid))
				if _hazard_at(p) != "belt" or not _roomy(p, s.radius + 60.0):
					continue
				var rocks: int = _gal().belts.near(tut.home_sys, _local(p + along * 500.0), 500.0).size()
				if rocks <= most:
					continue
				var e := _edge(p, along)
				if e.distance_to(p) < BELT_IN * 0.8 or e.distance_to(p) > BELT_IN * 3.0 or not _open_at(e + along * OFF):
					continue
				most = rocks
				at = p
				_out_dir = along
				_exit = e
	if most > 0:
		_stop_at(at, at + _out_dir * 100.0)
		_was_in = true
		if tut.autoplay:
			print("[tour] %d boulders ahead, the opening is %.0f m off" % [most, _exit.distance_to(at)])
		return
	push_error("hazard tour: no way out of the belt")
	_no_exit.append("asteroid belt")


## No boulder closer than this to a point.
func _roomy(p: Vector3, room: float) -> bool:
	for r in _gal().belts.near(tut.home_sys, _local(p), 700.0):
		if tut.world(r[0]).distance_to(p) - float(r[1]) < room:
			return false
	return true


func _meteor_start() -> void:
	tut.home_sys = TOUR
	_inside = _in_meteors
	if tut.autoplay:
		_lane_check()
	_meteor_exit()
	_need_exit("meteor field")
	if _out_dir != Vector3.ZERO:
		_stop_at(_exit + _out_dir * OFF, _exit)


func _meteor_exit() -> void:
	_out_dir = Vector3.ZERO
	for f in _sys().storms:
		var c: Vector3 = tut.world(f.pos)
		if _in_nebula(c) or _in_dust(c):
			continue
		_find_exit(_heart(c, float(f.radius)), _level_dirs())
		return


## Test: the field turns and the way out with it. At every moment of five
## minutes there is one, and no dust in it (one start in eight led into dust
## and cruise would not go, 23 Dec).
func _lane_check() -> void:
	var r: Node = arena.match_rules
	var keep: float = r.clock
	for c in range(0, 300, 12):
		r.clock = float(c)
		_meteor_exit()
		if _out_dir == Vector3.ZERO or not _lane_free(_exit, _exit, _out_dir):
			_lane_faults += 1
	r.clock = keep
	print("[hazards] ways out of the meteor field that lead into dust: %d of 25" % _lane_faults)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	for stop in _no_exit:
		out.append("end/no clear way out of the %s: the map changed, see hazard_map.gd" % stop)
	if _lane_faults > 0:
		out.append("end/%d of 25 ways out of the meteor field lead into dust" % _lane_faults)
	return out


## The star's open side: no nebula between you and it.
func _star_leg() -> void:
	tut.home_sys = TOUR_B
	_look_star()
	for d in _level_dirs():
		var p: Vector3 = _star_c + d * (_star_r + STAR_OFF)
		if _open_at(p) and _open_at(p + d * 3000.0):
			_stop_at(p, _star_c)
			return


## Parked in open space by the gate home: the drill ends outside every hazard.
func _home_stretch() -> void:
	_put_out()
	var s := _sys()
	for to in s.jumps:
		var g: Vector3 = tut.world(s.jumps[to])
		var p := g - (g - _star_c).normalized() * 1500.0
		if _open_at(p):
			_stop_at(p, _star_c)
			return


func _to_star() -> float:
	return my_ship().global_position.distance_to(_star_c) - _star_r


## Host, every tick: were you in the hazard, did a rock strike.
func _watch() -> void:
	var s := my_ship()
	if s == null or tut.lesson != self or not _inside.is_valid():
		return
	if not _in_now():
		return
	_was_in = true
	var g: float = s.shield_hp
	for h in s.hp:
		g += h
	if g < _guard - 3.0:
		_hit = true
	_guard = g


## The warning plate's level (body_warn): -1 none, 0 note, 1 CAUTION, 2 DANGER.
func _warn_level() -> int:
	if _warn == null or not is_instance_valid(_warn):
		for n in get_tree().root.find_children("*", "Control", true, false):
			var sc = n.get_script()
			if sc and str(sc.resource_path).ends_with("body_warn.gd"):
				_warn = n
				break
	if _warn == null:
		return -1
	var w: Dictionary = _warn.get("_w")
	return int(w.get("level", -1)) if not w.is_empty() else -1


## The last card but one: what the star's heat did (QA r11: the drill names
## the fire and puts it out), then black holes.
func _burn_report() -> void:
	var s := my_ship()
	var burning := {}
	if s:
		var tiles: Dictionary = Interior.tiles(s)
		for t in s.fires:
			for i in tiles.get(t, []):
				burning[Interior.part_name(s.types[i])] = true
	var t := "They pull you in, and past the edge a ship is gone. Go wide round them."
	if not burning.is_empty():
		t = "The star set your ship on fire (**%s**); this time it's put out for you. Black holes are worse: they pull you in, and past the edge a ship is gone. Go wide round them." % ", ".join(burning.keys())
	tut.step()["text"] = t
	_home_stretch()


func _put_out() -> void:
	var s := my_ship()
	if s == null:
		return
	_calm = true
	s.fires = {}
	for i in s.types.size():
		if not s.ghost[i] and s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i]:
			s.set_module_hp.rpc(i, s.max_hp[i])


## The star's heat can relight a fire after the clear: keep them out while
## the closing cards read, hand the ship back as it is in free play.
## QA r15: a slower player sat near the star after the cards and the heat
## relit CARGO under the "Drill done" panel: fires stay out until that panel
## is closed (the drill hands the ship back whole and the fire out).
func tick(delta: float) -> void:
	_watch()
	if _drone_go != Vector3.ZERO and ship_of("drone"):
		ship_of("drone").global_position += _drone_go * delta
	if not _calm or tut == null:
		return
	if tut.free_play and not (tut.hud and tut.hud._done_panel and tut.hud._done_panel.visible):
		return
	var s := my_ship()
	if s and not s.fires.is_empty():
		s.fires = {}
	# QA r16: behind the done panel rocks kept chipping the hull (CARGO went
	# orange): the drill hands the ship back whole, parked, until it closes.
	if s:
		s.velocity = Vector3.ZERO
		for i in s.types.size():
			if not s.ghost[i] and s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i]:
				s.set_module_hp.rpc(i, s.max_hp[i])


# --- Autoplay ----------------------------------------------------------------

func _maps() -> int:
	if _hud == null or not is_instance_valid(_hud):
		for n in get_tree().root.find_children("*", "Control", true, false):
			var sc = n.get_script()
			if sc and str(sc.resource_path).ends_with("galaxy_hud.gd"):
				_hud = n
				break
	return int(_hud.get("map_mode")) if _hud else -1


func _press_map_until(mode: int) -> void:
	await until(func():
		if _maps() != mode:
			tap(KEY_M)
		return _maps() == mode, 10.0)
	await wait(2.0)


## Cruise toward a live point until cond: only while on course, let go `stop`
## seconds of speed short of it.
func _cruise_to(at: Callable, cond: Callable, limit: float, stop := 1.6) -> void:
	key(KEY_W, true)
	await until(func():
		var p: Vector3 = at.call()
		aim_step(p)
		key(Keybinds.key("cruise"), _nose_to(p) < 0.2 and my_ship().global_position.distance_to(p) > _speed() * stop)
		return cond.call(), limit)
	key(Keybinds.key("cruise"), false)
	key(KEY_W, false)


## Come round first, engines off, then fly out. A target dead behind stalls
## the stick, so the turn goes by way of a point off to the side.
func _leave(cruise := false) -> void:
	await until(func():
		var p: Vector3 = _way_out()
		if _nose_to(p) > 2.2:
			var s := my_ship()
			p = s.global_position + s.global_basis.x * 1000.0
		aim_step(p)
		var on := _nose_to(_way_out()) < 0.5
		key(KEY_W, on)
		if cruise:
			key(Keybinds.key("cruise"), on)
		return _clear_now(), 120.0)
	key(Keybinds.key("cruise"), false)
	key(KEY_W, false)


func _fly_to(p: Variant, cond: Callable, limit: float, speed_cap := INF) -> void:
	await until(func():
		if p != null:
			aim_step(p)
		key(KEY_W, _speed() < speed_cap)
		return cond.call(), limit)
	key(KEY_W, false)


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "HAZARDS",
			"text": "Every hazard has a label: **NAME · what it does**. Read it before you go in. Your ship has a front shield, and its parts can't break in this drill."},
		{"id": "map", "sheet": 1.5, "sheet_out": [{"to": "hazards/map", "box": [345, 125, 770, 415], "ring": [445, 354, 21]}], "text": "{M}: the **system map**. Grey is a ring of rock, brown is dust. Find the ring's **openings**.",
			"check": func(): return _maps() == 1 and tut._t_step > 3.0,
			"solve": func(): await _press_map_until(1)},
		{"id": "close", "text": "Close the map ({M} twice).",
			"check": func(): return _maps() == 0,
			"solve": func(): await _press_map_until(0)},
		{"id": "ring", "sheet": 1.0, "sheet_pre": func(): await sheet_cam(_gap_edge, _gap_out, 5000.0), "sheet_post": sheet_cam_off, "sheet_out": [], "text": "Cruise crawls inside the rock. Go **round to the opening** and through it: {W} + {CRUISE}.",
			"check": _through_ring,
			"marker": _gap_mark, "label": "OPENING",
			"hint": "Point at the marker first: cruise turns wide. Let go of {CRUISE} before you turn.",
			"solve": func(): await _cruise_to(_gap_mark, _through_ring, 300.0), "limit": 320.0},
		{"id": "dust", "sheet": 0.1, "sheet_keep": ["keys"], "sheet_out": [{"to": "hazards/dust", "box": [36, 266, 516, 480], "above": [304, 590, 816, 628]}], "sheet_pre": func(): await until(_dust_stopped, 200.0), "text": "Keep cruising toward the star. Dust lies ahead: cruise **stops at its edge**, because grit hurts at speed.",
			"check": _dust_stopped,
			"marker": func(): return _star_c, "label": "STAR",
			"solve": func(): await _cruise_to(func(): return _star_c, _dust_stopped, 200.0), "limit": 220.0},
		{"id": "round", "text": "Take the way round. The **CLEAR WAY** arrow points to it: turn there and cruise again.",
			"check": func(): return tut._t_step > 2.0 and my_ship().cruise_state == 2 and not _dust_stopped(),
			"hint": "In dust under 40 m/s is safe, but slow.",
			"solve": func():
				var p := _way_round()
				await _cruise_to(func(): return p, func(): return my_ship().cruise_state == 2 and not _dust_stopped(), 120.0),
			"limit": 140.0},
		{"id": "tour", "card": true, "title": "ONE HAZARD AT A TIME", "enter": _nebula_start,
			"text": "Next: five hazards, then the star. The drill moves you from one to the next. Go in, see what it does, then **leave by the nearest edge**: the **CLEAR WAY** arrow shows it."},
		{"id": "neb_in", "text": "A **nebula**. Fly in: {W}.",
			"check": func(): return _was_in,
			"marker": func(): return _exit - _out_dir * 200.0, "label": "",
			"solve": func(): await _fly_to(_exit - _out_dir * 600.0, func(): return _was_in, 60.0), "limit": 80.0},
		{"id": "neb_lost", "sheet": 0.1, "sheet_out": [{"to": "finding/nebula", "box": [460, 185, 820, 365]}], "sheet_keep": ["labels", "notice"], "sheet_pre": func(): await until(func(): return ship_of("drone") and my_ship().global_position.distance_to(ship_of("drone").global_position) > Phenomena.EMISSION_SIGHT - 30.0, 30.0), "enter": _nebula_drone, "text": "Watch the drone ahead: past 600 m the nebula **hides** it. It hides you just as well.",
			"check": _drone_lost,
			"marker": func(): return ship_of("drone").global_position if ship_of("drone") and not _drone_lost() else null, "label": "DRONE",
			"solve": func(): await until(_drone_lost, 30.0)},
		{"id": "neb_out", "text": "Leave by the nearest edge: follow **CLEAR WAY**.", "check": _clear_now, "way": ["out of the nebula", _way_out],
			"solve": _leave, "limit": 140.0},
		{"id": "ion_in", "sheet": 0.1, "sheet_pre": func(): await until(func(): return _was_in, 90.0), "sheet_moment": _ion_pose, "sheet_out": func(): return [{"to": "hazards/ion", "box": [16, 572, 292, 672], "above": _you_plate()}], "enter": _ion_start, "text": "An **ion storm**. Fly in and wait for the lightning: it switches parts off.",
			"check": func(): return _was_in and _ion_off(),
			"marker": func(): return null if _was_in else _exit - _out_dir * 300.0, "label": "",
			"hint": "The ship bar, bottom left, says OFF.",
			"solve": func(): await _fly_to(_exit - _out_dir * 1500.0, func(): return _was_in and _ion_off(), 90.0), "limit": 110.0},
		{"id": "ion_out", "text": "**OFF**: the storm switched that part off. Get out, and it comes back by itself.",
			"check": func(): return _clear_now() and not _ion_off(), "way": ["out of the ion storm", _way_out],
			"solve": func():
				await _leave()
				await until(func(): return not _ion_off(), 20.0),
			"limit": 160.0},
		{"id": "met_in", "sheet": 1.0, "sheet_hide": ["aim"], "sheet_out": [{"to": "hazards/rocks", "box": [510, 235, 870, 595], "pair": ["ring", [445, 20, 825, 400]], "caption_size": 28, "captions": ["use the opening", "cruise out"]}], "enter": _meteor_start, "text": "A **meteor field**. Fly in until a rock hits you.",
			"check": func(): return _hit,
			"marker": func(): return null if _was_in else _exit - _out_dir * 300.0, "label": "",
			"solve": func(): await _fly_to(_exit - _out_dir * 1500.0, func(): return _hit, 90.0), "limit": 110.0},
		{"id": "met_out", "text": "Rocks keep coming, and the field turns with you in it. Shields only buy time. Turn round and **cruise out**: {W} + {CRUISE}.",
			"check": _clear_now, "way": ["out of the meteor field", _way_out],
			"solve": func(): await _leave(true), "limit": 140.0},
		{"id": "rad", "sheet": 3.0, "sheet_hide": ["aim"], "sheet_moment": _rad_pose, "sheet_out": func(): return [{"to": "hazards/radiation", "box": [440, 345, 850, 540], "above": _you_plate()}], "enter": _radiation_start, "text": "A **radiation belt** drains shields, then hurts your crew. Cross it fast: {W} + {CRUISE}, out the far side.",
			"check": _clear_now, "way": ["out of the radiation belt", _way_out],
			"solve": func(): await _cruise_to(_way_out, _clear_now, 120.0, 0.0), "limit": 140.0},
		{"id": "belt", "enter": _belt_start, "text": "You're in an **asteroid belt**: ore to mine, but cruise crawls and there is no way over it. Leave by the **opening**: {W} + {CRUISE}.",
			"check": _clear_now, "way": ["out of the asteroid belt", _way_out],
			"solve": func(): await _leave(true), "limit": 140.0},
		{"id": "star", "text": "The **star**. Fly toward it and watch the plate at the top: **CAUTION**, then **DANGER**.",
			"enter": _star_leg,
			# Flown some first: the move here reads as a huge closing speed
			# for a frame, which would trip the plate at once.
			"check": func(): return _warn_level() >= 2 and _to_star() < STAR_OFF - 150.0,
			"marker": func(): return _star_c, "label": "STAR",
			"hint": "Stars burn what comes close and kill on touch. The plate counts the distance down.",
			"solve": func(): await _fly_to(_star_c, func(): return _warn_level() >= 2 and _to_star() < STAR_OFF - 150.0, 120.0), "limit": 140.0},
		{"id": "away", "sheet": 0.3, "sheet_hide": ["aim"], "sheet_out": [{"to": "hazards/away", "box": [436, 184, 846, 390]}], "text": "Close enough. Turn round and **cruise away** until the warning is gone: {W} + {CRUISE}.",
			"check": func(): return _warn_level() < 1 and _to_star() > 1300.0,
			"solve": func():
				var s := my_ship()
				var away: Vector3 = _star_c + (s.global_position - _star_c) * 5.0
				await until(func():
					# Dead behind stalls the stick: come round by the side.
					var p: Vector3 = away if _nose_to(away) < 2.2 else s.global_position + s.global_basis.x * 1000.0
					aim_step(p)
					key(KEY_W, _nose_to(away) < 0.5)
					key(Keybinds.key("cruise"), _nose_to(away) < 0.3)
					return _warn_level() < 1 and _to_star() > 1300.0, 120.0)
				key(Keybinds.key("cruise"), false)
				key(KEY_W, false),
			"limit": 140.0},
		{"id": "holes", "card": true, "title": "BLACK HOLES", "enter": _burn_report,
			"text": "They pull you in."},
		{"id": "end", "card": true, "title": "CHOOSE YOUR WAY",
			"text": "Read the label, feel the effect, choose: **go round, go slow, or go shielded**. Two sound alike: **RADIATION** drains shields, then hurts crew. **STAR GLARE**, near a hot star, never hurts crew."},
	]

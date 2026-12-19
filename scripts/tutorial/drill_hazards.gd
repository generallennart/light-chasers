extends "res://scripts/tutorial/drill_flying.gd"
## TRAINING: SPACE AND HAZARDS (G 2026-12-18; vision moved it up: G's v0.15
## playtest went wrong here). In your Gleaner, home system: read a hazard's
## label, fly slowly into a dust cloud and out again, then toward the star
## until the warning plate calls CAUTION, and away. Your parts can't break
## (drill floor). About five minutes (reading pace).

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const CloudShape := preload("res://scripts/galaxy/cloud_shape.gd")
const CLOUD_KINDS := ["dust", "nebula_emission", "nebula_dark", "nebula_ion"]
const SLOW := 25.0          # m/s: under the grit speed (Phenomena.GRIT_SPEED 40)
const CLOUD_OFF := 500.0    # start this far outside the cloud's edge
const STAR_OFF := 1800.0    # the star leg starts this far from the surface

var _cloud: Dictionary = {}
var _star_c := Vector3.ZERO
var _star_r := 0.0
var _warn: Node = null
var _calm := false   # after the burn card: fires stay out until free play
var _lobe := Vector3.ZERO   # the biggest lobe's centre, relative to the cloud


func _gal() -> Node:
	return arena.get("galaxy")


func _sys() -> Dictionary:
	return _gal().system(tut.home_sys)


## The cloud the drill uses: a dust cloud if the home system has one, else
## any nebula; null when it has none (the cloud steps then just pass).
func _pick_cloud() -> void:
	var best := {}
	for f in _sys().features:
		if str(f.kind) in CLOUD_KINDS and (best.is_empty() or (f.kind == "dust" and best.kind != "dust")):
			best = f
	_cloud = best


func _cloud_centre() -> Variant:
	if _cloud.is_empty():
		return null
	return _gal().to_world(tut.home_sys, Gen.feature_pos(_cloud, _gal().phenomena.clock()))


## Where the drill flies: the middle of the cloud's biggest lobe (the
## bounding sphere's centre can be empty space).
func _cloud_aim() -> Variant:
	var c = _cloud_centre()
	return null if c == null else (c as Vector3) + _lobe


func _in_cloud() -> bool:
	var c = _cloud_centre()
	if c == null:
		return true
	var local: Vector3 = my_ship().global_position - (c as Vector3)
	return CloudShape.inside(_cloud, local)


func _cloud_name() -> String:
	return {"dust": "DUST CLOUD", "nebula_emission": "GLOWING NEBULA", "nebula_dark": "DARK NEBULA", "nebula_ion": "ION STORM"}.get(str(_cloud.get("kind", "")), "CLOUD")


## Start outside the cloud, nose roughly away (the first step turns you).
func setup_host() -> void:
	_pick_cloud()
	var st: Array = _gal().phenomena.stars(_sys())
	if not st.is_empty():
		_star_c = _gal().to_world(tut.home_sys, st[0][0])
		_star_r = float(st[0][1].r)
	var s := my_ship()
	var c = _cloud_centre()
	if s == null or c == null:
		return
	var big := 0.0
	for l in CloudShape.lobes(_cloud):
		var b: Basis = l.b
		var size: float = b.x.length() * b.y.length() * b.z.length()
		if not l.wisp and size > big:
			big = size
			_lobe = l.c
	var mid: Vector3 = (c as Vector3) + _lobe
	# Side-on to the star, so the star isn't right behind the cloud.
	var out: Vector3 = mid - _star_c
	out.y = 0.0
	out = out.normalized().rotated(Vector3.UP, PI * 0.5)
	# March out from the lobe's middle to where the cloud really ends.
	var edge := 0.0
	while edge < float(_cloud.radius) * 2.0 and CloudShape.inside(_cloud, _lobe + out * edge):
		edge += 20.0
	place(s, mid + out * (edge + CLOUD_OFF))
	s.velocity = Vector3.ZERO


func _star_leg() -> void:
	var s := my_ship()
	var away: Vector3 = s.global_position - _star_c
	away.y = 0.0
	place(s, _star_c + away.normalized() * (_star_r + STAR_OFF))
	s.velocity = Vector3.ZERO


func _to_star() -> float:
	return my_ship().global_position.distance_to(_star_c) - _star_r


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


## The warning plate (body_warn draws it top centre, under the tutor card).
func _plate_rect() -> Array:
	var vs: Vector2 = get_viewport().get_visible_rect().size
	return [Rect2(vs.x * 0.5 - 190.0, vs.y * 0.27, 380.0, 44.0)]


## What the heat did, in words: the parts on fire, then the hurt ones.
func _burn_report() -> void:
	var s := my_ship()
	var burning := {}
	var hurt := {}
	if s:
		var tiles: Dictionary = Interior.tiles(s)
		for t in s.fires:
			for i in tiles.get(t, []):
				burning[Interior.part_name(s.types[i])] = true
		for i in s.types.size():
			if s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * 0.98 and not s.ghost[i]:
				hurt[Interior.part_name(s.types[i])] = true
	var t := ""
	if not burning.is_empty():
		t = "The heat set your ship on fire: **%s**. " % ", ".join(burning.keys())
	elif not hurt.is_empty():
		t = "The heat hurt your **%s**. " % ", ".join(hurt.keys())
	else:
		t = "You kept clear: no harm done. "
	t += "Fires spread and break parts: stand up and hold {FIX} at them (CREW AND REPAIRS). This time they're put out and fixed for you."
	tut.step()["text"] = t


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
func tick(_delta: float) -> void:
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


func _fly_to(p: Variant, cond: Callable, limit: float, speed_cap := INF) -> void:
	await until(func():
		if p != null:
			aim_step(p)
		key(KEY_W, _speed() < speed_cap)
		return cond.call(), limit)
	key(KEY_W, false)


## Sheet stills only (never in play): the ship parked outside a meteor
## field and an asteroid belt of the home system, facing it, so the AT A
## GLANCE sheet shows each with its label. Null when the system has none.
func _storm_spot() -> Variant:
	var st: Array = _sys().get("storms", [])
	if st.is_empty():
		return null
	var f: Dictionary = st[0]
	var c: Vector3 = _gal().to_world(tut.home_sys, f.pos)
	var out: Vector3 = c - _star_c
	out.y = 0.0
	out = out.normalized().rotated(Vector3.UP, 0.6)
	return [c + out * float(f.radius) * 1.25 + Vector3.UP * float(f.radius) * 0.12, c]


func _belt_spot() -> Variant:
	for f in _sys().features:
		if str(f.kind) != "belt":
			continue
		var star: Vector3 = _gal().to_world(tut.home_sys, f.pos)
		for k in 24:
			var a := TAU * k / 24.0
			var dir := Vector3(cos(a), 0.0, sin(a))
			if BeltField.arc_k(f, dir * float(f.mid)) < 0.6:
				continue
			var on: Vector3 = star + dir * float(f.mid)
			return [on + dir * (float(f.width) * 0.5 + 900.0) + Vector3.UP * 220.0, on]
	return null


## Inside the system's first nebula (its biggest lobe), for the finding
## sheet's NEBULAE picture.
func _nebula_spot() -> Variant:
	for f in _sys().features:
		if not str(f.kind).begins_with("nebula"):
			continue
		var c: Vector3 = _gal().to_world(tut.home_sys, Gen.feature_pos(f, _gal().phenomena.clock()))
		var big := 0.0
		var mid := c
		for l in CloudShape.lobes(f):
			var b: Basis = l.b
			var size: float = b.x.length() * b.y.length() * b.z.length()
			if not l.wisp and size > big:
				big = size
				mid = c + l.c
		return [mid, mid + (mid - _star_c).normalized().rotated(Vector3.UP, 1.2) * 500.0]
	return null


## Where the sheet-only stills go (boxes on the 1280x720 still).
const SHEET_OUT := {
	"meteor": [{"to": "hazards/out", "box": [250, 225, 665, 440]}, {"to": "hazards/meteor", "box": [380, 292, 800, 545]}],
	"nebula": [{"to": "finding/nebula", "box": [470, 185, 810, 530]}],
}


var _posed := false


func _pose_at(spot: Variant) -> void:
	_posed = false
	var s := my_ship()
	if spot == null or s == null:
		_posed = true
		return
	place(s, spot[0])
	s.velocity = Vector3.ZERO
	var d: Vector3 = spot[1] - spot[0]
	s.rotation = Vector3(0.0, atan2(-d.x, -d.z), 0.0)
	await wait(4.0)
	_posed = true


func _sheet_only() -> Array:
	if tut.sheet_shots == "":
		return []
	var out := []
	for sp in [["meteor", _storm_spot], ["belt", _belt_spot], ["nebula", _nebula_spot]]:
		var f: Callable = sp[1]
		out.append({"id": sp[0], "sheet": 3.0, "sheet_keep": ["labels", "notice"], "text": "", "sheet_out": SHEET_OUT.get(sp[0], []),
			"enter": func(): _pose_at(f.call()),
			"check": func(): return _posed,
			"solve": func(): await until(func(): return _posed, 30.0), "limit": 40.0})
	return out


func steps() -> Array:
	return _steps_play() + _sheet_only()


func _steps_play() -> Array:
	return [
		{"id": "intro", "card": true, "title": "SPACE AND HAZARDS",
			"text": "Space isn't empty: clouds slow and blind you, belts and fields throw rocks, stars burn. Every hazard has a label that says what it does. Your parts can't break in this drill."},
		{"id": "label", "sheet_out": [{"box": [575, 180, 995, 285]}], "sheet": 1.5, "sheet_keep": ["labels"], "text": "Turn to the cloud and read its label: **NAME · what it does**.",
			"sheet_focus": func(): return [[_cloud_aim(), -1.0]],
			"check": func(): return _cloud_aim() == null or _nose_to(_cloud_aim()) < 0.2,
			"marker": func(): return _cloud_aim(), "label": "",
			"hint": "Labels outrank names on screen: a hazard's line always shows.",
			"solve": func(): await until(func(): aim_step(_cloud_aim()); return _nose_to(_cloud_aim()) < 0.12, 20.0)},
		{"id": "into", "text": "Fly in **slowly** ({W}, tap it): in dust, grit hurts at speed.",
			"check": _in_cloud,
			"hint": "Inside a cloud you see less, scanners reach less, and cruise won't build up.",
			"solve": func(): await _fly_to(_cloud_aim(), _in_cloud, 120.0, SLOW), "limit": 140.0},
		{"id": "out", "sheet_out": [], "sheet": 1.0, "text": "Now back out the way you came.",
			"sheet_focus": func(): return [[Clarity.own_ship_rect, -1]],
			"check": func(): return not _in_cloud(),
			"solve": func():
				var back: Vector3 = my_ship().global_position * 2.0 - (_cloud_aim() as Vector3)
				await _fly_to(back, func(): return not _in_cloud(), 120.0, SLOW * 2.0),
			"limit": 140.0},
		{"id": "star", "text": "The star. Fly toward it and watch the plate at the top: it warns **CAUTION**, then **DANGER**.",
			"enter": _star_leg,
			# Flown some first: the jump here reads as a huge closing speed
			# for a frame, which would trip the plate at once.
			"check": func(): return _warn_level() >= 1 and _to_star() < STAR_OFF - 150.0,
			"marker": func(): return _star_c, "label": "STAR",
			"hint": "Stars burn what comes close and kill on touch. The plate counts the distance down.",
			"solve": func(): await _fly_to(_star_c, func(): return _warn_level() >= 1 and _to_star() < STAR_OFF - 150.0, 120.0), "limit": 140.0},
		{"id": "away", "sheet": 0.3, "sheet_focus": _plate_rect, "text": "Close enough. Turn round and fly until the warning is gone.",
			"check": func(): return _warn_level() < 1 and _to_star() > 1300.0,
			"solve": func():
				var away: Vector3 = my_ship().global_position * 2.0 - _star_c
				await _fly_to(away, func(): return _warn_level() < 1 and _to_star() > 1300.0, 120.0),
			"limit": 140.0},
		# QA r11: the star sets parts on fire; the drill names them and puts
		# them out instead of leaving the ship burning (vision).
		{"id": "burn", "card": true, "title": "THE HEAT HURT YOU", "enter": _burn_report,
			"text": "The star's heat reached your ship."},
		{"id": "more", "card": true, "title": "AND THE REST", "enter": _put_out,
			"text": "Asteroid belts and meteor fields throw rocks: shields and point defence stop them. Ion storms switch parts off. Radiation drains shields, then hurts crew. Black holes pull. Read the label, then decide."},
	]

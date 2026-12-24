extends Node
## Dev: the words and marks of the zone a strange warhead leaves (StrangeZone).
##   --strange-shots=PREFIX, with --offline --galaxy --system-types=common,strange,common
##   (or a duel: --bots=0 --scenario=1). PREFIX-NAME.png, and STRANGE GUARD:
## no word before the dust, the plate inside, the seconds, the strange star's haze.

var arena: Node
var out := ""
var _s: Node
var _bad: Array = []


func _ready() -> void:
	_go.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t).timeout


## Your ship at `at`, looking at `to`, held there.
func _put(at: Vector3, to: Vector3, sys: int) -> void:
	if arena.galaxy:
		arena.galaxy.place(_s, sys, at)
	_s.global_position = at
	_s.look_at(to, Vector3.UP)
	_s.velocity = Vector3.ZERO
	_s.set_meta("shot_hold", at)


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s-%s.png" % [out, n])


func _expect(what: String, ok: bool) -> void:
	if not ok:
		_bad.append("%s (plate %s)" % [what, Clarity.plate_names])


func _ringed() -> bool:
	return arena.controller._globe != null and arena.controller._globe._zones.any(func(m: Node3D) -> bool: return m.visible)


## Its name stands in the world: among the galaxy's labels, or body_warn's in a duel.
func _named() -> bool:
	if arena.galaxy:
		return arena.galaxy.label_texts().any(func(t: String) -> bool: return t.begins_with(StrangeZone.NAME))
	for n in arena.find_children("*", "Control", true, false):
		if n.get("zone_names"):
			return true
	return false


func _go() -> void:
	await _wait(5.0)
	_s = arena.ships[arena.crew[1].ship]
	var hp: Array = Array(_s.hp).duplicate()
	var keep := func() -> void:   # what the zone eats here does not end the pictures
		for i in mini(hp.size(), _s.hp.size()):
			_s.hp[i] = hp[i]
	get_tree().physics_frame.connect(keep)
	var sys: int = arena.galaxy.ship_system(_s) if arena.galaxy else -1
	var c: Vector3 = _s.global_position + Vector3(0, 260, 0) - _s.global_basis.z * 1500.0
	_put(c + Vector3(120, 40, 280), c, sys)
	await _wait(1.0)
	arena.add_strange_cloud(c, sys)
	var z: StrangeZone = get_tree().get_nodes_in_group("strange_zones").back()
	await _wait(1.0)
	_expect("words in the silence", z.label.text == "" and StrangeZone.near(_s, 2000.0).is_empty())
	await _wait(5.0)
	_expect("150 s zone after 6 s", z.world_line().ends_with("150 s left"))
	_expect("no plate outside", not StrangeZone.NAME in Clarity.plate_names)
	_expect("harm waits for the words", absf(float(arena.strange_clouds[-1].get("from", 0.0)) - float(arena.strange_clouds[-1].until) + z.life - z.wait) < 0.01)
	_expect("ring on the globe", _ringed())
	_expect("named in the world at 300 m", _named())
	await _still("300m")
	_put(c + Vector3(500, 120, 860), c, sys)
	await _wait(2.0)
	_expect("named in the world at 1 km", _named())
	await _still("1000m")
	_put(c + Vector3(0, 100, 2300), c, sys)
	await _wait(1.0)
	_expect("silent past 2 km", not _named() and not _ringed())
	_put(c + Vector3(0, 100, 1700), c, sys)
	await _wait(1.0)
	_expect("named and ringed at 1.7 km", _named() and _ringed())
	if arena.galaxy:
		# Systems share their numbers: the same spot in another one is empty.
		for sy in arena.galaxy.data.systems:
			if int(sy.id) != sys:
				_put(c + Vector3(120, 40, 280), c, int(sy.id))
				await _wait(2.0)
				_expect("not there in another system", not z.is_visible_in_tree() and not _named() and not _ringed() and StrangeZone.line_at(_s) == "")
				break
	_put(c + Vector3(20, 5, 60), c, sys)
	await _wait(2.0)
	_expect("plate inside", StrangeZone.NAME in Clarity.plate_names)
	await _still("inside")
	arena.strange_clouds[-1].until -= z.life - 9.0 - z.age   # the host's clock leads (set_age)
	z.set_age(z.life - 9.0)
	_put(c + Vector3(120, 40, 280), c, sys)
	await _wait(1.5)
	_expect("single seconds at the end", z.world_line().ends_with(" 8 s left"))
	await _still("last")
	await _wait(8.5)
	_expect("gone at the end", StrangeZone.near(_s, 2000.0).is_empty())
	if arena.galaxy:
		await _haze()
	print("STRANGE GUARD %s" % ("PASS" if _bad.is_empty() else "FAIL: " + "; ".join(_bad)))
	get_tree().quit()


## In the haze near a strange star the plate says the same, without seconds.
func _haze() -> void:
	for sy in arena.galaxy.data.systems:
		for f in sy.features:
			if str(f.kind) == "strangelet":
				var at: Vector3 = sy.offset + GalaxyGen.feature_pos(f, arena.galaxy.phenomena.clock())
				_put(at, sy.offset, int(sy.id))
				await _wait(3.0)
				_expect("plate in the star's haze", "STRANGELET CLOUD" in Clarity.plate_names)
				await _still("haze")
				return
	_bad.append("no strange star's haze in this galaxy")

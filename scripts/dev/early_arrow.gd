extends Node
## Guard: the CLEAR WAY arrow that comes from the start of the cruise (vision, 29 Dec 2026).
##  - its way never leads through dust or into a closed dust ring, from any height;
##  - it does not blink as the nose swings over a cloud's edge: once up it stays SHOWN s;
##  - who sees it and flies straight on is not told again and again.
## godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate --bots=1 --no-bot-teams --pirates=0 --seed=9 --early-arrow
const EACH := 40          # places per system
var arena: Node
var _g: Node
var _s: Node
var _bad := 0


func _ready() -> void:
	await get_tree().create_timer(2.0).timeout
	_g = arena.galaxy
	ClearWay.early = true
	var rules: Node = arena.match_rules
	var sum := [0, 0, 0]   # arrows, ways through dust, ways into a ring
	var tried: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for sy: Dictionary in _g.data.systems:
		var sid := int(sy.id)
		_s = arena.ships[arena.spawn_ship_at(0, "Vanguard", rules.with_jump_drive(DesignLib.get_design("Vanguard")), sy.offset + Vector3(0, 0, 0), 0.0, sid)]
		_s.set_physics_process(false)
		var t: float = _g.phenomena.clock()
		while not ClearWay.build(_g, sid, sy, t, 1000.0):
			pass
		var R := GalaxyGen.radius_of(sy)
		var n := [0, 0, 0]
		var steep: Array = []   # degrees up or down on the last leg to the gate
		for k in EACH * 20:
			if n[0] >= EACH:
				break
			var a := Vector3(R * sqrt(rng.randf()), 0, 0).rotated(Vector3.UP, rng.randf() * TAU)
			a.y = [0.0, 3000.0, -6000.0, 9000.0][k % 4]
			var c := ClearWay._to_cell(sy, a)
			var i: int = c.y * ClearWay.N + c.x
			if absf(a.y) > R * 0.09 or a.length() < R * 0.3 or ClearWay._in_any(_g, sid, sy, a, t) or Phenomena.grit_at(sy, a, t) or ClearWay._shut.has(i):
				continue
			var goals: Array = sy.jumps.values()
			var b: Vector3 = goals[rng.randi_range(0, goals.size() - 1)]
			_put(sy, a, b - a, 8000.0)
			if not _up():
				continue
			n[0] += 1
			var turn: float = ((ClearWay.point - sy.offset - a) * Vector3(1, 0, 1)).normalized().dot(((b - a) * Vector3(1, 0, 1)).normalized())
			if turn < 0.45:   # who flies straight on does not follow by chance
				tried.append([sid, a, b, ClearWay.kind])
			for q in 100:   # the climb to the gate is looked at a little per frame
				ClearWay.update(arena, _s, null)
				if ClearWay._climb_todo.is_empty() and q > 0:
					break
			ClearWay.update(arena, _s, null)
			var pts: Array = ClearWay.path.map(func(p): return p - sy.offset)
			var hit := false
			for leg in range(1, pts.size()):
				for q in 200:
					hit = hit or Phenomena.grit_at(sy, (pts[leg - 1] as Vector3).lerp(pts[leg], q / 200.0), t)
			var last: Vector3 = b - pts[-2]
			steep.append(rad_to_deg(absf(asin(last.normalized().y))))
			n[1] += int(hit)
			var ring := false
			for q in range(1, pts.size()):
				for x in 100:
					var d := ClearWay._to_cell(sy, (pts[q - 1] as Vector3).lerp(pts[q], x / 100.0))
					ring = ring or ClearWay._shut.has(d.y * ClearWay.N + d.x) and absf((pts[q - 1] as Vector3).lerp(pts[q], x / 100.0).y) < 1.0
			n[2] += int(ring)
			if hit or ring:
				print("  %s from %s to %s: %s%s" % [sy.name, (a / 1000.0).round(), (b / 1000.0).round(), pts.slice(1).map(func(p): return (p / 1000.0).round()), " RING" if ring else ""])
		print("EARLY %s (%s): %d arrows, %d through dust, %d into a closed ring (%d cells shut), steepest last leg %.0f deg" % [sy.name, sy.type, n[0], n[1], n[2], ClearWay._shut.size(), steep.max() if not steep.is_empty() else 0.0])
		for q in 3:
			sum[q] += n[q]
		_bad += n[1] + n[2]
	# The nose swings 30 deg to both sides for 25 s; then straight on past the arrow for 35 s.
	for x: Array in _some(tried, 3):
		var sy: Dictionary = _g.system(x[0])
		while not ClearWay.build(_g, x[0], sy, _g.phenomena.clock(), 1000.0):
			pass
		for straight: bool in [false, true]:
			ClearWay.clear()
			ClearWay._passed_t = -1000.0
			ClearWay._early_sys = -1
			var seen: Array = []   # seconds each showing lasted
			await _secs(35.0 if straight else 25.0, sy, x[1], x[2], not straight, seen)
			var short: Array = (seen.slice(0, -1) if ClearWay.active else seen).filter(func(v): return v < ClearWay.SHOWN - 0.2)
			var ok: bool = short.is_empty() and seen.size() <= 2
			_bad += int(not ok)
			print("EARLY %s %s in %s (%s): shown %s s" % ["ok  " if ok else "BAD ", "straight on" if straight else "nose swings", sy.name, x[3], seen.map(func(v): return snappedf(v, 0.1))])
	print("EARLY ARROW GUARD %s: %d arrows, %d through dust, %d into a ring" % ["PASS" if _bad == 0 and sum[0] > 0 else "FAIL", sum[0], sum[1], sum[2]])
	get_tree().quit(int(_bad > 0 or sum[0] == 0))


func _some(all: Array, n: int) -> Array:
	var out: Array = []
	for k in mini(n, all.size()):
		out.append(all[k * all.size() / mini(n, all.size())])
	return out


func _put(sy: Dictionary, a: Vector3, dir: Vector3, v: float) -> void:
	_s = arena.ships.values().filter(func(s): return int(s.system) == int(sy.id) and s.design_name == "Vanguard")[0]
	_s.global_position = sy.offset + a
	_s.look_at(_s.global_position + dir, Vector3.UP)
	_s.velocity = dir.normalized() * v
	_s.cruise = true
	_s.cruise_state = 2
	_s.jump_note = ""


## Does the arrow come up within a moment? (the comparison runs a little per frame)
func _up() -> bool:
	ClearWay.clear()
	ClearWay._early_next = 0.0
	ClearWay._early_sys = -1
	ClearWay._passed_t = -1000.0
	ClearWay._led_at = -1000.0
	for k in 400:
		ClearWay.update(arena, _s, null)
		if ClearWay.active:
			return true
		if ClearWay._paper.is_empty():
			return false
	return false


func _secs(secs: float, sy: Dictionary, a: Vector3, b: Vector3, swing: bool, seen: Array) -> void:
	var t0 := Defs.game_time()
	var was := false
	while Defs.game_time() - t0 < secs:
		await get_tree().physics_frame
		var t := Defs.game_time() - t0
		var dir := (b - a).rotated(Vector3.UP, deg_to_rad(30.0) * sin(t * TAU / 3.0) if swing else 0.0)
		_put(sy, a, dir, 8000.0)
		if swing:
			_s.velocity = (b - a).normalized() * 8000.0
		ClearWay.update(arena, _s, null)
		if ClearWay.active:
			if not was:
				seen.append(0.0)
			if not seen.is_empty():
				seen[-1] += 1.0 / Engine.physics_ticks_per_second
		was = ClearWay.active

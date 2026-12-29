extends Node
## Guard: a home whose dust closes a ring round the star. CLEAR WAY never leads a ship
## from outside through or into it, and shows a ship caught inside (flown over the rim)
## a way over or under it on which the cruise starts at once (vision, 29 Dec 2026).
## godot --headless --path . -- --offline --galaxy --pirates=0 --no-bot-teams --seed=9 --ring-arrow
const EACH := 60
var arena: Node


func _ready() -> void:
	await get_tree().create_timer(2.0).timeout
	var g: Node = arena.galaxy
	var t: float = g.phenomena.clock()
	var bad := 0
	var rings := 0
	# The words follow the pilot's own up and down, upright, on the back and on the side.
	var words: Array = [1.0, -1.0, 0.0].map(func(u: float) -> String: return ClearWay.over_word(u))
	if words != ["over", "under", "out of"]:
		bad += 1
		print("RING ARROW BAD  words %s" % [words])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for sy: Dictionary in g.data.systems:
		var sid := int(sy.id)
		while not ClearWay.build(g, sid, sy, t, 1000.0):
			pass
		if ClearWay._shut.is_empty():
			continue
		rings += 1
		var goals: Array = sy.jumps.values() + sy.get("outposts", {}).values()
		var R := GalaxyGen.radius_of(sy)
		var inside: Array = ClearWay._shut.keys()
		var n := [0, 0]
		var worst := 0
		var into := 0
		var held := 0
		var walled := 0   # the dust stands to the system's ceiling: no ship cruises in there either
		for k in EACH * 60:
			var caught: bool = n[1] < EACH
			if n[0] >= EACH and not caught:
				break
			var a: Vector3 = Vector3(rng.randf_range(-R, R), 0, rng.randf_range(-R, R))
			if caught:
				var i: int = inside[rng.randi_range(0, inside.size() - 1)]
				a = ClearWay._at_cell(sy, Vector2i(i % ClearWay.N, i / ClearWay.N))
			a.y = rng.randf_range(-3500.0, 3500.0)
			var c := ClearWay._to_cell(sy, a)
			if a.length() > R or ClearWay._in_any(g, sid, sy, a, t) or not caught and (ClearWay._mask[c.y * ClearWay.N + c.x] == 1 or ClearWay._dust[c.y * ClearWay.N + c.x] != 0 or ClearWay._shut.has(c.y * ClearWay.N + c.x)):
				continue
			n[int(caught)] += 1
			var b: Vector3 = goals[rng.randi_range(0, goals.size() - 1)] * Vector3(1, 0, 1)
			ClearWay._over = {}
			var u0 := Time.get_ticks_usec()
			ClearWay._try = {}
			var pts: Array = [a]
			while pts.size() == 1:
				u0 = Time.get_ticks_usec()
				pts = ClearWay._way_over(g, sid, sy, a, b, t)
				worst = maxi(worst, Time.get_ticks_usec() - u0)
			u0 = Time.get_ticks_usec()
			if pts.is_empty():
				pts = ClearWay._route(g, sid, sy, a, b, t)
			worst = maxi(worst, Time.get_ticks_usec() - u0)
			if caught:   # the cruise looks 2.5 km ahead, and no dust on the way over
				var first := (pts[1] as Vector3 - a).normalized() * ShipSystems.DUST_LOOK_MIN
				if ClearWay._over.is_empty() and pts.size() > 1 and not ClearWay._dust_free(g, sid, sy, a, a + first, t):
					walled += 1
				elif not ClearWay._dust_free(g, sid, sy, a, a + first, t):
					held += 1
					if OS.has_environment("RING_TRACE"):
						print("  %s y %.0f over %s points %s" % [sy.name, a.y, ClearWay._over, pts.slice(1, 4).map(func(p): return ((p as Vector3) / 1000.0).snappedf(0.1))])
			else:
				var hit := false
				for i in range(1, pts.size()):
					var d: float = (pts[i - 1] as Vector3).distance_to(pts[i])
					for q in int(d / 400.0):
						var p := ClearWay._to_cell(sy, (pts[i - 1] as Vector3).lerp(pts[i], q * 400.0 / d))
						hit = hit or ClearWay._shut.has(p.y * ClearWay.N + p.x)
				into += int(hit)
				if hit and OS.has_environment("RING_TRACE"):
					print("  %s from outside %s to %s: %s" % [sy.name, a / 1000.0, b / 1000.0, pts.map(func(p): return ((p as Vector3) / 1000.0).snappedf(0.1))])
		ClearWay._over = {}
		var ok: bool = into == 0 and held == 0 and n[1] > 0
		bad += int(not ok)
		print("RING ARROW %s seed %d %s (%s): from outside %d of %d lead into the ring, caught inside %d of %d arrows start no cruise (%d more have no way over), slowest look %.0f ms" % ["ok  " if ok else "BAD ", int(g.data.seed), sy.name, sy.type, into, n[0], held, n[1], walled, worst / 1000.0])
	print("RING ARROW GUARD %s: %d closed rings" % ["PASS" if bad == 0 else "FAIL", rings])
	get_tree().quit(int(bad > 0))

class_name CarryWalk
## --duel-supply: a person who carries, on paper: the real ways aboard (from the
## seat to the reactor or the hold, on to each part, back), the real times of
## USE, arms for Skill.arms() loads. Ten minutes of steady fighting.

const FIGHT := 600.0
const STEP := 0.1
const LOOK := 0.4    # s to turn and find the next thing to press USE at
const GO := 0.15     # leaves the seat when a part is down to this share

# What is tried out (--carry=arms:4,rocket:1,take:1.0,plug:1.0,part:0.5,cockpit:1)
static var knobs := {"arms": Defs.CARRY_LOADS, "rocket": Items.per_hand("rocket"), "shell": Items.per_hand("shell"),
	"take": Defs.CELL_PICKUP_TIME, "plug": Defs.CELL_PLUG_TIME, "cockpit": 1.0, "thruster": 1.0, "guns": 1.0}


## Metres and end of the shortest walk from `from` to where part i is in reach.
static var _known := {}

static func leg(s: Node, from: Vector3, i: int) -> Array:
	var key := [s.ship_id, from.snappedf(0.1), i]
	if not _known.has(key):
		_known[key] = _leg(s, from, i)
	return _known[key]


static func _leg(s: Node, from: Vector3, i: int) -> Array:
	var path = BayDrones.way(s, from, func(p, _t): return ShipInterior.in_reach(s, p, i))
	if path == null:
		return [INF, from]
	var at := from
	var secs := 0.0
	for q in path:
		var p: Vector3 = BayDrones._pos(q)
		secs += minf(at.distance_to(p), 3.0) / ShipInterior.walk_speed(s, at)
		at = p
	return [secs, at]


static func _source(s: Node, from: Vector3, kind: String) -> Array:
	var best := [INF, from]
	for i in s.types.size():
		if (Defs.MODULES[s.types[i]].has("power_out") if kind == "energy" else Defs.family(s.types[i]) == "cargo"):
			var l := leg(s, from, i)
			if l[0] < best[0]:
				best = l
	return best


## rates = what each part uses per second while its people sit. Everybody but
## the pilot may go (alone aboard the pilot does); while somebody is away the
## ship uses that much less. Returns the share of the fight a person spends away
## from the seat, trips a minute, the median trip in s and the share of the time
## something stood empty.
static func run(s: Node, rates: PackedFloat32Array) -> Dictionary:
	# --carry=alone:1 : the pilot has nobody aboard, and the gunners' guns rest.
	var alone: bool = knobs.has("alone")
	var n: int = 1 if alone else s.seats().size()
	var most := maxi(1, n - 1)
	var home := ShipInterior.tile_center(ShipInterior.seat_tile(s, "helm" if n == 1 else s.seats()[-1]))
	var full: PackedFloat32Array = s.store_max.duplicate()
	var out_ps := 0.0
	var hold := 0.0
	var parts := []
	for i in s.types.size():
		var fam := Defs.family(s.types[i])
		var d: Dictionary = Defs.MODULES[s.types[i]]
		if d.has("power_out"):
			out_ps += float(d.power_out)
			hold += float(d.get("power_store", Supply.REACTOR_STORE))
		var k := "cockpit" if fam in Defs.BRAINS or s.types[i] in Defs.BRAINS else ("thruster" if fam == "thruster" else "guns")
		full[i] *= float(knobs[k])
		if rates[i] > 0.0 and full[i] > 0.0 and not (alone and str(s.seat_of[i]).begins_with("gun")):
			parts.append(i)
	var store := full.duplicate()
	var ready := hold
	var away := 0.0
	var empty := 0.0
	var trips := []
	var out := []   # who is on the way: [back at, {part: what comes}]
	var claimed := {}
	var t := 0.0
	while t < FIGHT:
		for o in out.duplicate():
			if t >= o[0]:
				for i in o[1]:
					store[i] = minf(full[i], store[i] + o[1][i])
					claimed.erase(i)
				out.erase(o)
		if out.size() < most:
			var kind := ""
			var low := GO
			for i in parts:
				if store[i] / full[i] < low and not claimed.has(i):
					var k := _kind(s, i)
					if k == "energy" and ready < 1.0:
						continue
					low = store[i] / full[i]
					kind = k
			if kind != "":
				var want := parts.filter(func(i): return not claimed.has(i) and _kind(s, i) == kind and store[i] / full[i] < 0.6)
				want.sort_custom(func(a, b): return store[a] / full[a] < store[b] / full[b])
				var trip := _trip(s, home, kind, want, full, store, int(ready))
				if trip[0] > 200.0:
					return {"why": "no way to %s" % kind}
				if kind == "energy":
					ready -= trip[1].size()
				for i in trip[1]:
					claimed[i] = true
				trips.append(trip[0])
				out.append([t + trip[0], trip[1]])
		away += out.size() * STEP
		ready = minf(hold, ready + out_ps * STEP)
		var dry := false
		for i in parts:
			store[i] = maxf(0.0, store[i] - rates[i] * STEP * float(n - out.size()) / n)
			dry = dry or store[i] <= 0.0
		if dry and out.size() < n:
			empty += STEP
		t += STEP
	trips.sort()
	return {"each": away / t / n, "trips": trips.size() / t * 60.0, "trip": trips[trips.size() / 2] if trips else 0.0, "empty": empty / t}


## One walk: [s, {part: what it brings}].
static func _trip(s: Node, home: Vector3, kind: String, want: Array, full: PackedFloat32Array, store: PackedFloat32Array, ready: int) -> Array:
	var src := _source(s, home, kind)
	var at: Vector3 = src[1]
	var gone: float = src[0] + LOOK
	var gives := {}
	if kind == "energy":
		var loads := mini(mini(int(knobs.arms), want.size()), ready)
		gone += loads * float(knobs.take)
		for i in want.slice(0, loads):
			var l := leg(s, at, i)
			gone += l[0] + LOOK + float(knobs.plug)
			at = l[1]
			gives[i] = full[i]
	else:
		var hand := float(knobs[kind])
		var room := 0.0
		for i in want:
			room += floorf(full[i] - store[i])
		var have := minf(room, hand * float(knobs.arms))
		gone += ceilf(have / hand) * Defs.ITEM_TAKE_TIME
		for i in want:
			var put := minf(have, floorf(full[i] - store[i]))
			if put > 0.0:
				var l := leg(s, at, i)
				gone += l[0] + LOOK + Defs.ITEM_LOAD_TIME
				at = l[1]
				gives[i] = put
				have -= put
	return [gone + leg_home(s, at, home) + LOOK, gives]


static func leg_home(s: Node, from: Vector3, home: Vector3) -> float:
	var key := [s.ship_id, from.snappedf(0.1), home]
	if not _known.has(key):
		_known[key] = _leg_home(s, from, home)
	return _known[key]


static func _leg_home(s: Node, from: Vector3, home: Vector3) -> float:
	var path = BayDrones.way(s, from, func(p, _t): return Vector2(p.x - home.x, p.z - home.z).length() < 1.3 and absf(p.y - home.y) < 1.0)
	return INF if path == null else path.size() * FloorPlan.SPOT / Defs.WALK_SPEED


static func _kind(s: Node, i: int) -> String:
	return "energy" if Supply.kind(s.types[i]) == "energy" else Supply.ammo_kind(s.types[i])

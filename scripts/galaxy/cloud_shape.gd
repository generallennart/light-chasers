class_name CloudShape
extends RefCounted
## ONE shape for every cloud-like feature (G v0.15: dust clouds "too
## perfectly spherical"; vision rule 5: nothing in space is a perfect shape).
## Art draws the lobes listed here (PhenomenaArt.feature) and the game tests
## the same lobes (Phenomena: dust, nebulae, storms, radiation, strangelets),
## so what the cloud does follows what is drawn. A cloud is a squashed main
## body plus several tilted, stretched side lobes and a few thin wisps; the
## whole stays inside f.radius, which stays the cheap bounding sphere.
## Radiation belts are tori: belt_inside() matches the drawn torus.

const KINDS := ["dust", "soot", "jet_lobe", "boson_cloud", "nebula_emission", "nebula_dark", "nebula_ion", "ion_storm", "radiation", "strangelet"]
const SOFT := 0.92   # the drawn edge fades out: harm stops a little inside it

static var _cache := [{}, {}]

## The dictionaries above exist twice, for the main thread and for a worker
## (the Galaxies screen makes its pictures in one): a cache shared by both
## crashed when one cleared or grew it while the other read. Workers take
## turns (GalaxyLib.work).
static func _own(two: Array) -> Dictionary:
	if two.is_empty():   # tools run with -s skip the line that fills it
		two.append_array([{}, {}])
	return two[0 if OS.get_thread_caller_id() == OS.get_main_thread_id() else 1]

## Host and clients start each galaxy with nothing remembered (GalaxyGen.generate).
static func forget() -> void:
	_own(_cache).clear()


const REGION_TALL := 5.0   # region clouds stand ~3x taller than a free cloud (vision: no hopping over; half-height ~0.85 of width)


static func is_cloud(f: Dictionary) -> bool:
	return str(f.get("kind", "")) in KINDS and not f.has("arm")   # (a dust arm is one formula, WindArm, not lobes)


static func _seed(f: Dictionary) -> int:
	if f.has("lobe_seed"):
		# Fair-home copies: one shape for every home, scaled and turned with it.
		return hash([str(f.kind), int(f.lobe_seed), int(f.radius), snappedf(float(f.get("yaw", 0.0)), 0.0001)])
	var p: Vector3 = f.get("pos", Vector3.ZERO)
	return hash([str(f.kind), int(p.x), int(p.y), int(p.z), int(f.radius)])


## Turns a lobe list by the feature's yaw (homes are turned after filling).
static func _yawed(f: Dictionary, out: Array) -> Array:
	var yaw := float(f.get("yaw", 0.0))
	if yaw == 0.0:
		return out
	var y := Basis(Vector3.UP, yaw)
	var res: Array = []
	for l in out:
		var b: Basis = y * (l.b as Basis)
		res.append({"c": y * (l.c as Vector3), "b": b, "inv": b.inverse(), "wisp": l.wisp})
	return res


## [{c: centre (local to f.pos), b: Basis whose columns are the lobe's
## semi-axes (rotated), inv: its inverse, wisp: bool}], deterministic.
static func lobes(f: Dictionary) -> Array:
	var tall := float(f.get("tall", REGION_TALL if str(f.get("region", "")) == "lane" else 0.0))
	if tall <= 0.0:
		return _lobes0(f)
	# Region clouds stand up (vision: a pilot must not hop over a region):
	# every lobe stretched in height by `tall`, then pressed back only in
	# height until it fits the bounding sphere again (width untouched).
	var tk := hash([_seed(f), snappedf(tall, 0.01)])
	if _own(_cache).has(tk):
		return _own(_cache)[tk]
	var r: float = float(f.radius)
	var out: Array = []
	for l in _lobes0(f):
		var c: Vector3 = l.c
		var b: Basis = l.b
		c.y *= tall
		b = Basis(Vector3(b.x.x, b.x.y * tall, b.x.z), Vector3(b.y.x, b.y.y * tall, b.y.z), Vector3(b.z.x, b.z.y * tall, b.z.z))
		for it in 12:
			var far := 0.0
			for sx in [-1.0, 0.0, 1.0]:
				for sy in [-1.0, 0.0, 1.0]:
					for sz in [-1.0, 0.0, 1.0]:
						var u := Vector3(sx, sy, sz)
						if u != Vector3.ZERO:
							far = maxf(far, (c + b * u.normalized()).length())
			if far <= r * 0.98:
				break
			c.y *= 0.88
			b = Basis(Vector3(b.x.x, b.x.y * 0.88, b.x.z), Vector3(b.y.x, b.y.y * 0.88, b.y.z), Vector3(b.z.x, b.z.y * 0.88, b.z.z))
		out.append({"c": c, "b": b, "inv": b.inverse(), "wisp": l.wisp})
	_own(_cache)[tk] = out
	return out


static func _lobes0(f: Dictionary) -> Array:
	var key := _seed(f)
	if _own(_cache).has(key):
		return _own(_cache)[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f.lobe_seed) if f.has("lobe_seed") else key
	var r: float = float(f.radius)
	var out: Array = []
	# Thickness (vision, bigger systems: clouds read flat and edge-on from the
	# tilted arrivals): nebulae and dust are near-round regions; meteor fields
	# keep their swarm disc; radiation as before.
	# Vision (space-big r4): a nebula's union read as one egg. Each cloud
	# kind gets its own irregular form (art's four): clumped dust, torn
	# glowing nebulae, sheet-like dark nebulae, streaked ion clouds/storms.
	var form: String = str(f.get("form", FORMS.get(str(f.kind), "")))
	if form != "":
		out = _yawed(f, _form_lobes(rng, r, form))
		_own(_cache)[key] = out
		return out
	var flat: float = 0.8 if str(f.kind) == "radiation" else (0.55 if str(f.kind) == "storm" else 0.85)
	# Main body: squashed and turned, off centre a little.
	var main_axes := Vector3(rng.randf_range(0.62, 0.78), rng.randf_range(0.32, 0.5) * flat / 0.55, rng.randf_range(0.5, 0.7)) * r
	if flat >= 0.85:
		main_axes *= Vector3(1.15, 1.0, 1.2)   # clouds fill their region (0.71-0.9 r wide)
	out.append(_lobe(rng, Vector3(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.04, 0.04), rng.randf_range(-0.08, 0.08)) * r, main_axes, 0.35, false))
	# Side lobes: smaller, stretched, pushed out to the edge in random directions.
	var n := rng.randi_range(4, 7)
	var storm: bool = str(f.kind) == "storm"
	for k in n:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.45, 0.45), rng.randf_range(-1, 1)).normalized()
		# Meteor fields (vision): lobes of clearly different sizes.
		var size := rng.randf_range(0.15, 0.5) if storm else rng.randf_range(0.22, 0.42)
		var axes := Vector3(size * rng.randf_range(1.0, 1.7), size * rng.randf_range(0.45, 0.8) * flat / 0.55, size) * r
		var reach := 1.0 - maxf(axes.x, maxf(axes.y, axes.z)) / r
		out.append(_lobe(rng, dir * r * rng.randf_range(0.3, maxf(reach, 0.3)), axes, PI, false))
	if storm:
		# ... and 1-2 streaked 2-3x along the drift: the swarm trails rubble
		# the way it moves.
		var dd := float(f.get("drift", 0.0))
		var along := Vector3(cos(dd), 0.0, sin(dd))
		var across := along.cross(Vector3.UP).normalized()
		for k in rng.randi_range(1, 2):
			var w := rng.randf_range(0.1, 0.16) * r
			var ln := minf(w * rng.randf_range(2.0, 3.0) * 1.6, r * 0.45)
			var c := along * (r - ln) * rng.randf_range(0.55, 0.95) * (1.0 if k == 0 else -1.0) + across * rng.randf_range(-0.3, 0.3) * r
			var bb := Basis(along * ln, Vector3.UP * w * 0.6, across * w)
			out.append({"c": c, "b": bb, "inv": bb.inverse(), "wisp": false})
	# Wisps: long thin streamers trailing off the body.
	for k in rng.randi_range(2, 4):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)).normalized()
		var axes := Vector3(rng.randf_range(0.28, 0.4), rng.randf_range(0.04, 0.08), rng.randf_range(0.06, 0.11)) * r
		var c := dir * r * rng.randf_range(0.45, 1.0 - axes.x / r)
		var t := dir.cross(Vector3.UP).normalized().rotated(dir, rng.randf_range(-0.6, 0.6))   # long along a tangent
		var nn := dir.cross(t).normalized()
		var bb := Basis(t * axes.x, nn * axes.y, dir * axes.z)
		out.append({"c": c, "b": bb, "inv": bb.inverse(), "wisp": true})
	out = _yawed(f, out)
	_own(_cache)[key] = out
	return out


const FORMS := {"dust": "clumped", "soot": "clumped", "jet_lobe": "clumped", "boson_cloud": "clumped", "nebula_emission": "torn", "nebula_dark": "sheet", "nebula_ion": "streaked", "ion_storm": "streaked"}
const MAX_LOBES := 12   # the drawn cloud marches at most 12 lobes (cloud_volume.gdshader)


## Irregular unions: no big central egg; a notch (bay) left empty on one
## side; every lobe kept inside r so f.radius stays the bounding sphere.
static func _form_lobes(rng: RandomNumberGenerator, r: float, form: String) -> Array:
	var out: Array = []
	var notch := rng.randf_range(0, TAU)        # the bay: no lobe heads this way
	var notch_w := rng.randf_range(0.5, 0.9)     # its half-width (rad)
	var axis := rng.randf_range(0, TAU)          # sheets and streaks share a grain
	var grain := Vector3(cos(axis), rng.randf_range(-0.25, 0.25), sin(axis)).normalized()
	match form:
		"clumped":
			# A broad core and many clumps of very different sizes out to the edge.
			out.append(_lobe(rng, Vector3.ZERO, Vector3(rng.randf_range(0.6, 0.68), rng.randf_range(0.42, 0.5), rng.randf_range(0.54, 0.62)) * r, PI, false))
			var n := rng.randi_range(9, 11)
			for k in n:
				var sz := rng.randf_range(0.24, 0.42) * (1.0 if k % 3 else 0.65)
				var axes := Vector3(sz * rng.randf_range(1.0, 1.5), sz * rng.randf_range(0.65, 1.0), sz) * r
				out.append(_lobe(rng, _away_from_notch(rng, notch, notch_w, 0.45, 0.85) * r, axes, PI, false))
		"torn":
			# A broad heart with long thick ragged arms flung to the edge, one side torn open.
			out.append(_lobe(rng, Vector3.ZERO, Vector3(rng.randf_range(0.6, 0.68), rng.randf_range(0.4, 0.48), rng.randf_range(0.54, 0.62)) * r, PI, false))
			for k in rng.randi_range(5, 6):
				var d := _away_from_notch(rng, notch, notch_w, 1.0, 1.0)
				var ln := rng.randf_range(0.38, 0.48)   # half length
				var th := rng.randf_range(0.26, 0.34)
				var c := d * (0.98 - ln)
				out.append(_oriented(c * r, d.rotated(Vector3.UP, rng.randf_range(-0.35, 0.35)), Vector3(ln, th * rng.randf_range(0.7, 1.0), th) * r, rng.randf_range(-0.6, 0.6)))
			for k in rng.randi_range(3, 4):
				var sz := rng.randf_range(0.26, 0.34)
				out.append(_lobe(rng, _away_from_notch(rng, notch, notch_w, 0.4, 0.7) * r, Vector3(sz * 1.4, sz * 0.75, sz) * r, PI, false))
		"sheet":
			# Broad sheets stacked at different tilts, one lifting off.
			for k in rng.randi_range(6, 7):
				var off := _away_from_notch(rng, notch, notch_w, 0.0, 0.22)
				var w := rng.randf_range(0.72, 0.85)
				var grain_k := grain.rotated(Vector3.UP, rng.randf_range(-1.0, 1.0))
				var lb := _oriented(off * r, grain_k, Vector3(w, rng.randf_range(0.25, 0.32), w * rng.randf_range(0.65, 0.9)) * r, rng.randf_range(-0.45, 0.45))
				out.append(lb)
			for k in rng.randi_range(2, 3):
				var sz := rng.randf_range(0.26, 0.36)
				out.append(_lobe(rng, _away_from_notch(rng, notch, notch_w, 0.5, 0.8) * r, Vector3(sz * 1.3, sz * 0.6, sz) * r, PI, false))
		"arc":
			# A shed-shell segment (planetary nebula wall): a closed chain of
			# thick lobes along local x (the shell's tangent, set by yaw), no
			# bay, so neighbouring segments seal against each other.
			var nk := 7
			for k in nk:
				var x := lerpf(-0.62, 0.62, float(k) / float(nk - 1)) + rng.randf_range(-0.04, 0.04)
				var c := Vector3(x, rng.randf_range(-0.05, 0.05), rng.randf_range(-0.08, 0.08) + 0.12 * x * x)
				out.append(_oriented(c * r, Vector3(1, 0, 0).rotated(Vector3.UP, rng.randf_range(-0.2, 0.2)), Vector3(rng.randf_range(0.3, 0.36), rng.randf_range(0.4, 0.46), rng.randf_range(0.56, 0.64)) * r, rng.randf_range(-0.2, 0.2)))
			for k in 3:
				var sz := rng.randf_range(0.2, 0.28)
				out.append(_lobe(rng, Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.2, 0.2), rng.randf_range(-0.4, 0.4)) * r, Vector3(sz * 1.3, sz * 0.8, sz) * r, PI, false))
		"streaked":
			# Long thick streaks along one grain, offset across it, of uneven length.
			var across := grain.cross(Vector3.UP).normalized()
			var n := rng.randi_range(8, 10)
			for k in n:
				var th := rng.randf_range(0.27, 0.36)
				var side := rng.randf_range(-0.58, 0.58)
				var ln := sqrt(maxf(0.95 * 0.95 - side * side, 0.09)) * rng.randf_range(0.8, 1.0)
				var c := across * side + grain * rng.randf_range(-0.1, 0.1) + Vector3.UP * rng.randf_range(-0.12, 0.12)
				out.append(_oriented(c * r, grain.rotated(Vector3.UP, rng.randf_range(-0.15, 0.15)), Vector3(ln, th * rng.randf_range(0.6, 0.9), th) * r, rng.randf_range(-0.3, 0.3)))
			out.append(_lobe(rng, grain * rng.randf_range(-0.15, 0.15) * r, Vector3(0.6, 0.38, 0.52) * r, PI, false))
	# Keep every lobe inside the bounding radius, and at most MAX_LOBES.
	out = out.slice(0, MAX_LOBES)
	for i in out.size():
		var l: Dictionary = out[i]
		var b: Basis = l.b
		var c: Vector3 = l.c
		# True far point of the ellipsoid: |c| + its half-extent along c's direction
		# is close enough; sample the axes' combinations for the worst case.
		var far := 0.0
		for sx in [-1.0, 0.0, 1.0]:
			for sy in [-1.0, 0.0, 1.0]:
				for sz in [-1.0, 0.0, 1.0]:
					var u := Vector3(sx, sy, sz)
					if u == Vector3.ZERO:
						continue
					far = maxf(far, (c + b * u.normalized()).length())
		if far > r * 0.98:
			var k := r * 0.98 / far
			l.c = c * k
			l.b = Basis(b.x * k, b.y * k, b.z * k)
			l.inv = (l.b as Basis).inverse()
	return out


## A unit direction, mostly flat, never inside the bay, at a distance in [a, b].
static func _away_from_notch(rng: RandomNumberGenerator, notch: float, w: float, a: float, b: float) -> Vector3:
	var ang := notch + w + rng.randf_range(0.0, TAU - 2.0 * w)
	return Vector3(cos(ang), rng.randf_range(-0.3, 0.3), sin(ang)).normalized() * rng.randf_range(a, b)


## A lobe whose long axis points along `along` (semi-axes x along, y up, z across), rolled by `roll`.
static func _oriented(c: Vector3, along: Vector3, axes: Vector3, roll: float) -> Dictionary:
	var x := along.normalized()
	var z := x.cross(Vector3.UP).normalized()
	if z.length() < 0.1:
		z = Vector3.FORWARD
	var y := z.cross(x).normalized()
	var rot := Basis(x, y.rotated(x, roll), z.rotated(x, roll))
	var bb := Basis(rot.x * axes.x, rot.y * axes.y, rot.z * axes.z)
	return {"c": c, "b": bb, "inv": bb.inverse(), "wisp": false}


static func _lobe(rng: RandomNumberGenerator, c: Vector3, axes: Vector3, turn: float, wisp: bool) -> Dictionary:
	var rot := Basis.from_euler(Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(-turn, turn), rng.randf_range(-0.25, 0.25)))
	var b := Basis(rot.x * axes.x, rot.y * axes.y, rot.z * axes.z)
	return {"c": c, "b": b, "inv": b.inverse(), "wisp": wisp}


## How deep a point (relative to the feature's centre) sits in the cloud:
## 0 outside, up to 1 at a lobe's middle. Wisps count at most 0.35.
static func depth(f: Dictionary, rel: Vector3) -> float:
	if rel.length() > float(f.radius):
		return 0.0
	if f.has("holes") and WakeStar.in_hole(f.holes, rel + (f.pos as Vector3), WindArm.clock):
		return 0.0   # a star that woke has cleared it here
	var best := 0.0
	for l in lobes(f):
		var q: Vector3 = (l.inv as Basis) * (rel - (l.c as Vector3))
		var d := 1.0 - q.length() / SOFT
		if d > 0.0:
			best = maxf(best, minf(d, 0.35) if l.wisp else d)
	return best


static func inside(f: Dictionary, rel: Vector3) -> bool:
	if f.has("arm"):
		return WindArm.at(f.arm, rel, WindArm.clock) > 0.5
	if f.has("gone_until") and halo_k(f, WindArm.clock) < 0.5:
		return false   # a bosenova has emptied it
	return depth(f, rel) > 0.0


## 0..1: how much of a boson cloud is there. A bosenova empties them all; they
## gather again at the end (Phenomena._empty_halo sets gone_from, gone_until).
static func halo_k(f: Dictionary, t: float) -> float:
	if not f.has("gone_until"):
		return 1.0
	return maxf(1.0 - smoothstep(0.0, 4.0, t - float(f.gone_from)), smoothstep(-10.0, 0.0, t - float(f.gone_until)))


## Radiation belt: the drawn torus (inner..radius, tube squashed to 0.35 high).
const BELT_FLAT := 0.35
static func belt_inside(f: Dictionary, rel: Vector3) -> bool:
	var inner: float = float(f.get("inner", 0.0))
	var outer: float = float(f.radius)
	var rc := (inner + outer) * 0.5
	var rt := (outer - inner) * 0.5
	var rho := Vector2(rel.x, rel.z).length()
	var dy := rel.y / BELT_FLAT
	return (rho - rc) * (rho - rc) + dy * dy < rt * rt * SOFT * SOFT

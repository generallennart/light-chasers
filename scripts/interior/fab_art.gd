class_name FabArt
extends RefCounted
## The fabricator room's machine and the things that go through it
## (specs/fabricator-room-plan.md section 3). IN = an empty hexagon frame on a
## post, OUT = a flat tray with a raised edge: told apart by shape alone. What
## lies there is the real item. The press between them works while a job runs.
## Positions in floor-plan spots (RoomArt.SPOT); show() drives it every frame.

const ITEMS := ["neutronium", "heavy_metals", "plate", "dense_shell", "strange_matter", "strange_warhead", "strange_seed", "antimatter_warhead"]
const TOP := 0.95          # both trays: seen over the near wall too
const STROKE := 0.2         # travel of the press head
const DOWN_AT := 0.55       # of a stroke's 2 s: the head starts down
const HEAD_UP := 0.94        # its lower face when open (above the bed)
const BED := 0.58         # the whole machine stays under the wall tops (1.5 m)
const GLOW := Color(1.0, 0.45, 0.14)
const STRANGE := Color(0.94, 0.96, 1.0)   # strange matter as a thing: near-black, split by bare white cracks, as the ship it takes. Violet is the antimatter warhead's (vision 24 Dec)


static func build(b: Dictionary, w: int, h: int) -> void:
	var at := func(x: float, z: float) -> Vector3:
		return Vector3((x - (w - 1) * 0.5) * RoomArt.SPOT, 0.0, (z - (h - 1) * 0.5) * RoomArt.SPOT)
	var steel := RoomArt._mat_flat(Color(0.17, 0.18, 0.21), 0.5)
	var dark := RoomArt._mat_flat(Color(0.08, 0.085, 0.10), 0.6)
	var bare := RoomArt._mat_flat(Color(0.40, 0.41, 0.44), 0.4)
	var p: Vector3 = at.call(2.5, 2.5)
	# The room's lamp stands in front of the press: a gap that glows must mean
	# "working" and nothing else.
	b["hero_pos"] = p + Vector3(0, 0, 1.6)
	# Bed, two columns, crosshead; the crew side is +z.
	RoomArt._box(b, p + Vector3(0, BED * 0.5, 0), Vector3(1.9, BED, 1.16), steel)
	RoomArt._box(b, p + Vector3(0, 0.07, 0.03), Vector3(2.0, 0.14, 1.26), dark)
	RoomArt._box(b, p + Vector3(0, BED * 0.62, 0.585), Vector3(1.7, 0.1, 0.02), RoomArt._mat_flat(b.team, 0.5))
	for x in [-0.78, 0.78]:
		RoomArt._box(b, p + Vector3(x, 0.9, -0.05), Vector3(0.26, 0.64, 0.8), steel)
	RoomArt._box(b, p + Vector3(0, 1.33, -0.05), Vector3(1.9, 0.22, 0.9), steel)
	RoomArt._box(b, p + Vector3(0, 1.45, -0.05), Vector3(1.0, 0.05, 0.6), dark)
	# The head: a ram and a wide plate, the one thing that moves.
	var head := Node3D.new()
	head.position = p + Vector3(0, HEAD_UP, -0.05)
	(b.root as Node3D).add_child(head)
	var hb := b.duplicate()
	hb.root = head
	RoomArt._box(hb, Vector3(0, 0.07, 0), Vector3(1.14, 0.14, 0.8), bare)
	RoomArt._cyl(hb, Vector3(0, 0.26, 0), 0.17, 0.3, bare)
	# The hot piece in the gap, and its light on the bed.
	var hot := StandardMaterial3D.new()
	hot.albedo_color = GLOW
	hot.emission_enabled = true
	hot.emission = GLOW
	hot.emission_energy_multiplier = 2.2
	var piece := RoomArt._cyl(b, p + Vector3(0, BED + 0.06, 0.0), 0.36, 0.12, hot, Vector3.ZERO, -1.0, 6)
	piece.visible = false
	var lamp := OmniLight3D.new()
	lamp.position = p + Vector3(0, BED + 0.3, 0.55)
	lamp.light_color = GLOW
	lamp.omni_range = 2.2
	lamp.light_energy = 0.0
	(b.root as Node3D).add_child(lamp)
	# IN: a hexagon frame lying open on a post.
	var i: Vector3 = at.call(0.0, 0.0) + Vector3(0.14, 0, 0.14)
	RoomArt._cyl(b, i + Vector3(0, 0.05, 0), 0.34, 0.1, dark)
	RoomArt._cyl(b, i + Vector3(0, TOP * 0.5, 0), 0.13, TOP - 0.1, steel)
	RoomArt._cyl(b, i + Vector3(0, TOP - 0.05, 0), 0.42, 0.04, RoomArt._mat_flat(Color(0.06, 0.065, 0.075), 0.9), Vector3.ZERO, -1.0, 6)
	var rim_in := _rim()
	for k in 6:
		var a := TAU * (k + 0.5) / 6.0
		var side := i + Vector3(sin(a) * 0.5, TOP, cos(a) * 0.5)
		RoomArt._box(b, side, Vector3(0.64, 0.14, 0.1), rim_in, Vector3(0, a, 0))
	# OUT: a flat tray with a raised edge on a cabinet.
	var o: Vector3 = at.call(5.0, 5.0) + Vector3(-0.14, 0, -0.14)
	RoomArt._box(b, o + Vector3(0, (TOP - 0.08) * 0.5, 0), Vector3(0.96, TOP - 0.08, 0.9), steel)
	RoomArt._box(b, o + Vector3(0, TOP - 0.06, 0), Vector3(1.16, 0.05, 1.16), RoomArt._mat_flat(Color(0.06, 0.065, 0.075), 0.9))
	var rim := _rim()
	for e in [[Vector3(0, 0, 0.56), Vector3(1.2, 0.14, 0.08)], [Vector3(0, 0, -0.56), Vector3(1.2, 0.14, 0.08)],
			[Vector3(0.56, 0, 0), Vector3(0.08, 0.14, 1.2)], [Vector3(-0.56, 0, 0), Vector3(0.08, 0.14, 1.2)]]:
		RoomArt._box(b, o + Vector3(0, TOP, 0) + e[0], e[1], rim)
	# The bar on the press: empty track, fill, seconds. Only while it works.
	var bar := Node3D.new()
	bar.position = p + Vector3(0, 1.49, 0.27)   # flat on its top: read from every side
	bar.rotation.x = -PI / 2.0
	bar.visible = false
	(b.root as Node3D).add_child(bar)
	var bb := b.duplicate()
	bb.root = bar
	RoomArt._box(bb, Vector3.ZERO, Vector3(1.7, 0.18, 0.04), RoomArt._mat_flat(Color(0.05, 0.05, 0.06)))
	var fill_m := StandardMaterial3D.new()
	fill_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_m.albedo_color = Color(0.95, 0.95, 0.92)
	var fill := RoomArt._box(bb, Vector3(0, 0, 0.03), Vector3(1.6, 0.11, 0.02), fill_m)
	var secs := Label3D.new()
	secs.font_size = 64
	secs.pixel_size = 0.0055
	secs.outline_size = 18
	secs.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	secs.position = p + Vector3(0, 1.8, 0)
	secs.visible = false
	(b.root as Node3D).add_child(secs)
	# Trays: item holders, undoing the floor squeeze of plan art.
	var trays := {}
	for t in [["in", i], ["out", o]]:
		var n := Node3D.new()
		n.position = (t[1] as Vector3) + Vector3(0, TOP + 0.01, 0)
		(b.root as Node3D).add_child(n)
		trays[t[0]] = n
	# Strange matter inside: bare white cracks across the machine's top (it lies
	# open to the sky, so they show from outside too) and their light.
	var crack := _shine(STRANGE, 1.0)
	var strange := Node3D.new()
	strange.visible = false
	(b.root as Node3D).add_child(strange)
	var sb := b.duplicate()
	sb.root = strange
	var way := [Vector2(-0.94, 0.12), Vector2(-0.62, -0.16), Vector2(-0.34, 0.14), Vector2(0.02, -0.12), Vector2(0.30, 0.18), Vector2(0.66, -0.06), Vector2(0.94, 0.16)]
	var lines := [[way[2], Vector2(-0.46, 0.38)], [way[3], Vector2(0.12, -0.46)], [way[5], Vector2(0.60, -0.44)]]
	for k in way.size() - 1:
		lines.append([way[k], way[k + 1]])
	for l: Array in lines:
		var a: Vector2 = l[0]
		var d: Vector2 = (l[1] as Vector2) - a
		RoomArt._box(sb, p + Vector3(a.x + d.x * 0.5, 1.485, a.y + d.y * 0.5 - 0.05), Vector3(d.length() + 0.03, 0.03, 0.045), crack, Vector3(0, -d.angle(), 0))
	var glow := OmniLight3D.new()
	glow.position = p + Vector3(0, 1.7, 0.9)
	glow.light_color = STRANGE
	glow.omni_range = 5.0
	glow.light_energy = 0.7
	strange.add_child(glow)
	b["fab"] = {"head": head, "strange": strange, "head_y": head.position.y, "piece": piece, "lamp": lamp, "bar": bar, "fill": fill, "secs": secs, "rim": rim, "rim_in": rim_in,
		"in": trays["in"], "out": trays["out"], "in_key": "", "out_key": ""}


## The edge of a tray: it shines only while you can do something at it.
static func _rim() -> StandardMaterial3D:
	var m := RoomArt._mat_flat(Color(0.46, 0.47, 0.49), 0.4)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.97, 0.9)
	m.emission_energy_multiplier = 0.0
	return m


## j = Fabricator.state of this part ({} = idle and empty); takes = its IN tray
## has room for something.
static func show(m: Dictionary, j: Dictionary, works: bool, now: float, takes := false, ship: Node = null, at := Vector3.ZERO) -> void:
	var f: Dictionary = m.fab
	var kind: String = j.get("kind", "")
	var left: float = j.get("left", 0.0)
	var busy: bool = left > 0.0
	# One stroke every 2 s: a slow way up, a quick way down.
	var u := fposmod(now * 0.5, 1.0)
	var down := 0.0
	if busy and works:
		down = smoothstep(DOWN_AT, 0.7, u) * (1.0 - smoothstep(0.8, 1.0, u))
	f.head.position.y = f.head_y - STROKE * down
	if u >= DOWN_AT and float(f.get("snd_u", 1.0)) < DOWN_AT and busy and works and ship != null:
		FabSound.stroke(ship, at)
	f["snd_u"] = u
	f.strange.visible = Fabricator.holds_strange(j)
	f.piece.visible = busy
	f.lamp.light_energy = (0.8 + 0.7 * down) if busy and works else 0.0
	((f.piece as MeshInstance3D).material_override as StandardMaterial3D).emission_energy_multiplier = (0.75 + 0.6 * down) if works else 0.15
	f.bar.visible = busy
	f.secs.visible = busy
	if busy:
		var done := clampf(1.0 - left / Fabricator.JOB_TIME, 0.0, 1.0)
		f.fill.scale.x = maxf(done, 0.01)
		f.fill.position.x = -0.8 * (1.0 - done)
		f.secs.text = "%d s" % ceili(left) if works else "NO POWER"
	(f.rim_in as StandardMaterial3D).emission_energy_multiplier = 0.9 if takes and works and int(j.get("out", 0)) == 0 else 0.0
	_lay(f, "in", kind, int(j.get("rare", 0)))
	(f.rim as StandardMaterial3D).emission_energy_multiplier = 0.9 if int(j.get("out", 0)) > 0 and works else 0.0
	var made := Fabricator.make_of(kind, j.get("seed", false))
	_lay(f, "out", made, ceili(int(j.get("out", 0)) / Items.per_hand(made)) if made != "" else 0)


static func _lay(f: Dictionary, tray: String, kind: String, n: int) -> void:
	var key := "%s%d" % [kind, n] if n > 0 else ""
	if f[tray + "_key"] == key:
		return
	f[tray + "_key"] = key
	var holder: Node3D = f[tray]
	for c in holder.get_children():
		c.queue_free()
	for k in mini(n, 3):
		var it := item(kind)
		var h: float = it.get_meta("h", 0.2)
		it.position.y = h * (k + 0.5)
		it.rotation.y = 0.12 * k
		if kind == "strange_matter":   # side by side: it is not stacked
			it.position = Vector3(sin(TAU * k / 3.0) * 0.2, h * 0.5, cos(TAU * k / 3.0) * 0.2)
		elif kind == "strange_warhead":
			it.rotation.y = PI / 2.0 - 0.35   # its length along the tray
		# The machine's floor plan is squeezed to the real spots; the thing
		# in the tray keeps its true shape and the size it has in your hands.
		it.scale = Vector3(1.0 / _squeeze(), 1.0, 1.0 / _squeeze())
		holder.add_child(it)


static func _squeeze() -> float:
	return FloorPlan.SPOT / RoomArt.SPOT


## The things themselves, centred, sizes in metres. Also what crew carry.
static func item(kind: String) -> Node3D:
	var b := {"root": Node3D.new(), "metal": null}
	var root: Node3D = b.root
	var col: Color = Items.KINDS.get(kind, {}).get("color", Color.GRAY)
	match kind:
		"neutronium":
			# A heavy hexagon block in a steel band.
			RoomArt._cyl(b, Vector3.ZERO, 0.17, 0.2, _metal(col, 0.25), Vector3.ZERO, -1.0, 6)
			RoomArt._cyl(b, Vector3.ZERO, 0.185, 0.05, _metal(Color(0.16, 0.17, 0.2), 0.6), Vector3.ZERO, -1.0, 6)
			root.set_meta("h", 0.21)
		"heavy_metals":
			# Two ingots side by side.
			for x in [-0.09, 0.09]:
				RoomArt._box(b, Vector3(x, 0, 0), Vector3(0.15, 0.11, 0.36), _metal(col, 0.35))
			root.set_meta("h", 0.12)
		"strange_matter":
			# A shard that shines by itself, held in a steel claw.
			var vm := _shine(STRANGE, 1.0)
			var black := _metal(Color(0.05, 0.05, 0.06), 0.3)
			RoomArt._cyl(b, Vector3(0, 0.05, 0), 0.115, 0.26, black, Vector3(0.25, 0, 0.12), 0.02, 4)
			RoomArt._cyl(b, Vector3(0.05, -0.02, 0.04), 0.075, 0.16, black, Vector3(-0.3, 0.6, -0.35), 0.01, 4)
			for y in [-0.03, 0.05, 0.12]:
				RoomArt._cyl(b, Vector3(0.02 * y * 10.0, y, 0.02), 0.13 - y * 0.45, 0.02, vm, Vector3(0.6 - y * 4.0, y * 9.0, 0.35), -1.0, 4)
			RoomArt._cyl(b, Vector3(0, -0.1, 0), 0.16, 0.06, _metal(Color(0.2, 0.21, 0.24), 0.5), Vector3.ZERO, -1.0, 6)
			root.set_meta("h", 0.34)
		"strange_warhead":
			# A long missile body split by white cracks, fins behind.
			var shell := _metal(Color(0.08, 0.085, 0.10), 0.35)
			var side := Vector3(PI / 2.0, 0, 0)
			RoomArt._cyl(b, Vector3.ZERO, 0.13, 0.62, shell, side, -1.0, 12)
			RoomArt._cyl(b, Vector3(0, 0, 0.41), 0.13, 0.2, shell, side, 0.01, 12)
			var crack := _shine(STRANGE, 1.0)
			for q: Array in [[0.32, 0.5, 0.1], [0.20, -0.45, 0.5], [0.08, 0.35, -0.55], [-0.06, -0.3, 0.25]]:
				RoomArt._cyl(b, Vector3(0, 0, q[0]), 0.139, 0.022, crack, side + Vector3(q[1], 0, q[2]), -1.0, 12)
			for a in 2:
				RoomArt._box(b, Vector3(0, 0, -0.27), Vector3(0.42, 0.02, 0.14), shell, Vector3(0, 0, PI / 4.0 + a * PI / 2.0))
			root.set_meta("h", 0.32)
		"antimatter_warhead":
			# The thing that flies, small: a casing in two halves, violet threads
			# round a white heart between them (WarheadArt).
			var small := Node3D.new()
			small.rotation.x = -PI / 2.0
			small.scale = Vector3.ONE * 0.21
			root.add_child(small)
			WarheadArt.casing(small, 0.68, 4.2, _metal(Color(0.16, 0.17, 0.20), 0.45), Color(0.62, 0.64, 0.68), 0.25)
			root.set_meta("h", 0.32)
		"strange_seed":
			# A dark ball in a cage of three rings.
			RoomArt._sphere(b, Vector3.ZERO, 0.13, SeedStand.stone(9.0))
			for rot in [Vector3.ZERO, Vector3(PI / 2.0, 0, 0), Vector3(0, 0, PI / 2.0)]:
				var ring := TorusMesh.new()
				ring.inner_radius = 0.18
				ring.outer_radius = 0.215
				ring.rings = 24
				ring.ring_segments = 8
				RoomArt._mesh(b, ring, Vector3.ZERO, _shine(STRANGE, 1.0) if rot == Vector3.ZERO else _metal(Color(0.62, 0.63, 0.66), 0.35), rot)
			root.set_meta("h", 0.44)
		"plate":
			# A thick hexagon plate, pale and polished with a dark seam and
			# bolts: it must stand out on the dark tray (vision r1).
			RoomArt._cyl(b, Vector3.ZERO, 0.27, 0.07, _plate_mat(), Vector3.ZERO, -1.0, 6)
			RoomArt._cyl(b, Vector3(0, 0.003, 0), 0.2, 0.07, _metal(Color(0.12, 0.13, 0.16), 0.6), Vector3.ZERO, -1.0, 6)
			RoomArt._cyl(b, Vector3(0, 0.006, 0), 0.175, 0.07, _plate_mat(), Vector3.ZERO, -1.0, 6)
			for k in 6:
				var a := TAU * k / 6.0
				RoomArt._cyl(b, Vector3(sin(a) * 0.232, 0.015, cos(a) * 0.232), 0.02, 0.06, _metal(Color(0.12, 0.13, 0.16), 0.5), Vector3.ZERO, -1.0, 6)
			root.set_meta("h", 0.085)
		_:
			# Dense shells: six slim dark darts standing in a carrier, a normal
			# shell is fat and brass.
			RoomArt._box(b, Vector3(0, -0.13, 0), Vector3(0.34, 0.07, 0.24), _metal(Color(0.5, 0.51, 0.53), 0.5))
			for x in [-0.11, 0.0, 0.11]:
				for z in [-0.06, 0.06]:
					RoomArt._cyl(b, Vector3(x, 0.0, z), 0.032, 0.24, _metal(Color(0.22, 0.23, 0.26), 0.3), Vector3.ZERO, -1.0, 8)
					RoomArt._cyl(b, Vector3(x, 0.16, z), 0.032, 0.09, _metal(col, 0.25), Vector3.ZERO, 0.003, 8)
			root.set_meta("h", 0.36)
	return root


## A Neutronium plate on the outside of an armour block, facing up (+y): one
## flat pale slab over the whole face with a single dark weld across it.
## Nothing round and no rim, or a row of them reads as ports or thrusters
## (vision). small = on a sloped block, whose flat faces are not whole squares.
static func hull_plate(cell: float, small := false) -> Node3D:
	var b := {"root": Node3D.new(), "metal": null}
	var w := cell * (0.5 if small else 0.95)
	RoomArt._box(b, Vector3(0, cell * 0.03, 0), Vector3(w, cell * 0.1, w), _plate_mat())
	RoomArt._box(b, Vector3(0, cell * 0.035, 0), Vector3(w * 1.2, cell * 0.1, cell * 0.07), _metal(Color(0.05, 0.055, 0.07), 0.7), Vector3(0, PI / 4.0, 0))
	return b.root


static func _plate_mat() -> StandardMaterial3D:
	var m := _metal(Color(0.86, 0.89, 0.93), 0.3)
	m.metallic = 0.25   # full metal goes black where nothing bright is mirrored
	m.emission_enabled = true
	m.emission = Color(0.8, 0.86, 0.95)
	m.emission_energy_multiplier = 0.12
	return m


static func _shine(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.03, 0.02, 0.05)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


static func _metal(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.55
	m.roughness = rough
	return m

class_name DoorArt
## Doors you can see (G v0.15 "doors are hard to see"; style sheet
## https://claude.ai/artifact/TyjUGU9YgZRMN1rKKyHM9d). A door is the
## brightest fixed thing in a room and its state reads by SHAPE first, light
## second, so it works in greyscale (G is colourblind):
##   open    leaves slid into the posts, a clear gap, posts full bright
##   closed  one solid bar with a raised centre seam, posts half bright
##   broken  a leaf torn and bent, posts dark, hazard stripes on the floor strip
##   hatch   (to space) heavier frame, wheel on the bar, striped floor strip
##   locked  (control-room lockdown) closed + a heavy bolt block across the
##           seam and the lit bar broken into dashes; the floor chevrons
##           stay lit (your own crew still walk through, same rule as shut)
## Never team colour (friendly-fire reads stay clean). Built along local X
## (the doorway runs along X, you walk through along Z), floor at y = 0.
##   var d := DoorArt.make(opening, wall_h, hatch)   # Node3D
##   DoorArt.set_state(d, state, delta)              # 1 closed, 0 open, -1 broken

const OPEN := 0
const CLOSED := 1
const BROKEN := -1

const POST_W := 0.2       # m along the wall
const POST_D := 0.46      # m through the wall: stands proud of both faces
const STRIP_D := 0.35     # m: floor strip depth on each side of the doorway
const LIGHT := Color(0.86, 0.8, 0.68)  # warm white a step under pure white (signals = fire/trouble sit above)
const LEAF_H := 1.3

static var _mats := {}


static func _mat(kind: String) -> Material:
	if _mats.has(kind):
		return _mats[kind]
	var m := StandardMaterial3D.new()
	match kind:
		"post":
			m.vertex_color_use_as_albedo = true
			m.albedo_color = Color(0.36, 0.37, 0.4)
			m.metallic = 0.4
			m.roughness = 0.45
		"leaf":
			m.vertex_color_use_as_albedo = true
			m.albedo_color = Color(0.3, 0.31, 0.33) if RoomLook.calm else Color(0.5, 0.5, 0.48)   # rooms are lit bright: a mid-grey bar reads as a solid bar, never a white slab
			m.metallic = 0.3
			m.roughness = 0.5
		"leaf_broken":
			m.vertex_color_use_as_albedo = true
			m.albedo_color = Color(0.22, 0.19, 0.17)
			m.roughness = 0.8
		"strip":
			m.vertex_color_use_as_albedo = true
			m.albedo_color = Color(1, 1, 1)
			m.roughness = 0.7
		"glow":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = LIGHT
	_mats[kind] = m
	return m


static var _meshes := {}


static func _mesh(build: Callable, key := "") -> ArrayMesh:
	if key != "" and _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	build.call(st)
	st.index()
	var m := st.commit()
	if key != "":
		_meshes[key] = m
	return m


static func _mi(mesh: Mesh, mat: Material, name: String, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## One door: posts + lintel, light strips on both faces, floor strip, leaves.
## skip: posts left out where a neighbouring doorway's post already stands
## (bit 1 = the -x post, bit 2 = the +x post), so junctions show one post.
static func make(opening: float, h: float, hatch := false, skip := 0) -> Node3D:
	var root := Node3D.new()
	root.name = "Door"
	root.set_meta("opening", opening)
	root.set_meta("hatch", hatch)
	root.set_meta("no_cap", skip & 1 != 0)
	var half := opening / 2.0
	var pw := POST_W * (1.4 if hatch else 1.0)
	var K := "%.2f:%.2f:%s:%d" % [opening, h, hatch, skip]
	# Posts and lintel: chunkier than the wall, standing proud on both sides.
	_mi(_mesh(func(st):
		for s in [-1, 1]:
			if skip & (1 if s < 0 else 2):
				continue
			InteriorSkin._cube(st, Vector3(s * (half + pw / 2.0), h / 2.0, 0), Vector3(pw, h, POST_D), 0.55, 0.45)
			# Foot blocks: the door reads even from straight above.
			InteriorSkin._cube(st, Vector3(s * (half + pw / 2.0), 0.06, 0), Vector3(pw + 0.08, 0.12, POST_D + 0.12), 0.6, 0.45)
		# No lintel: the crew camera looks down into the room (FTL), a beam
		# over the doorway would hide the door it marks.
		, "posts:" + K), _mat("post"), "Posts", root)
	# Light strips: a thin vertical bar on each post face, both rooms, plus a
	# small cap (about wall thickness) seen from the crew camera above.
	_mi(_mesh(func(st):
		for s in [-1, 1]:
			if skip & (1 if s < 0 else 2):
				continue
			for f in [-1, 1]:
				# v0.25: a short lamp at the foot. Tall bars on every post ruled the picture.
				InteriorSkin._cube(st, Vector3(s * (half + 0.04), h * (0.17 if RoomLook.calm else 0.5), f * (POST_D / 2.0 + 0.005)), Vector3(0.04, h * (0.2 if RoomLook.calm else 0.7), 0.02), 1.0, 1.0, 1.0)
			if s > 0:
				InteriorSkin._cube(st, Vector3(s * (half + pw / 2.0), h + 0.004, 0), Vector3(0.14, 0.01, 0.14), 1.0, 1.0, 1.0)
		, "glow:" + K), _mat("glow"), "Glow", root)
	# The other cap on its own: it flickers weakly when the door is broken.
	_mi(_mesh(func(st):
		InteriorSkin._cube(st, Vector3(-(half + pw / 2.0), h + 0.004, 0), Vector3(0.14, 0.01, 0.14), 1.0, 1.0, 1.0)
		, "cap:" + K), _mat("glow"), "Cap", root)
	# Shut = a lit bar across the gap on the leaf's top edge (FTL: the door
	# is a bright bar until it retracts). Open = dark gap, floor strip shows.
	_mi(_mesh(func(st):
		InteriorSkin._cube(st, Vector3(0, LEAF_H + 0.006, 0), Vector3(opening, 0.012, 0.07), 1.0, 1.0, 1.0)
		, "bar:" + K), _mat("glow"), "Bar", root)
	# Floor strip across the doorway: pale with dark chevrons pointing through.
	var stripes := hatch
	_mi(_mesh(func(st):
		InteriorSkin._cube(st, Vector3(0, 0.012, 0), Vector3(opening, 0.024, STRIP_D * (0.6 if RoomLook.calm else 2.0) + POST_D), 0.2 if RoomLook.calm else 0.42, 0.3)
		for f in ([] if RoomLook.calm else [-1, 1]):
			for k in 3:
				var z: float = f * (POST_D / 2.0 + 0.12 + k * 0.14)
				InteriorSkin._cube(st, Vector3(0, 0.026, z), Vector3(opening * 0.7, 0.006, 0.05), 0.12, 0.12)
		, "strip:" + K), _mat("strip"), "Strip", root)
	var hz := _mi(_mesh(func(st):
		var n := 7
		for k in n:
			var x := -half + (k + 0.5) * opening / n
			InteriorSkin._cube(st, Vector3(x, 0.03, 0), Vector3(opening / n * 0.5, 0.006, STRIP_D * 2.0 + POST_D), 0.08, 0.08)
		, "hazard:" + K), _mat("strip"), "Hazard", root)
	hz.visible = stripes
	hz.set_meta("always", stripes)
	# Leaves: two halves that slide into the posts. Closed = one bar with a
	# raised centre seam and (hatch) a wheel.
	for s in [-1, 1]:
		var pivot := Node3D.new()
		pivot.name = "Half%d" % (0 if s < 0 else 1)
		pivot.position = Vector3(s * half, 0, 0)    # hinge at the post: scale x toward it
		root.add_child(pivot)
		var lm := _mesh(func(st):
			InteriorSkin._cube(st, Vector3(-s * half / 2.0, LEAF_H / 2.0, 0), Vector3(half, LEAF_H, 0.22 if hatch else 0.18), 0.75, 0.7)   # thick top: a bar from above
			# Raised seam at the middle edge and a horizontal rib.
			InteriorSkin._cube(st, Vector3(-s * (half - 0.04), LEAF_H / 2.0, 0), Vector3(0.08, LEAF_H + 0.02, 0.3), 0.6, 0.9)
			InteriorSkin._cube(st, Vector3(-s * half / 2.0, LEAF_H * 0.62, 0), Vector3(half - 0.1, 0.08, 0.29), 0.4, 0.35)
			if hatch:
				InteriorSkin._cube(st, Vector3(-s * (half - 0.22), LEAF_H * 0.45, 0), Vector3(0.3, 0.3, 0.24), 0.3, 0.3)
			, "leaf%d:%s" % [s, K])
		var leaf := _mi(lm, _mat("leaf"), "Leaf", pivot)
		leaf.set_meta("side", s)
	# Lockdown: a bolt block straddling the seam (dark body, lit top and two
	# lit end caps) and a dashed lit bar replacing the solid one. Shape and
	# pattern only, no hue (G colourblind; warm white door language).
	var lock := Node3D.new()
	lock.name = "Lock"
	root.add_child(lock)
	var bw := minf(0.62, opening * 0.5)
	_mi(_mesh(func(st):
		InteriorSkin._cube(st, Vector3(0, LEAF_H - 0.02, 0), Vector3(bw, 0.2, 0.42), 0.28, 0.24)
		for s in [-1, 1]:
			InteriorSkin._cube(st, Vector3(s * (bw / 2.0 + 0.05), LEAF_H - 0.06, 0), Vector3(0.1, 0.28, 0.46), 0.22, 0.2)
		, "bolt:" + K), _mat("leaf"), "Bolt", lock)
	_mi(_mesh(func(st):
		# Lit top of the bolt: two bars along the seam, a cross-bar look.
		for z in [-0.1, 0.1]:
			InteriorSkin._cube(st, Vector3(0, LEAF_H + 0.085, z), Vector3(bw * 0.86, 0.012, 0.06), 1.0, 1.0, 1.0)
		for s in [-1, 1]:
			InteriorSkin._cube(st, Vector3(s * (bw / 2.0 + 0.05), LEAF_H + 0.085, 0), Vector3(0.07, 0.012, 0.36), 1.0, 1.0, 1.0)
		# Dashed bar over the rest of the leaf top.
		var n := 8
		for i in n:
			var x := -opening / 2.0 + (i + 0.5) * opening / n
			if absf(x) < bw / 2.0 + 0.12:
				continue
			InteriorSkin._cube(st, Vector3(x, LEAF_H + 0.006, 0), Vector3(opening / n * 0.5, 0.012, 0.07), 1.0, 1.0, 1.0)
		, "boltglow:" + K), _mat("glow"), "BoltGlow", lock)
	lock.visible = false
	set_state(root, CLOSED, 1.0)
	return root


## Ease the door toward its state (call each frame; delta 1.0 snaps).
static func set_state(d: Node3D, state: int, delta := 1.0, locked := false) -> void:
	# A door that has come to rest stays as it is until something changes.
	var ask := state * 2 + int(locked)
	if state != BROKEN and int(d.get_meta("rests", -1)) == ask:
		return
	var glow_was: float = (d.get_node("Glow") as MeshInstance3D).transparency
	var half_was := [(d.get_node("Half0") as Node3D).scale.x, (d.get_node("Half1") as Node3D).scale.x]
	var k := clampf(delta * 10.0, 0.0, 1.0)
	var glow := d.get_node("Glow") as MeshInstance3D
	var cap := d.get_node("Cap") as MeshInstance3D
	var bar := d.get_node("Bar") as MeshInstance3D
	var hz := d.get_node("Hazard") as MeshInstance3D
	glow.visible = state != BROKEN
	cap.visible = not bool(d.get_meta("no_cap", false))
	var lock := d.get_node_or_null("Lock") as Node3D
	var shut: bool = state == CLOSED and d.get_node("Half0").scale.x > 0.9
	if lock:
		lock.visible = shut and locked
	bar.visible = shut and not (lock and locked)
	# Broken: one cap flickers weakly, slow and sparse, so the door that needs
	# repair (and lets enemies through) is still easy to find.
	if state == BROKEN:
		var t := Time.get_ticks_msec() * 0.001 + float(d.get_instance_id() % 97)
		var f := sin(t * 1.3) * 0.5 + sin(t * 3.1 + 1.7) * 0.3 + sin(t * 0.7) * 0.2
		cap.transparency = 0.45 if f > 0.25 else 0.85
	else:
		cap.transparency = glow.transparency
	# Brightness carries state: open full, closed half (scale the strips' size
	# a little too, so the change shows in a still).
	var bright := 1.0 if state == OPEN else 0.55
	glow.transparency = lerpf(glow.transparency, 1.0 - bright, k)
	bar.transparency = 0.15
	hz.visible = state == BROKEN or bool(hz.get_meta("always", false))
	# A broken door spits a few sparks from its torn leaf now and then.
	if state == BROKEN and delta < 1.0 and d.is_visible_in_tree():
		var now := Time.get_ticks_msec() * 0.001
		if now >= float(d.get_meta("spark_t", 0.0)):
			d.set_meta("spark_t", now + randf_range(1.2, 3.5))
			var at := d.to_global(Vector3(randf_range(-0.4, 0.4), randf_range(0.5, 1.0), 0.0))
			ArtFx.sparks(d, at, 6, 2.2, 0.45, Vector3.DOWN, 70.0, 0.6)
	for i in 2:
		var pivot := d.get_node("Half%d" % i) as Node3D
		var leaf := pivot.get_node("Leaf") as MeshInstance3D
		var s: float = float(leaf.get_meta("side"))
		var want_sx := 1.0 if state != OPEN else 0.06
		pivot.scale.x = lerpf(pivot.scale.x, want_sx, k)
		if state == BROKEN:
			# One half torn and bent outward, the other sagging.
			leaf.material_override = _mat("leaf_broken")
			pivot.rotation = Vector3(0.0, 0.5 * s, 0.22 * s) if i == 0 else Vector3(0.18, -0.15 * s, 0.0)
			pivot.scale.y = 0.75 if i == 0 else 0.45
		else:
			leaf.material_override = _mat("leaf")
			pivot.rotation = Vector3.ZERO
			pivot.scale.y = 1.0
	var rests: bool = glow_was == glow.transparency and half_was == [(d.get_node("Half0") as Node3D).scale.x, (d.get_node("Half1") as Node3D).scale.x]
	d.set_meta("rests", ask if rests and int(d.get_meta("asked", -1)) == ask else -1)
	d.set_meta("asked", ask)

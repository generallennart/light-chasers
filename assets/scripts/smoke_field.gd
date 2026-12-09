extends Node3D
class_name SmokeField
## Lingering smoke you can fly through (G 2026-12-09: "real looking and
## dynamic"). Each puff is one camera-facing flipbook quad that drifts, grows
## and fades over many seconds. Ships push puffs aside as they pass: the
## smoke parts around the hull, swirls in the wake and thins where it was
## disturbed, so a living ship is never hidden for long (clarity rule).
## Laptop budget: MAX_PUFFS quads, one shader, no lights.

const SHEET := preload("res://assets/textures/fx/smoke_8x8.png")
const SHADER := preload("res://assets/shaders/flipbook.gdshader")
const MAX_PUFFS := [60, 140, 240]    # by ArtFx.quality (low, medium, high)

const INSIDE_DIM := 0.3              # puff opacity while you walk inside a ship
var puffs: Array = []                # Dictionary per puff
static var _quad: QuadMesh


## The field under an fx root (made on first use).
static func of(parent: Node) -> SmokeField:
	var f := parent.get_node_or_null("SmokeField")
	if f == null:
		f = SmokeField.new()
		f.name = "SmokeField"
		parent.add_child(f)
	return f


## A puff of smoke: radius in metres at the end of its life, life in
## seconds, vel in m/s (it slows down), darkness 0 = grey, 1 = soot.
func add(pos: Vector3, radius: float, life: float, vel := Vector3.ZERO, opacity := 0.8, darkness := 0.3, delay := 0.0) -> void:
	if puffs.size() >= MAX_PUFFS[clampi(ArtFx.quality, 0, 2)]:
		# Full: retire the oldest puff early instead of dropping the new one.
		var old: Dictionary = puffs[0]
		old.life = minf(old.life, old.age + 0.6)
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(2, 2)
	var m := MeshInstance3D.new()
	m.mesh = _quad
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("sheet", SHEET)
	mat.set_shader_parameter("spin", randf() * TAU)
	mat.set_shader_parameter("tint", Vector3.ONE * lerpf(1.0, 0.45, darkness))
	mat.set_shader_parameter("opacity", 0.0)
	m.material_override = mat
	m.position = pos
	m.scale = Vector3.ONE * radius * 0.3
	add_child(m)
	puffs.append({"node": m, "mat": mat, "pos": pos, "vel": vel, "r": radius, "life": life, "age": -delay,
		"op": opacity, "spin": randf_range(-0.25, 0.25), "rot": 0.0, "soft": 0.0, "frame0": randf() * 0.15})


func _process(delta: float) -> void:
	if puffs.is_empty():
		return
	var ships := _ships()
	var keep: Array = []
	# Walking inside a ship the camera sits close over the cut-away decks:
	# battle smoke hanging there would hide the rooms (QA r2), so it thins
	# right down and fades out further from the lens.
	var inside := Clarity.walking
	var dim := INSIDE_DIM if inside else 1.0
	for p in puffs:
		p.age += delta
		var m: MeshInstance3D = p.node
		if p.age < 0.0:
			m.visible = false
			keep.append(p)
			continue
		m.visible = true
		if p.age >= p.life:
			m.queue_free()
			continue
		var t: float = p.age / p.life
		var r: float = p.r * (0.35 + 0.65 * (1.0 - pow(1.0 - minf(t * 1.6, 1.0), 2.0)))
		var v: Vector3 = p.vel * pow(0.55, delta)        # drag
		# Ships part the smoke: pushed out of the hull's sphere, dragged
		# along by its motion, spun up and thinned.
		for s in ships:
			var rel: Vector3 = p.pos - s.global_position
			var reach: float = float(s.radius) * 1.15 + r * 0.5
			var d := rel.length()
			if d < reach and d > 0.01:
				var push := (reach - d) / reach
				var sv: Vector3 = s.velocity
				v += rel / d * push * (14.0 + sv.length() * 0.6) * delta * 4.0
				v += sv * push * delta * 2.2
				p.spin += push * delta * 2.5 * (1.0 if rel.cross(sv).y > 0.0 else -1.0)
				p.soft = minf(0.85, p.soft + push * delta * 1.8)
		p.vel = v
		p.pos += v * delta
		p.rot += p.spin * delta
		p.spin *= pow(0.6, delta)
		p.soft = maxf(0.0, p.soft - delta * 0.12)   # settles back slowly
		m.position = p.pos
		m.scale = Vector3.ONE * r
		var mat: ShaderMaterial = p.mat
		var fade := minf(1.0, t * 8.0) * (1.0 - smoothstep(0.6, 1.0, t))
		mat.set_shader_parameter("frame", clampf(p.frame0 + t * 0.7, 0.0, 1.0))
		mat.set_shader_parameter("opacity", p.op * fade * dim)
		mat.set_shader_parameter("near_to", 16.0 if inside else 6.0)
		mat.set_shader_parameter("soft", p.soft)
		mat.set_shader_parameter("spin", p.rot)
		keep.append(p)
	puffs = keep


func _ships() -> Array:
	var out: Array = []
	var n := get_parent()
	while n != null and out.is_empty():
		var d = n.get("ships")
		if d is Dictionary:
			for s in d.values():
				if is_instance_valid(s) and s is Node3D and s.get("radius") != null:
					out.append(s)
			break
		n = n.get_parent()
	return out

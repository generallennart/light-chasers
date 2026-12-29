class_name WakeArt
extends Node3D
## How a nursery's sleeping stars look (WakeStar says when they wake): a young star
## wound up in dust, awake a small warm sun with its light round it.

const BODY := preload("res://assets/shaders/wake_star.gdshader")
const GLOW := preload("res://assets/shaders/wake_glow.gdshader")
const GLOW_R := 14.0   # stars' own radii

var _stars: Array = []   # [body material, glow material, its glow, label]


static func make(s: Dictionary) -> WakeArt:
	var n := WakeArt.new()
	n.name = "WakeArt"
	for w in s.wake:
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 96
		sm.rings = 48
		ball.mesh = sm
		ball.scale = Vector3.ONE * WakeStar.R
		ball.position = w.at
		ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = BODY
		m.set_shader_parameter("noise_tex", PhenomenaArt.cloud_noise())
		ball.material_override = m
		ball.sorting_offset = -1.5e7   # over the gas (NebulaFog lays it lower in the light), under the murk of who stands in the fog
		n.add_child(ball)
		var glow := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2.0, 2.0)
		glow.mesh = qm
		glow.scale = Vector3.ONE * WakeStar.R * GLOW_R
		glow.position = w.at
		glow.custom_aabb = AABB(-Vector3.ONE, Vector3.ONE * 2.0)
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var gm := ShaderMaterial.new()
		gm.shader = GLOW
		glow.material_override = gm
		glow.sorting_offset = -1.4e7
		glow.visible = false
		n.add_child(glow)
		var word := PhenomenaArt.label("", (w.at as Vector3) + Vector3.UP * WakeStar.R * 1.5, Color.WHITE)
		word.set_meta("no_rest", true)   # a count may run in it
		word.set_meta("body_local", w.at)
		word.set_meta("disc_r", WakeStar.R)
		n.add_child(word)
		n._stars.append([m, gm, glow, word])
	return n


func update(s: Dictionary, t: float) -> void:
	var reads := reads_from(Clarity.me_ship)
	for i in _stars.size():
		var w: Dictionary = s.wake[i]
		var h := WakeStar.heat(w, t)
		var p: Array = _stars[i]
		p[0].set_shader_parameter("heat", h)
		p[0].set_shader_parameter("ember", 0.2 if t > float(w.t0) + WakeStar.BURN and not WakeStar.sleeps(w, t) else 1.0)
		p[1].set_shader_parameter("heat", h)
		p[2].visible = h > 0.0
		p[3].text = WakeStar.label(w, t)
		if WakeStar.sleeps(w, t) and "SLEEPING STAR" in Clarity.plate_names:
			p[3].text = "SLEEPING STAR · solid"   # the YOU plate says the rest (clarity, 29 Dec)
		p[3].set_meta("reads_from", reads)
		if WakeStar.sleeps(w, t):   # one that can be shot: its name comes in the first frame out of the fog
			p[3].set_meta("first_out", true)
		elif p[3].has_meta("first_out"):
			p[3].remove_meta("first_out")


## Named from where your guns reach it, though the fog hides more (vision, 29 Dec: at
## 620 m it was a dark lump without a word, and nobody knew that it can be shot).
static func reads_from(ship: Variant) -> float:
	var far := 0.0
	if is_instance_valid(ship) and "types" in ship:
		for i in ship.types.size():
			if GunSum.plain(ship.types[i]):
				far = maxf(far, float(Defs.WEAPONS[Defs.MODULES[ship.types[i]].weapon].range))
	return far + WakeStar.R + 60.0   # + the camera behind the ship

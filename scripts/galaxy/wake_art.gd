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
		word.set_meta("body_local", w.at)
		n.add_child(word)
		n._stars.append([m, gm, glow, word])
	return n


func update(s: Dictionary, t: float) -> void:
	for i in _stars.size():
		var w: Dictionary = s.wake[i]
		var h := WakeStar.heat(w, t)
		var p: Array = _stars[i]
		p[0].set_shader_parameter("heat", h)
		p[0].set_shader_parameter("ember", 0.2 if t > float(w.t0) + WakeStar.BURN and not WakeStar.sleeps(w, t) else 1.0)
		p[1].set_shader_parameter("heat", h)
		p[2].visible = h > 0.0
		p[3].text = WakeStar.label(w, t)

class_name HaloFade
extends Node
## A boson cloud thins away after a bosenova and gathers again
## (CloudShape.halo_k): its picture and its name go with the rule.

var f: Dictionary = {}
var vol: Node3D
var _was := -1.0


static func make(feature: Dictionary, cloud: Node3D) -> HaloFade:
	var n := HaloFade.new()
	n.f = feature
	n.vol = cloud
	return n


func _process(_dt: float) -> void:
	var k := CloudShape.halo_k(f, WindArm.clock)
	if k == _was:
		return
	_was = k
	vol.visible = k > 0.01
	for mi in vol.find_children("*", "MeshInstance3D", true, false):
		if mi.material_override is ShaderMaterial:
			mi.material_override.set_shader_parameter("gone", 1.0 - k)
	for ch in get_parent().get_children():
		if ch is Label3D:
			ch.visible = k > 0.5
			if k <= 0.5:
				if ch.has_meta("declutter_hidden"): ch.remove_meta("declutter_hidden")   # else the declutter shows it again

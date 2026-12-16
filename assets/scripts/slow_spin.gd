class_name SlowSpin
extends Node
## Turns its parent slowly about an axis (field boulders, set pieces).
## Visual only: no collision moves with it.

var axis := Vector3.UP
var speed := 0.04   # rad/s


func _process(dt: float) -> void:
	var p := get_parent() as Node3D
	if p:
		p.rotate(axis, speed * dt)

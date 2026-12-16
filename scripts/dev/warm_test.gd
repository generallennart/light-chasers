extends Node3D
## Dev check for ArtFx.warm: times the warm-up and saves what it drew.
##   xvfb-run godot --rendering-driver opengl3 --path . res://scripts/dev/warm_test.tscn -- --out=/tmp/warm.png
var cam: Camera3D

func _ready() -> void:
	var out := "/tmp/warm.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	WorldArt.build(self, {"mood": "deep", "seed": 3, "sun_dir": Vector3(0.4, 0.7, -0.6)})
	cam = Camera3D.new()
	add_child(cam)
	cam.make_current()
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	var w := ArtFx.warm(self, cam, 3)
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out)
	await w.done
	print("WARM done in %d ms" % (Time.get_ticks_msec() - t0))
	# A second run should be cheap: everything is compiled now.
	var t1 := Time.get_ticks_msec()
	var w2 := ArtFx.warm(self, cam, 3)
	await w2.done
	print("WARM again in %d ms" % (Time.get_ticks_msec() - t1))
	get_tree().quit()

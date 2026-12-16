extends Node3D
## Dev check for WormholeTunnel: a ship flies ahead of a chase camera while
## the transit plays. --out=/tmp/w/s saves stills at the listed progress
## values (--at=0.05,0.3,0.5,0.8,0.92,1.0); --secs=4 transit length.
const CombatShip := preload("res://scripts/combat/combat_ship.gd")
var out := ""
var at := [0.05, 0.12, 0.3, 0.5, 0.75, 0.88, 0.92, 0.97]
var secs := 6.5
var swapped := false
var t := -0.5
var tun: WormholeTunnel
var cam: Camera3D
var ship: Node3D
var shot := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.substr(6)
		elif a.begins_with("--secs="): secs = float(a.substr(7))
		elif a.begins_with("--at="):
			at = []
			for x in a.substr(5).split(","): at.append(float(x))
	WorldArt.set_mood(self, "common", 17, Vector3.ZERO, "common")
	# Like the game's split view: the world drawn into a SubViewport shown
	# by a container (the tunnel reads that texture).
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	var cl := CanvasLayer.new()
	add_child(cl)
	cl.add_child(holder)
	var sub := SubViewport.new()
	holder.add_child(sub)
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.far = 400000.0
	sub.add_child(cam)
	cam.make_current()
	ship = CombatShip.new()
	ship.setup({"id": 1, "team": 0, "design": "Ranger", "pos": Vector3.ZERO})
	add_child(ship)
	ship.set_view_team(0)
	for k in ["_tag", "_shield_mesh"]:
		var n = ship.get(k)
		if n: n.visible = false
	ship.set_process(false)
	ship.set_physics_process(false)
	var mouth := PhenomenaArt.wormhole(160.0)
	mouth.position = Vector3(0, 0, -900)
	mouth.name = "Mouth"
	add_child(mouth)
	var pl := WorldArt.planet(300.0, 5, Vector3(0.3, 0.4, 1.0), 0)
	pl.name = "DestPlanet"
	pl.position = Vector3(500, 120, -2600)
	add_child(pl)
	if "--no-tunnel" in OS.get_cmdline_user_args():
		return
	tun = PhenomenaArt.wormhole_tunnel(self)
	tun.camera = cam
	tun.set_ship(ship)
	tun.hide_while_inside([mouth])

func _no_glow() -> void:
	if "--no-glow" in OS.get_cmdline_user_args():
		for c in get_children():
			if c is WorldEnvironment:
				c.environment.glow_enabled = false


func _process(delta: float) -> void:
	_no_glow()
	t += delta
	ship.position += Vector3(0, 0, -120.0 * delta)
	cam.global_position = ship.position + Vector3(0, 14, 42)
	cam.look_at(ship.position + Vector3(0, 4, -30))
	var p := clampf(t / secs, 0.0, 1.0)
	if p >= 0.5 and not swapped:
		# The galaxy's swap: a new system (sky, light) round the far mouth.
		swapped = true
		for c in get_children():
			if c is WorldEnvironment or c is DirectionalLight3D:
				c.queue_free()
		WorldArt.set_mood(self, "nebula", 41, Vector3.ZERO, "nebula")
		for c in get_children():
			if c.name == "DestPlanet":
				c.position = ship.position + Vector3(-900, 200, -4200)
			if c.name == "Mouth":
				c.position = ship.position + Vector3(0, 0, 300)   # the far mouth, behind us
	if is_instance_valid(tun):
		tun.set_progress(p)
	if out != "" and shot < at.size() and p >= float(at[shot]):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%02d.png" % [out, shot])
		if is_instance_valid(tun):
			var r: ColorRect = tun.get("_rect")
			print("rect ", r.get_global_rect(), " parent ", r.get_parent(), " vis ", r.visible, " vp ", get_viewport().get_visible_rect())
		shot += 1
	if t > secs + 1.0:
		get_tree().quit()

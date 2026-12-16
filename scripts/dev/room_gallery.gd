extends Node3D
## Dev picture of every room's machinery and the FTL states, for reviews:
##   godot --path . res://scripts/dev/room_gallery.tscn -- --out=/tmp/rooms.png [--states]
## Each 3 m cell gets a floor, the machinery and its floor icon, like inside
## a ship. --states shows one room OK, damaged, broken, on fire and breached.

const TYPES := ["helm", "bridge", "reactor", "thruster", "shield", "laser", "laser_m", "cannon_m", "rocket_m", "pd",
	"medbay", "clone", "pod", "o2", "scanner", "deep_scanner", "extinguisher", "hatch", "cargo", "storage_l", "mining", "control", "control_l"]
const T := ShipInterior.TILE


func _ready() -> void:
	var states := "--states" in OS.get_cmdline_user_args()
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.06, 0.09)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.35, 0.38, 0.45)
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-1.0, 0.6, 0)
	sun.light_energy = 0.5
	add_child(sun)
	var list := []
	if states:
		for s in ["ok", "damaged", "broken", "fire", "breach"]:
			list.append(["reactor", s])
		for s in ["ok", "broken"]:
			list.append(["thruster", s])
		list.append(["o2", "breach"])
	else:
		for t in TYPES:
			list.append([t, "ok"])
	var cols := 6
	var G := T * 2.25
	for k in list.size():
		var pos := Vector3((k % cols) * G, 0, (k / cols) * G)
		print("room ", list[k][0]); _room(list[k][0], list[k][1], pos)
	var cam := Camera3D.new()
	var rows := ceili(list.size() / float(cols))
	var mid := Vector3((cols - 1) * G * 0.5, 0, (rows - 1) * G * 0.5)
	cam.position = mid + Vector3(0, G * rows * 1.05, G * rows * 0.62)
	add_child(cam)
	cam.look_at(mid, Vector3.UP)
	cam.fov = 50.0
	for i in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := "/tmp/rooms.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit(0)


func _room(type: String, state: String, pos: Vector3) -> void:
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_color = RoomArt.floor_color(type) if RoomArt.pale_floors else Color("3a3f4a").lerp(RoomArt.accent(type), 0.16)
	var size: Vector3i = Defs.MODULES.get(type, {}).get("size", Vector3i.ONE)
	var span := Vector2(size.x, size.z) * T
	var f := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(span.x, 0.2, span.y)
	f.mesh = bm
	f.material_override = floor_m
	f.position = pos - Vector3(0, 0.1, 0)
	add_child(f)
	var wall := StandardMaterial3D.new()
	wall.albedo_color = Color(0.22, 0.24, 0.28)
	for side in [Vector3(0, 0, -1), Vector3(-1, 0, 0)]:
		var w := MeshInstance3D.new()
		var wm := BoxMesh.new()
		wm.size = Vector3(0.2, 1.5, span.y) if side.x != 0 else Vector3(span.x, 1.5, 0.2)
		w.mesh = wm
		w.material_override = wall
		w.position = pos + Vector3(side.x * span.x, 0, side.z * span.y) * 0.5 + Vector3(0, 0.75, 0)
		add_child(w)
	var m: Dictionary
	if RoomArt.PLAN_ART and Doorways.walkable_type(type):
		var plan := FloorPlan.of_part(type, size, 0, "")
		m = RoomArt.plan_machine(type, plan, size.x * 3, size.z * 3, RoomArt.metal(0), Clarity.hull(0))
		(m.root as Node3D).scale = Vector3(FloorPlan.SPOT, 1.0, FloorPlan.SPOT)
		# Debug: machine spots as dark squares, the station as a ring.
		for sp: Vector2i in plan:
			if plan[sp] == "." or not "--spots" in OS.get_cmdline_user_args():
				continue
			var q := MeshInstance3D.new()
			var qm := BoxMesh.new()
			qm.size = Vector3(0.92, 0.02, 0.92) if plan[sp] == "x" else Vector3(0.5, 0.02, 0.5)
			q.mesh = qm
			var qmat := StandardMaterial3D.new()
			qmat.albedo_color = Color(0.1, 0.1, 0.12) if plan[sp] == "x" else Color(0.9, 0.8, 0.2)
			q.material_override = qmat
			q.position = pos + Vector3((sp.x - (size.x * 3 - 1) * 0.5), 0.01, (sp.y - (size.z * 3 - 1) * 0.5)) * FloorPlan.SPOT
			q.scale = Vector3(FloorPlan.SPOT, 1, FloorPlan.SPOT)
			add_child(q)
	else:
		m = RoomArt.machine(type, Vector2i(1, 1), RoomArt.metal(0), Clarity.hull(0))
	(m.root as Node3D).position = pos
	add_child(m.root)
	var mark := RoomArt.floor_mark(type, T * minf(size.x, size.z) * 0.62)
	mark.position += pos
	add_child(mark)
	var icon := RoomArt.floor_icon(type, 1.25)
	icon.root.position = pos + Vector3(-T * 0.18, 0, T * 0.22)
	add_child(icon.root)
	icon["mark"] = mark
	var light := OmniLight3D.new()
	light.position = pos + Vector3(0, 1.2, 0)
	light.omni_range = T * 1.6
	light.light_energy = 0.9
	light.light_color = Color(1.0, 0.95, 0.85)
	add_child(light)
	var frac: float = {"ok": 1.0, "damaged": 0.4, "broken": 0.0}.get(state, 1.0)
	RoomArt.set_working(m, frac, true, 0.0)
	RoomArt.set_icon_state(m_icon_state(icon), state, 0.0)
	if state == "broken":
		var sp := RoomArt.sparks()
		sp.position = pos + Vector3(0, 0, -T * 0.2)
		add_child(sp)
		(sp.get_node("Flash") as OmniLight3D).light_energy = 2.0
		light.light_color = Color(0.75, 0.85, 1.0)
	if state == "fire":
		var fx := ArtFx.room_fire(T, 1.0)
		fx.position = pos
		add_child(fx)
		var sm := ArtFx.room_smoke(T, 0.6)
		sm.position = pos
		add_child(sm)
	if state == "breach":
		var bx := RoomArt.breach(T)
		bx.position = pos + Vector3(T * 0.2, 0, T * 0.15)
		add_child(bx)
		floor_m.emission_enabled = true
		floor_m.emission = Color(0.15, 0.3, 1.0) * 0.5
	if m.has("seat") and state == "ok":
		var fig := RoomArt.crew_figure(0)
		fig.position = pos + m.seat[0] + Vector3(0, 0.58, 0)
		fig.rotation.y = m.seat[1]
		add_child(fig)
		RoomArt.crew_pose(fig, "sit", 0.0, 0.0)
	var lab := Label3D.new()
	lab.text = Clarity.part_name(type).to_upper() + ("" if state == "ok" else "  " + state.to_upper())
	lab.font_size = 40
	lab.pixel_size = 0.006
	lab.outline_size = 8
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position = pos + Vector3(0, 1.9, -T * 0.2)
	add_child(lab)


func m_icon_state(icon: Dictionary) -> Dictionary:
	return icon

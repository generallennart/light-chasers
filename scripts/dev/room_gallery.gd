extends Node3D
## Dev picture of every room's machinery and the FTL states, for reviews:
##   godot --path . res://scripts/dev/room_gallery.tscn -- --out=/tmp/rooms.png [--states]
## Each 3 m cell gets a floor, the machinery and its floor icon, like inside
## a ship. --states shows one room OK, damaged, broken, on fire and breached.

const TYPES := ["helm", "bridge", "reactor", "thruster", "shield", "laser", "laser_m", "cannon_m", "rocket_m", "pd",
	"medbay", "medbay_s", "pod", "o2", "scanner", "deep_scanner", "extinguisher", "hatch", "cargo", "storage_l", "mining", "control", "control_l"]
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
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	if only != "":
		await _portraits(only.split(","), "--close" in OS.get_cmdline_user_args())
		return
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


## One picture per room: --only=helm,reactor [--close] [--state=X] -> OUT_helm.png ...
## Default = the play camera angle (high, behind); --close = a low 3/4 portrait.
func _portraits(types: PackedStringArray, close: bool) -> void:
	var out := "/tmp/room"
	var state := "ok"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=").trim_suffix(".png")
		if a.begins_with("--state="):
			state = a.trim_prefix("--state=")
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 50.0
	for k in types.size():
		var type := types[k]
		var pos := Vector3(k * T * 8.0, 0, 0)
		_room(type, state, pos, true)
		var size: Vector3i = _size(type)
		var span := maxf(size.x, size.z) * T
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--zoom="):
				span /= float(a.trim_prefix("--zoom="))
		if close:
			cam.position = pos + Vector3(span * 0.55, span * 0.75, span * 0.95)
			cam.look_at(pos + Vector3(0, 0.45, 0), Vector3.UP)
		else:
			cam.position = pos + Vector3(0, span * 1.5, span * 0.95)
			cam.look_at(pos, Vector3.UP)
		for i in 30:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [out, type])
		print("saved %s_%s.png" % [out, type])
	get_tree().quit(0)


func _room(type: String, state: String, pos: Vector3, look := false) -> void:
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_color = RoomArt.floor_color(type) if RoomArt.pale_floors else Color("3a3f4a").lerp(RoomArt.accent(type), 0.16)
	if look:
		RoomLook.deck(floor_m, T)
	var size: Vector3i = _size(type)
	var rows: Array = []
	if type == "medbay_s" and not Defs.MODULES.has(type):
		rows = FloorPlan.PLANS[type]
		type = "medbay"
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
	if look:
		wall.albedo_color = Color(0.4, 0.41, 0.44)
		RoomLook.wall(wall, T, 1.5)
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
		for k in rows.size():
			for i in rows[k].length():
				plan[Vector2i(i, k)] = rows[k][i]
		if look:
			for zz in size.z * 3:
				var row := ""
				for xx in size.x * 3:
					row += str(plan.get(Vector2i(xx, zz), "?"))
				print(type, " plan ", row)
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
	light.light_energy = 0.55
	light.light_color = Color(1.0, 0.95, 0.85)
	add_child(light)
	var frac: float = {"ok": 1.0, "damaged": 0.4, "broken": 0.0}.get(state, 1.0)
	RoomArt.set_working(m, frac, true, 0.0)
	if m.has("respawn_bed"):
		# --respawn=PROGRESS,WAITING (-1 = nobody forming)
		var rp := RespawnBed.DEV_STATE if RespawnBed.DEV_STATE.size() == 2 else PackedStringArray(["-1", "0"])
		(m.respawn_bed as RespawnBed).show_state(frac > 0.0, float(rp[0]), int(rp[1]), true)
	# Dev: --fab=loaded|working|ready[:rare kind] fills the fabricator's trays.
	if m.has("fab"):
		var fk := "neutronium"
		var fs := "idle"
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--fab="):
				fs = a.trim_prefix("--fab=").get_slice(":", 0)
				fk = a.get_slice(":", 1) if ":" in a else fk
		var r: Dictionary = Fabricator.recipe(fk, "--fab-seed" in OS.get_cmdline_user_args())
		FabArt.show(m, {"idle": {}, "loaded": {"kind": fk, "rare": r.rare, "ferrite": 0, "left": 0.0, "out": 0},
			"working": {"kind": fk, "rare": r.rare, "left": 12.0, "out": 0}, "ready": {"seed": "--fab-seed" in OS.get_cmdline_user_args(), "kind": fk, "rare": 0, "left": 0.0, "out": r.n}}[fs], true, 1.45)
	RoomArt.set_icon_state(m_icon_state(icon), state, 0.0)
	if state == "broken":
		var sp := RoomArt.sparks()
		sp.position = pos + Vector3(0, 0, -T * 0.2)
		add_child(sp)
		(sp.get_node("Flash") as OmniLight3D).light_energy = 0.0   # between bursts, the usual frame
		light.light_color = Color(0.75, 0.85, 1.0)
	if state == "fire":
		var fx := ArtFx.room_fire(T, 1.0)
		fx.position = pos + Vector3(0, T / 2.0, 0)   # as in game: it expects the cell middle
		add_child(fx)
		var sm := ArtFx.room_smoke(T, 0.6)
		sm.position = pos + Vector3(0, T / 2.0, 0)
		add_child(sm)
	if state == "breach":
		var bx := RoomArt.breach(T)
		bx.position = pos + Vector3(T * 0.2, 0, T * 0.15)
		add_child(bx)
		floor_m.emission_enabled = true
		floor_m.emission = Color(0.15, 0.3, 1.0) * 0.5
	# Dev (rooms-alive r2): --stand=reach|seal|spray [--pose-t=S]: a crewmate
	# at work on foot in front of the room's machine (R held).
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--stand="):
			var sp2 := a.trim_prefix("--stand=")
			var pt2 := 0.0
			for b in OS.get_cmdline_user_args():
				if b.begins_with("--pose-t="):
					pt2 = float(b.trim_prefix("--pose-t="))
			var sf := RoomArt.crew_figure(0)
			sf.position = pos + Vector3(T * 0.05, 0.0, T * 0.34)
			add_child(sf)
			var prop: Node3D = CrewProps.make_stack("extinguisher" if sp2 == "spray" else "repair_tool", 1)
			RoomArt.crew_hold(sf, prop, "carry" if sp2 == "spray" else "hand_r")
			RoomArt.crew_pose(sf, sp2, 0.0, pt2)
	if m.has("seat") and state == "ok" and not "--empty" in OS.get_cmdline_user_args():
		var fig := RoomArt.crew_figure(0)
		fig.position = pos + m.seat[0] + Vector3(0, 0.58, 0)
		fig.rotation.y = m.seat[1]
		add_child(fig)
		RoomArt.crew_pose(fig, "sit", 0.0, 0.0)
		# Dev (rooms-alive): --pose=sit_work|flinch [--pose-t=S] [--hit-t=S since the hit]
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--pose="):
				var pz := a.trim_prefix("--pose=")
				var pt := 0.0
				var hit := 0.1 if pz == "flinch" else -1.0
				for b in OS.get_cmdline_user_args():
					if b.begins_with("--pose-t="):
						pt = float(b.trim_prefix("--pose-t="))
					if b.begins_with("--hit-t="):
						hit = float(b.trim_prefix("--hit-t="))
				RoomArt.crew_pose(fig, "sit_work", 0.0, pt, hit)
	if look:
		return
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


## medbay_s (1x2, builder's) is drawn from its floor plan before the part exists.
static func _size(type: String) -> Vector3i:
	return Defs.MODULES.get(type, {}).get("size", Vector3i(1, 1, 2) if type == "medbay_s" else Vector3i.ONE)

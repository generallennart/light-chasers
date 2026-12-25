class_name StationArt
extends Node3D
## NPC merchant station ("Exchange"), ~88 m across, origin at its centre,
## docking cradles at the ends of the arms along +-X (about 40 m out).
## Neutral colours only (weathered off-white, black/white hazard bands, warm
## white lights), so it never reads as an ally or an enemy.
##   var st := StationArt.merchant("EXCHANGE"); parent.add_child(st); st.position = pos
## Model: assets/models/stations/exchange.glb (assets/src/blender/make_station.py).

const PATH := "res://assets/models/stations/exchange.glb"
const LIGHT := Color(1.0, 0.92, 0.78)
const DOCK_POINTS := [Vector3(38, 0, 0), Vector3(-38, 0, 0)]   # cradle centres (local)

static var _meshes: Dictionary = {}
var _ring: Node3D
var spin := 0.05   # ring rad/s


static func merchant(sign_text := "EXCHANGE") -> StationArt:
	if _meshes.is_empty() and ResourceLoader.exists(PATH):
		var sc: Node = (load(PATH) as PackedScene).instantiate()
		for n in sc.find_children("*", "MeshInstance3D", true, false):
			_meshes[str(n.name)] = n.mesh
		sc.free()
	var st := StationArt.new()
	st.name = "Exchange"
	var metal := Art.body_material(Color(0.5, 0.5, 0.52))
	metal.metallic = 0.4
	metal.roughness = 0.55
	var plate := Art.body_material(Color(0.72, 0.7, 0.66))
	for m in [metal, plate]:
		Art.weather(m)
		m.uv1_scale = Vector3.ONE / 6.0   # one grime tile = 6 m plate, not a 3 m ship cell
	var glow := CrewArt.glow_mat(LIGHT, 1.6)
	st._ring = Node3D.new()
	st._ring.name = "ring"
	st.add_child(st._ring)
	for k in _meshes:
		var mi := MeshInstance3D.new()
		mi.name = k
		mi.mesh = _meshes[k]
		mi.material_override = glow if k.ends_with("__g") else (plate if k.ends_with("__p") or k == "ring" else metal)
		(st._ring if k.begins_with("ring") else st).add_child(mi)
	# Trade signs: dark letters on the lit boards above both arms, both faces.
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var l := Label3D.new()
			l.text = sign_text
			l.font_size = 160
			l.pixel_size = 0.01
			l.modulate = Color(0.08, 0.08, 0.1)
			l.outline_size = 0
			l.shaded = false
			l.double_sided = false
			l.set_meta("painted", true)   # else the name layout lifts it off as a second name
			l.position = Vector3(sx * 18, 5.5, sz * 0.38)
			l.rotation.y = 0.0 if sz > 0 else PI
			st.add_child(l)
	# A warm light so ships docking nearby are lit by the station.
	var omni := OmniLight3D.new()
	omni.light_color = LIGHT
	omni.light_energy = 1.5
	omni.omni_range = 90.0
	omni.position = Vector3(0, 30, 0)
	st.add_child(omni)
	return st


func _process(delta: float) -> void:
	if _ring:
		_ring.rotation.y += spin * delta

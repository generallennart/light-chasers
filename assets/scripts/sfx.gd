class_name Sfx
## Sound effects (assets/sfx/*.wav, made by assets/src/sfx/make_sfx.py).
##
##   Sfx.play("cannon_fire", world_pos)       3D one-shot
##   Sfx.ui("ui_volley_ready")                flat (HUD) one-shot
##   Sfx.loop("fire_loop", node)              looping 3D sound on a node
##
## A few voices per sound at most, so a 10-gun volley stays a punch and not
## a wall of noise. Distances are metres (3 m ship cells).

const DIR := "res://assets/sfx/"
const MAX_VOICES := 6
## Per sound: base volume (dB) and how far it carries (unit size, metres).
const MIX := {
	"laser_fire": [-6.0, 60.0], "cannon_fire": [-2.0, 90.0], "rocket_launch": [-4.0, 80.0],
	"pd_fire": [-10.0, 40.0], "pod_launch": [-4.0, 60.0], "hit_hull": [-3.0, 70.0],
	"hit_shield": [-6.0, 70.0], "shield_down": [-2.0, 120.0], "part_destroyed": [-2.0, 100.0],
	"explosion_small": [-3.0, 90.0], "explosion_large": [0.0, 200.0], "explosion_huge": [3.0, 600.0],
	"reactor_blast": [1.0, 300.0], "door": [-8.0, 12.0], "thruster_loop": [-16.0, 25.0],
	"fire_loop": [-10.0, 10.0], "breach_loop": [-10.0, 10.0], "repair_loop": [-12.0, 8.0],
}
## Master switch (e.g. for screenshots and bots).
static var enabled := true
static var _streams: Dictionary = {}
static var _voices: Dictionary = {}   # name -> Array of players


static func _ok() -> bool:
	return enabled and DisplayServer.get_name() != "headless"


static func stream(name: String) -> AudioStream:
	if _streams.has(name):
		return _streams[name]
	var s: AudioStream = null
	var path := DIR + name + ".wav"
	if ResourceLoader.exists(path):
		s = load(path)
		if s is AudioStreamWAV and (name.ends_with("_loop") or name == "ambient_space"):
			s = s.duplicate()
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = int(s.get_length() * s.mix_rate)
	_streams[name] = s
	return s


static func _root() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.current_scene if tree and tree.current_scene else (tree.root if tree else null)


static func _track(name: String, p: Node) -> void:
	var list: Array = _voices.get(name, [])
	list = list.filter(func(x): return is_instance_valid(x))
	while list.size() >= MAX_VOICES:
		var old = list.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	list.append(p)
	_voices[name] = list


## A sound at a world position. pitch_var: random pitch spread (+-).
static func play(name: String, pos: Vector3, volume_db := 0.0, pitch_var := 0.06, parent: Node = null) -> void:
	if not _ok():
		return
	var s := stream(name)
	var root := parent if parent else _root()
	if s == null or root == null:
		return
	var m: Array = MIX.get(name, [0.0, 60.0])
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = m[0] + volume_db
	p.unit_size = m[1]
	p.max_db = 3.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	root.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	_track(name, p)


## A flat sound for the HUD (alarms, ready chimes, clicks).
static func ui(name: String, volume_db := 0.0) -> void:
	if not _ok():
		return
	var s := stream(name)
	var root := _root()
	if s == null or root == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db - 4.0
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	_track("ui:" + name, p)


## A looping sound that follows a node (fire in a room, thruster hum).
## Free the returned player (or the node) to stop it.
static func loop(name: String, node: Node3D, volume_db := 0.0) -> AudioStreamPlayer3D:
	if not _ok() or node == null:
		return null
	var s := stream(name)
	if s == null:
		return null
	var m: Array = MIX.get(name, [-10.0, 20.0])
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = m[0] + volume_db
	p.unit_size = m[1]
	p.autoplay = true
	node.add_child(p)
	return p


## Explosion sound picked by how big the blast is (metres).
static func boom(pos: Vector3, radius: float) -> void:
	if radius >= 30.0:
		play("explosion_huge", pos, 0.0, 0.03)
	elif radius >= 8.0:
		play("explosion_large", pos, 0.0, 0.05)
	else:
		play("explosion_small", pos, 0.0, 0.1)

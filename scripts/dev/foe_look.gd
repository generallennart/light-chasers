extends Node
## Dev: what an enemy ship looks like from the pilot's seat, held still in four
## poses: can you tell what it is? (vision 24 Dec: the shape tells it, no label)
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading --all-parts
##      --my-ship=Ranger --enemy-ship=X --foe-look=DIR [--foe-far=250]

const POSES := {"bow": Vector3(0.12, 0.45, 0), "flank": Vector3(0.12, PI * 0.5, 0), "stern": Vector3(0.12, PI + 0.45, 0), "above": Vector3(0.7, 0.8, 0)}

var arena: Node
var _dir := ""
var _far := 250.0
var _cloak := -1.0
var _me: Node3D
var _foe: Node3D
var _pose := Vector3.ZERO


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--foe-look="):
			_dir = a.trim_prefix("--foe-look=")
		elif a.begins_with("--foe-cloak-rest="):   # s its cloak still rests
			_cloak = float(a.trim_prefix("--foe-cloak-rest="))
		elif a.begins_with("--foe-far="):
			_far = float(a.trim_prefix("--foe-far="))
	DirAccess.make_dir_recursive_absolute(_dir)
	process_physics_priority = 1000
	process_priority = -1000
	_go.call_deferred()


func _physics_process(_delta: float) -> void:
	if _foe == null:
		return
	if _cloak >= 0.0:
		_foe.cloak = 3   # Cloak.RESTING
		_foe.cloak_t = _cloak
	_me.velocity = Vector3.ZERO
	_foe.velocity = Vector3.ZERO
	for i in _foe.online.size():   # lit as with its crew aboard: an empty ship's lamps are out
		_foe.online[i] = 1
	# Bow on: its nose looks back at us.
	_foe.global_basis = _me.global_basis * Basis(Vector3.RIGHT, _pose.x) * Basis(Vector3.UP, PI + _pose.y)
	_foe.global_position = _me.global_position - _me.global_basis.z * _far + _me.global_basis.y * _far * 0.06


func _process(_delta: float) -> void:
	if _foe:
		_foe.online.fill(1)


func _go() -> void:
	while _me == null:
		await get_tree().process_frame
		_me = arena.ships.get(arena._aboard())
	for id in arena.ships:
		if arena.ships[id].team != _me.team:
			_foe = arena.ships[id]
	await get_tree().create_timer(3.0).timeout
	for p in POSES:
		_pose = POSES[p]
		await get_tree().create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, p])
	get_tree().quit()

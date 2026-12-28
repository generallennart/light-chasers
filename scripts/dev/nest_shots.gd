extends Node
## Dev (--nest-shots=DIR, with a display): what a pilot sees of a pirate nest from
## its bow, its side and its back, as the plain view and the target window show it.
##   --offline --scenario=1 --test-mode --no-loading --my-ship=Ranger --enemy-ship=Ranger

const Pirates := preload("res://scripts/match/pirates.gd")

var arena: Node
var dir := ""
var me: Node
var nest: Node
var _at := Vector3(0, 0, -900)


func _ready() -> void:
	await get_tree().create_timer(2.0).timeout
	me = arena.ships.get(int(arena.crew[multiplayer.get_unique_id()].ship))
	var foe = arena.ships.get(arena._nearest_enemy(me.team, me.global_position))
	nest = arena.ships[arena.spawn_ship_at(Pirates.PIRATE_TEAM, Pirates.NEST_NAME, Pirates.nest_design(), me.global_position + _at, 0.0)]
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	for s in [me, nest]:
		s.set_meta("tutorial_safe", true)
		s.set_meta("bots_gone", true)
	me.target_id = nest.ship_id
	for far in [900, 600, 300]:
		for turn in [["bow", PI], ["side", PI * 0.5], ["back", 0.0]]:
			_at = Vector3(far * 0.12, -far * 0.08, -far)
			nest.rotation = Vector3(0, float(turn[1]), 0)
			await get_tree().create_timer(1.6).timeout
			get_viewport().get_texture().get_image().save_png("%s/%d_%s.png" % [dir, far, turn[0]])
	print("NEST SHOTS DONE")
	get_tree().quit(0)


func _physics_process(_d: float) -> void:
	if nest == null or not is_instance_valid(nest):
		return
	nest.global_position = me.global_position + me.global_basis * _at
	me.velocity = Vector3.ZERO
	me.ang_velocity = Vector3.ZERO
	me.target_id = nest.ship_id

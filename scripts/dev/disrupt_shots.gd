extends Node
## Shoots the CREW FROZEN picture of the DISRUPT sheet: you in the bridge under
## a stun EMP, the word over your helmet. tools/guides/disrupt_shots.sh runs it.

const Interior := preload("res://scripts/interior/interior.gd")

var arena: Node
var dir := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(4.0).timeout
	var me := multiplayer.get_unique_id()
	var s: Node = arena.ships[int(arena.crew[me].ship)]
	arena.request_stand()
	await get_tree().create_timer(1.0).timeout
	var room := 0
	for i in s.types.size():
		if s.types[i] in Defs.BRAINS:
			room = i
	Clarity.sheet_no_marks = true
	var t: Vector3i = Interior.nearest_walkable(s, s.cells[room])
	var at: Vector3 = Interior.open_spot(s, t, Interior.tile_center(t))
	arena._put_on_foot(me, s.ship_id, at)
	arena.controller.teleport(at)
	arena._sync_crew.rpc(arena.crew)
	await get_tree().create_timer(2.0).timeout
	arena.stun_person(me, Defs.STUN_TIME)
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/stun.png" % dir)
	print("DISRUPT SHOTS DONE")
	get_tree().quit(0)

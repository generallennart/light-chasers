class_name MenuBackdrop
extends SubViewportContainer
## Live 3D backdrop for the start menu: a system sky with a planet, a small
## fleet of preset ships drifting with their engines lit, and a slow camera
## drift. Pure looks: ships here have no network, no bots, no physics.
##   add_child(MenuBackdrop.new())   (full rect, behind the menu panels)

const ShipScript := preload("res://scripts/combat/combat_ship.gd")
const FLEET := [["Vanguard", 0, Vector3(0, 0, 0)], ["Ranger", 0, Vector3(30, 9, -34)],
	["Lancer", 0, Vector3(-16, 13, -52)]]
const SEED := 11
const SPEED := 14.0      # m/s: enough for the engines to burn
const SUN := Vector3(-0.75, 0.5, 0.45)   # over the viewer's left shoulder
## The world they fly to: a ringed gas giant, far ahead of the fleet.
const WORLD_AT := Vector3(1010, -60, -2380)
const WORLD_R := 900.0
const WORLD_SEED := 3

## Where on screen the fleet sits, in -1..1 of the half screen (x right, y up),
## so the menu can keep its panels clear of it. (0.5, 0) = right half.
@export var focus := Vector2(0.56, -0.12)

var _cam: Camera3D
var _t := 0.0
var _fleet: Node3D
var _world: Node3D


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	add_child(vp)
	Quality.apply_viewport(vp)
	var root := Node3D.new()
	vp.add_child(root)
	WorldArt.set_mood(root, "common", SEED, SUN, "blue_giant")
	var star := DirectionalLight3D.new()   # the galaxy lights its own; here nobody does
	star.name = "StarLight"
	root.add_child(star)
	star.look_at_from_position(SUN, Vector3.ZERO)
	WorldArt.paint_light(star, Color(1.0, 0.95, 0.88), 1.9)
	_fleet = Node3D.new()
	root.add_child(_fleet)
	_world = WorldArt.planet(WORLD_R, WORLD_SEED, SUN, 0)
	root.add_child(_world)
	var id := 900
	for f in FLEET:
		var s: Node3D = ShipScript.new()
		s.setup({"id": id, "team": f[1], "design": f[0], "pos": f[2]})
		id += 1
		_fleet.add_child(s)
		s.set_view_team(f[1])
		s.set_process(false)
		s.set_physics_process(false)
		for l in s.find_children("*", "Label3D", true, false):
			l.visible = false   # no name plates in the backdrop
		var sh = s.get("_shield_mesh")
		if sh is Node3D:
			sh.visible = false   # no shield bubbles either
	_cam = Camera3D.new()
	_cam.fov = 42
	_cam.far = 20000
	root.add_child(_cam)
	_place_camera()


func _process(delta: float) -> void:
	_t += delta
	_fleet.position = Vector3(0, sin(_t * 0.4) * 0.6, -_t * SPEED)
	_fleet.rotation.z = sin(_t * 0.25) * 0.03
	_place_camera()


func _place_camera() -> void:
	# Behind and a little above the fleet, its engines towards us, the world
	# they are going to filling the sky ahead.
	var target := _fleet.position + Vector3(2, 4, -14)
	_world.position = Vector3(0, 0, _fleet.position.z) + WORLD_AT
	var a := -0.5 + sin(_t * 0.05) * 0.06
	var dist := 118.0
	_cam.position = target + Vector3(sin(a), 0.2, cos(a)) * dist
	_cam.look_at(target)
	var half_h := dist * tan(deg_to_rad(_cam.fov * 0.5))
	var aspect := size.x / maxf(size.y, 1.0)
	_cam.h_offset = -focus.x * half_h * aspect
	_cam.v_offset = -focus.y * half_h

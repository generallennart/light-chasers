extends Node
## Dev (sound thread): lets SpaceSound play outside a match, in the space
## tour and galleries. A one-system stand-in for the galaxy, with a
## Phenomena that reads the tour's clock.
##   SoundStage.attach(host, system_dict, func(): return t)

class FakeArena extends Node:
	var match_rules = null
	var _time := 0.0
	var rock_info: Array = []
	var crew := {}
	var ships := {}

var data := {"systems": []}
var built := true
var arena: FakeArena
var phenomena: Node
var _sys: Dictionary
var _clock: Callable


static func attach(host: Node, s: Dictionary, clock: Callable) -> Node:
	var g = load("res://assets/scripts/dev/sound_stage.gd").new()
	g.name = "SoundStage"
	g._sys = s
	g._clock = clock
	g.data.systems = [s]
	g.arena = FakeArena.new()
	g.add_child(g.arena)
	g.phenomena = Phenomena.new(g)
	g.phenomena.arena = g.arena
	g.add_child(g.phenomena)
	host.add_child(g)
	g.add_child(SpaceSound.new(g))
	return g


var _combat := "--combat" in OS.get_cmdline_user_args()
var _next_shot := 40.0


func _process(_d: float) -> void:
	arena._time = float(_clock.call())
	# --combat: a short exchange from tour second 10 to 18 and an alert at 20,
	# to hear the space beds dip under the fight.
	var cam := get_viewport().get_camera_3d()
	if _combat and cam and arena._time >= _next_shot and arena._time < 51.0:
		var at := cam.global_position + cam.global_transform.basis * Vector3(randf_range(-30, 30), -10, -60)
		if arena._time < 48.0:
			Sfx.weapon("laser_m", at)
			Sfx.hit(at + Vector3(5, 0, -20), 0.4)
			_next_shot += 1.1
		else:
			Sfx.alert("alert_breach")
			_next_shot = 99.0


func system(_i: int) -> Dictionary:
	return _sys


func system_of(_p: Vector3) -> int:
	return int(_sys.get("id", 0))

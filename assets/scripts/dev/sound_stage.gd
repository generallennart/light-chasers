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


func _process(_d: float) -> void:
	arena._time = float(_clock.call())


func system(_i: int) -> Dictionary:
	return _sys


func system_of(_p: Vector3) -> int:
	return int(_sys.get("id", 0))

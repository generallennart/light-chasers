extends "res://scripts/dev/systems_test.gd"
## Dev clip (-- --offline --spectate --boost-clip, with --write-movie): a
## Lancer flies, boosts (plumes stretch, boosters light), lets go, then a
## Wasp hooks it and the boost is refused with the reason on screen.

var _cam: Camera3D
var _label: Label
var _ship: Node
var _hooker: Node


func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES
	_cam = Camera3D.new()
	_cam.far = 20000.0
	get_tree().root.add_child(_cam)
	var layer := CanvasLayer.new()
	layer.layer = 100
	_label = Label.new()
	_label.position = Vector2(40, 130)
	_label.add_theme_font_size_override("font_size", 30)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	layer.add_child(_label)
	get_tree().root.add_child(layer)
	await _frames(3)
	await _clear()
	_ship = _spawn(0, "Lancer", Vector3(0, 400, 0), 0.0)
	_spawn(1, "Ranger", Vector3(60, 400, -900), PI)
	_occupy(_ship, "helm")
	await _frames(3)
	await _phase("Lancer: plain thrust", {"move": Vector3(0, 0, -1)}, 3.0)
	await _phase("SHIFT held: BOOST", {"move": Vector3(0, 0, -1), "boost": true}, 4.0)
	await _phase("Shift let go: boosters rest", {"move": Vector3(0, 0, -1)}, 2.0)
	_hooker = _spawn(1, "Wasp", _ship.global_position + _ship.global_basis.z * 70.0 + Vector3(8, 0, 0), 0.0)
	await _frames(3)
	var bite := 0
	for i in _ship.types.size():
		if Defs.family(_ship.types[i]) == "hull":
			bite = i
			break
	ShipSystems.hook_latch(_hooker, "", _ship, bite, arena)
	await _phase("", {"move": Vector3(0, 0, -1), "boost": true}, 4.0)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


func _phase(text: String, helm: Dictionary, secs: float) -> void:
	var n := int(secs * Engine.physics_ticks_per_second)
	for k in n:
		_ship.inputs["helm"] = helm
		var why: String = ShipSystems.boost_blocked(_ship, arena) if helm.get("boost", false) else ""
		_label.text = text if text != "" else ("SHIFT held: BOOST REFUSED - " + why if why != "" else "boost")
		if helm.get("boost", false) and why == "":
			_label.text += "   (boosting, %d m/s)" % int(_ship.velocity.length())
		elif text != "":
			_label.text += "   (%d m/s)" % int(_ship.velocity.length())
		await _frames(1)


func _process(_delta: float) -> void:
	if _ship == null or not is_instance_valid(_ship):
		return
	_cam.current = true
	var b: Basis = _ship.global_basis
	var want: Vector3 = _ship.global_position + b.z * 34.0 + b.x * 22.0 + b.y * 12.0
	_cam.global_position = want
	_cam.look_at(_ship.global_position - b.z * 10.0, Vector3.UP)

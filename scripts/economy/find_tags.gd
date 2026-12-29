class_name FindTags
extends Node
## The names of a system's finds, in space: DERELICT on the old wreck, CACHE among the
## drifting goods; the same word as in the news and on the map (vision, 29 Dec). Only
## what your team knows, and gone with the find. An abandoned ship names itself (Sides).

const Map := preload("res://scripts/galaxy/galaxy_hud.gd")
const EVERY := 0.5         # s
const ON_WRECK := 250.0    # m from a derelict's place to the wreck that is it

var view: Node             # EconView
var tags := {}             # place -> Label3D (guard reads it)
var _wait := 0.0


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = EVERY
	var arena: Node = view.arena()
	var g = arena.get("galaxy")
	if g == null or not g.built:
		return
	var team := int(arena.crew.get(multiplayer.get_unique_id(), {}).get("team", -1))
	var here := {}
	for f: Array in g.finds_known(team, g.view_system) if team >= 0 else []:
		var words: String = Map.FIND_WORDS.get(f[0], "") if f[0] != "half_ship" else ""
		if words == "":
			continue
		here[f[1]] = true
		if is_instance_valid(tags.get(f[1])):
			continue
		var tag: Label3D = null
		if f[0] == "derelict":
			tag = view.tag_near(f[1], ON_WRECK)
		else:
			tag = view.wreck_tag(5.0)
			var spot := Node3D.new()   # its line leads to the middle of the goods
			add_child(spot)
			spot.global_position = f[1]
			tag.position.y = 24.0      # over them
			spot.add_child(tag)
			tag.visible = false   # the declutter places it, as a wreck's
			tag.set_meta("declutter_hidden", true)
			g._label_scan_t = -10.0
		if tag != null:
			tag.text = words
			tag.set_meta("label_within", Clarity.SIGHT_RADIUS)   # as near as a ship is seen: no pointer across the system
			tag.set_meta("steps_aside", true)
			tags[f[1]] = tag
	for at: Vector3 in tags.keys():
		if not here.has(at):
			if is_instance_valid(tags[at]) and tags[at].get_parent().get_parent() == self:
				tags[at].get_parent().queue_free()
			tags.erase(at)

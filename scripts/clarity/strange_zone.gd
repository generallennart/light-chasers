class_name StrangeZone
extends Node3D
## The zone a strange warhead leaves (vision 23 Dec, specs/strange-zone-words-plan.md):
## art's haze, its world label, its line on the YOU plate and its ring on the
## globe. All words come with the dust, never into the silence before it. It
## runs the rule of the haze near a strange star, so it has the same name.
## In group "strange_zones"; made on every machine by combat_arena._strange_cloud_fx.

const NEAR := 2000.0   # m: from here on it is named in the world and on the globe
const NAME := "STRANGELETS"

var radius := 140.0
var life := 150.0
var wait := 0.0        # s of silence before the dust and the words
var sys := -1
var age := 0.0
var label: Label3D


static func make(parent: Node, at: Vector3, r: float, life_s: float, wait_s: float, sys_id: int, age_s := 0.0) -> StrangeZone:
	var z := StrangeZone.new()
	z.name = "StrangeZone"
	z.radius = r
	z.life = life_s
	z.wait = wait_s
	z.sys = sys_id
	z.age = age_s
	z.add_to_group("strange_zones")
	parent.add_child(z)
	z.global_position = at
	z.label = PhenomenaArt.label("", Vector3(0, r * 0.6, 0), ArtFx.STRANGE_TINT.lerp(Color.WHITE, 0.45))
	z.label.set_meta("no_rest", true)   # it grows
	z.label.set_meta("label_zone", NEAR)      # Galaxy: shown from here on, before other hazards
	z.label.add_to_group("world_labels")      # Galaxy places it among the other labels
	Clarity.style_world_label(z.label)
	z.add_child(z.label)
	z._process(0.0)
	return z


## The zone at this spot of this system, null if there is none.
static func find(n: Node, at: Vector3, sys_id: int) -> StrangeZone:
	for z: StrangeZone in n.get_tree().get_nodes_in_group("strange_zones"):
		if z.sys == sys_id and z.global_position.distance_to(at) < 0.5 and not z.is_queued_for_deletion():
			return z
	return null


## The host's word on how old it is. The haze runs ahead by the same time, so
## it fades with the words.
func set_age(a: float) -> void:
	var late := a - age
	if absf(late) < 0.25:
		return   # the way here takes that long
	age = a
	if late > 0.0:
		for n in get_children():
			if n.has_meta("tween"):
				(n.get_meta("tween") as Tween).custom_step(late)


func speaks() -> bool:
	return age >= wait and age < life


## What is left, in steps of 10 s and in single seconds at the end.
static func left_text(s: float) -> String:
	return "%d s left" % (ceili(s) if s <= 10.0 else ceili(s / 10.0) * 10)


## In the world it says whom it harms; on your plate that is you.
func world_line() -> String:
	return "%s · convert any ship's unshielded parts, %s" % [NAME, left_text(life - age)]


func plate_line() -> String:
	return "%s · convert unshielded parts, %s" % [NAME, left_text(life - age)]


func _process(dt: float) -> void:
	age += dt
	if age >= life:
		queue_free()
		return
	visible = Clarity.view_sys < 0 or sys < 0 or sys == Clarity.view_sys
	if speaks():
		label.text = world_line()
	if Clarity.view_sys < 0:
		label.visible = false   # no galaxy to place it: body_warn draws the plate (_draw_zone_names)


## The zones that speak in ship s's system, nearest first.
static func near(s: Node, reach: float) -> Array:
	var out: Array = s.get_tree().get_nodes_in_group("strange_zones").filter(func(z: StrangeZone) -> bool:
		return z.speaks() and (z.sys < 0 or s.get("system") == null or int(s.system) < 0 or int(s.system) == z.sys) \
			and z.global_position.distance_to(s.global_position) < reach)
	out.sort_custom(func(a: StrangeZone, b: StrangeZone) -> bool:
		return a.global_position.distance_squared_to(s.global_position) < b.global_position.distance_squared_to(s.global_position))
	return out


## The plate's line for ship s, "" outside every zone.
static func line_at(s: Node) -> String:
	for z: StrangeZone in near(s, NEAR):
		if z.global_position.distance_to(s.global_position) <= z.radius:
			return z.plate_line()
	return ""

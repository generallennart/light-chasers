class_name FieldPost
extends RefCounted
## FIELD POST: the first base a team builds itself (plan: specs/field-post-plan.md,
## passed by vision 23 Dec 2026). A kit printed at a yard, loaded into one empty
## storage room of a ship, unfolded in open space; then it grows by additions.
##
## The post is ONE fixed design with a place for every addition. Parts not
## there yet are ghosts (planned, never built), so nothing is ever placed by
## hand and no addition can block another. This file holds the design and the
## rules that need no match; field_posts.gd runs them.
##
## Off unless Net.settings.field_posts or --field-posts.

const NAME := "Field post"
const KIT := "post_kit"            # Items.KINDS
const KIT_VALUE := 960.0          # refinery included (vision 24 Dec)
const KIT_SHARE := {"ferrite": 0.6, "volatiles": 0.4}   # by value
const UNFOLD_TIME := 60.0          # s
const UNFOLD_RANGE := 100.0        # m from hull to hull; farther and the work stops
const UNFOLD_SPEED := 20.0         # m/s, the carrier must be slower to start
const MAX_POSTS := 2               # per team at a time
const MAX_PLACES := 5              # of the seven drawn
## On a landing site it stands on its far end: nothing comes from below, so guns
## and a shield there make no sense, and there is one place less to fill.
const GROUND_PLACES := 4
const GROUND_CLOSED := ["guns2", "shield2"]
const FOOT := 6.0                  # m its far end stands over the ground
const WALLS := 40.0
## In a fight a post is a small Outpost (vision 24 Dec; --post-raid): one
## corvette gives up or leaves badly hurt, one frigate silences a post with guns
## and a shield in 2 to 3 minutes and pays for it. Lobby "post_systems".
const SYSTEMS_HP := 2.3
const SHOT_APART := 4000.0          # damage a silent post takes before it breaks up: a frigate flown by bots needs 55 to 60 s
const TURN_GAP := 1.6               # s between the volleys of two of its gunners
const OWN_CP := 40                # it has no command room: the frame runs its own guns and shields

## What a player can add: name, line, price (0 = the sum of its parts), places it may take.
const ADDITIONS := {
	"storage": {"name": "Storage", "line": "2 more storages", "at": ["storage"]},
	"guns": {"name": "Guns", "line": "3 lasers and 1 point defence", "at": ["guns", "guns2"]},
	"heavy": {"name": "Heavy gun", "line": "1 large laser", "at": ["heavy"]},
	"shield": {"name": "Shield", "line": "1 large shield, one side", "at": ["shield", "shield2"]},
	"medbay": {"name": "Medbay", "line": "heal and wake up here", "at": ["medbay"], "price": 250.0},
}


static func switched_on() -> bool:
	return bool(Net.settings.get("field_posts", false)) or "--field-posts" in OS.get_cmdline_user_args()


## Seats: a ship knows four gunners (gun1 to gun4), a gun on a fifth never fires.
## [place, part, x, y, z, seat or storage room, facing, rot]; place "" = the kit.
## A long truss along z with the dock at the front end; rooms hang off its corridor.
static func _parts() -> Array:
	var out := []
	for z in range(-9, 10):
		out.append(["", "hull", 0, 0, z, "", "", 0])
	out[0][1] = "dock"
	out[0][6] = "front"
	var room := func(place: String, x: int, z: int, zone: String) -> void:
		for dx in 2:
			for dz in 2:
				out.append([place, "cargo", x + dx, 0, z + dz, zone, "", 0])
	# The kit: four storages (each kind of ore and what is made of it needs its own), power, air, a hatch, two lasers, two point defence guns.
	room.call("", 1, -6, "za")
	room.call("", -2, -6, "zb")
	room.call("", 1, 3, "zc")
	room.call("", -2, 3, "zd")
	out.append(["", "reactor", 1, 0, -1, "", "", 0])
	out.append(["", "o2", -1, 0, -1, "", "", 0])
	out.append(["", "hatch", -1, 0, 0, "", "left", 0])
	out.append(["", "laser", 0, 1, -9, "gun1", "front", 0])
	out.append(["", "laser", 0, 1, 8, "gun2", "back", 0])
	out.append(["", "pd", 0, 1, -6, "", "", 0])
	out.append(["", "pd", 0, 1, 4, "", "", 0])
	for c in [[1, -8], [-1, -8], [1, 1], [2, 1], [1, -2], [2, -2], [3, -1], [3, 0], [-1, 1], [1, 9], [-1, 9]]:
		out.append(["", "armor", c[0], 0, c[1], "", "", 0])
	# Additions.
	room.call("storage", 1, -4, "ze")
	room.call("storage", -2, -4, "zf")
	out.append(["guns", "hull", 0, 1, -3, "", "", 0])
	out.append(["guns2", "hull", 0, 1, 5, "", "", 0])
	out.append(["guns", "laser", 1, 1, -3, "gun3", "right", 1])
	out.append(["guns", "laser", -2, 1, -3, "gun3", "left", 1])
	out.append(["guns", "pd", 0, 1, -2, "", "", 0])
	out.append(["guns", "laser_heavy", 0, 2, -3, "gun1", "front", 0])   # on top: sees over the rest, follows frigates and bigger
	out.append(["guns2", "laser_heavy", 0, 2, 5, "gun2", "back", 0])
	out.append(["guns2", "laser", 1, 1, 5, "gun4", "right", 1])
	out.append(["guns2", "laser", -2, 1, 5, "gun4", "left", 1])
	out.append(["guns2", "pd", 0, 1, 6, "", "", 0])
	out.append(["heavy", "laser_l", 0, 1, 0, "gun3", "right", 1])
	out.append(["shield", "shield_l", -1, -1, -9, "", "front", 0])
	out.append(["shield2", "shield_l", -1, -1, 4, "", "back", 0])
	out.append(["", "refinery", 1, 0, 6, "", "", 0])
	out.append(["medbay", "medbay", -2, 0, 6, "", "", 0])
	return out


## The whole post. built = false: everything is planned (a kit just opened).
static func design(built := true) -> Dictionary:
	var cells := []
	var places := []
	for p in _parts():
		cells.append([p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[0] != "" or not built])
		places.append(p[0])
	return {"name": NAME, "note": "A base your team built: dock, storage, two lasers.", "cells": cells,
		"base": true, "places": places, "own_cp": OWN_CP,
		"systems_hp": float(Net.settings.get("post_systems", SYSTEMS_HP))}


## Its gunners fire in turn, not all at once: a shield under steady fire never
## gets the pause it needs to charge again. True = nobody else has just fired.
static func turn_of(p: Node, seat: String) -> bool:
	for i in p.types.size():
		var w: String = str(Defs.MODULES[p.types[i]].get("weapon", ""))
		if w != "" and p.hp[i] > 0.0 and p.seat_of[i] != seat and Defs.WEAPONS[w].charge - p.cooldown[i] < TURN_GAP:
			return false
	return true


## Part indices of a place ("" = what the kit brings).
static func parts_of(d: Dictionary, place: String) -> Array:
	var out := []
	for i in d.places.size():
		if d.places[i] == place:
			out.append(i)
	return out


static func is_post(s: Node) -> bool:
	return s.design.has("places")


## Host: a post whose reactor died stays as a wreck (Hulk): anyone may go aboard,
## rebuild the reactor and take it. Unless little of it is left, or it was still
## unfolding.
static func stands(p: Node) -> bool:
	return not p.get_meta("post", {}).get("kit", false) and Outpost.hull_left(p) >= Outpost.WRECKED_BELOW


static func hull_points(p: Node) -> float:
	var out := 0.0
	for i in p.types.size():
		out += p.hp[i]
	return out


## With no power it falls apart after SHOT_APART damage: about a minute of a
## frigate's fire, then the site is free.
static func shot_apart(p: Node) -> bool:
	return float(p.get_meta("silent_hp", 0.0)) - hull_points(p) >= SHOT_APART


static func on_ground(p: Node) -> bool:
	return bool(p.get_meta("post", {}).get("ground", p.get_meta("post_ground", false)))


## The kit's laser at the far end would fire into the ground: it stays away there.
static func buried(p: Node, i: int) -> bool:
	return on_ground(p) and p.design.places[i] == "" and p.types[i] == "laser" and p.seat_of[i] == "gun2"


static func max_places(p: Node) -> int:
	return GROUND_PLACES if on_ground(p) else MAX_PLACES


## The places an addition may take at this post.
static func places(p: Node, what: String) -> Array:
	return ADDITIONS[what].at.filter(func(pl): return not (pl in GROUND_CLOSED and on_ground(p)))


## Its dock to the sky, from its middle down to the ground.
static func stand(up: Vector3) -> Array:
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var deep := 0.0
	for c in design(false).cells:
		deep = maxf(deep, float(c[3]) * Unit.CELL)
	return [Basis(side, side.cross(up), up * -1.0), deep + FOOT]


static func price(what: String) -> float:
	var a: Dictionary = ADDITIONS[what]
	if a.has("price"):
		return a.price
	var d := design()
	var v := WALLS
	for i in parts_of(d, a.at[0]):
		v += EconDefs.value_of(EconDefs.part_cost(d.cells[i][0]))
	return roundf(v / 10.0) * 10.0


static func cost_of(value: float) -> Dictionary:
	var out := {}
	for m in KIT_SHARE:
		out[m] = value * KIT_SHARE[m] / EconDefs.MATERIALS[m].value
	return out

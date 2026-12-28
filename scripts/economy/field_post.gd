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
## On since v0.21 (G 28 Dec 2026), and the landing sites with them;
## Net.settings.field_posts = false or --off=field_posts switches both off.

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
const WALLS := 40.0
## In a fight a post is a small Outpost (vision 24 Dec; --post-raid): one
## corvette gives up or leaves badly hurt, one frigate silences a post with guns
## and a shield in 2 to 3 minutes and pays for it. Lobby "post_systems".
## Marks since 28 Dec (vision): three Rangers in 2 to 4 minutes with at most one
## lost, a full Vanguard at least 100 s from any side. Bots who call the reactor
## (--post-mark): 133 to 222 s and 139 to 146 s, one or two Rangers lost (nobody
## mends their cockpits in the bench).
const SYSTEMS_HP := 3.2
## The reactor's own number. Plates before it did the opposite of the marks: the
## Vanguard's few heavy shells went through them (82 s by hand), the Rangers' many
## small bolts did not (over 6 minutes). Lobby "post_reactor".
const REACTOR_HP := 10.0
const SHOT_APART := 3000.0          # damage a silent post takes before it breaks up: 38, 40 and 60 s of a Vanguard, 70 s of three Rangers
const TURN_GAP := 1.6               # s between the volleys of two of its gunners
## Its gunners leave the engines of anything under frigate size alone: whoever
## turns away in time gets away hurt (vision 24 Dec). Ships its slow roof guns
## can follow, and raiders of an Outpost, lose engines too.
## What they shoot at on frigates and bigger, as the Outpost's staff do: never
## the guns. When they did, one raider lost them all and died there, the next
## left unhurt.
const STAFF_AIM_BIG := ["hull", "armor", "thruster", "shield"]
## Corvettes and smaller: no engines (above) and no guns either, three Rangers
## without one circled a whole post for ten minutes.
const STAFF_AIM := ["hull", "armor", "shield"]
const STAFF_SPARES := 9.0           # m from cockpit and reactor (staff_part)
const STAFF_SHARE := 10.0           # s on one raider, then on the next in reach
const KIT_GUNS := 2                 # lasers that come with the kit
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
	return bool(Net.settings.get("field_posts", true))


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
	for c in [[1, -8], [-1, -8], [1, 9], [-1, 9]]:
		out.append(["", "armor", c[0], 0, c[1], "", "", 0])
	# Round the reactor plain hull (see REACTOR_HP).
	for c in [[1, 1], [2, 1], [1, -2], [2, -2], [3, -1], [3, 0], [-1, 1]]:
		out.append(["", "hull", c[0], 0, c[1], "", "", 0])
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
		"systems_hp": float(Net.settings.get("post_systems", SYSTEMS_HP)),
		"reactor_hp": float(Net.settings.get("post_reactor", REACTOR_HP))}


## How much faster part i of a silent post is rebuilt: its reactor stands many
## times more than other machinery, but whoever takes the post still needs the
## same two minutes for it.
static func mend_worth(s: Node, i: int) -> float:
	if not s.design.has("reactor_hp") or Defs.family(s.types[i]) != "reactor" or not Hulk.is_wreck(s):
		return 1.0
	return maxf(1.0, float(s.design.reactor_hp) / float(s.design.systems_hp))


## The part of a corvette or a smaller ship they shoot at, one its hull does not
## cover. A lone raider gets it anywhere; of a group they hit the outer parts:
## near the cockpit a Ranger with 90 % of its hull was gone at one volley, and
## two of three never came home.
static func staff_part(p: Node, foe: Node) -> int:
	if not p.has_meta("staff_group"):   # the last one left of a group is still of that group
		return BotBrain._open_part(p, foe, STAFF_AIM)
	var hearts := range(foe.types.size()).filter(func(i): return foe.hp[i] > 0.0 and (foe.types[i] in Defs.BRAINS or Defs.family(foe.types[i]) == "reactor"))
	var outer := []
	var best := -1
	var far := -1.0
	for i in foe.types.size():
		if foe.hp[i] <= 0.0 or not Defs.family(foe.types[i]) in STAFF_AIM or not BotBrain._open_to(p, foe, i):
			continue
		var d := INF
		for h in hearts:
			d = minf(d, foe.cell_pos(i).distance_to(foe.cell_pos(h)))
		if d >= STAFF_SPARES:
			outer.append(i)
		if d > far:
			far = d
			best = i
	return outer.pick_random() if not outer.is_empty() else best if best >= 0 else BotBrain._open_part(p, foe, STAFF_AIM)


## Whom its gunners shoot at: with several raiders in reach each in turn.
static func shares_fire(p: Node, nearest: Node, arena: Node) -> Node:
	var near := []
	var reach: float = Defs.WEAPONS.laser.range
	var all := 0
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team != p.team and arena.same_space(p, s) and BotBrain.sees(p, s, arena):
			var d := BotBrain.dist_to(p, s)
			all += int(d < reach * 2.0)   # the first of a group to come close is not alone
			if d < reach:
				near.append(id)
	var now := Engine.get_physics_frames()
	if now - int(p.get_meta("staff_seen", 0)) > 30 * Engine.physics_ticks_per_second:
		p.remove_meta("staff_group")   # another raid
	p.set_meta("staff_seen", now)
	if all > 1:
		p.set_meta("staff_group", true)
	if near.is_empty():
		return nearest
	near.sort()
	var id: int = near[int(Engine.get_physics_frames() / (STAFF_SHARE * Engine.physics_ticks_per_second)) % near.size()]
	if id != int(p.get_meta("staff_foe", 0)):
		p.set_meta("staff_foe", id)
		p.target_module = -1   # a part of the last one
	return arena.ships[id]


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


## The part the gunners of a ship shoot at on a silent post: the one with the
## most left in it, until it is gone.
static func thickest(p: Node) -> int:
	var best := int(p.get_meta("apart_aim", 0))
	if best < p.hp.size() and p.hp[best] > 0.0:
		return best
	for i in p.types.size():
		if p.hp[i] > p.hp[best]:
			best = i
	p.set_meta("apart_aim", best)
	return best


## The target window's line for a silent post: why it is quiet, how to take it,
## and once somebody shoots at it how far that is.
static func silent_words(p: Node) -> String:
	var done := roundi(100.0 * float(p.get_meta("apart", 0.0)))
	return "REBUILD ITS REACTOR to take it" + ("  ·  %d %% shot apart" % done if done > 0 else ", or shoot it apart")


## What it takes to silence a base, for the target window: a lone corvette must
## read it before the first shot (vision 24 Dec). "" = not a base, or silent.
## Measured with --post-raid and the vault bench.
static func built_to(b: Node) -> String:
	if not b.alive or not Outpost.is_base(b):
		return ""
	var guns := 0
	for i in b.types.size():
		if Defs.family(b.types[i]) in ["laser", "cannon", "rocket"] and b.hp[i] > 0.0 and not b.ghost[i]:
			guns += 1
	# The two small lasers of a bare kit are no such thing: measured was a post
	# that bought guns (QA raided it by hand, 28 Dec).
	return "no guns left" if guns == 0 else "" if guns <= KIT_GUNS else "takes a frigate or three corvettes"


static var _shot := false   # a shot is on its way through a silent post: counted already

static func count_shot(s: Node, damage: float) -> void:
	if s.wreck >= 0.0 and is_post(s):
		count_hit(s, damage)
		s.set_meta("apart_hits", int(s.get_meta("apart_hits", 0)) + 1)
		_shot = true


static func count_done() -> void:
	_shot = false


## The same as the target window writes it, under the base's name: "Takes a
## frigate or three corvettes" (vision 24 Dec), "" for ships and silent posts.
static func base_words(b: Node) -> String:
	var what := built_to(b)
	return what.left(1).to_upper() + what.substr(1)


## With no power it falls apart after SHOT_APART damage: about a minute of a
## frigate's fire, then the site is free. Every hit counts, on broken parts too:
## counted by the hull that was left, 70 s of a frigate were 200 points and it
## went back up when a part broke off (QA round 42).
## A shot counts with its full force, not with what plates let through: behind
## armour the same guns took 32 or 138 s.
static func count_hit(p: Node, amount: float) -> void:
	if _shot:
		return
	p.set_meta("apart_dmg", float(p.get_meta("apart_dmg", 0.0)) + maxf(amount, 0.0))


static func shot_apart(p: Node) -> bool:
	return apart(p) >= 1.0


## How much of SHOT_APART a silent post has taken, 0 to 1 (host).
static func apart(p: Node) -> float:
	return clampf(float(p.get_meta("apart_dmg", 0.0)) / SHOT_APART, 0.0, 1.0)


static func on_ground(p: Node) -> bool:
	return bool(p.get_meta("post", {}).get("ground", p.get_meta("post_ground", false)))


## On a world the kit's laser at the far end would fire into the ground. It stands
## at the side there, in the first place for guns at that end, which is closed.
static func moved(p: Node) -> Array:
	return parts_of(p.design, "guns2").filter(func(i): return p.types[i] == "hull" or (p.types[i] == "laser" and p.facing_of[i] == "right")) if on_ground(p) else []


static func buried(p: Node, i: int) -> bool:
	return on_ground(p) and p.design.places[i] == "" and p.types[i] == "laser" and p.seat_of[i] == "gun2"


static func max_places(p: Node) -> int:
	return GROUND_PLACES if on_ground(p) else MAX_PLACES


## The places an addition may take at this post.
static func places(p: Node, what: String) -> Array:
	return ADDITIONS[what].at.filter(func(pl): return not (pl in GROUND_CLOSED and on_ground(p)))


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

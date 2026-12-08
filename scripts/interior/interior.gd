class_name ShipInterior
extends Node3D
## The inside of a ship: "ships have a life inside of them".
##
## ONE SHIP MODEL: the interior is the inside of the real ship. Every module
## cell of the ship's grid is a room (or corridor) in exactly the same place,
## on the deck of its own height: the shield generator inside sits where the
## shield generator is outside. Armour cells are solid. Decks connect through
## ladders where two rooms are stacked.
##
## The node is a child of the ship, scaled by combat_ship.CELL / TILE, so its
## own units are "crew metres" (a tile is TILE wide, a body 1.8 tall) while in
## the world each tile is exactly one ship cell. Crew positions are stored in
## these interior-local units. The host only uses the static layout
## functions; clients also build and animate the geometry.
##
## Tiles are Vector3i(x, deck, z) = the module cell itself.

const TILE := 3.0
## Walls are cut down to waist-chest height (doll-house cutaway, like The
## Sims or FTL seen from above) so the raised camera sees into every room.
const WALL_H := 1.5
const BODY_Y := 0.9
const BODY_R := 0.35
## How far a crew member reaches from where they stand (to a tile centre).
const REACH := 2.4
const STRUCTURE := ["hull", "armor"]
const FLAT := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const UPDOWN := [Vector3i(0, 1, 0), Vector3i(0, -1, 0)]

var ship: Node
var _tile_nodes: Dictionary = {}     # Vector3i -> {"floor": mat, "light": OmniLight3D, "root": Node3D}
var _machines: Array = []            # per module: {"mat", "node", "label"} or null
var _wall_mat: StandardMaterial3D
var _fire_fx: Dictionary = {}        # Vector3i -> Node3D
var _door_nodes: Dictionary = {}     # Vector4i -> MeshInstance3D
var _door_mats := {}
var _breach_fx: Dictionary = {}      # Vector3i -> Node3D
var _decks: Dictionary = {}          # deck -> Node3D (all geometry of that deck)


# --- Layout (host and clients) ----------------------------------------------------

## Vector3i tile -> module indices in that cell.
static func tiles(s: Node) -> Dictionary:
	if s.has_meta("interior_tiles"):
		return s.get_meta("interior_tiles")
	var out := {}
	for i in s.cells.size():
		for t: Vector3i in s.cells_of(i):
			if not out.has(t):
				out[t] = []
			out[t].append(i)
	s.set_meta("interior_tiles", out)
	return out


## Floor height of a deck in interior units (the bottom of the ship cell).
static func floor_y(deck: int) -> float:
	return deck * TILE - TILE / 2.0


static func tile_of(local: Vector3) -> Vector3i:
	return Vector3i(roundi(local.x / TILE), roundi((local.y - BODY_Y + TILE / 2.0) / TILE), roundi(local.z / TILE))


## Where a standing body's centre is on tile t.
static func tile_center(t: Vector3i) -> Vector3:
	return Vector3(t.x * TILE, floor_y(t.y) + BODY_Y, t.z * TILE)


## Tiles you can walk on: any module cell that is not armour.
static func walkable(s: Node, t: Vector3i) -> bool:
	var col: Array = tiles(s).get(t, [])
	return not col.is_empty() and s.types[col[0]] != "armor"


static func can_stand(s: Node, local: Vector3) -> bool:
	for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		if not walkable(s, tile_of(local + Vector3(d.x, 0, d.y) * BODY_R)):
			return false
	return true


## Slide a step along walls: try the full move, then each axis alone.
## Closed doors stop enemies (friendly crew open them as they pass).
static func move(s: Node, from: Vector3, step: Vector3, friendly := true) -> Vector3:
	step.y = 0.0
	for to in [from + step, from + Vector3(step.x, 0, 0), from + Vector3(0, 0, step.z)]:
		if can_stand(s, to) and (friendly or not door_blocks(s, tile_of(from), tile_of(to))):
			return to
	return from


## Ladder: the tile above (dir 1) or below (dir -1) if both are rooms.
## Returns the new position, or from if there is no way.
static func climb(s: Node, from: Vector3, dir: int) -> Vector3:
	var t := tile_of(from)
	var n := t + Vector3i(0, dir, 0)
	if not walkable(s, n):
		return from
	var to := tile_center(n)
	to.x = from.x
	to.z = from.z
	return to if can_stand(s, to) else tile_center(n)


static func has_ladder(s: Node, t: Vector3i, dir: int) -> bool:
	return walkable(s, t) and walkable(s, t + Vector3i(0, dir, 0))


# --- Doors (FTL): between a room and its neighbours on the same deck -------------

const DOOR_OPEN := 0
const DOOR_CLOSED := 1
const DOOR_BROKEN := -1


## Door key: the lower tile plus the axis to its neighbour (0 = +x, 1 = +z).
static func door_key(a: Vector3i, b: Vector3i) -> Vector4i:
	var lo := a if (a.x < b.x or a.z < b.z) else b
	return Vector4i(lo.x, lo.y, lo.z, 0 if a.x != b.x else 1)


static func door_tiles(k: Vector4i) -> Array:
	var a := Vector3i(k.x, k.y, k.z)
	return [a, a + (Vector3i(1, 0, 0) if k.w == 0 else Vector3i(0, 0, 1))]


static func is_room(s: Node, t: Vector3i) -> bool:
	var col: Array = tiles(s).get(t, [])
	return not col.is_empty() and not s.types[col[0]] in STRUCTURE


## Every doorway of the ship: walkable neighbours where at least one is a room.
static func door_edges(s: Node) -> Array:
	if s.has_meta("door_edges"):
		return s.get_meta("door_edges")
	var out := []
	for t in tiles(s):
		if not walkable(s, t):
			continue
		for d in [Vector3i(1, 0, 0), Vector3i(0, 0, 1)]:
			var n: Vector3i = t + d
			# No doors inside one big part (a bridge is one room).
			if walkable(s, n) and (is_room(s, t) or is_room(s, n)) and s.cell_owner.get(t, -1) != s.cell_owner.get(n, -2):
				out.append(door_key(t, n))
	s.set_meta("door_edges", out)
	return out


static func default_doors(s: Node) -> Dictionary:
	var d := {}
	for k in door_edges(s):
		d[k] = DOOR_CLOSED
	return d


## True if air, fire and enemies can not pass between neighbouring tiles a, b.
## Ladders between decks are open hatches.
static func door_blocks(s: Node, a: Vector3i, b: Vector3i) -> bool:
	if a == b or a.y != b.y:
		return false
	return s.doors.get(door_key(a, b), DOOR_OPEN) == DOOR_CLOSED


## Nearest doorway on the same deck within reach of local (empty or [key]).
static func nearest_door(s: Node, local: Vector3, reach := 2.0) -> Array:
	var best = null
	var best_d := reach
	var deck := tile_of(local).y
	for k in door_edges(s):
		if k.y != deck:
			continue
		var mid := door_mid(k)
		var d := Vector2(mid.x - local.x, mid.z - local.z).length()
		if d < best_d:
			best_d = d
			best = k
	return [best] if best != null else []


## Floor point in the middle of a doorway.
static func door_mid(k: Vector4i) -> Vector3:
	var t: Array = door_tiles(k)
	var a: Vector3i = t[0]
	var b: Vector3i = t[1]
	return Vector3((a.x + b.x) * 0.5 * TILE, floor_y(k.y), (a.z + b.z) * 0.5 * TILE)


static func in_reach(s: Node, local: Vector3, module: int) -> bool:
	return _reach_dist(s, local, module) <= REACH


## Flat distance from a body to the nearest cell of a module on its deck.
static func _reach_dist(s: Node, local: Vector3, module: int) -> float:
	var deck := tile_of(local).y
	var best := INF
	for c: Vector3i in s.cells_of(module):
		if c.y != deck:
			continue
		var center := tile_center(c)
		best = minf(best, Vector2(center.x - local.x, center.z - local.z).length())
	return best


## What R works on from here. Friendly ship: carrying a power cell, the
## nearest gun or shield generator whose bank has room; else the most damaged
## part in reach; else the reactor (to take a cell) if a bank is not full.
## Enemy ship: the nearest working part, systems before hull.
static func work_target(s: Node, local: Vector3, friendly: bool, carrying := false) -> int:
	var best := -1
	var best_score := INF
	for i in s.cells.size():
		if not in_reach(s, local, i):
			continue
		var frac: float = s.hp[i] / s.max_hp[i]
		var d := _reach_dist(s, local, i)
		var score := INF
		if friendly:
			var is_gun: bool = Defs.MODULES[s.types[i]].has("weapon")
			if carrying and frac > 0.0 and ((is_gun and s.fuel < 100.0) or (Defs.family(s.types[i]) == "shield" and s.shield_power < 100.0) or (s.types[i] == "pod" and not s.pod_loaded)):
				score = -10.0 + d
			elif frac < 1.0:
				score = frac * 10.0 + d * 0.1
			elif not carrying and Defs.family(s.types[i]) == "reactor" and (s.fuel < 100.0 or s.shield_power < 100.0):
				score = 20.0 + d
		elif s.hp[i] > 0.0:
			score = d + (5.0 if s.types[i] in STRUCTURE else 0.0)
		if score < best_score:
			best_score = score
			best = i
	return best


## The tile where a seat's console stands: the module itself.
static func seat_tile(s: Node, seat: String) -> Vector3i:
	for i in s.types.size():
		if (seat == "helm" and s.types[i] in Defs.BRAINS) or (seat != "helm" and s.seat_of[i] == seat):
			var t: Vector3i = s.cells[i]
			return t if walkable(s, t) else nearest_walkable(s, t)
	return nearest_walkable(s, Vector3i.ZERO)


static func nearest_walkable(s: Node, t: Vector3i) -> Vector3i:
	var best := t
	var best_d := INF
	for k in tiles(s):
		if walkable(s, k):
			var d := Vector3(k - t).length()
			if d < best_d:
				best_d = d
				best = k
	return best


## Walkable tile on the side of the ship facing a direction (ship-local):
## where boarders come in.
static func edge_tile(s: Node, dir_local: Vector3) -> Vector3i:
	var d3 := dir_local.normalized()
	var best := Vector3i.ZERO
	var best_v := -INF
	for k in tiles(s):
		if walkable(s, k):
			var v := Vector3(k).dot(d3)
			if v > best_v:
				best_v = v
				best = k
	return best


static func module_label(type: String) -> String:
	if Defs.family(type) != type:
		return "BIG " + module_label(Defs.family(type))
	return {"helm": "HELM", "bridge": "BRIDGE", "command": "COMMAND DECK", "reactor": "REACTOR", "thruster": "THRUSTER", "shield": "SHIELD GEN",
		"laser": "LASER", "cannon": "CANNON", "rocket": "MISSILES", "pd": "POINT DEF", "clone": "CLONE BAY",
		"medbay": "MEDBAY\nstand here to heal", "pod": "BOARDING POD\nG: launch at the target", "scanner": "SCANNER", "deep_scanner": "DEEP SCANNER",
		"hull": "", "armor": "ARMOUR",
		"ion": "ION PULSER", "emp": "EMP LAUNCHER", "stunner": "STUN EMP", "halberd": "HALBERD BEAM",
		"emitter": "BEAM EMITTER", "prism": "FOCUS PRISM", "aperture": "BEAM APERTURE", "tractor": "TRACTOR BEAM",
		"firebomb": "FIRE BOMBS", "breachbomb": "BREACH BOMBS", "probe": "HACKING PROBES",
		"charge": "EXPLOSIVE CHARGE\npilot holds K", "ram": "RAM SPIKE", "jump": "JUMP DRIVE", "jump_l": "JUMP DRIVE L",
		"probe2": "HACKING PROBES II", "ward": "BOMB WARD", "drones": "REPAIR DRONES"}.get(type, type.to_upper())


# --- Visuals (clients) ------------------------------------------------------------------

func _ready() -> void:
	# Exactly inside the hull: one tile = one ship cell.
	scale = Vector3.ONE * (ship.CELL / TILE)
	if DisplayServer.get_name() == "headless":
		return
	var hull_col: Color = Clarity.hull(ship.team).darkened(0.45)
	_wall_mat = StandardMaterial3D.new()
	_wall_mat.albedo_color = hull_col.lightened(0.15)
	var armor_mat := StandardMaterial3D.new()
	armor_mat.albedo_color = Color("2c3038")
	var layout := tiles(ship)
	_machines.resize(ship.types.size())
	for t: Vector3i in layout:
		var c := Vector3(t.x * TILE, floor_y(t.y), t.z * TILE)
		var root := _deck(t.y)
		if not walkable(ship, t):
			# Armour: a solid block filling the cell up to wall height.
			_box(c + Vector3(0, WALL_H / 2.0, 0), Vector3(TILE, WALL_H, TILE), armor_mat, root)
			continue
		var floor_mat := StandardMaterial3D.new()
		var main: int = layout[t][0]
		var room: bool = not ship.types[main] in STRUCTURE
		floor_mat.albedo_color = Color("3a3f4a") if room else Color("272b33")
		floor_mat.emission_enabled = true
		floor_mat.emission = Color.BLACK
		_box(c - Vector3(0, 0.1, 0), Vector3(TILE, 0.2, TILE), floor_mat, root)
		# Corridor stripe so corridors read as corridors.
		if not room:
			var stripe := StandardMaterial3D.new()
			stripe.albedo_color = Color(0.9, 0.75, 0.2)
			stripe.emission_enabled = true
			stripe.emission = Color(0.9, 0.75, 0.2) * 0.3
			_box(c + Vector3(0, 0.01, 0), Vector3(0.12, 0.02, TILE * 0.9), stripe, root)
		var light := OmniLight3D.new()
		light.position = c + Vector3(0, WALL_H - 0.3, 0)
		light.omni_range = TILE * 1.6
		light.light_energy = 0.9
		light.light_color = Color(1.0, 0.95, 0.85)
		root.add_child(light)
		_tile_nodes[t] = {"floor": floor_mat, "light": light}
		# Walls on edges that face no walkable tile.
		for d: Vector3i in FLAT:
			if not walkable(ship, t + d):
				var off := Vector3(d.x, 0, d.z) * (TILE / 2.0)
				var size := Vector3(0.2, WALL_H, TILE) if d.x != 0 else Vector3(TILE, WALL_H, 0.2)
				_box(c + off + Vector3(0, WALL_H / 2.0, 0), size, _wall_mat, root)
		# Ladders up and down (stacked rooms).
		if has_ladder(ship, t, 1):
			_ladder(c + Vector3(TILE * 0.32, 0, TILE * 0.32), true, root)
		if has_ladder(ship, t, -1):
			_ladder(c + Vector3(TILE * 0.32, 0, TILE * 0.32), false, root)
		for i in layout[t]:
			# One machine per part, in the middle of its footprint.
			if t == ship.cells[i]:
				var mid: Vector3 = ship.cell_pos(i) / ship.CELL * TILE
				_build_machine(i, Vector3(mid.x, c.y, mid.z))
	_build_doors()


## All geometry of one deck hangs under one node, so viewers can cut away
## the decks above them.
func _deck(d: int) -> Node3D:
	if not _decks.has(d):
		var n := Node3D.new()
		n.name = "Deck%d" % d
		add_child(n)
		_decks[d] = n
	return _decks[d]


## Show the decks up to and including `deck` (the ones above are cut away).
func show_up_to(deck: int) -> void:
	for d in _decks:
		_decks[d].visible = d <= deck


## How much a viewer sees: 2 = everything (own ship, deep scanner),
## 1 = rooms and systems only (basic scanner: no fires, breaches or crew).
var detail := 2


func set_detail(tier: int) -> void:
	detail = tier
	for t in _fire_fx:
		_fire_fx[t].visible = tier >= 2
	for t in _breach_fx:
		_breach_fx[t].visible = tier >= 2


func _ladder(pos: Vector3, up: bool, root: Node3D) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.85, 0.9) if up else Color(0.1, 0.1, 0.12)
	mat.emission_enabled = true
	mat.emission = Color(0.6, 0.8, 1.0) * (0.4 if up else 0.15)
	if up:
		for side in [-0.3, 0.3]:
			_box(pos + Vector3(side, TILE / 2.0, 0), Vector3(0.06, TILE, 0.06), mat, root)
		for k in 6:
			_box(pos + Vector3(0, 0.3 + k * 0.45, 0), Vector3(0.6, 0.05, 0.05), mat, root)
	else:
		_box(pos + Vector3(0, 0.02, 0), Vector3(0.8, 0.04, 0.8), mat, root)
	var label := Label3D.new()
	label.text = "LADDER UP (E)" if up else "HATCH DOWN (C)"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 24
	label.pixel_size = 0.006
	label.outline_size = 6
	label.position = pos + Vector3(0, 1.0 if up else 0.4, 0)
	root.add_child(label)


func _box(pos: Vector3, size: Vector3, mat: Material, root: Node3D = null) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = pos
	(root if root else self).add_child(m)
	return m


func _build_machine(i: int, floor_center: Vector3) -> void:
	var type: String = ship.types[i]
	if type in STRUCTURE:
		return
	# Tinted toward the team's hull colour like outside, so a laser room in a
	# blue ship never reads as a red-team object (labels name the machine).
	var col: Color = Defs.MODULES[type].color.lerp(Clarity.hull(ship.team), 0.55)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.4
	var root := _deck(ship.cells[i].y)
	mat.vertex_color_use_as_albedo = true
	# Same model as the part on the hull (Art), shrunk to a machine standing in
	# the lower 40% of the room: the shield generator inside IS the one outside.
	var part := Art.machine(type, ship.team, mat, Art.part_facing(ship, i))
	var node: Node3D = part.root
	node.scale *= ship.CELL
	node.position = floor_center + Vector3(-0.3, (node.position.y + 0.5) * ship.CELL, -0.3)
	root.add_child(node)
	var label := Label3D.new()
	var seat: String = ship.seat_of[i]
	label.text = module_label(type) + ("\n" + {"helm": "pilot's gun", "gun1": "GUNNER 1 seat", "gun2": "GUNNER 2 seat", "gun3": "GUNNER 3 seat", "gun4": "GUNNER 4 seat"}.get(seat, "") if seat != "" else "")
	if type in Defs.BRAINS:
		label.text = module_label(type).get_slice("\n", 0) + "\npilot seat"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 32
	label.pixel_size = 0.006
	label.outline_size = 8
	label.modulate = col.lightened(0.4)
	label.position = node.position + Vector3(0, 1.3, 0)
	root.add_child(label)
	_machines[i] = {"mat": mat, "node": node, "label": label, "col": col, "part": part}


func _process(_delta: float) -> void:
	if _machines.is_empty() or not is_instance_valid(ship):
		return
	var now := Time.get_ticks_msec() / 1000.0
	var layout := tiles(ship)
	# Rooms flash red and their light turns to alarm when the part is hit.
	for t in _tile_nodes:
		var fresh := 99.0
		var broken := false
		for i in layout[t]:
			fresh = minf(fresh, now - ship.hit_time[i])
			if ship.hp[i] <= 0.0 and not ship.types[i] in STRUCTURE:
				broken = true
		var n: Dictionary = _tile_nodes[t]
		var flash := clampf(1.0 - fresh / 0.6, 0.0, 1.0)
		# Thin air tints the room blue below half, pulsing when deadly.
		var a: float = ship.air.get(t, 100.0)
		var thin := Color(0.15, 0.3, 1.0) * clampf((50.0 - a) / 50.0, 0.0, 1.0) * (0.6 + 0.4 * absf(sin(now * 4.0)) if a < 20.0 else 0.6)
		n.floor.emission = Color(1.0, 0.1, 0.05) * flash * 0.6 + thin
		var light: OmniLight3D = n.light
		if broken:
			light.light_color = Color(1.0, 0.25, 0.1)
			light.light_energy = 0.6 + 0.5 * absf(sin(now * 5.0))
		else:
			light.light_color = Color(1.0, 0.95, 0.85).lerp(Color(1.0, 0.2, 0.1), flash)
			light.light_energy = 0.9 + flash
	_update_hazard_fx(now)
	_update_doors()
	for i in _machines.size():
		var m = _machines[i]
		if m == null:
			continue
		var frac: float = ship.hp[i] / ship.max_hp[i]
		var mat: StandardMaterial3D = m.mat
		Art.set_wrecked(m.part, frac <= 0.0)
		if frac <= 0.0:
			# Wrecked: black, with a fire-like flicker. Repair brings it back.
			mat.albedo_color = Color(0.08, 0.07, 0.07)
			mat.emission = Color(1.0, 0.35, 0.05)
			mat.emission_energy_multiplier = 0.4 + 0.6 * absf(sin(now * 9.0 + i))
			m.label.modulate = Color(1.0, 0.35, 0.2)
		else:
			mat.albedo_color = m.col.darkened(0.6 * (1.0 - frac))
			mat.emission = m.col
			var spark := 0.0
			if frac < 0.5 and fmod(now * 3.0 + i * 0.37, 1.0) < 0.12:
				spark = 2.0
			mat.emission_energy_multiplier = 0.4 + spark
			m.label.modulate = m.col.lightened(0.4)
		var status := "BROKEN - hold R to repair" if frac <= 0.0 else ("%d%%" % roundi(frac * 100) if frac < 1.0 else "")
		_set_status(m.label, status)


func _set_status(label: Label3D, status: String) -> void:
	var base: String = label.get_meta("base", label.text)
	label.set_meta("base", base)
	label.text = base if status == "" else base + "\n" + status


# --- Fire and breach effects --------------------------------------------------------

func _update_hazard_fx(now: float) -> void:
	for t in _fire_fx.keys():
		if not ship.fires.has(t):
			_fire_fx[t].queue_free()
			_fire_fx.erase(t)
	for t in ship.fires:
		if not _fire_fx.has(t):
			_fire_fx[t] = _make_fire(t)
			Sfx.loop("fire_loop", _fire_fx[t])
			_fire_fx[t].visible = detail >= 2
		var f: Node3D = _fire_fx[t]
		var k: float = ship.fires[t]
		f.scale = Vector3.ONE * (0.5 + 0.5 * k)
		var light: OmniLight3D = f.get_node("Light")
		light.light_energy = (1.5 + 0.8 * sin(now * 13.0 + t.x) + 0.5 * sin(now * 7.0 + t.z)) * k
	for t in _breach_fx.keys():
		if not ship.breaches.has(t):
			_breach_fx[t].queue_free()
			_breach_fx.erase(t)
	for t in ship.breaches:
		if not _breach_fx.has(t):
			_breach_fx[t] = _make_breach(t)
			Sfx.loop("breach_loop", _breach_fx[t])
			_breach_fx[t].visible = detail >= 2
		var lab: Label3D = _breach_fx[t].get_node("Label")
		lab.text = "HULL BREACH\nhold R to seal  %d%%" % roundi(ship.breaches[t] * 100)


func _make_fire(t: Vector3i) -> Node3D:
	var root := Node3D.new()
	root.position = tile_center(t) - Vector3(0, BODY_Y, 0)
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(TILE * 0.4, 0.1, TILE * 0.4)
	p.direction = Vector3.UP
	p.spread = 15.0
	p.gravity = Vector3(0, 2.5, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.5
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.6
	var q := SphereMesh.new()
	q.radius = 0.5
	q.height = 1.0
	q.radial_segments = 6
	q.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = mat
	p.mesh = q
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.3, 0.9))
	grad.set_color(1, Color(0.8, 0.15, 0.05, 0.0))
	p.color_ramp = grad
	root.add_child(p)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = Color(1.0, 0.45, 0.1)
	light.omni_range = TILE * 1.8
	light.position = Vector3(0, 1.2, 0)
	root.add_child(light)
	var label := Label3D.new()
	label.text = "FIRE"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.pixel_size = 0.007
	label.outline_size = 10
	label.modulate = Color(1.0, 0.55, 0.1)
	label.position = Vector3(0, 2.4, 0)
	root.add_child(label)
	_deck(t.y).add_child(root)
	return root


func _make_breach(t: Vector3i) -> Node3D:
	var root := Node3D.new()
	root.position = tile_center(t) - Vector3(0, BODY_Y, 0)
	var hole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.8
	cm.bottom_radius = 0.8
	cm.height = 0.06
	hole.mesh = cm
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.0, 0.0, 0.02)
	hm.emission_enabled = true
	hm.emission = Color(0.2, 0.5, 1.0)
	hm.emission_energy_multiplier = 0.3
	hole.material_override = hm
	hole.position.y = 0.03
	root.add_child(hole)
	# Air rushing into the hole.
	var p := CPUParticles3D.new()
	p.amount = 30
	p.lifetime = 0.7
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = TILE * 0.5
	p.gravity = Vector3.ZERO
	p.radial_accel_min = -12.0
	p.radial_accel_max = -8.0
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.12
	var q := SphereMesh.new()
	q.radius = 0.5
	q.height = 1.0
	q.radial_segments = 4
	q.rings = 2
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.9, 1.0, 0.7)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = mat
	p.mesh = q
	p.position.y = 0.8
	root.add_child(p)
	var label := Label3D.new()
	label.name = "Label"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 36
	label.pixel_size = 0.006
	label.outline_size = 10
	label.modulate = Color(0.6, 0.85, 1.0)
	label.position = Vector3(0, 2.2, 0)
	root.add_child(label)
	_deck(t.y).add_child(root)
	return root


# --- Doors ------------------------------------------------------------------------------

## Each doorway: wall stubs either side and a door leaf in the middle. Closed
## doors are amber slabs, open ones vanish into the floor, broken ones are
## dark red stumps.
func _build_doors() -> void:
	for state in [DOOR_OPEN, DOOR_CLOSED, DOOR_BROKEN]:
		var m := StandardMaterial3D.new()
		m.albedo_color = {DOOR_CLOSED: Color("ffb300"), DOOR_OPEN: Color("ffb300"), DOOR_BROKEN: Color("5a1a10")}[state]
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 0.5 if state != DOOR_BROKEN else 0.1
		_door_mats[state] = m
	var opening := 1.3
	for k: Vector4i in door_edges(ship):
		var mid := door_mid(k)
		var root := _deck(k.y)
		var along_x := k.w == 1     # tiles stacked in z: the doorway runs along x
		var stub := (TILE - opening) / 2.0
		for side in [-1, 1]:
			var off: float = (opening / 2.0 + stub / 2.0) * side
			var pos := mid + (Vector3(off, 0, 0) if along_x else Vector3(0, 0, off)) + Vector3(0, WALL_H / 2.0, 0)
			_box(pos, Vector3(stub, WALL_H, 0.2) if along_x else Vector3(0.2, WALL_H, stub), _wall_mat, root)
		var leaf := _box(mid + Vector3(0, 0.65, 0), Vector3(opening, 1.3, 0.15) if along_x else Vector3(0.15, 1.3, opening), _door_mats[DOOR_CLOSED], root)
		leaf.set_meta("floor", mid.y)
		_door_nodes[k] = leaf


func _update_doors() -> void:
	for k in _door_nodes:
		var leaf: MeshInstance3D = _door_nodes[k]
		var state: int = ship.doors.get(k, DOOR_OPEN)
		leaf.material_override = _door_mats[state]
		var h: float = {DOOR_CLOSED: 1.3, DOOR_OPEN: 0.05, DOOR_BROKEN: 0.35}[state]
		leaf.scale.y = lerpf(leaf.scale.y, h / 1.3, 0.25)
		leaf.position.y = float(leaf.get_meta("floor", 0.0)) + leaf.scale.y * 0.65

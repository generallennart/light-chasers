class_name FoeWords
## A word over everybody aboard who is not of your team (vision, 29 Dec: "in grey,
## only the word made anybody certain"): BOARDER on your ship, RED CREW on theirs,
## PIRATE, a player's name with its team. Where the figure is drawn the word is
## drawn; where a wall or a shut door hides the figure there is none. Dark letters
## on a light plate: only an enemy has a plate, your own people's names (ours) stand
## in plain letters. It reads what the picture shows and decides nothing.

const HEAD := 1.25     # m over the floor, a head
const BELLY := 0.7
const GAP := 0.65      # m, half a doorway: beside it stands wall
const FONT := 18

static var dolls := []    # room tour: [figure, word, team], people who are only drawn
static var quiet := false # room tour: measures the figures without them
static var friends := []  # room tour: the same for your own
static var said := []     # [figure, word, plate on the screen, an enemy's] of this frame


## [figure, word, team] of everybody not of team `mine` who is drawn in `s`;
## `named`: bays whose drone has its name and health drawn already.
static func foes(arena: Node, s: Node, mine: int, named := {}) -> Array:
	var out := []
	for peer: int in arena._avatars:
		var a = arena._avatars[peer]
		if is_instance_valid(a) and a.get_parent() == s.interior and arena.crew.has(peer) and int(arena.crew[peer].team) != mine:
			out.append([a, _named(arena, s, peer, mine), int(arena.crew[peer].team)])
	if s.team != mine:
		var word := CrewDrones.tag(s, mine)
		for m in s.interior._machines:
			if m == null:
				continue
			if m.get("drone") != null and m.get("drone_live", false):
				out.append([m.drone, word, s.team])
			if m.get("sitter") != null and (m.sitter as Node3D).visible:
				out.append([m.sitter, "%s · %s" % [side(s, mine), (m.sitter.get_node("Tag") as Label3D).text], s.team])
		var figs: Dictionary = s.interior.get_meta("bay_figs", {})
		for i in figs:
			if is_instance_valid(figs[i]) and s.house_drones.has(i) and not named.has(i):
				var kind: String = s.house_drones[i].kind
				out.append([figs[i], word if kind == "crew" else str(BayDrones.NAMES[kind]), s.team])
	for d: Array in dolls:
		if is_instance_valid(d[0]) and d[2] != mine:
			out.append(d)
	return out.filter(func(f): return (f[0] as Node3D).is_visible_in_tree())


## Whose they are, before a player's name: BOARDER on your ship, RED on theirs.
static func side(s: Node, mine: int) -> String:
	return "BOARDER" if s.team == mine else CrewDrones.tag(s, mine).trim_suffix(" CREW")


static func _named(arena: Node, s: Node, peer: int, mine: int) -> String:
	if BotBoard.is_bot(arena, peer):
		return arena._tag_word(peer)
	return "%s · %s" % [side(s, mine), str(Net.players.get(peer, "ENEMY"))]


## [figure, word, team] of your own people in `s`, but not you: names and CREWMATE,
## in plain letters. As large from afar as from near (vision, 30 Dec).
static func ours(arena: Node, s: Node, mine: int) -> Array:
	var out := []
	for peer: int in arena._avatars:
		var a = arena._avatars[peer]
		if is_instance_valid(a) and peer != arena.multiplayer.get_unique_id() and a.get_parent() == s.interior and arena.crew.has(peer) and int(arena.crew[peer].team) == mine:
			out.append([a, arena._tag_word(peer), mine])
	if s.team == mine:
		for m in s.interior._machines:
			if m == null:
				continue
			if m.get("drone") != null and m.get("drone_live", false):
				out.append([m.drone, CrewDrones.word(s), mine])
			if m.get("sitter") != null and (m.sitter as Node3D).visible:
				out.append([m.sitter, str((m.sitter.get_node("Tag") as Label3D).text), mine])
		var figs: Dictionary = s.interior.get_meta("bay_figs", {})
		for i in figs:
			if is_instance_valid(figs[i]) and s.house_drones.has(i) and s.house_drones[i].kind == "crew":
				out.append([figs[i], CrewDrones.word(s), mine])
	for d: Array in friends:
		if is_instance_valid(d[0]) and d[2] == mine:
			out.append(d)
	return out.filter(func(f): return (f[0] as Node3D).is_visible_in_tree())


## These words are drawn for somebody on foot, over people in the same ship:
## then the words that hang there in space are not.
static func on_my_ship(arena: Node, a: Node) -> bool:
	var me: Dictionary = arena.crew.get(arena.multiplayer.get_unique_id(), {})
	var s = arena.ships.get(int(me.get("walk", 0)))
	return s != null and str(me.get("seat", "")) == "" and s.interior != null and (s.interior == a or s.interior.is_ancestor_of(a))


## Is somebody at `at` (ship space, at any height) seen from `eye`? Head or belly do.
static func in_sight(s: Node, eye: Vector3, at: Vector3) -> bool:
	var floor_h := ShipInterior.floor_y(ShipInterior.tile_of(at).y)
	for h: float in [HEAD, BELLY]:
		if _clear(s, eye, Vector3(at.x, floor_h + h, at.z), floor_h):
			return true
	return false


static func _clear(s: Node, eye: Vector3, from: Vector3, floor_h: float) -> bool:
	var way := eye - from
	if way.y <= 0.0:
		return false
	var up := (ShipInterior.WALL_H - (from.y - floor_h)) / way.y   # above the walls from there on
	var steps := ceili(Vector2(way.x, way.z).length() * minf(up, 1.0) / 0.08)
	var y := ShipInterior.tile_of(from).y
	var t := Vector3i(roundi(from.x / ShipInterior.TILE), y, roundi(from.z / ShipInterior.TILE))
	for k in range(1, steps + 1):
		var p := from + way * (minf(up, 1.0) * k / steps)
		var n := Vector3i(roundi(p.x / ShipInterior.TILE), y, roundi(p.z / ShipInterior.TILE))
		for d: Vector3i in [Vector3i(n.x - t.x, 0, 0), Vector3i(0, 0, n.z - t.z)]:
			if d != Vector3i.ZERO:
				if p.y - floor_h < _height(s, t, d, p):
					return false
				t += d
	return true


## How high the edge from tile t to its neighbour stands where p crosses it.
static func _height(s: Node, t: Vector3i, d: Vector3i, p: Vector3) -> float:
	if ShipInterior.one_room(s, t, t + d):
		return 0.0
	if ShipInterior.edge_open(s, t, t + d):
		if not s.door_set.has(Doorways.key(t, t + d)):
			return 0.0
		var off := p.z - t.z * ShipInterior.TILE if d.x != 0 else p.x - t.x * ShipInterior.TILE
		if absf(off) < GAP:
			return 0.0
	var sunk: float = s.interior._wall_sunk.get(ShipInterior._edge(t, d), 0.0)
	return lerpf(ShipInterior.WALL_H, ShipInterior.WALL_SILL, sunk)


## The nearest place clear of the panels and windows, a step or two to a side;
## no area: none, whoever stands there is under them as well.
static func _beside_panels(r: Rect2, view: Rect2) -> Rect2:
	for far: float in [0.0, 30.0, 60.0, 90.0, 120.0, 150.0, 180.0]:
		for d: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
			var q := Rect2(r.position + d * far, r.size)
			if view.encloses(q) and not Clarity.under_hud(q) and not Clarity.card_windows.any(func(c): return c.intersects(q)):
				return q
	return Rect2()


## Draws them; `keep_off`: your own figure on the screen, `deck`: yours (the floor hides who is under you). Returns the plates.
static func draw(on: CanvasItem, s: Node, cam: Camera3D, list: Array, font: Font, keep_off: Rect2, deck: int, mine: int) -> Array[Rect2]:
	var plates: Array[Rect2] = []
	if quiet:
		return plates
	said.clear()
	var into: Transform3D = s.interior.global_transform.affine_inverse()
	var eye := into * cam.global_position
	var view := on.get_viewport_rect()
	for f: Array in list:
		var at: Vector3 = into * ShipInterior.place_of(f[0])
		if ShipInterior.tile_of(at).y != deck or not in_sight(s, eye, at):
			continue
		var top := Vector3(at.x, ShipInterior.floor_y(ShipInterior.tile_of(at).y) + HEAD + 0.55, at.z)
		var w: Vector3 = s.interior.global_transform * top
		if cam.is_position_behind(w):
			continue
		var p := cam.unproject_position(w)
		if not view.grow(60.0).has_point(p):
			continue
		var tw := font.get_string_size(f[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT).x
		var r := Rect2(p.x - tw * 0.5 - 6.0, p.y - 26.0, tw + 12.0, 24.0)
		if r.intersects(keep_off):   # in your face: beside you, on the side they stand
			r.position.x = keep_off.end.x + 4.0 if p.x >= keep_off.get_center().x else keep_off.position.x - 4.0 - r.size.x
		for q in plates:
			if q.intersects(r):
				r.position.y = q.position.y - r.size.y - 2.0
		r.position = r.position.clamp(view.position, view.end - r.size)
		r = _beside_panels(r, view)
		if not r.has_area():
			continue
		var tint := Clarity.glow(f[2]).lerp(Color.WHITE, 0.8)
		var base := Vector2(r.position.x + 6.0, r.position.y + 18.0)
		if f[2] == mine:
			on.draw_string_outline(font, base, f[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT, 6, Color(0, 0, 0, 0.9))
			on.draw_string(font, base, f[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT, tint)
		else:
			on.draw_rect(r.grow(2.0), Color(0, 0, 0, 0.9))
			on.draw_rect(r, tint)
			on.draw_string(font, base, f[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT, Color(0.03, 0.03, 0.05))
		plates.append(r)
		said.append([f[0], f[1], r, f[2] != mine])
	return plates

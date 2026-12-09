extends Node
## Pirates: NPC raiders, one of the main income sources (G). Design bible,
## "Gathering": pirates roam neutral systems in small groups and live in
## nests (0-2 per neutral system, a stash and guards). Raids hit a random
## team's ships every 8-12 minutes, always with a tell: a jump flash and a
## warning 60 s before, at the lane they arrive from. They hit home systems
## too (G); the starting bases will usually fend them off.
##
## Pirates are team PIRATE_TEAM, flown by the normal bots for fighting; this
## node moves them between fights. Lobby "pirates": 0 off, 1 normal, 2 heavy.

const MatchRules := preload("res://scripts/match/match_rules.gd")
const PIRATE_TEAM := 8
const RAID_WARNING := 60.0
const ROAM_RESPAWN := 300.0
const LEASH := 2200.0            # guards turn back this far from their nest
const NEST_NAME := "Pirate Nest"
const SHIPS := ["Dart", "Mosquito", "Mallet"]

var arena: Node
var galaxy: Node
var _info: Dictionary = {}       # ship_id -> {"mode", "home", "dest", "group", "target_team"}
var _next_raid := 0.0
var _pending: Array = []         # [{at, system, from, team}]
var _roam_respawn: Array = []    # [{at, system}]
var _started := false
var _roam_clock := 0.0


func level() -> int:
	return int(Net.settings.get("pirates", 1))


func step(delta: float) -> void:
	if level() <= 0 or not galaxy.built:
		return
	var clock: float = arena.match_rules.clock
	if not _started:
		_started = true
		_spawn_world()
		_next_raid = _raid_gap()
	if clock >= _next_raid:
		_next_raid = clock + _raid_gap()
		_plan_raid()
	for p in _pending.duplicate():
		if clock >= p.at:
			_pending.erase(p)
			_launch_raid(p)
	for r in _roam_respawn.duplicate():
		if clock >= r.at:
			_roam_respawn.erase(r)
			_spawn_group(r.system, "roam", galaxy.to_world(r.system, GalaxyGen._disc_point(_rng(), 1500.0, 5000.0)))
	_roam_clock -= delta
	if _roam_clock <= 0.0:
		_roam_clock = 6.0
		_pick_roam_dests()


func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r


func _raid_gap() -> float:
	var lo := 8.0 * 60.0
	var hi := 12.0 * 60.0
	if level() >= 2:
		lo *= 0.6
		hi *= 0.6
	return randf_range(lo, hi)


# --- Nests and roaming groups -----------------------------------------------------

static func nest_design() -> Dictionary:
	var rows := [
		"# h D h # ",
		"h L1h L2h ",
		"D h X h D ",
		"h G R G h ",
		"# h S h # ",
	]
	var codes := {"h": "hull", "#": "armor", "X": "command", "R": "reactor", "S": "shield",
		"L": "laser", "D": "pd", "G": "cargo"}
	var cells: Array = []
	for r in rows.size():
		for col in 5:
			var code: String = rows[r].substr(col * 2, 2)
			var part: String = codes.get(code[0], "")
			if part == "":
				continue
			if not Defs.MODULES.has(part):
				part = "hull"
			var seat := ""
			if part == "laser":
				seat = "gun1" if code[1] == "1" else "gun2"
			cells.append([part, col - 2, 0, r - 2, seat, ""])
	return {"name": NEST_NAME, "note": "Pirate nest: a stash and its guards.", "cells": cells, "base": true, "pirate": true}


func _spawn_world() -> void:
	for s in galaxy.data.systems:
		if not s.homes.is_empty():
			continue
		for n in s.get("nests", []):
			var pos: Vector3 = galaxy.to_world(s.id, n)
			var id: int = arena.spawn_ship_at(PIRATE_TEAM, NEST_NAME, nest_design(), pos, randf() * TAU)
			_info[id] = {"mode": "nest", "home": pos, "dest": pos}
			var guards := 2 + (1 if level() >= 2 else 0)
			for k in guards:
				var g := _spawn(s.id, pos + Vector3(randf_range(-150, 150), randf_range(-30, 30), randf_range(-150, 150)), "guard")
				_info[g].home = pos
		_spawn_group(s.id, "roam", galaxy.to_world(s.id, GalaxyGen._disc_point(_rng(), 1500.0, 5000.0)))


func _spawn(sys: int, pos: Vector3, mode: String) -> int:
	var design: String = SHIPS[randi() % SHIPS.size()]
	var id: int = arena.spawn_ship_at(PIRATE_TEAM, design, {}, pos, randf() * TAU)
	_info[id] = {"mode": mode, "home": pos, "dest": pos, "system": sys}
	return id


func _spawn_group(sys: int, mode: String, pos: Vector3, n := -1) -> Array:
	if n < 0:
		n = randi_range(2, 3) + (1 if level() >= 2 else 0)
	var ids := []
	for k in n:
		ids.append(_spawn(sys, pos + Vector3(k * 40.0, 0, randf_range(-20, 20)), mode))
	return ids


func _pick_roam_dests() -> void:
	for id in _info:
		var i: Dictionary = _info[id]
		if i.mode != "roam":
			continue
		var s = arena.ships.get(id)
		if s == null:
			continue
		if s.global_position.distance_to(i.dest) < 200.0 or randf() < 0.05:
			var sys: int = galaxy.system_of(s.global_position)
			# Roam towards a pocket now and then: that is where farmers are.
			var pockets: Array = galaxy.system(sys).pockets
			var local: Vector3 = pockets[randi() % pockets.size()].pos if not pockets.is_empty() else GalaxyGen._disc_point(_rng(), 1000.0, 5000.0)
			i.dest = galaxy.to_world(sys, local)


# --- Raids --------------------------------------------------------------------------

func _plan_raid() -> void:
	var rules: Node = arena.match_rules
	var teams := []
	for t in rules.teams:
		if not rules.out.has(t):
			teams.append(t)
	teams.shuffle()
	var homes_ok: bool = Net.settings.get("pirates_in_homes", true)
	for t in teams:
		var spots := []
		for id in arena.ships:
			var s = arena.ships[id]
			if s.team != t or not s.alive or MatchRules.is_base(s):
				continue
			var sys: int = galaxy.system_of(s.global_position)
			if not homes_ok and not galaxy.system(sys).homes.is_empty():
				continue
			spots.append(sys)
		if spots.is_empty():
			continue
		var sys: int = spots[randi() % spots.size()]
		var links: Array = galaxy.system(sys).links
		var from: int = links[randi() % links.size()]
		var p := {"at": rules.clock + RAID_WARNING, "system": sys, "from": from, "team": t}
		_pending.append(p)
		var gate: Vector3 = galaxy.jump_point(sys, from)
		arena.log_event("pirate_raid_warning", {"team": t, "system": galaxy.system(sys).name})
		rules._announce_all("PIRATES", "Pirate raid on %s in 60 s: arriving at %s from %s" % [
			Clarity.TEAM_NAMES[t % 4], galaxy.system(sys).name, galaxy.system(from).name])
		_tell.rpc(gate)
		return
	_next_raid = arena.match_rules.clock + 120.0   # nobody out in the open: look again soon


@rpc("authority", "call_local", "unreliable")
func _tell(pos: Vector3) -> void:
	arena._flash(pos, Clarity.NPC_GLOW, 80.0, 2.0)


func _launch_raid(p: Dictionary) -> void:
	var gate: Vector3 = galaxy.jump_point(p.system, p.from)
	var inward: Vector3 = (galaxy.system(p.system).offset - gate).normalized()
	var ids := _spawn_group(p.system, "raid", gate + inward * 200.0, randi_range(2, 4) + (1 if level() >= 2 else 0))
	for id in ids:
		_info[id].target_team = p.team
	_tell.rpc(gate)
	arena.log_event("pirate_raid", {"team": p.team, "system": galaxy.system(p.system).name, "ships": ids.size()})


func on_destroyed(s: Node) -> void:
	var i: Dictionary = _info.get(s.ship_id, {})
	_info.erase(s.ship_id)
	arena.log_event("pirate_killed", {"ship": s.display_name(), "mode": i.get("mode", "")})
	if i.get("mode", "") == "roam":
		# Replace the group once all of it is gone.
		var left := 0
		for id in _info:
			if _info[id].mode == "roam" and _info[id].get("system", -1) == i.get("system", -2):
				left += 1
		if left == 0:
			_roam_respawn.append({"at": arena.match_rules.clock + ROAM_RESPAWN, "system": i.get("system", 0)})
	var eco = arena.get_node_or_null("Economy")
	if eco and eco.has_method("on_pirate_killed"):
		eco.on_pirate_killed(s)


# --- Flying between fights ---------------------------------------------------------

## Called for pirate ships before flight; Bot.think already set fight inputs.
func navigate(s: Node) -> void:
	var i: Dictionary = _info.get(s.ship_id, {})
	if i.is_empty() or i.mode == "nest":
		return
	var t = arena.ships.get(s.target_id)
	var fighting: bool = t != null and t.alive
	if fighting and i.mode == "guard" and s.global_position.distance_to(i.home) > LEASH:
		s.target_id = 0
		fighting = false
	if fighting:
		return
	var dest: Vector3 = i.dest
	if i.mode == "guard":
		var a: float = float(s.ship_id) + arena.match_rules.clock * 0.05
		dest = i.home + Vector3(cos(a), 0.05, sin(a)) * 260.0
	elif i.mode == "raid":
		var best = null
		var best_d := INF
		for id in arena.ships:
			var e = arena.ships[id]
			if e.team == i.get("target_team", -1) and e.alive and galaxy.system_of(e.global_position) == galaxy.system_of(s.global_position):
				var d: float = e.global_position.distance_to(s.global_position)
				if d < best_d:
					best_d = d
					best = e
		if best:
			dest = best.global_position
		else:
			i.mode = "roam"
	arena.match_rules._steer(s, dest, 60.0)

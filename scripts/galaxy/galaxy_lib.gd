class_name GalaxyLib
## Saved galaxies: recipes (GalaxyGen.to_recipe) as files in user://galaxies
## and as text codes to share. The host's choice travels in
## Net.settings.recipe; friends need no file.
##
## A recipe from a file or a friend is untrusted: clean() keeps only what
## generate() knows, in the ranges it can take, or says why it can't.

const SAVE_DIR := "user://galaxies"
const CODE_PREFIX := "LCG1:"
const CODE_MAX := 20000
const TITLE_MAX := 40
const PLAYED_MAX := 5   # galaxies that kept themselves when PLAY was pressed
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
## One worker at a time makes galaxies: they share the generator's caches.
static var work := Mutex.new()


## A worker job that holds `work` while it runs.
static func in_turn(job: Callable) -> Variant:
	work.lock()
	var out: Variant = job.call()
	work.unlock()
	return out


## --galaxies-dir=PATH: tests and two games on one machine.
static func save_dir() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--galaxies-dir="):
			return a.trim_prefix("--galaxies-dir=")
	return SAVE_DIR


static func played_dir() -> String:
	return save_dir() + "/played"


static func _file(title: String, dir := "") -> String:
	return "%s/%s.json" % [dir if dir != "" else save_dir(), title.validate_filename()]


## Titles of the saved galaxies, by name.
static func names(dir := "") -> Array:
	var out: Array = []
	var at := dir if dir != "" else save_dir()
	for f in DirAccess.get_files_at(at) if DirAccess.dir_exists_absolute(at) else PackedStringArray():
		if f.ends_with(".json"):
			out.append(f.trim_suffix(".json"))
	out.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)
	return out


## The saved galaxy a save under this title would replace, "" = none (Windows
## holds "Home" and "HOME" for one file).
static func taken(title: String, dir := "") -> String:
	var want := title.strip_edges().left(TITLE_MAX).validate_filename().to_lower()
	for n in names(dir):
		if str(n).to_lower() == want:
			return n
	return ""


## Played galaxies, the last one first.
static func played() -> Array:
	var all := names(played_dir()).map(func(n): return [_when(n), n])
	all.sort_custom(func(a, b): return a > b)
	return all.map(func(a): return a[1])


static func _when(title: String) -> int:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(_file(title, played_dir())))
	return _int(d.get("played_at"), 0) if d is Dictionary else 0


## PLAY keeps the galaxy by itself, so nothing is lost and nothing asked: apart
## from those saved by hand, never under one of their names, the last few only.
## The name it got, "" when it could not be written.
static func keep_played(recipe: Dictionary, title: String) -> String:
	var got := clean(recipe)
	if got[1] != "":
		return ""
	title = title.strip_edges().left(TITLE_MAX - 4).validate_filename()
	var same := func(n: String) -> bool:
		var was: Dictionary = load_named(n, played_dir())[0]
		was["title"] = got[0].title
		return JSON.stringify(was, "", true) == JSON.stringify(got[0], "", true)
	var name := ""
	for n in played():   # the same galaxy once more
		if same.call(n) and taken(n) == "":
			name = n
			break
	if name == "":
		name = title
		var k := 2
		while taken(name) != "" or taken(name, played_dir()) != "":
			name = "%s %d" % [title, k]
			k += 1
	var one: Dictionary = got[0].duplicate(true)
	one["title"] = name
	one["played_at"] = maxi(int(Time.get_unix_time_from_system() * 1000.0), played().reduce(func(m, n): return maxi(m, _when(n) + 1), 0))
	if _write(one, _file(name, played_dir())) != "":
		return ""
	for n in played().slice(PLAYED_MAX):
		remove(n, played_dir())
	return name


## "" when saved, else what went wrong. Saving under a used name replaces it.
static func save(recipe: Dictionary, title: String) -> String:
	title = title.strip_edges().left(TITLE_MAX).validate_filename()
	if title == "":
		return "the galaxy needs a name"
	var got := clean(recipe)
	if got[1] != "":
		return got[1]
	got[0]["title"] = title
	var was := taken(title)
	var why := _write(got[0], _file(title))
	if why == "" and was != "" and was != title:   # the same name in other letters
		if FileAccess.file_exists(_file(was)) and names().has(was) and names().has(title):
			remove(was)
	return why


static func _write(what: Dictionary, path: String) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# Written beside it first: a crash never leaves half a galaxy.
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return "the file could not be written"
	f.store_string(JSON.stringify(what, "\t"))
	f.close()
	return "" if DirAccess.rename_absolute(path + ".tmp", path) == OK else "the file could not be written"


## [recipe, ""] or [{}, why].
static func load_named(title: String, dir := "") -> Array:
	if not FileAccess.file_exists(_file(title, dir)):
		return [{}, "there is no galaxy of that name"]
	return clean(JSON.parse_string(FileAccess.get_file_as_string(_file(title, dir))))


static func remove(title: String, dir := "") -> void:
	if FileAccess.file_exists(_file(title, dir)):
		DirAccess.remove_absolute(_file(title, dir))


static func to_code(recipe: Dictionary) -> String:
	var raw := JSON.stringify(recipe).to_utf8_buffer()
	return "%s%d:%s" % [CODE_PREFIX, raw.size(), Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))]


## Reads a galaxy code out of any pasted text. [recipe, ""] or [{}, why].
static func from_code(text: String) -> Array:
	var m := RegEx.create_from_string("LCG(\\d+):(\\d+):([A-Za-z0-9+/=]+)").search(text)
	if m == null:
		return [{}, "there is no galaxy code in that text"]
	if "LCG%s:" % m.get_string(1) != CODE_PREFIX:
		return [{}, "this galaxy was made with a newer version of the game"]
	var size := int(m.get_string(2))
	if size <= 0 or size > CODE_MAX or m.get_string(3).length() > CODE_MAX or m.get_string(3).length() % 4 != 0:
		return [{}, "the galaxy code is damaged or cut off"]
	var raw := Marshalls.base64_to_raw(m.get_string(3)).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != size:
		return [{}, "the galaxy code is damaged or cut off"]
	return clean(JSON.parse_string(raw.get_string_from_utf8()))


## A recipe as generate() can take it: [recipe, ""], or [{}, why not].
static func clean(data: Variant) -> Array:
	var bad := func(why: String) -> Array: return [{}, why]
	if not (data is Dictionary) or not (data.get("systems") is Array) or not (data.get("lanes") is Array) or not (data.get("homes") is Array):
		return bad.call("the galaxy is damaged")
	if _int(data.get("v"), 0) > Gen.RECIPE_VERSION:
		return bad.call("this galaxy was made with a newer version of the game")
	var n: int = data.systems.size()
	if n < 3 or n > 5:
		return bad.call("a galaxy has 3 to 5 systems, this one has %d" % n)
	var out := {"v": Gen.RECIPE_VERSION, "title": str(data.get("title", "")).left(TITLE_MAX), "seed": _int(data.get("seed"), 0), "systems": [], "lanes": [], "homes": [],
		"homes_rule": clampi(_int(data.get("homes_rule"), 1), 1, Gen.HOMES_RULE)}
	out["home_seed"] = _int(data.get("home_seed"), out.seed)
	var used := {}
	for i in n:
		var s = data.systems[i]
		if not (s is Dictionary) or not Gen.TYPES.has(str(s.get("type", ""))):
			return bad.call("system %d is of a kind this game does not know" % (i + 1))
		if Gen.ST.roll_weight(str(s.type)) <= 0.0:
			return bad.call("%s never exists at match start" % Gen.TYPES[str(s.type)].name)
		var at = s.get("ly")
		if not (at is Array) or at.size() != 2 or not _num(at[0]) or not _num(at[1]):
			return bad.call("system %d has no place on the map" % (i + 1))
		var nm := str(s.get("name", "")).strip_edges().left(24)
		if nm == "" or used.has(nm):
			nm = "System %d" % (i + 1)
		used[nm] = true
		var one := {"seed": _int(s.get("seed"), i), "type": str(s.type), "name": nm, "ly": [snappedf(clampf(at[0], -12.0, 12.0), 0.001), snappedf(clampf(at[1], -12.0, 12.0), 0.001)], "trader": s.get("trader") == true}
		if Gen.COOL_EXTRAS.has(str(s.get("extra", ""))) or Gen.COOL_ALSO.has(str(s.get("extra", ""))):
			one["extra"] = str(s.extra)
		if s.has("regions"):
			var got := clean_shapes(s.regions)
			if got[1] != "":
				return bad.call("%s: %s" % [nm, got[1]])
			one["regions"] = got[0]
		if s.has("places"):
			var got := clean_places(s.places, n)
			if got[1] != "":
				return bad.call("%s: %s" % [nm, got[1]])
			one["places"] = got[0]
		out.systems.append(one)
	for i in n:
		for k in i:
			if Vector2(out.systems[i].ly[0], out.systems[i].ly[1]).distance_to(Vector2(out.systems[k].ly[0], out.systems[k].ly[1])) < 0.5:
				return bad.call("%s and %s lie on top of each other" % [out.systems[k].name, out.systems[i].name])
	var seen := {}
	for l in data.lanes:
		if not (l is Array) or l.size() != 2:
			return bad.call("a lane is damaged")
		var a := _int(l[0], -1)
		var b := _int(l[1], -1)
		if a < 0 or b < 0 or a >= n or b >= n or a == b:
			return bad.call("a lane leads nowhere")
		if not seen.has([mini(a, b), maxi(a, b)]):
			seen[[mini(a, b), maxi(a, b)]] = true
			out.lanes.append([a, b])
	var teams: int = data.homes.size()
	if teams < 2 or teams > 4:
		return bad.call("a galaxy has homes for 2 to 4 teams")
	for h in data.homes:
		var at := _int(h, -1)
		if at < 0 or at >= n:
			return bad.call("a team has no home")
		if not Gen.ST.home_ok(out.systems[at].type, int(out.homes_rule) >= Gen.HOMES_RULE):
			return bad.call("%s (%s) is too deadly for a home" % [out.systems[at].name, Gen.TYPES[out.systems[at].type].name])
		out.homes.append(at)
	out["teams"] = teams
	if data.has("home_regions"):
		var got := clean_shapes(data.home_regions)
		if got[1] != "":
			return bad.call("homes: %s" % got[1])
		out["home_regions"] = got[0]
	# Every system can be reached.
	var reach := {0: true}
	for round in n:
		for l in out.lanes:
			if reach.has(l[0]) or reach.has(l[1]):
				reach[l[0]] = true
				reach[l[1]] = true
	for i in n:
		if not reach.has(i):
			return bad.call("no lane leads to %s" % out.systems[i].name)
	return [out, ""]


const SHAPES_MAX := 3   # by hand; a rolled system may have more, and keeps them (SHAPES_ROLLED)
const SHAPES_ROLLED := 6
const GAPS_MAX := 8


## Hand-made regions as lay_shape() can take them: [shapes, ""] or [[], why].
static func clean_shapes(list: Variant) -> Array:
	if not (list is Array) or list.size() > SHAPES_ROLLED:
		return [[], "its regions are damaged"]
	var out: Array = []
	for sh in list:
		if not (sh is Dictionary) or not str(sh.get("kind", "")) in Gen.HAND_KINDS or not (sh.get("gaps", []) is Array):
			return [[], "a region is of a kind this game does not know"]
		for k in ["r", "w", "from", "to"]:
			if not _num(sh.get(k)):
				return [[], "a region is damaged"]
		var w := clampf(float(sh.w), Gen.HAND_W[0], Gen.HAND_W[1])
		var from := fposmod(float(sh.from), TAU)
		var one := {"kind": str(sh.kind), "w": snappedf(w, 0.001), "r": snappedf(clampf(float(sh.r), w * 0.5, 1.0 - w * 0.5), 0.001),
			"from": snappedf(from, 0.001), "to": snappedf(from + clampf(float(sh.to) - float(sh.from), 0.1, TAU), 0.001), "gaps": []}
		for g in sh.get("gaps", []).slice(0, GAPS_MAX):
			if not (g is Array) or g.size() != 2 or not _num(g[0]) or not _num(g[1]):
				return [[], "a gap is damaged"]
			one.gaps.append([snappedf(fposmod(float(g[0]), TAU), 0.001), snappedf(clampf(float(g[1]), 0.02, PI), 0.001)])
		out.append(one)
	return [out, ""]


const PLACES_MAX := 60
const MORE_MAX := 8   # worlds, and ore fields, added by hand to one system
const WORLD_KINDS := ["rock", "ocean", "ice", "lava", "gas", "ice_giant", "iron", "carbon"]
const ORE_KINDS := ["ferrite", "volatiles"]


## Hand-placed things as the generator can take them: [places, ""] or [{}, why].
static func clean_places(p: Variant, systems: int) -> Array:
	var bad := [{}, "a hand-placed thing is damaged"]
	if not (p is Dictionary):
		return bad
	var at := func(q: Variant) -> Variant:   # [x, z] inside the system, or null
		if not (q is Array) or q.size() < 2 or not _num(q[0]) or not _num(q[1]):
			return null
		var v := Vector2(clampf(q[0], -1.0, 1.0), clampf(q[1], -1.0, 1.0)).limit_length(0.95)
		return [snappedf(v.x, 0.001), snappedf(v.y, 0.001)]
	var out := {}
	for k in ["gates", "worlds", "ore"]:
		if not p.has(k):
			continue
		if not (p[k] is Dictionary) or p[k].size() > PLACES_MAX:
			return bad
		var got := {}
		for id in p[k]:
			if not str(id).is_valid_int() or int(str(id)) < 0 or (k == "gates" and int(str(id)) >= systems):
				return bad
			var v: Variant = p[k][id]
			if k == "gates":
				if not _num(v):
					return bad
				got[str(int(str(id)))] = snappedf(wrapf(float(v), -PI, PI), 0.001)
				continue
			var q: Variant = at.call(v)
			if q == null or (k == "worlds" and (v.size() != 3 or not _num(v[2]))):
				return bad
			if k == "worlds":
				q.append(snappedf(clampf(float(v[2]), 0.5, 2.0), 0.01))
			got[str(int(str(id)))] = q
		out[k] = got
	if p.has("station"):
		out["station"] = at.call(p.station)
		if out.station == null:
			return bad
	for k in ["no_worlds", "no_ore"]:
		if p.has(k):
			if not (p[k] is Array) or p[k].size() > PLACES_MAX or not p[k].all(func(v): return _num(v) and v >= 0):
				return bad
			out[k] = p[k].map(func(v): return int(v))
	if p.has("more_worlds"):
		if not (p.more_worlds is Array) or p.more_worlds.size() > MORE_MAX:
			return bad
		out["more_worlds"] = []
		for w in p.more_worlds:
			var q: Variant = at.call(w)
			if q == null or w.size() != 4 or not _num(w[2]) or not (str(w[3]) in WORLD_KINDS):
				return bad
			out.more_worlds.append(q + [snappedf(clampf(float(w[2]), 0.5, 2.0), 0.01), str(w[3])])
	if p.has("more_ore"):
		if not (p.more_ore is Array) or p.more_ore.size() > MORE_MAX:
			return bad
		out["more_ore"] = []
		for o in p.more_ore:
			var q: Variant = at.call(o)
			if q == null or o.size() != 4 or not (str(o[2]) in ORE_KINDS):
				return bad
			out.more_ore.append(q + [str(o[2]), o[3] is bool and o[3]])
	if p.has("nests"):
		if not (p.nests is Array) or p.nests.size() > 3:
			return bad
		out["nests"] = p.nests.map(at)
		if null in out.nests:
			return bad
	if p.has("site") and str(p.site) != "":   # which world has the landing site (landing_sites.gd)
		var id := str(p.site).trim_prefix("+")
		if not p.site is String or (p.site != "none" and (not id.is_valid_int() or int(id) < 0 or id.length() > 3)):
			return bad
		out["site"] = p.site if p.site == "none" else ("+" if p.site.begins_with("+") else "") + str(int(id))
	return [out, ""]


static func _num(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


static func _int(v: Variant, other: int) -> int:
	return int(v) if _num(v) and absf(float(v)) < 9.0e15 else other


# --- Changing a galaxy (the Galaxies screen). Each takes a recipe and gives a
# new one; the old stays as it was, for Undo.

## A new random galaxy.
static func fresh(seed_value: int, systems: int, teams: int) -> Dictionary:
	return Gen.to_recipe(Gen.generate(seed_value, {"systems": systems, "teams": teams, "layout_only": true}, 2))


## Rolls the systems in `which` again (type, name, content); all others stay
## exactly as they are.
static func reroll(recipe: Dictionary, which: Array, dice: int) -> Dictionary:
	var r := recipe.duplicate(true)
	if which.size() >= r.systems.size():
		r["seed"] = dice   # nothing kept: new wormholes too
		r["home_seed"] = dice
	for i in which:
		r.systems[i] = {"ly": r.systems[i].ly}
	return _fill(r, dice)


## Another number of systems or teams: the first systems stay, lanes and
## homes are laid out anew.
static func resize(recipe: Dictionary, systems: int, teams: int, dice: int) -> Dictionary:
	var r := recipe.duplicate(true)
	_free_homes(r, r.homes.duplicate())
	r.erase("lanes")
	r.erase("homes")
	r["teams"] = teams
	r.systems.resize(clampi(maxi(systems, teams), 3, 5))
	for i in r.systems.size():
		if r.systems[i] == null:
			r.systems[i] = {}
		r.systems[i].erase("ly")
	return _fill(r, dice)


static func _fill(r: Dictionary, dice: int) -> Dictionary:
	r["roll"] = dice
	var pins: Array = r.systems
	var out := Gen.to_recipe(Gen.generate(int(r.seed), {"recipe": r, "layout_only": true}, 2), str(r.get("title", "")))
	for i in pins.size():
		for k in ["extra", "regions", "places"]:
			if pins[i].has(k) and pins[i].type == out.systems[i].type:
				out.systems[i][k] = pins[i][k]
		# A home has no Exchange. Is it none any more, its Exchange is back.
		if pins[i].has("trader") and pins[i].type == out.systems[i].type and out.homes.any(func(h): return int(h) == i):
			out.systems[i]["trader"] = pins[i].trader
	if r.has("home_regions"):
		out["home_regions"] = r.home_regions
	return out


## These systems may be homes no longer: one that trades by its type gets its
## Exchange then, as a new one of that type would.
static func _free_homes(r: Dictionary, were: Array) -> void:
	for i in were:
		var s: Dictionary = r.systems[int(i)]
		if not s.get("trader", false):
			s["trader"] = float(Gen.TYPES[s.type].traders) >= 0.5


static func set_type(recipe: Dictionary, i: int, type: String) -> Dictionary:
	var r := recipe.duplicate(true)
	r.systems[i].type = type
	r.systems[i].erase("extra")
	r.systems[i].erase("regions")
	r.systems[i].erase("places")
	r.systems[i]["trader"] = float(Gen.TYPES[type].traders) >= 0.5
	return r


## Team t starts in system i. A team that lived there takes t's old home.
static func set_home(recipe: Dictionary, t: int, i: int) -> Dictionary:
	var r := recipe.duplicate(true)
	for o in r.homes.size():
		if int(r.homes[o]) == i:
			r.homes[o] = r.homes[t]
	_free_homes(r, [recipe.homes[t]])
	r.homes[t] = i
	return r


## Adds the lane a-b, or takes it away.
static func toggle_lane(recipe: Dictionary, a: int, b: int) -> Dictionary:
	var r := recipe.duplicate(true)
	for l in r.lanes:
		if (int(l[0]) == a and int(l[1]) == b) or (int(l[0]) == b and int(l[1]) == a):
			r.lanes.erase(l)
			return r
	r.lanes.append([a, b])
	return r


## The systems no lane leads to from team 1's home (that match can't be
## played), and the shortest lane that would join one: [[ids], [a, b]].
static func cut_off(recipe: Dictionary) -> Array:
	var reach := {int(recipe.homes[0]): true}
	for round in recipe.systems.size():
		for l in recipe.lanes:
			if reach.has(int(l[0])) or reach.has(int(l[1])):
				reach[int(l[0])] = true
				reach[int(l[1])] = true
	var out: Array = range(recipe.systems.size()).filter(func(i): return not reach.has(i))
	var lane: Array = []
	var best := INF
	for a in reach:
		for b in out:
			var d := Vector2(recipe.systems[a].ly[0], recipe.systems[a].ly[1]).distance_to(Vector2(recipe.systems[b].ly[0], recipe.systems[b].ly[1]))
			if d < best:
				best = d
				lane = [a, b]
	return [out, lane]

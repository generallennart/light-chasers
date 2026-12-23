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
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


## --galaxies-dir=PATH: tests and two games on one machine.
static func save_dir() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--galaxies-dir="):
			return a.trim_prefix("--galaxies-dir=")
	return SAVE_DIR


static func _file(title: String) -> String:
	return "%s/%s.json" % [save_dir(), title.validate_filename()]


## Titles of the saved galaxies, by name.
static func names() -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(save_dir()) if DirAccess.dir_exists_absolute(save_dir()) else PackedStringArray():
		if f.ends_with(".json"):
			out.append(f.trim_suffix(".json"))
	out.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)
	return out


## "" when saved, else what went wrong. Saving under a used name replaces it.
static func save(recipe: Dictionary, title: String) -> String:
	title = title.strip_edges().left(TITLE_MAX).validate_filename()
	if title == "":
		return "the galaxy needs a name"
	var got := clean(recipe)
	if got[1] != "":
		return got[1]
	got[0]["title"] = title
	DirAccess.make_dir_recursive_absolute(save_dir())
	# Written beside it first: a crash never leaves half a galaxy.
	var tmp := _file(title) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return "the file could not be written"
	f.store_string(JSON.stringify(got[0], "\t"))
	f.close()
	return "" if DirAccess.rename_absolute(tmp, _file(title)) == OK else "the file could not be written"


## [recipe, ""] or [{}, why].
static func load_named(title: String) -> Array:
	if not FileAccess.file_exists(_file(title)):
		return [{}, "there is no galaxy of that name"]
	return clean(JSON.parse_string(FileAccess.get_file_as_string(_file(title))))


static func remove(title: String) -> void:
	if FileAccess.file_exists(_file(title)):
		DirAccess.remove_absolute(_file(title))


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
	var out := {"v": Gen.RECIPE_VERSION, "title": str(data.get("title", "")).left(TITLE_MAX), "seed": _int(data.get("seed"), 0), "systems": [], "lanes": [], "homes": []}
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
		if Gen.COOL_EXTRAS.has(str(s.get("extra", ""))):
			one["extra"] = str(s.extra)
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
		if not Gen.ST.home_ok(out.systems[at].type):
			return bad.call("%s (%s) is too deadly for a home" % [out.systems[at].name, Gen.TYPES[out.systems[at].type].name])
		out.homes.append(at)
	out["teams"] = teams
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


static func _num(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


static func _int(v: Variant, other: int) -> int:
	return int(v) if _num(v) and absf(float(v)) < 9.0e15 else other

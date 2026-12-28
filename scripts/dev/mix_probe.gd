extends Node
## Writes down everything that sounds, ten times a second, so tools/mix_check.py
## can rebuild each cue on its own and say what is covered by what.
## Used by the qa playtest: --mix-probe=/path/file.jsonl (with --write-movie, so
## that sound and picture keep the same clock).
## With --mix-words also every line the screen says ("w", see _new_words); that needs a drawn screen, not --blind.
## One line: {"t": seconds, "p": [[id, file, played s, dB at the ear, dB of its
## buses, low-pass Hz, pitch, distance m, damping dB, 1 = your ship's hit], ...]}

const STEP := 0.1

var path := ""
var _f: FileAccess
var _t := 0.0
var _next := 0.0
var _players := []   # every player there is; the gone ones are dropped each step


func _ready() -> void:
	process_priority = 100   # after the ear and every level of this frame
	_f = FileAccess.open(path, FileAccess.WRITE)
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer3D"]:
		_players.append_array(get_tree().root.find_children("*", kind, true, false))
	get_tree().node_added.connect(func(n: Node) -> void:
		if n is AudioStreamPlayer or n is AudioStreamPlayer3D:
			_players.append(n))


func _process(delta: float) -> void:
	_t += delta
	if _f == null or _t < _next:
		return
	_next += STEP
	var ear = Ear.at(self)
	var rows := []
	_players = _players.filter(func(q): return is_instance_valid(q))
	for p in _players:
		if not p.is_inside_tree() or not p.playing or p.stream == null or p.stream_paused:
			continue
		var db: float = p.volume_db
		var dist := 0.0
		var damp := 0.0
		if p is AudioStreamPlayer3D:
			if ear == null:
				continue
			dist = (ear as Vector3).distance_to(p.global_position)
			if p.max_distance > 0.0 and dist > p.max_distance:
				continue
			var fall := 0.0
			match p.attenuation_model:
				AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE:
					fall = linear_to_db(1.0 / (dist / p.unit_size + 0.00001))
				AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE:
					fall = linear_to_db(1.0 / (pow(dist / p.unit_size, 2.0) + 0.00001))
			db = minf(db + fall, p.max_db)
			damp = clampf(p.attenuation_filter_db * (1.0 - db_to_linear(minf(fall, 0.0))), -80.0, 0.0)
		var b := _bus(p.bus)
		if db + b[0] < -70.0:
			continue
		rows.append([p.get_instance_id() % 1000000007, p.stream.resource_path.get_file() if p.stream.resource_path != "" else _name_of(p.stream),
			snappedf(p.get_playback_position(), 0.01), snappedf(db, 0.1), snappedf(b[0], 0.1), roundi(b[1]), snappedf(p.pitch_scale, 0.01), roundi(dist), snappedf(damp, 0.1), int(p.has_meta("mine"))])
	var line := {"t": snappedf(_t, 0.01), "p": rows}
	if words:
		line["w"] = _new_words()
	_f.store_line(JSON.stringify(line))


# --- Words (--mix-words): what the screen says, for tools/word_check.py ---------------

const SAYS := ["_said", "_now", "_line", "_text"]   # how the HUD's own guards name what they last drew
const QUIET := 6.0   # s a line must have been gone before it counts as said again
var words := "--mix-words" in OS.get_cmdline_user_args()
var _shown := {}     # text without its numbers -> when it was last on the screen
var _huds := []
var _ctl: Node = null


## Lines that came onto the screen since the last look: [[who draws it, words], ...].
func _new_words() -> Array:
	if Engine.get_process_frames() % 50 == 0 or _huds.is_empty():
		_huds = get_tree().root.find_children("*", "Control", true, false)
	var out := []
	var take := func(who: String, text: String) -> void:
		var plain := text.strip_edges()
		for d in "0123456789":
			plain = plain.replace(d, "#")
		while "##" in plain:
			plain = plain.replace("##", "#")
		if plain.length() < 4 or not plain.to_upper() != plain.to_lower():
			return
		if _t - float(_shown.get(plain, -INF)) > QUIET:
			out.append([who, text])
		_shown[plain] = _t
	var ctl: Node = get_tree().root.find_children("*", "", true, false).filter(func(n): return "plates" in n and n.plates is TopPlates).front() if _ctl == null else _ctl
	_ctl = ctl
	for h in _huds:
		if not is_instance_valid(h) or not h.is_visible_in_tree() or h.modulate.a < 0.05:
			continue
		if h is Label or h is Button:
			take.call(str(h.get_parent().name), h.text)
		elif h.get_script() != null:
			for v in h.get_script().get_script_property_list():
				if v.type == TYPE_STRING and SAYS.any(func(e): return str(v.name).ends_with(e)):
					take.call(str(h.name) + "." + str(v.name), h.get(v.name))
			if "idle" in h and h.idle != null:
				take.call("gunner", h.idle.line)
			for n in (h._notices if "_notices" in h else []):
				take.call("small notice", str(n[0]))
	for w: String in WordTap.said:   # only in a copy made by tools/word_tap.py
		take.call(WordTap.said[w], w)
	WordTap.said.clear()
	if ctl != null:
		take.call("big notice", str(ctl.plates.now.get("text", "")))
	return out


## Loops are copies of the loaded file, so they have no path of their own.
func _name_of(s: AudioStream) -> String:
	for n in Sfx._streams:
		var i: int = Sfx._streams[n].find(s)
		if i >= 0:
			return n + (".wav" if i == 0 else "~%d.wav" % (i + 1))
	return "?"


## [dB of the bus and all it sends through, lowest low-pass on the way].
func _bus(bus: StringName) -> Array:
	var db := 0.0
	var cut := 20500.0
	var i := AudioServer.get_bus_index(bus)
	while i >= 0:
		if AudioServer.is_bus_mute(i):
			db -= 100.0
		db += AudioServer.get_bus_volume_db(i)
		for e in AudioServer.get_bus_effect_count(i):
			var fx := AudioServer.get_bus_effect(i, e)
			if fx is AudioEffectAmplify:
				db += fx.volume_db
			elif fx is AudioEffectLowPassFilter:
				cut = minf(cut, fx.cutoff_hz)
		if i == 0:
			break
		i = AudioServer.get_bus_index(AudioServer.get_bus_send(i))
	return [db, cut]

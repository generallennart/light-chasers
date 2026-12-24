class_name Arrival
extends RefCounted
## Your ship comes into a system: one line about the place, then one line for
## all that was found there, never all at once (vision, 24 Dec;
## specs/arrival-plan.md). It holds the news lines of that place back and says
## them again as its own. News of a system you are not in goes on as it came.

const FRESH := 5.0        # s the line stands in a system new to your team
const KNOWN := 3.0        # and in one you know
const PENDING := 1.5      # s a line waits for the ship it belongs to
const GATHER := 10.0      # s after arriving in which finds still count as yours
const LONGEST := 62       # letters; past it the finds are only counted

const MANY := {"a cache of drifting goods": "caches of drifting goods", "a derelict to salvage": "derelicts to salvage", "an abandoned ship": "abandoned ships"}

var say: Callable         # (text, seconds): the big notice
var whisper: Callable     # (text): the small plate over the keys, in a fight
var at := -INF            # when your ship last arrived
var _ship := 0
var _sys := -1
var _place := ""          # name of the system you came into
var _type := ""
var _pending: Array = []  # [place, text, t, who says it if it is not of your place]
var _finds: Array = []
var _fresh := ""          # the discovery line, for a new system
var _said_at := -INF      # when the line about the place was said, -INF = not yet
var _finds_said := true


## True: this line is kept here. back(text) says it as it always was, should it be
## of a place you are not in.
func holds(text: String, t: float, back: Callable) -> bool:
	for start: String in ["SCOUTING: Discovered ", "FOUND in "]:
		if text.begins_with(start):
			_pending.append([text.trim_prefix(start).get_slice(":", 0), text, t, back])
			return true
	return false


## Every frame: the ship you are aboard (0 = none), its system, the system's
## name and type, and whether a fight or a danger has your eyes.
func step(t: float, ship: int, sys: int, place: String, type: String, busy: bool) -> void:
	if ship != _ship or ship == 0:
		_ship = ship   # another ship, or none: you did not travel
		_sys = sys
	elif sys != _sys:
		_sys = sys
		at = t
		_place = place
		_type = type
		_finds = []
		_fresh = ""
		_said_at = -INF
		_finds_said = false
		if busy:
			whisper.call(place.to_upper())
	var later: Array = []
	for p: Array in _pending:
		if p[0] == _place and t - at < GATHER:
			if p[1].begins_with("FOUND in "):
				_finds.append(find_words(p[1]))
			else:
				_fresh = p[1]
		elif t - p[2] >= PENDING:
			(p[3] as Callable).call(p[1])
		else:
			later.append(p)
	_pending = later
	if busy or at == -INF:
		return
	if _said_at == -INF:
		if _fresh != "" or t - at >= 0.3:   # the host's word that it is new may come a moment later
			_said_at = t
			say.call(place_line(_place, _type, _fresh), FRESH if _fresh != "" else KNOWN)
	elif not _finds_said and t - _said_at >= (FRESH if _fresh != "" else KNOWN) + 0.2:
		if not _finds.is_empty():
			say.call(finds_line(_finds), FRESH)
			_finds = []
			_finds_said = true
		elif t - at >= GATHER:
			_finds_said = true


static func place_line(place: String, type: String, fresh: String) -> String:
	var more := fresh.get_slice(" · unusual: ", 1) if " · unusual: " in fresh else ""
	return "%s · %s" % [place.to_upper(), type] + (" · unusual: " + more if more != "" else "")


## "FOUND in Kera: a derelict to salvage. Fly there and have a look" -> "a derelict to salvage"
static func find_words(text: String) -> String:
	return text.substr(text.find(": ") + 2).get_slice(". Fly", 0)


static func finds_line(finds: Array) -> String:
	if finds.size() == 1:
		return "FOUND: %s   [M] map" % finds[0]
	var kinds := {}
	for f: String in finds:
		kinds[f] = int(kinds.get(f, 0)) + 1
	var words := kinds.keys().map(func(f): return f if kinds[f] == 1 else str(MANY.get(f, f)) if kinds.size() == 1 else "%d %s" % [kinds[f], MANY.get(f, f)])
	var line := "%d FINDS: %s" % [finds.size(), ", ".join(words)]
	return (line if line.length() <= LONGEST else "%d FINDS" % finds.size()) + "   [M] map"

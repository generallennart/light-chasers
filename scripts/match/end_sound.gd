class_name EndSound
extends RefCounted
## How a match ends, by ear (specs/sound-v021-plan.md, 2 and 3; vision 25 Dec):
##   - the Core's last seconds: its shell cracks at MARKS, each a little higher,
##     for the two teams that see the countdown (CoreWords.last_seconds). The first,
##     at 60 s, is the robbed team's alone, as its plate is: go and get it back;
##   - your team is out: a big generator runs down until it stands still;
##   - the match is over: everything sinks away, then a ship's horn for the team
##     that wins and for who only watches. With two teams both ends fall
##     together: one sound for each side.

const MARKS := [60.0, 30.0, 20.0, 10.0, 5.0, 4.0, 3.0, 2.0, 1.0]
const RISE := 0.05        # each crack's pitch over the one before, 1 at 30 s
const LAST_DB := 2.0      # the last five, louder
const SINK := 1.5         # s
const DIP := -9.0         # dB: the fight steps back under every crack before the last five

static var _core := -1
static var _left := INF
static var _lost_at := -INF   # s: when your team's own end was heard


## Every frame, on every peer: the same clock as the plate's.
static func step(cores: Dictionary, out: Dictionary, team: int) -> void:
	var c := CoreWords.last_seconds(cores, out, team)
	if c.is_empty() or c.t != _core:
		_core = c.get("t", -1)
		_left = c.get("left", INF)
		if c.is_empty() or float(c.of) - _left > 0.5:
			return
		_left = INF   # the count has just come into sight: its first mark may be this very moment
	for k in MARKS.size():
		if _left > MARKS[k] and c.left <= MARKS[k] and MARKS[k] <= float(c.of):
			var p := Sfx.ui("core_crack", Sfx.level("core_crack") + 4.0 + (LAST_DB if MARKS[k] <= 5.0 else 0.0))   # ui() takes 4 off
			if p != null:
				p.pitch_scale = 1.0 + RISE * (k - 1)
			if MARKS[k] > 5.0:
				Sfx.dip_gunfire(DIP, 0.4, 0.4)
	_left = c.left


## Your team is out. last = the match is over with it.
static func lost(rules: Node, last: bool) -> void:
	_lost_at = Time.get_ticks_msec() / 1000.0
	if last:
		await rules.get_tree().create_timer(SINK).timeout
	else:
		Sfx.duck(-9.0, 3.0, 3.0)
	Sfx.match_over("match_lost")


## The end page stands. winner -1 = nobody.
static func over(rules: Node, winner: int) -> void:
	Sfx.sink(rules, SINK)
	if winner < 0 or Time.get_ticks_msec() / 1000.0 - _lost_at < 2.0:
		return
	await rules.get_tree().create_timer(SINK).timeout
	Sfx.match_over("match_win")

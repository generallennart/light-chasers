class_name DeepWords
## DEEP in the target window (vision, 29 Dec): the part you point at lies behind
## others from where you are and from most sides, so moving round does not help.
## COVERED means move and it is free; a part reads one of the two, never both.
## The fact and its knobs are weapons' (PartDepth).

const EVERY := 0.5   # s between two looks while you point
const HOLD := 2.0    # s a bare angle must last before the word goes: gaps between parts sweep by as ships turn

var said := ""       # guard
var _of := []        # [ship id, part]
var _next := -INF
var _was := false
var _deep_at := -INF


static func words(cover: Dictionary) -> String:
	if not cover.deep:
		return ""
	return "DEEP: covered from every side" if cover.every else "DEEP: covered from most sides"


## The words for this part now, "" = not deep. Asked once as the pointer comes to
## it, then every half second.
func of(t: Node, part: int, from: Vector3, now := Time.get_ticks_msec() / 1000.0) -> String:
	var at := [t.ship_id, part]
	if at != _of:
		_of = at
		_was = false
		_deep_at = -INF
		_next = -INF
		said = ""
	if now >= _next:
		_next = now + EVERY
		var c := PartDepth.cover(t, part, from, _was)
		_was = c.deep
		if c.deep:
			_deep_at = now
			said = words(c)
		elif now - _deep_at >= HOLD or c.share < PartDepth.SHARE:
			said = ""
	return said

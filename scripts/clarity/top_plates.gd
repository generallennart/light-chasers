class_name TopPlates
extends RefCounted
## Which notice stands at the top of the screen (vision, 24 Dec: two plates in a
## fight, NOW and STANDS, each with one order). This is the order of STANDS:
## plain data, so it can be tested without a screen. Out of a fight a new notice
## replaces the old one at once, as it always did.

enum {TAKE, BOARD, LOSS, OWN, REPLY, NEWS}

const STANDS_Y := 73.0      # top of the plate at 720 px high, and of the YOU plate
const STANDS_END := 146.0   # INCOMING's plate begins right under it
const STAY := 4.0           # s a notice stands
const BOARD_STAY := 6.0
const LEAST := 2.0          # s before one of its own rank may follow
const REPLY_WAIT := 4.0     # s an answer to a key is still worth saying
const NEWS_WAIT := 20.0
const ROOMS := "BOARDERS IN THE "
const TAKING := "ALARM: an enemy is in your"

var now := {}        # {text, rank, since, until, t0}, or empty
var waiting: Array = []
## What kills you is on the screen (TURN AWAY, no air, a fuse): answers and news
## wait below it, in a fight or not (vision, 24 Dec: the CLOAKED line).
var hush := false


static func rank_of(text: String) -> int:
	if text.begins_with(TAKING) or text.begins_with("SHIP LOST") or text.contains(" SHOOTS AT YOU:") \
			or text.begins_with("LOW HEALTH") or (text.begins_with("YOUR ") and text.contains(" IS A WRECK")):
		return TAKE
	if text.begins_with("BOARD") or text.begins_with("ALARM"):
		return BOARD
	if text.begins_with("YOUR STATION IS BROKEN") or text.contains(" BROKEN") or text.begins_with("LAST ") or text.begins_with("EMERGENCY JUMP"):
		return LOSS
	if ["SCOUTING: ", "FOUND in ", "CONTRACT DONE"].any(func(w): return text.begins_with(w)):
		return NEWS
	if text.begins_with("TARGET ") or text.begins_with("WRECK BLEW UP") or text.contains(" pinged: "):
		return REPLY
	var word := text.get_slice(" ", 0).trim_suffix(":")
	return OWN if word == word.to_upper() or text.contains("your ") else REPLY


static func _moved(old: String, new: String) -> bool:
	return old.begins_with(ROOMS) and new.begins_with(ROOMS) and old != new


static func stay_of(rank: int) -> float:
	return BOARD_STAY if rank == BOARD else STAY


## True when it stands at once.
func say(text: String, rank: int, t: float, fight: bool, blocked := false) -> bool:
	waiting = waiting.filter(func(w): return w.text != text and not _moved(w.text, text))
	if _moved(now.get("text", ""), text):
		now = {}   # they are not there any more: a wrong room helps nobody
	if blocked and text.begins_with(TAKING):
		return false
	var e := {"text": text, "rank": rank, "t0": t, "left": stay_of(rank)}
	if blocked or (hush and rank >= REPLY) or (fight and not _may_cut(e, t)):
		waiting.append(e)
		return false
	_put(e, t)
	return true


## In a fight: taken, boarded and lost cut what is lower, or the same notice again.
func _may_cut(e: Dictionary, t: float) -> bool:
	if now.is_empty() or now.text == e.text:
		return true
	if e.rank <= LOSS and e.rank < now.rank:
		return true
	return e.rank != NEWS and t - now.since >= LEAST and (e.rank <= now.rank or e.rank <= OWN)


## What it cut goes back into the line: whole if it hardly stood, a boarder's or
## a taker's plate with the seconds it had left.
func _put(e: Dictionary, t: float) -> void:
	if not now.is_empty() and now.text != e.text:
		if t - now.since < LEAST:
			waiting.push_front({"text": now.text, "rank": now.rank, "t0": t, "left": stay_of(now.rank)})
		elif now.rank <= BOARD and now.until - t > 0.5:
			waiting.push_front({"text": now.text, "rank": now.rank, "t0": t, "left": now.until - t})
	now = {"text": e.text, "rank": e.rank, "since": t, "until": t + e.left}


## Per frame. True when another notice stands than before (or none).
func step(t: float, fight: bool, blocked := false) -> bool:
	waiting = waiting.filter(func(e): return t - e.t0 < (REPLY_WAIT if e.rank == REPLY else NEWS_WAIT if e.rank == NEWS else INF))
	var was: String = now.get("text", "")
	if not now.is_empty() and t >= now.until:
		now = {}
	if blocked:
		if not now.is_empty() and not was.begins_with(TAKING):   # the plate there says the same
			waiting.push_front({"text": now.text, "rank": now.rank, "t0": t, "left": stay_of(now.rank)})
		now = {}
		return was != ""
	var best := -1
	for i in waiting.size():
		if (best < 0 or waiting[i].rank < waiting[best].rank) and not (fight and waiting[i].rank == NEWS) and not (hush and waiting[i].rank >= REPLY):
			best = i
	if best >= 0 and (now.is_empty() or t - now.since >= LEAST):
		var e: Dictionary = waiting.pop_at(best)
		_put(e, t)
	return was != now.get("text", "")


## The plate stays while its reason lasts (a boarder in your own room).
func hold(t: float) -> void:
	if now.get("rank", -1) == BOARD:
		now.until = maxf(now.until, t + 0.25)
	for w in waiting:
		if w.rank == BOARD:
			w.left = maxf(w.left, LEAST)

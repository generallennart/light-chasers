class_name TopPlates
extends RefCounted
## Which notice stands at the top of the screen (vision, 24 Dec: two plates in a
## fight, NOW and STANDS, each with one order). This is the order of STANDS:
## plain data, so it can be tested without a screen. Out of a fight a new notice
## replaces the old one at once, as it always did.

enum {ENDS, TAKE, BOARD, LOSS, OWN, REPLY, NEWS, HINT}

const STANDS_Y := 73.0      # top of the plate at 720 px high, and of the YOU plate
const STANDS_END := 146.0   # INCOMING's plate begins right under it
const STAY := 4.0           # s a notice stands
const BOARD_STAY := 6.0
const LEAST := 2.0          # s before one of its own rank may follow
const ASIDE_STAY := 3.0     # s an answer stands at the key row
const NEWS_WAIT := 20.0
const CORE_WAIT := 60.0     # s small news keeps while a Core is out; older, nobody needs it any more
const ROOMS := "BOARDERS IN THE "
const TAKING := "ALARM: an enemy is in your"

var now := {}        # {text, rank, since, until, t0}, or empty
var waiting: Array = []
## What kills you is on the screen (TURN AWAY, no air, a fuse): news waits, in a
## fight or not (vision, 24 Dec: the CLOAKED line).
var hush := false
## A Core is out of its vault: only Cores, your ship and its crew speak here, surveys
## and finds wait (vision, 28 Dec: "Survey complete" stood ten seconds after the theft).
var core_out := false
## Any plate at NOW: a hint about the settings (HINT) waits for as long as it takes, and
## one that stands goes at once (vision, 24 Dec: it stood over a warhead).
var busy := false
## Your own ship has an alarm on (boarders, fire, a hole): hints wait for that as well
## (QA, 29 Dec: how the match is won took the top row with a boarder still aboard).
var alarm := false
## Tab is held: the screen is full of what was asked for, small news waits, and one
## that stands steps back for so long (28 Dec: a survey's line lay on two ships). Then
## they come in their order, each for its full time (vision).
var tab := false
var _step_t := 0.0   # the time of the last step
## In a fight the last warning stands as long as it is true (vision, 29 Dec: it went
## after 4 s with the bridge still at 33 %). Its first seconds are whole; from then on
## everything but an answer to a key may take the place, and it comes back after it.
var standing := ""
## ... and with the end that near (NearEnd.red) only a taker, a boarder or your own
## station goes before it ("O2 GENERATOR LOST" stood over a reactor at 7 %).
var standing_red := false
## The ship I am aboard is in a fight, at a seat or on foot: no wreck is offered.
var my_fight := false


func _over_rest(e: Dictionary) -> bool:
	return e.rank <= BOARD or not standing_red and e.rank != REPLY or str(e.text).begins_with("YOUR STATION IS ")


func _later(e: Dictionary) -> bool:
	return my_fight and str(e.text).contains(WRECK)
## An answer to a key never waits and is never dropped (vision, 24 Dec): with a
## danger or something worse at the top it stands at the key row. {text, until}
var aside := {}
## The last seconds of a Core (CoreWords.last_seconds) run at the top; only what
## saves your life goes before them (vision, 25 Dec). Then the line under the globe
## has them. Other news of yours stands at the key row meanwhile.
var clock := {}


## Ships your team lost ("Anna's Mosquito is lost"): the small white line, each once.
## It waits behind any danger plate and falls when it is old (vision, 29 Dec).
const LOST_WAIT := 15.0
const LOST_STAY := 4.0
var losses: Array = []   # {text, t0}


func lost(text: String, t: float) -> void:
	losses.append({"text": text, "t0": t})


func _tell_losses(t: float) -> void:
	losses = losses.filter(func(e: Dictionary) -> bool: return t - e.t0 < LOST_WAIT)
	if losses.is_empty() or not aside.is_empty() or hush or busy or not now.is_empty() and now.rank <= BOARD:
		return
	aside = {"text": losses.pop_front().text, "until": t + LOST_STAY, "bare": true}


func clock_stands() -> bool:
	return not clock.is_empty() and now.has("clock")


## What answers a key of yours in capitals (the others start with a plain word).
const ANSWERS := ["NO MINING LASER", "TARGET ", "No enemy in sight", "GUN VIEW", "FREE ROLL", "NO PILOT GUN", "CHARGES WENT OFF", "TOUCHED. ", "YOU LEFT THE HELM. ", "STUNNED, YOU LET GO", "THE YARD PAGE TOOK K", "JUMP: ", "JUMP GATE: ", "NO RETURN: ", "CRYSTAL", "NO ROOM HERE", "RACE: ",
	"POD: ", "DOCKING SPIKE: ", "SPIKE: ", "TELEPORTER: ", "SEEDER EMPTY", "DEEP SURVEY: ", "CORE: Taking", "CORE: The vault is empty", "CORE: No ship of yours", "TAKE STOPPED: you left"]


## Who plays for whom, who left and who is back (who_plays.gd says them): white news
## without a sound, after every warning, and told once the fight is over however long
## it was (vision, 29 Dec).
const PLAY_FOR := "YOU PLAY FOR "
const PLAYS_FOR := " plays for "
const LEFT := " left the game"
const BACK := " is back"

static func is_people(text: String) -> bool:
	return text.begins_with(PLAY_FOR) or text.ends_with(LEFT) or text.ends_with(BACK) or text.contains(PLAYS_FOR)


## Where the team's name begins that has its sign in such a line, -1 without one.
static func team_at(text: String) -> int:
	if text.begins_with(PLAY_FOR):
		return PLAY_FOR.length()
	return text.rfind(PLAYS_FOR) + PLAYS_FOR.length() if text.contains(PLAYS_FOR) else -1


## "Sam is back" while "Sam left the game" still waits: neither tells anything any more.
func _met_again(text: String) -> bool:
	for pair: Array in [[LEFT, BACK], [BACK, LEFT]]:
		if text.ends_with(pair[0]):
			var other: String = text.trim_suffix(pair[0]) + pair[1]
			if waiting.any(func(e: Dictionary) -> bool: return e.text == other):
				waiting = waiting.filter(func(e: Dictionary) -> bool: return e.text != other)
				return true
	return false


static func rank_of(text: String) -> int:
	if is_people(text):   # first: a player's name may be any word
		return NEWS
	if text.begins_with("Running slow") or text == Objectives.WIN:   # how the match is won waits while a danger stands (vision, 28 Dec: it stood over SAW IN YOUR SAW ARM)
		return HINT
	if StaysOn.is_line(text):
		return REPLY
	if NearEnd.is_line(text):
		return ENDS   # it waited 7 s behind GUN 1 BROKEN and an ally's wreck
	if text.begins_with(TAKING) or text.begins_with("SHIP LOST") or text.contains(" SHOOTS AT YOU:") \
			or text.begins_with("LOW HEALTH") or (text.contains(WRECK) and (text.begins_with("YOUR ") or text.ends_with(Hulk.OURS))):
		return TAKE
	if text.begins_with("BOARD") or text.begins_with("ALARM") or text == BayDrones.HEARD:
		return BOARD
	if text.begins_with("YOUR STATION IS ") or text.contains(" BROKEN") or FirstBreak.is_line(text) or text.begins_with("LAST ") or text.begins_with("EMERGENCY JUMP"):
		return LOSS
	if text.contains(SHIP_HIT + ": "):
		return NEWS
	if ["SCOUTING: ", "FOUND in ", "FOUND: ", "CONTRACT DONE", "HOME: ", Roof.RAIDERS].any(func(w): return text.begins_with(w)) or text.contains(" FINDS") or text.get_slice(" ", 1) == "·":   # "KERA · Red giant": where you came in
		return NEWS
	if text.contains(WRECK):   # another ship's: an offer for after the fight (vision, 29 Dec)
		return NEWS
	if ANSWERS.any(func(w): return text.begins_with(w)) or text.begins_with("WRECK BLEW UP") or text.contains(" marked: "):
		return REPLY
	# The team before a ship's name is no call of its own: "RED Ranger is CLOAKED".
	var first := 1 if text.get_slice(" ", 0) in Clarity.TEAM_NAMES else 0
	var word := text.get_slice(" ", first).trim_suffix(":")
	return OWN if word == word.to_upper() or ["at your base", "your Core", "your Outpost"].any(func(w): return text.contains(w)) else REPLY


## The orders of what you lost: they send you away from your seat.
const AWAY := [", go there and hold {fix}", ", suit up or rebuild", ". Stand up ({man}), walk to it, hold {fix}", StrangeWarn.ORDER]


## What a line says without the order in it. While NOW has a plate, that one's order is
## the only one (vision, 28 Dec: "go there and hold R" over "shoot the saw arm").
static func fact(text: String) -> String:
	for a: String in AWAY:
		text = text.replace(a, "")
	return text


## Which Core a line of news is about, as its reader names it ("YOUR", "RED"),
## "" for any other line. Goals and answers to a key are no news.
const SEEN := "SHIPS REVEALED for "
const CORE_NEWS := [" CORE IS IN YOUR VAULT", " HAS YOUR CORE", " STOLE YOUR CORE: ", " STOLE THE ", "YOU HAVE THE ", " HAS THE BLUE CORE: ", " HAS THE RED CORE: ", " HAS THE YELLOW CORE: ", " HAS THE GREY CORE: "]

static func core_of(text: String) -> String:
	var up := text.to_upper()
	if ANSWERS.any(func(w): return text.begins_with(w)) or not (text.begins_with("CORE") or CORE_NEWS.any(func(w): return up.contains(w))):
		return ""
	if up.contains("YOUR TEAM HAS ITS CORE BACK"):
		return "YOUR"
	if up.contains(" RETOOK THEIR CORE") or up.contains(" HAS ITS CORE BACK"):
		return up.trim_prefix("CORE: ").get_slice(" ", 0)
	for w: String in ["YOUR"] + Clarity.TEAM_NAMES:
		if up.contains(w + " CORE"):
			return w
	return ""


## `new` makes `old` untrue: boarders in another room, or later news of the same
## Core ("knocked loose" was read out after "stolen", 25 Dec).
static func _moved(old: String, new: String) -> bool:
	if old != new and core_of(new) != "" and core_of(old) == core_of(new):
		return true
	if not new.begins_with(ROOMS) or old == new:
		return false
	# They are in: a pod on its way and a hatch being forced are over too (QA round 47).
	return old.begins_with(ROOMS) or old.begins_with("BOARDING POD INCOMING") or old.begins_with("BOARDERS AT THE ") and old.contains(" HATCH")


## Harmless news and hints come in over a moment, so that nothing flashes; what orders
## or answers something comes at once, at full strength (vision, 29 Dec).
static func soft(text: String, rank := rank_of(text)) -> bool:
	return not is_alarm(text) and not text.contains(Roof.RAIDERS) and (rank == NEWS or rank == HINT \
			or rank == REPLY and not StaysOn.is_line(text) and not text.contains(" marked: ") and not ANSWERS.any(func(w): return text.begins_with(w)))


static func stay_of(rank: int, text := "") -> float:
	return Watching.READ if text.begins_with("YOUR TEAM IS OUT") else StrangeWarn.STAY if StrangeWarn.is_line(text) else BOARD_STAY if rank == BOARD else STAY


## Something of yours is hit or taken and can still be saved: these lines have the
## boarders' plate (vision, 28 Dec), and armed enemies that come at you in peace
## (29 Dec). Kept to these five, so that it stays rare.
const CORE_HELD := " HAS YOUR CORE"
const SHIP_HIT := " UNDER FIRE"   # an empty ship of yours (vision, 29 Dec): never over a line of your own fight, so it is news
const MORE := "  ·  %d MORE"   # as over a page (PageWarn)

static func is_alarm(text: String) -> bool:
	return not is_people(text) and (text.begins_with("YOUR ") and text.contains(" UNDER ATTACK") or text.contains(SHIP_HIT) and not far_friend(text) or text.contains(" STOLE YOUR CORE") or text.contains(CORE_HELD) or Closing.calls(text))


## "BEN'S GLEANER UNDER FIRE: in Kera": a friend no help reaches in time, a white line.
static func far_friend(text: String) -> bool:
	return not text.begins_with("YOUR ") and text.contains(SHIP_HIT + ": ") and (text.contains(SHIP_HIT + ": in ") or text.contains(SHIP_HIT + ": at the dock in "))


const WRECK := " IS A WRECK"


## A wreck's news that waited until it is too late to go aboard: never said.
static func _too_late(e: Dictionary, t: float) -> bool:
	return str(e.text).contains(WRECK) and t - float(e.t0) > Hulk.MELT - WreckWarn.AHEAD


## Nobody shoots at this ship any more, or a newer line of it comes. title: ship_whose.
func unsay_ship(title: String) -> void:
	waiting = waiting.filter(func(e): return not e.text.begins_with(title + SHIP_HIT))


## "Go aboard" never stands beside "back off" (vision, 28 Dec): the news of this wreck goes.
func unsay_wreck(title: String) -> void:
	var its := func(e: Dictionary) -> bool: return str(e.get("text", "")).contains(title + WRECK)
	waiting = waiting.filter(func(e): return not its.call(e))
	if its.call(aside):
		aside = {}
	if its.call(now):
		now = {}


## True when it stands at once.
func say(text: String, rank: int, t: float, fight: bool, blocked := false) -> bool:
	waiting = waiting.filter(func(w): return w.text != text and not _moved(w.text, text))
	if _met_again(text):
		return false
	if text.contains(SHIP_HIT + ": "):
		unsay_ship(text.get_slice(SHIP_HIT, 0))   # said again, with what is true now
	if _moved(now.get("text", ""), text):
		now = {}   # they are not there any more: a wrong room helps nobody
	if blocked and text.begins_with(TAKING):
		return false
	if StaysOn.is_line(text):   # P again: the last answer is not true any more
		if StaysOn.is_line(now.get("text", "")):
			now = {}
		if StaysOn.is_line(aside.get("text", "")):
			aside = {}
	var e := {"text": text, "rank": rank, "t0": t, "left": stay_of(rank, text)}
	if rank == REPLY and (blocked or hush or (fight and not _may_cut(e, t))):
		aside = {"text": text, "until": t + ASIDE_STAY}
		return false
	if text.contains(" IS OUT: "):   # what it counted has come
		clock = {}
	if text.begins_with("YOUR TEAM IS OUT"):   # nothing said before it matters any more
		now = {}
		waiting = []
		losses = []
		aside = {}
	if clock.is_empty() and now.has("clock"):
		now = {}
	if text.contains(SEEN) and core_of(now.get("text", "")) != "":   # said in the same moment as the Core's theft: the order stays
		aside = {"text": text, "until": t + ASIDE_STAY}
		return false
	if clock_stands() and rank > BOARD:   # the last seconds stay where they are
		if rank != NEWS and rank != HINT:
			aside = {"text": text, "until": t + ASIDE_STAY}
		else:
			waiting.append(e)
		return false
	# The count to a wind that eats ships has its whole time: only boarders, your own
	# end and an alarm go before it.
	if _count_keeps(e):
		if rank == REPLY:
			aside = {"text": text, "until": t + ASIDE_STAY}
		else:
			waiting.append(e)
		return false
	var in_line: bool = rank == NEWS and now.get("rank", -1) == NEWS and now.text != text and not text.begins_with(Roof.RAIDERS)   # one after another
	if _later(e) or blocked or in_line or (rank == NEWS and core_of(now.get("text", "")) != "") or ((hush or tab or core_out or _yours_stands(text)) and rank == NEWS) or (rank == HINT and (hush or busy or alarm or fight or now.has("rest"))) or (fight and not _may_cut(e, t)):
		waiting.append(e)
		return false
	_put(e, t)
	return true


func _count_keeps(e: Dictionary) -> bool:
	return StrangeWarn.is_line(now.get("text", "")) and e.rank > BOARD and not StrangeWarn.is_line(e.text) and not is_alarm(e.text)


## What happened to you or your ship stands: small news comes after it, not over it.
## Raiders at home don't wait for the line that explains an empty seat (QA, 29 Dec).
func _yours_stands(text := "") -> bool:
	return not now.is_empty() and not now.has("rest") and now.rank <= OWN and not (text.begins_with(Roof.RAIDERS) and now.text.begins_with("ALONE ABOARD"))


## In a fight: taken, boarded and lost cut what is lower, or the same notice again.
func _may_cut(e: Dictionary, t: float) -> bool:
	if now.is_empty() or now.text == e.text or now.text.contains(SEEN) and core_of(e.text) != "":
		return true
	if now.has("rest"):
		return _over_rest(e)
	if now.rank == ENDS:   # it stands its 4 s in one piece; only a taker at your cockpit goes before
		return e.rank == ENDS or e.text.begins_with(TAKING) and t - now.since >= LEAST
	if e.rank == REPLY:
		return now.rank >= REPLY
	if e.rank <= LOSS and e.rank < now.rank:
		return true
	return e.rank != NEWS and t - now.since >= LEAST and (e.rank <= now.rank or e.rank <= OWN)


## What it cut goes back into the line: whole if it hardly stood, a boarder's or
## a taker's plate with the seconds it had left.
func _put(e: Dictionary, t: float) -> void:
	if not now.is_empty() and now.text != e.text and not now.has("clock") and not now.has("rest"):
		if now.rank == REPLY:
			if t - now.since < LEAST:
				aside = {"text": now.text, "until": t + ASIDE_STAY}
		elif now.text.contains(SEEN) and core_of(e.text) != "":
			aside = {"text": now.text, "until": t + ASIDE_STAY}
		elif t - now.since < LEAST:
			waiting.push_front({"text": now.text, "rank": now.rank, "t0": t, "left": stay_of(now.rank, now.text)})
		elif (now.rank <= BOARD or StrangeWarn.is_line(now.text)) and now.until - t > 0.5:
			waiting.push_front({"text": now.text, "rank": now.rank, "t0": t, "left": now.until - t})
	now = {"text": e.text, "rank": e.rank, "since": t, "until": t + e.left}


## What it says is no longer true: gone wherever it stands or waits. True when
## it stood at the top.
## The same line with what is true now ("" takes it back), wherever it stands or
## waits. True when it is the one at the top.
func turn(old: String, new: String) -> bool:
	if new == "":
		return drop(old)
	for e: Dictionary in [now, aside] + waiting:
		if e.get("text", "") == old:
			e.text = new
	return now.get("text", "") == new


func drop(text: String) -> bool:
	waiting = waiting.filter(func(w): return w.text != text)
	if aside.get("text", "") == text:
		aside = {}
	if now.get("text", "") != text:
		return false
	now = {}
	return true


## Every line of now and waiting that ends with `tail`: see drop.
func drop_all(tail: String) -> bool:
	var top := false
	for text: String in ([now] + waiting).map(func(e: Dictionary) -> String: return e.get("text", "")):
		if text.ends_with(tail):
			top = drop(text) or top
	return top


func holds(text: String) -> bool:
	return text in [now.get("text", ""), aside.get("text", "")] or waiting.any(func(w): return w.text == text)


## What a first match teaches: nobody needs it this second, so it never stands over a
## question, a page or the yard (vision, 29 Dec: PlayerController.tips_shut).
const YARD_TIP := "Your saved ships print at the shipyard: Y (also in F1)."

static func is_tip(text: String) -> bool:
	return text == Objectives.WIN or text == YARD_TIP


## Per frame. True when another notice stands than before (or none).
func step(t: float, fight: bool, blocked := false) -> bool:
	var was: String = now.get("text", "")
	if now.has("rest") and (standing == "" or blocked):
		now = {}
	var other := _step_clock(t, fight, blocked)
	if not now.is_empty() and now.has("rest") == false and now.rank != ENDS and standing_red and standing != "" and t - now.since >= LEAST and not _over_rest(now):
		now = {}   # it grew worse while less was read
	if standing == "" or blocked or not now.is_empty():
		return other
	now = {"text": standing, "rank": ENDS, "since": t, "until": INF, "rest": true}
	return was != standing


func _step_clock(t: float, fight: bool, blocked: bool) -> bool:
	if now.has("clock"):
		if clock.is_empty() or hush or busy or blocked:
			now = {}
		else:
			now.merge({"text": clock.text, "until": t + 1.0}, true)
	var had: bool = clock_stands()
	var other := _step(t, fight, blocked)
	_tell_losses(t)
	if clock.is_empty() or hush or busy or blocked or not now.is_empty() and now.rank <= BOARD:
		return other or had and not clock_stands()
	if not had:
		waiting = waiting.filter(func(w): return w.rank <= BOARD or core_of(w.text) == "")   # old by the time it is over
		if not now.is_empty() and now.rank != NEWS and now.rank != HINT and t - now.since < LEAST:
			aside = {"text": now.text, "until": t + ASIDE_STAY}
		now = {"text": clock.text, "rank": OWN, "since": t, "until": t + 1.0, "clock": true}
	return other or not had


func _step(t: float, fight: bool, blocked: bool) -> bool:
	if tab:   # what waits for the key does not grow old
		for w in waiting:
			if w.rank == NEWS:
				w.t0 += maxf(t - _step_t, 0.0)
	_step_t = t
	waiting = waiting.filter(func(e): return t - e.t0 < ((INF if is_people(e.text) or e.text.contains(WRECK) or e.text.contains(SHIP_HIT) else CORE_WAIT if core_out or e.text.begins_with(Roof.RAIDERS) else NEWS_WAIT) if e.rank == NEWS else INF) and not _too_late(e, t))
	if not aside.is_empty() and t >= aside.until:
		aside = {}
	var was: String = now.get("text", "")
	if not now.is_empty() and t >= now.until:
		now = {}
	if now.get("rank", -1) == NEWS and core_out:   # it stood when the theft came
		now = {}
	if now.get("rank", -1) == NEWS and tab:
		waiting.push_front({"text": now.text, "rank": NEWS, "t0": t, "left": stay_of(NEWS, now.text)})
		now = {}
	if now.get("rank", -1) == HINT and (hush or busy or alarm or fight):
		waiting.append({"text": now.text, "rank": HINT, "t0": t, "left": STAY})
		now = {}
	if blocked:
		if now.get("rank", -1) == REPLY:
			aside = {"text": now.text, "until": t + ASIDE_STAY}
		elif not now.is_empty() and not was.begins_with(TAKING):   # the plate there says the same
			waiting.push_front({"text": now.text, "rank": now.rank, "t0": t, "left": stay_of(now.rank, now.text)})
		now = {}
		return was != ""
	var best := -1
	for i in waiting.size():
		if clock_stands() and waiting[i].rank > BOARD:
			continue
		if _later(waiting[i]) or standing != "" and standing_red and waiting[i].rank != ENDS and not _over_rest(waiting[i]):
			continue
		if (best < 0 or waiting[i].rank < waiting[best].rank) and not (fight and waiting[i].rank == NEWS and not (now.is_empty() and waiting[i].text.contains(SHIP_HIT))) and not ((hush or tab or core_out or _yours_stands(waiting[i].text)) and waiting[i].rank == NEWS) and not (waiting[i].rank == HINT and (hush or busy or alarm or fight or now.has("rest"))):
			best = i
	if best >= 0 and waiting[best].rank == NEWS and now.get("rank", -1) == NEWS:
		best = -1
	if best >= 0 and (now.is_empty() or now.has("clock") or now.has("rest") or now.rank != ENDS and t - now.since >= LEAST and not _count_keeps(waiting[best])):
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

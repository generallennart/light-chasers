class_name WreckWarn
## The wreck whose blast will reach the ship you are aboard (vision 28 Dec,
## specs/wreck-once-plan.md): for the line, the wreck's mark and the ticks. It
## goes through shields, so it is told, but only when it can hurt: in the last
## AHEAD seconds and only while some part of your hull is inside its reach.

const AHEAD := 15.0   # s: enough to call your crew back; more would nag while they work
const COL := Clarity.AMBER

static var active := false
static var ship: Node = null   # the wreck
static var secs := INF
static var back := 0.0         # m to back off, and no part of yours is hurt
static var at_now := false     # the plate at NOW says it, so the YOU plate does not
static var _frame := -1


static func clear() -> void:
	active = false
	ship = null
	secs = INF
	back = 0.0


## Once a frame, whoever asks first.
static func update(arena: Node, mine: Node) -> void:
	if _frame == Engine.get_process_frames():
		return
	_frame = Engine.get_process_frames()
	clear()
	if arena == null or mine == null or not mine.alive:
		return
	for id in arena.ships:
		var w = arena.ships[id]
		if not is_instance_valid(w) or w == mine or not Hulk.is_wreck(w) or w.wreck <= 0.0 or w.wreck > AHEAD or w.wreck >= secs or not arena.same_space(w, mine):
			continue
		var m: float = w.blast_over(mine)
		if m > 0.0:
			active = true
			ship = w
			secs = w.wreck
			back = m


static func line() -> String:
	return "WRECK BLOWS IN %d s · back off %d m" % [ceili(secs), ceili(back)] if active else ""

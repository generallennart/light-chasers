class_name StaysOn
extends RefCounted
## P chooses what stays on when the Command Points do not reach for everything
## (Defs.CP_MODES). It gave no answer, and no line said which of the four is on
## (vision, 29 Dec).

const WHAT := {"BALANCED": "shields and guns go off in turn", "GUNS FIRST": "guns are the last to go off",
	"SHIELDS FIRST": "shields are the last to go off", "BOARDING": "boarding pods are the last to go off"}


static func name_of(s: Node) -> String:
	return Defs.CP_MODES[clampi(s.cp_mode, 0, Defs.CP_MODES.size() - 1)].name


## An answer to P: TopPlates shows it at once.
static func is_line(text: String) -> bool:
	return WHAT.has(text.get_slice(":", 0).get_slice(",", 0))


var _ship := 0
var _mode := -1
var _told := {}   # each choice says once a match what it does

## The answer for whoever sits at the helm of s, "" = P was not pressed.
func answer(s: Node, seat: String) -> String:
	if s == null or not s.alive or seat != "helm":
		_ship = 0
		return ""
	var new: bool = _ship == s.ship_id and _mode != s.cp_mode
	_ship = s.ship_id
	_mode = s.cp_mode
	if not new:
		return ""
	var name := name_of(s)
	if SeatFirst.choice(s) != "":
		return SeatFirst.choice(s)
	if _told.has(name):
		return name
	_told[name] = true
	return "%s: %s" % [name, WHAT[name]]

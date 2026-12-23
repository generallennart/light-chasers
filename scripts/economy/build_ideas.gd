class_name BuildIdeas
extends RefCounted
## Three ideas for paying back building time (G 2026-12-23: "find a way and
## try some ideas. Dont settle without my yes"). ONE at a time, picked in the
## Test lab (Net.settings.lab_build_idea); off in every real match until G
## decides. None of them returns materials: no refund on ship loss (G).
##
##   lost    a design this team has lost prints faster: x2, then x4
##   ahead   the idle yard builds one marked design ahead from spare
##           materials and keeps it until someone launches it
##   design  minutes really spent editing a design come back as faster
##           printing of that design, once, and nowhere else

const LOST := "lost"
const AHEAD := "ahead"
const DESIGN := "design"
const LAB := [["Off (as in real matches)", ""], ["Lost ships print faster again", LOST],
	["Idle yard builds one ship ahead", AHEAD], ["Time spent designing speeds up printing", DESIGN]]

const LOST_MAX := 4.0          # most a lost design's print speeds up
const DESIGN_SHARE := 0.75     # most of one print's time the design bank pays
const DESIGN_BANK_MAX := 3600.0
const AHEAD_RESERVE := 200.0   # value the yard leaves in storage when building ahead
const EDIT_IDLE := 30.0        # builder: designing counts until this long after an edit

var losses := {}   # [team, design] -> times lost
var bank := {}     # [team, design] -> design seconds left


static func on(which: String) -> bool:
	return str(Net.settings.get("lab_build_idea", "")) == which


func ship_lost(team: int, design: String) -> void:
	var k := [team, design]
	losses[k] = int(losses.get(k, 0)) + 1


## Design time a player's own ship brings along. Counts once per match.
func bring(team: int, design: String, seconds: float) -> void:
	var k := [team, design]
	if is_finite(seconds) and seconds > 0.0 and not bank.has(k):
		bank[k] = minf(seconds, DESIGN_BANK_MAX)


## Seconds of printing the idea in use saves on a print that takes `base` s.
func saved(team: int, design: String, base: float) -> float:
	var k := [team, design]
	if on(LOST):
		return base * (1.0 - 1.0 / minf(LOST_MAX, pow(2.0, float(losses.get(k, 0)))))
	if on(DESIGN):
		return minf(float(bank.get(k, 0.0)), base * DESIGN_SHARE)
	return 0.0


## Same, and spends the design bank.
func spend(team: int, design: String, base: float) -> float:
	var s := saved(team, design, base)
	if s > 0.0 and on(DESIGN):
		bank[[team, design]] -= s
	return s


## An order cancelled before it began gives its design time back.
func give_back(team: int, design: String, seconds: float) -> void:
	if seconds > 0.0 and on(DESIGN):
		bank[[team, design]] = float(bank.get([team, design], 0.0)) + seconds


## Why a print is faster, for the yard panel ("" = it is not).
func reason(team: int, design: String, base: float) -> String:
	var s := saved(team, design, base)
	if s < 1.0:
		return ""
	return "%ds faster: %s" % [roundi(s), "your team lost one before" if on(LOST) else "time you spent designing it"]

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
##   design  minutes a player really spent editing a ship come back as faster
##           printing of that ship: once per match, on the print they choose

const LOST := "lost"
const AHEAD := "ahead"
const DESIGN := "design"
const LAB := [["Off (as in real matches)", ""], ["Lost ships print faster again", LOST],
	["Idle yard builds one ship ahead", AHEAD], ["Time spent designing speeds up printing", DESIGN]]

const LOST_MAX := 4.0          # most a lost design's print speeds up
const DESIGN_SHARE := 0.75     # most of one print's time design time pays
const AHEAD_RESERVE := 200.0   # value the yard leaves in storage when building ahead
const EDIT_IDLE := 30.0        # builder: designing counts until this long after an edit

var losses := {}     # [team, design] -> times lost
var used := {}       # peer -> true: this player spent their design time this match


static func on(which: String) -> bool:
	return str(Net.settings.get("lab_build_idea", "")) == which


func ship_lost(team: int, design: String) -> void:
	var k := [team, design]
	losses[k] = int(losses.get(k, 0)) + 1


## Seconds "lost" saves on a print that takes `base` s.
func saved(team: int, design: String, base: float) -> float:
	if not on(LOST):
		return 0.0
	return base * (1.0 - 1.0 / minf(LOST_MAX, pow(2.0, float(losses.get([team, design], 0)))))


## Seconds a player's design time would save on this print: 0 when they spent
## it already (once per match, on one print of their choice; vision 23 Dec).
func design_saves(peer: int, seconds: float, base: float) -> float:
	if not on(DESIGN) or used.has(peer) or not is_finite(seconds):
		return 0.0
	return clampf(seconds, 0.0, base * DESIGN_SHARE)


## Why a print is faster, for the yard panel ("" = it is not).
func reason(team: int, design: String, base: float) -> String:
	var s := saved(team, design, base)
	return "%d s faster: your team lost one before" % roundi(s) if s >= 1.0 else ""

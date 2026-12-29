class_name GrowBench
extends RefCounted
## When does a team's first frigate stand, and how long does the ship lie docked
## (vision, 29 Dec)? In a bot match one team prints a Ranger and grows it in four steps
## (GrowSteps), the other prints the same last drawing at once:
##   --match-soak=40 --teams=2 --grow-bench=0      (0 or 1 = the team that grows)
## Income, farmers and store are the match's own. A step is ordered as by its pilot
## (RefitYard.order) once the store holds it, HOME_TRIP seconds later: the way home.

const HOME_TRIP := 60.0
const PILOT := 990

static var grows := -2     # team, -1 = off
static var st := {}


static func on() -> bool:
	if grows == -2:
		grows = -1
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--grow-bench="):
				grows = int(a.trim_prefix("--grow-bench="))
	return grows >= 0


static func _say(econ: Node, t: int, text: String) -> void:
	print("[grow] %.1f min  T%d %s  %s" % [econ.time / 60.0, t, "grows" if t == grows else "prints", text])


## True: this team's shopping is done here.
static func think(econ: Node, t: int) -> bool:
	if t > 1:
		return false
	var s: Dictionary = st.get_or_add(t, {"step": -1, "id": 0, "docked": 0.0, "since": -1.0, "home": -1.0, "ready": false})
	if not s.ready:
		var farmers: int = econ.arena.ships.values().filter(func(x): return x.alive and x.team == t and not econ.is_base(x) and FarmBot.wants(x, econ)).size()
		if farmers < TeamBot.FARMERS or econ.prints.any(func(j): return j.team == t and not j.free):
			return false
		s.ready = true
		_say(econ, t, "farmers stand, saves from here")
	for j in econ.prints:
		if j.team == t and not j.free:
			var left := {}
			for c in j.costs.slice(j.next):
				EconDefs.add_to(left, c)
			TeamBot._balance_stock(econ, t, left)
			return true
	var ship = econ.arena.ships.get(s.id)
	if ship == null or not ship.alive:
		if s.id != 0:
			_say(econ, t, "lost the ship at step %d, begins again" % s.step)
		var want: String = "Ranger" if t == grows else "Grown Ranger"
		if t != grows and not DesignLib.has(want):
			DesignLib.add_remote(GrowSteps.drawing(GrowSteps.ADDS.size()))
		var there: Array = econ.arena.ships.values().filter(func(x): return x.alive and x.team == t and x.design_name == want and x.ship_id != s.id)
		if not there.is_empty() and s.has("asked"):
			s.id = there[-1].ship_id
			s.step = 0
			s.erase("asked")
			_say(econ, t, "%s stands (%s)" % [want, there[-1].design["class"]])
		else:
			s["asked"] = true
			econ.order_print(t, want)
		return true
	if t != grows:
		return false   # its frigate stands: the usual shopping goes on
	if s.since >= 0.0:   # the change is done
		s.docked += econ.time - s.since
		_say(econ, t, "step %d stands (%s), docked %.0f s, %.0f s in all" % [s.step, ship.design["class"], econ.time - s.since, s.docked])
		s.since = -1.0
		econ.arena.crew.erase(PILOT)
	if s.step >= GrowSteps.ADDS.size():
		return false
	var d := GrowSteps.drawing(s.step + 1)
	var q := RefitYard.quote(econ, ship, d)
	if not econ.team_can_pay(t, q.cost):
		TeamBot._balance_stock(econ, t, q.cost)
		s.home = -1.0
		return true
	if s.home < 0.0:
		s.home = econ.time + HOME_TRIP
	if econ.time < s.home:
		return true
	var b: Node = econ.yard_of(t)
	if b == null:
		return true
	econ.arena.galaxy.place(ship, econ.sys_of(b), b.global_position + Vector3(0, b.radius + 40.0, 0))
	ship.velocity = Vector3.ZERO
	econ.arena.crew[PILOT] = {"team": t, "ship": ship.ship_id, "seat": "helm", "walk": 0, "dead": 0.0, "bot": true}
	var why := RefitYard.order(econ, PILOT, ship.ship_id, d)
	if why == "":
		s.since = econ.time
		s.step += 1
		s.home = -1.0
		_say(econ, t, "orders step %d for %.0f: %s keeps %d of %d parts. %s" % [s.step, q.value, GrowSteps.ADDS[s.step - 1][0], q.keeps, q.of, q.words])
	else:
		econ.arena.crew.erase(PILOT)
		_say(econ, t, "waits: " + why)
	return true

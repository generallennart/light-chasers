extends Node
## The end screen's picture for THE MATCH AT A GLANCE (card HOW IT ENDS), with
## the numbers of a match that was really played to its end by bots:
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate
##         --bots=1 --seed=4 --match-soak=60 --soak-save=FILE
##   godot --path . --resolution 1280x720 -- --offline --galaxy --seed=4
##         --bots=0 --end-from=FILE --end-shot=PNG

const KEEP := ["clock", "out", "out_order", "winner", "stats"]

var arena: Node
var shot := ""
var from := ""


static func save(rules: Node, path: String) -> void:
	var d := {"survey": rules.galaxy.survey_data}
	for k in KEEP:
		d[k] = rules.get(k)
	FileAccess.open(path, FileAccess.WRITE).store_string(var_to_str(d))


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--end-shot="):
			shot = a.trim_prefix("--end-shot=")
		elif a.begins_with("--end-from="):
			from = a.trim_prefix("--end-from=")
	await get_tree().create_timer(4.0).timeout
	var rules: Node = arena.match_rules
	var d: Dictionary = str_to_var(FileAccess.get_file_as_string(from))
	for k in KEEP:
		rules.set(k, d[k])
	rules.galaxy.survey_data = d.survey
	if "--end-people" in OS.get_cmdline_user_args():   # ten people round the table
		var n := ["Dana", "Sam", "Mia", "Tom", "Jonas", "Lea", "Ben", "Nora", "Felix", "Ida"]
		for k in n.size():
			arena.deeds[n[k]] = {"team": k % rules.teams, "ships": float((k + 1) % 4), "hits": 7.0 * ((k * 3) % 8), "fix": 31.0 * ((k * 5 + 2) % 7), "ore": 120.0 * (k % 3), "loads": float((k * 7) % 9), "hand": float(k % 2) * 4.0, "built": float((k * 2) % 5), "km": 137.0 * ((k * 4) % 9)}
		arena.deeds.Dana = {"team": 0, "secs": 2000.0, "at": {"helm": 1860.0, "gun1": 140.0}}   # three with nothing to count
		arena.deeds.Ben = {"team": 6 % rules.teams, "secs": 2700.0, "at": {"aboard the Vanguard": 2400.0, "gun2": 300.0}}
		arena.deeds.Ida = {"team": 9 % rules.teams, "secs": 100.0, "at": {"gun2": 100.0}}
		if "--end-two" in OS.get_cmdline_user_args():
			arena.deeds = {"Dana": arena.deeds.Dana, "Sam": arena.deeds.Sam}
		arena.deeds_prints = {"Ranger": 2 if arena.deeds.size() == 2 else 7, "Gleaner": 4 if arena.deeds.size() > 2 else 0}
	rules._show_end()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot)
	print("[end shot] ", shot)
	get_tree().quit()

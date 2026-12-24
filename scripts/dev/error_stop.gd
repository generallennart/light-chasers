class_name ErrorStop
extends Logger
## A script error ends only the function it happens in; the test around it goes
## on and prints PASS, though its last checks never ran (the builder test, 24
## Dec). With this logger the first script error ends the whole test run, before
## any PASS. Put in by Net whenever the game starts with a test flag.


static func wanted(args: PackedStringArray) -> bool:
	return not "--errors-go-on" in args and Array(args).any(func(a):
		var flag := str(a).get_slice("=", 0)
		return flag.ends_with("-test") or flag.ends_with("selftest") or flag.ends_with("-audit") or flag.ends_with("-guard"))


func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, traces: Array[ScriptBacktrace]) -> void:
	if error_type != ERROR_TYPE_SCRIPT:
		return
	printraw("\nTEST STOPPED BY A SCRIPT ERROR: %s %s\n" % [code, rationale])
	for t in traces:
		printraw(t.format() + "\n")
	OS.kill(OS.get_process_id())

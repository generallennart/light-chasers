class_name WordTap
## Dev: every word a canvas draws, for MixProbe (--mix-words). Nothing in the game calls it:
## tools/word_tap.py writes the calls into a throwaway copy of the project.

static var said := {}   # words -> the file that drew them, since the probe last looked


static func t(text: Variant, by: String) -> String:
	if str(text) != "":
		said[str(text)] = by
	return str(text)

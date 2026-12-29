class_name OldLogMarks
extends RefCounted

## The marks that lines written by an older version hold (an exported log
## file, a String entry of an old replay) and today's in their place. The
## shipped fonts lack the old ones
## (hunterdurbin/godzilla-sim-issue-tracker#435).

const TODAY: Dictionary[String, String] = {
	"❰": "‹",
	"❱": "›",
	"✦": "◆",
	"⤷": "└",
}


static func replaced(text: String) -> String:
	for mark in TODAY:
		text = text.replace(mark, TODAY[mark])
	return text

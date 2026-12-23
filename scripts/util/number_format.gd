class_name NumberFormat
extends RefCounted
## One thousands-separator formatter for the CP / threat displays.
##
## Locale: always a comma, never the user's locale. Card CP is written "12,000"
## on the cards themselves and in every translation, and the deck-builder tests
## parse that shape back out of the labels.


## `value` with a comma every three digits: 12000 -> "12,000", -2000 -> "-2,000".
static func thousands(value: int) -> String:
	var text := str(value)
	var sign_prefix := ""
	if text.begins_with("-"):
		sign_prefix = "-"
		text = text.substr(1)  # str() of the digits: safe for the most negative int
	var out := ""
	while text.length() > 3:
		out = "," + text.substr(text.length() - 3) + out
		text = text.substr(0, text.length() - 3)
	return sign_prefix + text + out

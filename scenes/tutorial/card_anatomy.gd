class_name CardAnatomy
extends RefCounted

## Where each labelled field sits on a printed card, per card frame
## (hunterdurbin/godzilla-sim-issue-tracker#152 row 11 and its hunterdurbin/godzilla-sim-issue-tracker#157
## amendment: callouts are anchored per frame, not per card). Anchors are
## fractions of the card as it is shown upright: portrait for monster and
## battle cards, landscape for strategy cards (the frame is printed
## sideways). Read off the ESD starter art (hunterdurbin/godzilla-sim-issue-tracker#156 prototype findings, piece 4).
##
## Callout names are the lesson scripts' (docs/tutorial/*.md, "callouts:"):
## a lesson file's `card.callouts` lists them; `STR_LESSON_CALLOUT_<NAME>`
## is each one's label.

## Each callout: [anchor (fraction of the shown card), side the label sits on,
## the bends of the line from the label to the anchor (optional, same
## fractions)]. The anchor carries the line's end mark, so it lies on the
## field's edge or just beside its print, never on a word or a number. A line
## bends where a straight one would run through another field: in the gap
## between the art or text box and the invasion icon ("trait"), and between the
## type and the film title ("colour", which points at the coloured name bar).
## tests/unit/tutorial/test_card_callout_view.gd holds the printed areas.
const FRAMES := {
	CardEnums.CardType.MONSTER: {
		"rank": [Vector2(0.022, 0.065), "left"],
		"type": [Vector2(0.976, 0.045), "right"],
		"name": [Vector2(0.24, 0.05), "left", [Vector2(0.01, 0.012), Vector2(0.18, 0.012)]],
		"text": [Vector2(0.953, 0.845), "right"],
		"trait": [Vector2(0.1875, 0.945), "left", [Vector2(0.0, 0.885), Vector2(0.1015, 0.885)]],
		"threat_level": [Vector2(0.957, 0.914), "right"],
		"invasion_icon": [Vector2(0.031, 0.927), "left"],
		"colour": [Vector2(0.765, 0.05), "right", [Vector2(0.99, 0.077), Vector2(0.81, 0.077)]],
	},
	CardEnums.CardType.BATTLE: {
		"rank": [Vector2(0.022, 0.065), "left"],
		"type": [Vector2(0.976, 0.045), "right"],
		"text": [Vector2(0.953, 0.8), "right"],
		"name": [Vector2(0.775, 0.905), "right", [Vector2(0.99, 0.881), Vector2(0.805, 0.881)]],
		"trait": [Vector2(0.1875, 0.945), "left", [Vector2(0.0, 0.885), Vector2(0.1015, 0.885)]],
		"counter_power": [Vector2(0.976, 0.912), "right"],
		"invasion_icon": [Vector2(0.031, 0.927), "left"],
	},
	CardEnums.CardType.STRATEGY: {
		"rank": [Vector2(0.02, 0.91), "left"],
		"type": [Vector2(0.98, 0.06), "right"],
		"colour": [Vector2(0.985, 0.45), "right"],
		"text": [Vector2(0.037, 0.8), "left"],
		"name": [Vector2(0.8, 0.93), "right", [Vector2(0.99, 0.985), Vector2(0.84, 0.985)]],
		"invasion_icon": [Vector2(0.99, 0.915), "right"],
	},
}
## Lesson-script aliases for the same field.
const ALIASES := {"traits": "trait", "color": "colour", "threat": "threat_level", "reminder_text": "text"}


## The callout `callout` on a `card_type` frame: {"anchor": Vector2,
## "side": "left" | "right", "bends": Array}, or {} when that frame has no such field.
static func callout(card_type: int, callout_name: String) -> Dictionary:
	var key: String = ALIASES.get(callout_name, callout_name)
	var frame: Dictionary = FRAMES.get(card_type, {})
	if not frame.has(key):
		return {}
	var entry: Array = frame[key]
	return {"anchor": entry[0], "side": entry[1], "bends": entry[2] if entry.size() > 2 else []}


## The translation key of a callout's label.
static func label_key(callout_name: String) -> String:
	var key: String = ALIASES.get(callout_name, callout_name)
	return "STR_LESSON_CALLOUT_" + key.to_upper()

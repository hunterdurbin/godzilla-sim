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

## Each callout: [anchor (fraction of the shown card), side the label sits on].
const FRAMES := {
	CardEnums.CardType.MONSTER: {
		"rank": [Vector2(0.09, 0.065), "left"],
		"type": [Vector2(0.88, 0.045), "right"],
		"name": [Vector2(0.5, 0.045), "right"],
		"text": [Vector2(0.5, 0.75), "right"],
		"trait": [Vector2(0.5, 0.935), "left"],
		"threat_level": [Vector2(0.87, 0.955), "right"],
		"invasion_icon": [Vector2(0.06, 0.93), "left"],
		"colour": [Vector2(0.7, 0.065), "right"],
	},
	CardEnums.CardType.BATTLE: {
		"rank": [Vector2(0.09, 0.065), "left"],
		"type": [Vector2(0.88, 0.045), "right"],
		"text": [Vector2(0.55, 0.66), "right"],
		"name": [Vector2(0.5, 0.89), "left"],
		"trait": [Vector2(0.5, 0.935), "left"],
		"counter_power": [Vector2(0.87, 0.955), "right"],
		"invasion_icon": [Vector2(0.06, 0.93), "left"],
	},
	CardEnums.CardType.STRATEGY: {
		"rank": [Vector2(0.05, 0.88), "left"],
		"type": [Vector2(0.92, 0.06), "right"],
		"colour": [Vector2(0.985, 0.45), "right"],
		"text": [Vector2(0.5, 0.78), "left"],
		"name": [Vector2(0.5, 0.91), "right"],
		"invasion_icon": [Vector2(0.94, 0.91), "right"],
	},
}
## Lesson-script aliases for the same field.
const ALIASES := {"traits": "trait", "color": "colour", "threat": "threat_level", "reminder_text": "text"}


## The callout `callout` on a `card_type` frame: {"anchor": Vector2,
## "side": "left" | "right"}, or {} when that frame has no such field.
static func callout(card_type: int, callout_name: String) -> Dictionary:
	var key: String = ALIASES.get(callout_name, callout_name)
	var frame: Dictionary = FRAMES.get(card_type, {})
	if not frame.has(key):
		return {}
	var entry: Array = frame[key]
	return {"anchor": entry[0], "side": entry[1]}


## The translation key of a callout's label.
static func label_key(callout_name: String) -> String:
	var key: String = ALIASES.get(callout_name, callout_name)
	return "STR_LESSON_CALLOUT_" + key.to_upper()

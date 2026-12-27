class_name ReplayViewerPadHints
extends RefCounted

## Pure controller-hint logic for the replay viewer, kept static so gdUnit
## covers it headlessly (same pattern as DeckBuilderPadHints).


## ctx: {"area": "card"|"slider"|"chrome"}, where the pad focus is. An open
## overlay shows its own hints, so this has none for it.
## Returns [{action, text_key, action2?}]; the caller tr()s text_key into the
## pre-translated "text" OverlayHintRow.set_hints expects.
static func compute(ctx: Dictionary) -> Array[Dictionary]:
	var hints: Array[Dictionary] = []
	match String(ctx.get("area", "chrome")):
		"card":
			hints.append({"action": &"pad_inspect", "text_key": "STR_GB_HINT_INSPECT"})
		"slider":
			hints.append({"action": &"pad_nav_left", "action2": &"pad_nav_right",
					"text_key": "STR_RV_HINT_ADJUST"})
		_:
			hints.append({"action": &"pad_confirm", "text_key": "STR_GB_HINT_SELECT"})
	# Bumpers step one snapshot, triggers jump a whole turn — always live.
	hints.append({"action": &"pad_focus_log", "action2": &"pad_focus_tracker",
			"text_key": "STR_RV_HINT_STEP"})
	hints.append({"action": &"pad_play_card_rage", "action2": &"pad_play_card_invasion",
			"text_key": "STR_RV_HINT_TURN"})
	hints.append({"action": &"pad_cancel", "text_key": "STR_RV_EXIT"})
	return hints

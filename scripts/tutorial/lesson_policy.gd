class_name LessonPolicy
extends IntentPolicy

## The board's IntentPolicy during a lesson (hunterdurbin/godzilla-sim-issue-tracker#190;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 5, 21, 27 as amended; ADR 0009),
## derived from the LessonRunner's current step: the current action step's
## game action (its commit and the staging intents that lead to it) and its
## fixed answers are allowed; every other game action is refused, and an
## explain step allows none. Looking (INSPECT, CHROME) never reaches a
## policy (BoardInputRouter.allows).
##
## It translates a BoardIntent into the runner's probes
## (`LessonRunner.allows_main_action`, `allows_answer`): card instance ids
## become base ids, an ANSWER becomes its script-entry shape
## (LessonPlayerInput class doc), and a staging intent asks for the game
## action it leads to with the fields not yet chosen left out. Allowed is
## not resolved: the runner passes the step on GameEvents.
##
## Never refused, since none is a game action (GLOSSARY): CANCEL (backing
## out of a staged action), CONFIRM_STEP (a lesson never asks one),
## CHOOSE_FIRST_PLAYER (a lesson resumes its snapshot), CONCEDE (hidden in a
## lesson) and acknowledging a reveal (`cards_revealed`: reading cards).

var _runner: LessonRunner


func _init(runner: LessonRunner) -> void:
	_runner = runner


func allows(intent: BoardIntent) -> bool:
	match intent.kind:
		BoardIntent.Kind.CANCEL, BoardIntent.Kind.CONFIRM_STEP, \
				BoardIntent.Kind.CHOOSE_FIRST_PLAYER, BoardIntent.Kind.CONCEDE:
			return true
	if intent.seat != Lesson.HUMAN_SEAT:
		return false
	match intent.kind:
		BoardIntent.Kind.BEGIN_ACTION:
			return _main(intent.action, _step_card(), {})
		BoardIntent.Kind.PICK_HAND_CARD:
			return _pick_hand_card(intent)
		BoardIntent.Kind.PICK_ZONE:
			return intent.prompt == &"zone_target" \
					and _runner.allows_answer({"choice": "select_zone", "value": intent.zone})
		BoardIntent.Kind.PICK_STRATEGY:
			if intent.prompt == &"play_strategy":
				return _main(CardEnums.ActionType.PLAY_STRATEGY, _step_card(),
						{"strategy_index": intent.strategy_idx})
			return intent.prompt == &"strategy_target" \
					and _runner.allows_answer({"choice": "select_strategy", "value": intent.strategy_idx})
		BoardIntent.Kind.TOGGLE_PICK:
			return _toggle_pick(intent)
		BoardIntent.Kind.BEGIN_END_MAIN, BoardIntent.Kind.END_MAIN:
			return _main(CardEnums.ActionType.PASS, "", {})
		BoardIntent.Kind.PLAY:
			var params := {}
			if intent.zone >= 0:
				params["zone_index"] = intent.zone
			if intent.strategy_idx >= 0:
				params["strategy_index"] = intent.strategy_idx
			return _main(intent.action, _base(intent.card_id), params)
		BoardIntent.Kind.ANSWER:
			if intent.prompt == &"cards_revealed":
				return true
			var entry := _answer_entry(intent)
			return not entry.is_empty() and _runner.allows_answer(entry)
	return false


# --- Staging ---

## A hand card picked for the pending action, picked up to drag (the drop
## is a PLAY of the step's action), or picked for a hand-card prompt.
func _pick_hand_card(intent: BoardIntent) -> bool:
	var card := _base(intent.card_id)
	if intent.prompt == &"hand_card_selection":
		return _runner.allows_answer({"choice": "select_hand_card", "card": card})
	if intent.prompt != &"":
		return false
	if intent.action >= 0:
		return _main(intent.action, card, {})
	var step := _runner.current_step()
	return step != null and _main(step.main_action_type(), card, {})


## One pick of a multi-pick prompt: allowed when an allowed answer to that
## prompt contains it.
func _toggle_pick(intent: BoardIntent) -> bool:
	match intent.prompt:
		&"hand_discard":
			return _some_allowed_answer_has("choose_hand_discards", "cards", _base(intent.card_id))
		&"zones_target":
			return _some_allowed_answer_has("select_zones", "value", intent.zone)
	return false


func _some_allowed_answer_has(choice: String, key: String, pick: Variant) -> bool:
	var step := _runner.current_step()
	if step == null or not step.is_action():
		return false
	var entries: Array[Dictionary] = [step.action]
	entries.append_array(step.answers)
	for entry in entries:
		if str(entry.get("choice", "")) != choice or not _runner.allows_answer(entry):
			continue
		for value: Variant in entry.get(key, []):
			if LessonStep.same_value(value, pick):
				return true
	return false


# --- Answers ---

## The ANSWER in the script-entry shape LessonPlayerInput reports
## (`choice_answered`); {} for a prompt with no lesson counterpart.
func _answer_entry(intent: BoardIntent) -> Dictionary:
	match intent.prompt:
		&"choice":
			return {"choice": "choose_option", "value": int(intent.value)}
		&"zone_target":
			return {"choice": "select_zone", "value": intent.zone}
		&"zones_target":
			return {"choice": "select_zones", "value": (intent.value as Array).duplicate() if intent.value is Array else []}
		&"strategy_target":
			return {"choice": "select_strategy", "value": intent.strategy_idx}
		&"hand_card_selection":
			if intent.card_id.is_empty():
				return {"choice": "select_hand_card", "skip": true}
			return {"choice": "select_hand_card", "card": _base(intent.card_id)}
		&"hand_discard":
			return {"choice": "choose_hand_discards", "cards": _bases(intent.value)}
		&"deck_search":
			var found: Dictionary = intent.value if intent.value is Dictionary else {}
			if found.is_empty():
				return {"choice": "search_cards", "skip": true}
			return {"choice": "search_cards", "card": CardUtils.base_id(found)}
		&"card_select":
			return {"choice": "select_cards", "cards": _bases(intent.value)}
		&"deck_arrange":
			var arranged: Dictionary = intent.value if intent.value is Dictionary else {}
			return {"choice": "arrange_deck", "keep": _bases(arranged.get("keep", [])),
					"discard": _bases(arranged.get("discard", []))}
		&"monster_rankup":
			# The rank-up pool is the seat's monster deck (counter_resolver).
			var deck: Array = _runner.turn_manager.game_state.players[intent.seat].monster_deck \
					if _runner.turn_manager != null else []
			var index := int(intent.value) if intent.value != null else -1
			if index < 0 or index >= deck.size():
				return {"choice": "choose_rankup", "skip": true}
			return {"choice": "choose_rankup", "card": CardUtils.base_id(deck[index])}
	return {}


# --- Helpers ---

func _main(action_type: int, card_id: String, params: Dictionary) -> bool:
	return _runner.allows_main_action(action_type, card_id, params)


## The card the current step's game action names, standing in for a card
## the gesture has not chosen yet ("" when it names none).
func _step_card() -> String:
	var step := _runner.current_step()
	return str(step.action.get("card", "")) if step != null else ""


## Base id of a card instance id (`EBP04-067_0_3` -> `EBP04-067`).
static func _base(card_id: String) -> String:
	return CardUtils.base_id({"id": card_id})


## Base ids of a list of instance ids or card dictionaries.
static func _bases(cards: Variant) -> Array[String]:
	var out: Array[String] = []
	if cards is Array:
		for card: Variant in cards:
			out.append(CardUtils.base_id(card) if card is Dictionary else _base(str(card)))
	return out

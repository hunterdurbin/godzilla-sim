class_name SignalPlayerInput
extends PlayerInput

## Live-play PlayerInput: every decision emits a request signal for the
## presentation layer (local UI, RPC routing to a remote peer, or the bot)
## and suspends until the matching resolve_*() callback delivers the answer.
##
## When a request signal has no connections the decision falls back to the
## PlayerInput base defaults — preserving the old EffectHandler behavior where
## prompts auto-resolved without a UI attached.
##
## Every resolve_*() names the seat answering; an answer whose seat was not
## asked the pending decision is dropped (warned), never matched by kind
## alone (hunterdurbin/godzilla-sim-issue-tracker#336). The seat asked is the
## request's `player_id` (confirm_step's: the turn player, which
## `confirmation_requested` carries like every other prompt).
##
## Resolution is safe in either order: a handler may call resolve_*()
## synchronously during the request emit (the answer is recorded before the
## await starts) or any number of frames later.

## Decision-request signals. Signatures match the prompts that previously
## lived on EffectHandler / ActionHandler / TurnManager so presentation-side
## handlers connect unchanged.
signal choice_requested(player_id: int, options: Array[String], prompt: String)
signal deck_search_requested(player_id: int, matching_cards: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool, decline: PlayerInput.SearchDecline)
signal card_select_requested(player_id: int, matching_cards: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int)
signal hand_discard_requested(player_id: int, discard_count: int)
signal hand_card_selection_requested(player_id: int, valid_indices: Array[int], prompt: String, allow_skip: bool)
signal zone_target_requested(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, max_rank: int)
signal zones_target_requested(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, constraints: Dictionary)
signal strategy_target_requested(player_id: int, target_player_id: int, valid_indices: Array[int], prompt: String)
signal opponent_choice_requested(player_id: int, candidates: Array[int], prompt: String, kind: PlayerInput.OpponentChoice)
signal deck_arrange_requested(player_id: int, cards: Array[Dictionary], prompt: String)
signal cards_revealed_requested(player_id: int, cards: Array[Dictionary], title: String)
signal monster_rankup_requested(player_id: int, monsters: Array[Dictionary], valid_indices: Array[int], prompt: String)
signal confirmation_requested(player_id: int, prompt: String, setting: String)

## The engine took the answer to decision `kind` asked of `seat` and moved
## on (emitted inside the engine's flow, before it goes on: a listener that
## closes a prompt still open for it defers the work). Not emitted when
## teardown resumes a decision.
signal decision_settled(kind: String, seat: int)

## Pending decisions keyed by kind: key -> {"resolved": bool, "value":
## Variant, "seat": int (the seat asked; only its answer resolves it)}.
var _pending: Dictionary = {}
signal _answer_delivered()

## Set by teardown(): late resolve_*() calls (e.g. bot SceneTreeTimer
## callbacks outliving the match) become silent no-ops instead of resuming
## engine coroutines into torn-down objects.
var _torn_down: bool = false


## Drop pending decisions at match teardown and resume every coroutine still
## awaiting one; from then on every decision answers at once with its default,
## opening no prompt. Idempotent.
##
## A suspended decision cannot just be dropped: a chain of nested awaits holds
## itself (each frame holds the one it awaits, which holds it back through its
## completion signal) and, through its locals, the engine — leaking the
## abandoned match (GLOSSARY.md; hunterdurbin/godzilla-sim-issue-tracker#192).
## So each resumes with the answer an unconnected input gives (the
## PlayerInput defaults), and the effect it returns into runs to its end on
## the abandoned match's state. TurnManager.teardown silences the match's
## signals first, so none of that reaches a listener.
func teardown() -> void:
	if _torn_down:
		return
	_torn_down = true
	_pending.clear()
	_answer_delivered.emit()


# --- Decision methods (engine-facing) ---

func choose_option(player_id: int, options: Array[String], prompt: String) -> int:
	if options.is_empty():
		return -1
	if _torn_down or choice_requested.get_connections().is_empty():
		return super(player_id, options, prompt)
	_open("choice", player_id)
	choice_requested.emit(player_id, options, prompt)
	var answer: Variant = await _take("choice")
	return super(player_id, options, prompt) if _torn_down else answer


func search_cards(player_id: int, matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool, decline: SearchDecline = SearchDecline.NONE) -> Dictionary:
	if _torn_down or deck_search_requested.get_connections().is_empty():
		return super(player_id, matching, all_cards, prompt, allow_skip, decline)
	_open("deck_search", player_id)
	deck_search_requested.emit(player_id, matching, all_cards, prompt, allow_skip, decline)
	var answer: Variant = await _take("deck_search")
	return super(player_id, matching, all_cards, prompt, allow_skip, decline) if _torn_down else answer


func select_cards(player_id: int, matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> Array[Dictionary]:
	if _torn_down or card_select_requested.get_connections().is_empty():
		return super(player_id, matching, all_cards, prompt, min_count, max_count)
	_open("card_select", player_id)
	card_select_requested.emit(player_id, matching, all_cards, prompt, min_count, max_count)
	var answer: Variant = await _take("card_select")
	return super(player_id, matching, all_cards, prompt, min_count, max_count) if _torn_down else answer


func choose_hand_discards(player_id: int, count: int, hand_size: int) -> Array[int]:
	if _torn_down or hand_discard_requested.get_connections().is_empty():
		return super(player_id, count, hand_size)
	_open("hand_discard", player_id)
	hand_discard_requested.emit(player_id, count)
	var answer: Variant = await _take("hand_discard")
	return super(player_id, count, hand_size) if _torn_down else answer


func select_hand_card(player_id: int, valid_indices: Array[int], prompt: String, allow_skip: bool) -> int:
	if _torn_down or hand_card_selection_requested.get_connections().is_empty():
		return super(player_id, valid_indices, prompt, allow_skip)
	_open("hand_card_selection", player_id)
	hand_card_selection_requested.emit(player_id, valid_indices, prompt, allow_skip)
	var answer: Variant = await _take("hand_card_selection")
	return super(player_id, valid_indices, prompt, allow_skip) if _torn_down else answer


func select_zone(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, max_rank: int = -1) -> int:
	if _torn_down or zone_target_requested.get_connections().is_empty():
		return super(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank)
	_open("zone_target", player_id)
	zone_target_requested.emit(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank)
	var answer: Variant = await _take("zone_target")
	return super(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank) if _torn_down else answer


func select_zones(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, constraints: Dictionary = {}) -> Array[int]:
	if _torn_down or zones_target_requested.get_connections().is_empty():
		return super(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints)
	_open("zones_target", player_id)
	zones_target_requested.emit(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints)
	var answer: Variant = await _take("zones_target")
	return super(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints) if _torn_down else answer


func select_strategy(player_id: int, target_player_id: int, valid_indices: Array[int], prompt: String) -> int:
	if _torn_down or strategy_target_requested.get_connections().is_empty():
		return super(player_id, target_player_id, valid_indices, prompt)
	_open("strategy_target", player_id)
	strategy_target_requested.emit(player_id, target_player_id, valid_indices, prompt)
	var answer: Variant = await _take("strategy_target")
	return super(player_id, target_player_id, valid_indices, prompt) if _torn_down else answer


func choose_opponent(player_id: int, candidates: Array[int], prompt: String, kind: PlayerInput.OpponentChoice) -> int:
	if _torn_down or candidates.size() < 2 or opponent_choice_requested.get_connections().is_empty():
		return super(player_id, candidates, prompt, kind)
	_open("opponent_choice", player_id)
	opponent_choice_requested.emit(player_id, candidates, prompt, kind)
	var answer: Variant = await _take("opponent_choice")
	return super(player_id, candidates, prompt, kind) if _torn_down else answer


func arrange_deck(player_id: int, cards: Array[Dictionary], prompt: String) -> Dictionary:
	if _torn_down or deck_arrange_requested.get_connections().is_empty():
		return super(player_id, cards, prompt)
	_open("deck_arrange", player_id)
	deck_arrange_requested.emit(player_id, cards, prompt)
	var answer: Variant = await _take("deck_arrange")
	return super(player_id, cards, prompt) if _torn_down else answer


func acknowledge_reveal(player_id: int, cards: Array[Dictionary], title: String) -> void:
	if _torn_down or cards_revealed_requested.get_connections().is_empty():
		return
	_open("cards_revealed", player_id)
	cards_revealed_requested.emit(player_id, cards, title)
	await _take("cards_revealed")


func choose_rankup(player_id: int, monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> int:
	if _torn_down or monster_rankup_requested.get_connections().is_empty():
		return super(player_id, monsters, valid_indices, prompt)
	_open("monster_rankup", player_id)
	monster_rankup_requested.emit(player_id, monsters, valid_indices, prompt)
	var answer: Variant = await _take("monster_rankup")
	return super(player_id, monsters, valid_indices, prompt) if _torn_down else answer


func confirm_step(player_id: int, prompt: String, setting: String) -> void:
	if _torn_down or confirmation_requested.get_connections().is_empty():
		return
	_open("confirmation", player_id)
	confirmation_requested.emit(player_id, prompt, setting)
	await _take("confirmation")


# --- Resolve callbacks (presentation-facing; names kept from the old API) ---
#
# Each takes the seat answering first: the answer resolves the pending
# decision of its kind only when that decision was asked of `seat`
# (hunterdurbin/godzilla-sim-issue-tracker#336). A late answer from another
# seat — a bot's after its delay, a stale overlay — is dropped with a
# warning instead of resolving whichever seat's prompt of that kind is open.

func resolve_choice(seat: int, index: int) -> void:
	_deliver("choice", seat, index)


func resolve_deck_search(seat: int, selected_card: Dictionary) -> void:
	_deliver("deck_search", seat, selected_card)


func resolve_card_select(seat: int, selected: Array[Dictionary]) -> void:
	_deliver("card_select", seat, selected)


func resolve_hand_discard(seat: int, hand_indices: Array[int]) -> void:
	_deliver("hand_discard", seat, hand_indices)


func resolve_hand_card_selection(seat: int, hand_index: int) -> void:
	_deliver("hand_card_selection", seat, hand_index)


func resolve_zone_target(seat: int, zone_index: int) -> void:
	_deliver("zone_target", seat, zone_index)


func resolve_zones_target(seat: int, zone_indices: Array[int]) -> void:
	_deliver("zones_target", seat, zone_indices)


func resolve_strategy_target(seat: int, strategy_index: int) -> void:
	_deliver("strategy_target", seat, strategy_index)


func resolve_opponent_choice(seat: int, chosen_player_id: int) -> void:
	_deliver("opponent_choice", seat, chosen_player_id)


func resolve_deck_arrange(seat: int, keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
	_deliver("deck_arrange", seat, {"keep": keep, "discard": discard})


func resolve_cards_revealed(seat: int) -> void:
	_deliver("cards_revealed", seat, null)


func resolve_monster_rankup(seat: int, index: int) -> void:
	_deliver("monster_rankup", seat, index)


func resolve_confirmation(seat: int) -> void:
	_deliver("confirmation", seat, null)


## True if a decision of the given kind is awaiting an answer (diagnostics).
func pending_kinds() -> Array:
	return _pending.keys()


func has_open_decision() -> bool:
	return not _pending.is_empty()


## The seat the pending decision of `key` was asked of; -1 when none is
## pending.
func pending_seat(key: String) -> int:
	return int(_pending[key]["seat"]) if _pending.has(key) else -1


# --- Internals ---

func _open(key: String, seat: int) -> void:
	_pending[key] = {"resolved": false, "value": null, "seat": seat}


func _deliver(key: String, seat: int, value: Variant) -> void:
	if _torn_down:
		# Late resolve after match teardown (e.g. a bot SceneTreeTimer that
		# outlived the scene) — expected, drop silently.
		return
	if not _pending.has(key):
		push_warning("[PlayerInput] Unsolicited resolve for '%s' (seat %d) ignored" % [key, seat])
		return
	if int(_pending[key]["seat"]) != seat:
		push_warning("[PlayerInput] Resolve for '%s' from seat %d ignored: seat %d's is pending" % [
				key, seat, int(_pending[key]["seat"])])
		return
	if _pending[key]["resolved"]:
		push_warning("[PlayerInput] Duplicate resolve for '%s' (seat %d) ignored" % [key, seat])
		return
	_pending[key]["resolved"] = true
	_pending[key]["value"] = value
	_answer_delivered.emit()


## The answer to decision `key` once delivered; null when teardown resumes it
## (the caller then answers with its PlayerInput default). Emits
## `decision_settled` as the engine takes the answer.
func _take(key: String) -> Variant:
	while not _torn_down and not _pending[key]["resolved"]:
		await _answer_delivered
	if _torn_down:
		return null
	var value: Variant = _pending[key]["value"]
	var seat: int = int(_pending[key]["seat"])
	_pending.erase(key)
	decision_settled.emit(key, seat)
	return value

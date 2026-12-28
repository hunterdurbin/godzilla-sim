class_name PlayerInput
extends RefCounted

## The engine's player-decision port. One method per decision the engine can
## ask a player to make. Engine code always `await`s these calls; GDScript
## resolves `await` on a non-coroutine return immediately, so synchronous
## implementations (this base class, ScriptedPlayerInput) and signal-awaiting
## ones (SignalPlayerInput) share the same call shape.
##
## The base implementations are the headless fallbacks that used to live
## behind the `X_requested.get_connections().is_empty()` checks in
## EffectHandler/ActionHandler: auto-pick the first valid option, auto-confirm.
##
## Decision methods take only the data needed to decide — state mutation
## (discarding the chosen cards, moving the monster, ...) stays with the
## caller.
##
## Every `prompt`, `title` and option text is a prompt text (PromptText): a
## `STR_` key, with its values packed, never a finished sentence. The screen
## that shows it puts it into its player's language
## (hunterdurbin/godzilla-sim-issue-tracker#403).

## The end phase's hand refill (7.5.4), as `step_reached`'s `step`.
const STEP_END_REFILL := &"end_refill"

## Whether a deck search also offers "don't evolve" beside its skip: not at
## all, for an Evolve, or for an Evolve whose zone can't be played into (the
## search offers nothing to pick; the bot declines it).
enum SearchDecline { NONE, EVOLVE, EVOLVE_BLOCKED }

## The search_cards answer "don't evolve": no search, so no shuffle. A skip
## ({}) is a search that chose no card.
const DECLINED_SEARCH: Dictionary = {"declined": true}


## True for the DECLINED_SEARCH answer, also after its JSON round trip.
static func is_declined_search(answer: Dictionary) -> bool:
	var declined: Variant = answer.get("declined")
	return declined is bool and declined


## Drop any pending decision state at match teardown. Base is stateless.
func teardown() -> void:
	pass


## Whether the engine is waiting for an answer. The base answers at once.
func has_open_decision() -> bool:
	return false


## Choose one of `options` (parallel `prompt` text). Returns the 0-based index.
func choose_option(_player_id: int, options: Array[String], _prompt: String) -> int:
	return 0 if not options.is_empty() else -1


## Pick a card from `matching` (subset of `all_cards`, both display copies).
## Returns the chosen card dict, or {} to skip / when nothing matches, or
## DECLINED_SEARCH when `decline` offers it.
func search_cards(_player_id: int, matching: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, _allow_skip: bool, _decline: SearchDecline = SearchDecline.NONE) -> Dictionary:
	return matching[0] if not matching.is_empty() else {}


## Pick between min_count and max_count cards from `matching`. Returns the
## chosen cards, or [] to skip.
func select_cards(_player_id: int, matching: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, min_count: int, _max_count: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i in range(mini(min_count, matching.size())):
		result.append(matching[i])
	return result


## Choose `count` hand indices to discard. `hand_size` is the current hand
## size (indices must be < hand_size). Default: discard from the back of hand.
func choose_hand_discards(_player_id: int, count: int, hand_size: int) -> Array[int]:
	var indices: Array[int] = []
	for i in range(mini(count, hand_size)):
		indices.append(hand_size - 1 - i)
	return indices


## Choose one of `valid_indices` in the player's hand. Returns the hand index,
## or -1 to skip.
func select_hand_card(_player_id: int, valid_indices: Array[int], _prompt: String, _allow_skip: bool) -> int:
	return valid_indices[0] if not valid_indices.is_empty() else -1


## Choose one of `valid_zones` (0-7) on target_player_id's board. Returns the
## zone index, or -1 to skip. `max_rank` (> 0): only cards of that rank or
## lower will be destroyed by the choice (a hint for the bot's scoring).
func select_zone(_player_id: int, _target_player_id: int, valid_zones: Array[int], _prompt: String, _allow_skip: bool, _max_rank: int = -1) -> int:
	return valid_zones[0] if not valid_zones.is_empty() else -1


## Choose multiple zones (0-7) on target_player_id's board. In exact mode
## (up_to = false) the caller passes count already clamped to the number of
## valid zones and expects exactly that many; in up-to mode (up_to = true) any
## 0..count zones are acceptable and [] declines the effect entirely.
## `constraints` (ZoneSelectConstraints) adds extra rules, e.g. a rank budget.
func select_zones(_player_id: int, _target_player_id: int, valid_zones: Array[int], count: int, _up_to: bool, _prompt: String, constraints: Dictionary = {}) -> Array[int]:
	# Repeat passes: an ordering rule (lowest_first) can unlock zones that an
	# earlier pass skipped.
	var result: Array[int] = []
	var added: bool = true
	while added and result.size() < count:
		added = false
		for z in valid_zones:
			if result.size() >= count:
				break
			if z not in result and ZoneSelectConstraints.can_add(constraints, result, z):
				result.append(z)
				added = true
	return result


## What a choose_opponent answer names
## (hunterdurbin/godzilla-sim-issue-tracker#211 rows 7, 16, 20):
## PLAYER — a player: an effect's SINGLE opponent (EffectModule
## .resolve_opponent) or the counter opponent among a tie (AT-5.4.1);
## TARGET_BOARD — the board the next card of a PICK_ANY target pick comes
## from (AT-6.2.3; DestructionEngine's *_among primitives).
enum OpponentChoice { PLAYER, TARGET_BOARD }


## Choose one opponent (a player id) from `candidates`, the opponent pool of
## an effect `player_id` controls at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 7), or the counter
## opponent among a tie; `kind` says what the answer names. Never asked at
## Head-to-head. Returns the chosen player id.
func choose_opponent(_player_id: int, candidates: Array[int], _prompt: String, _kind: PlayerInput.OpponentChoice) -> int:
	return candidates[0] if not candidates.is_empty() else -1


## Choose one of `valid_indices` strategy zones on target_player_id's board.
func select_strategy(_player_id: int, _target_player_id: int, valid_indices: Array[int], _prompt: String) -> int:
	return valid_indices[0] if not valid_indices.is_empty() else -1


## Reorder `cards` and optionally discard some.
## Returns {"keep": Array[Dictionary] (first = top of deck), "discard": Array[Dictionary]}.
func arrange_deck(_player_id: int, cards: Array[Dictionary], _prompt: String) -> Dictionary:
	return {"keep": cards, "discard": [] as Array[Dictionary]}


## Show `cards` to the player; returns once dismissed.
func acknowledge_reveal(_player_id: int, _cards: Array[Dictionary], _title: String) -> void:
	pass


## Choose a rank-up monster from `monsters` (the full monster deck).
## `valid_indices` are the playable entries. Returns the deck index.
func choose_rankup(_player_id: int, _monsters: Array[Dictionary], valid_indices: Array[int], _prompt: String) -> int:
	return valid_indices[0] if not valid_indices.is_empty() else -1


## Pause at a phase step until the player confirms. `setting` is the
## presentation-layer auto-skip settings key (the engine never interprets it).
func confirm_step(_player_id: int, _prompt: String, _setting: String) -> void:
	pass


## The engine reached phase step `step` (a STEP_* name) of the turn player
## `player_id`, which asks the player nothing: reached every time, even
## when the step then does nothing (a full hand refills no card). Unlike
## `confirm_step`, it never prompts. Base returns at once; an input that
## paces the match (LessonPlayerInput) may wait here; teardown can resume
## it, so the engine re-checks `is_game_over` after it returns.
func step_reached(_player_id: int, _step: StringName) -> void:
	pass

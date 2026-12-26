class_name LessonPlayerInput
extends SignalPlayerInput

## The PlayerInput of a lesson (`NetworkManager.Mode.LESSON`;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 4, 26, 27; ADR 0009).
##
## **Scripted seat.** A seat in `scripted_seats` (GLOSSARY: Scripted seat)
## plays from its script (`set_seat_script`): an ordered list of **game
## actions** (GLOSSARY), one entry each:
##   - a main-phase action, submitted by ScriptedSeatDriver:
##     `{"action": CardEnums.ActionType or its name, "card": "<card id>",
##     "params": {...}}` ("card" names the hand card, resolved to
##     `hand_index` when submitted; "params" are TurnManager.submit_action
##     params, e.g. `zone_index`);
##   - an answer to an engine choice, taken here: `{"choice": "<PlayerInput
##     method>", ...}` with, by method: `"value": <index or zone>`
##     (choose_option, select_zone, select_strategy), `"value": [zones]`
##     (select_zones), `"card": "<id>"` (choose_rankup, search_cards,
##     select_hand_card; `"skip": true` declines where allowed; search_cards
##     also `"decline": true`, "don't evolve", where its `decline` offers
##     it), `"cards":
##     [ids]` (select_cards, choose_hand_discards), `"keep": [ids], "discard":
##     [ids]` (arrange_deck, top first). Numbers may be floats (parsed data).
## The seat's engine choices never emit a request signal (row 27). A choice
## with one possible answer needs no entry: it gets the PlayerInput default.
## Otherwise an engine choice whose next entry does not answer it, or an
## answer the prompt does not offer, is a divergence (`script_diverged`;
## the entry stays) and the default applies. Reveals to the scripted seat
## are acknowledged at once. An answer is never held: it is given inside
## the resolution of another action, which teardown could not resume
## safely; a lesson step that narrates it waits on `scripted_action_taken`.
##
## **Holds.** The engine stops at a named **engine moment** (MOMENTS) while
## a hold is armed for it (`hold`), and goes on when the lesson releases it
## (`release`), whatever the player's auto-confirm settings: a lesson never
## emits `confirmation_requested`; a phase confirmation no hold catches
## passes at once. Moment seats: the turn player for the phase moments, the
## scripted seat for SCRIPTED_ACTION, the winner for GAME_OVER. One engine
## flow means at most one moment is held at a time.
##
## Human-seat prompts emit as in SignalPlayerInput (the board shows them);
## each answer is reported by `choice_answered`.
## Call `bind_match(tm)` once the match is built (MatchFactory.setup /
## setup_from_save). `teardown()` drops every hold: a held engine resumes
## into the torn-down match, where the turn flow stops on is_game_over, so no
## coroutine is left suspended (a suspended one leaks at exit; open decisions
## are resumed by SignalPlayerInput.teardown, #192).

## Before the turn player's counter check (7.4.2; TurnManager "auto_counter_check").
const COUNTER_CHECK := &"counter_check"
## Before the turn player's end-phase advance (7.5.2; "auto_advance").
const END_PHASE_ADVANCE := &"end_phase_advance"
## After the end-phase advance, before the hand refill (7.5.4; TurnManager's
## `step_reached` STEP_END_REFILL): reached even when the hand is full and
## nothing is drawn.
const END_REFILL := &"end_refill"
## Before the start-phase draw (7.2.2; "auto_draw" in the start phase).
const START_DRAW := &"start_draw"
## Before the start-phase strategy discard (7.2.3; "auto_discard_strategies").
const START_DISCARD := &"start_discard"
## Before the start-phase rage reset (7.2.4; "auto_reset_rage").
const START_RESET_RAGE := &"start_reset_rage"
## The game has ended (TurnManager.game_ended). The engine has nothing left
## to run: a hold here only keeps the moment pending until released.
const GAME_OVER := &"game_over"
## Before ScriptedSeatDriver submits the scripted seat's next main-phase
## action, so a hold here keeps the engine right after the previous scripted
## game action.
const SCRIPTED_ACTION := &"scripted_action"
const MOMENTS: Array[StringName] = [
	COUNTER_CHECK, END_PHASE_ADVANCE, END_REFILL, START_DRAW, START_DISCARD,
	START_RESET_RAGE, GAME_OVER, SCRIPTED_ACTION,
]
## A hold or release for a moment of either seat.
const ANY_SEAT := -1

## The engine reached `moment` (of `seat`); `held` when a hold caught it
## (the engine waits for `release`). Emitted for every moment, held or not.
signal moment_reached(moment: StringName, seat: int, held: bool)
## The scripted seat takes script entry `index`, as it starts: a main-phase
## action about to be submitted (ScriptedSeatDriver.action_resolved follows
## once it has resolved), or an answer about to be returned to the engine
## (what it does follows in GameEvents).
signal scripted_action_taken(seat: int, index: int, entry: Dictionary)
## The script no longer matches the game (see the class doc).
signal script_diverged(seat: int, reason: String)
## A seat that is not scripted (the human's) answered an engine choice:
## `entry` is the answer the engine receives, in the script-entry shape of
## the class doc (`{"choice": "<method>", "value" | "card" | "cards" |
## "keep"/"discard" | "skip" | "decline": ...}`, cards by base id), emitted as the
## answer is returned. The lesson step engine passes an action step whose
## game action is this answer (hunterdurbin/godzilla-sim-issue-tracker#158).
signal choice_answered(seat: int, entry: Dictionary)
## A seat that is not scripted is asked engine choice `kind` (a PlayerInput
## method name), as the prompt opens: the engine waits on the player.
signal choice_opened(seat: int, kind: String)
signal _released()

## Seats played by their script (SessionConfig.scripted_seats at bind_match).
var scripted_seats: Array[int] = []
## Read for the hand-card answers and to tell the start-phase draw from the
## end-phase refill. Set by bind_match.
var game_state: GameState

## seat -> Array[Dictionary] script entries.
var _scripts: Dictionary = {}
## seat -> index of the next script entry.
var _cursors: Dictionary = {}
## Armed holds in arming order: {"moment": StringName, "seat": int}.
var _holds: Array[Dictionary] = []
## The moment the engine is held at ({"moment", "seat", "token"}), or {}.
var _held: Dictionary = {}
var _hold_token: int = 0
## The PlayerInput defaults (first valid option) for unscripted choices.
var _defaults := PlayerInput.new()


## Take the scripted seats and game state from a built match, and report
## its end as GAME_OVER. Call after TurnManager.setup / setup_from_save.
func bind_match(tm: TurnManager) -> void:
	game_state = tm.game_state
	if tm.session_config != null:
		scripted_seats = tm.session_config.scripted_seats.duplicate()
	if not tm.game_ended.is_connected(_on_game_ended):
		tm.game_ended.connect(_on_game_ended)


## Script `seat`'s game actions (class doc), from the first entry.
func set_seat_script(seat: int, entries: Array) -> void:
	var typed: Array[Dictionary] = []
	for entry: Variant in entries:
		if entry is Dictionary:
			typed.append(entry)
	_scripts[seat] = typed
	_cursors[seat] = 0
	if seat not in scripted_seats:
		scripted_seats.append(seat)


## Index of `seat`'s next script entry (== its script size once played out).
func script_cursor(seat: int) -> int:
	return int(_cursors.get(seat, 0))


## `seat`'s next script entry, or {} when its script is played out.
func peek_script_entry(seat: int) -> Dictionary:
	var entries: Array[Dictionary] = _scripts.get(seat, [] as Array[Dictionary])
	var at := script_cursor(seat)
	return entries[at] if at < entries.size() else {}


## Consume `seat`'s next script entry (emits scripted_action_taken) and
## return it; {} when played out.
func take_script_entry(seat: int) -> Dictionary:
	var entry := peek_script_entry(seat)
	if entry.is_empty():
		return entry
	var at := script_cursor(seat)
	_cursors[seat] = at + 1
	scripted_action_taken.emit(seat, at, entry)
	return entry


func is_scripted_seat(seat: int) -> bool:
	return seat in scripted_seats


# --- Holds ---

## Arm a hold: the engine stops at the next `moment` of `seat` (ANY_SEAT:
## either seat) until released. One hold catches one occurrence; arm one
## per occurrence to hold.
func hold(moment: StringName, seat: int = ANY_SEAT) -> void:
	if moment not in MOMENTS:
		push_error("[LessonPlayerInput] Unknown moment '%s'" % moment)
		return
	_holds.append({"moment": moment, "seat": seat})


## Let `moment` of `seat` pass: resume the engine if it is held there,
## otherwise disarm the first matching armed hold. False when neither.
func release(moment: StringName, seat: int = ANY_SEAT) -> bool:
	if not _held.is_empty() and _held["moment"] == moment and _seat_matches(seat, int(_held["seat"])):
		_resume()
		return true
	var at := _find_hold(moment, seat)
	if at < 0:
		return false
	_holds.remove_at(at)
	return true


## The moment the engine is held at: {"moment": StringName, "seat": int},
## or {} when it is not held.
func held_moment() -> Dictionary:
	if _held.is_empty():
		return {}
	return {"moment": _held["moment"], "seat": _held["seat"]}


## Report `moment` of `seat` (moment_reached) and wait while a hold catches
## it. Engine side: confirm_step, step_reached, ScriptedSeatDriver before
## each main-phase action, and the game's end call it.
func pass_moment(moment: StringName, seat: int) -> void:
	if _torn_down:
		return
	var at := _find_hold(moment, seat)
	if at < 0:
		moment_reached.emit(moment, seat, false)
		return
	_holds.remove_at(at)
	if not _held.is_empty():
		# One engine flow: a second moment cannot arrive while one is held.
		push_error("[LessonPlayerInput] %s reached while held at %s; not held" % [moment, _held["moment"]])
		moment_reached.emit(moment, seat, false)
		return
	_hold_token += 1
	var token := _hold_token
	_held = {"moment": moment, "seat": seat, "token": token}
	moment_reached.emit(moment, seat, true)
	while not _torn_down and not _held.is_empty() and int(_held["token"]) == token:
		await _released


## Drop every hold, armed or holding, and the scripts. A held engine
## resumes and the turn flow stops on is_game_over (TurnManager.teardown sets
## it first): a coroutine left suspended on `_released` would leak at exit.
func teardown() -> void:
	super()
	_holds.clear()
	_scripts.clear()
	_cursors.clear()
	game_state = null
	if not _held.is_empty():
		_resume()


# --- Decision methods ---

func choose_option(player_id: int, options: Array[String], prompt: String) -> int:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "choose_option")
		var option: int = await super(player_id, options, prompt)
		_report_answer(player_id, {"choice": "choose_option", "value": option})
		return option
	var entry: Dictionary = _scripted_answer(player_id, "choose_option", options.size())
	var picked := _int_answer(entry.get("value"))
	if picked >= 0 and picked < options.size():
		return picked
	_diverge_on_bad_answer(player_id, entry, "choose_option")
	return _defaults.choose_option(player_id, options, prompt)


func search_cards(player_id: int, matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool, decline: SearchDecline = SearchDecline.NONE) -> Dictionary:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "search_cards")
		var found: Dictionary = await super(player_id, matching, all_cards, prompt, allow_skip, decline)
		_report_answer(player_id, search_answer_entry(found))
		return found
	var entry: Dictionary = _scripted_answer(player_id, "search_cards",
			matching.size() + int(allow_skip) + int(decline != SearchDecline.NONE))
	if entry.get("decline", false) == true and decline != SearchDecline.NONE:
		return PlayerInput.DECLINED_SEARCH
	if entry.has("card"):
		var found := _cards_by_id(matching, [entry["card"]])
		if found.size() == 1:
			return found[0]
	elif entry.get("skip", false) == true and allow_skip:
		return {}
	_diverge_on_bad_answer(player_id, entry, "search_cards")
	return _defaults.search_cards(player_id, matching, all_cards, prompt, allow_skip, decline)


## A search_cards answer in the script-entry shape.
static func search_answer_entry(found: Dictionary) -> Dictionary:
	if PlayerInput.is_declined_search(found):
		return {"choice": "search_cards", "decline": true}
	if found.is_empty():
		return {"choice": "search_cards", "skip": true}
	return {"choice": "search_cards", "card": CardUtils.base_id(found)}


func select_cards(player_id: int, matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> Array[Dictionary]:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "select_cards")
		var selected: Array[Dictionary] = await super(player_id, matching, all_cards, prompt, min_count, max_count)
		_report_answer(player_id, {"choice": "select_cards", "cards": _base_ids(selected)})
		return selected
	var entry: Dictionary = _scripted_answer(player_id, "select_cards", matching.size() if matching.size() > min_count else 1)
	var ids: Variant = entry.get("cards")
	if ids is Array:
		var found := _cards_by_id(matching, ids)
		if found.size() == ids.size() and found.size() >= min_count and found.size() <= max_count:
			return found
	_diverge_on_bad_answer(player_id, entry, "select_cards")
	return _defaults.select_cards(player_id, matching, all_cards, prompt, min_count, max_count)


func choose_hand_discards(player_id: int, count: int, hand_size: int) -> Array[int]:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "choose_hand_discards")
		var discards: Array[int] = await super(player_id, count, hand_size)
		_report_answer(player_id, {"choice": "choose_hand_discards", "cards": _hand_base_ids(player_id, discards)})
		return discards
	var entry: Dictionary = _scripted_answer(player_id, "choose_hand_discards", hand_size if hand_size > count else 1)
	var ids: Variant = entry.get("cards")
	if ids is Array:
		var picked := hand_indices_by_id(player_id, ids)
		if picked.size() == count and picked.size() == ids.size():
			return picked
	_diverge_on_bad_answer(player_id, entry, "choose_hand_discards")
	return _defaults.choose_hand_discards(player_id, count, hand_size)


func select_hand_card(player_id: int, valid_indices: Array[int], prompt: String, allow_skip: bool) -> int:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "select_hand_card")
		var picked: int = await super(player_id, valid_indices, prompt, allow_skip)
		var ids := _hand_base_ids(player_id, [picked] as Array[int])
		_report_answer(player_id, {"choice": "select_hand_card", "skip": true} if ids.is_empty()
				else {"choice": "select_hand_card", "card": ids[0]})
		return picked
	var entry: Dictionary = _scripted_answer(player_id, "select_hand_card", valid_indices.size() + int(allow_skip))
	if entry.has("card"):
		var picked := hand_indices_by_id(player_id, [entry["card"]], valid_indices)
		if picked.size() == 1:
			return picked[0]
	elif entry.get("skip", false) == true and allow_skip:
		return -1
	_diverge_on_bad_answer(player_id, entry, "select_hand_card")
	return _defaults.select_hand_card(player_id, valid_indices, prompt, allow_skip)


func select_zone(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, max_rank: int = -1) -> int:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "select_zone")
		var zone: int = await super(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank)
		_report_answer(player_id, {"choice": "select_zone", "value": zone})
		return zone
	var entry: Dictionary = _scripted_answer(player_id, "select_zone", valid_zones.size() + int(allow_skip))
	var picked := _int_answer(entry.get("value"))
	if picked in valid_zones or (picked == -1 and allow_skip):
		return picked
	_diverge_on_bad_answer(player_id, entry, "select_zone")
	return _defaults.select_zone(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank)


func select_zones(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, constraints: Dictionary = {}) -> Array[int]:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "select_zones")
		var zones: Array[int] = await super(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints)
		_report_answer(player_id, {"choice": "select_zones", "value": zones.duplicate()})
		return zones
	var entry: Dictionary = _scripted_answer(player_id, "select_zones", valid_zones.size() if up_to or valid_zones.size() > count else 1)
	var raw: Variant = entry.get("value")
	if raw is Array:
		var picked: Array[int] = []
		for v: Variant in raw:
			var zone := _int_answer(v)
			if zone in valid_zones and zone not in picked:
				picked.append(zone)
		var size_ok := picked.size() <= count if up_to else picked.size() == count
		if size_ok and picked.size() == raw.size():
			return picked
	_diverge_on_bad_answer(player_id, entry, "select_zones")
	return _defaults.select_zones(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints)


func select_strategy(player_id: int, target_player_id: int, valid_indices: Array[int], prompt: String) -> int:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "select_strategy")
		var slot: int = await super(player_id, target_player_id, valid_indices, prompt)
		_report_answer(player_id, {"choice": "select_strategy", "value": slot})
		return slot
	var entry: Dictionary = _scripted_answer(player_id, "select_strategy", valid_indices.size())
	var picked := _int_answer(entry.get("value"))
	if picked in valid_indices:
		return picked
	_diverge_on_bad_answer(player_id, entry, "select_strategy")
	return _defaults.select_strategy(player_id, target_player_id, valid_indices, prompt)


func arrange_deck(player_id: int, cards: Array[Dictionary], prompt: String) -> Dictionary:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "arrange_deck")
		var arranged: Dictionary = await super(player_id, cards, prompt)
		_report_answer(player_id, {"choice": "arrange_deck",
				"keep": _base_ids(arranged.get("keep", [])), "discard": _base_ids(arranged.get("discard", []))})
		return arranged
	var entry: Dictionary = _scripted_answer(player_id, "arrange_deck", cards.size())
	var keep_ids: Variant = entry.get("keep")
	var discard_ids: Variant = entry.get("discard", [])
	if keep_ids is Array and discard_ids is Array:
		# Every card placed exactly once: kept (top first) or discarded.
		var placed := _cards_by_id(cards, keep_ids + discard_ids)
		if placed.size() == cards.size() and keep_ids.size() + discard_ids.size() == cards.size():
			var keep: Array[Dictionary] = placed.slice(0, keep_ids.size())
			var discard: Array[Dictionary] = placed.slice(keep_ids.size())
			return {"keep": keep, "discard": discard}
	_diverge_on_bad_answer(player_id, entry, "arrange_deck")
	return _defaults.arrange_deck(player_id, cards, prompt)


func acknowledge_reveal(player_id: int, cards: Array[Dictionary], title: String) -> void:
	if is_scripted_seat(player_id):
		return
	await super(player_id, cards, title)


func choose_rankup(player_id: int, monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> int:
	if not is_scripted_seat(player_id):
		_report_opened(player_id, "choose_rankup")
		var rank_up: int = await super(player_id, monsters, valid_indices, prompt)
		_report_answer(player_id, {"choice": "choose_rankup", "card": CardUtils.base_id(monsters[rank_up])}
				if rank_up >= 0 and rank_up < monsters.size() else {"choice": "choose_rankup", "skip": true})
		return rank_up
	var entry: Dictionary = _scripted_answer(player_id, "choose_rankup", valid_indices.size())
	if entry.has("card"):
		var found := _indices_by_id(monsters, [entry["card"]], valid_indices)
		if found.size() == 1:
			return found[0]
	_diverge_on_bad_answer(player_id, entry, "choose_rankup")
	return _defaults.choose_rankup(player_id, monsters, valid_indices, prompt)


## Phase confirmations never ask the player in a lesson: one at a named
## moment waits while a hold catches it; every other one passes.
func confirm_step(player_id: int, _prompt: String, setting: String) -> void:
	var moment := _moment_for_confirmation(setting)
	if moment != &"":
		await pass_moment(moment, player_id)


## A phase step that asks nothing: END_REFILL waits here while a hold
## catches it.
func step_reached(player_id: int, step: StringName) -> void:
	if step == PlayerInput.STEP_END_REFILL:
		await pass_moment(END_REFILL, player_id)


## One hand index of `seat` per id (by base id, each index once; only
## `allowed` indices when given). Ids not in the hand are left out.
func hand_indices_by_id(seat: int, ids: Array, allowed: Array[int] = []) -> Array[int]:
	if game_state == null:
		return [] as Array[int]
	return _indices_by_id(game_state.players[seat].hand, ids, allowed)


## Report that `seat`'s script no longer matches the game (script_diverged).
func diverge(seat: int, reason: String) -> void:
	if _torn_down:
		return # an abandoned lesson: nothing it still asks counts
	push_warning("[LessonPlayerInput] Seat %d: %s" % [seat, reason])
	script_diverged.emit(seat, reason)


# --- Internals ---

## The next script entry if it answers `kind` (consumed); {} otherwise. An
## entry for another choice stays and is a divergence; so is no entry when
## the prompt offers more than one answer (`answers`). Never held: the
## answer is given inside another action's resolution, which teardown could
## not resume safely.
func _scripted_answer(seat: int, kind: String, answers: int) -> Dictionary:
	if _torn_down:
		return {} # torn down: the default applies, no entry is used up
	var next := peek_script_entry(seat)
	if not next.has("choice"):
		if answers > 1:
			diverge(seat, "engine asked %s (%d answers), script entry %d is not an answer" % [kind, answers, script_cursor(seat)])
		return {}
	if str(next["choice"]) != kind:
		diverge(seat, "engine asked %s, script entry %d answers %s" % [kind, script_cursor(seat), next["choice"]])
		return {}
	return take_script_entry(seat)


func _report_opened(seat: int, kind: String) -> void:
	if not _torn_down:
		choice_opened.emit(seat, kind)


func _report_answer(seat: int, entry: Dictionary) -> void:
	if not _torn_down:
		choice_answered.emit(seat, entry)


func _base_ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for card: Variant in cards:
		if card is Dictionary:
			out.append(CardUtils.base_id(card))
	return out


func _hand_base_ids(seat: int, indices: Array[int]) -> Array[String]:
	var out: Array[String] = []
	if game_state == null:
		return out
	var hand: Array[Dictionary] = game_state.players[seat].hand
	for i in indices:
		if i >= 0 and i < hand.size():
			out.append(CardUtils.base_id(hand[i]))
	return out


func _diverge_on_bad_answer(seat: int, entry: Dictionary, kind: String) -> void:
	if not entry.is_empty():
		diverge(seat, "script answer %s to %s is not on offer" % [str(entry), kind])


func _cards_by_id(pool: Array[Dictionary], ids: Array) -> Array[Dictionary]:
	## One card of `pool` per id, by base id, each card used once.
	var out: Array[Dictionary] = []
	for i in _indices_by_id(pool, ids):
		out.append(pool[i])
	return out


func _indices_by_id(pool: Array[Dictionary], ids: Array, allowed: Array[int] = []) -> Array[int]:
	## One index of `pool` per id, by base id, each index used once; only
	## `allowed` indices when given. Ids not found are left out.
	var out: Array[int] = []
	for id: Variant in ids:
		for i in range(pool.size()):
			if i not in out and (allowed.is_empty() or i in allowed) and CardUtils.base_id(pool[i]) == str(id):
				out.append(i)
				break
	return out


func _int_answer(value: Variant) -> int:
	## A script number as an int (data files may give floats); -2 (never a
	## valid answer) when it is not a number.
	if value is int or value is float:
		return int(value)
	return -2


func _moment_for_confirmation(setting: String) -> StringName:
	match setting:
		"auto_counter_check":
			return COUNTER_CHECK
		"auto_advance":
			return END_PHASE_ADVANCE
		"auto_discard_strategies":
			return START_DISCARD
		"auto_reset_rage":
			return START_RESET_RAGE
		"auto_draw":
			# The end phase's refill draws too (7.5.4): its moment is
			# END_REFILL (step_reached, reached even when nothing is drawn),
			# so only the start-phase draw is one here.
			if game_state != null and game_state.current_phase == CardEnums.GamePhase.START:
				return START_DRAW
	return &""


func _on_game_ended(winner_id: int, _reason_key: String) -> void:
	pass_moment(GAME_OVER, winner_id)


func _find_hold(moment: StringName, seat: int) -> int:
	for i in range(_holds.size()):
		if _holds[i]["moment"] == moment and _seat_matches(int(_holds[i]["seat"]), seat):
			return i
	return -1


func _seat_matches(wanted: int, seat: int) -> bool:
	return wanted == ANY_SEAT or seat == ANY_SEAT or wanted == seat


func _resume() -> void:
	_held = {}
	_released.emit()

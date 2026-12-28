class_name EffectHandler
extends RefCounted

## The card-script interface: the primitives per-card effect scripts
## (scripts/effects/<set>/) call through `ctx.effect_handler` — every public
## method here has a card-script caller (scripts/tools/
## check_effect_handler_card_api.py). The engine itself lives in the modules
## below, wired once in `setup` with direct references to each other; core,
## UI, bot and test code call those modules (`queries`, `dispatcher`,
## `check_timing`, `destruction`, `mover`, `monster_mover`, `enter_zone`,
## `leave_zone`, `rage_mover`, `value_change`, `lasting_modifier`,
## `change_finish`, `registry`), never a facade delegate.
##
## Player decisions (deck search, zone targets, choices, ...) go through the
## injected PlayerInput — SignalPlayerInput in live play (request signals +
## resolve callbacks for UI/RPC/bot), ScriptedPlayerInput or the PlayerInput
## defaults in tests/headless runs.

## Emitted to highlight/unhighlight a zone card during effect resolution.
signal effect_zone_highlighted(player_id: int, zone_index: int)
signal effect_zone_unhighlighted(player_id: int, zone_index: int)

## Emitted to highlight/unhighlight the source card while awaiting a player decision.
signal effect_card_highlighted(player_id: int, card_id: String)
signal effect_card_unhighlighted(player_id: int, card_id: String)

## Emitted to send a message to the game log (by the modules, via
## `h.log_message.emit(...)`).
@warning_ignore("unused_signal")
signal log_message(token: Dictionary)
# Emitted by the modules via `h.card_evolved.emit(...)`, not from this class.
@warning_ignore("unused_signal")
signal card_evolved(player_id: int, card: Dictionary, zone_index: int)
@warning_ignore("unused_signal")
signal card_destroyed(player_id: int, zone_index: int)

var game_state: GameState
var action_handler  # ActionHandler reference (set by TurnManager)
var input: PlayerInput
var events: GameEvents = null  # Notification bus (wired by MatchFactory; null in bare tests)
var registry := EffectRegistry.new()
var check_timing: CheckTiming
var dispatcher: TriggerDispatcher
var destruction: DestructionEngine
var mover: CardMover
var monster_mover: MonsterMover
var enter_zone: EnterZone
var leave_zone: LeaveZone
var rage_mover: RageMover
var value_change: ValueChange
var lasting_modifier: LastingModifier
var queries: EffectQueries
## The Total breakdown (Shares of each seat's CP / threat total).
var totals: TotalBreakdown
## The one finish of every zone-changing operation (ADR 0013).
var change_finish: ChangeFinish
## The game log's cause scope (ADR 0007): stamps every log_message token
## with its entry id and cause. Connected to log_message in _init, before
## any other listener, so they all see the stamped token.
var log_scope := CauseScope.new()
## The game log's card places (LogPlaces, hunterdurbin/godzilla-sim-issue-tracker#131): the cause
## scope has it stamp each new token.
var log_places := LogPlaces.new()

## Base card ids parallel to the most recent select_choice options ("" for
## options without a card). The choice UI reads this to show an artwork
## thumbnail on each button; cleared when the choice resolves.
var choice_card_ids: Array[String] = []

## Structured source locations parallel to the most recent select_choice
## options (see CheckTiming.card_location_ref). The choice UI reads this
## to highlight the source card on the board while an option is hovered.
## Empty for generic effect choices; cleared when the choice resolves.
var choice_source_refs: Array[Dictionary] = []

## Base ids of the cards the most recent select_choice prompt names, for the
## UI to show their names in its language (CardNames); cleared when the
## choice resolves.
var choice_named_ids: Array[String] = []

## What each of the most recent select_choice options does, parallel to
## them, for the bot (BotScoring reads this, never the option texts). Empty when the caller declares nothing; cleared when the
## choice resolves. Keys: CHOICE_FACT_KEYS.
var choice_option_facts: Array[Dictionary] = []

## The keys an option's facts may hold. Each is something the bot values; an
## option with none of them is {}.
const CHOICE_FACT_KEYS: Array[StringName] = [
	&"destroys", # int: how many of the opponent's battle cards
	&"destroys_all", # true: every battle card in reach
	&"max_rank", # int: only battle cards of this rank or lower
	&"in_zone", # int: the battle card in this zone (0-based)
	&"destroys_strategies", # int: how many of the opponent's strategy cards
	&"destroys_self", # true: this card
	&"opponent_discards_to", # int: the hand size the opponent is left with
	&"mills_own_deck", # int: how many cards
	&"gains_rage", # int
	&"reduces_opponent_rage", # int
	&"returns_monster", # true: a monster card from the discard pile
	&"any_rank", # true: that monster card may have any rank
	&"evolves_zone", # int: the own zone (0-based) that evolves next
	&"count", # int: "up to X", how many
	&"searches_deck", # bool: the own deck; false when nothing found could be played
]

## The PICK_ANY target pick asking for its board now (TargetBoardPick;
## DestructionEngine._pick_zone_refs), null otherwise. Presentation only: the
## board prompt reads it (hunterdurbin/godzilla-sim-issue-tracker#232).
var target_board_pick: TargetBoardPick = null

## Base id of the card being placed by the most recent select_zone_target
## ("" when the prompt is zone-only, e.g. destroy). The zone-target UI reads
## this to show a preview of the card; cleared when the target resolves.
var zone_target_card_id: String = ""



func _init() -> void:
	log_scope.emit_entry = log_message.emit
	log_message.connect(log_scope.on_entry)


func setup(p_game_state: GameState, p_input: PlayerInput = null) -> void:
	game_state = p_game_state
	input = p_input if p_input else PlayerInput.new()
	check_timing = CheckTiming.new()
	dispatcher = TriggerDispatcher.new()
	destruction = DestructionEngine.new()
	mover = CardMover.new()
	monster_mover = MonsterMover.new()
	enter_zone = EnterZone.new()
	leave_zone = LeaveZone.new()
	rage_mover = RageMover.new()
	value_change = ValueChange.new()
	lasting_modifier = LastingModifier.new()
	queries = EffectQueries.new()
	totals = TotalBreakdown.new()
	change_finish = ChangeFinish.new()
	log_places.setup(game_state)
	log_scope.stamp_places = log_places.stamp
	check_timing.game_state = game_state
	check_timing.destruction = destruction
	check_timing.leave_zone = leave_zone
	check_timing.h = self
	for m: EffectModule in [dispatcher, destruction, mover, monster_mover, enter_zone, leave_zone, rage_mover, value_change, lasting_modifier, queries, totals, change_finish]:
		m.wire(self)
	mover.watch_players()


func teardown() -> void:
	## Break the internal RefCounted reference cycles (module <-> module,
	## module.h -> self, action_handler <-> self) so the match component graph
	## can be freed once the owner drops its reference. Idempotent.
	for m: EffectModule in [dispatcher, destruction, mover, monster_mover, enter_zone, leave_zone, rage_mover, value_change, lasting_modifier, queries, totals, change_finish]:
		if m:
			m.unwire()
	if check_timing:
		check_timing.teardown()
	log_scope.teardown()
	log_places.teardown()
	check_timing = null
	dispatcher = null
	destruction = null
	mover = null
	monster_mover = null
	enter_zone = null
	leave_zone = null
	rage_mover = null
	value_change = null
	lasting_modifier = null
	queries = null
	totals = null
	change_finish = null
	action_handler = null
	events = null
	input = null
	game_state = null



# --- Effect loading (delegates to EffectRegistry) ---

func get_effect(card_data: Dictionary) -> CardEffect:
	return registry.get_effect(card_data)



# --- Active effect highlighting while a prompt waits on a decision ---
# CheckTiming owns which ability is resolving (check_timing.active_*).

func _highlight_active_effect() -> void:
	var pid: int = check_timing.active_player_id
	if pid >= 0:
		var card_id: String = check_timing.active_card.get("id", "")
		if not card_id.is_empty():
			effect_card_highlighted.emit(pid, card_id)



func _unhighlight_active_effect() -> void:
	var pid: int = check_timing.active_player_id
	if pid >= 0:
		var card_id: String = check_timing.active_card.get("id", "")
		if not card_id.is_empty():
			effect_card_unhighlighted.emit(pid, card_id)



func reduce_rage(player_id: int, amount: int) -> int:
	## Reduce a player's Rage by up to `amount`. The reducing effect is the
	## effect controller's (the card code running now, docs/adr/0008) —
	## prevention effects such as EBP03-004 judge it. Returns the amount
	## reduced. RageMover.decrease.
	return rage_mover.decrease(player_id, amount)



func set_rage_to_zero(player_id: int) -> int:
	## "Set <player>'s <Rage> to 0" — rule 5.19.3: 'To "set" the value of a
	## piece of information "to 0" means to "increase or decrease the value of
	## that information by the difference required for the value of that
	## information at the point in time this effect was first applied to
	## become 0".' A decrease by the Rage at this point, so a Rage floor
	## (EBP05-005) stops it and prevention (EBP03-004) judges the effect
	## controller. Never prompts. Returns the amount reduced.
	## RageMover.set_to_zero.
	return rage_mover.set_to_zero(player_id)



func reduce_rage_by_half(player_id: int) -> int:
	## "Halve <player>'s <Rage>, rounding up" — rule 5.19.2: 'To "reduce" the
	## value of a piece of information "by half" means to "decrease the value
	## of that information by half of the value of that information at the
	## point in time this effect was first applied". Any fractions are rounded
	## down.' (8 → 4, 3 → 2: the Rage left is rounded up.) Per 5.19.2.1 a
	## Rage floor (EBP05-005) stops the decrease there, and prevention
	## (EBP03-004) judges the effect controller. Never prompts. Returns the
	## amount reduced. RageMover.reduce_by_half.
	return rage_mover.reduce_by_half(player_id)



func gain_rage(player_id: int, amount: int, source_card_id: String = "") -> int:
	## Increase a player's Rage by `amount`; `source_card_id` attributes it in
	## the log. Returns the amount gained. RageMover.increase.
	return rage_mover.increase(player_id, amount, RageMover.Cause.EFFECT, source_card_id)



func select_zone_target(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool = false, card_id: String = "", max_rank: int = -1) -> int:
	## Ask a player to choose one of the valid zones on the target player's board.
	## If allow_skip is true, the player can decline (returns -1).
	## `card_id` (optional) gives the base id of the card being placed so the
	## UI can show a preview of it next to the prompt.
	## `max_rank` (> 0) tells the chooser only cards of that rank or lower
	## will be destroyed (destroy_zone_and_adjacent) — the bot scores by it.
	## Returns the chosen zone index, or -1 if no valid zones or skipped.
	if valid_zones.is_empty():
		return -1

	zone_target_card_id = card_id
	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var zone_index: int = await input.select_zone(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank)
	_unhighlight_active_effect()
	if allow_skip and zone_index < 0:
		log_scope.note_declined()
	zone_target_card_id = ""
	return zone_index



func select_zones_target(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, prompt: String, up_to: bool = false, constraints: Dictionary = {}) -> Array[int]:
	## Ask a player to choose multiple zones on the target player's board.
	## Exact mode (up_to = false): the player must pick exactly `count` zones —
	## callers pass count already clamped to valid_zones.size().
	## Up-to mode (up_to = true): the player may pick any 0..count zones and an
	## empty result declines the effect.
	## `constraints` (ZoneSelectConstraints) adds extra rules, e.g. a rank
	## budget — the UI, bot, and MP host all enforce it.
	if valid_zones.is_empty() or count <= 0:
		return []

	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var zones: Array[int] = await input.select_zones(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints)
	_unhighlight_active_effect()
	if up_to and zones.is_empty():
		log_scope.note_declined()
	return zones



func select_strategy_target(player_id: int, target_player_id: int, valid_indices: Array[int], prompt: String) -> int:
	## Ask a player to choose one of the valid strategy zones on the target player's board.
	## Always prompts when at least one valid index exists so the player can see
	## which strategy is being targeted (no silent auto-pick on size==1).
	## Returns the chosen strategy index, or -1 if no valid indices.
	if valid_indices.is_empty():
		return -1

	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var strategy_index: int = await input.select_strategy(player_id, target_player_id, valid_indices, prompt)
	_unhighlight_active_effect()
	return strategy_index



func select_choice(player_id: int, options: Array[String], prompt: String, card_ids: Array[String] = [],
		decline_index: int = -1, facts: Array[Dictionary] = [], named_ids: Array[String] = []) -> int:
	## Present multiple text options to the player and let them choose one.
	## `options` and `prompt` are prompt texts (PromptText), as in every prompt
	## the engine opens.
	## Returns the chosen index (0-based), or 0 as fallback if no UI connected.
	## `card_ids` (optional) gives the base card id behind each option so the
	## UI can show the card's art next to the text.
	## A "may" is declined (CauseScope.note_declined: the ability resolution
	## entry reads "declined") when the player picks the No / Skip button, or
	## `decline_index` — the option a caller with its own labels marks as the
	## refusal ("Skip (this card will be Destroyed)", EBP04-055).
	## `facts` (optional) says what each option does (CHOICE_FACT_KEYS,
	## choice_option_facts): the bot chooses by it, and values an option
	## without facts at 0. Pass one entry per option, {} for one that does
	## nothing the keys name.
	## `named_ids` (optional) gives the base id of each card `prompt` names
	## by its raw `name` (choice_named_ids).
	if options.is_empty():
		return -1

	_check_choice_facts(options, facts)
	choice_card_ids = card_ids
	choice_option_facts = facts
	choice_named_ids = named_ids
	_highlight_active_effect()
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var index: int = await input.choose_option(player_id, options, prompt)
	_unhighlight_active_effect()
	choice_card_ids = []
	choice_source_refs = []
	choice_option_facts = []
	choice_named_ids = []
	# A "may" asked as Yes / No (or Skip) and refused.
	if index >= 0 and index < options.size() and (index == decline_index
			or options[index] in ["STR_EFF_BTN_NO", "STR_EFF_BTN_SKIP"]):
		log_scope.note_declined()
	return index



func _check_choice_facts(options: Array[String], facts: Array[Dictionary]) -> void:
	if facts.is_empty():
		return
	if facts.size() != options.size():
		push_error("select_choice: %d facts for %d options" % [facts.size(), options.size()])
	for option_facts in facts:
		for key: Variant in option_facts:
			if StringName(str(key)) not in CHOICE_FACT_KEYS:
				push_error("select_choice: unknown fact '%s'" % key)



func choose_up_to_count(player_id: int, max_count: int, option_key: String, prompt: String) -> int:
	## "Up to X": ask the player how many, 0..max_count. Rule 1.3.6: "If a
	## number is specified for the upper limit in a form such as 'up to X',
	## unless a number is specified for the lower limit, you can choose 0."
	## One select_choice prompt (UI / RPC / bot / scripted alike); its options
	## are the `STR_` key `option_key` with its %d = n,
	## listed highest first ("N" … "0") so a first-pick
	## answer (the PlayerInput default) takes the maximum, as the bot does
	## (each option's fact is its count). Prompts only when
	## max_count >= 1; like select_choice it emits effect_card_highlighted /
	## effect_card_unhighlighted around the prompt. Mutates nothing, fires no
	## trigger. Returns the chosen count: 0 when max_count <= 0, max_count
	## for an out-of-range answer (the first-pick convention).
	if max_count <= 0:
		return 0
	var options: Array[String] = []
	var facts: Array[Dictionary] = []
	for n in range(max_count, -1, -1):
		options.append(PromptText.of(option_key, [n]))
		facts.append({"count": n})
	var index: int = await select_choice(player_id, options, prompt, [], -1, facts)
	if index < 0 or index >= options.size():
		return max_count
	if index == max_count:
		log_scope.note_declined() # "up to": 0 chosen
	return max_count - index



func reveal_cards(player_id: int, cards: Array[Dictionary], title: String) -> void:
	## Show a set of cards to the player and wait for them to dismiss the overlay.
	## The cards are revealed (reveal): the line that moves them on names them.
	if cards.is_empty():
		return
	mover.reveal(cards)
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	await input.acknowledge_reveal(player_id, cards, title)



func highlight_zone_card(player_id: int, zone_index: int) -> void:
	## Highlight a zone's card to show its effect is being resolved.
	effect_zone_highlighted.emit(player_id, zone_index)



func unhighlight_zone_card(player_id: int, zone_index: int) -> void:
	## Remove highlight from a zone's card after effect resolution.
	effect_zone_unhighlighted.emit(player_id, zone_index)



func force_counter(target_player_id: int, counterer_id: int = -1) -> void:
	## Force a successful counter against target_player_id's monster ("counter
	## …"). The target's monster retreats and ranks up; at Head-to-head its
	## opponent wins when it cannot. At an All Together table it only retreats
	## then, and `counterer_id` — the effect controller, or the player the
	## card says counters — scores the counter points; -1 or the target
	## itself scores none (CounterResolver.force_counter;
	## hunterdurbin/godzilla-sim-issue-tracker#211 rows 11, 17).
	if action_handler:
		await action_handler.force_counter(game_state, target_player_id, counterer_id)


func win_game(player_id: int, reason_key: String) -> void:
	## "you win the game" (1.2.4): `player_id` wins while the effect
	## resolves, with no check timing, and the game ends (GameState.game_over;
	## `reason_key` is the end screen's and log's reason). The first win
	## ends the match: nothing after it counts
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 18).
	game_state.game_over.emit(player_id, reason_key)


func lose_game(player_id: int, reason_key: String) -> void:
	## "you lose the game" (1.2.4): the game ends while the effect resolves,
	## won by the player RulesEngine.winner_when_player_loses names — the
	## opponent at Head-to-head, the turn player at an All Together table,
	## where nobody is eliminated (hunterdurbin/godzilla-sim-issue-tracker#211
	## row 18).
	win_game(RulesEngine.winner_when_player_loses(game_state, player_id), reason_key)


func reach_then() -> void:
	## Card text "Then," (5.20.1.1): the effect has reached "Then,", so the
	## rule actions are performed once, here, before the rest of the effect —
	## the crush (11.3) and illegal cards (11.4), repeated until none remain
	## as in a check timing's rule-action step (10.4.3.1). Abilities they
	## trigger enter standby and wait for the check timing after the effect
	## (10.4.3.2); nothing in standby resolves here. Synchronous; never
	## prompts. Signals: GameEvents.battle_card_crushed for a crush.
	check_timing.perform_rule_actions()


# --- Delegates to the engine modules (card-script primitives) ---

func trigger_all_monster_enter_abilities(player_id: int) -> void:
	dispatcher.trigger_all_monster_enter_abilities(player_id)


func destroy_zone_target(player_id: int, target: PlayerState, filter: Callable, prompt: String) -> Dictionary:
	return await destruction.destroy_zone_target(player_id, target, filter, prompt)


func destroy_zone_targets(player_id: int, target: PlayerState, filter: Callable, count: int, prompt: String, up_to: bool = false) -> Array[Dictionary]:
	return await destruction.destroy_zone_targets(player_id, target, filter, count, prompt, up_to)


func destroy_zone_target_among(player_id: int, targets: Array[PlayerState], filter: Callable, prompt: String) -> Dictionary:
	return await destruction.destroy_zone_target_among(player_id, targets, filter, prompt)


func destroy_zone_targets_among(player_id: int, targets: Array[PlayerState], filter: Callable, count: int, prompt: String, up_to: bool = false) -> Array[Dictionary]:
	return await destruction.destroy_zone_targets_among(player_id, targets, filter, count, prompt, up_to)


func destroy_zones_within_rank_budget(player_id: int, target: PlayerState, budget: int, prompt_key: String = "STR_EFF_DESTROY_RANK_BUDGET_FMT", filter: Callable = Callable()) -> Array[Dictionary]:
	return await destruction.destroy_zones_within_rank_budget(player_id, target, budget, prompt_key, filter)


func destroy_chosen_zone(player_id: int, target: PlayerState, valid_zones: Array[int], prompt: String) -> Dictionary:
	return await destruction.destroy_chosen_zone(player_id, target, valid_zones, prompt)


func destroy_zones(target: PlayerState, zone_indices: Array[int]) -> Array[Dictionary]:
	return await destruction.destroy_zones(target, zone_indices)


func destroy_zones_reporting_destroyed(target: PlayerState, zone_indices: Array[int]) -> Array[Dictionary]:
	return await destruction.destroy_zones_reporting_destroyed(target, zone_indices)


func destroy_zone_and_adjacent(player_id: int, target: PlayerState, valid_zones: Array[int], prompt: String, whose: CardEnums.Whose, max_rank: int = -1) -> Array[Dictionary]:
	return await destruction.destroy_zone_and_adjacent(player_id, target, valid_zones, prompt, whose, max_rank)


func destroy_strategy_zone(player: PlayerState, zone_index: int) -> Dictionary:
	return await destruction.destroy_strategy_zone(player, zone_index)


func discard_strategy_from_zone(player_id: int, zone_index: int, bypass_protection: bool = false) -> Dictionary:
	return await destruction.discard_strategy_from_zone(player_id, zone_index, bypass_protection)


func draw_cards(player_id: int, count: int) -> Array[Dictionary]:
	## "Draw N cards" by the effect now resolving (reshuffles an empty deck).
	## The opponent's on_opponent_draw watchers enter standby, naming the
	## active effect's card. Never prompts. Returns the cards drawn.
	## CardMover.draw_cards.
	return mover.draw_cards(player_id, count)


func shuffle_hand_into_deck(player_id: int) -> int:
	## "<Player> returns all cards in their hand to their deck and shuffles
	## it": the whole hand goes into the main deck, which is shuffled (even
	## with an empty hand). Not a discard — no discard watchers. Logs one line
	## naming the count (the hand is private). Never prompts. Returns the
	## number of cards returned. CardMover.shuffle_hand_into_deck.
	return mover.shuffle_hand_into_deck(player_id)


func discard_hand_to(player_id: int, target_count: int) -> Array[Dictionary]:
	return await mover.discard_hand_to(player_id, target_count)


func search_deck(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:
	return await mover.search_deck(player_id, filter, prompt, allow_skip)


func may_search_deck(player_id: int, filter: Callable, prompt: String) -> Dictionary:
	return await mover.may_search_deck(player_id, filter, prompt)


func reveal(cards: Array[Dictionary]) -> void:
	## "Reveal it / them" (5.10.1), e.g. "search your deck for X, reveal it,
	## add it to your hand": the cards are public for the rest of the effect,
	## so the log names them where they go next instead of counting them
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 16). Shows no
	## overlay (that is reveal_cards).
	mover.reveal(cards)


func arrange_deck_top(player_id: int, count: int, prompt: String) -> Dictionary:
	return await mover.arrange_deck_top(player_id, count, prompt)


func take_deck_top(player_id: int, count: int) -> Array[Dictionary]:
	return mover.take_deck_top(player_id, count)


func reveal_deck_top_add_to_hand(player_id: int, count: int, filter: Callable, prompt: String) -> Dictionary:
	return await mover.reveal_deck_top_add_to_hand(player_id, count, filter, prompt)


func shuffle_cards_into_deck(player_id: int, cards: Array[Dictionary]) -> void:
	mover.shuffle_cards_into_deck(player_id, cards)


func select_cards_from_pool(player_id: int, matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int = -1) -> Array[Dictionary]:
	return await mover.select_cards_from_pool(player_id, matching, all_cards, prompt, min_count, max_count)


func search_discard(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:
	return await mover.search_discard(player_id, filter, prompt, allow_skip)


func choose_discard_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = true) -> Dictionary:
	return await mover.choose_discard_card(player_id, filter, prompt, allow_skip)


func select_hand_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = false) -> Dictionary:
	return await mover.select_hand_card(player_id, filter, prompt, allow_skip)


func take_hand_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = false) -> Dictionary:
	return await mover.take_hand_card(player_id, filter, prompt, allow_skip)


func choose_hand_card(player_id: int, filter: Callable, prompt: String, allow_skip: bool = false) -> Dictionary:
	return await mover.choose_hand_card(player_id, filter, prompt, allow_skip)


func select_from_cards(player_id: int, options: Array[Dictionary], all_visible: Array[Dictionary], prompt: String, allow_skip: bool = true) -> Dictionary:
	return await mover.select_from_cards(player_id, options, all_visible, prompt, allow_skip)


func reveal_deck_top(player_id: int, count: int, title_key: String = "STR_EFF_REVEALED_FROM_DECK_TOP") -> Array[Dictionary]:
	return await mover.reveal_deck_top(player_id, count, title_key)


func discard_cards(player_id: int, cards: Array[Dictionary]) -> void:
	mover.discard_cards(player_id, cards)


func search_and_discard_deck_top(player_id: int, count: int, filter: Callable, prompt: String) -> Dictionary:
	return await mover.search_and_discard_deck_top(player_id, count, filter, prompt)


func perform_evolution(player_id: int, zone_idx: int) -> bool:
	return await mover.perform_evolution(player_id, zone_idx)


func evolve_zones_in_order(player_id: int, eligible_zones: Array[int]) -> void:
	await mover.evolve_zones_in_order(player_id, eligible_zones)


func create_token_in_zone(player: PlayerState, token_id: String, zone_index: int) -> bool:
	return mover.create_token_in_zone(player, token_id, zone_index)


func create_tokens_in_zones(player: PlayerState, token_id: String, count: int, candidate_zones: Array[int] = [], prompt_key: String = "STR_EFF_TOKEN_ZONE_FMT") -> int:
	return await mover.create_tokens_in_zones(player, token_id, count, candidate_zones, prompt_key)


func play_battle_cards_in_zones(player: PlayerState, cards: Array[Dictionary], pick_prompt: String, candidate_zones: Array[int] = [], from_discard: bool = false, max_count: int = -1) -> Array[Dictionary]:
	return await mover.play_battle_cards_in_zones(player, cards, pick_prompt, candidate_zones, from_discard, max_count)


func move_zone_card_to_deck_bottom(player: PlayerState, card_data: Dictionary) -> void:
	mover.move_zone_card_to_deck_bottom(player, card_data)


func move_zone_stack(player: PlayerState, from_zone: int, to_zone: int) -> void:
	mover.move_zone_stack(player, from_zone, to_zone)


func swap_zones(player: PlayerState, zone_a: int, zone_b: int) -> void:
	mover.swap_zones(player, zone_a, zone_b)


func play_from_discard(player_id: int, card_data: Dictionary, zone_idx: int = -1) -> int:
	return await mover.play_from_discard(player_id, card_data, zone_idx)


func play_from_discard_or_skip(player_id: int, card_data: Dictionary, prompt: String, zone_filter: Callable = Callable()) -> int:
	return await mover.play_from_discard_or_skip(player_id, card_data, prompt, zone_filter)


func legal_play_zones(player_id: int, card: Dictionary, near_zone: int = -1) -> Array[int]:
	return mover.legal_play_zones(player_id, card, near_zone)


func play_battle_card_from_hand(player_id: int, card_data: Dictionary, zone_idx: int) -> bool:
	return mover.play_battle_card_from_hand(player_id, card_data, zone_idx)


func play_battle_card_from_deck(player_id: int, card_data: Dictionary, zone_idx: int, stack_on_top: bool = false) -> bool:
	return mover.play_battle_card_from_deck(player_id, card_data, zone_idx, stack_on_top)


func place_card_under_zone(player: PlayerState, card: Dictionary, zone_idx: int) -> void:
	mover.place_card_under_zone(player, card, zone_idx)


func place_cards_under_monster(player_id: int, cards: Array[Dictionary]) -> void:
	mover.place_cards_under_monster(player_id, cards)


func place_battle_cards_under_strategy(player_id: int, zone_indices: Array[int], strategy_card: Dictionary) -> int:
	return mover.place_battle_cards_under_strategy(player_id, zone_indices, strategy_card)


func play_stacks_under_strategy(player_id: int, strategy_card: Dictionary) -> int:
	return await mover.play_stacks_under_strategy(player_id, strategy_card)


func play_strategy_from_effect(player_id: int, card: Dictionary, zone_idx: int = -1) -> int:
	return mover.play_strategy_from_effect(player_id, card, zone_idx)


func move_strategy_card_under_zone(player: PlayerState, strat_idx: int, zone_idx: int) -> bool:
	return mover.move_strategy_card_under_zone(player, strat_idx, zone_idx)


func ensure_strategy_zone_count(player: PlayerState, count: int) -> bool:
	return player.ensure_strategy_zone_count(count)


func move_zone_card_under_zone(player: PlayerState, from_zone: int, to_zone: int) -> bool:
	return mover.move_zone_card_under_zone(player, from_zone, to_zone)


func return_cards_under_top_to_hand(player: PlayerState, zone_idx: int) -> Array[Dictionary]:
	return mover.return_cards_under_top_to_hand(player, zone_idx)


func send_cards_under_top_to_discard(player: PlayerState, zone_idx: int) -> Array[Dictionary]:
	## "Send all cards underneath this card to your discard pile" — the top
	## card stays; no Leave, fires nothing, never prompts, logs one discard
	## line. Returns the cards sent. CardMover.send_cards_under_top_to_discard.
	return mover.send_cards_under_top_to_discard(player, zone_idx)


func get_cards_under_top(player: PlayerState, zone_idx: int) -> Array:
	return mover.get_cards_under_top(player, zone_idx)


func place_card_under_strategy_zone(player: PlayerState, card: Dictionary, strat_idx: int) -> void:
	mover.place_card_under_strategy_zone(player, card, strat_idx)


func get_cards_under_strategy_top(player: PlayerState, strat_idx: int) -> Array:
	return mover.get_cards_under_strategy_top(player, strat_idx)


func return_discard_to_hand(player_id: int, card: Dictionary) -> void:
	mover.return_discard_to_hand(player_id, card)


func add_card_to_hand(player_id: int, card: Dictionary) -> void:
	mover.add_card_to_hand(player_id, card)


func add_cards_to_hand(player_id: int, cards: Array[Dictionary]) -> void:
	mover.add_cards_to_hand(player_id, cards)


func put_card_on_top_of_deck(player_id: int, card: Dictionary) -> void:
	mover.put_card_on_top_of_deck(player_id, card)


func put_card_on_bottom_of_deck(player_id: int, card: Dictionary) -> void:
	mover.put_card_on_bottom_of_deck(player_id, card)


func shuffle_discard_into_deck(player_id: int) -> int:
	return mover.shuffle_discard_into_deck(player_id)


func advance_monster_to_zone(player_id: int, target_zone: int) -> void:
	monster_mover.advance_monster_to_zone(player_id, target_zone)


func retreat_monster_to_zone(player_id: int, target_zone: int) -> void:
	monster_mover.retreat_monster_to_zone(player_id, target_zone)


func teleport_monster(player_id: int, target_zone: int) -> bool:
	return monster_mover.teleport_monster(player_id, target_zone)


func move_monster_as_countered(player_id: int) -> void:
	monster_mover.move_monster_as_countered(player_id)


func movable_zones(player_id: int, zone_indices: Array[int]) -> Array[int]:
	## The zones among `zone_indices` whose top card may be moved to another
	## zone — for move / swap prompts, so a card that "cannot be moved"
	## (EBP05-044) is never offered. EnterZone.can_move_now: each card left
	## out is noted and logged ("❰X❱ could not be moved",
	## CheckTiming.note_passive_stopped cannot_move), so call it only
	## to build the prompt the effect is resolving, not to test a condition.
	var out: Array[int] = []
	for zone_idx in zone_indices:
		if enter_zone.can_move_now(player_id, zone_idx):
			out.append(zone_idx)
	return out


func double_counter_power_for_turn(player_id: int, zone_indices: Array[int], source_card: Dictionary, source_owner_id: int) -> int:
	## "For the rest of the turn, double the counter power of <battle cards>"
	## (EBP02-029) — rule 5.19.1: 'To "double" the value of a piece of
	## information means to "increase the value of that information by an
	## amount equal to the value of that information at the point in time
	## this effect was first applied".' Each battle card on top of the zones
	## gets a fixed increase equal to its counter power now (with every
	## modifier, Q266) for the rest of the turn; a later modifier is added,
	## not doubled. Never prompts. Returns the total increase.
	## ValueChange.double_counter_power_for_turn.
	return value_change.double_counter_power_for_turn(player_id, zone_indices, source_card, source_owner_id)


func apply_lasting_modifier(player_id: int, target: Dictionary, stat: LastingModifier.Stat, amount: int, duration: LastingModifier.Duration) -> bool:
	## "<target> gains +N counter power for the rest of the turn" (EBP03-032)
	## / "<target> cannot be countered by N or lower counter power this
	## turn" (EBP04-014): `stat` `amount` on `player_id`'s `target` for
	## `duration`. The engine keeps it on the card, applies it, logs it
	## inside the resolving ability and ends it (7.5.6, 10.8.2) — a card
	## script never stores its own modifier
	## (scripts/tools/check_card_lasting_state.py). Never prompts. Returns
	## whether it applied. LastingModifier.apply.
	return lasting_modifier.apply(player_id, target, stat, amount, duration)


func card_has_revenge(card: Dictionary) -> bool:
	## "A battle card with <Revenge>" (EBP05-016): the card's script has a
	## <Revenge> ability (on_revenge, 12.7).
	return registry.has_trigger(card, "on_revenge")


func zone_counter_power(player_id: int, zone_idx: int) -> int:
	## The counter power of the battle card on top of a zone, with every
	## modifier (0 for an empty zone) — "add the counter power of <card>"
	## (EBP05-044). EffectQueries.get_effective_zone_cp.
	return queries.get_effective_zone_cp(player_id, zone_idx)


func get_threat_level_modifier(player_id: int) -> int:
	return queries.get_threat_level_modifier(player_id)


func get_effective_threat_level(player_id: int) -> int:
	return TotalBreakdown.sum(totals.threat(player_id))


func can_card_be_played(player_id: int, card_data: Dictionary) -> bool:
	## Its own play condition holds and some zone is legal for it.
	return enter_zone.can_be_played(player_id, card_data)


func get_effective_field_rank(card_data: Dictionary, owner_player_id: int) -> int:
	## An in-play battle card's rank with field rank modifiers
	## (EffectQueries.get_effective_field_rank; EffectContext.field_rank).
	return queries.get_effective_field_rank(card_data, owner_player_id)


func get_half_reducible_rage_by_opponent(player_id: int) -> int:
	## Bot planning: how much Rage reduce_rage_by_half by an effect of the
	## player's opponent would take from them now
	## (EffectQueries.get_half_reducible_rage_by_opponent: half rounded down,
	## prevention, Rage floor).
	return queries.get_half_reducible_rage_by_opponent(player_id)


func are_opponent_strategy_plays_blocked(player_id: int) -> bool:
	## Whether the opponent keeps the player from playing any strategy card
	## now, by an effect too (EffectQueries.are_opponent_strategy_plays_blocked,
	## EBP02-070) — what play_strategy_from_effect refuses. For bot hints.
	return queries.are_opponent_strategy_plays_blocked(player_id)


func get_zones_in_rank_range(player_id: int, min_rank: int = -1, max_rank: int = -1) -> Array[int]:
	return queries.get_zones_in_rank_range(player_id, min_rank, max_rank)


func get_lowest_field_rank(player_id: int) -> int:
	## The lowest field rank among the player's battle cards in their zones,
	## or -1 when they have none (EffectQueries.get_lowest_field_rank).
	return queries.get_lowest_field_rank(player_id)


func get_zones_in_cp_range(player_id: int, min_cp: int = -1, max_cp: int = -1) -> Array[int]:
	return queries.get_zones_in_cp_range(player_id, min_cp, max_cp)



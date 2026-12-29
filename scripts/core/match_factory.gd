class_name MatchFactory
extends RefCounted

## Builds and wires a match: constructs the logic components (GameState,
## RulesEngine, ActionHandler, EffectHandler, GameEvents, PlayerInput) and
## populates the starting state — from a deck selection (setup) or a saved
## snapshot (setup_from_save). TurnManager keeps thin entry points that
## delegate here, so session callers are unaffected.


static func setup(tm: TurnManager, card_data_node: Node, config: SessionConfig = null) -> void:
	tm.session_config = config if config else SessionConfig.from_singletons()
	var cfg := tm.session_config
	_build_components(tm, cfg.seat_count, cfg.table)

	# Seats in the order added (hunterdurbin/godzilla-sim-issue-tracker#211
	# row 26); a seat past the config's arrays keeps its defaults.
	for i in range(mini(cfg.seat_count, cfg.player_names.size())):
		tm.game_state.player_names[i] = str(cfg.player_names[i])

	# Set up each player's deck (per-player selection or fallback)
	for i in range(cfg.seat_count):
		var player := tm.game_state.players[i]
		var deck: Dictionary = cfg.decks[i] if i < cfg.decks.size() else {}
		if not deck.is_empty():
			player.set_monster_deck(deck["monster_deck"].duplicate(true))
			player.set_main_deck(deck["main_deck"].duplicate(true))
		else:
			player.set_monster_deck(card_data_node.get_monster_deck(CardEnums.CardTrait.GODZILLA))
			player.set_main_deck(card_data_node.get_main_deck(i))
		_give_monsters_copy_ids(player)
		player.shuffle_deck()

	# Apply per-format card printing (e.g. Rumble East uses the JP traits). Resolved
	# here, per-match, because the active format isn't known when decks are built.
	var printing := CardData.printing_for_format(tm.session_config.format)
	for player in tm.game_state.players:
		for c in player.monster_deck:
			CardData.apply_printing(c, printing)
		for c in player.main_deck:
			CardData.apply_printing(c, printing)

	# Place Rank I monsters as invading monsters at zone 1
	for player in tm.game_state.players:
		for m in player.monster_deck:
			if m.get("rank") == 1:
				player.remove_from_monster_deck(m)
				player.set_current_monster(m)
				break
		tm.effect_handler.monster_mover.place_at_start(player.player_id, player.current_monster.get("start_zone", 1))
		player.set_rage(0)

	# Draw 5 cards each
	for player in tm.game_state.players:
		player.draw_cards(5)

	# All Together: the first player is random, from the match's seeded RNG
	# (hunterdurbin/godzilla-sim-issue-tracker#211 row 26). Head-to-head
	# draws nothing here: the session's first-player flow decides it.
	if tm.game_state.is_all_together():
		tm.first_player_id = randi_range(0, cfg.seat_count - 1)

	_connect_turn_manager(tm)


static func setup_from_save(tm: TurnManager, data: Dictionary) -> void:
	## Restore a game from a saved state dictionary. Seats one per saved
	## player (at least two); the table is the saved one (Head-to-head when
	## the save names none), and so is the counter opponent (none when the
	## save names none).
	var players_data: Array = data.get("players", [])
	var seats := maxi(2, players_data.size())
	var table := int(data.get("table", GameState.Table.HEAD_TO_HEAD)) as GameState.Table
	_build_components(tm, seats, table)

	# Restore game-level state
	tm.game_state.turn_number = data.get("turn_number", 1)
	tm.game_state.current_player_id = data.get("current_player_id", 0)
	tm.game_state.current_phase = data.get("current_phase", CardEnums.GamePhase.START) as CardEnums.GamePhase
	tm.game_state.current_sub_phase = data.get("current_sub_phase", 0)
	tm.game_state.sub_phase_done = _is_sub_phase_done(tm.game_state, data)
	# A counter-phase save keeps the counter opponent the turn player chose
	# (AT-5.4.1): resuming does not ask again
	# (hunterdurbin/godzilla-sim-issue-tracker#272).
	tm.game_state.counter_opponent_id = int(data.get("counter_opponent_id", -1))
	var pn: Array = data.get("player_names", [])
	for i in range(mini(seats, pn.size())):
		tm.game_state.player_names[i] = str(pn[i])

	# Restore player states
	for i in range(players_data.size()):
		tm.game_state.players[i] = GameSerializer.deserialize_to_player_state(players_data[i])
		_give_monsters_copy_ids(tm.game_state.players[i])

	# Register effects for all cards currently on the field.
	for player in tm.game_state.players:
		for card in player.get_cards_in_play():
			tm.effect_handler.get_effect(card)
	# The restored PlayerStates replaced the ones EffectHandler.setup watched
	# and indexed (LogPlaces: the first entry after the load keeps its origins).
	tm.effect_handler.mover.watch_players()
	tm.effect_handler.log_places.setup(tm.game_state)

	_connect_turn_manager(tm)


## Give each monster deck card of `player` an instance id of its own, as main
## deck cards have (hunterdurbin/godzilla-sim-issue-tracker#442): a deck names
## it by its card number alone, which every seat may hold. "EBP03-011" becomes
## "EBP03-011_<seat>_m<copy>"; the "m" tells it from a main deck copy,
## "EBP03-011_<seat>_<copy>". A save or lesson board from before #442 holds the
## card number wherever the card is, so every area is looked at; an id with a
## suffix stays as it is.
static func _give_monsters_copy_ids(player: PlayerState) -> void:
	var areas: Array = [[player.current_monster], player.monster_stack, player.monster_deck, player.hand,
			player.main_deck, player.discard_pile] + player.zones + player.strategy_zone_stacks
	for stacks: Array in player.stacks_under_strategy.values():
		areas.append_array(stacks)
	var copies: Dictionary[String, int] = {}  # by card number
	for cards: Array in areas:
		for card: Dictionary in cards:
			if _lacks_copy_id(card):
				var number: String = card["id"]
				var copy: int = copies.get(number, 0)
				copies[number] = copy + 1
				card["id"] = _monster_copy_id(number, player.player_id, copy)
	# The records of cards counted above, each its own Dictionary after a load:
	# with two copies of a number they mean the first.
	for card: Dictionary in [player.burst_monster, player.pre_burst_monster, player.last_invasion_card] \
			+ player.cards_destroyed_this_turn:
		if _lacks_copy_id(card):
			card["id"] = _monster_copy_id(card["id"], player.player_id, 0)
	for key: String in player.abilities_activated.keys():  # "<id>:<method>", TriggerGate.ability_key
		var number := key.get_slice(":", 0)
		if copies.has(number):
			player.abilities_activated[_monster_copy_id(number, player.player_id, 0) + key.substr(number.length())] = \
					player.abilities_activated[key]
			player.abilities_activated.erase(key)


static func _lacks_copy_id(card: Dictionary) -> bool:
	return CardUtils.is_monster(card) and not str(card.get("id", "_")).contains("_")


static func _monster_copy_id(number: String, seat: int, copy: int) -> String:
	return "%s_%d_m%d" % [number, seat, copy]


## Whether `data` was saved at the pause after the restored phase's work
## (hunterdurbin/godzilla-sim-issue-tracker#417). Only `true`, at a sub-phase
## such a pause follows: a save without the key (every older one), or with
## anything else there, resumes from the sub-phase's entry.
static func _is_sub_phase_done(gs: GameState, data: Dictionary) -> bool:
	var done: Variant = data.get("sub_phase_done")
	return done is bool and done and TurnManager.LAST_SUB_PHASE.has(gs.current_phase) \
			and gs.current_sub_phase == TurnManager.LAST_SUB_PHASE[gs.current_phase]


static func _build_components(tm: TurnManager, seats: int, table: GameState.Table) -> void:
	tm.game_state = GameState.new(seats, table)
	tm.rules_engine = RulesEngine.new()
	tm.action_handler = ActionHandler.new()
	tm.effect_handler = EffectHandler.new()
	if tm.player_input == null:
		tm.player_input = SignalPlayerInput.new()
	tm.events = GameEvents.new()
	tm.effect_handler.setup(tm.game_state, tm.player_input)
	tm.effect_handler.action_handler = tm.action_handler
	tm.action_handler.effect_handler = tm.effect_handler
	tm.action_handler.input = tm.player_input
	tm.action_handler.events = tm.events
	tm.effect_handler.events = tm.events
	tm.rules_engine.queries = tm.effect_handler.queries
	tm.action_handler.rules_engine = tm.rules_engine


static func _connect_turn_manager(tm: TurnManager) -> void:
	tm.game_state.game_over.connect(tm._on_game_over)
	# Recheck valid actions when hand changes during main phase
	for player in tm.game_state.players:
		player.hand_changed.connect(tm._on_hand_changed)
	tm.game_started.emit()

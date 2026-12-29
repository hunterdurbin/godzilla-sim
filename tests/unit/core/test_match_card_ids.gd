extends GdUnitTestSuite

## Every card of a match has an instance id of its own, monster deck cards
## included (MatchFactory; hunterdurbin/godzilla-sim-issue-tracker#442), also
## after loading a save that holds monster deck cards by card number alone.

const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const MONSTERS: Array[String] = ["ESD01-001", "ESD01-002", "ESD01-003", "ESD01-004", "ESD01-004"]

var _tm: TurnManager


func after_test() -> void:
	if _tm != null:
		_tm.teardown()
		_tm = null


## `seats` equal decks; ESD01-002 is in the main deck too.
func _new_match(seats: int, with_decks: bool = true) -> GameState:
	var config := SessionConfig.new()
	config.seat_count = seats
	config.table = GameState.Table.HEAD_TO_HEAD if seats == 2 else GameState.Table.ALL_TOGETHER
	config.decks = []
	for seat in range(seats):
		config.decks.append(DecklistManager.build_deck_from_entries(seat,
				MONSTERS.map(func(id: String) -> Dictionary: return {"card_number": id, "quantity": 1}),
				[{"card_number": "ESD01-008", "quantity": 46}, {"card_number": "ESD01-002", "quantity": 4}]) \
				if with_decks else {})
	_tm = TurnManager.new()
	_tm.player_input = ScriptedPlayerInput.new()
	MatchFactory.setup(_tm, CardData, config)
	return _tm.game_state


func _loaded(save: Dictionary) -> GameState:
	_tm = TurnManager.new()
	_tm.player_input = ScriptedPlayerInput.new()
	_tm.setup_from_save(JSON.parse_string(JSON.stringify(save)))
	return _tm.game_state


func _save(state: GameState) -> Dictionary:
	return GameSerializer.serialize_game_state(state, 0, "solo", "", [] as Array[String])


func _cards(player: PlayerState) -> Array:
	return [player.current_monster] + player.monster_stack + player.monster_deck + player.main_deck \
			+ player.hand + player.discard_pile


func _ids(cards: Array) -> Array:
	return cards.map(func(c: Dictionary) -> String: return c["id"])


func _bare(number: String) -> Dictionary:
	return CardData.get_card_by_id(number).duplicate(true)


func test_no_two_cards_of_a_match_share_an_id(seats: int, with_decks: bool,
		test_parameters := [[2, true], [3, true], [4, true], [2, false]]) -> void:
	var state := _new_match(seats, with_decks)
	var seen: Dictionary = {}
	for player in state.players:
		for card: Dictionary in _cards(player):
			assert_bool(seen.has(card["id"])).override_failure_message("twice: %s" % card["id"]).is_false()
			seen[card["id"]] = true
			assert_bool(CardData.CARD_TEMPLATES.has(CardUtils.base_id(card))).is_true()


func test_the_decks_of_a_config_keep_their_card_numbers() -> void:
	_new_match(2)
	assert_array(_ids(_tm.session_config.decks[0]["monster_deck"])).is_equal(MONSTERS)


func test_a_save_keeps_the_ids() -> void:
	var state := _new_match(2)
	var ids: Array = _ids(_cards(state.players[1]))
	var save := _save(state)
	_tm.teardown()
	assert_array(_ids(_cards(_loaded(save).players[1]))).is_equal(ids)


func test_an_older_save_gets_ids_for_its_monster_deck_cards() -> void:
	var state := States.make_state({"turn_number": 4})
	for player in state.players:
		player.current_monster = _bare("ESD01-002")
		player.monster_stack.assign([_bare("ESD01-001")])
		player.monster_deck.assign([_bare("ESD01-004"), _bare("ESD01-004")])
		player.discard_pile.assign([_bare("ESD01-003")])
		player.main_deck.assign([Real.instance("ESD01-002")])
		player.note_ability_activated("ESD01-002:on_phase_start", 4)
	var loaded := _loaded(_save(state))
	for pid in range(2):
		var player := loaded.players[pid]
		assert_array(_ids(_cards(player))).is_equal(["ESD01-002_%d_m0" % pid, "ESD01-001_%d_m0" % pid,
				"ESD01-004_%d_m0" % pid, "ESD01-004_%d_m1" % pid, "ESD01-002_T_0", "ESD01-003_%d_m0" % pid])
		# A once-per-turn ability used before the save stays used.
		assert_dict(player.abilities_activated).is_equal(
				{TriggerGate.ability_key(player.current_monster, "on_phase_start", 0): 4})


func test_an_older_save_with_a_burst_monster_goes_back_to_the_monster_before_it() -> void:
	var state := States.make_state({"turn_number": 4})
	var player := state.players[0]
	var burst := Real.instance("ESD01-005")
	player.current_monster = burst
	player.burst_monster = burst
	player.pre_burst_monster = _bare("ESD01-001")
	player.monster_stack.assign([player.pre_burst_monster])
	var loaded := _loaded(_save(state))
	await _tm.action_handler.execute_end_phase_burst_discard(loaded)
	assert_array(_ids(_cards(loaded.players[0]))).is_equal(["ESD01-001_0_m0", burst["id"]])


# --- Rules that ask about one very monster card ---

## <Opponent's Turn> "Your monster card with <Godzilla> loses its abilities".
func test_ebp05_060_takes_the_abilities_of_its_masters_monster_only() -> void:
	for master in range(2):
		var state := _new_match(2)
		state.current_player_id = 1 - master
		state.players[master].strategy_zones[0] = Real.instance("EBP05-060")
		var queries := _tm.effect_handler.queries
		assert_bool(queries.has_abilities(state.players[master].current_monster)).is_false()
		assert_bool(queries.has_abilities(state.players[1 - master].current_monster)).is_true()
		_tm.teardown()


## AT-5.4.2: only the cards of the players outside the counter lose theirs.
func test_an_isolated_players_monster_leaves_the_same_monster_of_others_alone() -> void:
	var state := _new_match(4)
	state.current_player_id = 0
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	assert_array(state.players.map(func(p: PlayerState) -> bool:
			return _tm.effect_handler.queries.has_abilities(p.current_monster))) \
			.is_equal([true, true, false, false])

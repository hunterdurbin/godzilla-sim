extends GdUnitTestSuite

## "When this card reaches zone 8" (EBP01-004 Godzilla(1954)), played for
## real through the TurnManager: every move into zone 8 is reaching it, an
## advance or a card's vertical move from zone 3 (EC-9,
## comprehensive_rules/edge-cases.md;
## hunterdurbin/godzilla-sim-issue-tracker#450). A monster played while the
## monster is already there reaches nothing (Q222), and a vertical move is no
## advance (5.13.1), so "whenever this card advances" abilities stay silent.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const T := CardEnums.ActionType
const GODZILLA := "EBP01-004"
const FLIES := "EBP03-068"  # moves your rank III+ monster from zone 3 to zone 8
const SLITHERING := "EBP04-078"  # the same for an opponent's, or 4 to 7, 5 to 6
const HACHIMAN := "EBP05-067"  # advances your opponent's monster to zone 8
const DORMANCY := "EBP04-076"  # an opponent's effects cannot move your monster

var _tm: TurnManager
var _tokens: Array[Dictionary] = []


func after_test() -> void:
	if _tm != null:
		_tm.teardown()
		_tm = null
	_tokens.clear()


## A real match at `turn_player`'s main phase, every seat with two battle
## cards: seat p in zones 1 and 7 (`P<p>-Z<n>`). `setup` then edits the board.
func _match(setup: Callable, input: PlayerInput = null, turn_player: int = 0, seats: int = 2) -> GameState:
	var opts := {"turn_number": 0}
	for pid in range(seats):
		var deck: Array = []
		for i in range(14):
			deck.append(Cards.battle(1, 5000, "DECK-%d-%d" % [pid, i]))
		opts["p%d" % pid] = {"main_deck": deck}
	var state := States.make_table(seats, opts)
	_tm = States.make_turn_manager(state, input if input else ScriptedPlayerInput.new())
	_tm.start_game(turn_player)
	assert_int(_tm.flow_state).is_equal(TurnManager.FlowState.AWAITING_ACTION)
	for player in state.players:
		player.monster_zone = 5
		player.current_monster = Cards.monster(4)
		for zone: int in [1, 7]:
			player.push_zone_card(zone - 1, Cards.battle(3, 2000, "P%d-Z%d" % [player.player_id, zone]))
	setup.call(state)
	_tokens.clear()
	_tm.log_message.connect(func(token: Dictionary) -> void: _tokens.append(token))
	_tm.effect_handler.log_message.connect(func(token: Dictionary) -> void: _tokens.append(token))
	return state


func _put_monster(player: PlayerState, card_id: String, zone: int) -> void:
	player.current_monster = Real.instance(card_id)
	player.monster_zone = zone


func _hold(player: PlayerState, cards: Array) -> void:
	player.hand.assign(cards)


## Battle cards left on each seat's side.
func _left(state: GameState) -> Array:
	return state.players.map(func(p: PlayerState) -> int: return p.get_battle_card_zone_indices().size())


## The ability resolution entries of the card with base id `card_id`.
func _resolved(card_id: String) -> Array:
	return _tokens.filter(func(t: Dictionary) -> bool:
		return t.get("type") == "ability_resolved" and str(t.get("card_id")).begins_with(card_id))


func _logged(type: String) -> Array:
	return _tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == type)


func _assert_swept_once(state: GameState) -> void:
	assert_array(_left(state)).is_equal(range(state.seat_count()).map(func(_p: int) -> int: return 0))
	assert_int(_resolved(GODZILLA).size()).override_failure_message(
			"the sweep resolved %d times" % _resolved(GODZILLA).size()).is_equal(1)


# --- a vertical move into zone 8 ---


func test_godzilla_flies_moves_your_ebp01_004_to_zone_8_and_sweeps_once() -> void:
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[0], GODZILLA, 3)
		_hold(s.players[0], [Real.instance(FLIES)]))

	await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

	assert_int(state.players[0].monster_zone).is_equal(8)
	_assert_swept_once(state)


func test_the_slithering_disaster_moves_an_opponents_ebp01_004_to_zone_8_and_sweeps_once() -> void:
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[1], GODZILLA, 3)
		_hold(s.players[0], [Real.instance(SLITHERING)]))

	await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

	assert_int(state.players[1].monster_zone).is_equal(8)
	_assert_swept_once(state)


func test_a_vertical_move_to_another_zone_does_not_sweep() -> void:
	for zone: int in [4, 5]:
		var state := _match(func(s: GameState) -> void:
			_put_monster(s.players[1], GODZILLA, zone)
			s.players[1].clear_zone(6)  # the destination of zone 4: no crush here
			_hold(s.players[0], [Real.instance(SLITHERING)]))

		await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

		assert_int(state.players[1].monster_zone).is_equal({4: 7, 5: 6}[zone])
		assert_array(_left(state)).is_equal([2, 1])
		assert_array(_resolved(GODZILLA)).is_empty()
		after_test()


func test_a_blocked_vertical_move_sweeps_nothing() -> void:
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[1], GODZILLA, 3)
		s.players[1].strategy_zones[0] = Real.instance(DORMANCY)
		_hold(s.players[0], [Real.instance(SLITHERING)]))

	await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

	assert_int(_resolved(SLITHERING).size()).is_equal(1)
	assert_int(state.players[1].monster_zone).is_equal(3)
	assert_array(_left(state)).is_equal([2, 2])
	assert_array(_resolved(GODZILLA)).is_empty()


# --- the order of the crush, its triggers and the sweep ---


func test_the_crush_at_zone_8_comes_first_and_its_revenge_shares_the_pool_with_the_sweep() -> void:
	# The crush is an interrupt rule action (11.1.2.1): it runs as the monster
	# lands, inside Godzilla Flies. Its <Revenge> and the sweep are in standby
	# then (10.6.2) and their master plays them in the order they choose
	# (10.6.3): each way round, both resolve.
	for first: int in [0, 1]:
		var input := ScriptedPlayerInput.new()
		input.answers = {"choose_option": [first]}
		var state := _match(func(s: GameState) -> void:
			_put_monster(s.players[0], GODZILLA, 3)
			s.players[0].push_zone_card(7, Real.instance("EBP02-058"))
			s.players[0].discard_pile.append(Cards.monster(3, 19000, [CardEnums.CardTrait.KING_GHIDORAH], "KG"))
			_hold(s.players[0], [Real.instance(FLIES)]), input)

		await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

		_assert_swept_once(state)
		assert_int(input.count_calls("choose_option")).is_equal(1)
		assert_int(_resolved("EBP02-058").size()).is_equal(1)
		var order := _tokens.map(func(t: Dictionary) -> String:
			return "%s %s" % [t.get("type"), str(t.get("card_id", "")).left(9)])
		var crush := order.find("battle_card_crushed EBP02-058")
		var sweep := order.find("ability_resolved EBP01-004")
		var revenge := order.find("ability_resolved EBP02-058")
		assert_int(crush).is_greater(order.find("ability_resolved EBP03-068"))
		assert_int(mini(sweep, revenge)).is_greater(crush)
		assert_bool(sweep < revenge).is_equal(first == 0)
		after_test()


func test_an_opponent_orders_the_sweep_and_the_revenge_of_their_own_cards() -> void:
	# The opponent's monster lands on their battle card with <Revenge>: both
	# abilities are the opponent's, so they choose the order (10.4.3.3), not
	# the player whose effect moved the monster.
	var input := ScriptedPlayerInput.new()
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[1], GODZILLA, 3)
		s.players[1].push_zone_card(7, Real.instance("EBP02-058"))
		s.players[1].discard_pile.append(Cards.monster(3, 19000, [CardEnums.CardTrait.KING_GHIDORAH], "KG"))
		_hold(s.players[0], [Real.instance(SLITHERING)]), input)

	await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

	_assert_swept_once(state)
	assert_int(_resolved("EBP02-058").size()).is_equal(1)
	assert_array(input.calls_of("choose_option").map(func(c: Dictionary) -> int: return c["player_id"])) \
			.is_equal([1])


func test_the_log_names_the_move_as_the_sweeps_cause() -> void:
	# As for an advance: the sweep's entry belongs to the ability that moved
	# the monster and is triggered by the move's own line.
	for card_id: String in [SLITHERING, HACHIMAN]:
		_match(func(s: GameState) -> void:
			_put_monster(s.players[1], GODZILLA, 3)
			s.players[0].monster_zone = 8
			s.players[1].clear_zone(6)
			_hold(s.players[0], [Real.instance(card_id)]))

		await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

		var moves := _logged("monster_moved")
		var sweeps := _resolved(GODZILLA)
		assert_int(moves.size()).is_equal(1)
		assert_int(sweeps.size()).is_equal(1)
		if moves.size() == 1 and sweeps.size() == 1:
			assert_int(int(sweeps[0].get(CauseScope.KEY_FROM, -1))).is_equal(int(moves[0][CauseScope.KEY_EID]))
			assert_int(int(sweeps[0].get(CauseScope.KEY_CAUSE, -1))) \
					.is_equal(int(_resolved(card_id)[0][CauseScope.KEY_EID]))
		after_test()


# --- an advance into zone 8 ---


func test_the_end_phase_advance_into_zone_8_sweeps_once() -> void:
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[0], GODZILLA, 7)
		s.players[0].clear_zone(6))

	await _tm.submit_action(T.PASS)

	assert_int(state.players[0].monster_zone).is_equal(8)
	_assert_swept_once(state)


func test_an_invasion_into_zone_8_sweeps_once_after_the_whole_move() -> void:
	for steps: int in [1, 2]:
		var state := _match(func(s: GameState) -> void:
			_put_monster(s.players[0], GODZILLA, 8 - steps)
			s.players[0].clear_zone(6)
			_hold(s.players[0], [Cards.battle(1, 1000, "INVADE", [], steps)]))

		await _tm.submit_action(T.INVADE, {"hand_index": 0})

		assert_int(state.players[0].monster_zone).is_equal(8)
		_assert_swept_once(state)
		after_test()


func test_an_invasion_from_zone_7_with_two_steps_sweeps_after_the_second_was_stopped() -> void:
	# The second step is judged while the opponent's zone 8 still holds its
	# card (Q656/Q787): the sweep comes after the whole move, so no victory.
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[0], GODZILLA, 7)
		s.players[0].clear_zone(6)
		s.players[1].push_zone_card(7, Cards.battle(3, 2000, "DEFENDER"))
		_hold(s.players[0], [Cards.battle(1, 1000, "INVADE", [], 2)]))

	await _tm.submit_action(T.INVADE, {"hand_index": 0})

	assert_int(state.players[0].monster_zone).is_equal(8)
	_assert_swept_once(state)


func test_an_invasion_past_zone_8_reaches_no_zone() -> void:
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[0], GODZILLA, 8)
		_hold(s.players[0], [Cards.battle(1, 1000, "INVADE")]))

	await _tm.submit_action(T.INVADE, {"hand_index": 0})

	assert_int(_tm.flow_state).is_equal(TurnManager.FlowState.GAME_OVER)
	assert_array(_left(state)).is_equal([2, 2])
	assert_array(_resolved(GODZILLA)).is_empty()


func test_an_effects_advance_into_zone_8_sweeps_once() -> void:
	# Q158: "Q: Do abilities like “When this advances” or “When this reaches”
	# also trigger during End Phase advancement or advancement caused by card
	# effects? A: Yes, they do."
	var state := _match(func(s: GameState) -> void:
		_put_monster(s.players[1], GODZILLA, 3)
		s.players[0].monster_zone = 8
		_hold(s.players[0], [Real.instance(HACHIMAN)]))

	await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

	assert_int(state.players[1].monster_zone).is_equal(8)
	_assert_swept_once(state)


# --- no move: nothing is reached ---


func test_ebp01_004_played_onto_a_monster_already_in_zone_8_is_silent() -> void:
	# Q222: "Q: If you play this card via 【Burst】 onto a monster in zone 8,
	# does “When this reaches zone 8” trigger? A: No, it will not." The same
	# for a play from rank IV, which is no <Burst>.
	for under_rank: int in [3, 4]:
		var state := _match(func(s: GameState) -> void:
			s.players[0].current_monster = Cards.monster(under_rank)
			s.players[0].monster_zone = 8
			_hold(s.players[0], [Real.instance(GODZILLA)]))

		await _tm.submit_action(T.PLAY_MONSTER, {"hand_index": 0})

		assert_str(CardUtils.base_id(state.players[0].current_monster)).is_equal(GODZILLA)
		assert_array(_left(state)).is_equal([2, 2])
		assert_array(_resolved(GODZILLA)).is_empty()
		after_test()


# --- "whenever this card advances" is silent on a vertical move ---


func test_advance_abilities_stay_silent_on_a_vertical_move() -> void:
	# 5.13.1: an advance is to the next zone. Per row: the monster, its zone
	# (the zone it lands in would trigger it if it had advanced there:
	# EBP01-011's is in the column of p0's monster in zone 5).
	for row: Array in [["EBP02-047", 3], ["EBP01-011", 5], ["EBP01-037", 4]]:
		var input := ScriptedPlayerInput.new()
		var state := _match(func(s: GameState) -> void:
			_put_monster(s.players[1], row[0], row[1])
			s.players[1].clear_zone(6)
			_hold(s.players[1], [Cards.strategy(1, "COST")])
			_hold(s.players[0], [Real.instance(SLITHERING)]), input)
		var deck_size := state.players[1].main_deck.size()

		await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

		assert_int(state.players[1].monster_zone).is_equal({3: 8, 4: 7, 5: 6}[row[1]])
		assert_array(_resolved(row[0])).override_failure_message("%s triggered" % row[0]).is_empty()
		assert_int(state.players[1].main_deck.size()).is_equal(deck_size)
		assert_int(state.players[0].monster_zone).is_equal(5)
		assert_int(input.count_calls("select_hand_card")).is_equal(0)
		after_test()


func test_ebp05_007_stays_silent_on_a_vertical_move_in_your_turn() -> void:
	# Its ability is <Your Turn>, and no card moves a rank I monster
	# vertically in its master's turn: the move alone, by an effect of theirs.
	var state := _match(func(s: GameState) -> void: _put_monster(s.players[0], "EBP05-007", 3))
	var hand_size := state.players[0].hand.size()
	var handler := _tm.effect_handler

	await States.as_card_code_of(handler, 0, func() -> void: handler.teleport_monster(0, 8))
	await handler.check_timing.resolve()

	assert_int(state.players[0].monster_zone).is_equal(8)
	assert_array(_resolved("EBP05-007")).is_empty()
	assert_int(state.players[0].hand.size()).is_equal(hand_size)
	assert_array(_logged("cards_drawn")).is_empty()


# --- All Together (AT-6.2, EC-6) ---


func test_at_an_all_together_table_a_vertical_move_sweeps_every_player() -> void:
	for holder: int in [0, 3]:
		# Seat 0 moves its own with Godzilla Flies, seat 3's with the other card.
		var state := _match(func(s: GameState) -> void:
			_put_monster(s.players[holder], GODZILLA, 3)
			_hold(s.players[0], [Real.instance(FLIES if holder == 0 else SLITHERING)]), null, 0, 4)

		await _tm.submit_action(T.PLAY_STRATEGY, {"hand_index": 0})

		assert_int(state.players[holder].monster_zone).is_equal(8)
		_assert_swept_once(state)
		after_test()

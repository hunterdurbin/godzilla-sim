extends GdUnitTestSuite

## Who "your opponent" is for the EACH-scope cards at an All Together table
## (docs/adr/0011; hunterdurbin/godzilla-sim-issue-tracker#421): the one
## player of the opponent pool on an opponent's turn (AT-6.1.1) and in your
## counter phase (AT-6.1.2), whichever seat asks; every player, on anyone's
## turn, for a sweep of each player's cards (AT-6.2); and the opponent whose effect set
## off a "by your opponent's effect" ability. Checked at 4 seats, for every
## seat.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const SEATS := 4
## The zone an opponent's monster in zone 3 shares its column with (Q305:
## "your Zones 3 and 8 correspond to your opponent's Zones 8 and 3").
const COLUMN_IDX := 7


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	return States.make_session(state, input)["effect_handler"]


## Every ordered pair [turn player, other seat] of the table.
func _seat_pairs() -> Array:
	var pairs: Array = []
	for turn in range(SEATS):
		for other in range(SEATS):
			if other != turn:
				pairs.append([turn, other])
	return pairs


## Every seat has a 5,000 counter power battle card in zone 8; seat `holder`
## also has the monster `monster_id` in zone 3, whose column those cards are in.
func _column_table(turn: int, holder: int, monster_id: String) -> GameState:
	var opts := {"current_player_id": turn}
	for pid in range(SEATS):
		opts["p%d" % pid] = {"zone_cards": {COLUMN_IDX: Cards.battle(3, 5000, "COLUMN%d" % pid)}}
	opts["p%d" % holder].merge({"current_monster": Real.instance(monster_id), "monster_zone": 3})
	return States.make_table(SEATS, opts)


func _begin_counter_phase(state: GameState, handler: EffectHandler, counter_opponent: int) -> void:
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = counter_opponent
	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
	await handler.check_timing.resolve()


## `seat`'s counter power in zone 8, in `counterer`'s counter phase, as the
## board shows it.
func _shown_cp(handler: EffectHandler, seat: int, counterer: int) -> int:
	return handler.queries.in_counter_view(counterer,
			func() -> int: return handler.queries.get_effective_zone_cp(seat, COLUMN_IDX))


# --- EBP02-029: <Opponent's Turn>, at the beginning of the counter phase ---


func test_ebp02_029_applies_the_doubling_the_board_projected_for_every_seat() -> void:
	# JA 「相手のターン中 撃退フェイズ開始時、…これと同じ縦列にいる相手の交戦カード
	# すべての撃退力を２倍にする」: on an opponent's turn "your opponent" is the turn
	# player (AT-6.1.1).
	for pair: Array in _seat_pairs():
		var turn: int = pair[0]
		var holder: int = pair[1]
		var state := _column_table(turn, holder, "EBP02-029")
		var handler := _handler(state)
		var where := "turn player %d, EBP02-029 at seat %d" % pair
		assert_int(_shown_cp(handler, turn, turn)).override_failure_message("projected: " + where).is_equal(10000)
		await _begin_counter_phase(state, handler, holder)
		assert_int(_shown_cp(handler, turn, turn)).override_failure_message("applied: " + where).is_equal(10000)
		assert_int(handler.queries.get_effective_zone_cp(turn, COLUMN_IDX)).is_equal(10000)
		for pid in range(SEATS):
			if pid != turn:
				assert_array(ValueChange.turn_cp_increases(state.players[pid].get_zone_top_card(COLUMN_IDX),
						state.turn_number)).override_failure_message("seat %d: %s" % [pid, where]).is_empty()


func test_ebp02_029_of_an_isolated_player_doubles_nothing() -> void:
	# AT-5.4.2: the opponents who are not the counter opponent lose all
	# abilities for that counter phase.
	for pair: Array in _seat_pairs():
		var turn: int = pair[0]
		var holder: int = pair[1]
		var state := _column_table(turn, holder, "EBP02-029")
		var handler := _handler(state)
		var chosen: int = range(SEATS).filter(func(pid: int) -> bool: return pid != turn and pid != holder)[0]
		await _begin_counter_phase(state, handler, chosen)
		assert_int(_shown_cp(handler, turn, turn)).is_equal(5000)


# --- The other <Opponent's Turn> abilities, and your own counter phase ---


func test_a_column_destroy_on_an_opponents_turn_hits_the_turn_player() -> void:
	# EBP01-006: <Opponent's Turn> at the beginning of the counter phase,
	# destroy all of your opponent's rank 5 or lower battle cards in the same
	# column.
	for pair: Array in _seat_pairs():
		var state := _column_table(pair[0], pair[1], "EBP01-006")
		await _begin_counter_phase(state, _handler(state), pair[1])
		for pid in range(SEATS):
			assert_bool(state.players[pid].zone_has_battle_card(COLUMN_IDX)) \
					.override_failure_message("seat %d; turn player %d, EBP01-006 at seat %d" % [pid, pair[0], pair[1]]) \
					.is_equal(pid != pair[0])


func test_counter_power_in_your_counter_phase_reads_the_counter_opponent() -> void:
	# EBP01-056 in zone 8: in the column of your opponent's monster card (zone
	# 3), +3000 counter power for each of your opponent's Rage.
	for pair: Array in _seat_pairs():
		var opts := {"current_player_id": pair[0]}
		for pid in range(SEATS):
			opts["p%d" % pid] = {"monster_zone": 3, "rage": pid + 1}
		opts["p%d" % pair[0]]["zone_cards"] = {COLUMN_IDX: Real.instance("EBP01-056")}
		var state := States.make_table(SEATS, opts)
		state.current_phase = CardEnums.GamePhase.COUNTER
		state.counter_opponent_id = pair[1]
		assert_int(_handler(state).queries.get_zone_cp_modifiers(pair[0])[COLUMN_IDX]).is_equal(3000 * (pair[1] + 1))


func test_threat_level_in_a_counter_view_reads_the_player_who_counters() -> void:
	# EBP02-045: +3000 threat level for each rank of your opponent's monster.
	for pair: Array in _seat_pairs():
		var opts := {"current_player_id": pair[0]}
		for pid in range(SEATS):
			opts["p%d" % pid] = {"current_monster": Cards.monster(pid + 1, 5000)}
		opts["p%d" % pair[1]]["current_monster"] = Real.instance("EBP02-045")
		var state := States.make_table(SEATS, opts)
		var queries := _handler(state).queries
		var threat: int = queries.in_counter_view(pair[0],
				func() -> int: return queries.get_threat_level_modifier(pair[1]))
		assert_int(threat).is_equal(3000 * (pair[0] + 1))


# --- Sweeps of each player's cards (AT-6.2, AT-6.2.1 「決着」) ---
# They choose no opponent, so they cover every player on anyone's turn
# (hunterdurbin/godzilla-sim-issue-tracker#211 row 6; EC-6).


## The seats, turn player `turn`'s table: a rank 2 battle card in zone 5 of
## each, every monster card in zone 7.
func _swept_table(turn: int) -> GameState:
	var opts := {"current_player_id": turn}
	for pid in range(SEATS):
		opts["p%d" % pid] = {"monster_zone": 7, "zone_cards": {4: Cards.battle(2, 1000, "SWEPT%d" % pid)}}
	return States.make_table(SEATS, opts)


func _assert_swept(state: GameState, seats: Array, where: String) -> void:
	for pid in range(SEATS):
		assert_bool(state.players[pid].zone_has_battle_card(4)) \
				.override_failure_message("seat %d: %s" % [pid, where]).is_equal(pid not in seats)


@warning_ignore_start("redundant_await")
## `resolve` sweeps every player's card from any seat on any turn; in a
## counter phase only the turn player's and the counter opponent's (AT-5.4.2).
func _assert_sweep(card_id: String, resolve: Callable) -> void:
	for owner_id in range(SEATS):
		for turn in range(SEATS):
			for counter_opponent in range(-1, SEATS):
				if counter_opponent == turn:
					continue
				# An isolated player's abilities are lost: nothing to sweep with.
				if counter_opponent >= 0 and owner_id not in [turn, counter_opponent]:
					continue
				var state := _swept_table(turn)
				if counter_opponent >= 0:
					state.current_phase = CardEnums.GamePhase.COUNTER
					state.counter_opponent_id = counter_opponent
				var handler := _handler(state)
				var card := Real.instance(card_id)
				await resolve.call(handler.get_effect(card), EffectContext.create(state, owner_id, card, handler))
				_assert_swept(state, range(SEATS) if counter_opponent < 0 else [turn, counter_opponent],
						"%s of seat %d, turn %d, counter opponent %d" % [card_id, owner_id, turn, counter_opponent])


func test_ebp01_033_destroys_every_players_battle_cards() -> void:
	await _assert_sweep("EBP01-033", func(effect: CardEffect, ctx: EffectContext) -> void: await effect.on_enter(ctx))


func test_esd03_002_destroys_every_players_low_rank_battle_cards() -> void:
	await _assert_sweep("ESD03-002", func(effect: CardEffect, ctx: EffectContext) -> void: await effect.on_enter(ctx))


func test_ebp01_004_destroys_every_players_battle_cards_at_zone_8() -> void:
	await _assert_sweep("EBP01-004",
			func(effect: CardEffect, ctx: EffectContext) -> void: await effect.on_monster_reached_zone(ctx, 8))


func test_ebp01_004_advanced_by_another_players_effect_destroys_every_players_battle_cards() -> void:
	# EBP05-067: advance your opponent's monster card to zone 8. In a counter
	# phase the isolated players' battle cards stay (AT-5.4.2).
	for pair: Array in _seat_pairs():
		for in_counter_phase: bool in [false, true]:
			var turn: int = pair[0]
			var holder: int = pair[1]
			var state := _swept_table(turn)
			state.players[holder].current_monster = Real.instance("EBP01-004")
			if in_counter_phase:
				state.current_phase = CardEnums.GamePhase.COUNTER
				state.counter_opponent_id = holder
			var handler := _handler(state)
			var hachiman := Real.instance("EBP05-067")
			var ctx := EffectContext.create(state, turn, hachiman, handler)
			ctx.name_opponent(state.players[holder])
			await handler.check_timing.run_effect(turn, hachiman,
					func() -> void: await handler.get_effect(hachiman).on_enter(ctx))
			await handler.check_timing.resolve()
			assert_int(state.players[holder].monster_zone).is_equal(8)
			_assert_swept(state, pair if in_counter_phase else range(SEATS),
					"turn player %d, EBP01-004 at seat %d, counter phase: %s" % [turn, holder, in_counter_phase])
@warning_ignore_restore("redundant_await")


# --- Compared with "the opponent's monster card" ---
# hunterdurbin/godzilla-sim-issue-tracker#211 row 14


func test_zone_comparisons_read_the_most_advanced_opponent_on_your_turn() -> void:
	# EBP04-016 (threat) and EBP04-017 (counter power): the zone number of
	# this card is equal to or greater than the opponent's monster card's.
	for holder in range(SEATS):
		for ahead in range(SEATS):
			var opts := {"current_player_id": holder}
			for pid in range(SEATS):
				opts["p%d" % pid] = {"monster_zone": 2}
			opts["p%d" % holder]["monster_zone"] = 4
			if ahead != holder:
				opts["p%d" % ahead]["monster_zone"] = 5
			var state := States.make_table(SEATS, opts)
			var queries := _handler(state).queries
			state.players[holder].current_monster = Real.instance("EBP04-016")
			assert_int(queries.get_threat_level_modifier(holder)).is_equal(3000 if ahead == holder else 0)
			state.players[holder].current_monster = Real.instance("EBP04-017")
			assert_int(queries.get_monster_cp_modifier(holder)).is_equal(5000 if ahead == holder else 0)


func test_ebp04_019_reads_the_most_advanced_opponent_on_your_turn() -> void:
	for ahead in [1, 2, 3]:
		var state := States.make_table(SEATS, {"p0": {"current_monster": Real.instance("EBP04-019"), "monster_zone": 4},
				"p%d" % ahead: {"monster_zone": 5}})
		for i in range(5):
			state.players[0].discard_pile.append(Cards.monster(1, 5000))
		var queries := _handler(state).queries
		assert_int(queries.get_threat_level_modifier(0)).is_equal(0)
		state.players[ahead].monster_zone = 4
		assert_int(queries.get_threat_level_modifier(0)).is_equal(10000)


# --- "By your opponent's effect" ---


func test_a_discard_by_an_opponents_effect_names_that_opponent() -> void:
	# JA 「相手の効果でこれを手札から捨てた時、相手の怪獣カードがエリア４～８にいるなら」:
	# the opponent whose effect discarded it, on any turn.
	for card_id: String in ["EBP01-059", "EBP04-052", "EBP05-038"]:
		for turn in range(SEATS):
			for causer in [1, 2, 3]:
				for advanced: bool in [true, false]:
					var opts := {"current_player_id": turn}
					for pid in range(1, SEATS):
						opts["p%d" % pid] = {"monster_zone": 4 if (pid == causer) == advanced else 2}
					var state := States.make_table(SEATS, opts)
					var card := Real.instance(card_id)
					state.players[0].hand.append(card)
					var input := ScriptedPlayerInput.new()
					input.answers = {"select_zone": [5]}
					var handler := _handler(state, input)
					await handler.check_timing.run_effect(causer, Cards.battle(1, 1000, "CAUSE"),
							func() -> void: await handler.discard_hand_to(0, 0))
					await handler.check_timing.resolve()
					assert_int(input.count_calls("select_zone")) \
							.override_failure_message("%s, turn %d, discarded by %d, its monster advanced: %s" % [
								card_id, turn, causer, advanced]) \
							.is_equal(1 if advanced else 0)


func test_ebp05_020_keeps_the_discard_pile_from_every_opponents_battle_cards() -> void:
	for causer in range(SEATS):
		var state := States.make_table(SEATS, {"p0": {"current_monster": Real.instance("EBP05-020")}})
		var handler := _handler(state)
		var prevented: Array = []
		await handler.check_timing.run_effect(causer, Cards.battle(1, 1000, "CAUSE"),
				func() -> void: prevented.append(not handler.queries.discard_return_preventer(0).is_empty()))
		assert_array(prevented).is_equal([causer != 0])

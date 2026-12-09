extends GdUnitTestSuite

## GameLog tokens for the engine/card notes that used to reach log_message as
## a host-translated String (hunterdurbin/godzilla-sim-issue-tracker#45): each
## renders its STR text in the viewer's locale, survives the JSON round-trip a
## multiplayer client sees, and is recorded by a GameSession replay.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const LogTokens := preload("res://tests/fixtures/log_tokens.gd")


func _tr(key: String) -> String:
	return TranslationServer.translate(key)


## Tokens reach a client as JSON (ints become floats).
func _json_round_trip(token: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(token))


func _label(base_id: String) -> String:
	return "❰%s❱" % GameLog.card_label(base_id)


func test_an_older_invade1_blocked_line_without_its_card_still_renders() -> void:
	assert_str(GameLog.render({"type": "invade1_blocked"})).is_equal(_tr("STR_AH_INVADE1_BLOCKED"))


func test_an_older_end_phase_draw_blocked_line_without_its_card_still_renders() -> void:
	assert_str(GameLog.render({"type": "end_phase_draw_blocked"})).is_equal(_tr("STR_AH_END_PHASE_DRAW_BLOCKED"))


func test_an_older_counter_prevented_line_without_its_card_still_renders() -> void:
	assert_str(GameLog.render_plain({"type": "counter_prevented", "player_id": 1}))\
			.is_equal("Counter PREVENTED — %s cannot be countered" % GameLog.player_name(1))


func test_invade1_blocked_names_the_blocking_card() -> void:
	var token := GameLog.invade1_blocked("EBP04-029_T_0")
	assert_str(str(token["type"])).is_equal("invade1_blocked")
	assert_str(GameLog.render_plain(token)).is_equal(
			"Invasion blocked: %s prevents using Invade 1 cards as cost." % _label("EBP04-029"))
	assert_str(GameLog.render_plain(_json_round_trip(token))).is_equal(GameLog.render_plain(token))


func test_end_phase_draw_blocked_names_the_blocking_card() -> void:
	var token := GameLog.end_phase_draw_blocked("EBP04-030_T_0")
	assert_str(str(token["type"])).is_equal("end_phase_draw_blocked")
	assert_str(GameLog.render_plain(token)).is_equal("%s blocked the End Phase draw." % _label("EBP04-030"))


func test_counter_prevented_names_the_preventing_card() -> void:
	var token := GameLog.counter_prevented(1, "EBP04-031_T_0")
	assert_str(GameLog.render_plain(token)).is_equal(
			"Counter PREVENTED by %s — %s cannot be countered" % [_label("EBP04-031"), GameLog.player_name(1)])


func test_an_older_replays_crawling_calamity_lines_still_render() -> void:
	# No longer written (MonsterMover logs the move); older replays keep them.
	assert_str(GameLog.render({"type": "crawling_calamity_blocked"})).is_equal(_tr("STR_EFF_EBP04_078_BLOCKED"))
	var token := {"type": "crawling_calamity_teleported", "from_zone": 4, "to_zone": 7}
	var expected := _tr("STR_EFF_EBP04_078_TELEPORT_FMT") % [4, 7]
	assert_str(GameLog.render(token)).is_equal(expected)
	assert_str(GameLog.render(_json_round_trip(token))).is_equal(expected)


func test_inherited_life_milestone_renders_each_milestone() -> void:
	for milestone: int in [15, 22, 30]:
		var token := GameLog.inherited_life_milestone(milestone)
		assert_str(str(token["type"])).is_equal("inherited_life_milestone")
		var expected := _tr("STR_EFF_EBP04_089_MILESTONE_%d" % milestone)
		assert_str(GameLog.render(token)).is_equal(expected)
		assert_str(GameLog.render(_json_round_trip(token))).is_equal(expected)


func test_engine_emits_invade1_blocked_token() -> void:
	# EBP04-029 on player 1 blocks player 0's Invade-1 cost.
	var state := States.make_state({
		"p0": {"hand": [Cards.battle(1, 5000, "COST", [], 1)], "monster_zone": 1},
		"p1": {"current_monster": Real.instance("EBP04-029")},
	})
	var session := States.make_session(state)
	var tokens: Array[Dictionary] = []
	session["effect_handler"].log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	await session["action_handler"].execute(CardEnums.ActionType.INVADE, {"hand_index": 0}, state)

	assert_int(state.players[0].monster_zone).is_equal(1)
	assert_array(LogTokens.entries(tokens)).contains([GameLog.invade1_blocked("EBP04-029_T_0")])


func test_engine_emits_end_phase_draw_blocked_token() -> void:
	# EBP04-030 (player 1's monster) stops player 0 drawing in the End Phase.
	var deck: Array = []
	for i in range(5):
		deck.append(Cards.battle(1))
	var state := States.make_state({
		"p0": {"hand": [Cards.battle(1)], "main_deck": deck},
		"p1": {"current_monster": Real.instance("EBP04-030")},
	})
	var session := States.make_session(state)
	var tokens: Array[Dictionary] = []
	session["effect_handler"].log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	session["action_handler"].execute_end_phase_draw(state)

	assert_int(state.players[0].hand.size()).is_equal(1)
	assert_array(LogTokens.entries(tokens)).contains([GameLog.end_phase_draw_blocked("EBP04-030_T_0")])


func test_game_session_replay_keeps_invade1_blocked_line() -> void:
	var state := States.make_state({
		"p0": {"hand": [Cards.battle(1, 5000, "COST", [], 1)], "monster_zone": 1},
		"p1": {"current_monster": Real.instance("EBP04-029")},
	})
	var tm := States.make_turn_manager(state)
	# GameSession._ready checks its scene contract (GameBoard parent,
	# MultiplayerSync child); satisfy it so the test runs clean.
	var board: Node = auto_free(Node.new())
	board.name = "GameBoard"
	var game_session := GameSession.new()
	var sync := Node.new()
	sync.name = "MultiplayerSync"
	game_session.add_child(sync)
	board.add_child(game_session)
	add_child(board)
	game_session.turn_manager = tm
	game_session.events = tm.events
	var recorder := game_session.setup_replay_recorder(false)

	await tm.action_handler.execute(CardEnums.ActionType.INVADE, {"hand_index": 0}, state)

	var replay := recorder.finish(-1, "", 0)
	var lines: Array = []
	for snap: Dictionary in replay.snapshots:
		lines.append_array(snap.get("log_lines", []))
	assert_array(LogTokens.entries(lines)).contains([GameLog.invade1_blocked("EBP04-029_T_0")])
	game_session.turn_manager = null
	tm.teardown()


## A counter by player 1 against player 0's monster `monster` (player 1
## has no battle cards: 0 counter power), with its log tokens.
func _counter_tokens(monster: Dictionary, arrange: Callable = Callable()) -> Dictionary:
	var state := States.make_state({"current_player_id": 1, "p0": {"current_monster": monster}})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var session := States.make_session(state)
	var tokens: Array[Dictionary] = []
	if arrange.is_valid():
		await arrange.call(session["effect_handler"], state)
	session["effect_handler"].log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	await session["action_handler"].resolve_counter(state)
	return {"state": state, "tokens": tokens}


func test_engine_names_the_printed_counter_preventer() -> void:
	# EBP04-031: the opponent's zones hold 1 or fewer battle cards.
	var r: Dictionary = await _counter_tokens(Real.instance("EBP04-031"))
	assert_array(LogTokens.entries(r["tokens"])).contains([GameLog.counter_prevented(0, "EBP04-031_T_0")])
	# The preventer did not move: its chip outlines it where it is (LogPlaces).
	var line: Dictionary = (r["tokens"] as Array).filter(func(t: Dictionary) -> bool:
		return t.get("type") == "counter_prevented")[0]
	var place: Dictionary = line.get(LogPlace.KEY_PLACES, {}).get("card_id", {})
	assert_bool(place.has(LogPlace.KEY_AT)).is_true()
	assert_bool(place.has(LogPlace.KEY_ORIGIN)).is_false()


func test_engine_names_the_lasting_modifier_that_prevents_the_counter() -> void:
	# A lasting modifier (EBP04-014's kind) names the card whose ability
	# applied it, not the monster it sits on.
	var monster := Cards.monster(2, 5000, [CardEnums.CardTrait.GODZILLA], "MON")
	var grant := func(handler: EffectHandler, _state: GameState) -> void:
		await handler.check_timing.run_effect(0, Cards.battle(1, 5000, "GRANT"), func() -> void:
			handler.lasting_modifier.apply(0, monster, LastingModifier.Stat.COUNTER_PREVENTION, 30000,
					LastingModifier.Duration.END_OF_TURN))
	var r: Dictionary = await _counter_tokens(monster, grant)
	assert_array(LogTokens.entries(r["tokens"])).contains([GameLog.counter_prevented(0, "GRANT")])


func test_asking_the_named_block_queries_logs_nothing() -> void:
	# The board and the bots ask them hypothetically; only the engine site
	# that applies the block logs it.
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("EBP04-031")},
		"p1": {"current_monster": Real.instance("EBP04-030"), "zone_cards": {2: Real.instance("EBP04-029")}},
	})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	var q := handler.queries
	assert_str(str(q.counter_preventer(0, 0).get("id", ""))).is_equal("EBP04-031_T_0")
	assert_bool(q.is_counter_prevented(0, 0)).is_true()
	assert_str(str(q.opponent_end_phase_draw_blocker(0).get("id", ""))).is_equal("EBP04-030_T_0")
	assert_bool(q.is_opponent_end_phase_draw_blocked(0)).is_true()
	assert_str(str(q.invade1_cost_blocker(0).get("id", ""))).is_equal("EBP04-029_T_0")
	assert_bool(q.is_invade1_cost_blocked(0)).is_true()
	assert_array(tokens).is_empty()


func test_an_effect_draw_the_end_phase_block_stops_names_the_card() -> void:
	# Q518: EBP04-030 blocks effect draws in the End Phase too.
	var state := States.make_state({"p0": {"main_deck": [Cards.battle(1)]},
		"p1": {"current_monster": Real.instance("EBP04-030")}})
	state.current_phase = CardEnums.GamePhase.END
	var session := States.make_session(state)
	var tokens: Array[Dictionary] = []
	session["effect_handler"].log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	session["effect_handler"].draw_cards(0, 1)
	assert_array(LogTokens.entries(tokens)).contains([GameLog.end_phase_draw_blocked("EBP04-030_T_0")])

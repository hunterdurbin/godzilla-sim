extends GdUnitTestSuite

## A save made at one of the three pauses that follow a phase's work ("Main
## Phase", "End Phase", "Next Turn") goes on from there when it loads: no
## step runs twice and none is skipped
## (hunterdurbin/godzilla-sim-issue-tracker#417). Each case plays the match
## on and the loaded save beside it, and compares them.
##
## The serializer resolves cards by id through CardData, so the cards are
## real ones (tests/README.md § Fixture policy, save/load suites).

const Real := preload("res://tests/fixtures/real_cards.gd")

const MONSTER := "ESD01-001" # rank 1, threat 6000
const HIGHER_RANKS: Array[String] = ["ESD01-002", "ESD01-003"]
const BATTLE := "ESD02-013" # vanilla, 13000 counter power
const STRATEGY := "ESD02-014"
## Runs the case's effect (_match) in place of its own script.
const CARRIER := "EBP03-039"

const MAIN := "STR_PHASE_MAIN"
const END := "STR_PHASE_END"
const NEXT_TURN := "STR_STEP_NEXT_TURN"


## Acts at every phase's beginning, at the turn's end (7.5.5) and at 7.2.5
## for the strategy 7.2.3 cleared: each gain shows in the state, and one that
## ran twice, was lost or was wiped tells the two matches apart.
class ActsInEveryPhase:
	extends CardEffect

	func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)

	func on_phase_end(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)

	func on_strategy_discarded(ctx: EffectContext, _strategy_card: Dictionary) -> void:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 2)


class WinsAtTurnEnd:
	extends CardEffect

	func on_phase_end(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		ctx.effect_handler.win_game(ctx.owner.player_id, "TEST")


## A match whose phase confirmations stay open until the test answers them;
## a countered monster ranks up at once.
class Playing:
	extends RefCounted
	var tm := TurnManager.new()
	var pin := SignalPlayerInput.new()
	var prompts: Array[String] = []
	var heard: Array[String] = []
	var counters: int = 0

	var recorder: ReplayRecorder = null

	func _init(save: Dictionary, effect: CardEffect, end_phases: Array, record: bool) -> void:
		pin.confirmation_requested.connect(func(_seat: int, text: String, _s: String) -> void: prompts.append(text))
		pin.monster_rankup_requested.connect(func(seat: int, _m: Array[Dictionary], _v: Array[int], _t: String) -> void:
			pin.resolve_monster_rankup(seat, 0))
		tm.player_input = pin
		tm.setup_from_save(save)
		var path: String = CardData.get_card_by_id(CARRIER)["effect_script"]
		tm.effect_handler.registry.register_for_test(path, effect,
				["on_phase_start", "on_phase_end", "on_strategy_discarded"],
				{"on_phase_end": end_phases.map(func(phase: int) -> Dictionary: return {"phase": phase})})
		tm.phase_started.connect(func(phase: CardEnums.GamePhase) -> void: heard.append("phase %d" % phase))
		tm.sub_phase_changed.connect(func(sub: int) -> void: heard.append("sub %d" % sub))
		tm.phase_ended.connect(func(phase: CardEnums.GamePhase) -> void: heard.append("end %d" % phase))
		tm.events.counter_succeeded.connect(func(_seat: int, _cp: int, _t: int, _rt: int, _et: int) -> void: counters += 1)
		if record:
			recorder = ReplayRecorder.new()
			recorder.start(state(), 1, "solo", "", [] as Array[String], Engine.get_main_loop() as SceneTree)
			tm.sub_phase_changed.connect(recorder.on_phase_boundary)
		tm.resume_game()

	func state() -> GameState:
		return tm.game_state

	## Confirm, and pass each main phase, until the pause that reads `prompt`.
	func play_to(prompt: String) -> bool:
		for i in range(40):
			if pin.pending_kinds() == ["confirmation"] and prompts[-1] == prompt:
				return true
			if not step():
				return false
		return false

	## Confirm until a seat may act.
	func play_to_action() -> bool:
		for i in range(40):
			if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
				return true
			if not step():
				return false
		return false

	func step() -> bool:
		if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			tm.submit_action(CardEnums.ActionType.PASS)
		elif pin.pending_kinds() == ["confirmation"]:
			pin.resolve_confirmation(state().current_player_id)
		else:
			return false
		return true

	## Everything a save holds, bar its time stamp.
	func snapshot() -> Dictionary:
		var data := GameSerializer.serialize_game_state(state(), 0, "solo", "", [] as Array[String])
		data.erase("timestamp")
		return data


var _open: Array[Playing] = []


func after_test() -> void:
	for playing in _open:
		playing.tm.teardown()
	_open.clear()


func _playing(save: Dictionary, effect: CardEffect = null, end_phases: Array = [CardEnums.GamePhase.END],
		record: bool = false) -> Playing:
	var playing := Playing.new(save, effect if effect else ActsInEveryPhase.new(), end_phases, record)
	_open.append(playing)
	return playing


## The save as a file holds it: through JSON, where ints come back floats.
func _save(playing: Playing) -> Dictionary:
	return JSON.parse_string(JSON.stringify(GameSerializer.serialize_game_state(
			playing.state(), 0, "solo", "", [] as Array[String])))


## Seat 0's turn 3 before its start phase: it has a strategy to clear, the
## carrier, and a battle card that counters seat 1's monster every time.
func _turn_start(seats: int) -> Dictionary:
	var state := GameState.new(seats, GameState.Table.HEAD_TO_HEAD if seats == 2 else GameState.Table.ALL_TOGETHER)
	state.turn_number = 3
	for pid in range(seats):
		var p := state.players[pid]
		p.current_monster = Real.instance(MONSTER, pid)
		p.monster_zone = 6 if pid == 1 else 2
		for id in HIGHER_RANKS:
			p.monster_deck.append(Real.instance(id, pid))
		for i in range(40):
			p.main_deck.append(Real.instance(BATTLE, 100 * pid + i))
	var p0 := state.players[0]
	p0.push_zone_card(4, Real.instance(BATTLE, 900))
	p0.push_zone_card(5, Real.instance(CARRIER, 901))
	p0.strategy_zones[0] = Real.instance(STRATEGY, 902)
	return JSON.parse_string(JSON.stringify(GameSerializer.serialize_game_state(
			state, 0, "solo", "", [] as Array[String])))



func test_a_save_at_the_pause_goes_on_from_it(seats: int, pause: String, _test_parameters := [
		[2, MAIN], [2, END], [2, NEXT_TURN], [3, MAIN], [3, END], [3, NEXT_TURN],
		[4, MAIN], [4, END], [4, NEXT_TURN]]) -> void:
	var live := _playing(_turn_start(seats))
	assert_bool(live.play_to(pause)).is_true()
	assert_bool(live.tm.can_save()).is_true()

	var loaded := _playing(_save(live))

	# At the same pause, on the same board, with nothing done yet.
	assert_array(loaded.prompts).is_equal([pause])
	assert_dict(loaded.snapshot()).is_equal(live.snapshot())
	assert_bool(loaded.tm.can_save()).is_true()
	# The board hears the phase and sub-phase it is in, and no phase's end.
	assert_array(loaded.heard).is_equal(["phase %d" % live.state().current_phase,
			"sub %d" % live.state().current_sub_phase])

	# Then the same steps, to the same board, main phase by main phase.
	for i in range(2):
		var from := live.prompts.size()
		var loaded_from := loaded.prompts.size()
		assert_bool(live.play_to_action()).is_true()
		assert_bool(loaded.play_to_action()).is_true()
		assert_array(loaded.prompts.slice(loaded_from)).is_equal(live.prompts.slice(from))
		assert_dict(loaded.snapshot()).is_equal(live.snapshot())
		live.step()
		loaded.step()


## [seat 0's Rage and hand size, seat 1's monster zone and rank].
func _outcome(playing: Playing) -> Array:
	var p0 := playing.state().players[0]
	var p1 := playing.state().players[1]
	return [p0.rage, p0.hand.size(), p1.monster_zone, int(p1.current_monster["rank"])]


## Why such a save says that the work is done. One made before it did can't
## be told from any other save and still runs the sub-phase twice.
func test_only_an_older_save_at_the_pause_repeats_the_step(pause: String, at_pause: Array, repeated: Array,
		_test_parameters := [
		[MAIN, [2, 2, 6, 1], [0, 2, 6, 1]], # the Rage gained at 7.2.5, after "Reset Rage", is lost
		[END, [2, 4, 5, 2], [2, 4, 5, 3]], # countered twice (5.15.1)
		[NEXT_TURN, [2, 6, 5, 2], [2, 7, 5, 2]]]) -> void: # two "at the end of the turn" draws
	var live := _playing(_turn_start(2))
	assert_bool(live.play_to(pause)).is_true()
	assert_array(_outcome(live)).is_equal(at_pause)

	var loaded := _playing(_save(live))
	assert_bool(loaded.play_to(pause)).is_true()
	assert_array(_outcome(loaded)).is_equal(at_pause)
	assert_int(loaded.counters).is_equal(0)

	var older := _save(live)
	older.erase("sub_phase_done")
	var reloaded := _playing(older)
	assert_bool(reloaded.play_to(pause)).is_true()
	assert_array(_outcome(reloaded)).is_equal(repeated)


## A save holds no ability that waits in standby for the next phase.
func test_not_while_an_ability_waits_for_the_next_phase(phase: CardEnums.GamePhase, pause: String,
		_test_parameters := [[CardEnums.GamePhase.START, MAIN], [CardEnums.GamePhase.COUNTER, END]]) -> void:
	var live := _playing(_turn_start(2), null, [phase])
	assert_bool(live.play_to(pause)).is_true()
	assert_bool(live.tm.effect_handler.check_timing.has_pending()).is_true()
	assert_bool(live.tm.can_save()).is_false()
	live.tm.concede(0) # it never resolves now, and a load would lose it
	assert_bool(live.tm.can_save()).is_false()
	live.pin.resolve_confirmation(0)
	assert_bool(live.tm.can_save()).is_false()


## A save does not record that the match ended: it loads at the pause.
func test_a_match_conceded_at_the_pause_loads_at_it(seats: int, pause: String, _test_parameters := [
		[2, MAIN], [2, END], [2, NEXT_TURN], [3, MAIN], [3, END], [3, NEXT_TURN]]) -> void:
	var live := _playing(_turn_start(seats))
	assert_bool(live.play_to(pause)).is_true()
	var saved_board := live.snapshot()
	live.tm.concede(0)
	assert_bool(live.tm.can_save()).is_true()
	assert_dict(live.snapshot()).is_equal(saved_board)

	var loaded := _playing(_save(live))
	assert_array(loaded.prompts).is_equal([pause])
	assert_dict(loaded.snapshot()).is_equal(saved_board)
	assert_int(loaded.counters).is_equal(0)
	assert_bool(loaded.play_to_action()).is_true()

	# The pause's confirmation answered after the concession changes nothing.
	live.pin.resolve_confirmation(0)
	assert_bool(live.tm.can_save()).is_true()
	assert_dict(live.snapshot()).is_equal(saved_board)


## Every save made anywhere else is as it was: the key is there only where it
## says something.
func test_only_a_save_at_such_a_pause_carries_the_key() -> void:
	var live := _playing(_turn_start(2))
	var with_key: Array[String] = []
	for i in range(12):
		var data := _save(live)
		if live.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			assert_bool(data.has("sub_phase_done")).is_false()
		elif data.has("sub_phase_done"):
			assert_bool(data["sub_phase_done"]).is_true()
			with_key.append(live.prompts[-1])
		live.step()
	assert_array(with_key).is_equal([MAIN, END, NEXT_TURN])


## Play From Here starts at a sub-phase's entry: the step of a replay that a
## load at the pause records first is not one.
func test_a_load_at_the_pause_records_no_play_from_here_step() -> void:
	var live := _playing(_turn_start(2))
	assert_bool(live.play_to(END)).is_true()
	var loaded := _playing(_save(live), null, [CardEnums.GamePhase.END], true)
	assert_bool(loaded.play_to_action()).is_true()
	var steps: Array = []
	var replay := loaded.recorder.finish(0, "TEST", 0)
	for snap: Dictionary in replay.snapshots.slice(0, 2):
		steps.append([int(snap["phase"]), int(snap["sub_phase"]), snap["is_boundary"]])
	assert_array(steps).is_equal([[CardEnums.GamePhase.COUNTER, 1, false], [CardEnums.GamePhase.END, 0, true]])


## An ability that wins its owner the game during the phase's work: nothing is
## asked at the pause, and the ended match can be saved.
func test_a_match_won_before_the_pause_asks_nothing_there() -> void:
	var live := _playing(_turn_start(2), WinsAtTurnEnd.new())
	assert_bool(live.play_to("STR_GB_PHASE_SUB_ADVANCE")).is_true()
	assert_bool(live.play_to(NEXT_TURN)).is_false()
	assert_bool(live.tm.is_game_over).is_true()
	assert_array(live.pin.pending_kinds()).is_empty()
	assert_bool(live.tm.can_save()).is_true()


## Without the key, as every older save: the saved sub-phase runs from its
## entry. The same for a key that is not true, or names a sub-phase no pause
## follows.
func test_a_save_without_a_usable_key_runs_the_sub_phase_from_its_entry(key: Variant, phase: CardEnums.GamePhase,
		sub: int, _test_parameters := [
		[null, CardEnums.GamePhase.COUNTER, 1], [false, CardEnums.GamePhase.COUNTER, 1],
		["true", CardEnums.GamePhase.COUNTER, 1], [1, CardEnums.GamePhase.COUNTER, 1],
		[[true], CardEnums.GamePhase.COUNTER, 1], [{"a": 1}, CardEnums.GamePhase.COUNTER, 1],
		[true, CardEnums.GamePhase.COUNTER, 0], [true, CardEnums.GamePhase.START, 1],
		[true, CardEnums.GamePhase.MAIN, 0], [true, CardEnums.GamePhase.MAIN, 1],
		[true, CardEnums.GamePhase.END, 1]]) -> void:
	var save := _turn_start(2)
	save["current_phase"] = phase
	save["current_sub_phase"] = sub
	var plain := _playing(save.duplicate(true))
	if key != null:
		save["sub_phase_done"] = key
	var loaded := _playing(JSON.parse_string(JSON.stringify(save)))
	for playing: Playing in [plain, loaded]:
		assert_bool(playing.play_to_action()).is_true()
	assert_array(plain.heard.slice(0, 2)).is_equal(["phase %d" % phase, "sub %d" % sub])
	assert_array(loaded.heard).is_equal(plain.heard)
	assert_array(loaded.prompts).is_equal(plain.prompts)
	assert_dict(loaded.snapshot()).is_equal(plain.snapshot())

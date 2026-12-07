extends GdUnitTestSuite

## Conditions a card body used to re-check now sit in the card's declared keys
## (hunterdurbin/godzilla-sim-issue-tracker#116, part of
## hunterdurbin/godzilla-sim-issue-tracker#112 rows 2, 9, 10):
## the ability does not trigger at all, instead of entering standby and doing
## nothing. Each case asks the real card through the gate (matching and
## non-matching event) and through the dispatcher (the queue holds no
## do-nothing entry).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const MAIN := CardEnums.GamePhase.MAIN


func _handler(state: GameState) -> EffectHandler:
	return States.make_session(state, ScriptedPlayerInput.new())["effect_handler"]


func _queued(handler: EffectHandler) -> int:
	return (handler.check_timing.get("_pending") as Array).size()


func _gate_count(handler: EffectHandler, card: Dictionary, event: TriggerEvent) -> int:
	return handler.dispatcher.gate.matches(card, event).size()


## Turn player `turn_player` is on the clock; the card sits in player 0's zone `zone_idx`.
func _board(card: Dictionary, turn_player: int, zone_idx: int = 2) -> GameState:
	return States.make_state({"current_player_id": turn_player,
		"p0": {"zone_cards": {zone_idx: card}}})


# --- <Your Turn> (own_turn): EBP01-015, EBP05-007, EFC01-005, ESD01-012 ---


func test_ebp01_015_enters_only_on_your_turn() -> void:
	var card := Real.instance("EBP01-015")
	var mine := _handler(_board(card, 0))
	mine.dispatcher.trigger_enter(0, card)
	var theirs := _handler(_board(card, 1))
	theirs.dispatcher.trigger_enter(0, card)

	assert_int(_queued(mine)).is_equal(1)
	assert_int(_queued(theirs)).is_equal(0)


func test_ebp01_015_gate_matches_own_turn_only() -> void:
	var card := Real.instance("EBP01-015")
	var handler := _handler(_board(card, 0))
	var own := TriggerEvent.new("on_enter").for_master(0).in_turn(0, MAIN).from_effect(false)
	var other := TriggerEvent.new("on_enter").for_master(0).in_turn(1, MAIN).from_effect(false)

	assert_int(_gate_count(handler, card, own)).is_equal(1)
	assert_int(_gate_count(handler, card, other)).is_equal(0)


func test_ebp05_007_advances_only_on_your_turn() -> void:
	var card := Real.instance("EBP05-007")
	var mine := _handler(_board(card, 0))
	mine.dispatcher.trigger_monster_advance(0, 1, 2)
	var theirs := _handler(_board(card, 1))
	theirs.dispatcher.trigger_monster_advance(0, 1, 2)

	assert_int(_queued(mine)).is_equal(1)
	assert_int(_queued(theirs)).is_equal(0)


func test_ebp05_007_gate_matches_own_turn_only() -> void:
	var card := Real.instance("EBP05-007")
	var handler := _handler(_board(card, 0))

	assert_int(_gate_count(handler, card, TriggerEvent.new("on_monster_advance").for_master(0).in_turn(0, MAIN))).is_equal(1)
	assert_int(_gate_count(handler, card, TriggerEvent.new("on_monster_advance").for_master(0).in_turn(1, MAIN))).is_equal(0)


func test_efc01_005_triggers_only_on_your_turn() -> void:
	var card := Real.instance("EFC01-005")
	var mine := _handler(States.make_state({"current_player_id": 0, "p0": {"strategy_zones": [card]}}))
	mine.dispatcher.trigger_monster_played(0, {}, Cards.monster())
	var theirs := _handler(States.make_state({"current_player_id": 1, "p0": {"strategy_zones": [card]}}))
	theirs.dispatcher.trigger_monster_played(0, {}, Cards.monster())

	assert_int(_queued(mine)).is_equal(1)
	assert_int(_queued(theirs)).is_equal(0)


func test_efc01_005_gate_matches_own_turn_only() -> void:
	var card := Real.instance("EFC01-005")
	var handler := _handler(States.make_state({"p0": {"strategy_zones": [card]}}))

	assert_int(_gate_count(handler, card, TriggerEvent.new("on_monster_played").for_master(0).in_turn(0, MAIN))).is_equal(1)
	assert_int(_gate_count(handler, card, TriggerEvent.new("on_monster_played").for_master(0).in_turn(1, MAIN))).is_equal(0)


func test_esd01_012_triggers_only_on_your_turn() -> void:
	var card := Real.instance("ESD01-012")
	var mine := _handler(_board(card, 0))
	mine.dispatcher.trigger_monster_played(0, {}, Cards.monster())
	var theirs := _handler(_board(card, 1))
	theirs.dispatcher.trigger_monster_played(0, {}, Cards.monster())

	assert_int(_queued(mine)).is_equal(1)
	assert_int(_queued(theirs)).is_equal(0)


func test_esd01_012_gate_matches_own_turn_only() -> void:
	var card := Real.instance("ESD01-012")
	var handler := _handler(_board(card, 0))

	assert_int(_gate_count(handler, card, TriggerEvent.new("on_monster_played").for_master(0).in_turn(0, MAIN))).is_equal(1)
	assert_int(_gate_count(handler, card, TriggerEvent.new("on_monster_played").for_master(0).in_turn(1, MAIN))).is_equal(0)


# --- EBP03-036: played_from_hand ---


func test_ebp03_036_enters_only_when_played_from_hand() -> void:
	var card := Real.instance("EBP03-036")
	var from_hand := _handler(_board(card, 0, 7))
	from_hand.dispatcher.trigger_enter(0, card, false)
	var by_effect := _handler(_board(card, 0, 7))
	by_effect.dispatcher.trigger_enter(0, card, true)

	assert_int(_queued(from_hand)).is_equal(1)
	assert_int(_queued(by_effect)).is_equal(0)


func test_ebp03_036_gate_matches_hand_plays_only() -> void:
	var card := Real.instance("EBP03-036")
	var handler := _handler(_board(card, 0, 7))

	assert_int(_gate_count(handler, card, TriggerEvent.new("on_enter").for_master(0).in_turn(0, MAIN).from_effect(false))).is_equal(1)
	assert_int(_gate_count(handler, card, TriggerEvent.new("on_enter").for_master(0).in_turn(0, MAIN).from_effect(true))).is_equal(0)


# --- EBP04-050: invaded_by_opponent (whose monster invaded) ---


func test_ebp04_050_triggers_only_when_your_monster_invades() -> void:
	var card := Real.instance("EBP04-050")
	var handler := _handler(_board(card, 0, 7))
	var mine := TriggerEvent.new("on_invasion_observed").for_master(0).in_turn(0, MAIN).by_player(0)
	var theirs := TriggerEvent.new("on_invasion_observed").for_master(0).in_turn(0, MAIN).by_player(1)

	assert_int(_gate_count(handler, card, mine)).is_equal(1)
	assert_int(_gate_count(handler, card, theirs)).is_equal(0)


func test_ebp04_050_triggers_on_the_opponents_turn_when_your_monster_invades() -> void:
	# The key is "invaded_by_opponent": false, not "own_turn": an invasion of
	# the master's monster passes the gate whoever's turn the event carries.
	var card := Real.instance("EBP04-050")
	var handler := _handler(_board(card, 1, 7))
	var event := TriggerEvent.new("on_invasion_observed").for_master(0).in_turn(1, MAIN).by_player(0)

	assert_int(_gate_count(handler, card, event)).is_equal(1)


# Q582 (EBP04-050): 【When Invading】 does not trigger from End Phase advancement
# or card effects, so an invasion only happens in its controller's invasion
# step. An invasion on the opponent's turn cannot happen in play, but the gate
# still accepts such an event (pinned by the test above), because the
# declaration carries no own_turn key (#117).
func test_ebp04_050_declares_no_own_turn_key() -> void:
	var script: GDScript = load("res://scripts/effects/ebp04/ebp04_050.gd")
	var declared: Array = script.get_script_constant_map()["ON_INVASION_OBSERVED_ABILITIES"]

	assert_int(declared.size()).is_equal(1)
	assert_bool((declared[0] as Dictionary).has("own_turn")).is_false()
	assert_dict(declared[0]).is_equal({"invaded_by_opponent": false})


func test_ebp04_050_queues_nothing_when_the_opponent_invades() -> void:
	var card := Real.instance("EBP04-050")
	var mine := _handler(_board(card, 0, 7))
	mine.dispatcher.trigger_invasion_observed(0, 1, 2)
	var theirs := _handler(_board(card, 0, 7))
	theirs.dispatcher.trigger_invasion_observed(1, 1, 2)

	assert_int(_queued(mine)).is_equal(1)
	assert_int(_queued(theirs)).is_equal(0)


# --- EBP05-059: subject_trait (the discarded card's trait) ---


func test_ebp05_059_triggers_only_for_a_destoroyah_card() -> void:
	var card := Real.instance("EBP05-059")
	var handler := _handler(States.make_state({"current_player_id": 1, "p0": {"strategy_zones": [card]}}))
	var desto := Cards.battle(7, 7000, "DESTO", [CardEnums.CardTrait.DESTOROYAH])
	var other := Cards.battle(2, 2000, "OTHER")
	var event := func(subject: Dictionary) -> TriggerEvent:
		return TriggerEvent.new("on_hand_card_discarded").for_master(0).in_turn(1, MAIN) \
				.about(subject).caused_by(1)

	assert_int(_gate_count(handler, card, event.call(desto))).is_equal(1)
	assert_int(_gate_count(handler, card, event.call(other))).is_equal(0)

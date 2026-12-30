extends GdUnitTestSuite

## FlightQueue on real PlayerBoards: field moves — a Move, a monster's
## advance step by step, stacks placed under a strategy card, and the
## victory step into the opponent's (mirrored) zone 8
## (hunterdurbin/godzilla-sim-issue-tracker#246). A stack flies as one card;
## the card at the destination stays hidden until it lands
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 11), whether the state
## applies before the flight (host) or after it (client). The flying cards
## are read on the stage (`BoardReads.stand_ins`): a zone's place stands a
## card in when its flight is queued and hands it over as it takes off.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const FlightTrack := preload("res://tests/fixtures/flight_track.gd")
const BoardReads := preload("res://tests/fixtures/board_reads.gd")

const BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
"""

var _root: Control
var _queue: FlightQueue
var _seats: Array[Control] = []


func before_test() -> void:
	var script := GDScript.new()
	script.source_code = BOARD_SOURCE
	script.reload()
	_root = auto_free(Control.new())
	_root.set_script(script)
	_root.name = "GameBoard"
	_root.size = Vector2(1600, 1200)
	var session := GameSession.new()
	session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	_root.add_child(session)
	_seats.clear()
	for pid in range(2):
		var pb: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
		pb.player_id = pid
		pb.is_mirrored = pid == 1
		pb.size = Vector2(1200, 400)
		pb.position = Vector2(0, 420 * (1 - pid))
		var hand: CardManager = load("res://scenes/cards/CardManager.tscn").instantiate()
		_root.add_child(hand)
		pb.hand_manager = hand
		_root.add_child(pb)
		_root.player_boards.append(pb)
		_seats.append(pb)
	_queue = FlightQueue.new()
	_queue.name = "FlightQueue"
	_root.add_child(_queue)
	add_child(_root)
	_queue.speed_override = 4.0


func after_test() -> void:
	_queue.clear()


func _player(seat: int, opts: Dictionary) -> PlayerState:
	return States.make_state({"p%d" % seat: opts}).players[seat]


func _flight(ids: Array, from: Dictionary, to: Dictionary, cause: String, group: int) -> Dictionary:
	return CardFlight.make(ids, from, to, cause, group)


func _zone(side: int, i: int) -> Dictionary:
	return LogPlace.location(side, LogPlace.AREA_ZONE, i)


func _monster(side: int, i: int) -> Dictionary:
	return LogPlace.location(side, LogPlace.AREA_MONSTER, i)


func _zone_card(seat: int, i: int) -> Control:
	return _seats[seat].zone_slots[i].get_card()


func _shown(card: Control) -> bool:
	return is_instance_valid(card) and card.modulate.a > 0.5


## The flying cards on the stage.
func _standing() -> Array[Control]:
	return BoardReads.stand_ins(_root)


func test_a_host_move_hides_the_moved_card_until_it_lands() -> void:
	_seats[0].sync_to_state(_player(0, {"monster_zone": 8, "zone_cards": {1: Cards.battle(1, 1000, "A")}}))
	await get_tree().process_frame
	var from_rect: Rect2 = _seats[0].zone_slots[1].get_global_rect()

	# Host order: the board syncs as the engine mutates, then the flight comes.
	_seats[0].sync_to_state(_player(0, {"monster_zone": 8, "zone_cards": {4: Cards.battle(1, 1000, "A")}}))
	_queue.enqueue(_flight(["A"], _zone(0, 1), _zone(0, 4), CardFlight.CAUSE_MOVE, 1))

	assert_bool(_shown(_zone_card(0, 4))).is_false()
	assert_int(_standing().size()).is_equal(1)
	if _standing().size() != 1:
		return
	var track := FlightTrack.new(_standing().front())
	assert_vector(track.origins.front()).is_equal_approx(track.fitted(from_rect), Vector2(2, 2))
	await _drained()
	assert_bool(track.landed).override_failure_message("it never landed").is_true()
	assert_vector(track.last_origin).is_equal_approx(
			track.fitted(_seats[0].zone_slots[4].get_global_rect()), Vector2(2, 2))
	assert_bool(_shown(_zone_card(0, 4))).is_true()
	assert_int(_standing().size()).is_equal(0)


func test_a_client_move_hides_a_card_whose_state_applies_after_the_flight() -> void:
	_seats[1].sync_to_state(_player(1, {"monster_zone": 8, "zone_cards": {0: Cards.battle(1, 1000, "B")}}))
	await get_tree().process_frame

	_queue.enqueue_all([_flight(["B"], _zone(1, 0), _zone(1, 2), CardFlight.CAUSE_MOVE, 1)] as Array[Dictionary])
	_seats[1].sync_to_state(_player(1, {"monster_zone": 8, "zone_cards": {2: Cards.battle(1, 1000, "B")}}))

	assert_bool(_shown(_zone_card(1, 2))).is_false()
	await _drained()
	assert_bool(_shown(_zone_card(1, 2))).is_true()


func test_a_stack_flies_as_one_card() -> void:
	var state := _player(0, {"monster_zone": 8, "zone_cards": {3: Cards.battle(1, 1000, "TOP")}})
	state.add_card_under_zone(3, Cards.battle(1, 1000, "UNDER"))
	_seats[0].sync_to_state(state)
	_queue.enqueue(_flight(["TOP", "UNDER"], _zone(0, 1), _zone(0, 3), CardFlight.CAUSE_MOVE, 1))

	assert_int(_standing().size()).is_equal(1)
	await _drained()
	assert_bool(_shown(_zone_card(0, 3))).is_true()


func test_a_multi_zone_advance_plays_one_step_per_zone() -> void:
	_seats[0].sync_to_state(_player(0, {"monster_zone": 6}))
	await get_tree().process_frame
	var monster: Control = _seats[0].monster_card
	for z in range(2, 5): # zones 3→4, 4→5, 5→6 (indices 2→3, 3→4, 4→5)
		_queue.enqueue(_flight(["T-MON"], _monster(0, z), _monster(0, z + 1), CardFlight.CAUSE_ADVANCE, 10 + z))

	assert_bool(_shown(monster)).is_false()
	# One stand-in flies every step: its stops are read from the path it was
	# put along, not from the frames seen
	# (hunterdurbin/godzilla-sim-issue-tracker#299).
	var track: FlightTrack = null
	for _i in range(480):
		if not _queue.is_busy():
			break
		assert_int(_standing().size()).is_less_equal(1)
		if track == null and _standing().size() == 1:
			track = FlightTrack.new(_standing().front())
		await get_tree().process_frame
	assert_object(track).override_failure_message("nothing flew").is_not_null()
	if track == null:
		return
	var stops: Array[int] = []
	for z in range(2, 6):
		if track.stood_fitted_in(_seats[0].zone_slots[z].get_global_rect()):
			stops.append(z)
	assert_array(stops).contains_exactly([2, 3, 4, 5])
	assert_vector(track.last_origin).is_equal_approx(
			track.fitted(_seats[0].zone_slots[5].get_global_rect()), Vector2(2, 2))
	assert_bool(_shown(monster)).is_true()


func test_stacks_placed_under_a_strategy_card_fly_one_card_per_stack() -> void:
	var crystal := Cards.strategy(5, "CRYSTAL")
	_seats[0].sync_to_state(_player(0, {"monster_zone": 8, "strategy_zones": [crystal]}))
	await get_tree().process_frame
	# Host order: the stacks are under it in the state before they fly.
	var placed := _player(0, {"monster_zone": 8, "strategy_zones": [crystal]})
	placed.place_stack_under_strategy("CRYSTAL", [Cards.battle(1, 1000, "X"), Cards.battle(1, 1000, "X-UNDER")])
	placed.place_stack_under_strategy("CRYSTAL", [Cards.battle(1, 1000, "Y")])
	_seats[0].sync_to_state(placed)
	_queue.enqueue(_flight(["X", "X-UNDER"], _zone(0, 2),
			LogPlace.location(0, LogPlace.AREA_STRATEGY, 0), CardFlight.CAUSE_PLACE_UNDER_STRATEGY, 1))
	_queue.enqueue(_flight(["Y"], _zone(0, 5),
			LogPlace.location(0, LogPlace.AREA_STRATEGY, 0), CardFlight.CAUSE_PLACE_UNDER_STRATEGY, 1))

	assert_int(_standing().size()).is_equal(2)
	assert_bool(_shown(_seats[0].strategy_slots[0].get_card())).is_true()
	assert_str(_stack_badge(_seats[0].strategy_slots[0].get_card())).is_equal("")
	await _drained()
	assert_int(_standing().size()).is_equal(0)
	assert_str(_stack_badge(_seats[0].strategy_slots[0].get_card())).is_equal("x4")


func test_a_victory_step_lands_on_the_mirrored_opponents_zone_8() -> void:
	_seats[1].sync_to_state(_player(1, {"monster_zone": 8}))
	await get_tree().process_frame
	var monster: Control = _seats[1].monster_card
	var target: Rect2 = _seats[0].zone_slots[7].get_global_rect()
	_seats[1].sync_to_state(_player(1, {"monster_zone": 9}))
	_queue.enqueue(_flight(["T-MON"], _monster(1, 7), _zone(0, 7), CardFlight.CAUSE_ADVANCE, 1))

	assert_bool(_shown(monster)).is_false()
	# Its landing pose, as it leaves the tree: the last frame seen in flight
	# can still be its take-off (hunterdurbin/godzilla-sim-issue-tracker#299).
	var track: FlightTrack = null
	for _i in range(240):
		if not _queue.is_busy():
			break
		if track == null and _standing().size() == 1:
			track = FlightTrack.new(_standing().front())
		await get_tree().process_frame
	assert_object(track).override_failure_message("nothing flew").is_not_null()
	if track == null:
		return
	assert_bool(track.landed).override_failure_message("it never landed").is_true()
	assert_vector(track.last_origin).is_equal_approx(track.fitted(target), Vector2(2, 2))
	assert_bool(_shown(monster)).is_true()


func test_a_mirror_victory_step_leaves_the_opponents_own_monster_shown() -> void:
	# Both seats invade with "T-MON" (a replay from before
	# hunterdurbin/godzilla-sim-issue-tracker#442 may hold such monsters):
	# the step into seat 0's zone 8 holds that place only, not seat 0's own
	# monster (hunterdurbin/godzilla-sim#373 review).
	_seats[0].sync_to_state(_player(0, {"monster_zone": 2}))
	_seats[1].sync_to_state(_player(1, {"monster_zone": 8}))
	await get_tree().process_frame
	var own: Control = _seats[0].monster_card
	var mover: Control = _seats[1].monster_card
	_seats[1].sync_to_state(_player(1, {"monster_zone": 9}))
	_queue.enqueue(_flight(["T-MON"], _monster(1, 7), _zone(0, 7), CardFlight.CAUSE_ADVANCE, 1))

	assert_bool(_shown(mover)).is_false()
	assert_bool(_shown(own)).is_true()
	await _drained()
	assert_bool(_shown(own)).is_true()
	assert_bool(_shown(mover)).is_true()


func test_a_later_flight_from_a_slot_stands_under_the_playing_groups_stand_ins() -> void:
	# The group playing now still has cards standing at zone 3 (staggered
	# take-offs): a flight queued from there after it starts is drawn under
	# them (hunterdurbin/godzilla-sim#373 review).
	_queue.speed_override = 0.25
	var discard := LogPlace.location(0, LogPlace.AREA_DISCARD)
	_queue.enqueue(_flight(["A", "B", "C"], _zone(0, 2), discard, CardFlight.CAUSE_DESTROY, 1))
	await get_tree().process_frame
	assert_bool(_queue.is_busy()).is_true()
	var standing := _standing()
	assert_int(standing.size()).override_failure_message("A flies, B and C stand").is_equal(3)

	_queue.enqueue(_flight(["D"], _zone(0, 2), discard, CardFlight.CAUSE_EFFECT_DISCARD, 2))

	var later: Array[Control] = []
	later.assign(_standing().filter(func(fly: Control) -> bool: return not standing.has(fly)))
	assert_int(later.size()).is_equal(1)
	if later.size() != 1:
		return
	for fly in standing:
		assert_int(later[0].z_index).is_less(fly.z_index)


# --- The monster's "cards under it" badge
# (hunterdurbin/godzilla-sim-issue-tracker#454) ---

## A rank-up's Showcase shows the old monster until the new one lands: the
## number is the shown card's.
func test_a_rank_up_counts_the_cards_under_the_monster_it_shows() -> void:
	for seat: int in [0, 1]:
		_queue.speed_override = 1.0
		var old := Cards.monster(1, 5000, [], "OLD-%d" % seat)
		var new := Cards.monster(2, 7000, [], "NEW-%d" % seat)
		var old_state := _player(seat, {"current_monster": old})
		old_state.monster_stack = [Cards.battle(1, 1000, "U1"), Cards.battle(1, 1000, "U2")]
		_seats[seat].sync_to_state(old_state)
		await get_tree().process_frame
		assert_str(_under_badge(seat)).is_equal(_under(2))

		var new_state := _player(seat, {"current_monster": new})
		new_state.monster_stack = [old, Cards.battle(1, 1000, "U1"), Cards.battle(1, 1000, "U2")]
		_seats[seat].sync_to_state(new_state)
		_queue.enqueue(_flight([new["id"]], LogPlace.location(seat, LogPlace.AREA_MONSTER_DECK),
				LogPlace.location(seat, LogPlace.AREA_MONSTER), CardFlight.CAUSE_PLAY_MONSTER, 1))
		assert_str(str(_seats[seat].monster_card.card_data["id"])).is_equal(old["id"])
		assert_str(_under_badge(seat)).is_equal(_under(2))
		# Each frame: the number belongs to the card drawn.
		_queue.speed_override = 4.0
		for _i in range(480):
			if not _queue.is_busy():
				break
			var is_old: bool = _seats[seat].monster_card.card_data["id"] == old["id"]
			assert_str(_under_badge(seat)).is_equal(_under(2 if is_old else 3))
			await get_tree().process_frame
		await _drained()
		assert_str(str(_seats[seat].monster_card.card_data["id"])).is_equal(new["id"])
		assert_str(_under_badge(seat)).is_equal(_under(3))


## The first rank-up: nothing is under the old monster, so no badge until
## the new one lands. A client's flight comes before its state.
func test_a_clients_first_rank_up_shows_the_badge_as_it_lands() -> void:
	var old := Cards.monster(1, 5000, [], "OLD")
	var new := Cards.monster(2, 7000, [], "NEW")
	_seats[1].sync_to_state(_player(1, {"current_monster": old}))
	await get_tree().process_frame
	_queue.enqueue_all([_flight(["NEW"], LogPlace.location(1, LogPlace.AREA_HAND),
			LogPlace.location(1, LogPlace.AREA_MONSTER), CardFlight.CAUSE_PLAY_MONSTER, 1)] as Array[Dictionary])
	assert_str(_under_badge(1)).is_equal("")
	var new_state := _player(1, {"current_monster": new})
	new_state.monster_stack = [old]
	_seats[1].sync_to_state(new_state)
	assert_str(_under_badge(1)).is_equal("")
	await _drained()
	assert_str(_under_badge(1)).is_equal(_under(1))


func test_cards_placed_under_the_monster_count_as_they_land() -> void:
	var monster := Cards.monster(1, 5000, [], "MON")
	var old_state := _player(0, {"current_monster": monster})
	old_state.monster_stack = [Cards.battle(1, 1000, "U1")]
	_seats[0].sync_to_state(old_state)
	await get_tree().process_frame
	var new_state := _player(0, {"current_monster": monster})
	new_state.monster_stack = [Cards.battle(1, 1000, "U1"), Cards.battle(1, 1000, "A"), Cards.battle(1, 1000, "B")]
	_seats[0].sync_to_state(new_state)
	_queue.enqueue(_flight(["A", "B"], LogPlace.location(0, LogPlace.AREA_DISCARD),
			LogPlace.location(0, LogPlace.AREA_MONSTER), CardFlight.CAUSE_PLACE_UNDER, 1))
	assert_str(_under_badge(0)).is_equal(_under(1))
	var seen: Array[String] = [_under_badge(0)]
	for _i in range(480):
		if not _queue.is_busy():
			break
		if seen.back() != _under_badge(0):
			seen.append(_under_badge(0))
		await get_tree().process_frame
	await _drained()
	if seen.back() != _under_badge(0):
		seen.append(_under_badge(0))
	assert_str(_under_badge(0)).is_equal(_under(3))
	assert_array(seen).contains_exactly([_under(1), _under(2), _under(3)])


## An effect's monster play, then a card placed under it, in one go; and a
## Burst card going back at the end phase.
func test_the_count_is_right_after_effects_change_the_monster() -> void:
	var state := States.make_state({"p0": {"current_monster": Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "OLD"),
			"monster_deck": [Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "NEW")]}})
	var p0 := state.players[0]
	p0.discard_pile.append(Cards.battle(1, 1000, "PLACED"))
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var events: GameEvents = session["events"]
	events.card_flight.connect(func(flight: Dictionary) -> void: _queue.enqueue(flight))
	_seats[0].sync_to_state(p0)
	await get_tree().process_frame

	assert_bool(handler.enter_zone.play_monster(0, p0.monster_deck[0], EnterZone.MonsterSource.MONSTER_DECK)).is_true()
	handler.place_cards_under_monster(0, [p0.discard_pile[0]] as Array[Dictionary])
	_seats[0].sync_to_state(p0)
	assert_bool(_queue.is_busy()).is_true()
	assert_str(_under_badge(0)).is_equal("")
	await _drained()
	assert_str(_under_badge(0)).is_equal(_under(2))

	p0.burst_monster = p0.current_monster
	p0.pre_burst_monster = p0.monster_stack[0]
	await session["action_handler"].phases.execute_end_phase_burst_discard(state)
	_seats[0].sync_to_state(p0)
	await _drained()
	assert_str(str(_seats[0].monster_card.card_data["id"])).is_equal("OLD")
	assert_str(_under_badge(0)).is_equal(_under(1))
	handler.teardown()


func test_flights_off_shows_the_moved_card_at_once() -> void:
	_queue.speed_override = 0.0
	_seats[0].sync_to_state(_player(0, {"monster_zone": 8, "zone_cards": {4: Cards.battle(1, 1000, "A")}}))
	_queue.enqueue(_flight(["A"], _zone(0, 1), _zone(0, 4), CardFlight.CAUSE_MOVE, 1))

	assert_bool(_queue.is_busy()).is_false()
	assert_bool(_shown(_zone_card(0, 4))).is_true()


## The monster's "cards under it" badge on `seat`'s board ("" when hidden).
func _under_badge(seat: int) -> String:
	var badge := _seats[seat].monster_card.get_node_or_null("UnderBadge") as Label
	return badge.text if badge and badge.visible else ""


func _under(n: int) -> String:
	return tr("STR_PB_UNDER_BADGE").format({"N": n})


## The stack badge a card shows ("" when hidden).
func _stack_badge(card: Control) -> String:
	var badge := card.get_node_or_null("StackBadge") as Label if card else null
	return badge.text if badge and badge.visible else ""


func _drained() -> void:
	for _i in range(240):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")

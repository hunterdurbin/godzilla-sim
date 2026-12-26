extends GdUnitTestSuite

## Showcase flights on real PlayerBoards (hunterdurbin/godzilla-sim-issue-tracker#244;
## hunterdurbin/godzilla-sim-issue-tracker#239 rows 4, 11, 12): a played
## card flies to the middle of the board, holds, and lands in its zone /
## strategy zone / monster zone, hidden there until it lands; a resolving
## ability's card leaves its place for the middle and comes back. Plays
## queued together showcase one after another.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const PlayerBoardScriptRef := preload("res://scenes/board/player_board.gd")

## Speed for tests that read the board mid-flight over a few frames: the
## flight lasts ~1.4 s (hold 0.7 s), not ~175 ms.
const SLOW := 1.0

const BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
"""

var _root: Control
var _queue: FlightQueue
var _seat0: Control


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
	for pid in range(2):
		var pb: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
		pb.player_id = pid
		pb.size = Vector2(1200, 400)
		pb.position = Vector2(0, 420 * pid)
		var hand: CardManager = load("res://scenes/cards/CardManager.tscn").instantiate()
		_root.add_child(hand)
		pb.hand_manager = hand
		_root.add_child(pb)
		_root.player_boards.append(pb)
	_seat0 = _root.player_boards[0]
	_queue = FlightQueue.new()
	_queue.name = "FlightQueue"
	_root.add_child(_queue)
	add_child(_root)
	_queue.speed_override = 8.0


func after_test() -> void:
	_queue.clear()


func _flight(id: String, from: Dictionary, to: Dictionary, cause: String, group: int) -> Dictionary:
	return CardFlight.make([id], from, to, cause, group)


func _zone_card(i: int) -> Control:
	return _seat0.zone_slots[i].get_card()


func test_a_played_battle_card_is_hidden_in_its_zone_until_it_lands() -> void:
	_queue.speed_override = SLOW # frame-count checks mid-flight: a slow frame cannot skip the flight (#331)
	var card := Cards.battle(1, 3000, "B1")
	_seat0.sync_to_state(States.make_state({"p0": {"hand": [card]}}).players[0])
	await get_tree().process_frame

	_queue.enqueue(_flight("B1", LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 2), CardFlight.CAUSE_PLAY_BATTLE, 1))
	_seat0.sync_to_state(States.make_state({"p0": {"zone_cards": {2: card}}}).players[0])
	await get_tree().process_frame

	assert_bool(_queue.is_busy()).is_true()
	assert_bool(_shown(_zone_card(2))).is_false()
	await _drained()
	assert_bool(_shown(_zone_card(2))).is_true()


## hunterdurbin/godzilla-sim-issue-tracker#251: the zone card a showcase
## flies back down to is freed mid-flight (destroyed): the card goes on to
## where the zone lands it, not frozen mid-board.
func test_a_showcase_whose_zone_card_is_freed_flies_to_the_zone_rect() -> void:
	var fly: Control = auto_free(Control.new())
	var gone := Control.new()
	gone.free()
	var land_xf := Transform2D(0.0, Vector2.ONE, 0.0, Vector2(300, 200))
	_queue._showcase_out(1.0, fly, FlightQueue.Aim.fixed(Transform2D.IDENTITY), gone, FlightQueue.Aim.fixed(land_xf), Vector2(100, 140))
	assert_vector(fly.position).is_equal(Vector2(300, 200))


## #251: freed after the showcase followed it part-way down, the zone card
## is flown to where it last stood, not swapped for the zone rect (a jump).
func test_a_showcase_follows_a_freed_zone_card_to_where_it_last_stood() -> void:
	var fly: Control = auto_free(Control.new())
	var slot := Control.new()
	slot.size = Vector2(100, 140)
	add_child(slot)
	slot.global_position = Vector2(500, 50)
	var land_xf := Transform2D(0.0, Vector2.ONE, 0.0, Vector2(300, 200))
	_queue._showcase_out(0.5, fly, FlightQueue.Aim.fixed(Transform2D.IDENTITY), slot, FlightQueue.Aim.fixed(land_xf), Vector2(100, 140))
	slot.free()
	_queue._showcase_out(1.0, fly, FlightQueue.Aim.fixed(Transform2D.IDENTITY), slot, FlightQueue.Aim.fixed(land_xf), Vector2(100, 140))
	assert_vector(fly.position).is_equal(Vector2(500, 50))


func test_plays_queued_together_showcase_one_after_another() -> void:
	_queue.speed_override = SLOW # frame-count checks mid-flight: a slow frame cannot skip the flight (#331)
	var a := Cards.battle(1, 3000, "A")
	var b := Cards.strategy(1, "S")
	_queue.enqueue(_flight("A", LogPlace.location(1, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 1), CardFlight.CAUSE_PLAY_BATTLE, 1))
	_queue.enqueue(_flight("S", LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_STRATEGY, 0), CardFlight.CAUSE_PLAY_STRATEGY, 2))
	_seat0.sync_to_state(States.make_state({"p0": {"zone_cards": {1: a}, "strategy_zones": [b]}}).players[0])
	await get_tree().process_frame
	await get_tree().process_frame

	assert_bool(_shown(_zone_card(1))).is_false()
	var strategy: Control = _seat0.strategy_slots[0].get_card()
	assert_bool(_shown(strategy)).is_false()
	assert_int(_queue._flying.size()).is_equal(1)

	await _until(func() -> bool: return _shown(_zone_card(1)))
	assert_bool(_shown(strategy)).is_false()
	await _drained()
	assert_bool(_shown(strategy)).is_true()


func test_a_resolving_ability_card_hides_only_while_it_is_away() -> void:
	_queue.speed_override = SLOW # frame-count checks mid-flight: a slow frame cannot skip the flight (#331)
	var src := Cards.battle(1, 3000, "SRC")
	_seat0.sync_to_state(States.make_state({"p0": {"zone_cards": {4: src}}}).players[0])
	await get_tree().process_frame
	var at := LogPlace.location(0, LogPlace.AREA_ZONE, 4)
	_queue.enqueue(_flight("SRC", at, at, CardFlight.CAUSE_ACTIVATE, 1))

	assert_bool(_shown(_zone_card(4))).is_true() # queued, not away yet
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(_shown(_zone_card(4))).is_false()
	await _drained()
	assert_bool(_shown(_zone_card(4))).is_true()


func test_a_monster_play_lands_on_the_invading_monster() -> void:
	var line := Cards.monster_line()
	_seat0.sync_to_state(States.make_state({"p0": {"current_monster": line[0], "monster_zone": 2}}).players[0])
	await get_tree().process_frame
	_queue.enqueue(_flight(line[1]["id"], LogPlace.location(0, LogPlace.AREA_MONSTER_DECK),
			LogPlace.location(0, LogPlace.AREA_MONSTER), CardFlight.CAUSE_PLAY_MONSTER, 1))
	_seat0.sync_to_state(States.make_state({"p0": {"current_monster": line[1], "monster_zone": 2}}).players[0])

	assert_bool(_shown(_seat0.monster_card)).is_false()
	await _drained()
	assert_bool(_shown(_seat0.monster_card)).is_true()


func test_clearing_the_queue_shows_every_held_card() -> void:
	_queue.speed_override = SLOW # frame-count checks mid-flight: a slow frame cannot skip the flight (#331)
	var card := Cards.battle(1, 3000, "T_tok_1")
	_queue.enqueue(_flight("T_tok_1", {}, LogPlace.location(0, LogPlace.AREA_ZONE, 6),
			CardFlight.CAUSE_PLAY_BATTLE, 1))
	_seat0.sync_to_state(States.make_state({"p0": {"zone_cards": {6: card}}}).players[0])
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(_shown(_zone_card(6))).is_false()

	_queue.clear()
	assert_bool(_shown(_zone_card(6))).is_true()
	assert_bool(_queue.is_busy()).is_false()


func test_a_showcased_card_holds_in_the_middle_of_the_board_half_its_height() -> void:
	_queue.speed_override = SLOW # frame-count checks mid-flight: a slow frame cannot skip the flight (#331)
	var card := Cards.battle(1, 3000, "MID")
	_queue.enqueue(_flight("MID", LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.location(0, LogPlace.AREA_ZONE, 2), CardFlight.CAUSE_PLAY_BATTLE, 1))
	_seat0.sync_to_state(States.make_state({"p0": {"zone_cards": {2: card}}}).players[0])
	# Wait for the hold itself (the card at the middle, at its showcase
	# size) rather than a frame or time count, which samples mid-travel
	# when a CI frame runs long (hunterdurbin/godzilla-sim-issue-tracker#331).
	await _until(_holding_mid_board, "showcase hold")
	# It holds: still there two frames on.
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(_holding_mid_board()).is_true()

	assert_int(_queue._flying.size()).is_equal(1)
	if _queue._flying.size() == 1:
		var drawn: Rect2 = PlayerBoardScriptRef.drawn_rect(_queue._flying[0])
		var board: Rect2 = _root.get_global_rect()
		assert_vector(drawn.get_center()).is_equal_approx(board.get_center(), Vector2(1, 1))
		assert_float(drawn.size.y).is_equal_approx(board.size.y * FlightQueue.SHOWCASE_HEIGHT, 1.0)
	await _drained()


func test_an_evolve_shows_the_base_card_until_the_evolved_card_lands() -> void:
	var base := Cards.battle(1, 1000, "BASE")
	var evo := Cards.battle(3, 5000, "EVO")
	_seat0.sync_to_state(States.make_state({"p0": {"zone_cards": {3: base}}}).players[0])
	await get_tree().process_frame
	_queue.enqueue(_flight("EVO", LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.location(0, LogPlace.AREA_ZONE, 3), CardFlight.CAUSE_PLAY_BATTLE, 1))
	var evolved := States.make_state({"p0": {"zone_cards": {3: base}}}).players[0]
	evolved.push_zone_card(3, evo)
	_seat0.sync_to_state(evolved)

	assert_bool(_shown(_zone_card(3))).is_true()
	assert_str(_zone_card(3).card_data.get("id", "")).is_equal("BASE")
	await _drained()
	assert_str(_zone_card(3).card_data.get("id", "")).is_equal("EVO")


func test_the_opponents_play_lands_on_their_board() -> void:
	var seat1: Control = _root.player_boards[1]
	var card := Cards.strategy(1, "OPP_S")
	_queue.enqueue(_flight("OPP_S", LogPlace.location(1, LogPlace.AREA_HAND),
			LogPlace.location(1, LogPlace.AREA_STRATEGY, 1), CardFlight.CAUSE_PLAY_STRATEGY, 1))
	seat1.sync_to_state(States.make_state({"p1": {"strategy_zones": [{}, card]}}).players[1])
	var shown: Control = seat1.strategy_slots[1].get_card()

	assert_bool(_shown(shown)).is_false()
	await _drained()
	assert_bool(_shown(shown)).is_true()


func test_an_activation_its_cards_own_play_set_off_is_never_showcased() -> void:
	# A monster play with <Enter>: the play, its rage increase, then the
	# <Enter> (hunterdurbin/godzilla-sim-issue-tracker#239 row 24) — the play's Showcase
	# stands for both.
	var line := Cards.monster_line()
	var at := LogPlace.location(0, LogPlace.AREA_MONSTER)
	_queue.enqueue(_flight(line[1]["id"], LogPlace.location(0, LogPlace.AREA_HAND), at,
			CardFlight.CAUSE_PLAY_MONSTER, 1))
	_queue.enqueue(CardFlight.make([CardFlight.RAGE_CARD_ID], LogPlace.location(0, LogPlace.AREA_RAGE_SUPPLY),
			LogPlace.location(0, LogPlace.AREA_RAGE), CardFlight.CAUSE_RAGE_INCREASE, 2))
	_queue.enqueue(CardFlight.make([line[1]["id"]], at, at, CardFlight.CAUSE_ACTIVATE, 3, false, true))

	assert_int(_queue._groups.size()).is_equal(2)
	await _drained()
	# Long after the play landed (a prompt delayed it), still none.
	_queue.enqueue(CardFlight.make([line[1]["id"]], at, at, CardFlight.CAUSE_ACTIVATE, 4, false, true))
	assert_bool(_queue.is_busy()).is_false()


func test_an_activation_used_later_is_showcased_even_right_after_its_play() -> void:
	var at := LogPlace.location(0, LogPlace.AREA_ZONE, 2)
	_queue.enqueue(_flight("A", LogPlace.location(0, LogPlace.AREA_HAND), at,
			CardFlight.CAUSE_PLAY_BATTLE, 1))
	_queue.enqueue(_flight("A", at, at, CardFlight.CAUSE_ACTIVATE, 2))

	assert_int(_queue._groups.size()).is_equal(2)
	await _drained()


func test_a_card_the_player_dropped_on_its_place_plays_no_flight() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#239 row 23: the dropped card stays
	# where it was dropped.
	var card := Cards.battle(1, 3000, "DROP")
	_seat0.sync_to_state(States.make_state({"p0": {"hand": [card]}}).players[0])
	await get_tree().process_frame

	_queue.play_as_dropped("DROP")
	_queue.enqueue(_flight("DROP", LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 2), CardFlight.CAUSE_PLAY_BATTLE, 1))
	_seat0.sync_to_state(States.make_state({"p0": {"zone_cards": {2: card}}}).players[0])
	await get_tree().process_frame

	assert_bool(_queue.is_busy()).is_false()
	assert_bool(_shown(_zone_card(2))).is_true()


func test_a_drop_skips_only_its_own_play_and_only_once() -> void:
	var at := LogPlace.location(0, LogPlace.AREA_STRATEGY, 0)
	_queue.play_as_dropped("S_DROP")
	# A rage flight first takes nothing from the drop.
	_queue.enqueue(CardFlight.make([CardFlight.RAGE_CARD_ID], LogPlace.location(0, LogPlace.AREA_RAGE_SUPPLY),
			LogPlace.location(0, LogPlace.AREA_RAGE), CardFlight.CAUSE_RAGE_INCREASE, 1))
	_queue.enqueue(_flight("S_DROP", LogPlace.location(0, LogPlace.AREA_HAND), at,
			CardFlight.CAUSE_PLAY_STRATEGY, 2))
	assert_int(_queue._groups.size()).is_equal(1)

	# The same card played again later (a button play) showcases.
	_queue.enqueue(_flight("S_DROP", LogPlace.location(0, LogPlace.AREA_HAND), at,
			CardFlight.CAUSE_PLAY_STRATEGY, 3))
	assert_int(_queue._groups.size()).is_equal(2)
	await _drained()


func test_a_drop_that_never_played_is_forgotten_by_the_next_play() -> void:
	# The drop was refused or cancelled: another card's play showcases and
	# the dropped card's own later play does too.
	_queue.play_as_dropped("GONE_BACK")
	_queue.enqueue(_flight("OTHER", LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 1), CardFlight.CAUSE_PLAY_BATTLE, 1))
	_queue.enqueue(_flight("GONE_BACK", LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 3), CardFlight.CAUSE_PLAY_BATTLE, 2))

	assert_int(_queue._groups.size()).is_equal(2)
	await _drained()


func test_a_drop_with_animations_off_is_still_used_up() -> void:
	var at := LogPlace.location(0, LogPlace.AREA_MONSTER)
	_queue.speed_override = 0.0
	_queue.play_as_dropped("M_DROP")
	_queue.enqueue(_flight("M_DROP", LogPlace.location(0, LogPlace.AREA_HAND), at,
			CardFlight.CAUSE_PLAY_MONSTER, 1))
	_queue.speed_override = 8.0
	_queue.enqueue(_flight("M_DROP", LogPlace.location(0, LogPlace.AREA_HAND), at,
			CardFlight.CAUSE_PLAY_MONSTER, 2))

	assert_bool(_queue.is_busy()).is_true()
	await _drained()


## Whether a field card shows: not hidden for a flight (PlayerBoard.hide_for_flight).
func _shown(card: Control) -> bool:
	return is_instance_valid(card) and not PlayerBoardScriptRef.is_in_flight(card)


func _until(cond: Callable, what: String = "the condition") -> void:
	for _i in range(600):
		if cond.call():
			return
		await get_tree().process_frame
	fail("%s never happened" % what)


func _drained() -> void:
	for _i in range(600):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")


## Whether the one flying card is held at the board's middle, half the
## board's height (the Showcase hold, not the travel in or out).
func _holding_mid_board() -> bool:
	if _queue._flying.size() != 1:
		return false
	var drawn: Rect2 = PlayerBoardScriptRef.drawn_rect(_queue._flying[0])
	var board: Rect2 = _root.get_global_rect()
	return drawn.get_center().distance_to(board.get_center()) <= 1.0 \
			and absf(drawn.size.y - board.size.y * FlightQueue.SHOWCASE_HEIGHT) <= 1.0

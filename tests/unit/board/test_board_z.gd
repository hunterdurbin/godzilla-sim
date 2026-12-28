extends GdUnitTestSuite

## Board draw layers (BoardZ; hunterdurbin/godzilla-sim-issue-tracker#255).
## Flight cards are top_level: a tie in z goes to the later-made card, so a
## follow-up's stand-in, made as its flight is queued, used to cover the
## Showcase queued before it. The layer, not the order cards are made in,
## decides now: the Showcase over every other flight card, a card on its way
## over the ones waiting, and the surfaces a person opens over every flight.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

## Slow enough to read the board mid-hold over a few frames.
const SLOW := 1.0

const BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
"""

var _root: Control
var _queue: FlightQueue
var _seats := 2


func after_test() -> void:
	if _queue:
		_queue.clear()


## A GameBoard stand-in with `seats` PlayerBoards (2: Head-to-head; 4: an
## All Together row) and a FlightQueue.
func _build(seats: int) -> void:
	_seats = seats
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
	for pid in range(seats):
		var pb: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
		pb.player_id = pid
		if seats == 2:
			pb.size = Vector2(1200, 400)
			pb.position = Vector2(200, 180 + 420 * pid)
		else: # the own board below, the opponents in a row above it
			pb.size = Vector2(1200, 400) if pid == 0 else Vector2(520, 180)
			pb.position = Vector2(200, 600) if pid == 0 else Vector2(530 * (pid - 1), 400)
		var hand: CardManager = load("res://scenes/cards/CardManager.tscn").instantiate()
		_root.add_child(hand)
		pb.hand_manager = hand
		_root.add_child(pb)
		_root.player_boards.append(pb)
	_queue = FlightQueue.new()
	_queue.name = "FlightQueue"
	_root.add_child(_queue)
	add_child(_root)


func _seat(i: int) -> Control:
	return _root.player_boards[i]


func _cards() -> Array[Control]:
	var out: Array[Control] = []
	for node in get_tree().get_nodes_in_group(FlightQueue.FLIGHT_CARD_GROUP):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			out.append(node as Control)
	return out


func _card_of(id: String) -> Control:
	for c in _cards():
		if str(c.card_data.get("id", "")) == id:
			return c
	return null


## Whether `top` draws over `under`: a higher z, or (top_level siblings) the
## same z and later in the tree.
func _draws_over(top: Control, under: Control) -> bool:
	return top.z_index > under.z_index \
			or (top.z_index == under.z_index and top.get_index() > under.get_index())


## A played from seat 0's hand to its zone 2 (group 1), then its follow-ups
## queued at once, as the engine runs ahead of the board: B destroyed from
## seat `victim`'s zone 2 and C from its zone 3 (group 2). Waits until A is
## held mid-board.
func _showcase_then_destroys(victim: int) -> Control:
	_queue.speed_override = SLOW
	var a := Cards.battle(1, 3000, "A")
	var b := Cards.battle(1, 3000, "B")
	var c := Cards.battle(1, 3000, "C")
	_seat(0).sync_to_state(_state({"p0": {"hand": [a]}}).players[0])
	var key := "p%d" % victim
	_seat(victim).sync_to_state(_state({key: {"zone_cards": {2: b, 3: c}}}).players[victim])
	await get_tree().process_frame
	_queue.enqueue(CardFlight.make(["A"], LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 2), CardFlight.CAUSE_PLAY_BATTLE, 1))
	_queue.enqueue(CardFlight.make(["B", "C"], LogPlace.location(victim, LogPlace.AREA_ZONE, 2),
			LogPlace.location(victim, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY, 2))
	_seat(0).sync_to_state(_state({"p0": {"zone_cards": {2: a}}}).players[0])
	_seat(victim).sync_to_state(_state({key: {"discard_pile": [b, c]}}).players[victim])
	for _i in range(240):
		await get_tree().process_frame
		var fa := _card_of("A")
		if fa and fa.scale.x > 1.2:
			break
	return _card_of("A")


func _assert_showcase_on_top(victim: int) -> void:
	var fa := await _showcase_then_destroys(victim)
	assert_object(fa).override_failure_message("A is showcased").is_not_null()
	if fa == null:
		return
	var others := _cards().filter(func(c: Control) -> bool: return c != fa)
	assert_int(others.size()).override_failure_message("B and C stand in at their zones").is_equal(2)
	for other: Control in others:
		assert_bool(other.get_index() > fa.get_index()) \
				.override_failure_message("the follow-up's stand-in was made after the Showcase").is_true()
		assert_bool(_draws_over(fa, other)) \
				.override_failure_message("the Showcase (z %d) draws over a later stand-in (z %d)"
						% [fa.z_index, other.z_index]).is_true()
	assert_int(fa.z_index).is_equal(BoardZ.SHOWCASE)
	_queue.speed_override = 8.0
	await _until_quiet()


func _until_quiet() -> void:
	for _i in range(600):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")


func test_a_showcase_draws_over_follow_up_stand_ins_head_to_head() -> void:
	_build(2)
	await _assert_showcase_on_top(1)


func test_a_showcase_draws_over_follow_up_stand_ins_all_together() -> void:
	_build(4)
	await _assert_showcase_on_top(3)


## A direct flight on its way draws over the stand-ins still waiting behind
## it, though they were made after it.
func test_a_card_on_its_way_draws_over_cards_still_waiting() -> void:
	_build(2)
	_queue.speed_override = 0.25
	var x := Cards.battle(1, 1000, "X")
	var y := Cards.battle(1, 1000, "Y")
	_seat(1).sync_to_state(_state({"p1": {"zone_cards": {2: x, 3: y}}}).players[1])
	await get_tree().process_frame
	_queue.enqueue(CardFlight.make(["X"], LogPlace.location(1, LogPlace.AREA_ZONE, 2),
			LogPlace.location(1, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY, 1))
	_queue.enqueue(CardFlight.make(["Y"], LogPlace.location(1, LogPlace.AREA_ZONE, 3),
			LogPlace.location(1, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY, 2))
	_seat(1).sync_to_state(_state({"p1": {"discard_pile": [x, y]}}).players[1])
	for _i in range(5):
		await get_tree().process_frame
	var cards := _cards()
	assert_int(cards.size()).is_equal(2)
	if cards.size() == 2:
		var flying: Control = cards[0]
		var waiting: Control = cards[1]
		assert_int(flying.z_index).is_equal(BoardZ.FLIGHT)
		assert_int(waiting.z_index).is_less(BoardZ.FLIGHT)
		assert_bool(_draws_over(flying, waiting)).is_true()
	_queue.speed_override = 8.0
	await _until_quiet()


## The surfaces a person opens draw over every flight card, the Showcase
## included (Q306): a card never flies across a prompt or a zoom.
func test_prompt_overlays_and_zoom_draw_over_a_showcase() -> void:
	_build(2)
	var fa := await _showcase_then_destroys(1)
	assert_object(fa).is_not_null()
	for path: String in ["res://scenes/board/overlays/CardSelectOverlay.tscn",
			"res://scenes/board/overlays/DeckSearchOverlay.tscn",
			"res://scenes/board/overlays/DeckArrangeOverlay.tscn",
			"res://scenes/board/overlays/DiscardViewOverlay.tscn",
			"res://scenes/board/overlays/CardZoomOverlay.tscn"]:
		var overlay: Control = (load(path) as PackedScene).instantiate()
		_root.add_child(overlay)
		for card in _cards():
			assert_int(overlay.z_index).override_failure_message(
					"%s (z %d) over flight card z %d" % [path.get_file(), overlay.z_index, card.z_index]) \
					.is_greater(card.z_index)
		overlay.queue_free()
	_queue.speed_override = 8.0
	await _until_quiet()


## The band table: each band strictly over the one below it, so no two bands
## ever tie (a tie goes to whatever was made last).
func test_the_bands_stack_in_order() -> void:
	var order: Array[int] = [BoardZ.BOARD, BoardZ.HAND_FAN_MAX, BoardZ.HOVER, BoardZ.HUD,
			BoardZ.CHOICE, BoardZ.MOBILE_FAB, BoardZ.LOG_OUTLINE, BoardZ.MOBILE_VIEW_TOGGLE,
			BoardZ.TOAST, BoardZ.TOAST_TOGGLE, BoardZ.DRAG,
			BoardZ.stand_in_z(BoardZ.STAND_IN_DEPTH_MAX), BoardZ.FLIGHT_STAND_IN, BoardZ.FLIGHT,
			BoardZ.SHOWCASE, BoardZ.PROMPT_OVERLAY, BoardZ.MINIMIZE_CHIP, BoardZ.BANNER,
			BoardZ.MOBILE_MENU_BACKDROP, BoardZ.MOBILE_MENU, BoardZ.CARD_ZOOM, BoardZ.NAV_DEBUG]
	for i in range(1, order.size()):
		assert_int(order[i]).override_failure_message("band %d over band %d" % [i, i - 1]) \
				.is_greater(order[i - 1])
	assert_int(BoardZ.stand_in_z(999)).is_equal(BoardZ.stand_in_z(BoardZ.STAND_IN_DEPTH_MAX))
	assert_int(BoardZ.stand_in_z(-3)).is_equal(BoardZ.FLIGHT_STAND_IN - 1)
	assert_int(BoardZ.stand_in_z(1)).is_less(BoardZ.FLIGHT_STAND_IN)
	assert_int(BoardZ.hand_fan_z(500)).is_equal(BoardZ.HAND_FAN_MAX)
	assert_int(BoardZ.REPLAY_LOG_OUTLINE).is_less(BoardZ.HOVER)
	assert_int(BoardZ.REPLAY_PREVIEW).is_greater(BoardZ.SHOWCASE)
	assert_int(BoardZ.REPLAY_PREVIEW).is_less(BoardZ.PROMPT_OVERLAY)


## A hand of more cards than the fan band holds never reaches the hover
## band.
func test_a_big_hand_stays_under_the_hover_band() -> void:
	var hand: CardManager = auto_free(load("res://scenes/cards/CardManager.tscn").instantiate())
	add_child(hand)
	var cards: Array[Control] = []
	for i in range(60):
		var card: Control = load("res://scenes/cards/Card.tscn").instantiate()
		cards.append(card)
		hand._move_card_to_position(card, Vector2.ZERO, 0.0, false, i)
	for card in cards:
		assert_int(card.z_index).is_less(BoardZ.HOVER)
		card.free()


func _state(opts: Dictionary) -> GameState:
	return States.make_table(_seats, opts)

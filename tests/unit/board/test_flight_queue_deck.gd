extends GdUnitTestSuite

## FlightQueue on real PlayerBoards: the deck and remaining flights
## (hunterdurbin/godzilla-sim-issue-tracker#248). A revealed card flies face
## up for both seats; a reveal flips the card in place; a shuffle jostles the
## deck; a token removed from the game fades out where it stood; a card put
## into a hidden pile turns face down as it lands; the discard pile keeps
## showing the cards leaving it until each takes off
## (hunterdurbin/godzilla-sim-issue-tracker#239 rows 4, 9, 11).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const BoardReads := preload("res://tests/fixtures/board_reads.gd")
const FlightTrack := preload("res://tests/fixtures/flight_track.gd")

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
		pb.size = Vector2(1200, 400)
		pb.position = Vector2(0, 420 * pid)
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
	_queue.speed_override = 1.0


func after_test() -> void:
	_queue.clear()


func _player(seat: int, opts: Dictionary, discard_ids: Array = []) -> PlayerState:
	var player: PlayerState = States.make_state({"p%d" % seat: opts}).players[seat]
	for id: String in discard_ids:
		player.discard_pile.append(Cards.battle(1, 1000, id))
	return player


func _deck(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(Cards.battle(1, 1000, "D%d" % i))
	return out


func _loc(seat: int, area: String, index: int = -1) -> Dictionary:
	return LogPlace.location(seat, area, index)


## Each frame until the queue drains, `probe` is called with the flying
## cards on the stage (a place's stand-ins before they take off, the cards
## in flight); returns once it is idle.
func _watch(probe: Callable) -> void:
	for _i in range(600):
		probe.call(BoardReads.stand_ins(_root))
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")


func test_a_revealed_card_flies_face_up_into_the_opponents_face_down_hand() -> void:
	_seats[1].sync_to_state(_player(1, {"main_deck": _deck(3)}))
	_seats[1].set_hand_face_down(true)
	await get_tree().process_frame

	# A client: the flight first, then the state with the card in the hand.
	var flight := CardFlight.make(["X"], _loc(1, LogPlace.AREA_DECK), _loc(1, LogPlace.AREA_HAND),
			CardFlight.CAUSE_ADD_TO_HAND, 1, true)
	_queue.enqueue_all([CardFlight.for_viewer(flight, 0)] as Array[Dictionary])
	# The client holds a placeholder for the opponent's new hand card, face
	# down as the client port turns it after each state.
	_seats[1].sync_to_state(_player(1, {"main_deck": _deck(2), "hand": [{"face_down": true, "id": "opponent_0"}]}))
	_seats[1].set_hand_face_down(true)

	var faces: Array[bool] = []
	# How it lands is read as it leaves the tree: the last frame seen in
	# flight can be before its turn (hunterdurbin/godzilla-sim-issue-tracker#299).
	var tracks: Array[FlightTrack] = []
	await _watch(func(flying: Array) -> void:
		for c: Control in flying:
			if tracks.is_empty():
				tracks.append(FlightTrack.new(c))
			faces.append(c.is_face_down))
	assert_bool(faces.is_empty()).override_failure_message("nothing flew").is_false()
	if tracks.is_empty():
		return
	assert_bool(faces.front()).override_failure_message("it leaves the deck face up").is_false()
	assert_bool(tracks[0].landed).override_failure_message("it never landed").is_true()
	assert_bool(tracks[0].last_face_down).override_failure_message("it lands face down, as the hand shows it").is_true()


func test_an_unrevealed_search_flies_face_down_for_the_opponent() -> void:
	_seats[1].sync_to_state(_player(1, {"main_deck": _deck(3)}))
	_seats[1].set_hand_face_down(true)
	await get_tree().process_frame

	var flight := CardFlight.make(["X"], _loc(1, LogPlace.AREA_DECK), _loc(1, LogPlace.AREA_HAND),
			CardFlight.CAUSE_ADD_TO_HAND, 1)
	_queue.enqueue_all([CardFlight.for_viewer(flight, 0)] as Array[Dictionary])
	# The client holds a placeholder for the opponent's new hand card.
	_seats[1].sync_to_state(_player(1, {"main_deck": _deck(2), "hand": [{"face_down": true, "id": "opponent_0"}]}))
	_seats[1].set_hand_face_down(true)

	var faces: Array[bool] = []
	await _watch(func(flying: Array) -> void:
		for c: Control in flying:
			faces.append(c.is_face_down))
	assert_bool(faces.is_empty()).is_false()
	assert_bool(faces.has(false)).override_failure_message("it never shows its face").is_false()


## Lets the queue drain.
func _drain() -> void:
	await _watch(func(_flying: Array) -> void: pass)


## Each flying card's `Card.is_viewers_card` while the queue drains.
func _viewers_flags() -> Array[bool]:
	var flags: Array[bool] = []
	await _watch(func(flying: Array) -> void:
		for c: Control in flying:
			flags.append(c.is_viewers_card))
	return flags


func test_a_draw_flight_is_the_viewers_card_only_on_the_viewers_side() -> void:
	# Custom card-back mode 1 ("myself only") shows the custom back on the
	# viewer's cards only: the opponent's draw flies as theirs
	# (hunterdurbin/godzilla-sim-issue-tracker#302). The boards watch from
	# seat 0 (PlayerBoard.viewer_seat's default).
	_seats[1].sync_to_state(_player(1, {"main_deck": _deck(3)}))
	_seats[1].set_hand_face_down(true)
	await get_tree().process_frame
	var theirs := CardFlight.make(["X"], _loc(1, LogPlace.AREA_DECK), _loc(1, LogPlace.AREA_HAND),
			CardFlight.CAUSE_DRAW, 1)
	_queue.enqueue_all([CardFlight.for_viewer(theirs, 0)] as Array[Dictionary])
	_seats[1].sync_to_state(_player(1, {"main_deck": _deck(2), "hand": [{"face_down": true, "id": "opponent_0"}]}))
	_seats[1].set_hand_face_down(true)
	var their_flags: Array[bool] = await _viewers_flags()
	assert_bool(their_flags.is_empty()).override_failure_message("nothing flew").is_false()
	assert_bool(their_flags.has(true)).override_failure_message("the opponent's draw flew as the viewer's card") \
			.is_false()

	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(3)}))
	await get_tree().process_frame
	_queue.enqueue(CardFlight.make(["D0"], _loc(0, LogPlace.AREA_DECK), _loc(0, LogPlace.AREA_HAND),
			CardFlight.CAUSE_DRAW, 2))
	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(3).slice(1), "hand": [Cards.battle(1, 1000, "D0")]}))
	var own_flags: Array[bool] = await _viewers_flags()
	assert_bool(own_flags.is_empty()).override_failure_message("nothing flew").is_false()
	assert_bool(own_flags.has(false)).override_failure_message("the viewer's draw flew as another seat's card") \
			.is_false()


func test_a_face_down_card_leaving_the_opponents_hand_is_stood_in_as_theirs() -> void:
	# The hand's place stands it in where it stood (HandPlace), face down:
	# it takes the leg's side, not Card's own-card default (#302).
	_seats[1].sync_to_state(_player(1, {"hand": [Cards.battle(1, 1000, "H0")]}))
	_seats[1].set_hand_face_down(true)
	await get_tree().process_frame
	_queue.enqueue(CardFlight.make(["H0"], _loc(1, LogPlace.AREA_HAND), _loc(1, LogPlace.AREA_DISCARD),
			CardFlight.CAUSE_EFFECT_DISCARD, 1))
	var standing := BoardReads.stand_ins(_root)
	assert_int(standing.size()).override_failure_message("nothing stands in for the hand card").is_equal(1)
	if standing.is_empty():
		return
	assert_bool(standing[0].is_face_down).is_true()
	assert_bool(standing[0].is_viewers_card).is_false()
	_seats[1].sync_to_state(_player(1, {}, ["H0"]))
	await _drain()


func test_a_reveal_flips_the_card_in_place_on_the_deck() -> void:
	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(3)}))
	await get_tree().process_frame
	var deck: Rect2 = _seats[0].deck_display().get_global_rect()

	_queue.enqueue(CardFlight.make(["D0"], _loc(0, LogPlace.AREA_DECK), _loc(0, LogPlace.AREA_DECK),
			CardFlight.CAUSE_REVEAL, 1))

	var seen_up := {"v": false}
	var far := {"v": false}
	await _watch(func(flying: Array) -> void:
		for c: Control in flying:
			if not c.is_face_down:
				seen_up["v"] = true
			var centre: Vector2 = c.get_global_transform() * (c.size / 2.0)
			if centre.distance_to(deck.get_center()) > deck.size.length():
				far["v"] = true)
	assert_bool(seen_up["v"]).override_failure_message("the card turns face up").is_true()
	assert_bool(far["v"]).override_failure_message("a reveal does not travel").is_false()
	assert_str(_seats[0]._deck_count_badge.text).is_equal("3")


func test_a_shuffle_jostles_the_deck_and_puts_it_back() -> void:
	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(6)}))
	await get_tree().process_frame
	# The queue waits the jostle out: it stays busy until the deck's motion
	# says it ended (DeckPlace.settled). Asked of the signal, not the wall
	# clock: after a stall Godot makes the lost time up in later frames, so
	# a jostle can end sooner in wall time than it lasts (#266). Connected
	# before the queue awaits it, so it runs before the queue goes on.
	# How long the motion lasts at each speed: test_flight_queue_places.gd.
	var deck: DeckPlace = _seats[0].flight_place(LogPlace.AREA_DECK)
	var settled := {"count": 0, "busy": false}
	deck.settled.connect(func() -> void:
		settled["count"] += 1
		settled["busy"] = _queue.is_busy())

	_queue.enqueue(CardFlight.make([], _loc(0, LogPlace.AREA_DECK), _loc(0, LogPlace.AREA_DECK),
			CardFlight.CAUSE_DECK_SHUFFLE, 1))

	assert_bool(_queue.is_busy()).is_true()
	var moved := {"v": false}
	var idle_early := {"v": false}
	await _watch(func(_flying: Array) -> void:
		if BoardReads.deck_jostled(_seats[0]):
			moved["v"] = true
		if not _queue.is_busy() and settled["count"] == 0:
			idle_early["v"] = true)
	assert_bool(moved["v"]).override_failure_message("the deck never jostled").is_true()
	assert_int(settled["count"]).override_failure_message("the jostle never settled").is_equal(1)
	assert_bool(settled["busy"]).override_failure_message("the queue went on before the jostle ended").is_true()
	assert_bool(idle_early["v"]).override_failure_message("the queue went idle mid-jostle").is_false()
	_assert_settled(0)


## Two shuffles of one deck in one group: the second takes off a STAGGER
## after the first, mid-jostle, and its jostle cuts the first short
## (DeckPlace.jostle settles the one playing). The first still lands (the
## cut emits `settled`), so the queue drains and the next group plays
## (hunterdurbin/godzilla-sim-issue-tracker#253).
func test_two_shuffles_of_one_deck_in_one_group_both_land_and_the_next_group_plays() -> void:
	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(6)}))
	await get_tree().process_frame
	var deck_place: DeckPlace = _seats[0].flight_place(LogPlace.AREA_DECK)
	var settled := {"count": 0}
	deck_place.settled.connect(func() -> void: settled["count"] += 1)
	var deck := _loc(0, LogPlace.AREA_DECK)

	_queue.enqueue_all([
		CardFlight.make([], deck, deck, CardFlight.CAUSE_DECK_SHUFFLE, 1),
		CardFlight.make([], deck, deck, CardFlight.CAUSE_DECK_SHUFFLE, 1),
		CardFlight.make(["X"], deck, _loc(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD, 2),
	] as Array[Dictionary])

	assert_bool(FlightQueue.STAGGER < FlightQueue.JOSTLE_TIME) \
			.override_failure_message("the second shuffle no longer takes off mid-jostle").is_true()
	var flown := {"v": false}
	await _watch(func(flying: Array) -> void:
		if not flying.is_empty():
			flown["v"] = true)
	assert_int(settled["count"]).override_failure_message("a jostle never settled").is_equal(2)
	assert_bool(flown["v"]).override_failure_message("the next group never played").is_true()
	_assert_settled(0)


## At speed Off two shuffles of one deck land at once, jostling nothing,
## and the next group plays.
func test_two_shuffles_at_speed_off_land_at_once() -> void:
	_queue.speed_override = 0.0
	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(6)}))
	await get_tree().process_frame
	var deck := _loc(0, LogPlace.AREA_DECK)
	_queue.enqueue_all([
		CardFlight.make([], deck, deck, CardFlight.CAUSE_DECK_SHUFFLE, 1),
		CardFlight.make([], deck, deck, CardFlight.CAUSE_DECK_SHUFFLE, 1),
		CardFlight.make(["X"], deck, _loc(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD, 2),
	] as Array[Dictionary])
	await _watch(func(_flying: Array) -> void:
		assert_bool(BoardReads.deck_jostled(_seats[0])) \
				.override_failure_message("a shuffle jostled at speed Off").is_false())


func test_a_clear_mid_jostle_settles_the_deck_and_drops_the_hold() -> void:
	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(6)}))
	await get_tree().process_frame
	var deck := _loc(0, LogPlace.AREA_DECK)
	_queue.enqueue(CardFlight.make([], deck, deck, CardFlight.CAUSE_DECK_SHUFFLE, 1))
	for _i in range(120):
		if BoardReads.deck_jostled(_seats[0]):
			break
		await get_tree().process_frame
	assert_bool(BoardReads.deck_jostled(_seats[0])) \
			.override_failure_message("the deck never jostled").is_true()

	_queue.clear()
	assert_bool(_queue.is_busy()).is_false()
	_assert_settled(0)
	# Nothing of the cut jostle plays on: the deck stays put, and the next
	# flight plays and lands as if none had been queued.
	# A shuffle holds nothing on the deck, so "drops the hold" shows as the
	# next flight playing; the fake-place test covers the epoch.
	_queue.enqueue(CardFlight.make(["X"], deck, _loc(0, LogPlace.AREA_DISCARD),
			CardFlight.CAUSE_EFFECT_DISCARD, 2))
	await _watch(func(_flying: Array) -> void:
		assert_bool(BoardReads.deck_jostled(_seats[0])) \
				.override_failure_message("the cut jostle played on").is_false())
	assert_int(_seats[0].deck_shown_count()).is_equal(6)


## Every card back of seat `seat`'s deck is back in place.
func _assert_settled(seat: int) -> void:
	for back: Control in _seats[seat].deck_backs():
		assert_float(back.offset_left).is_equal(0.0)
		assert_float(back.offset_right).is_equal(0.0)


func test_a_token_removed_from_the_game_fades_out_where_it_stood() -> void:
	var token := Cards.battle(1, 1000, "TOK")
	token["traits"] = [CardEnums.CardTrait.TOKEN]
	_seats[0].sync_to_state(_player(0, {"zone_cards": {3: token}}))
	await get_tree().process_frame
	var zone: Rect2 = _seats[0].zone_slots[3].get_global_rect()
	# Host order: the token is gone from the state before the flight.
	_seats[0].sync_to_state(_player(0, {}))

	_queue.enqueue(CardFlight.make(["TOK"], _loc(0, LogPlace.AREA_ZONE, 3), {},
			CardFlight.CAUSE_REMOVE_FROM_GAME, 1))

	var alphas: Array[float] = []
	var away := {"v": false}
	# How it ends is read as it leaves the tree: one long frame can cover
	# the whole fade (hunterdurbin/godzilla-sim-issue-tracker#299).
	var tracks: Array[FlightTrack] = []
	await _watch(func(flying: Array) -> void:
		for c: Control in flying:
			if tracks.is_empty():
				tracks.append(FlightTrack.new(c))
			alphas.append(c.modulate.a)
			if not zone.grow(4.0).has_point(c.get_global_transform() * (c.size / 2.0)):
				away["v"] = true)
	assert_bool(alphas.is_empty()).override_failure_message("nothing stood in for the token").is_false()
	if tracks.is_empty():
		return
	assert_float(alphas.front()).is_equal(1.0)
	assert_bool(tracks[0].landed).override_failure_message("it never went").is_true()
	assert_float(tracks[0].last_alpha).is_less(0.5)
	assert_bool(away["v"]).override_failure_message("it fades where it stood").is_false()


func test_a_hand_card_put_into_the_deck_turns_face_down_as_it_lands() -> void:
	_seats[0].sync_to_state(_player(0, {"hand": [Cards.battle(1, 1000, "H")], "main_deck": _deck(2)}))
	await get_tree().process_frame
	_seats[0].sync_to_state(_player(0, {"main_deck": _deck(3)}))

	_queue.enqueue(CardFlight.make(["H"], _loc(0, LogPlace.AREA_HAND), _loc(0, LogPlace.AREA_DECK),
			CardFlight.CAUSE_DECK_MOVE, 1))

	var faces: Array[bool] = []
	# How it lands is read as it leaves the tree: the last frame seen in
	# flight can be before its turn (hunterdurbin/godzilla-sim-issue-tracker#299).
	var tracks: Array[FlightTrack] = []
	await _watch(func(flying: Array) -> void:
		for c: Control in flying:
			if tracks.is_empty():
				tracks.append(FlightTrack.new(c))
			faces.append(c.is_face_down))
	assert_bool(faces.is_empty()).is_false()
	if tracks.is_empty():
		return
	assert_bool(faces.front()).override_failure_message("it leaves the hand as the hand showed it").is_false()
	assert_bool(tracks[0].landed).override_failure_message("it never landed").is_true()
	assert_bool(tracks[0].last_face_down).override_failure_message("it lands face down").is_true()
	assert_str(_seats[0]._deck_count_badge.text).is_equal("3")


func test_the_discard_pile_keeps_the_cards_leaving_it_until_each_takes_off() -> void:
	_queue.speed_override = 0.5
	_seats[0].sync_to_state(_player(0, {}, ["A", "B", "C"]))
	await get_tree().process_frame
	# Host order: the refill already emptied the pile.
	_seats[0].sync_to_state(_player(0, {"main_deck": [Cards.battle(1, 1000, "A"), Cards.battle(1, 1000, "B"),
			Cards.battle(1, 1000, "C")]}))
	_queue.enqueue(CardFlight.make(["A", "B", "C"], _loc(0, LogPlace.AREA_DISCARD), _loc(0, LogPlace.AREA_DECK),
			CardFlight.CAUSE_DECK_REFILL, 1))

	var discard: Array[String] = [_seats[0]._discard_count_badge.text]
	var deck: Array[String] = [_seats[0]._deck_count_badge.text]
	await _watch(func(_flying: Array) -> void:
		if discard.back() != _seats[0]._discard_count_badge.text:
			discard.append(_seats[0]._discard_count_badge.text)
		if deck.back() != _seats[0]._deck_count_badge.text:
			deck.append(_seats[0]._deck_count_badge.text))
	assert_array(discard).contains_exactly(["3", "2", "1", "0"])
	assert_array(deck).contains_exactly(["0", "1", "2", "3"])


func test_a_card_placed_under_a_zone_card_lands_on_the_zone_without_hiding_its_top_card() -> void:
	_seats[0].sync_to_state(_player(0, {"zone_cards": {2: Cards.battle(1, 1000, "TOP")}}, ["R"]))
	await get_tree().process_frame
	var state := _player(0, {"zone_cards": {2: Cards.battle(1, 1000, "TOP")}})
	state.add_card_under_zone(2, Cards.battle(1, 1000, "R"))
	_seats[0].sync_to_state(state)

	_queue.enqueue(CardFlight.make(["R"], _loc(0, LogPlace.AREA_DISCARD), _loc(0, LogPlace.AREA_ZONE, 2),
			CardFlight.CAUSE_PLACE_UNDER, 1, true))

	var top: Control = _seats[0].zone_slots[2].get_card()
	assert_object(top).is_not_null()
	if top:
		assert_float(top.modulate.a).is_equal(1.0)
	var flew := {"v": false}
	await _watch(func(flying: Array) -> void:
		if not flying.is_empty():
			flew["v"] = true)
	assert_bool(flew["v"]).is_true()

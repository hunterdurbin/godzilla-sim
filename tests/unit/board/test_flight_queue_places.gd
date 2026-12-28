extends GdUnitTestSuite

## FlightQueue against FakePlaces (docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#265): what the queue asks
## of the place at each end of a flight, and when. The queue reaches places
## only through its injected `places`; real places are held to the same
## seam by test_flight_place_contract.gd.

const FakePlace := preload("res://tests/fixtures/fake_flight_place.gd")
const BoardReads := preload("res://tests/fixtures/board_reads.gd")
const CARD_SCENE := preload("res://scenes/cards/Card.tscn")

var _root: Control
var _queue: FlightQueue
## Every place the queue asked for, by "side|area|index".
var _places: Dictionary[String, FakePlace] = {}
## Every location the queue asked about, as given.
var _asked: Array[Dictionary] = []
## The calls of every place, in order ("deck0 take_off 0").
var _journal: Array[String] = []


func before_test() -> void:
	_places.clear()
	_asked.clear()
	_journal.clear()
	_root = auto_free(Control.new())
	_root.size = Vector2(1600, 1200)
	_queue = FlightQueue.new()
	_queue.places = _place
	_root.add_child(_queue)
	add_child(_root)
	_queue.speed_override = 4.0


func after_test() -> void:
	_queue.clear()


## The queue's `places`: a FakePlace per location, none off the board.
func _place(loc: Dictionary) -> FlightPlace:
	_asked.append(loc)
	if LogPlace.side_of(loc) < 0:
		return null
	return _fake(loc)


## The FakePlace at `loc`, made on first use.
func _fake(loc: Dictionary) -> FakePlace:
	var key := "%s%d" % [LogPlace.area_of(loc), LogPlace.side_of(loc)]
	if LogPlace.index_of(loc) >= 0:
		key += "_%d" % LogPlace.index_of(loc)
	if not _places.has(key):
		var place := FakePlace.new()
		place.label = key
		place.journal = _journal
		_places[key] = place
	return _places[key]


func _deck_to_discard(ids: Array) -> Dictionary:
	return CardFlight.make(ids, LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.location(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DECK_REFILL, 1)


## A shuffle of seat 0's deck: no card travels, the deck moves in place.
func _shuffle() -> Dictionary:
	var deck := LogPlace.location(0, LogPlace.AREA_DECK)
	return CardFlight.make([], deck, deck, CardFlight.CAUSE_DECK_SHUFFLE, 1)


## Waits until `place` noted a call starting with `prefix` (true), or 600
## frames (false).
func _until_called(place: FakePlace, prefix: String) -> bool:
	for _i in range(600):
		if not place.calls_of(prefix).is_empty():
			return true
		await get_tree().process_frame
	return false


## Waits until the queue is idle, or 600 frames; `each_frame`, when given,
## is called every frame until then.
func _until_idle(each_frame: Callable = Callable()) -> void:
	for _i in range(600):
		if each_frame.is_valid():
			each_frame.call()
		if not _queue.is_busy():
			return
		await get_tree().process_frame


func test_a_queued_flight_holds_both_ends_in_the_frame_it_is_queued() -> void:
	_queue.enqueue(_deck_to_discard(["A", "B"]))

	assert_array(_journal).contains_exactly(["deck0 hold leaving", "discard0 hold arriving"])
	var leaving: FlightLeg = _places["deck0"].legs[0]
	assert_bool(leaving.leaving).is_true()
	assert_str(leaving.area()).is_equal(LogPlace.AREA_DECK)
	assert_array(leaving.ids()).contains_exactly(["A", "B"])
	assert_str(leaving.kind).is_equal(FlightQueue.KIND_DIRECT)
	assert_bool(leaving.is_stack).is_false()
	var arriving: FlightLeg = _places["discard0"].legs[0]
	assert_bool(arriving.leaving).is_false()
	assert_str(arriving.area()).is_equal(LogPlace.AREA_DISCARD)


func test_each_card_takes_off_then_lands_once() -> void:
	_queue.enqueue(_deck_to_discard(["A", "B"]))
	await _until_idle()

	assert_array(_places["deck0"].calls_of("take_off")).contains_exactly(["take_off 0", "take_off 1"])
	assert_array(_places["discard0"].calls_of("land")).contains_exactly(["land 0", "land 1"])
	for k in range(2):
		var took := _journal.find("deck0 take_off %d" % k)
		var landed := _journal.find("discard0 land %d" % k)
		assert_int(took).override_failure_message("card %d takes off before it lands: %s" % [k, _journal]) \
				.is_less(landed)


func test_the_leaving_end_hears_each_card_land_after_the_arriving_end_shows_it() -> void:
	# A victory step onto the other seat's board: the leaving end (the
	# monster's place) is told each landing (LeavingHold.landed, decision 7
	# of hunterdurbin/godzilla-sim-issue-tracker#266).
	_queue.enqueue(CardFlight.make(["T-MON"], LogPlace.location(1, LogPlace.AREA_MONSTER, 7),
			LogPlace.location(0, LogPlace.AREA_ZONE, 7), CardFlight.CAUSE_ADVANCE, 1))
	_queue.enqueue(_deck_to_discard(["A", "B"]))
	await _until_idle()

	assert_array(_places["monster1_7"].calls_of("heard")).contains_exactly(["heard land 0"])
	assert_array(_places["deck0"].calls_of("heard")).contains_exactly(
			["heard land 0", "heard land 1"])
	for k in range(2):
		var landed := _journal.find("discard0 land %d" % k)
		var heard := _journal.find("deck0 heard land %d" % k)
		assert_int(landed).override_failure_message("card %d: %s" % [k, _journal]) \
				.is_between(0, heard - 1)
	var step := _journal.find("zone0_7 land 0")
	assert_int(step).is_between(0, _journal.find("monster1_7 heard land 0") - 1)


func test_speed_off_mid_queue_takes_off_and_lands_without_a_pose() -> void:
	_queue.enqueue(_deck_to_discard(["A"]))
	_queue.speed_override = 0.0 # before the group starts: it plays at Off
	await _until_idle()

	assert_array(_journal).contains_exactly([
		"deck0 hold leaving", "discard0 hold arriving", "deck0 take_off 0", "discard0 land 0",
		"deck0 heard land 0",
	])


func test_off_holds_nothing() -> void:
	_queue.speed_override = 0.0
	_queue.enqueue(_deck_to_discard(["A"]))

	assert_array(_journal).is_empty()
	assert_bool(_queue.is_busy()).is_false()


func test_a_landing_place_not_shown_lands_the_card_with_no_flight() -> void:
	_fake(LogPlace.location(0, LogPlace.AREA_DISCARD)).shown = false
	_queue.enqueue(_deck_to_discard(["A"]))
	await get_tree().process_frame
	await get_tree().process_frame

	assert_array(_places["discard0"].calls_of("land")).contains_exactly(["land 0"])
	assert_int(_queue._flying.size()).is_equal(0)
	assert_bool(_queue.is_busy()).is_false()


func test_a_landing_place_shown_flies_the_card_to_its_pose() -> void:
	var discard := _fake(LogPlace.location(0, LogPlace.AREA_DISCARD))
	discard.rect = Rect2(900, 600, 150, 210)
	_queue.speed_override = 0.5
	_queue.enqueue(_deck_to_discard(["A"]))
	await get_tree().process_frame
	await get_tree().process_frame

	assert_int(_queue._flying.size()).override_failure_message("the card flies").is_equal(1)
	await _until_idle()
	assert_int(_queue._flying.size()).is_equal(0)
	assert_array(discard.calls_of("land")).contains_exactly(["land 0"])


func test_clear_resets_every_place_used_once_and_drops_what_was_queued() -> void:
	_queue.enqueue(_deck_to_discard(["A"]))
	_queue.clear()
	await get_tree().process_frame
	await get_tree().process_frame
	_queue.clear()

	assert_array(_places["deck0"].calls_of("reset")).has_size(1)
	assert_array(_places["discard0"].calls_of("reset")).has_size(1)
	assert_array(_places["deck0"].calls_of("take_off")).is_empty()
	assert_array(_places["discard0"].calls_of("land")).is_empty()


func test_a_stand_in_the_place_hands_over_flies_and_is_freed_on_landing() -> void:
	var stand_in: Control = CARD_SCENE.instantiate()
	stand_in.top_level = true
	_root.add_child(stand_in)
	_fake(LogPlace.location(0, LogPlace.AREA_DECK)).stand_in = stand_in
	_queue.enqueue(_deck_to_discard(["A"]))
	await _until_idle()
	await get_tree().process_frame

	assert_bool(is_instance_valid(stand_in)).override_failure_message("the queue frees it").is_false()
	# It flies from where its stand-in stands: the leaving end is asked its
	# pose only once the card took off, to follow the place as the board is
	# laid out (hunterdurbin/godzilla-sim-issue-tracker#335).
	var calls: Array[String] = _places["deck0"].calls
	var first_pose := -1
	for i in range(calls.size()):
		if calls[i].begins_with("pose"):
			first_pose = i
			break
	assert_bool(first_pose < 0 or first_pose > calls.find("take_off 0")) \
			.override_failure_message("no leaving pose before take-off: %s" % [calls]).is_true()


## A flight from seat 0's zone `zone` to its discard pile, in group `group`.
func _zone_to_discard(id: String, zone: int, group: int) -> Dictionary:
	return CardFlight.make([id], LogPlace.location(0, LogPlace.AREA_ZONE, zone),
			LogPlace.location(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY, group)


## hunterdurbin/godzilla-sim-issue-tracker#335: the place moves (an All
## Together turn change resizes its board) while its stand-in waits behind
## an earlier group; the stand-in follows it.
func test_a_stand_in_waiting_behind_an_earlier_group_follows_its_place() -> void:
	_queue.speed_override = 0.25 # the first group plays for many frames
	var waiting := _fake(LogPlace.location(0, LogPlace.AREA_ZONE, 1))
	waiting.stands_in = true
	_queue.enqueue(_deck_to_discard(["A"]))
	_queue.enqueue(_zone_to_discard("B", 1, 2))
	assert_int(waiting.stood_in.size()).is_equal(1)
	var fly := waiting.stood_in[0]

	waiting.rect = Rect2(400, 300, 30, 42)
	await get_tree().process_frame
	await get_tree().process_frame

	assert_array(waiting.calls_of("take_off")).override_failure_message(
			"still waiting behind the first group").is_empty()
	assert_vector(fly.position).is_equal_approx(Vector2(400, 300), Vector2(0.01, 0.01))
	assert_vector(fly.scale).is_equal_approx(Vector2(30, 42) / fly.size, Vector2(0.001, 0.001))
	await _until_idle()


## The flight cards on the stage now (FlightQueue.FLIGHT_CARD_GROUP).
func _flight_cards() -> Array[Control]:
	var out: Array[Control] = []
	for node: Node in get_tree().get_nodes_in_group(FlightQueue.FLIGHT_CARD_GROUP):
		if node is Control and _root.is_ancestor_of(node) and not node.is_queued_for_deletion():
			out.append(node as Control)
	return out


## hunterdurbin/godzilla-sim-issue-tracker#335 (review): the place a card
## flies to moves mid-flight (an All Together turn change); the card lands
## where the place is now.
func test_a_card_in_flight_lands_where_its_place_is_now() -> void:
	_queue.speed_override = 0.25 # a flight many frames long
	_queue.enqueue(_deck_to_discard(["A"]))
	var discard := _places["discard0"]
	assert_bool(await _until_called(_places["deck0"], "take_off")).is_true()
	await get_tree().process_frame
	discard.rect = Rect2(900, 700, 30, 42)
	var last := Vector2.INF
	for _i in range(600):
		var flying := _flight_cards()
		if flying.is_empty():
			break
		last = flying[0].position
		await get_tree().process_frame
	assert_float(last.distance_to(Vector2(900, 700))).override_failure_message(
			"the last frame of the flight is at the moved place: %s" % last).is_less(25.0)


## hunterdurbin/godzilla-sim-issue-tracker#335 (review): a reveal held where
## its card is follows the place as it moves.
func test_a_reveal_is_held_where_its_place_is_now() -> void:
	_queue.speed_override = 0.25 # a long hold
	var deck_loc := LogPlace.location(0, LogPlace.AREA_DECK)
	_queue.enqueue(CardFlight.make(["A"], deck_loc, deck_loc, CardFlight.CAUSE_REVEAL, 1))
	# Past the flip (2 × FLIP_TIME / speed), into the hold (2.8 s).
	await get_tree().create_timer(1.0).timeout
	var flying := _flight_cards()
	assert_int(flying.size()).is_equal(1)
	if flying.is_empty():
		return
	_places["deck0"].rect = Rect2(700, 500, 75, 105)
	await get_tree().process_frame
	await get_tree().process_frame

	assert_vector(flying[0].position).is_equal_approx(Vector2(700, 500), Vector2(0.5, 0.5))
	_queue.speed_override = 4.0
	await _until_idle()


## hunterdurbin/godzilla-sim-issue-tracker#335: a place that never hands its
## stand-in over leaves a loose card; a frame after the queue drains (the
## Quiet board) the queue frees it and says so.
func test_a_stand_in_its_place_never_hands_over_is_freed_at_the_quiet_board() -> void:
	var broken := _fake(LogPlace.location(0, LogPlace.AREA_ZONE, 1))
	broken.stands_in = true
	broken.forgets_stand_in = true
	var freed: Array[String] = []
	_queue.loose_card_freed.connect(func(origin: String) -> void: freed.append(origin))
	_queue.enqueue(_zone_to_discard("B", 1, 1))
	var fly := broken.stood_in[0]
	await _until_idle()

	assert_bool(fly.is_queued_for_deletion()).override_failure_message(
			"not yet: the net waits a frame past the drain").is_false()
	await get_tree().process_frame
	await get_tree().process_frame

	assert_array(freed).has_size(1)
	assert_str(freed[0] if not freed.is_empty() else "").contains("cause=destroy").contains("side=0")
	assert_bool(not is_instance_valid(fly) or fly.is_queued_for_deletion()) \
			.override_failure_message("the loose stand-in is freed").is_true()


func test_a_quiet_board_with_no_loose_card_frees_nothing() -> void:
	var place := _fake(LogPlace.location(0, LogPlace.AREA_ZONE, 1))
	place.stands_in = true
	var freed: Array[String] = []
	_queue.loose_card_freed.connect(func(origin: String) -> void: freed.append(origin))
	_queue.enqueue(_zone_to_discard("B", 1, 1))
	await _until_idle()
	await get_tree().process_frame
	await get_tree().process_frame

	assert_array(freed).is_empty()


func test_a_token_has_no_place_to_leave_and_still_lands() -> void:
	var zone := LogPlace.location(0, LogPlace.AREA_ZONE, 2)
	_queue.enqueue(CardFlight.make(["TOKEN"], {}, zone, CardFlight.CAUSE_PLAY_BATTLE, 1))
	await _until_idle()

	assert_bool(_asked.any(func(loc: Dictionary) -> bool: return loc.is_empty())) \
			.override_failure_message("the queue asks where the token leaves from").is_true()
	assert_array(_places.keys()).contains_exactly(["zone0_2"])
	assert_str(_places["zone0_2"].legs[0].kind).is_equal(FlightQueue.KIND_SHOWCASE)
	assert_array(_places["zone0_2"].calls_of("land")).contains_exactly(["land 0"])


func test_each_leg_carries_its_places_side_answer() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#302: the place says whether it
	# is on the viewer's side; the queue copies it onto the leg it holds.
	_fake(LogPlace.location(0, LogPlace.AREA_DECK)).viewers_side = false
	_queue.enqueue(_deck_to_discard(["A"]))

	assert_bool(_places["deck0"].legs[0].is_viewers_side).is_false()
	assert_bool(_places["discard0"].legs[0].is_viewers_side).is_true()


func test_a_card_leaving_no_place_takes_its_arriving_places_side() -> void:
	# A token (no place where it leaves) the queue draws itself: the arriving
	# place answers whose card it is (#302).
	var zone := LogPlace.location(1, LogPlace.AREA_ZONE, 2)
	_fake(zone).viewers_side = false
	_queue.enqueue(CardFlight.make(["TOKEN"], {}, zone, CardFlight.CAUSE_PLAY_BATTLE, 1))

	var flags: Array[bool] = []
	await _until_idle(func() -> void:
		for fly: Control in BoardReads.stand_ins(_root):
			flags.append(fly.is_viewers_card))
	assert_bool(flags.is_empty()).override_failure_message("nothing flew").is_false()
	assert_bool(flags.has(true)).override_failure_message("the token flew as the viewer's card").is_false()


func test_a_field_move_a_pending_flight_takes_on_is_held_taken_on() -> void:
	# Two steps of one stack: zone 1 → 2, then 2 → 3, the second queued while
	# the first is still to land.
	var zone := func(i: int) -> Dictionary: return LogPlace.location(0, LogPlace.AREA_ZONE, i)
	_queue.enqueue(CardFlight.make(["A"], zone.call(1), zone.call(2), CardFlight.CAUSE_MOVE, 1))
	_queue.enqueue(CardFlight.make(["A"], zone.call(2), zone.call(3), CardFlight.CAUSE_MOVE, 2))

	var first: FlightLeg = _places["zone0_1"].legs[0]
	assert_bool(first.is_stack).is_true()
	assert_bool(first.taken_on).override_failure_message("nothing takes the first step on") \
			.is_false()
	var at_two: Array[FlightLeg] = _places["zone0_2"].legs
	var second: Array[FlightLeg] = at_two.filter(func(leg: FlightLeg) -> bool: return leg.leaving)
	assert_int(second.size()).is_equal(1)
	if second.size() == 1:
		assert_bool(second[0].taken_on) \
				.override_failure_message("the second step takes the first one's card on").is_true()
	assert_bool(at_two.any(func(leg: FlightLeg) -> bool: return not leg.leaving and leg.taken_on)) \
			.override_failure_message("only a leaving end is taken on").is_false()


func test_an_in_place_motion_plays_for_the_scaled_time_and_lands_when_it_ends() -> void:
	var deck := _fake(LogPlace.location(0, LogPlace.AREA_DECK))
	deck.moves = true
	_queue.enqueue(_shuffle())
	assert_bool(await _until_called(deck, "animate")).is_true()

	assert_array(deck.calls_of("animate")).contains_exactly(
			["animate %.3f" % (FlightQueue.JOSTLE_TIME / 4.0)])
	for _i in range(30): # long past the motion's time: the queue waits for its signal
		await get_tree().process_frame
	assert_bool(_queue.is_busy()).is_true()
	assert_array(deck.calls_of("land")).is_empty()
	deck.moved.emit()
	await _until_idle()
	assert_array(deck.calls_of("land")).contains_exactly(["land 0"])


func test_at_off_an_in_place_motion_is_not_asked_for_and_lands_at_once() -> void:
	var deck := _fake(LogPlace.location(0, LogPlace.AREA_DECK))
	deck.moves = true
	_queue.enqueue(_shuffle())
	_queue.speed_override = 0.0 # before the group starts: it plays at Off
	await get_tree().process_frame
	await get_tree().process_frame

	assert_bool(_queue.is_busy()).is_false()
	assert_array(deck.calls_of("pose")).is_empty()
	assert_array(deck.calls_of("animate")).is_empty()
	assert_array(deck.calls_of("land")).contains_exactly(["land 0"])


func test_an_in_place_motion_cut_short_by_clear_lands_nothing() -> void:
	var deck := _fake(LogPlace.location(0, LogPlace.AREA_DECK))
	deck.moves = true
	_queue.enqueue(_shuffle())
	assert_bool(await _until_called(deck, "animate")).is_true()
	_queue.clear()
	deck.moved.emit() # the motion reports its end after the reset

	assert_bool(_queue.is_busy()).is_false()
	assert_array(deck.calls_of("land")).is_empty()


func test_a_place_not_shown_plays_no_motion_and_lands_at_once() -> void:
	var deck := _fake(LogPlace.location(0, LogPlace.AREA_DECK))
	deck.moves = true
	deck.shown = false
	_queue.enqueue(_shuffle())
	await get_tree().process_frame
	await get_tree().process_frame

	assert_bool(_queue.is_busy()).is_false()
	assert_array(deck.calls_of("animate")).is_empty()
	assert_array(deck.calls_of("land")).contains_exactly(["land 0"])


# --- Rematch (hunterdurbin/godzilla-sim-issue-tracker#298) ---

const SessionTree := preload("res://tests/fixtures/session_tree.gd")


## A FlightQueue with this suite's places under a stub GameBoard holding a
## GameSession (SessionTree), so it binds as on the real board. The suite's
## own `_queue` stays as it is; free the returned tree's board.
func _session_queue() -> SessionTree:
	var tree := SessionTree.new(self)
	var queue := FlightQueue.new()
	queue.name = "FlightQueue"
	queue.places = _place
	queue.speed_override = 0.25
	tree.board.add_child(queue)
	return tree


func _queue_of(tree: SessionTree) -> FlightQueue:
	return tree.board.get_node("FlightQueue") as FlightQueue


func test_a_client_rematch_drops_its_flights_and_releases_every_hold() -> void:
	var tree := _session_queue()
	var queue := _queue_of(tree)
	var session := tree.session
	assert_object(session.turn_manager).is_null() # a client peer
	session.mark_client_started()
	_fake(LogPlace.location(0, LogPlace.AREA_DISCARD)).rect = Rect2(900, 600, 150, 210)
	queue.enqueue(_deck_to_discard(["A"]))
	var flying: Array[Control] = []
	for _i in range(60):
		await get_tree().process_frame
		flying.assign(queue._flying)
		if not flying.is_empty():
			break
	assert_int(flying.size()).override_failure_message("the card flies").is_equal(1)
	assert_bool(queue.is_busy()).is_true()

	session.reset_match()
	await get_tree().process_frame

	assert_bool(queue.is_busy()).is_false()
	assert_array(_places["deck0"].calls_of("reset")).has_size(1)
	assert_array(_places["discard0"].calls_of("reset")).has_size(1)
	assert_bool(is_instance_valid(flying[0])) \
			.override_failure_message("the flying card is freed").is_false()
	assert_array(_places["discard0"].calls_of("land")).is_empty()
	tree.board.free()


## Guard: a host's (and solo's) rematch clears exactly once — match_reset
## clears, and session_started's _bind clears nothing more.
func test_guard_a_host_rematch_resets_each_place_once() -> void:
	var tree := _session_queue()
	var queue := _queue_of(tree)
	var session := tree.session
	session.start_host_session(CardData, 0, {"turn_number": 3}, SessionConfig.new())
	queue.enqueue(_deck_to_discard(["A"]))

	# A host's (and solo's) rematch: the reset, then the next match.
	session.reset_match()
	session.start_host_session(CardData, 0, {"turn_number": 3}, SessionConfig.new())

	assert_array(_places["deck0"].calls_of("reset")).has_size(1)
	assert_array(_places["discard0"].calls_of("reset")).has_size(1)
	assert_bool(queue.is_busy()).is_false()
	session.discard_match()
	tree.board.free()

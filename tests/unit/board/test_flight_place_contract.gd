extends GdUnitTestSuite

## The FlightPlace contract (docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#265): every real place
## passes it, on a bare PlayerBoard.tscn (no GameBoard, no FlightQueue).
## Each case runs over every place of `_specs` — the hand, the deck, the
## discard pile, a zone, a strategy zone, the monster, the monster deck, the
## rage stack and its supply — and both ends of a flight there, and compares what the
## board shows (`_view`) rather than how the place keeps it:
## - `hold` gives a LeavingHold for a leaving end, an ArrivingHold for an
##   arriving one, and every `pose` is a pose;
## - a card takes off or lands once: a second call does nothing;
## - `reset` drops every hold, and a hold made before it does nothing;
## - a place not shown poses `shown = false`.
## The places are `PlayerBoard.flight_place` (its BoardHandPlace,
## DiscardPlace, DeckPlace, RagePlace, RageSupplyPlace, a FieldPlace per
## zone and strategy zone, MonsterPlace and MonsterDeckPlace) and
## the replay viewer's HandPanelPlace (a
## hand-panel row of its own here); a new adapter joins `_specs`. The view
## counts the stand-ins a place made and has not handed over (`_root` is
## the stage; the queue frees what `take_off` hands it). The board's own
## cases reset its places as FlightQueue.clear does
## (`PlayerBoard.reset_flight_places`).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
const BoardReads := preload("res://tests/fixtures/board_reads.gd")

const ZONE := 3
const MONSTER_ZONE := 1
const SUPPLY := "rage_supply"

var _root: Control
var _board: PlayerBoardScript
var _hand: CardManager
## A replay hand panel's row (H1, H2, N1, N2) and its place.
var _panel_grid: HBoxContainer
var _panel: HandPanelPlace


func before_test() -> void:
	_root = auto_free(Control.new())
	_root.size = Vector2(1600, 900)
	_board = load("res://scenes/board/PlayerBoard.tscn").instantiate()
	_board.player_id = 0
	_board.size = Vector2(1200, 400)
	_hand = load("res://scenes/cards/CardManager.tscn").instantiate()
	_hand.position = Vector2(0, 450)
	_root.add_child(_hand)
	_board.hand_manager = _hand
	_root.add_child(_board)
	_panel_grid = HBoxContainer.new()
	_panel_grid.position = Vector2(0, 700)
	for id: String in ["H1", "H2", "N1", "N2"]:
		var card: Control = load("res://scenes/cards/Card.tscn").instantiate()
		_panel_grid.add_child(card)
		card.set_card_data_dict(Cards.battle(1, 1000, id))
	_root.add_child(_panel_grid)
	_panel = HandPanelPlace.new(_panel_grid, true)
	add_child(_root)
	_board.sync_to_state(_state([]))
	await get_tree().process_frame


## The board's state: two hand cards (and `new_hand` after them), a deck,
## a discard pile, a battle card in zone ZONE, a strategy card, the monster
## in its first zone, and two rage.
func _state(new_hand: Array) -> PlayerState:
	var hand: Array = []
	for id: String in ["H1", "H2"] + new_hand:
		hand.append(Cards.battle(1, 1000, id))
	var deck: Array = []
	for i in range(5):
		deck.append(Cards.battle(1, 1000, "DECK_%d" % i))
	var player: PlayerState = States.make_state({"allow_illegal": true, "p0": {
		"hand": hand, "main_deck": deck, "rage": 2, "monster_zone": MONSTER_ZONE,
		"zone_cards": {ZONE: Cards.battle(1, 1000, "Z3")},
		"strategy_zones": [Cards.strategy(1, "S0")],
	}}).players[0]
	for id: String in ["D1", "D2"]:
		player.discard_pile.append(Cards.battle(1, 1000, id))
	return player


## One place of the board and a flight from it and to it: `leave` and
## `arrive` are [ids of hold A, ids of hold B, the other end, cause].
func _specs() -> Array[Dictionary]:
	var rage: Array = [CardFlight.RAGE_CARD_ID]
	return [
		{"area": LogPlace.AREA_HAND, "index": -1,
			"leave": [["H1"], ["H2"], LogPlace.AREA_DISCARD, CardFlight.CAUSE_EFFECT_DISCARD],
			"arrive": [["N1"], ["N2"], LogPlace.AREA_DECK, CardFlight.CAUSE_DRAW]},
		{"area": LogPlace.AREA_HAND, "index": -1, "panel": true,
			"leave": [["H1"], ["H2"], LogPlace.AREA_DISCARD, CardFlight.CAUSE_EFFECT_DISCARD],
			"arrive": [["N1"], ["N2"], LogPlace.AREA_DECK, CardFlight.CAUSE_DRAW]},
		{"area": LogPlace.AREA_DECK, "index": -1,
			"leave": [[""], [""], LogPlace.AREA_HAND, CardFlight.CAUSE_DRAW],
			"arrive": [[""], [""], LogPlace.AREA_HAND, CardFlight.CAUSE_DECK_MOVE]},
		{"area": LogPlace.AREA_DECK, "index": -1,
			# A play from the deck (a Showcase); the pile refilling the deck.
			"leave": [["DECK_4"], ["DECK_3"], LogPlace.AREA_ZONE, CardFlight.CAUSE_PLAY_BATTLE],
			"arrive": [["D1"], ["D2"], LogPlace.AREA_DISCARD, CardFlight.CAUSE_DECK_REFILL]},
		{"area": LogPlace.AREA_DISCARD, "index": -1,
			# D9 has left the pile in the state already (a host's board).
			"leave": [["D9"], ["D9"], LogPlace.AREA_HAND, CardFlight.CAUSE_ADD_TO_HAND],
			"arrive": [["D2"], ["D2"], LogPlace.AREA_HAND, CardFlight.CAUSE_EFFECT_DISCARD]},
		{"area": LogPlace.AREA_DISCARD, "index": -1,
			# A play from the pile (a Showcase); D2 still on it (a client's
			# board). A Showcase never lands on the pile: a burst discard does.
			"leave": [["D2"], ["D2"], LogPlace.AREA_ZONE, CardFlight.CAUSE_PLAY_BATTLE],
			"arrive": [["D1"], ["D1"], LogPlace.AREA_ZONE, CardFlight.CAUSE_BURST_DISCARD]},
		{"area": LogPlace.AREA_ZONE, "index": ZONE,
			"leave": [["Z3"], ["Z3"], LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY],
			"arrive": [["Z3"], ["Z3"], LogPlace.AREA_HAND, CardFlight.CAUSE_PLAY_BATTLE]},
		{"area": LogPlace.AREA_STRATEGY, "index": 0,
			"leave": [["S0"], ["S0"], LogPlace.AREA_DISCARD, CardFlight.CAUSE_STRATEGY_CLEAR],
			"arrive": [["S0"], ["S0"], LogPlace.AREA_HAND, CardFlight.CAUSE_PLAY_STRATEGY]},
		{"area": LogPlace.AREA_MONSTER, "index": MONSTER_ZONE - 1,
			"leave": [["T-MON"], ["T-MON"], LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY],
			"arrive": [["T-MON"], ["T-MON"], LogPlace.AREA_HAND, CardFlight.CAUSE_PLAY_MONSTER]},
		{"area": LogPlace.AREA_MONSTER_DECK, "index": -1,
			# An effect's monster play; a card put on the monster deck.
			"leave": [["M-NEXT"], ["M-NEXT"], LogPlace.AREA_MONSTER, CardFlight.CAUSE_PLAY_MONSTER],
			"arrive": [[""], [""], LogPlace.AREA_HAND, CardFlight.CAUSE_DECK_MOVE]},
		{"area": LogPlace.AREA_RAGE, "index": -1,
			"leave": [rage, rage, SUPPLY, CardFlight.CAUSE_RAGE_DECREASE],
			"arrive": [rage, rage, SUPPLY, CardFlight.CAUSE_RAGE_INCREASE]},
		{"area": SUPPLY, "index": -1,
			"leave": [rage, rage, LogPlace.AREA_RAGE, CardFlight.CAUSE_RAGE_INCREASE],
			"arrive": [rage, rage, LogPlace.AREA_RAGE, CardFlight.CAUSE_RAGE_DECREASE]},
	]


func _place(spec: Dictionary) -> FlightPlace:
	if spec.get("panel", false):
		return _panel
	return _board.flight_place(spec["area"], spec["index"])


## Hold `which` (0 = A, 1 = B) of `spec`'s leaving or arriving end.
func _hold(spec: Dictionary, leaving: bool, which: int) -> FlightHold:
	var end: Array = spec["leave" if leaving else "arrive"]
	return _hold_at(spec["area"], end[which], leaving, end[2], end[3], spec["index"], _place(spec))


## Seat 0's end at `area` (place `index`) of a flight of `ids` (`cause`)
## leaving for, or arriving from, `there` (an area; `area` itself for a
## card that comes back), held on that place: `at`, else the board's
## `flight_place`. `off_speed`: its leg has no stage, as FlightQueue leaves
## it when it lands a card at speed Off (`FlightQueue._take_off_place`).
func _hold_at(area: String, ids: Array, leaving: bool, there: String, cause: String,
		index: int = -1, at: FlightPlace = null, off_speed: bool = false) -> FlightHold:
	var here := LogPlace.location(0, area, index)
	var other := here if there == area else LogPlace.location(0, there)
	var flight := CardFlight.make(ids, here if leaving else other, other if leaving else here,
			cause, 1)
	var place := at if at else _board.flight_place(area, index)
	return place.hold(_leg(flight, here, leaving, off_speed))


## Both ends of one flight of `ids` (`cause`) from seat 0's `from` to its
## `to` (areas; the same area for a card that comes back), held on the
## board's places as FlightQueue holds them: [the LeavingHold, the
## ArrivingHold], sharing the flight.
func _both_ends(ids: Array, from: String, to: String, cause: String) -> Array[FlightHold]:
	var start := LogPlace.location(0, from)
	var end := LogPlace.location(0, to)
	var flight := CardFlight.make(ids, start, end, cause, 1)
	return [_board.flight_place(from).hold(_leg(flight, start, true, false)),
			_board.flight_place(to).hold(_leg(flight, end, false, false))]


## End `at` of `flight` (leaving or not) as FlightQueue hands it over;
## `off_speed`, with no stage.
func _leg(flight: Dictionary, at: Dictionary, leaving: bool, off_speed: bool) -> FlightLeg:
	var kind: String = FlightQueue.KIND_BY_CAUSE.get(str(flight.get(CardFlight.KEY_CAUSE, "")), "")
	return FlightLeg.new(flight, at, leaving, kind, false, null if off_speed else _root)


## A board hand only claims the cards made in the frame its arrivals are
## held: make the new ones now. A hand panel's departures are the cards the
## row showed when the step began: note them now.
func _prepare(spec: Dictionary, leaving: bool) -> void:
	if spec.get("panel", false):
		if leaving:
			_panel.remember()
	elif spec["area"] == LogPlace.AREA_HAND and not leaving:
		_board.sync_to_state(_state([]))
		_board.sync_to_state(_state(["N1", "N2"]))


## Take card `k` off (the queue flies the stand-in handed over and frees
## it) or land it.
func _act(held: FlightHold, k: int) -> void:
	if held is LeavingHold:
		var stand_in := (held as LeavingHold).take_off(k)
		if stand_in:
			stand_in.free()
	else:
		(held as ArrivingHold).land(k)


## What the board shows: its piles' counts and top card, its rage, which
## hand and hand-panel cards show, which field cards show (and as what),
## and how many stand-ins stand on the stage.
func _view() -> Dictionary:
	var stand_ins := 0
	for child in _root.get_children():
		if child is Control and (child as Control).top_level and not child.is_queued_for_deletion():
			stand_ins += 1
	var view := {
		"stand-ins": stand_ins,
		"deck": _board.deck_shown_count(),
		"discard": _board.discard_shown().size(),
		"discard_top": _top_discard(),
		"rage": "%s/%d" % [_board.rage_label.text, _board.rage_stack_count()],
	}
	for card: Control in _hand.get_cards():
		if is_instance_valid(card) and not card.is_queued_for_deletion():
			view["hand " + str(card.card_data.get("id", ""))] = \
					not PlayerBoardScript.is_in_flight(card)
	for card: Node in _panel_grid.get_children():
		view["panel " + str(card.card_data.get("id", ""))] = \
				not PlayerBoardScript.is_in_flight(card as Control)
	var field: Array[Array] = [
		[LogPlace.AREA_ZONE, ZONE], [LogPlace.AREA_STRATEGY, 0], [LogPlace.AREA_MONSTER, -1],
	]
	for place: Array in field:
		var card := BoardReads.card_at(_board, place[0], place[1])
		view["%s %d" % place] = "%s %s" % [str(card.card_data.get("id", "")),
				str(not PlayerBoardScript.is_in_flight(card))] if card else "none"
	return view


## The id of the discard pile's top card as it shows ("" for none).
func _top_discard() -> String:
	var shown := _board.discard_shown()
	return str(shown.back().get("id", "")) if not shown.is_empty() else ""


func _label(spec: Dictionary, leaving: bool) -> String:
	return "%s%s %d %s" % ["panel " if spec.get("panel", false) else "", spec["area"],
			spec["index"],
			"leaving" if leaving else "arriving"]


func test_every_place_holds_the_end_it_is_asked_for() -> void:
	for spec in _specs():
		_place(spec).reset()
		assert_bool(_hold(spec, true, 0) is LeavingHold) \
				.override_failure_message(_label(spec, true)).is_true()
		assert_bool(_hold(spec, false, 0) is ArrivingHold) \
				.override_failure_message(_label(spec, false)).is_true()
		_place(spec).reset()


func test_every_pose_is_a_pose_before_and_after_its_card_moves() -> void:
	for spec in _specs():
		for leaving: bool in [true, false]:
			_place(spec).reset()
			_prepare(spec, leaving)
			var held := _hold(spec, leaving, 0)
			var label := _label(spec, leaving)
			assert_object(held.pose(0)).override_failure_message(label + " before").is_not_null()
			assert_object(held.pose(1)).override_failure_message(label + " past its cards") \
					.is_not_null()
			_act(held, 0)
			assert_object(held.pose(0)).override_failure_message(label + " after").is_not_null()
			_place(spec).reset()


func test_a_second_take_off_or_landing_does_nothing() -> void:
	for spec in _specs():
		for leaving: bool in [true, false]:
			_place(spec).reset()
			_prepare(spec, leaving)
			_hold(spec, leaving, 1)
			var only_b := _view()
			_place(spec).reset()
			_prepare(spec, leaving)
			var a := _hold(spec, leaving, 0)
			_hold(spec, leaving, 1)
			_act(a, 0)
			_act(a, 0)
			assert_dict(_view()).override_failure_message("%s: %s, holding only B: %s" % [
					_label(spec, leaving), _view(), only_b]).is_equal(only_b)
			_place(spec).reset()


func test_reset_drops_every_hold() -> void:
	for spec in _specs():
		for leaving: bool in [true, false]:
			_place(spec).reset()
			_prepare(spec, leaving)
			var unheld := _view()
			_hold(spec, leaving, 0)
			_hold(spec, leaving, 1)
			_place(spec).reset()
			assert_dict(_view()).override_failure_message("%s: %s, before: %s" % [
					_label(spec, leaving), _view(), unheld]).is_equal(unheld)


func test_a_hold_made_before_reset_does_nothing() -> void:
	for spec in _specs():
		for leaving: bool in [true, false]:
			_place(spec).reset()
			_prepare(spec, leaving)
			_hold(spec, leaving, 1)
			var only_b := _view()
			_place(spec).reset()
			_prepare(spec, leaving)
			var stale := _hold(spec, leaving, 0)
			_place(spec).reset()
			_hold(spec, leaving, 1)
			_act(stale, 0)
			assert_dict(_view()).override_failure_message("%s: %s, holding only B: %s" % [
					_label(spec, leaving), _view(), only_b]).is_equal(only_b)
			_place(spec).reset()


func test_a_leg_taken_on_is_handed_nothing_over() -> void:
	# A field move a pending flight takes on (FlightLeg.taken_on): that
	# flight's card flies on, so no place stands one in for it.
	for spec in _specs():
		_place(spec).reset()
		_prepare(spec, true)
		var end: Array = spec["leave"]
		var here := LogPlace.location(0, spec["area"], spec["index"])
		var flight := CardFlight.make(end[0], here, LogPlace.location(0, end[2]), end[3], 1)
		var leg := _leg(flight, here, true, false)
		leg.taken_on = true
		var held := _place(spec).hold(leg) as LeavingHold
		var stand_in := held.take_off(0)
		assert_object(stand_in).override_failure_message(_label(spec, true)).is_null()
		if stand_in:
			stand_in.free()
		_place(spec).reset()


func test_a_showcase_lands_unshown_or_card_shaped() -> void:
	# FlightQueue lands a Showcase at its pose's own fit (FlightPose.card_xf),
	# so a shown pose is card-shaped: an activation's card comes back to it.
	# Every place a Showcase can land on: a public card place. Not a hidden
	# area (CheckTiming flies no activation there) or the rage area (rage
	# cards are no cards, 3.4.2.1).
	for spec in _specs():
		var area: String = spec["area"]
		if LogPlace.HIDDEN_AREAS.has(area) or area in [LogPlace.AREA_RAGE, SUPPLY]:
			continue
		_place(spec).reset()
		_prepare(spec, false)
		var ids: Array = spec["arrive"][0]
		var held := _hold_at(spec["area"], ids, false, spec["area"], CardFlight.CAUSE_ACTIVATE,
				spec["index"], _place(spec))
		var pose := held.pose(0)
		if pose.shown:
			assert_float(pose.size.x / pose.size.y).override_failure_message(_label(spec, false)) \
					.is_equal_approx(FlightQueue.CARD_ASPECT, 0.001)
		_place(spec).reset()


func test_a_place_not_shown_poses_unshown() -> void:
	_board.visible = false
	_hand.visible = false
	_panel_grid.visible = false
	for spec in _specs():
		for leaving: bool in [true, false]:
			_place(spec).reset()
			_prepare(spec, leaving)
			var held := _hold(spec, leaving, 0)
			for moved: bool in [false, true]:
				if moved:
					_act(held, 0)
				var why := _label(spec, leaving) + (" after its card moved" if moved else "")
				assert_bool(held.pose(0).shown).override_failure_message(why).is_false()
			# Nothing is stood in for a card its place does not show.
			assert_int(_view()["stand-ins"]).override_failure_message(_label(spec, leaving)) \
					.is_equal(0)
			_place(spec).reset()


func test_the_discard_pile_stands_in_its_leaving_card_face_up_where_it_showed() -> void:
	var pile := _board.discard_display.get_global_rect()
	for cause: String in [CardFlight.CAUSE_ADD_TO_HAND, CardFlight.CAUSE_PLAY_BATTLE]:
		_board.reset_flight_places()
		var showcase := cause == CardFlight.CAUSE_PLAY_BATTLE
		# D9 has left the pile in the state already (a host's board): the
		# pile shows it, on top, until it takes off.
		var to := LogPlace.AREA_ZONE if showcase else LogPlace.AREA_HAND
		var held := _hold_at(LogPlace.AREA_DISCARD, ["D9"], true, to, cause) as LeavingHold
		assert_int(_board.discard_shown().size()).override_failure_message(cause).is_equal(3)
		assert_str(_top_discard()).override_failure_message(cause).is_equal("D9")
		var stood := held.pose(0)
		# A direct flight fills the pile, a Showcase a card-shaped rect in it.
		if showcase:
			assert_float(stood.size.x / stood.size.y).override_failure_message(cause) \
					.is_equal_approx(FlightQueue.CARD_ASPECT, 0.001)
			assert_bool(pile.encloses(stood.rect().grow(-0.01))).override_failure_message(cause) \
					.is_true()
		else:
			assert_that(stood.rect()).override_failure_message(cause).is_equal(pile)
		var stand_in := held.take_off(0)
		assert_object(stand_in).override_failure_message(cause).is_not_null()
		if stand_in == null:
			continue
		assert_bool(stand_in.is_face_down).override_failure_message(cause).is_false()
		assert_str(str(stand_in.card_data.get("id", ""))).override_failure_message(cause) \
				.is_equal("D9")
		assert_vector(stand_in.global_position).override_failure_message(cause) \
				.is_equal_approx(stood.xf.origin, Vector2(0.5, 0.5))
		assert_vector(stand_in.size * stand_in.scale).override_failure_message(cause) \
				.is_equal_approx(stood.size, Vector2(0.5, 0.5))
		stand_in.free()
		# The pile no longer shows it.
		assert_int(_board.discard_shown().size()).override_failure_message(cause).is_equal(2)
		assert_str(_top_discard()).override_failure_message(cause).is_equal("D2")
	_board.reset_flight_places()


func test_an_activation_on_the_discard_pile_leaves_it_out_only_while_away() -> void:
	_board.reset_flight_places()
	var pile := LogPlace.AREA_DISCARD
	var ends := _both_ends(["D2"], pile, pile, CardFlight.CAUSE_ACTIVATE)
	var away := ends[0] as LeavingHold
	var back := ends[1] as ArrivingHold
	assert_str(_top_discard()).is_equal("D2")
	assert_object(away.take_off(0)).override_failure_message("it never leaves: no stand-in") \
			.is_null()
	assert_int(_board.discard_shown().size()).is_equal(1)
	assert_str(_top_discard()).is_equal("D1")
	back.land(0)
	assert_int(_board.discard_shown().size()).is_equal(2)
	assert_str(_top_discard()).is_equal("D2")
	_board.reset_flight_places()


func test_an_activation_comes_back_to_a_card_shaped_rect_in_the_discard_pile() -> void:
	# Its Showcase lands at the pose's own fit (FlightPose.card_xf): the
	# pile poses a card-shaped rect in it, as for a play from it.
	_board.reset_flight_places()
	var pile := _board.discard_display.get_global_rect()
	var at := LogPlace.AREA_DISCARD
	var back := _both_ends(["D2"], at, at, CardFlight.CAUSE_ACTIVATE)[1] as ArrivingHold
	var landing := back.pose(0)
	assert_bool(landing.shown).is_true()
	assert_float(landing.size.x / landing.size.y).is_equal_approx(FlightQueue.CARD_ASPECT, 0.001)
	assert_bool(pile.encloses(landing.rect().grow(-0.01))).is_true()
	# A direct flight to it fills the pile.
	var direct := _both_ends(["H1"], LogPlace.AREA_HAND, at, CardFlight.CAUSE_EFFECT_DISCARD)[1] as ArrivingHold
	assert_that(direct.pose(0).rect()).is_equal(pile)
	_board.reset_flight_places()


func test_the_discard_pile_stands_nothing_in_without_a_stage() -> void:
	# A card landed at speed Off (its leg has no stage) still leaves the pile.
	_board.reset_flight_places()
	var held := _hold_at(LogPlace.AREA_DISCARD, ["D9"], true, LogPlace.AREA_HAND,
			CardFlight.CAUSE_ADD_TO_HAND, -1, null, true) as LeavingHold
	assert_object(held.take_off(0)).is_null()
	assert_int(_board.discard_shown().size()).is_equal(2)
	assert_str(_top_discard()).is_equal("D2")
	_board.reset_flight_places()


func test_the_deck_counts_a_leaving_card_until_it_takes_off() -> void:
	_board.reset_flight_places()
	assert_int(_board.deck_shown_count()).is_equal(5)
	# A host's draw of two: the state took them away already (seven before
	# it), and the deck counts them until each takes off.
	var held := _hold_at(LogPlace.AREA_DECK, ["", ""], true, LogPlace.AREA_HAND,
			CardFlight.CAUSE_DRAW) as LeavingHold
	assert_int(_board.deck_shown_count()).is_equal(7)
	assert_object(held.take_off(0)) \
			.override_failure_message("the deck shows no card: no stand-in").is_null()
	assert_int(_board.deck_shown_count()).is_equal(6)
	held.take_off(1)
	assert_int(_board.deck_shown_count()).is_equal(5)
	_board.reset_flight_places()


func test_the_deck_leaves_an_arriving_card_out_until_it_lands() -> void:
	_board.reset_flight_places()
	var held := _hold_at(LogPlace.AREA_DECK, ["H1", ""], false, LogPlace.AREA_HAND,
			CardFlight.CAUSE_DECK_MOVE) as ArrivingHold
	assert_int(_board.deck_shown_count()).is_equal(3)
	held.land(1)
	assert_int(_board.deck_shown_count()).is_equal(4)
	held.land(0)
	assert_int(_board.deck_shown_count()).is_equal(5)
	_board.reset_flight_places()


func test_the_deck_poses_its_rect_face_down() -> void:
	var deck := _board.deck_display().get_global_rect()
	for leaving: bool in [true, false]:
		_board.reset_flight_places()
		var held := _hold_at(LogPlace.AREA_DECK, [""], leaving, LogPlace.AREA_HAND,
				CardFlight.CAUSE_DRAW if leaving else CardFlight.CAUSE_DECK_MOVE)
		var pose := held.pose(0)
		assert_bool(pose.shown).is_true()
		assert_bool(pose.face_down).is_true()
		assert_that(pose.rect()).is_equal(deck)
	_board.reset_flight_places()


func test_a_reveal_or_a_shuffle_holds_nothing_on_the_deck() -> void:
	_board.reset_flight_places()
	for cause: String in [CardFlight.CAUSE_REVEAL, CardFlight.CAUSE_DECK_SHUFFLE]:
		var ids: Array = ["DECK_4"] if cause == CardFlight.CAUSE_REVEAL else []
		var deck := LogPlace.AREA_DECK
		var away := _hold_at(deck, ids, true, deck, cause) as LeavingHold
		var back := _hold_at(deck, ids, false, deck, cause) as ArrivingHold
		assert_int(_board.deck_shown_count()).override_failure_message(cause).is_equal(5)
		away.take_off(0)
		back.land(0)
		assert_int(_board.deck_shown_count()).override_failure_message(cause).is_equal(5)
	_board.reset_flight_places()


func test_the_deck_jostles_a_shuffle_in_place_until_it_ends_or_reset_settles_it() -> void:
	_board.reset_flight_places()
	var deck := LogPlace.AREA_DECK
	var draw := _hold_at(deck, [""], true, LogPlace.AREA_HAND, CardFlight.CAUSE_DRAW)
	assert_bool(draw.pose(0).animate.is_valid()) \
			.override_failure_message("a draw does not move the deck in place").is_false()
	var shuffle := _hold_at(deck, [], true, deck, CardFlight.CAUSE_DECK_SHUFFLE)
	var motion := shuffle.pose(0).animate
	assert_bool(motion.is_valid()).override_failure_message("a shuffle jostles").is_true()
	var ended := {"n": 0}
	var count := func() -> void: ended["n"] += 1

	# Played out: the backs slide, then settle, and the signal says so.
	var done: Signal = motion.call(0.2)
	assert_bool(done.is_null()).is_false()
	done.connect(count)
	var slid := false
	for _i in range(120):
		slid = slid or BoardReads.deck_jostled(_board)
		if ended["n"] > 0:
			break
		await get_tree().process_frame
	assert_bool(slid).override_failure_message("the backs never slid").is_true()
	assert_int(ended["n"]).override_failure_message("the jostle never ended").is_equal(1)
	assert_bool(BoardReads.deck_jostled(_board)).is_false()

	# Cut short by reset: settled at once, the signal says so.
	motion.call(5.0)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(BoardReads.deck_jostled(_board)) \
			.override_failure_message("the second jostle plays").is_true()
	_board.reset_flight_places()
	assert_bool(BoardReads.deck_jostled(_board)) \
			.override_failure_message("reset settles the deck").is_false()
	assert_int(ended["n"]).is_equal(2)

	# A deck not shown poses unshown, with nothing to play.
	_board.visible = false
	var hidden := _hold_at(deck, [], true, deck, CardFlight.CAUSE_DECK_SHUFFLE)
	assert_bool(hidden.pose(0).animate.is_valid()).is_false()
	assert_bool((motion.call(0.2) as Signal).is_null()) \
			.override_failure_message("a hidden deck jostles nothing").is_true()
	_board.reset_flight_places()


func test_an_activation_on_the_deck_leaves_it_out_only_while_away() -> void:
	_board.reset_flight_places()
	var deck := LogPlace.AREA_DECK
	var ends := _both_ends(["DECK_4"], deck, deck, CardFlight.CAUSE_ACTIVATE)
	var away := ends[0] as LeavingHold
	var back := ends[1] as ArrivingHold
	assert_int(_board.deck_shown_count()).is_equal(5)
	assert_object(away.take_off(0)).override_failure_message("it never leaves: no stand-in") \
			.is_null()
	assert_int(_board.deck_shown_count()).is_equal(4)
	back.land(0)
	assert_int(_board.deck_shown_count()).is_equal(5)
	_board.reset_flight_places()


func test_the_rage_stack_counts_a_leaving_card_and_stands_it_in_on_the_slot_it_left() -> void:
	_board.reset_flight_places()
	# A host's decrease of two: the state took them away already (four
	# before it), and the stack counts them until each takes off.
	var rage: Array = [CardFlight.RAGE_CARD_ID, CardFlight.RAGE_CARD_ID]
	var held := _hold_at(LogPlace.AREA_RAGE, rage, true, SUPPLY,
			CardFlight.CAUSE_RAGE_DECREASE) as LeavingHold
	assert_int(_board.rage_stack_count()).is_equal(4)
	assert_str(_board.rage_label.text).is_equal("4")
	assert_that(held.pose(0).rect()).override_failure_message("the top card") \
			.is_equal(_board.rage_card_rect(3))
	var stand_in := held.take_off(0)
	assert_int(_board.rage_stack_count()).is_equal(3)
	assert_that(held.pose(0).rect()).override_failure_message("the slot it left") \
			.is_equal(_board.rage_card_rect(3))
	assert_object(stand_in).is_not_null()
	if stand_in:
		assert_bool(stand_in is TextureRect).override_failure_message("a rage-card face").is_true()
		assert_vector(stand_in.global_position).is_equal_approx(
				_board.rage_card_rect(3).position, Vector2(0.5, 0.5))
		assert_float(stand_in.modulate.a).is_equal(1.0)
		stand_in.free()
	# At speed Off (its leg has no stage) a card still leaves, unstood.
	var off := _hold_at(LogPlace.AREA_RAGE, [CardFlight.RAGE_CARD_ID], true, SUPPLY,
			CardFlight.CAUSE_RAGE_DECREASE, -1, null, true) as LeavingHold
	assert_int(_board.rage_stack_count()).is_equal(4)
	assert_object(off.take_off(0)).is_null()
	assert_int(_board.rage_stack_count()).is_equal(3)
	_board.reset_flight_places()


func test_each_arriving_rage_card_lands_on_its_own_slot_read_live() -> void:
	_board.reset_flight_places()
	# A host's increase of three: the state shows them already (none before).
	var raised := _state([])
	raised.rage = 3
	_board.sync_to_state(raised)
	var rage: Array = [CardFlight.RAGE_CARD_ID, CardFlight.RAGE_CARD_ID]
	var first := _hold_at(LogPlace.AREA_RAGE, rage, false, SUPPLY,
			CardFlight.CAUSE_RAGE_INCREASE) as ArrivingHold
	var later := _hold_at(LogPlace.AREA_RAGE, [CardFlight.RAGE_CARD_ID], false, SUPPLY,
			CardFlight.CAUSE_RAGE_INCREASE) as ArrivingHold
	assert_int(_board.rage_stack_count()).is_equal(0)
	var slots: Array[Rect2] = [first.pose(0).rect(), first.pose(1).rect(), later.pose(0).rect()]
	assert_array(slots).is_equal(
			[_board.rage_card_rect(0), _board.rage_card_rect(1), _board.rage_card_rect(2)])
	first.land(0)
	assert_int(_board.rage_stack_count()).is_equal(1)
	# The others keep their slots as the ones before them land.
	assert_that(first.pose(1).rect()).is_equal(_board.rage_card_rect(1))
	assert_that(later.pose(0).rect()).is_equal(_board.rage_card_rect(2))
	first.land(1)
	later.land(0)
	assert_int(_board.rage_stack_count()).is_equal(3)
	_board.reset_flight_places()
	_board.sync_to_state(_state([]))


func test_the_rage_supply_poses_the_stack_slot_toward_the_seat_unseen() -> void:
	_board.reset_flight_places()
	var rage: Array = [CardFlight.RAGE_CARD_ID, CardFlight.RAGE_CARD_ID]
	# An increase of two.
	var increase := _both_ends(rage, SUPPLY, LogPlace.AREA_RAGE, CardFlight.CAUSE_RAGE_INCREASE)
	var away := increase[0] as LeavingHold
	var onto := increase[1] as ArrivingHold
	assert_str(_board.rage_label.text).override_failure_message("the supply holds nothing") \
			.is_equal("0")
	var down := Vector2(0.0, _board.rage_card_rect(0).size.y * RagePlace.SUPPLY_TOWARD_SEAT)
	for k in range(2):
		var pose := away.pose(k)
		assert_bool(pose.shown).is_true()
		assert_float(pose.alpha).is_equal(0.0)
		assert_that(pose.rect()).is_equal(Rect2(onto.pose(k).rect().position + down,
				onto.pose(k).size))
	var stand_in := away.take_off(1)
	assert_object(stand_in).is_not_null()
	if stand_in:
		assert_vector(stand_in.global_position).is_equal_approx(
				_board.rage_card_rect(1).position + down, Vector2(0.5, 0.5))
		assert_float(stand_in.modulate.a).is_equal(0.0)
		stand_in.free()
	assert_str(_board.rage_label.text).is_equal("0")
	_board.reset_flight_places()
	_board.sync_to_state(_state([]))
	# A decrease: the supply lands each card below the slot it left.
	var decrease := _both_ends([CardFlight.RAGE_CARD_ID], LogPlace.AREA_RAGE, SUPPLY,
			CardFlight.CAUSE_RAGE_DECREASE)
	var leaving := decrease[0] as LeavingHold
	var landing := decrease[1] as ArrivingHold
	var left := leaving.take_off(0)
	if left:
		left.free()
	assert_that(landing.pose(0).rect()).is_equal(Rect2(leaving.pose(0).rect().position + down,
			leaving.pose(0).size))
	assert_float(landing.pose(0).alpha).is_equal(0.0)
	_board.reset_flight_places()


## Seat 0's end at field place `area` / `index` of a field move (a stack:
## `ids` fly as one card) leaving it for, or arriving from, zone `there`;
## its leg `taken_on` as FlightQueue marks it.
func _field_move(area: String, index: int, ids: Array, leaving: bool, there: int,
		taken_on: bool = false) -> FlightHold:
	var here := LogPlace.location(0, area, index)
	var other := LogPlace.location(0, LogPlace.AREA_ZONE, there)
	var flight := CardFlight.make(ids, here if leaving else other, other if leaving else here,
			CardFlight.CAUSE_MOVE, 1)
	var leg := FlightLeg.new(flight, here, leaving, FlightQueue.KIND_DIRECT, true, _root)
	leg.taken_on = taken_on
	return _board.flight_place(area, index).hold(leg)


## The global rect of zone `index`'s slot, or strategy zone `index`'s.
func _slot_rect(area: String, index: int) -> Rect2:
	var slots: Array[Slot] = _board.zone_slots if area == LogPlace.AREA_ZONE \
			else _board.strategy_slots
	return slots[index].get_global_rect()


func test_a_field_place_stands_each_leaving_card_in_at_its_slot_until_it_takes_off() -> void:
	_board.reset_flight_places()
	var slot := _slot_rect(LogPlace.AREA_ZONE, ZONE)
	# A host's destroy: the state took the stack away already.
	var held := _hold_at(LogPlace.AREA_ZONE, ["Z3", "U3"], true, LogPlace.AREA_DISCARD,
			CardFlight.CAUSE_DESTROY, ZONE) as LeavingHold
	var standing := BoardReads.stand_ins(_root)
	assert_int(standing.size()).override_failure_message("one stand-in per card").is_equal(2)
	if standing.size() != 2:
		_board.reset_flight_places()
		return
	assert_int(standing[0].z_index).override_failure_message("the top card stands on top") \
			.is_greater(standing[1].z_index)
	for fly in standing:
		assert_bool(fly.is_face_down).override_failure_message("the field is public").is_false()
		assert_vector(PlayerBoardScript.drawn_rect(fly).get_center()) \
				.is_equal_approx(slot.get_center(), Vector2(1, 1))
	var pose := held.pose(0)
	assert_bool(pose.shown).is_true()
	assert_bool(slot.grow(1.0).encloses(pose.card_xf(pose.size) * Rect2(Vector2.ZERO, pose.size))) \
			.override_failure_message("the pose fits the card in the slot").is_true()
	var handed := held.take_off(0)
	assert_object(handed).override_failure_message("its stand-in is handed over") \
			.is_same(standing[0])
	if handed:
		handed.free()
	# At speed Off (switched to mid-queue: its leg loses its stage) the card
	# stood in at enqueue is freed as it takes off, not handed over.
	held.leg.stage = null
	assert_object(held.take_off(1)).is_null()
	assert_int(BoardReads.stand_ins(_root).size()).is_equal(0)
	# Held at speed Off from the start, nothing is stood in.
	_hold_at(LogPlace.AREA_ZONE, ["Z3"], true, LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY,
			ZONE, null, true)
	assert_int(BoardReads.stand_ins(_root).size()).is_equal(0)
	_board.reset_flight_places()


func test_a_later_flight_from_a_field_place_stands_under_its_stand_ins() -> void:
	_board.reset_flight_places()
	# A redirect: the top card to the deck, the card under it to the pile.
	_hold_at(LogPlace.AREA_ZONE, ["Z3"], true, LogPlace.AREA_DECK, CardFlight.CAUSE_DESTROY, ZONE)
	_hold_at(LogPlace.AREA_ZONE, ["U3"], true, LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY,
			ZONE)
	var standing := BoardReads.stand_ins(_root)
	assert_int(standing.size()).is_equal(2)
	if standing.size() == 2:
		assert_int(standing[0].z_index).is_greater(standing[1].z_index)
	# Freed (landed), a stand-in no longer counts: the next stands on top,
	# one under FLIGHT_STAND_IN so it never ties with a parked card (Q321).
	for fly in standing:
		fly.free()
	_hold_at(LogPlace.AREA_ZONE, ["Z3"], true, LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY,
			ZONE)
	var next := BoardReads.stand_ins(_root)
	assert_int(next.size()).is_equal(1)
	if next.size() == 1:
		assert_int(next[0].z_index).is_equal(BoardZ.stand_in_z(1))
		assert_int(next[0].z_index).is_less(BoardZ.FLIGHT_STAND_IN)
	_board.reset_flight_places()


func test_a_stand_in_at_the_whole_strategy_area_stands_under_its_places_stand_ins() -> void:
	_board.reset_flight_places()
	# A strategy card leaves its slot, then the stack under it is played
	# from the whole area (-1: that card has left; EnterZone.enter_stack).
	_hold_at(LogPlace.AREA_STRATEGY, ["S0"], true, LogPlace.AREA_DISCARD,
			CardFlight.CAUSE_STRATEGY_CLEAR, 0)
	_field_move(LogPlace.AREA_STRATEGY, -1, ["X", "XU"], true, 2)
	var standing := BoardReads.stand_ins(_root)
	assert_int(standing.size()).is_equal(2)
	if standing.size() == 2:
		assert_int(standing[0].z_index).override_failure_message(
				"the whole area's stand-in stands under the slot's").is_greater(standing[1].z_index)
	# And the other way round: a slot's later stand-in stands under the
	# whole area's.
	_hold_at(LogPlace.AREA_STRATEGY, ["S1"], true, LogPlace.AREA_DISCARD,
			CardFlight.CAUSE_STRATEGY_CLEAR, 1)
	var later := BoardReads.stand_ins(_root)
	assert_int(later.size()).is_equal(3)
	if later.size() == 3:
		assert_int(later[2].z_index).is_less(later[1].z_index)
	_board.reset_flight_places()
	assert_int(BoardReads.stand_ins(_root).size()).is_equal(0)


func test_a_field_move_stands_its_stack_in_once_unless_a_pending_flight_takes_it_on() -> void:
	_board.reset_flight_places()
	var moved := _field_move(LogPlace.AREA_ZONE, ZONE, ["Z3", "U3"], true, 5) as LeavingHold
	assert_int(BoardReads.stand_ins(_root).size()) \
			.override_failure_message("one card for the stack").is_equal(1)
	var handed := moved.take_off(0)
	assert_object(handed).is_not_null()
	if handed:
		handed.free()
	# The next step of an advance: the earlier flight's card flies on.
	var taken := _field_move(LogPlace.AREA_ZONE, ZONE, ["Z3"], true, 5, true) as LeavingHold
	assert_int(BoardReads.stand_ins(_root).size()).override_failure_message("taken on: none") \
			.is_equal(0)
	assert_object(taken.take_off(0)).is_null()
	_board.reset_flight_places()


func test_a_strategy_place_poses_its_card_turned_in_its_slot() -> void:
	_board.reset_flight_places()
	var slot := _slot_rect(LogPlace.AREA_STRATEGY, 0)
	for leaving: bool in [true, false]:
		var held := _hold_at(LogPlace.AREA_STRATEGY, ["S0"], leaving, LogPlace.AREA_DISCARD,
				CardFlight.CAUSE_STRATEGY_CLEAR, 0)
		var pose := held.pose(0)
		var label := "leaving" if leaving else "arriving"
		assert_bool(pose.shown).override_failure_message(label).is_true()
		assert_float(pose.xf.get_rotation()).override_failure_message(label) \
				.is_equal_approx(-PI / 2.0, 0.001)
		var drawn := pose.card_xf(pose.size) * Rect2(Vector2.ZERO, pose.size)
		assert_bool(slot.grow(1.0).encloses(drawn)).override_failure_message(
				"%s: %s does not fit in %s" % [label, drawn, slot]).is_true()
		assert_vector(drawn.get_center()).override_failure_message(label) \
				.is_equal_approx(slot.get_center(), Vector2(1, 1))
	_board.reset_flight_places()


func test_a_field_place_hides_its_arriving_card_and_a_showcase_shows_the_card_under_it() -> void:
	_board.reset_flight_places()
	# An Evolve onto zone ZONE: the state shows EVO on Z3 already (a host).
	var evolved := _state([])
	evolved.push_zone_card(ZONE, Cards.battle(3, 5000, "EVO"))
	_board.sync_to_state(evolved)
	var card := BoardReads.card_at(_board, LogPlace.AREA_ZONE, ZONE)
	var held := _hold_at(LogPlace.AREA_ZONE, ["EVO"], false, LogPlace.AREA_DECK,
			CardFlight.CAUSE_PLAY_BATTLE, ZONE) as ArrivingHold
	assert_str(_view()["%s %d" % [LogPlace.AREA_ZONE, ZONE]]) \
			.override_failure_message("it shows the base card meanwhile").is_equal("Z3 true")
	var pose := held.pose(0)
	assert_object(pose.follow).override_failure_message("it lands on the slot's card") \
			.is_same(card)
	assert_str(str(pose.card_data.get("id", ""))) \
			.override_failure_message("the card it stands for").is_equal("EVO")
	held.land(0)
	assert_str(_view()["%s %d" % [LogPlace.AREA_ZONE, ZONE]]).is_equal("EVO true")
	# A move onto it hides it, the stack landing whole.
	var moved := _field_move(LogPlace.AREA_ZONE, ZONE, ["EVO", "Z3"], false, 1) as ArrivingHold
	assert_str(_view()["%s %d" % [LogPlace.AREA_ZONE, ZONE]]).is_equal("EVO false")
	assert_object(moved.pose(0).follow).override_failure_message("a move flies to the slot") \
			.is_null()
	moved.land(0)
	assert_str(_view()["%s %d" % [LogPlace.AREA_ZONE, ZONE]]).is_equal("EVO true")
	_board.reset_flight_places()
	_board.sync_to_state(_state([]))


func test_a_flight_to_a_whole_area_holds_each_of_its_places() -> void:
	_board.reset_flight_places()
	# A strategy flight with no zone (-1) holds S0 at strategy zone 0.
	var held := _hold_at(LogPlace.AREA_STRATEGY, ["S0"], false, LogPlace.AREA_HAND,
			CardFlight.CAUSE_PLAY_STRATEGY, -1) as ArrivingHold
	assert_str(_view()["%s 0" % LogPlace.AREA_STRATEGY]).is_equal("S0 false")
	held.land(0)
	assert_str(_view()["%s 0" % LogPlace.AREA_STRATEGY]).is_equal("S0 true")
	_board.reset_flight_places()


func test_a_strategy_cards_badge_leaves_out_the_cards_still_flying_under_it() -> void:
	_board.reset_flight_places()
	var placed := _state([])
	placed.place_stack_under_strategy("S0",
			[Cards.battle(1, 1000, "X"), Cards.battle(1, 1000, "XU")])
	_board.sync_to_state(placed)
	var badge := _stack_badge(BoardReads.card_at(_board, LogPlace.AREA_STRATEGY, 0))
	assert_str(badge).is_equal("x3")
	var under := _field_move(LogPlace.AREA_STRATEGY, 0, ["X", "XU"], false, 2) as ArrivingHold
	assert_str(_stack_badge(BoardReads.card_at(_board, LogPlace.AREA_STRATEGY, 0))).is_equal("")
	under.land(0)
	assert_str(_stack_badge(BoardReads.card_at(_board, LogPlace.AREA_STRATEGY, 0))).is_equal("x3")
	_board.reset_flight_places()
	_board.sync_to_state(_state([]))


func test_an_activation_on_a_field_place_hides_its_card_only_while_away() -> void:
	_board.reset_flight_places()
	# Both ends of one flight, on zone ZONE's place.
	var at := LogPlace.location(0, LogPlace.AREA_ZONE, ZONE)
	var flight := CardFlight.make(["Z3"], at, at, CardFlight.CAUSE_ACTIVATE, 1)
	var place := _board.flight_place(LogPlace.AREA_ZONE, ZONE)
	var away := place.hold(_leg(flight, at, true, false)) as LeavingHold
	var back := place.hold(_leg(flight, at, false, false)) as ArrivingHold
	assert_str(_view()["%s %d" % [LogPlace.AREA_ZONE, ZONE]]).is_equal("Z3 true")
	assert_int(BoardReads.stand_ins(_root).size()).override_failure_message("it never leaves") \
			.is_equal(0)
	assert_object(away.take_off(0)).is_null()
	assert_str(_view()["%s %d" % [LogPlace.AREA_ZONE, ZONE]]).is_equal("Z3 false")
	back.land(0)
	assert_str(_view()["%s %d" % [LogPlace.AREA_ZONE, ZONE]]).is_equal("Z3 true")
	_board.reset_flight_places()


## The stack badge `card` shows ("" when hidden or none).
func _stack_badge(card: Control) -> String:
	var badge := card.get_node_or_null("StackBadge") as Label if card else null
	return badge.text if badge and badge.visible else ""


## Seat 0's monster's end of a monster flight of `ids` (`cause`) leaving
## zone `zone` (0-7) for, or arriving there from, `there` (a location),
## held on the monster's place; `as_stack`, a field move's leg.
func _monster_end(ids: Array, zone: int, leaving: bool, there: Dictionary, cause: String,
		as_stack: bool = false) -> FlightHold:
	var here := LogPlace.location(0, LogPlace.AREA_MONSTER, zone)
	var flight := CardFlight.make(ids, here if leaving else there, there if leaving else here,
			cause, 1)
	var kind: String = FlightQueue.KIND_BY_CAUSE.get(cause, "")
	var leg := FlightLeg.new(flight, here, leaving, kind, as_stack, _root)
	return _board.flight_place(LogPlace.AREA_MONSTER, zone).hold(leg)


func test_the_monster_is_one_place_whatever_zone_a_flight_names() -> void:
	assert_object(_board.flight_place(LogPlace.AREA_MONSTER, 0)) \
			.is_same(_board.flight_place(LogPlace.AREA_MONSTER, 5))
	assert_object(_board.flight_place(LogPlace.AREA_MONSTER, 0)) \
			.is_same(_board.flight_place(LogPlace.AREA_MONSTER))


func test_the_monster_poses_and_stands_in_at_the_zone_a_flight_names() -> void:
	_board.reset_flight_places()
	# An advance step from zone 3 (index 2): the board shows it in its
	# first zone, the flight names the zone it left.
	var slot := _slot_rect(LogPlace.AREA_ZONE, 2)
	var step := _monster_end(["T-MON"], 2, true, LogPlace.location(0, LogPlace.AREA_MONSTER, 3),
			CardFlight.CAUSE_ADVANCE, true) as LeavingHold
	var pose := step.pose(0)
	assert_bool(pose.shown).is_true()
	var drawn := pose.card_xf(pose.size) * Rect2(Vector2.ZERO, pose.size)
	assert_bool(slot.grow(1.0).encloses(drawn)).override_failure_message(
			"%s does not fit in %s" % [drawn, slot]).is_true()
	assert_vector(drawn.get_center()).is_equal_approx(slot.get_center(), Vector2(1, 1))
	var standing := BoardReads.stand_ins(_root)
	assert_int(standing.size()).override_failure_message("one card for the stack").is_equal(1)
	if standing.size() == 1:
		assert_vector(PlayerBoardScript.drawn_rect(standing[0]).get_center()) \
				.is_equal_approx(slot.get_center(), Vector2(1, 1))
		assert_object(step.take_off(0)).is_same(standing[0])
		standing[0].free()
	_board.reset_flight_places()


func test_a_monster_showcase_lands_on_the_monster_card_it_stands_for() -> void:
	_board.reset_flight_places()
	var monster := BoardReads.card_at(_board, LogPlace.AREA_MONSTER, -1)
	var held := _monster_end(["T-MON"], MONSTER_ZONE - 1, false,
			LogPlace.location(0, LogPlace.AREA_HAND), CardFlight.CAUSE_PLAY_MONSTER) as ArrivingHold
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON false")
	var pose := held.pose(0)
	assert_object(pose.follow).is_same(monster)
	assert_str(str(pose.card_data.get("id", ""))).is_equal("T-MON")
	held.land(0)
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON true")
	_board.reset_flight_places()


func test_a_step_onto_the_other_seats_board_hides_the_monster_until_it_lands_there() -> void:
	_board.reset_flight_places()
	# The victory step into the opponent's zone 8: the monster's own board
	# may draw it in its own zone 8 already; it shows once it lands there.
	var step := _monster_end(["T-MON"], 7, true, LogPlace.location(1, LogPlace.AREA_ZONE, 7),
			CardFlight.CAUSE_ADVANCE, true) as LeavingHold
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON false")
	var stand_in := step.take_off(0)
	if stand_in:
		stand_in.free()
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]) \
			.override_failure_message("hidden until it lands, not until it takes off") \
			.is_equal("T-MON false")
	step.landed(0)
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON true")
	# A second landing does nothing; reset drops the hide of a step not landed.
	step.landed(0)
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON true")
	_monster_end(["T-MON"], 7, true, LogPlace.location(1, LogPlace.AREA_ZONE, 7),
			CardFlight.CAUSE_ADVANCE, true)
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON false")
	_board.reset_flight_places()
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON true")
	# A step on its own board leaves it to the arriving end: landed does
	# nothing here.
	var own := _monster_end(["T-MON"], 0, true, LogPlace.location(0, LogPlace.AREA_MONSTER, 1),
			CardFlight.CAUSE_ADVANCE, true) as LeavingHold
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON true")
	own.landed(0)
	assert_str(_view()["%s -1" % LogPlace.AREA_MONSTER]).is_equal("T-MON true")
	_board.reset_flight_places()


func test_the_monster_deck_poses_its_rect_face_down_and_holds_nothing() -> void:
	var rect := _board.monster_info_display.get_global_rect()
	for leaving: bool in [true, false]:
		_board.reset_flight_places()
		var unheld := _view()
		var held := _hold_at(LogPlace.AREA_MONSTER_DECK, ["M-NEXT"], leaving, LogPlace.AREA_MONSTER,
				CardFlight.CAUSE_PLAY_MONSTER)
		var pose := held.pose(0)
		assert_bool(pose.shown).is_true()
		assert_bool(pose.face_down).is_true()
		assert_that(pose.rect()).is_equal(rect)
		_act(held, 0)
		assert_dict(_view()).is_equal(unheld)
	_board.reset_flight_places()

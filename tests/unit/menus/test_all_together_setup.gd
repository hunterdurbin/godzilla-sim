extends GdUnitTestSuite

## The local All Together setup screen (hunterdurbin/godzilla-sim-issue-tracker#234):
## you plus up to three bots, seated in the order added; Start waits for a
## deck at every seat; the pad mesh links every seat's controls.

var _screen: AllTogetherSetup


func before_test() -> void:
	GamepadHelper._cancel_swallow_frame = -100
	_screen = auto_free(load(AllTogetherSetup.SCENE_PATH).instantiate())
	_screen.deck_exists = func(deck_name: String) -> bool: return deck_name.begins_with("Deck ")
	add_child(_screen)


func _give_every_seat_a_deck() -> void:
	for seat in range(_screen.seat_decks.size()):
		_screen._on_deck_selected("Deck %d" % seat, seat)


func test_it_opens_on_a_full_table_with_you_first() -> void:
	assert_int(_screen.setup.seat_count()).is_equal(LocalTableSetup.MAX_SEATS)
	assert_bool(_screen.setup.is_bot(0)).is_false()
	assert_object(_screen.seats[0]["difficulty"]).is_null()
	for seat in range(1, _screen.seats.size()):
		assert_object(_screen.seats[seat]["difficulty"]).is_not_null()
	assert_bool(_screen.add_bot_button.disabled).is_true()


func test_start_waits_for_a_deck_at_every_seat() -> void:
	for seat in range(_screen.seat_decks.size()):
		_screen._on_deck_selected("", seat)
	assert_bool(_screen.start_button.disabled).is_true()

	_give_every_seat_a_deck()

	assert_bool(_screen.start_button.disabled).is_false()


func test_removing_a_bot_moves_the_later_seats_up() -> void:
	_give_every_seat_a_deck()

	_screen._on_remove_pressed(1)

	assert_int(_screen.seats.size()).is_equal(3)
	assert_array(_screen.seat_decks).is_equal(["Deck 0", "Deck 2", "Deck 3"])
	assert_bool(_screen.add_bot_button.disabled).is_false()
	# Three seats is the fewest: no seat can go.
	for seat in range(1, 3):
		assert_bool((_screen.seats[seat]["remove"] as Button).disabled).is_true()


func test_a_remembered_deck_no_longer_in_the_library_counts_as_none() -> void:
	_screen._on_deck_selected("Gone", 1)
	_screen._on_remove_pressed(3)

	assert_str(_screen.seat_decks[1]).is_empty()


func test_an_added_bot_takes_the_last_seat() -> void:
	_screen._on_remove_pressed(3)
	_screen._on_add_bot_pressed()

	assert_int(_screen.seats.size()).is_equal(4)
	assert_bool(_screen.setup.is_bot(3)).is_true()


func test_every_seat_control_is_meshed() -> void:
	var controls: Array[Control] = [_screen.format_option, _screen.back_button,
			_screen.add_bot_button, _screen.start_button]
	for entry in _screen.seats:
		for key in ["picker", "difficulty", "remove"]:
			if entry[key] != null:
				controls.append(entry[key])
	for control in controls:
		assert_bool(GamepadHelper.has_focus_neighbors(control)) \
			.override_failure_message("unmeshed: %s" % control.name).is_true()
	var picker: Control = _screen.seats[0]["picker"]
	assert_object(picker.get_node(picker.focus_neighbor_top)).is_same(_screen.format_option)
	assert_object(picker.get_node(picker.focus_neighbor_bottom)).is_same(_screen.back_button)
	var last_remove: Control = _screen.seats[3]["remove"]
	assert_object(last_remove.get_node(last_remove.focus_neighbor_bottom)) \
		.is_same(_screen.start_button)

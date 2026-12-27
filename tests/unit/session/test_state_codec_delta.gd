extends GdUnitTestSuite

## StateCodec's delta round trip carries every seat the state carries: an
## All Together table's wire sends seats 2 and 3 too, so a delta for them
## must merge into players[2..3], not land as stray top-level keys.


func _player(rage: int) -> Dictionary:
	return {"rage": rage, "zones": [[], []]}


func _state(rages: Array) -> Dictionary:
	var players: Array = []
	for rage: int in rages:
		players.append(_player(rage))
	return {"turn_number": 1, "players": players}


func test_a_delta_for_seat_three_merges_into_that_seat() -> void:
	var old_state := _state([0, 0, 0, 0])
	var new_state := _state([0, 0, 0, 2])
	new_state["players"][3]["zones"][1] = ["EBP01-014_0_1"]

	var synced := StateCodec.apply_delta(old_state, StateCodec.compute_delta(old_state, new_state))

	assert_dict(synced).is_equal(new_state)
	assert_bool(synced.has("p3")).is_false()


func test_a_two_seat_round_trip_is_unchanged() -> void:
	var old_state := _state([0, 1])
	var new_state := _state([3, 1])
	new_state["turn_number"] = 2

	var synced := StateCodec.apply_delta(old_state, StateCodec.compute_delta(old_state, new_state))

	assert_dict(synced).is_equal(new_state)

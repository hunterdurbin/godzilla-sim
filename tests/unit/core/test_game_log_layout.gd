extends GdUnitTestSuite

## GameLogLayout: where each log entry sits in the game log view and the
## plain-text export (hunterdurbin/godzilla-sim-issue-tracker#125). Depth
## follows `cause` up the chain (hunterdurbin/godzilla-sim-issue-tracker#123 rows 1, 7, 11); a phase divider shows
## only once its phase has an entry (hunterdurbin/godzilla-sim-issue-tracker#123 row 13).


func _entry(eid: int, cause: int = -1, type: String = "player_pass") -> Dictionary:
	var token := {"type": type, "player_id": 0, "eid": eid}
	if cause >= 0:
		token["cause"] = cause
	return token


## Adds every entry and returns the shown rows' depths in order.
func _depths(entries: Array) -> Array[int]:
	var layout := GameLogLayout.new()
	var out: Array[int] = []
	for entry: Variant in entries:
		for row: GameLogLayout.Row in layout.add(entry):
			out.append(row.depth)
	return out


func test_depth_follows_the_cause_chain() -> void:
	assert_array(_depths([_entry(1), _entry(2, 1), _entry(3, 2), _entry(4, 1)])) \
			.is_equal([0, 1, 2, 1] as Array[int])


func test_an_entry_without_a_cause_sits_at_depth_zero() -> void:
	# Old replays and exported logs carry no stamp fields (hunterdurbin/godzilla-sim-issue-tracker#123 row 7).
	assert_array(_depths([{"type": "player_pass", "player_id": 0}, {"type": "seed", "seed": 4}])) \
			.is_equal([0, 0] as Array[int])


func test_an_unknown_cause_sits_at_depth_zero() -> void:
	# The cause's entry was never seen (a client that joined late, a cut log).
	assert_array(_depths([_entry(1), _entry(7, 99)])).is_equal([0, 0] as Array[int])


func test_indent_stops_at_four_levels_and_deeper_rows_keep_their_depth() -> void:
	var layout := GameLogLayout.new()
	var rows: Array[GameLogLayout.Row] = []
	rows.append_array(layout.add(_entry(1)))
	for eid in range(2, 8):
		rows.append_array(layout.add(_entry(eid, eid - 1)))
	var indents: Array[int] = []
	var depths: Array[int] = []
	for row in rows:
		indents.append(row.indent)
		depths.append(row.depth)
	assert_array(depths).is_equal([0, 1, 2, 3, 4, 5, 6] as Array[int])
	assert_array(indents).is_equal([0, 1, 2, 3, 4, 4, 4] as Array[int])
	assert_bool(rows[4].shows_depth_badge()).is_false()
	assert_bool(rows[5].shows_depth_badge()).is_true()


func test_chat_and_turn_entries_sit_at_depth_zero_even_inside_a_scope() -> void:
	var chat := {"type": "chat", "sender_id": 1, "text": "gg", "cause": 1}
	var turn := {"type": "turn_start", "turn": 2, "player_id": 1, "eid": 3, "cause": 1}
	assert_array(_depths([_entry(1), chat, turn])).is_equal([0, 0, 0] as Array[int])


func test_a_string_entry_sits_at_depth_zero() -> void:
	assert_array(_depths(["STR_LOG_EXPORT_FAILED"])).is_equal([0] as Array[int])


func _phase(eid: int, phase: int = CardEnums.GamePhase.MAIN) -> Dictionary:
	return {"type": "phase_start", "phase": phase, "eid": eid}


func _types(rows: Array[GameLogLayout.Row]) -> Array[String]:
	var out: Array[String] = []
	for row in rows:
		out.append(str((row.entry as Dictionary).get("type", "")))
	return out


func test_a_phase_divider_shows_with_its_phases_first_entry() -> void:
	var layout := GameLogLayout.new()
	assert_array(layout.add(_phase(1))).is_empty()
	assert_array(_types(layout.add(_entry(2)))).is_equal(["phase_start", "player_pass"] as Array[String])
	# Later entries of the same phase add only themselves.
	assert_array(_types(layout.add(_entry(3, 2)))).is_equal(["player_pass"] as Array[String])


func test_a_phase_where_nothing_happened_never_shows() -> void:
	var layout := GameLogLayout.new()
	var shown: Array[String] = []
	for entry: Dictionary in [_phase(1, CardEnums.GamePhase.START), _phase(2, CardEnums.GamePhase.MAIN),
			_entry(3), {"type": "turn_start", "turn": 2, "player_id": 1, "eid": 4},
			_phase(5, CardEnums.GamePhase.START)]:
		shown.append_array(_types(layout.add(entry)))
	assert_array(shown).is_equal(["phase_start", "player_pass", "turn_start"] as Array[String])
	assert_int(int(layout.add(_entry(6))[0].entry["phase"])).is_equal(CardEnums.GamePhase.START)


func test_chat_does_not_reveal_a_phase_divider() -> void:
	var layout := GameLogLayout.new()
	layout.add(_phase(1))
	assert_array(_types(layout.add({"type": "chat", "sender_id": 0, "text": "hi"}))) \
			.is_equal(["chat"] as Array[String])
	assert_array(_types(layout.add(_entry(2)))).is_equal(["phase_start", "player_pass"] as Array[String])


func test_an_ability_resolution_entry_names_the_entry_that_triggered_it() -> void:
	var layout := GameLogLayout.new()
	var destroyed := {"type": "effect_destroyed_card", "destroyed_id": "B", "eid": 3, "cause": 2}
	layout.add(_entry(1))
	layout.add(_entry(2, 1, "ability_resolved"))
	layout.add(destroyed)
	var revenge := {"type": "ability_resolved", "card_id": "B", "ability": "on_revenge",
			"eid": 4, "cause": 2, "from": 3}
	var row: GameLogLayout.Row = layout.add(revenge)[0]
	assert_int(row.depth).is_equal(2)
	assert_dict(row.from_entry).is_equal(destroyed)
	# An unknown `from` has no caption.
	var lost := {"type": "ability_resolved", "card_id": "C", "ability": "on_enter", "eid": 5, "from": 42}
	assert_dict(layout.add(lost)[0].from_entry).is_empty()

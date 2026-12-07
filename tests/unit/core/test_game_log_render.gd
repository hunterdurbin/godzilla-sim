extends GdUnitTestSuite

## GameLog's view-facing rendering (hunterdurbin/godzilla-sim-issue-tracker#125):
## the kind table (hunterdurbin/godzilla-sim-issue-tracker#123 row 12), "You" for the viewer's seat (hunterdurbin/godzilla-sim-issue-tracker#123 row 10)
## and the plain-text lines the export and bug report share (hunterdurbin/godzilla-sim-issue-tracker#123 row 19).

var _saved_names: Array[String] = []


func before_test() -> void:
	_saved_names = GameLog.player_names.duplicate()
	GameLog.player_names = ["Alice", "Bob"] as Array[String]


func after_test() -> void:
	GameLog.player_names = _saved_names


# --- Kinds -------------------------------------------------------------------

func test_each_entry_kind_comes_from_the_kind_table() -> void:
	var cases := {
		GameLog.played_battle(0, "A", 2): GameLog.Kind.ACTION,
		GameLog.player_pass(1): GameLog.Kind.ACTION,
		GameLog.counter_failed(0, 3, 5): GameLog.Kind.ACTION,
		GameLog.ability_resolved(0, "A", "on_enter"): GameLog.Kind.ABILITY,
		GameLog.effect_destroyed_card(0, "A", 1, 2, "B"): GameLog.Kind.MOVE,
		GameLog.effect_returned_card_to_hand(0, "A", "B"): GameLog.Kind.MOVE,
		GameLog.effect_added_card_to_hand(0, "A", "B"): GameLog.Kind.DRAW_SEARCH,
		GameLog.start_phase_draw(1): GameLog.Kind.DRAW_SEARCH,
		GameLog.rage_gained(0, 1, 3): GameLog.Kind.RAGE,
		GameLog.battle_card_crushed("B", 1, 2): GameLog.Kind.RULE_ACTION,
		GameLog.turn_start(2, 1): GameLog.Kind.TURN_PHASE,
		GameLog.phase_start(CardEnums.GamePhase.MAIN): GameLog.Kind.TURN_PHASE,
		GameLog.seed_announce(7): GameLog.Kind.SYSTEM,
		{"type": "chat", "sender_id": 0, "text": "hi"}: GameLog.Kind.CHAT,
	}
	for token: Dictionary in cases:
		assert_int(GameLog.kind_of(token)).override_failure_message(str(token)).is_equal(cases[token])


func test_an_unknown_type_or_a_string_entry_is_a_system_entry() -> void:
	assert_int(GameLog.kind_of({"type": "from_a_newer_build"})).is_equal(GameLog.Kind.SYSTEM)
	assert_int(GameLog.kind_of("STR_LOG_EXPORT_FAILED")).is_equal(GameLog.Kind.SYSTEM)


# --- "You" -------------------------------------------------------------------

func test_the_viewers_seat_reads_you_and_the_opponent_reads_by_name() -> void:
	var you := TranslationServer.translate("STR_LOG_YOU")
	var mine := GameLog.render_plain(GameLog.played_battle(0, "A", 2), 0)
	assert_str(mine).contains(you)
	assert_str(mine).not_contains("Alice")
	var theirs := GameLog.render_plain(GameLog.played_battle(1, "A", 2), 0)
	assert_str(theirs).contains("Bob")
	assert_str(theirs).not_contains(you)


func test_a_replay_viewer_reads_both_players_by_name() -> void:
	var you := TranslationServer.translate("STR_LOG_YOU")
	for pid in [0, 1]:
		var line := GameLog.render_plain(GameLog.player_pass(pid), GameLog.NO_VIEWER)
		assert_str(line).contains(GameLog.player_names[pid])
		assert_str(line).not_contains(you)


func test_you_covers_short_names_chat_and_banners() -> void:
	var you := TranslationServer.translate("STR_LOG_YOU")
	assert_str(GameLog.render_plain(GameLog.effect_returned_card_to_hand(1, "A", "B"), 1)).contains(you)
	assert_str(GameLog.render_plain({"type": "chat", "sender_id": 1, "text": "gg"}, 1)).contains(you)
	assert_str(GameLog.turn_banner_text(GameLog.turn_start(5, 1), 1)).contains(you)
	assert_str(GameLog.turn_banner_text(GameLog.turn_start(5, 1), 1)).contains("5")


# --- Plain-text lines ----------------------------------------------------------

func _stamp(token: Dictionary, eid: int, cause: int = -1, from: int = -1) -> Dictionary:
	token["eid"] = eid
	if cause >= 0:
		token["cause"] = cause
	if from >= 0:
		token["from"] = from
	return token


func test_plain_lines_indent_two_spaces_per_depth_with_banners_and_captions() -> void:
	var played := _stamp(GameLog.played_battle(0, "A", 2), 2)
	var enter := _stamp(GameLog.ability_resolved(0, "A", "on_enter"), 3, 2)
	var destroyed := _stamp(GameLog.effect_destroyed_card(0, "A", 1, 2, "B"), 4, 3)
	var revenge := _stamp(GameLog.ability_resolved(1, "B", "on_revenge"), 5, 3, 4)
	var rage := _stamp(GameLog.rage_gained(1, 1, 2, "B"), 6, 5)
	var lines := GameLog.render_plain_lines([
		_stamp(GameLog.turn_start(1, 0), 0),
		_stamp(GameLog.phase_start(CardEnums.GamePhase.START), 1), # nothing happened: no divider
		_stamp(GameLog.phase_start(CardEnums.GamePhase.MAIN), 1),
		played, enter, destroyed, revenge, rage,
		"STR_LOG_EXPORT_FAILED",
	], 0)
	assert_int(lines.size()).is_equal(8)
	assert_str(lines[0]).is_equal("=== Turn 1 · %s ===" % TranslationServer.translate("STR_LOG_YOU"))
	assert_str(lines[1]).is_equal(GameLog.render_plain(GameLog.phase_start(CardEnums.GamePhase.MAIN), 0))
	assert_str(lines[2]).is_equal(GameLog.render_plain(played, 0))
	assert_str(lines[3]).is_equal("  " + GameLog.render_plain(enter, 0))
	assert_str(lines[4]).is_equal("    " + GameLog.render_plain(destroyed, 0))
	assert_str(lines[5]).is_equal("    %s  ⤷ from \"%s\"" % [GameLog.render_plain(revenge, 0),
			GameLog.render_plain(destroyed, 0)])
	assert_str(lines[6]).is_equal("      " + GameLog.render_plain(rage, 0))
	assert_str(lines[7]).is_equal("STR_LOG_EXPORT_FAILED")


func test_plain_lines_of_an_old_log_without_stamps_are_flat() -> void:
	var lines := GameLog.render_plain_lines([GameLog.played_battle(0, "A", 2),
			GameLog.effect_destroyed_card(0, "A", 1, 2, "B")], 0)
	for line in lines:
		assert_bool(line.begins_with(" ")).is_false()


func test_plain_lines_resolve_string_entries_like_the_view() -> void:
	var resolve := func(text: String) -> String: return "[b]resolved %s[/b]" % text
	assert_array(GameLog.render_plain_lines(["STR_X"], 0, resolve)).is_equal(["resolved STR_X"] as Array[String])

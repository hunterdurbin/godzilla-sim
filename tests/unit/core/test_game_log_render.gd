extends GdUnitTestSuite

## GameLog's view-facing rendering (hunterdurbin/godzilla-sim-issue-tracker#125):
## the kind table (hunterdurbin/godzilla-sim-issue-tracker#123 row 12), "You" for the viewer's seat (hunterdurbin/godzilla-sim-issue-tracker#123 row 10)
## and the plain-text lines the export and bug report share (hunterdurbin/godzilla-sim-issue-tracker#123 row 19).

## Symbols the log may use that the bundled font (NotoSans) lacks: each one
## renders through the system fallback font on every platform we ship. Any
## other non-Latin symbol shows as a "○" placeholder: ⟲ on a replacement
## row did (hunterdurbin/godzilla-sim-issue-tracker#136).
const FALLBACK_SYMBOLS := "✦↳⤷↓"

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
		GameLog.cards_drawn(0, 1): GameLog.Kind.DRAW_SEARCH,
		GameLog.monster_moved(0, 3, 4): GameLog.Kind.MOVE,
		GameLog.rage_reduced(0, 1, 2): GameLog.Kind.RAGE,
		GameLog.turn_end(2, 1): GameLog.Kind.TURN_PHASE,
		GameLog.rage_gained(0, 1, 3): GameLog.Kind.RAGE,
		GameLog.battle_card_crushed("B", 1, 2): GameLog.Kind.RULE_ACTION,
		GameLog.continuous_stop(1, "P", GameEvents.PASSIVE_DESTROY_PROTECTION): GameLog.Kind.RULE_ACTION,
		GameLog.turn_start(2, 1): GameLog.Kind.TURN_PHASE,
		GameLog.phase_start(CardEnums.GamePhase.MAIN): GameLog.Kind.TURN_PHASE,
		GameLog.seed_announce(7): GameLog.Kind.SYSTEM,
		GameLog.first_player_drawn(0): GameLog.Kind.SYSTEM,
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


func test_you_covers_effect_lines_chat_and_banners() -> void:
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


func test_the_plain_export_shows_the_keyword_on_the_resolution_entry() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#123 rows 19, 25.
	var played := _stamp(GameLog.played_battle(0, "A", 2), 1)
	var awakening := _stamp(GameLog.ability_resolved(0, "A", "on_enter", {"awakening": 6}), 2, 1)
	var dominate := _stamp(GameLog.ability_resolved(0, "B", "on_phase_start", {"dominate": true}), 3)
	var lines := GameLog.render_plain_lines([played, awakening, dominate], 0)
	assert_str(lines[1]).is_equal("  ✦ ❰A❱ · Enter · Awakening 6")
	assert_str(lines[2]).is_equal("✦ ❰B❱ · Phase start · Dominate")


func test_a_folded_move_past_zone_8_counts_its_steps() -> void:
	var line := GameLog.render_plain(GameLog.monster_moved(1, 7, 9, [[7, 8], [8, 9]]), 0)
	assert_str(line).is_equal("Bob: monster moved from Zone 7 past Zone 8 (2 steps)")


func test_plain_lines_of_an_old_log_without_stamps_are_flat() -> void:
	var lines := GameLog.render_plain_lines([GameLog.played_battle(0, "A", 2),
			GameLog.effect_destroyed_card(0, "A", 1, 2, "B")], 0)
	for line in lines:
		assert_bool(line.begins_with(" ")).is_false()


func test_plain_lines_resolve_string_entries_like_the_view() -> void:
	var resolve := func(text: String) -> String: return "[b]resolved %s[/b]" % text
	assert_array(GameLog.render_plain_lines(["STR_X"], 0, resolve)).is_equal(["resolved STR_X"] as Array[String])


# --- Wording inside the nesting (hunterdurbin/godzilla-sim-issue-tracker#127) ---

func test_player_names_are_never_shortened() -> void:
	# "Player 1" / "Player 2" used to both read "Player".
	GameLog.player_names = ["Player 1", "Player 2"] as Array[String]
	var line := GameLog.render_plain(GameLog.effect_destroyed_card(0, "A", 1, 2, "B"), 0)
	assert_str(line).contains("Player 2's Zone 3")


func test_a_nested_effect_line_is_a_sentence_without_its_source_card() -> void:
	# Inside its ability resolution entry the source card is the parent row's.
	var nested := _stamp(GameLog.effect_destroyed_card(0, "SRC", 1, 2, "B"), 4, 3)
	var line := GameLog.render_plain(nested, 0)
	assert_str(line).is_equal("Destroy: %s destroyed ❰B❱ in Bob's Zone 3" % TranslationServer.translate("STR_LOG_YOU"))
	# The viewer's own zone reads "your".
	var own := GameLog.render_plain(_stamp(GameLog.effect_destroyed_card(1, "SRC", 0, 2, "B"), 5, 3), 0)
	assert_str(own).is_equal("Destroy: Bob destroyed ❰B❱ in your Zone 3")


func test_a_flat_effect_line_keeps_its_source_card() -> void:
	# An older replay without stamps has no resolution entry to sit under.
	var line := GameLog.render_plain(GameLog.effect_added_card_to_hand(0, "SRC", "B"), GameLog.NO_VIEWER)
	assert_str(line).is_equal("Alice added ❰B❱ to hand (❰SRC❱)")


# --- GAME OVER reason (hunterdurbin/godzilla-sim-issue-tracker#304) -----------

func test_a_concede_game_over_line_renders_its_piped_reason() -> void:
	var line := GameLog.render_plain(GameLog.game_over(1, GameLog.concede_reason_key(0)), GameLog.NO_VIEWER)
	assert_str(line).not_contains("STR_LOG_REASON")
	assert_str(line).not_contains("|player=")
	assert_str(line).contains(GameLog.render_reason(GameLog.concede_reason_key(0)))
	assert_str(line).contains("Alice")


func test_a_plain_reason_key_still_renders_translated() -> void:
	var line := GameLog.render_plain(GameLog.game_over(0, "STR_LOG_REASON_INVASION_VICTORY"), GameLog.NO_VIEWER)
	assert_str(line).not_contains("STR_LOG_REASON")
	assert_str(line).contains(TranslationServer.translate("STR_LOG_REASON_INVASION_VICTORY"))


func test_every_new_line_renders_in_english_and_japanese() -> void:
	var tokens: Array[Dictionary] = [
		GameLog.cards_drawn(0, 1), GameLog.cards_drawn(0, 3), GameLog.play_cancelled(0),
		GameLog.rage_reduced(0, 2, 1), GameLog.monster_moved(0, 3, 4), GameLog.monster_moved(0, 8, 9),
		GameLog.monster_deck_played(0, "M"), GameLog.zone_card_moved(0, "A", 1, 2),
		GameLog.zone_card_moved(0, "A", 1, 2, true), GameLog.placed_under_zone(0, "A", 2),
		GameLog.strategy_left(0, "S"), GameLog.strategy_left(0, "S", 3),
		GameLog.illegal_card_discarded(0, "S", 3), GameLog.turn_end(4, 1),
		GameLog.effect_shuffled_cards_into_deck(0, "SRC", [{"id": "A"}] as Array[Dictionary]),
		GameLog.invaded(0, "TOP", false, true), GameLog.battle_card_crushed("B", 1, 2),
		GameLog.battle_card_overloaded("B", 1, 2), GameLog.burst_discarded(0, "M"),
		GameLog.counter_power_increased(0, "B", 2, 4000), {"type": "destroy_replaced", "card_id": "B", "player_id": 1, "zone_index": 2},
		GameLog.would_be_destroyed("B", 1, 2, GameLog.WOULD_BE_DESTROYED),
		GameLog.would_be_destroyed("B", 1, 2, GameLog.WOULD_BE_CRUSHED),
		GameLog.would_be_destroyed("B", 1, 2, GameLog.WOULD_BE_OVERLOADED),
		GameLog.destroy_replacement("B", "B", 1, 2),
		GameLog.monster_moved(0, 1, 4, [[1, 2], [2, 3], [3, 4]]),
		GameLog.monster_moved(0, 7, 9, [[7, 8], [8, 9]]),
		GameLog.ability_resolved(0, "A", "on_enter", {"awakening": 6}),
		GameLog.ability_resolved(0, "A", "on_enter", {"dominate": true}),
		GameLog.ability_resolved(0, "A", "on_crush+on_revenge"),
		_blocked(GameLog.ability_resolved(0, "A", "evolution")),
	]
	for kind: String in GameEvents.STOP_KINDS:
		tokens.append(GameLog.continuous_stop(1, "P", kind))
	var saved := TranslationServer.get_locale()
	for locale: String in ["en", "ja"]:
		TranslationServer.set_locale(locale)
		for token in tokens:
			var line := GameLog.render_plain(token, 0)
			assert_str(line).override_failure_message("%s %s" % [locale, str(token)]).is_not_empty()
			assert_bool(line.contains("STR_") or line.contains("{")).override_failure_message(
					"%s %s -> %s" % [locale, str(token), line]).is_false()
	TranslationServer.set_locale(saved)


func _blocked(token: Dictionary) -> Dictionary:
	token[CauseScope.KEY_RESULT] = "blocked"
	return token


## The export indents a blocked Evolve inside the effect that asked for it.
func test_a_blocked_evolve_reads_blocked_in_both_languages(language: String, own: String, inside: String,
		test_parameters := [
			["en", "✦ ❰A❱ · Phase start (blocked)", "  ✦ ❰B❱ · Evolution (blocked)"],
			["ja", "✦ ❰A❱ · フェイズ開始時（進化不可）", "  ✦ ❰B❱ · 進化（進化不可）"],
		]) -> void:
	var saved := TranslationServer.get_locale()
	TranslationServer.set_locale(language)
	var lines := GameLog.render_plain_lines([
		_blocked(_stamp(GameLog.ability_resolved(0, "A", "on_phase_start"), 1)),
		_stamp(GameLog.ability_resolved(0, "C", "on_enter"), 2),
		_blocked(_stamp(GameLog.ability_resolved(0, "B", "evolution"), 3, 2)),
	], 0)
	TranslationServer.set_locale(saved)
	assert_array(lines).has_size(3)
	assert_str(lines[0]).is_equal(own)
	assert_str(lines[lines.size() - 1]).is_equal(inside)


func test_every_log_string_uses_glyphs_that_render() -> void:
	var font: FontFile = load("res://assets/ui/fonts/NotoSans-Regular.ttf")
	var csv := FileAccess.open("res://translations/strings.csv", FileAccess.READ)
	var missing: Array[String] = []
	while not csv.eof_reached():
		var row := csv.get_csv_line()
		if row.size() < 3 or not row[0].begins_with("STR_LOG"):
			continue
		for column: int in [1, 2]:
			for ch: String in row[column]:
				var code := ch.unicode_at(0)
				# CJK and kana come from the system's Japanese font.
				var cjk := (code >= 0x3000 and code <= 0x9FFF) or (code >= 0xFF00 and code <= 0xFFEF)
				if code > 127 and not cjk and not font.has_char(code) and not FALLBACK_SYMBOLS.contains(ch):
					missing.append("%s: %s" % [row[0], ch])
	assert_array(missing).is_empty()


# --- First player drawn (hunterdurbin/godzilla-sim-issue-tracker#330) --------

func test_first_player_drawn_names_the_seat_and_is_a_system_line() -> void:
	var token := GameLog.first_player_drawn(1)

	assert_int(GameLog.kind_of(token)).is_equal(GameLog.Kind.SYSTEM)
	assert_str(GameLog.render_plain(token)).contains("Bob")
	assert_str(GameLog.render_plain(token, 1)).contains("You")


# --- All Together counter lines (hunterdurbin/godzilla-sim-issue-tracker#345) ---

func test_counter_opponent_and_points_lines_render_for_viewer_and_names() -> void:
	var chosen := GameLog.counter_opponent_chosen(0, 1)
	assert_int(GameLog.kind_of(chosen)).is_equal(GameLog.Kind.TURN_PHASE)
	assert_str(GameLog.render_plain(chosen)).contains("Alice").contains("Bob")
	assert_str(GameLog.render_plain(chosen, 0)).contains("You").contains("Bob")
	assert_str(GameLog.render_plain(chosen, 1)).contains("Alice").contains("You")

	var scored := GameLog.counter_points_scored(1, 3, 7)
	assert_int(GameLog.kind_of(scored)).is_equal(GameLog.Kind.RULE_ACTION)
	assert_str(GameLog.render_plain(scored)).contains("Bob").contains("7 (+3)")
	assert_str(GameLog.render_plain(scored, 1)).contains("You")


func test_counter_lines_name_the_defender_only_when_the_token_carries_one() -> void:
	var plain := GameLog.render_plain(GameLog.counter_succeeded(0, 5, 3))
	assert_str(plain).not_contains("Bob")
	var named := GameLog.counter_succeeded(0, 5, 3, 0, 0, 1)
	assert_str(GameLog.render_plain(named)).contains("Bob")
	assert_str(GameLog.render_plain(named, 1)).contains("You")
	assert_str(GameLog.render_plain(GameLog.counter_failed(0, 1, 3, 0, 0, 1))).contains("Bob")
	assert_str(GameLog.render_plain(GameLog.counter_immunity(0, 4, 5, 1))).contains("Bob")
	assert_bool(GameLog.counter_failed(0, 1, 3).has("defender_id")).is_false()


func test_counter_points_line_shows_the_new_total_and_the_gain() -> void:
	assert_str(GameLog.render_plain(GameLog.counter_points_scored(1, 1, 8))).contains("Bob").contains("8 (+1)")
	assert_str(GameLog.render_plain(GameLog.counter_points_scored(1, 3, 8), 1)).contains("You").contains("8 (+3)")


func test_counter_prevented_names_the_counterer_only_at_all_together() -> void:
	var plain := GameLog.counter_prevented(1, "EBP04-031_T_0")
	assert_bool(plain.has("counterer_id")).is_false()
	assert_str(GameLog.render_plain(plain)).not_contains("Alice")
	assert_str(GameLog.render_plain(GameLog.counter_prevented(1, "EBP04-031_T_0", 0))).contains("Alice")
	assert_str(GameLog.render_plain(GameLog.counter_prevented(1, "", 0), 0)).contains("You")


# --- Replay round trip ---------------------------------------------------------

## A replay reads its tokens back from JSON, where every int is a float: each
## line reads as it did live (hunterdurbin/godzilla-sim-issue-tracker#354).
func test_numbers_read_the_same_after_a_json_round_trip() -> void:
	var tokens: Array[Dictionary] = [
		GameLog.turn_start(3, 1),
		GameLog.turn_end(3, 1),
		{"type": "start_phase_draw", "count": 2},
		GameLog.cards_drawn(0, 2),
		GameLog.gained_rage(0, 4, "A"),
		GameLog.rage_gained(0, 2, 6),
		GameLog.rage_reduced(0, 1, 5),
		GameLog.played_monster(0, "A", 3),
		GameLog.burst_played(0, "A", 3, 7),
		{"type": "effect_gained_rage_from_mill", "player_id": 0, "rage": 2, "milled_id": "A"},
		{"type": "effect_gained_rage", "player_id": 0, "amount": 2, "rage": 6},
		GameLog.counter_succeeded(0, 6000, 5000, 1000, 500),
		GameLog.counter_succeeded(0, 6000, 5000, 0, 0, 1),
		GameLog.counter_failed(0, 0, 5000),
		GameLog.counter_immunity(0, 4000, 5000),
		GameLog.counter_points_scored(0, 1, 3),
		GameLog.counter_power_increased(0, "A", 2, 1000),
		GameLog.counter_prevention_granted(0, "A", 5000),
		GameLog.seed_announce(2226684259),
	]
	for token in tokens:
		var replayed: Dictionary = JSON.parse_string(JSON.stringify(token))
		var live := GameLog.render(token)
		assert_str(live).override_failure_message(str(token)).is_not_empty()
		assert_str(GameLog.render(replayed)).override_failure_message(str(token)).is_equal(live)

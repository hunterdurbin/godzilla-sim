extends GdUnitTestSuite

## What the Extras lists show (SavedMatchKind), without a scene: which entries
## get a row under the filters, the count, and a row's text for replays, saves
## and the saves offered for hosting online.

const OLD := "0.0.1"

var _locale: String


func before_test() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_test() -> void:
	TranslationServer.set_locale(_locale)


func _current() -> String:
	return GameSerializer._get_game_version()


func _replay(fields: Dictionary = {}) -> Dictionary:
	return fields.merged({
		"path": "user://none.json", "timestamp": "2026-01-05 10:00:00",
		"player_names": ["Alice", "Bob"], "winner_id": 0, "turns": 7,
		"deck_names": ["Deck A", "Deck B"], "label": "",
		"game_version": _current(), "is_favorite": false,
	})


func _save(fields: Dictionary = {}) -> Dictionary:
	return fields.merged({
		"path": "user://none.json", "timestamp": "2026-01-05 10:00:00",
		"player_names": ["Alice", "Bob"], "turn_number": 4, "mode": "solo",
		"deck_names": ["Deck A", "Deck B"], "label": "",
		"game_version": _current(), "is_favorite": false,
		"table": int(GameState.Table.HEAD_TO_HEAD),
	})


func _labels(entries: Array[Dictionary]) -> Array:
	return entries.map(func(entry: Dictionary) -> String: return entry["label"])


## Newest first, as the files are listed: a plain one, an old favorite, a
## favorite All Together one and an old plain one.
func _mixed() -> Array[Dictionary]:
	return [
		_save({"label": "new"}),
		_save({"label": "old favorite", "game_version": OLD, "is_favorite": true}),
		_save({"label": "table favorite", "is_favorite": true,
			"table": int(GameState.Table.ALL_TOGETHER)}),
		_save({"label": "old", "game_version": OLD}),
	]


# --- Filters and count ---

func test_no_filter_shows_every_entry_in_the_given_order() -> void:
	for kind: SavedMatchKind in [SavedMatchKind.replays(), SavedMatchKind.saves()]:
		assert_array(_labels(kind.shown(_mixed(), false, false))) \
			.is_equal(["new", "old favorite", "table favorite", "old"])


func test_the_filters_narrow_alone_and_together() -> void:
	for kind: SavedMatchKind in [SavedMatchKind.replays(), SavedMatchKind.saves()]:
		assert_array(_labels(kind.shown(_mixed(), true, false))) \
			.is_equal(["old favorite", "table favorite"])
		assert_array(_labels(kind.shown(_mixed(), false, true))) \
			.is_equal(["new", "table favorite"])
		assert_array(_labels(kind.shown(_mixed(), true, true))) \
			.is_equal(["table favorite"])


func test_an_entry_with_no_version_is_not_the_current_version() -> void:
	var entries: Array[Dictionary] = [_save({"game_version": ""})]
	assert_array(SavedMatchKind.saves().shown(entries, false, true)).is_empty()


func test_hosting_online_leaves_all_together_saves_out() -> void:
	var kind := SavedMatchKind.saves_to_host()
	assert_array(_labels(kind.shown(_mixed(), false, false))) \
		.is_equal(["new", "old favorite", "old"])
	assert_array(_labels(kind.shown(_mixed(), true, true))).is_empty()


func test_the_count_covers_every_entry_whatever_the_filters_hide() -> void:
	for kind: SavedMatchKind in [SavedMatchKind.replays(), SavedMatchKind.saves()]:
		assert_str(kind.count_text(_mixed(), 1)).is_equal("1 shown / 4 total (2 favorited)")


func test_the_count_of_saves_to_host_covers_only_those() -> void:
	assert_str(SavedMatchKind.saves_to_host().count_text(_mixed(), 1)) \
		.is_equal("1 shown / 3 total (1 favorited)")


func test_offered_leaves_out_only_what_can_never_be_listed() -> void:
	assert_array(_labels(SavedMatchKind.saves().offered(_mixed()))) \
		.is_equal(["new", "old favorite", "table favorite", "old"])
	assert_array(_labels(SavedMatchKind.saves_to_host().offered(_mixed()))) \
		.is_equal(["new", "old favorite", "old"])


func test_saves_to_host_are_starred_but_not_managed() -> void:
	var host := SavedMatchKind.saves_to_host().store
	assert_bool(host.toggle_favorite == SavedMatchKind.saves().store.toggle_favorite).is_true()
	assert_bool(host.manages).is_false()
	for kind: SavedMatchKind in [SavedMatchKind.replays(), SavedMatchKind.saves()]:
		assert_bool(kind.store.manages).is_true()


# --- Row text ---

func test_a_replay_row_names_the_winner() -> void:
	assert_str(SavedMatchKind.replays().row_text(_replay({"winner_id": 1}))).is_equal(
		"2026-01-05 10:00:00  |  Alice vs Bob  |  7 turns  |  Winner: Bob\nDeck A vs Deck B")


func test_a_replay_without_a_winner_reads_as_abandoned() -> void:
	assert_str(SavedMatchKind.replays().row_text(_replay({"winner_id": -1}))).is_equal(
		"2026-01-05 10:00:00  |  Alice vs Bob  |  7 turns  |  Abandoned\nDeck A vs Deck B")


func test_a_replay_whose_winner_has_no_name_shows_a_question_mark() -> void:
	assert_str(SavedMatchKind.replays().row_text(_replay({"winner_id": 5}))) \
		.contains("Winner: ?")


func test_a_save_row_names_its_turn_and_mode() -> void:
	for kind: SavedMatchKind in [SavedMatchKind.saves(), SavedMatchKind.saves_to_host()]:
		assert_str(kind.row_text(_save())).is_equal(
			"2026-01-05 10:00:00  |  Alice vs Bob  |  Turn 4  |  solo\nDeck A vs Deck B")


func test_a_row_names_every_seat_of_an_all_together_table() -> void:
	var seats := {"player_names": ["Alice", "Bot 1", "Bot 2"], "deck_names": ["X", "", "Z"]}
	assert_str(SavedMatchKind.replays().row_text(_replay(seats.merged({"winner_id": 2})))).is_equal(
		"2026-01-05 10:00:00  |  Alice vs Bot 1 vs Bot 2  |  7 turns  |  Winner: Bot 2\nX vs  vs Z")
	assert_str(SavedMatchKind.saves().row_text(_save(seats))).is_equal(
		"2026-01-05 10:00:00  |  Alice vs Bot 1 vs Bot 2  |  Turn 4  |  solo\nX vs  vs Z")


func test_label_another_version_and_missing_decks() -> void:
	var fields := {"label": "final", "game_version": OLD, "deck_names": ["", ""]}
	assert_str(SavedMatchKind.replays().row_text(_replay(fields))).is_equal(
		"[final] 2026-01-05 10:00:00  |  Alice vs Bob  |  7 turns  |  Winner: Alice  (v0.0.1)")
	assert_str(SavedMatchKind.saves().row_text(_save(fields))).is_equal(
		"[final] 2026-01-05 10:00:00  |  Alice vs Bob  |  Turn 4  |  solo  (v0.0.1)")


func test_an_unknown_version_adds_no_warning() -> void:
	assert_str(SavedMatchKind.saves().row_text(_save({"game_version": ""}))) \
		.not_contains("(v")


func test_a_row_is_in_the_players_language() -> void:
	TranslationServer.set_locale("ja")
	assert_str(SavedMatchKind.replays().row_text(_replay())).contains("7 ターン  |  勝者: Alice")
	assert_str(SavedMatchKind.saves().row_text(_save())).contains("ターン 4")

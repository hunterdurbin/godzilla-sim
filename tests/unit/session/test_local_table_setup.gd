extends GdUnitTestSuite

## A local All Together table (hunterdurbin/godzilla-sim-issue-tracker#234):
## LocalTableSetup's seats in the order added, and the SessionConfig the
## singletons give for it
## (hunterdurbin/godzilla-sim-issue-tracker#211 rows 5, 20, 26).

var _mode_before: NetworkManager.Mode
var _table_before: LocalTableSetup
var _decks_before: Array
var _bot_before: BotConfig
var _difficulty_before: BotConfig.Difficulty


func before_test() -> void:
	_mode_before = NetworkManager.mode
	_table_before = NetworkManager.local_table
	_decks_before = DecklistManager._player_decks.duplicate()
	_bot_before = NetworkManager.bot_config
	_difficulty_before = NetworkManager.bot_difficulty


func after_test() -> void:
	NetworkManager.mode = _mode_before
	NetworkManager.local_table = _table_before
	DecklistManager._player_decks = _decks_before
	NetworkManager.bot_config = _bot_before
	NetworkManager.bot_difficulty = _difficulty_before


func _table(difficulties: Array[BotConfig.Difficulty]) -> LocalTableSetup:
	var setup := LocalTableSetup.new()
	for d in difficulties:
		setup.add_bot(d)
	return setup


# --- LocalTableSetup ---

func test_the_human_is_seated_first_and_bots_in_the_order_added() -> void:
	var setup := _table([BotConfig.Difficulty.EASY, BotConfig.Difficulty.HARD])

	assert_array(setup.difficulties).is_equal(
			[LocalTableSetup.NO_BOT, BotConfig.Difficulty.EASY, BotConfig.Difficulty.HARD])
	assert_bool(setup.is_bot(0)).is_false()
	assert_bool(setup.is_bot(1)).is_true()


func test_a_table_seats_three_or_four() -> void:
	var setup := _table([BotConfig.Difficulty.EASY])
	assert_bool(setup.is_full_enough()).is_false()

	setup.add_bot(BotConfig.Difficulty.EASY)
	assert_bool(setup.is_full_enough()).is_true()
	assert_bool(setup.add_bot(BotConfig.Difficulty.EASY)).is_true()
	assert_bool(setup.add_bot(BotConfig.Difficulty.EASY)).is_false()
	assert_int(setup.seat_count()).is_equal(LocalTableSetup.MAX_SEATS)


func test_kaiju_seats_as_hard() -> void:
	var setup := _table([BotConfig.Difficulty.KAIJU, BotConfig.Difficulty.EASY])
	setup.set_difficulty(2, BotConfig.Difficulty.KAIJU)

	assert_array(setup.difficulties).is_equal(
			[LocalTableSetup.NO_BOT, BotConfig.Difficulty.HARD, BotConfig.Difficulty.HARD])


func test_removing_a_bot_moves_the_later_seats_up() -> void:
	var setup := _table([BotConfig.Difficulty.EASY, BotConfig.Difficulty.NORMAL,
			BotConfig.Difficulty.HARD])

	assert_bool(setup.remove_bot(1)).is_true()

	assert_array(setup.difficulties).is_equal(
			[LocalTableSetup.NO_BOT, BotConfig.Difficulty.NORMAL, BotConfig.Difficulty.HARD])


func test_the_human_cannot_be_removed_or_given_a_difficulty() -> void:
	var setup := _table([BotConfig.Difficulty.EASY, BotConfig.Difficulty.EASY])

	assert_bool(setup.remove_bot(0)).is_false()
	assert_bool(setup.set_difficulty(0, BotConfig.Difficulty.HARD)).is_false()
	assert_int(setup.difficulties[0]).is_equal(LocalTableSetup.NO_BOT)


# --- SessionConfig.from_singletons ---

func test_a_solo_bot_game_with_a_local_table_seats_all_together() -> void:
	var setup := _table([BotConfig.Difficulty.EASY, BotConfig.Difficulty.NORMAL,
			BotConfig.Difficulty.HARD])
	setup.format = "rumble_east"
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_table = setup
	DecklistManager.clear_selections()
	for seat in range(4):
		DecklistManager.set_player_deck_from_entries(seat, "Deck %d" % seat, [], [])

	var cfg := SessionConfig.from_singletons()

	assert_int(cfg.table).is_equal(GameState.Table.ALL_TOGETHER)
	assert_int(cfg.seat_count).is_equal(4)
	assert_str(cfg.format).is_equal("rumble_east")
	assert_array(cfg.bot_difficulties).is_equal(setup.difficulties)
	assert_array(cfg.deck_names).is_equal(["Deck 0", "Deck 1", "Deck 2", "Deck 3"])
	assert_int(cfg.decks.size()).is_equal(4)
	assert_int(cfg.player_names.size()).is_equal(4)
	for deck: Dictionary in cfg.decks:
		assert_bool(deck.has("main_deck")).is_true()


func test_a_seat_with_no_deck_takes_the_fallback() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_table = _table([BotConfig.Difficulty.EASY, BotConfig.Difficulty.EASY])
	DecklistManager.clear_selections()

	var cfg := SessionConfig.from_singletons()

	assert_array(cfg.decks).is_equal([{}, {}, {}])


func test_a_stale_local_table_never_seats_another_mode() -> void:
	NetworkManager.local_table = _table([BotConfig.Difficulty.EASY, BotConfig.Difficulty.EASY])
	NetworkManager.mode = NetworkManager.Mode.SOLO

	var cfg := SessionConfig.from_singletons()

	assert_int(cfg.table).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_int(cfg.seat_count).is_equal(2)
	assert_array(cfg.bot_difficulties).is_empty()


func test_solo_v_bot_without_a_local_table_is_head_to_head() -> void:
	NetworkManager.local_table = null
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT

	var cfg := SessionConfig.from_singletons()

	assert_int(cfg.table).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_int(cfg.seat_count).is_equal(2)


# --- apply_save: the table a loaded save seats (#340) ---

func _save(table: GameState.Table, config: SessionConfig) -> Dictionary:
	var seats: int = 4 if table == GameState.Table.ALL_TOGETHER else 2
	var state := GameState.new(seats, table)
	var names: Array[String] = []
	for seat in range(seats):
		names.append("")
	return JSON.parse_string(JSON.stringify(GameSerializer.serialize_game_state(
			state, 0, "solo_bot", "HARD", names, 0, config)))


func _session(table: GameState.Table, seats: int) -> SessionConfig:
	var cfg := SessionConfig.new()
	cfg.table = table
	cfg.seat_count = seats
	cfg.format = "rumble_east"
	var all: Array[int] = [LocalTableSetup.NO_BOT, BotConfig.Difficulty.HARD,
			BotConfig.Difficulty.EASY, BotConfig.Difficulty.NORMAL]
	cfg.bot_difficulties.assign(all.slice(0, seats))
	return cfg


func test_apply_save_seats_an_all_together_save_with_its_difficulties_and_format() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_table = null

	LocalTableSetup.apply_save(_save(GameState.Table.ALL_TOGETHER, _session(GameState.Table.ALL_TOGETHER, 4)))

	assert_object(NetworkManager.local_table).is_not_null()
	assert_str(NetworkManager.local_table.format).is_equal("rumble_east")
	assert_array(Array(NetworkManager.local_table.difficulties)).contains_exactly([
			LocalTableSetup.NO_BOT, BotConfig.Difficulty.HARD,
			BotConfig.Difficulty.EASY, BotConfig.Difficulty.NORMAL])
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO_BOT)


func test_apply_save_clears_a_stale_table_for_a_head_to_head_save_and_keeps_the_mode() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_table = _table([BotConfig.Difficulty.HARD, BotConfig.Difficulty.EASY])

	LocalTableSetup.apply_save(_save(GameState.Table.HEAD_TO_HEAD, null))

	assert_object(NetworkManager.local_table).is_null()
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO)


func test_a_head_to_head_save_is_the_same_with_or_without_a_session_config() -> void:
	var with_cfg := _save(GameState.Table.HEAD_TO_HEAD, _session(GameState.Table.HEAD_TO_HEAD, 2))
	var without := _save(GameState.Table.HEAD_TO_HEAD, null)
	assert_bool(with_cfg.has("bot_difficulties")).is_false()
	assert_bool(with_cfg.has("format")).is_false()
	with_cfg.erase("timestamp")
	without.erase("timestamp")
	assert_str(JSON.stringify(with_cfg, "\t", true)).is_equal(JSON.stringify(without, "\t", true))


# --- Each seat's deck pick (hunterdurbin/godzilla-sim-issue-tracker#342) ---

const MONSTER := "ESD01-001"
const BATTLE := "ESD02-013"


func _pick(seat: int, deck_name: String, main: String, qty: int) -> void:
	DecklistManager.set_player_deck_from_entries(seat, deck_name,
			[{"card_number": MONSTER, "quantity": 1}],
			[{"card_number": main, "quantity": qty}])


## An All Together save of `seats` seats taken with the current selections.
func _picked_save(seats: int) -> Dictionary:
	var state := GameState.new(seats, GameState.Table.ALL_TOGETHER)
	var names: Array[String] = []
	for seat in range(seats):
		names.append(DecklistManager.get_player_deck_name(seat))
	return JSON.parse_string(JSON.stringify(GameSerializer.serialize_game_state(
			state, 0, "solo_bot", "HARD", names, 0, _session(GameState.Table.ALL_TOGETHER, seats))))


func test_apply_save_restores_each_seats_deck_pick_in_a_four_seat_save() -> void:
	DecklistManager.clear_selections()
	_pick(0, "Mine", BATTLE, 3)
	_pick(2, "Third", "ESD01-005", 4)
	var save := _picked_save(4)
	DecklistManager.clear_selections()
	_pick(0, "Other", "ESD01-005", 1)

	LocalTableSetup.apply_save(save)

	assert_str(DecklistManager.get_player_deck_name(0)).is_equal("Mine")
	assert_bool(DecklistManager.has_player_deck(1)).is_false()
	assert_str(DecklistManager.get_player_deck_name(2)).is_equal("Third")
	assert_int(DecklistManager.build_main_deck_for_player(0).size()).is_equal(3)
	assert_int(DecklistManager.build_main_deck_for_player(2).size()).is_equal(4)
	assert_int(DecklistManager.get_player_monster_deck(0).size()).is_equal(1)


func test_apply_save_restores_a_three_seat_save_and_clears_the_fourth_seat() -> void:
	DecklistManager.clear_selections()
	for seat in range(3):
		_pick(seat, "D%d" % seat, BATTLE, seat + 1)
	var save := _picked_save(3)
	_pick(3, "Stale", BATTLE, 1)

	LocalTableSetup.apply_save(save)

	for seat in range(3):
		assert_str(DecklistManager.get_player_deck_name(seat)).is_equal("D%d" % seat)
	assert_bool(DecklistManager.has_player_deck(3)).is_false()


func test_a_save_from_before_deck_picks_leaves_the_selections_alone() -> void:
	DecklistManager.clear_selections()
	_pick(0, "Mine", BATTLE, 3)
	var save := _picked_save(4)
	save.erase("deck_picks")
	_pick(0, "Menu", BATTLE, 2)

	LocalTableSetup.apply_save(save)

	assert_str(DecklistManager.get_player_deck_name(0)).is_equal("Menu")


func test_a_head_to_head_save_has_no_deck_picks_and_leaves_the_selections_alone() -> void:
	var save := _save(GameState.Table.HEAD_TO_HEAD, null)
	assert_bool(save.has("deck_picks")).is_false()
	assert_array(GameSerializer.deck_picks_from_save(save)).is_empty()
	DecklistManager.clear_selections()
	_pick(0, "Keep", BATTLE, 2)

	LocalTableSetup.apply_save(save)

	assert_str(DecklistManager.get_player_deck_name(0)).is_equal("Keep")


func test_deck_picks_from_save_skips_malformed_picks_and_rebuilds_entries() -> void:
	DecklistManager.clear_selections()
	_pick(0, "Mine", BATTLE, 3)
	var save := _picked_save(4)
	var picks: Array = save["deck_picks"]
	picks[1] = {"deck_name": "NoEntries"}
	picks[2] = "junk"
	picks[3] = {"deck_name": "Bad", "monster_entries": [], "main_entries": [{"card_number": 5, "quantity": 1}]}

	var read := GameSerializer.deck_picks_from_save(save)

	assert_int(read.size()).is_equal(4)
	assert_str(read[0]["deck_name"]).is_equal("Mine")
	assert_int(typeof(read[0]["main_entries"][0]["quantity"])).is_equal(TYPE_INT)
	assert_int(read[0]["main_entries"][0]["quantity"]).is_equal(3)
	for seat in range(1, 4):
		assert_bool(read[seat].is_empty()).is_true()
	LocalTableSetup.apply_save(save)
	assert_str(DecklistManager.get_player_deck_name(0)).is_equal("Mine")
	assert_bool(DecklistManager.has_player_deck(1)).is_false()

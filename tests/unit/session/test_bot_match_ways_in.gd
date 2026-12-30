extends GdUnitTestSuite

## Every way into a match with a bot takes the player's saved bot speed and
## playstyle through BotMatchSetup, and a save keeps its own difficulty and
## playstyle (hunterdurbin/godzilla-sim-issue-tracker#452). The other half of
## BotMatchSetup (seed, rematch decks) is test_bot_match_setup.gd's.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const NO_BOT := LocalTableSetup.NO_BOT
const EASY := BotConfig.Difficulty.EASY
const NORMAL := BotConfig.Difficulty.NORMAL
const HARD := BotConfig.Difficulty.HARD
const SOLO_BOT := NetworkManager.Mode.SOLO_BOT
const INVASION := 0
const COUNTER := 1
const NET_FIELDS: Array[String] = ["mode", "local_table", "bot_config",
		"bot_difficulty", "bot_seed"]
const SETTINGS: Array[String] = ["bot_difficulty", "bot_speed_value",
		"bot_playstyle_value", "bot_seed_text"]

var _net: Dictionary = {}
var _seat: int
var _settings: Dictionary = {}
var _selections: Array


func before_test() -> void:
	for field in NET_FIELDS:
		_net[field] = NetworkManager.get(field)
	_seat = NetworkManager.local_player_id
	for key in SETTINGS:
		_settings[key] = GameSettings.get(key)
	_selections = DecklistManager._player_decks.duplicate()
	NetworkManager.bot_config = BotConfig.normal()
	NetworkManager.bot_difficulty = NORMAL
	_set_menu(NORMAL, 0, 0)


func after_test() -> void:
	for field in NET_FIELDS:
		NetworkManager.set(field, _net[field])
	NetworkManager.local_player_id = _seat
	for key in SETTINGS:
		GameSettings.set(key, _settings[key])
	DecklistManager._player_decks = _selections
	GameSerializer.pending_load = {}


## The menu's gear: `speed` 0 = automatic, else tenths of a second;
## `playstyle` 0 = automatic, else BotPlayer.Playstyle + 1.
func _set_menu(difficulty: BotConfig.Difficulty, speed: int, playstyle: int) -> void:
	GameSettings.bot_difficulty = difficulty
	GameSettings.bot_speed_value = speed
	GameSettings.bot_playstyle_value = playstyle
	GameSettings.bot_seed_text = ""


## A Solo v Bot save as read from its file; `difficulty` as the save names it.
func _save(difficulty: String) -> Dictionary:
	var names: Array[String] = ["", ""]
	return _through_json(GameSerializer.serialize_game_state(
			GameState.new(), 0, "solo_bot", difficulty, names, 7))


func _through_json(data: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(data))


## Extras' Load Game, up to the board opening.
func _load(data: Dictionary) -> void:
	var extras: Control = auto_free(load("res://scenes/menus/Extras.tscn").instantiate())
	extras._stage_load(data)


func _assert_bot(difficulty: BotConfig.Difficulty, delay: float, playstyle: int) -> void:
	assert_int(NetworkManager.bot_difficulty).is_equal(difficulty)
	assert_float(NetworkManager.bot_config.action_delay).is_equal_approx(delay, 0.001)
	assert_int(NetworkManager.bot_config.forced_playstyle).is_equal(playstyle)


func _values(config: BotConfig) -> Dictionary:
	var out := {}
	for property in config.get_property_list():
		if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[property["name"]] = config.get(property["name"])
	return out


# --- A save's difficulty ---

func test_a_save_of_every_difficulty_loads_with_it() -> void:
	for key: String in BotConfig.Difficulty.keys():
		var difficulty: BotConfig.Difficulty = BotConfig.Difficulty[key]

		_load(_save(key))

		assert_int(NetworkManager.mode).is_equal(SOLO_BOT)
		assert_int(NetworkManager.bot_difficulty).override_failure_message(
				"A %s save loaded as %s" % [key, BotConfig.Difficulty.keys()[NetworkManager.bot_difficulty]]
				).is_equal(difficulty)
		assert_bool(NetworkManager.bot_config.use_planner).is_equal(
				difficulty == BotConfig.Difficulty.KAIJU)


func test_an_unknown_difficulty_loads_as_normal_with_a_warning() -> void:
	NetworkManager.set_bot_difficulty(HARD)

	assert_error(func() -> void: _load(_save("MOTHRA"))).is_push_warning(
			"[BotMatchSetup] The save's bot difficulty \"MOTHRA\" is unknown: the bot plays NORMAL.")

	assert_int(NetworkManager.bot_difficulty).is_equal(NORMAL)


# --- The player's speed and playstyle, on every way in ---

func test_solo_v_bot_takes_the_menus_settings() -> void:
	_set_menu(HARD, 10, 2)
	BotMatchSetup.apply_saved_settings()
	_assert_bot(HARD, 1.0, COUNTER)


func test_a_lobbys_bot_game_takes_the_speed_and_playstyle() -> void:
	_set_menu(HARD, 10, 2)
	NetworkManager.enter_lobby_bot_game()
	NetworkManager.exit_lobby_bot_game()
	_assert_bot(HARD, 1.0, COUNTER)


## A lobby's bot game is seeded as Solo v Bot is: the menu's seed, kept on a
## rematch, else a fresh one, drawn again; never the last match's.
func test_a_lobbys_bot_game_does_not_repeat_the_last_seed() -> void:
	NetworkManager.bot_seed = 77

	NetworkManager.enter_lobby_bot_game()

	assert_int(NetworkManager.bot_seed).is_equal(-1)
	var seeds := _seeds_of_a_match_and_its_rematch()
	NetworkManager.exit_lobby_bot_game()
	assert_int(seeds[0]).is_not_equal(77)
	assert_int(seeds[1]).is_not_equal(seeds[0])


func test_a_lobbys_bot_game_takes_the_menus_seed() -> void:
	GameSettings.bot_seed_text = " 1234 "
	NetworkManager.bot_seed = 77

	NetworkManager.enter_lobby_bot_game()

	var seeds := _seeds_of_a_match_and_its_rematch()
	NetworkManager.exit_lobby_bot_game()
	assert_array(seeds).is_equal([1234, 1234])


## What MatchHost seeds the match about to open with, and its rematch.
func _seeds_of_a_match_and_its_rematch() -> Array[int]:
	var tree := SessionTree.new(self)
	tree.session.bind_table()
	var setup := BotMatchSetup.new()
	var seeds: Array[int] = [setup.seed_match(tree.session.table, -1, false),
			setup.seed_match(tree.session.table, -1, true)]
	tree.board.free()
	return seeds


## Written before saves had a playstyle: the player's.
func test_an_old_save_takes_the_speed_and_playstyle() -> void:
	_set_menu(EASY, 10, 2)
	_load(_save("HARD"))
	_assert_bot(HARD, 1.0, COUNTER)


func test_play_from_here_at_all_together_takes_the_speed_and_playstyle() -> void:
	var replay := ReplayData.new()
	replay.table = GameState.Table.ALL_TOGETHER
	replay.seat_count = 3
	replay.player_names = ["A", "B", "C"] as Array[String]
	replay.bot_difficulties = [NO_BOT, HARD, EASY] as Array[int]
	NetworkManager.set_bot_difficulty(HARD)
	_set_menu(EASY, 10, 2)

	LocalTableSetup.apply_save(ReplaySeats.play_from_here_save(
			replay, {"players": [{}, {}, {}]}, 1, HARD))

	_assert_bot(HARD, 1.0, COUNTER)
	# The seats keep the replay's difficulties; the one you left plays HARD.
	assert_array(NetworkManager.local_table.difficulties).is_equal([HARD, NO_BOT, EASY])


# --- What stays the same ---

## The seed alone decides a match while the speed and playstyle are
## automatic: the bot is the difficulty's own preset, and setting it up draws
## nothing from the RNG.
func test_with_automatic_settings_the_bot_is_the_difficultys_preset() -> void:
	for difficulty: BotConfig.Difficulty in BotConfig.Difficulty.values():
		var preset := _values(BotConfig.from_difficulty(difficulty))
		_set_menu(difficulty, 0, 0)
		seed(5)
		var next_draw := randi()
		seed(5)

		NetworkManager.enter_lobby_bot_game()
		NetworkManager.exit_lobby_bot_game()
		assert_dict(_values(NetworkManager.bot_config)).is_equal(preset)

		_load(_save(BotConfig.Difficulty.keys()[difficulty]))
		assert_dict(_values(NetworkManager.bot_config)).is_equal(preset)
		assert_int(NetworkManager.bot_seed).is_equal(7) # the save's

		assert_int(randi()).is_equal(next_draw)


func test_a_save_without_a_bot_leaves_the_bot_alone() -> void:
	_set_menu(HARD, 10, 2)
	for mode: String in ["solo", GameSerializer.MODE_LESSON]:
		var data := _save("")
		data["mode"] = mode
		_load(data)
		assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO)
		_assert_bot(NORMAL, 0.5, -1)


# --- A save's playstyle ---

## The bot goes on as it played, whatever the menu says since; the speed is
## the player's.
func test_a_save_keeps_the_playstyle_it_was_played_with() -> void:
	_set_menu(HARD, 3, INVASION + 1)
	BotMatchSetup.apply_saved_settings()
	var data := _played_save()
	_set_menu(EASY, 10, COUNTER + 1)

	_load(data)

	_assert_bot(HARD, 1.0, INVASION)


## Automatic is a playstyle choice too.
func test_a_save_keeps_the_automatic_playstyle() -> void:
	BotMatchSetup.apply_saved_settings()
	var data := _played_save()
	_set_menu(EASY, 0, COUNTER + 1)

	_load(data)

	_assert_bot(NORMAL, 0.5, -1)


func test_a_playstyle_no_bot_has_is_the_players() -> void:
	_set_menu(EASY, 0, COUNTER + 1)
	for value: Variant in ["COUNTER", null, 9, -2]:
		var data := _save("HARD")
		data["bot_playstyle"] = value
		_load(data)
		assert_int(NetworkManager.bot_config.forced_playstyle).is_equal(COUNTER)


func test_a_save_without_a_bot_names_no_playstyle() -> void:
	assert_bool(_played_save(NetworkManager.Mode.SOLO).has("bot_playstyle")).is_false()


## GameSession.save_data of a match running in `mode`, through its file.
func _played_save(mode: NetworkManager.Mode = SOLO_BOT) -> Dictionary:
	NetworkManager.mode = mode
	var tree := SessionTree.new(self)
	tree.session.bind_table()
	var tm := tree.session.start_host_session(CardData, 0,
			{"turn_number": 3, "current_player_id": 0, "current_phase": CardEnums.GamePhase.MAIN, "current_sub_phase": 1},
			SessionConfig.from_singletons())
	tm.resume_game()
	var data := tree.session.save_data()
	tree.board.free()
	return _through_json(data)

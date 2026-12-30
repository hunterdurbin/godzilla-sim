extends GdUnitTestSuite

## A seeded match (a bot's, or a loaded save's) seeds the global RNG for
## itself only: whatever follows it draws afresh, and a seed set by anyone
## else (a scenario, a test) is left alone
## (hunterdurbin/godzilla-sim-issue-tracker#452). BotMatchSetup owns the
## seeding; GameSession tells it when the board leaves.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const LOCAL := TableView.SeatKind.LOCAL
const REMOTE := TableView.SeatKind.REMOTE
const BOT := TableView.SeatKind.BOT
const NET_FIELDS: Array[String] = ["mode", "local_table", "bot_config",
		"bot_difficulty", "bot_seed"]

var _net: Dictionary = {}
var _seat: int
var _seed_text: String
var _selections: Array


func before_test() -> void:
	for field in NET_FIELDS:
		_net[field] = NetworkManager.get(field)
	_seat = NetworkManager.local_player_id
	_seed_text = GameSettings.bot_seed_text
	_selections = DecklistManager._player_decks.duplicate()
	GameSettings.bot_seed_text = "1234"
	NetworkManager.mode = NetworkManager.Mode.SOLO


func after_test() -> void:
	for field in NET_FIELDS:
		NetworkManager.set(field, _net[field])
	NetworkManager.local_player_id = _seat
	GameSettings.bot_seed_text = _seed_text
	DecklistManager._player_decks = _selections


## A board's session hosting a match at a table filled as `kinds`.
func _open(kinds: Array, save: Dictionary = {}) -> SessionTree:
	var tree := SessionTree.new(self)
	var fills: Array[TableView.Fill] = []
	for k: TableView.SeatKind in kinds:
		fills.append(TableView.Fill.new(k))
	tree.session.table.bind(fills, 0)
	tree.session.host_match(LocalSeats.new(), func(_s: int) -> bool: return false)
	tree.session.match_host.prepare(SessionConfig.new(), save)
	return tree


## What the RNG gives next.
func _draws() -> Array[int]:
	return [randi(), randi(), randi()]


## `path` twice from the same seeds; it returns what it drew.
func _assert_differs(path: Callable) -> void:
	seed(9)
	var first: Array[int] = path.call()
	seed(9)
	var second: Array[int] = path.call()
	assert_array(second).is_not_equal(first)


func _hosted_match_draws() -> Array[int]:
	var hosted := _open([LOCAL, REMOTE])
	var drawn := _draws()
	hosted.board.free()
	return drawn


# --- Every way out of a seeded match ---

func test_a_match_after_a_lobbys_seeded_bot_game_draws_afresh() -> void:
	_assert_differs(func() -> Array[int]:
		NetworkManager.enter_lobby_bot_game()
		var bot := _open([LOCAL, BOT])
		bot.board.free()
		NetworkManager.exit_lobby_bot_game()
		return _hosted_match_draws())


func test_a_match_hosted_after_a_seeded_solo_v_bot_draws_afresh() -> void:
	_assert_differs(func() -> Array[int]:
		BotMatchSetup.apply_saved_settings()
		_open([LOCAL, BOT]).board.free()
		return _hosted_match_draws())


## A room code or a deck picked in a menu is drawn before any next match.
func test_the_menus_draw_afresh_once_the_board_is_gone() -> void:
	_assert_differs(func() -> Array[int]:
		BotMatchSetup.apply_saved_settings()
		_open([LOCAL, BOT]).board.free()
		return _draws())


func test_a_match_after_a_loaded_seeded_save_draws_afresh() -> void:
	_assert_differs(func() -> Array[int]:
		_open([LOCAL, LOCAL], {"game_seed": 77}).board.free()
		return _hosted_match_draws())


func test_a_rematch_of_a_loaded_hotseat_save_draws_afresh() -> void:
	_assert_differs(func() -> Array[int]:
		var tree := _open([LOCAL, LOCAL], {"game_seed": 77})
		tree.session.match_host.prepare_restart(SessionConfig.new())
		var drawn := _draws()
		tree.board.free()
		return drawn)


## A new board that opens before the old one is gone: its seed stays, and it
## is still let go of when it leaves.
func test_an_old_board_leaving_late_keeps_the_new_ones_seed() -> void:
	seed(77)
	_open([LOCAL, LOCAL], {"game_seed": 77}).board.free()
	var alone := _open([LOCAL, LOCAL], {"game_seed": 77})
	var expected := _draws()
	alone.board.free()

	NetworkManager.bot_seed = 5
	var old := _open([LOCAL, BOT])
	var fresh := _open([LOCAL, LOCAL], {"game_seed": 77})
	old.board.free()

	assert_array(_draws()).is_equal(expected)
	fresh.board.free()


# --- What stays the same ---

func test_a_set_seed_gives_the_same_bot_match_and_rematch() -> void:
	var drawn: Array = []
	for i in range(2):
		BotMatchSetup.apply_saved_settings()
		var tree := _open([LOCAL, BOT])
		drawn.append(_draws())
		tree.session.match_host.prepare_restart(SessionConfig.new())
		drawn.append(_draws())
		tree.board.free()
	for draws: Array in drawn:
		assert_array(draws).is_equal(drawn[0])


## A scenario's, a pilot's: seeded before the board opens, with no seeded
## match before it; its rematch and the scene after it go on from there.
func test_a_seed_set_before_a_match_without_a_bot_stays() -> void:
	var drawn: Array = []
	for i in range(2):
		seed(42)
		var tree := _open([LOCAL, LOCAL])
		tree.session.match_host.prepare_restart(SessionConfig.new())
		drawn.append(_draws())
		tree.board.free()
		drawn.append(_draws())
	assert_array(drawn[2]).is_equal(drawn[0])
	assert_array(drawn[3]).is_equal(drawn[1])


## The same with a bot and no seed for it: its seed, and a rematch's, are
## drawn from the runner's.
func test_a_seed_set_before_a_bot_match_decides_its_drawn_seeds() -> void:
	var drawn: Array[int] = []
	for i in range(2):
		seed(42)
		NetworkManager.bot_seed = -1
		var tree := _open([LOCAL, BOT])
		drawn.append(NetworkManager.bot_seed)
		tree.session.match_host.prepare_restart(SessionConfig.new())
		drawn.append(NetworkManager.bot_seed)
		tree.board.free()
	assert_int(drawn[2]).is_equal(drawn[0])
	assert_int(drawn[3]).is_equal(drawn[1])

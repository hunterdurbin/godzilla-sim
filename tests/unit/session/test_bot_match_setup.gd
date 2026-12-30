extends GdUnitTestSuite

## BotMatchSetup (scripts/session/bot_match_setup.gd): a bot game's RNG seed
## and its rematch deck re-pick, before MatchHost builds the match (ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275). The seed lives on
## NetworkManager.bot_seed and the re-pick reads GameSettings' random-deck
## switches; each test restores what it changes. The deck pool and the
## selection are recorded fakes.

const States := preload("res://tests/fixtures/states.gd")

const LOCAL := TableView.SeatKind.LOCAL
const BOT := TableView.SeatKind.BOT

var _bot_seed_before: int = -1
var _random_deck_before: bool = false
var _on_rematch_before: bool = true
## The (seat, deck) selections the setup made.
var _selected: Array = []
## The deck names the fake pool hands out, in order ("" = nothing eligible).
var _pool: Array[String] = []
var _setup: BotMatchSetup


func before_test() -> void:
	_bot_seed_before = NetworkManager.bot_seed
	_random_deck_before = GameSettings.bot_random_deck_enabled
	_on_rematch_before = GameSettings.bot_random_deck_on_rematch
	_selected = []
	_pool = []
	_setup = BotMatchSetup.new(_pick, _select)


func after_test() -> void:
	_setup.release_rng()
	NetworkManager.bot_seed = _bot_seed_before
	GameSettings.bot_random_deck_enabled = _random_deck_before
	GameSettings.bot_random_deck_on_rematch = _on_rematch_before


func _pick() -> String:
	if _pool.is_empty():
		return ""
	var picked: String = _pool.pop_front()
	return picked


func _select(seat: int, deck_name: String) -> bool:
	_selected.append([seat, deck_name])
	return true


## A table of `kinds`, watched from seat 0.
func _table(kinds: Array) -> TableView:
	var fills: Array[TableView.Fill] = []
	for k: TableView.SeatKind in kinds:
		fills.append(TableView.Fill.new(k))
	return TableView.for_fills(States.make_table(kinds.size()), fills, 0)


# --- Seed ---

func test_a_bot_table_draws_a_seed_when_none_is_set() -> void:
	NetworkManager.bot_seed = -1

	var drawn := _setup.seed_match(_table([LOCAL, BOT]), -1, false)

	assert_int(drawn).is_greater_equal(0)
	assert_int(NetworkManager.bot_seed).is_equal(drawn)


## The RNG is seeded with the bot seed: what the match draws next follows it.
func test_the_bot_seed_seeds_the_rng() -> void:
	NetworkManager.bot_seed = 99
	seed(99)
	var expected := randi()
	randomize()

	_setup.seed_match(_table([LOCAL, BOT]), -1, false)

	assert_int(randi()).is_equal(expected)


## A seed the player set keeps every rematch reproducible; a drawn seed is
## drawn afresh for each.
func test_a_set_seed_is_kept_on_rematch_and_a_drawn_one_redrawn() -> void:
	var table := _table([LOCAL, BOT])
	NetworkManager.bot_seed = 1234
	assert_int(_setup.seed_match(table, -1, false)).is_equal(1234)
	assert_int(_setup.seed_match(table, -1, true)).is_equal(1234)

	NetworkManager.bot_seed = -1
	var auto := BotMatchSetup.new(_pick, _select)
	var first := auto.seed_match(table, -1, false)
	var second := auto.seed_match(table, -1, true)
	assert_int(second).is_not_equal(first)
	assert_int(NetworkManager.bot_seed).is_equal(second)


## A saved game's seed seeds the RNG; at a bot table it is the bot's seed,
## kept on rematch like a seed the player set.
func test_a_saved_bot_games_seed_is_the_bot_seed() -> void:
	var table := _table([LOCAL, BOT])
	NetworkManager.bot_seed = -1

	assert_int(_setup.seed_match(table, 4321, false)).is_equal(4321)
	assert_int(NetworkManager.bot_seed).is_equal(4321)
	assert_int(_setup.seed_match(table, -1, true)).is_equal(4321)


## Without a bot a save's seed still seeds the RNG, but nothing is announced.
func test_no_bot_seeds_only_from_a_save() -> void:
	var table := _table([LOCAL, LOCAL])
	NetworkManager.bot_seed = -1
	seed(77)
	var expected := randi()
	randomize()

	assert_int(_setup.seed_match(table, 77, false)).is_equal(-1)
	assert_int(randi()).is_equal(expected)

	assert_int(_setup.seed_match(table, -1, false)).is_equal(-1)
	assert_int(NetworkManager.bot_seed).is_equal(77)


# --- Rematch deck re-pick ---

## The Head-to-head bot seat gets a fresh pick.
func test_the_bot_seat_is_re_picked() -> void:
	GameSettings.bot_random_deck_enabled = true
	GameSettings.bot_random_deck_on_rematch = true
	_pool = ["A", "B"] as Array[String]

	_setup.repick_decks(_table([LOCAL, BOT]))

	assert_array(_selected).is_equal([[1, "A"]])


## An All Together table's bots keep their hand-picked decks on a rematch
## (hunterdurbin/godzilla-sim-issue-tracker#234).
func test_all_together_bots_keep_their_decks() -> void:
	GameSettings.bot_random_deck_enabled = true
	GameSettings.bot_random_deck_on_rematch = true
	_pool = ["A", "B", "C"] as Array[String]

	_setup.repick_decks(_table([LOCAL, BOT, BOT, BOT]))

	assert_array(_selected).is_empty()


func test_no_re_pick_unless_the_random_deck_re_picks_on_rematch() -> void:
	_pool = ["A", "B", "C", "D"] as Array[String]
	var table := _table([LOCAL, BOT])

	GameSettings.bot_random_deck_enabled = false
	GameSettings.bot_random_deck_on_rematch = true
	_setup.repick_decks(table)
	GameSettings.bot_random_deck_enabled = true
	GameSettings.bot_random_deck_on_rematch = false
	_setup.repick_decks(table)

	assert_array(_selected).is_empty()


func test_an_empty_pick_keeps_the_deck() -> void:
	GameSettings.bot_random_deck_enabled = true
	GameSettings.bot_random_deck_on_rematch = true

	_setup.repick_decks(_table([LOCAL, BOT]))

	assert_array(_selected).is_empty()


## Seeded first, a set seed draws the same decks every rematch.
func test_a_set_seed_re_picks_the_same_decks() -> void:
	GameSettings.bot_random_deck_enabled = true
	GameSettings.bot_random_deck_on_rematch = true
	var table := _table([LOCAL, BOT])
	var by_rng := BotMatchSetup.new(func() -> String: return "deck_%d" % (randi() % 1000), _select)
	NetworkManager.bot_seed = 555

	for rematch: bool in [false, true]:
		by_rng.seed_match(table, -1, rematch)
		by_rng.repick_decks(table)

	assert_int(_selected.size()).is_equal(2)
	assert_array(_selected[1]).is_equal(_selected[0])

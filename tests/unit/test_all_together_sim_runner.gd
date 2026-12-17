extends GdUnitTestSuite

## The All Together sim runner's argument parsing, deck cycling and win-type
## mapping (hunterdurbin/godzilla-sim-issue-tracker#218).

const RunnerScript := preload("res://tests/sim/all_together_sim_runner.gd")
const COV_DECK := "tests/sim/decks/cov_deck_top.deck"


func _runner(args: PackedStringArray) -> Node:
	var runner: Node = auto_free(RunnerScript.new())
	runner.parse_args(args)
	return runner


func test_defaults_are_four_seats_five_games() -> void:
	var runner := _runner(PackedStringArray(["--table=all-together"]))
	assert_int(runner.seat_count).is_equal(4)
	assert_int(runner.num_games).is_equal(5)
	assert_str(runner.arg_error).is_empty()


func test_seats_and_games_are_read() -> void:
	var runner := _runner(PackedStringArray(["--table=all-together", "--seats=3", "--games=2", "--seed=9"]))
	assert_int(runner.seat_count).is_equal(3)
	assert_int(runner.num_games).is_equal(2)
	assert_int(runner.base_seed).is_equal(9)


func test_a_two_or_five_seat_table_is_refused() -> void:
	assert_str(_runner(PackedStringArray(["--seats=2"])).arg_error).contains("3 or 4")
	assert_str(_runner(PackedStringArray(["--seats=5"])).arg_error).contains("3 or 4")


func test_a_head_to_head_table_is_refused_by_this_runner() -> void:
	assert_str(_runner(PackedStringArray(["--table=head-to-head"])).arg_error).contains("head-to-head")


func test_the_default_decks_cycle_over_the_seats() -> void:
	var runner := _runner(PackedStringArray(["--seats=4"]))
	var specs: Array[String] = []
	for seat in range(4):
		specs.append(runner.spec_for_seat(seat))
	assert_array(specs).is_equal([
		"@tests/sim/decks/esd01_starter.deck", "@tests/sim/decks/esd02_starter.deck",
		"@tests/sim/decks/esd01_starter.deck", "@tests/sim/decks/esd02_starter.deck"])


func test_a_short_decks_list_cycles() -> void:
	var runner := _runner(PackedStringArray(["--seats=4", "--decks=a, b,c"]))
	var specs: Array[String] = []
	for seat in range(4):
		specs.append(runner.spec_for_seat(seat))
	assert_array(specs).is_equal(["a", "b", "c", "a"])


func test_a_seat_deck_overrides_the_cycle() -> void:
	var runner := _runner(PackedStringArray(["--seats=3", "--decks=a,b", "--deck3=z"]))
	assert_str(runner.spec_for_seat(2)).is_equal("z")
	assert_str(runner.spec_for_seat(0)).is_equal("a")


func test_difficulty_defaults_to_hard_and_a_seat_can_change_it() -> void:
	var runner := _runner(PackedStringArray(["--p2=KAIJU"]))
	assert_int(runner.difficulty_for_seat(0)).is_equal(BotConfig.Difficulty.HARD)
	assert_int(runner.difficulty_for_seat(1)).is_equal(BotConfig.Difficulty.KAIJU)


func test_resolve_decks_names_the_first_seat_without_a_file() -> void:
	var runner := _runner(PackedStringArray(["--seats=3", "--decks=@" + COV_DECK + ",@tests/sim/decks/no_such.deck"]))
	assert_str(runner.resolve_decks()).contains("deck2").contains("no_such.deck")


func test_resolve_decks_records_a_file_per_seat() -> void:
	var runner := _runner(PackedStringArray(["--seats=3", "--decks=@" + COV_DECK]))
	assert_str(runner.resolve_decks()).is_empty()
	assert_int(runner.seat_files.size()).is_equal(3)
	for f: String in runner.seat_files:
		assert_bool(FileAccess.file_exists(f)).is_true()


func test_win_types_follow_the_engine_reason() -> void:
	assert_str(RunnerScript.win_type_for(1, "STR_LOG_REASON_INVASION_VICTORY")).is_equal("invasion")
	assert_str(RunnerScript.win_type_for(1, "STR_LOG_REASON_COUNTER_POINT_VICTORY")).is_equal("counter-point")
	# Victory through countering never happens at an All Together table
	# (hunterdurbin/godzilla-sim-issue-tracker#211 row 10).
	assert_str(RunnerScript.win_type_for(1, "STR_LOG_REASON_COUNTER_VICTORY")).is_equal("unknown")
	assert_str(RunnerScript.win_type_for(1, "STR_LOG_REASON_CONCEDED_FMT|player=0")).is_equal("unknown")
	# A card that makes a player win or lose (EBP03-013, EBP04-089).
	assert_str(RunnerScript.win_type_for(2, "STR_LOG_REASON_NO_STRATEGIES")).is_equal("card")
	assert_str(RunnerScript.win_type_for(3, "STR_LOG_REASON_INHERITED_LIFE")).is_equal("card")
	# No winner: an All Together concession abandons the match
	# (hunterdurbin/godzilla-sim-issue-tracker#211 row 18).
	assert_str(RunnerScript.win_type_for(TurnManager.NO_WINNER, "STR_LOG_REASON_CONCEDED_FMT|player=0")).is_equal("abandoned")

extends GdUnitTestSuite

## Lesson 13, Keyword: Evolution
## (hunterdurbin/godzilla-sim-issue-tracker#173; script
## docs/tutorial/13-evolution.md), the shipped lesson file
## assets/tutorial/lessons/13_evolution.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1 explain (Mothra(larva)(1992) enlarged in zone 1; its 【Evolution】
##   already asks whether to search the deck), 2 action: Search, then the
##   deck search pick, Mothra(imago)(1992) (ESD02-010), 3 explain (imago on top: 5000 counter
##   power), 4 explain (its 【Enter】 drew 1), 5 the goal. No scripted
##   opponent moves.
## The preset board starts at the beginning of P1's main phase (MAIN,
## sub-phase 0): Evolution fires as the lesson loads. The search shuffles
## the deck (12.6.2) with the RNG the snapshot's game_seed seeds, so the
## card the 【Enter】 draws is the same every run.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/13_evolution.json"
const HUMAN := Lesson.HUMAN_SEAT
const LARVA := "ESD02-007"
const IMAGO := "ESD02-010"
## The card Mothra(imago)'s 【Enter】 draws after the seeded shuffle: The
## Legend of Infant Island.
const DRAWN := "ESD02-014"

var _play: LessonPlay
## Every deck search put to the player: [player id, offered base ids, may skip].
var _searches: Array[Array] = []
## Every choice put to the player: [player id, prompt, options].
var _choices: Array[Array] = []


func before_test() -> void:
	_searches.clear()
	_choices.clear()


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## The board's listeners (connected before the game resumes: the question
## opens as the lesson loads).
func _listen(input: LessonPlayerInput) -> void:
	input.choice_requested.connect(func(pid: int, options: Array[String], prompt: String) -> void:
		_choices.append([pid, prompt, options]))
	input.deck_search_requested.connect(_on_deck_search)


func _on_deck_search(pid: int, matching: Array[Dictionary], _all: Array[Dictionary], _prompt: String,
		allow_skip: bool) -> void:
	var offered: Array[String] = []
	for card in matching:
		offered.append(CardUtils.base_id(card))
	_searches.append([pid, offered, allow_skip])


func _start() -> LessonPlay:
	return LessonPlay.new(LESSON, _listen)


## Answer the open question with Search (SignalPlayerInput.resolve_choice).
func _search() -> void:
	_play.runner.input.resolve_choice(HUMAN, 0)
	await _play.frames()


## Answer the open deck search with the deck card `card_id`, as the board
## does (SignalPlayerInput.resolve_deck_search).
func _pick(card_id: String) -> void:
	var found: Dictionary = {}
	for card in _play.you().main_deck:
		if CardUtils.base_id(card) == card_id:
			found = card
			break
	assert_dict(found).is_not_empty()
	_play.runner.input.resolve_deck_search(HUMAN, found)
	await _play.frames()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "action", "explain", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(5)


func test_the_preset_board_is_the_scripts() -> void:
	_play = _start()
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(7)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# Still the beginning of the main phase (7.3.1): Evolution is resolving.
	assert_int(gs.current_sub_phase).is_equal(0)
	assert_str(CardUtils.base_id(you.current_monster)).is_equal("ESD02-001")
	assert_int(you.monster_zone).is_equal(4)
	assert_int(you.rage).is_equal(0)
	assert_int(you.monster_deck.size()).is_equal(3)
	assert_int(you.hand.size()).is_equal(6)
	assert_int(you.main_deck.size()).is_equal(43)
	assert_int(you.discard_pile.size()).is_equal(0)
	assert_str(CardUtils.base_id(you.get_zone_top_card(0))).is_equal(LARVA)
	assert_int(you.get_total_counter_power()).is_equal(1000)
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD01-001")
	assert_int(opponent.monster_zone).is_equal(6)
	assert_int(opponent.hand.size()).is_equal(5)
	assert_int(opponent.main_deck.size()).is_equal(44)
	assert_int(opponent.discard_pile.size()).is_equal(1)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = _start()
	var you := _play.you()

	# Step 1: the Evolution asked as the lesson loaded, before any search.
	_play.expect_explain(1)
	assert_array(_choices).is_equal([[HUMAN, 'STR_EFF_ASK_EVOLVE_FMT[{"card":"ESD02-007"}]',
			["STR_EFF_BTN_SEARCH", "STR_EFF_BTN_DONT_EVOLVE"]]])
	assert_array(_searches).is_empty()
	assert_array(_play.runner.input.pending_kinds()).contains(["choice"])
	assert_bool(_play.runner.next()).is_true()

	# Step 2: Search and then Mothra(imago) are the answers allowed: not
	# "Don't evolve", not larva, not a skip, no main-phase action.
	_play.expect_action_step(2, [], [{"choice": "choose_option", "value": 0},
			{"choice": "search_cards", "card": IMAGO}])
	await _search()
	assert_int(_play.step()).is_equal(2)
	# Offered: any 《Mothra》 battle card of rank 5 or lower (Q121, Q177),
	# the 3 larva and 4 imago left in the deck.
	assert_int(_searches.size()).is_equal(1)
	assert_int(_searches[0][0]).is_equal(HUMAN)
	var offered: Array = _searches[0][1].duplicate()
	offered.sort()
	assert_array(offered).is_equal([LARVA, LARVA, LARVA, IMAGO, IMAGO, IMAGO, IMAGO])
	assert_bool(_searches[0][2]).is_true()
	await _pick(IMAGO)

	# Step 3: imago on top of larva in zone 1; only the top card counts
	# (3.2.3.1, Q54): 5000, not 6000. The deck was shuffled after the search.
	assert_int(_play.step()).is_equal(3)
	assert_int(you.zones[0].size()).is_equal(2)
	assert_str(CardUtils.base_id(you.get_zone_top_card(0))).is_equal(IMAGO)
	assert_str(CardUtils.base_id(you.zones[0][1])).is_equal(LARVA)
	assert_int(you.get_total_counter_power()).is_equal(5000)
	assert_int(_play.state().current_sub_phase).is_equal(1)
	assert_array(_play.allowed_main_actions()).is_empty()
	assert_array(_play.allowed_answers()).is_empty()

	# Step 4: its 【Enter】 drew 1 (played through Evolution, 12.2.2): the
	# same card every run (the seeded shuffle).
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(4)
	assert_int(you.hand.size()).is_equal(7)
	assert_int(you.main_deck.size()).is_equal(41)
	assert_str(CardUtils.base_id(you.hand[you.hand.size() - 1])).is_equal(DRAWN)

	# Step 5: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(5)


func test_restart_draws_the_same_card() -> void:
	_play = _start()
	var draws: Array[String] = []
	for run in range(2):
		_play.next_to(2)
		await _search()
		await _pick(IMAGO)
		var you := _play.you()
		draws.append(CardUtils.base_id(you.hand[you.hand.size() - 1]))
		if run == 0:
			assert_bool(_play.runner.restart()).is_true()
			await _play.frames()
	assert_array(draws).is_equal([DRAWN, DRAWN])


func test_every_other_answer_is_refused() -> void:
	_play = _start()
	_play.next_to(2)
	# The board's lesson policy refuses "Don't evolve", a skip and any other
	# card (evolving into another larva is legal, Q177, but not this step's).
	var policy := LessonPolicy.new(_play.runner)
	var choice := BoardIntent.answer(HUMAN, &"choice", &"choice_button")
	choice.value = 1
	assert_bool(policy.allows(choice)).is_false()
	choice.value = 0
	assert_bool(policy.allows(choice)).is_true()
	await _search()
	var pick := BoardIntent.answer(HUMAN, &"deck_search", &"skip_button")
	pick.value = {}
	assert_bool(policy.allows(pick)).is_false()
	for card in _play.you().main_deck:
		pick.value = card
		assert_bool(policy.allows(pick)).override_failure_message(str(card["id"])) \
				.is_equal(CardUtils.base_id(card) == IMAGO)
	assert_int(_play.step()).is_equal(2)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = _start()
	await _play.check_back_stops_at(2, func() -> void:
		await _search()
		await _pick(IMAGO))

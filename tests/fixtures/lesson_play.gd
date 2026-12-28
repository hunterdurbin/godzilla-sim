extends RefCounted

## A shipped lesson played headless through LessonRunner, for the lesson
## suites in tests/unit/tutorial/ (one per lesson; docs/tutorial/README.md
## § Building a lesson file). The suite states what is specific to its
## lesson; this module owns what every lesson test checks the same way:
##   - the file reads clean (check_file)
##   - a step allows exactly its game action and answers, probed
##     exhaustively (allowed_main_actions, allowed_answers; checked whole by
##     explain_through / expect_explain and expect_action_step)
##   - the goal completes, with no divergence from the script (expect_goal)
##   - Back returns through explain steps, never past the action step just
##     passed (row 19; check_back_stops_at)
## and the moves and reads several lessons share: play_monster, invade,
## answer_zone_pick_with, answer_search_with, record_counters, base_ids,
## counter_numbers.
##
## Always exit() it (after_test below): it ends the runner and tears down
## its match. Its signal handlers are bound methods, not lambdas capturing
## it, so a LessonPlay dropped without exit() is not kept alive by its
## runner, but the runner's match would still not be torn down.
##
##   const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
##   var _play: LessonPlay
##   func after_test() -> void:
##       if _play:
##           _play.exit()
##       _play = null
##   func test_...() -> void:
##       _play = LessonPlay.new(LESSON)
##       _play.explain_through(1, 4)
##       _play.expect_action_step(5, [[CardEnums.ActionType.PASS, "", {}]])
##       await _play.act(CardEnums.ActionType.PASS)
##
## Steps are 1-based, as the lesson files and scripts number them.

const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const STRINGS_EN := "res://translations/strings.en.translation"

const _Int := preload("res://addons/gdUnit4/src/asserts/GdUnitIntAssertImpl.gd")
const _Bool := preload("res://addons/gdUnit4/src/asserts/GdUnitBoolAssertImpl.gd")
const _Str := preload("res://addons/gdUnit4/src/asserts/GdUnitStringAssertImpl.gd")
const _Arr := preload("res://addons/gdUnit4/src/asserts/GdUnitArrayAssertImpl.gd")
const _Dict := preload("res://addons/gdUnit4/src/asserts/GdUnitDictionaryAssertImpl.gd")

var runner: LessonRunner
## The step (1-based) current each time `completed` fired.
var completions: Array[int] = []
## Every `script_diverged` reason.
var diverged: Array[String] = []


## The lesson file at `path` reads as its script: no errors, these step
## kinds in order, `script_moves` scripted opponent moves, seed 1, every
## step's text a translation key with an English string (row 15) and every
## enlarged card's callouts known. Returns the lesson for further checks.
static func check_file(path: String, kinds: Array[String], script_moves: int = 0) -> Lesson:
	var lesson := Lesson.load_file(path)
	_Arr.new(lesson.errors).is_empty()
	_Int.new(lesson.script_entries.size()).is_equal(script_moves)
	_Int.new(lesson.game_seed).is_equal(1)
	var english: Translation = load(STRINGS_EN)
	var read_kinds: Array[String] = []
	for lesson_step in lesson.steps:
		read_kinds.append(lesson_step.kind)
		_Str.new(str(english.get_message(lesson_step.text))) \
				.override_failure_message("%s has no English string" % lesson_step.text).is_not_empty()
		if not lesson_step.card.is_empty():
			var card_type: int = CardData.get_card_by_id(str(lesson_step.card["card"]))["card_type"]
			for callout: String in lesson_step.card["callouts"]:
				_Dict.new(CardAnatomy.callout(card_type, callout)).is_not_empty()
	_Arr.new(read_kinds).is_equal(kinds)
	return lesson


## Load the lesson at `path` and start it on its preset board (step 1).
## `on_built(input: LessonPlayerInput)`, when given, runs on the built match
## before the game resumes: a lesson whose preset board opens a prompt at
## once (Lesson 13's Evolution search) connects the board's listener there
## (with none, SignalPlayerInput answers the prompt itself, its default).
func _init(path: String, on_built: Callable = Callable()) -> void:
	var lesson := Lesson.load_file(path)
	_Arr.new(lesson.errors).is_empty()
	runner = LessonRunner.new(lesson)
	if on_built.is_valid():
		runner.match_builder = func(lesson_to_build: Lesson) -> TurnManager:
			var tm := LessonRunner.build_local_match(lesson_to_build)
			on_built.call(tm.player_input)
			return tm
	# Before start(): a one-step lesson completes inside it.
	runner.completed.connect(_on_completed)
	runner.script_diverged.connect(_on_script_diverged)
	_Bool.new(runner.start()).is_true()


## End the lesson and tear its match down (call it in after_test).
func exit() -> void:
	if runner:
		runner.completed.disconnect(_on_completed)
		runner.script_diverged.disconnect(_on_script_diverged)
		runner.exit()
	runner = null


func _on_completed() -> void:
	completions.append(step())


func _on_script_diverged(reason: String) -> void:
	diverged.append(reason)


# --- The board ---

## The current step, 1-based.
func step() -> int:
	return runner.current_index() + 1


func state() -> GameState:
	return runner.turn_manager.game_state


func you() -> PlayerState:
	return state().players[HUMAN]


func opponent() -> PlayerState:
	return state().players[SCRIPTED]


## The engine moment the lesson holds ({} when none), as
## {"moment": LessonPlayerInput.<MOMENT>, "seat": seat}.
func held() -> Dictionary:
	return runner.input.held_moment()


func frames(count: int = 3) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for i in range(count):
		await tree.process_frame


## The base ids of `cards`, in order.
static func base_ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for card: Dictionary in cards:
		out.append(CardUtils.base_id(card))
	return out


## The counter phase's numbers for the board as it stands
## (RulesEngine.compute_counter_numbers: total_cp, threat, ...).
func counter_numbers() -> Dictionary:
	return runner.turn_manager.rules_engine.compute_counter_numbers(state())


# --- Driving ---

## Next until step `n` is current (or Next is refused).
func next_to(n: int) -> void:
	while step() < n:
		if not runner.next():
			break


## Submit the human's main-phase game action as the board does: `card_id`
## (a base id) names the hand card, its hand_index added to `params`. A
## card not in the hand fails the test and submits nothing (indexing an
## empty lookup would abort the whole gdUnit run).
func act(action_type: int, card_id: String = "", params: Dictionary = {}) -> void:
	var full := params.duplicate()
	if not card_id.is_empty():
		var indices := runner.input.hand_indices_by_id(HUMAN, [card_id])
		_Arr.new(indices).override_failure_message("%s is not in the human's hand" % card_id) \
				.is_not_empty()
		if indices.is_empty():
			return
		full["hand_index"] = indices[0]
	await runner.turn_manager.submit_action(action_type, full)


## Play the hand monster `card_id` on top of the invading monster (a
## monster play names no zone) and let its effects resolve.
func play_monster(card_id: String) -> void:
	await act(CardEnums.ActionType.PLAY_MONSTER, card_id)
	await frames()


## Invade one zone, discarding the hand card `card_id`, and let it resolve.
func invade(card_id: String) -> void:
	await act(CardEnums.ActionType.INVADE, card_id)
	await frames()


## Answer each zone pick the engine opens with `zone_index` (the board's
## click on that zone), appending [asking seat, target seat, valid zones]
## to `picks` for each. A bound method, not a lambda capturing this
## LessonPlay (see the header).
func answer_zone_pick_with(zone_index: int, picks: Array[Array] = []) -> void:
	runner.input.zone_target_requested.connect(_on_zone_pick.bind(zone_index, picks))


func _on_zone_pick(pid: int, target: int, zones: Array[int], _prompt: String, _skip: bool,
		_max_rank: int, zone_index: int, picks: Array[Array]) -> void:
	if pid != HUMAN:
		return # the scripted seat answers from its own script
	picks.append([pid, target, zones.duplicate()])
	runner.input.resolve_zone_target.call_deferred(pid, zone_index)


## Answer each card search the engine puts to the human with the offered
## card `card_id` (a base id; the board's click on it in the deck search
## gallery), appending the offered base ids to `searches` for each. A
## bound method, like answer_zone_pick_with. A search that does not offer
## `card_id` is an error, answered with no card so the engine moves on.
func answer_search_with(card_id: String, searches: Array[Array] = []) -> void:
	runner.input.deck_search_requested.connect(_on_search.bind(card_id, searches))


func _on_search(pid: int, matching: Array[Dictionary], _all: Array[Dictionary], _prompt: String,
		_skip: bool, _decline: PlayerInput.SearchDecline, card_id: String, searches: Array[Array]) -> void:
	if pid != HUMAN:
		return # the scripted seat answers from its own script
	searches.append(base_ids(matching))
	for card in matching:
		if CardUtils.base_id(card) == card_id:
			runner.input.resolve_deck_search.call_deferred(pid, card)
			return
	push_error("answer_search_with: %s not offered (offered %s)" % [card_id, base_ids(matching)])
	runner.input.resolve_deck_search.call_deferred(pid, {})


## Append the countering seat to `countered` each time a counter succeeds
## (GameEvents.counter_succeeded). A bound method, like
## answer_zone_pick_with.
func record_counters(countered: Array[int]) -> void:
	runner.turn_manager.events.counter_succeeded.connect(_on_counter_succeeded.bind(countered))


func _on_counter_succeeded(pid: int, _cp: int, _threat: int, _rage_threat: int, _effect_threat: int,
		countered: Array[int]) -> void:
	countered.append(pid)


# --- Probes: what the current step allows ---

## Every main-phase game action the board could ask for that the current
## step allows, as [action_type, card base id, params]: each card-playing
## ActionType with each of the human's hand cards (and none), each zone and
## strategy zone (and none); PASS (End Main) as the board sends it.
func allowed_main_actions() -> Array[Array]:
	var out: Array[Array] = []
	for probe in _every_main_action():
		if runner.allows_main_action(probe[0], probe[1], probe[2]):
			out.append(probe)
	return out


## Every engine-choice answer the board could send that the current step
## allows, in script-entry shape: a zone pick (select_zone 0-8), a strategy
## zone pick (select_strategy 0-2), and a hand card pick, hand discard,
## rank-up pick and deck search pick (each with skip; the search also
## "don't evolve") naming any of the human's cards.
func allowed_answers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _every_answer():
		if runner.allows_answer(entry):
			out.append(entry)
	return out


func _every_main_action() -> Array[Array]:
	var cards: Array[String] = [""]
	for card in you().hand:
		var id := CardUtils.base_id(card)
		if id not in cards:
			cards.append(id)
	var param_sets: Array[Dictionary] = [{}]
	for z in range(8):
		param_sets.append({"zone_index": z})
	for s in range(3):
		param_sets.append({"strategy_index": s})
	var out: Array[Array] = []
	for action_type: int in CardEnums.ActionType.values():
		if action_type == CardEnums.ActionType.PASS:
			# End Main names no card and no zone.
			out.append([action_type, "", {}])
			continue
		for card_id in cards:
			for params in param_sets:
				out.append([action_type, card_id, params])
	return out


func _every_answer() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for z in range(9):
		out.append({"choice": "select_zone", "value": z})
	for s in range(3):
		out.append({"choice": "select_strategy", "value": s})
	out.append({"choice": "select_hand_card", "skip": true})
	out.append({"choice": "choose_rankup", "skip": true})
	out.append({"choice": "search_cards", "skip": true})
	out.append({"choice": "search_cards", "decline": true})
	for id in _human_card_ids():
		out.append({"choice": "select_hand_card", "card": id})
		out.append({"choice": "choose_hand_discards", "cards": [id]})
		out.append({"choice": "choose_rankup", "card": id})
		out.append({"choice": "search_cards", "card": id})
	return out


## The base id of every card the human owns, wherever it is.
func _human_card_ids() -> Array[String]:
	var p := you()
	var piles: Array = [p.hand, p.main_deck, p.discard_pile, p.monster_deck, p.monster_stack,
		[p.current_monster], p.strategy_zones]
	for zone: Array in p.zones:
		piles.append(zone)
	var ids: Array[String] = []
	for pile: Array in piles:
		for card: Dictionary in pile:
			if card.is_empty():
				continue
			var id := CardUtils.base_id(card)
			if id not in ids:
				ids.append(id)
	return ids


# --- Step checks ---

## Steps `first` through `last` are explain steps: each allows no game
## action and no answer, and Next passes it.
func explain_through(first: int, last: int) -> void:
	for n in range(first, last + 1):
		expect_explain(n)
		_Bool.new(runner.next()).is_true()


## Step `n` is current and reads as an explain step: Next is available, no
## game action or answer is.
func expect_explain(n: int) -> void:
	_Int.new(step()).is_equal(n)
	_Bool.new(runner.can_next()).is_true()
	_Arr.new(allowed_main_actions()).is_equal([])
	_Arr.new(allowed_answers()).is_equal([])


## Step `n` is current and is an action step allowing exactly
## `main_actions` (allowed_main_actions shape) and `answers`
## (allowed_answers shape); Next is not available.
func expect_action_step(n: int, main_actions: Array, answers: Array = []) -> void:
	_Int.new(step()).is_equal(n)
	_Bool.new(runner.can_next()).is_false()
	_Arr.new(allowed_main_actions()).is_equal(main_actions)
	_Arr.new(allowed_answers()).is_equal(answers)


## Step `n`, the goal, is current and complete: `completed` fired once, on
## it; nothing more is allowed; the scripted opponent never diverged.
func expect_goal(n: int) -> void:
	_Int.new(step()).is_equal(n)
	_Arr.new(completions).is_equal([n])
	_Bool.new(runner.is_complete()).is_true()
	_Bool.new(runner.can_next()).is_false()
	_Arr.new(allowed_main_actions()).is_equal([])
	_Arr.new(diverged).is_equal([])


## The Back rules around the action step `n` (row 19): Back from it returns
## to the explain step before, which allows nothing; Next comes back; once
## `perform` (the step's game action, awaited) passes it to step n + 1, Back
## stops there.
func check_back_stops_at(n: int, perform: Callable) -> void:
	next_to(n)
	_Int.new(step()).is_equal(n)
	_Bool.new(runner.back()).is_true()
	_Int.new(step()).is_equal(n - 1)
	_Arr.new(allowed_main_actions()).is_equal([])
	next_to(n)
	@warning_ignore("redundant_await")
	await perform.call()
	_Int.new(step()).is_equal(n + 1)
	_Bool.new(runner.can_back()).is_false()

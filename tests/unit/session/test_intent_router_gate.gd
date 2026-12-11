extends GdUnitTestSuite

## The IntentPolicy seam and BoardInputRouter's gate (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#184;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 5, 21). The router
## asks its policy before every intent: a refusal is signalled
## (`intent_refused`) and nothing runs, not even the caller's step cleanup;
## looking (INSPECT, CHROME) is never refused; `allows` probes the policy
## without running or signalling anything, for the board's offer narrowing.


## Refuses every intent of the kinds in `refused`; records what it was asked.
class KindPolicy extends IntentPolicy:
	var refused: Array[int] = []
	var asked: Array[BoardIntent] = []

	func allows(intent: BoardIntent) -> bool:
		asked.append(intent)
		return intent.kind not in refused


class RecordingCommands extends MatchCommands:
	var calls: Array = []

	func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
		calls.append(["submit_action", action, params])

	func resolve_choice(index: int) -> void:
		calls.append(["choice", index])


class FakeSession extends RefCounted:
	var commands := RecordingCommands.new()


## The board fields the router's executor reads, and a log of the calls.
class FakeBoard extends Node:
	var _session := FakeSession.new()
	var trail: Array[String] = []

	func _before_action_sent() -> void:
		trail.append("before_action_sent")

	func refresh_actions() -> void:
		trail.append("refresh_actions")


class RecordingSelection extends SelectionController:
	var staged: Array[BoardIntent] = []

	func _ready() -> void:
		pass # No board scene: nothing to resolve.

	func stage(intent: BoardIntent) -> void:
		staged.append(intent)

	func clear_for_end_main() -> void:
		pass


var _board: FakeBoard
var _router: BoardInputRouter
var _sel: RecordingSelection
var _refused: Array[BoardIntent] = []
var _committed: Array[BoardIntent] = []


func before_test() -> void:
	_board = auto_free(FakeBoard.new())
	_router = BoardInputRouter.new()
	_board.add_child(_router)
	_sel = auto_free(RecordingSelection.new())
	_router._sel = _sel
	_refused.clear()
	_committed.clear()
	_router.intent_refused.connect(func(intent: BoardIntent) -> void: _refused.append(intent))
	_router.intent_committed.connect(func(intent: BoardIntent) -> void: _committed.append(intent))
	add_child(_board)


func after_test() -> void:
	if is_instance_valid(_board) and _board.is_inside_tree():
		remove_child(_board)


func _choice_answer(index: int) -> BoardIntent:
	var intent := BoardIntent.answer(0, &"choice", &"choice_button")
	intent.value = index
	return intent


func _refuse(kinds: Array[int]) -> KindPolicy:
	var policy := KindPolicy.new()
	policy.refused = kinds
	_router.policy = policy
	return policy


# --- IntentPolicy ---

func test_the_default_policy_allows_every_kind() -> void:
	var policy := IntentPolicy.new()
	for kind: int in BoardIntent.Kind.values():
		assert_bool(policy.allows(BoardIntent.new(kind, 0, &"test"))).override_failure_message(
				"default policy refused %s" % BoardIntent.Kind.keys()[kind]).is_true()


# --- The gate ---

func test_under_the_default_policy_an_answer_runs() -> void:
	assert_bool(_router.submit(_choice_answer(2))).is_true()

	assert_array(_board._session.commands.calls).is_equal([["choice", 2]])
	assert_int(_committed.size()).is_equal(1)
	assert_array(_refused).is_empty()


func test_a_refused_commit_is_signalled_and_nothing_runs() -> void:
	_refuse([BoardIntent.Kind.ANSWER])
	var cleanup_ran := [false]
	var intent := _choice_answer(1)

	var ran := _router.submit(intent, func() -> void: cleanup_ran[0] = true)

	assert_bool(ran).is_false()
	assert_array(_refused).contains_exactly([intent])
	assert_array(_committed).is_empty()
	assert_array(_board._session.commands.calls).is_empty()
	assert_bool(cleanup_ran[0]).override_failure_message(
			"a refused intent ran its step cleanup (the prompt would close)").is_false()


func test_a_refused_staging_intent_is_signalled_and_not_staged() -> void:
	_refuse([BoardIntent.Kind.BEGIN_ACTION])
	var intent := BoardIntent.begin_action(0, CardEnums.ActionType.PLAY_BATTLE, &"action_button")

	assert_bool(_router.submit(intent)).is_false()

	assert_array(_refused).contains_exactly([intent])
	assert_array(_sel.staged).is_empty()


func test_an_allowed_intent_runs_its_cleanup_before_the_executor() -> void:
	var order: Array[String] = _board.trail
	var intent := BoardIntent.end_main(0, &"end_main_button")

	_router.submit(intent, func() -> void: order.append("cleanup"))

	assert_array(order).contains_exactly(["cleanup", "before_action_sent"])
	assert_array(_board._session.commands.calls).is_equal(
			[["submit_action", CardEnums.ActionType.PASS, {}]])


func test_looking_is_never_refused() -> void:
	var every_kind: Array[int] = []
	every_kind.assign(BoardIntent.Kind.values())
	var policy := _refuse(every_kind)
	for kind: BoardIntent.Kind in [BoardIntent.Kind.INSPECT, BoardIntent.Kind.CHROME]:
		var intent := BoardIntent.new(kind, 0, &"test")
		assert_bool(_router.allows(intent)).is_true()
		assert_bool(_router.submit(intent)).is_true()
	assert_array(_refused).is_empty()
	assert_array(policy.asked).override_failure_message(
			"the policy was asked about a read-only intent").is_empty()
	assert_array(_sel.staged).is_empty()


func test_a_probe_asks_the_policy_and_runs_and_signals_nothing() -> void:
	var policy := _refuse([BoardIntent.Kind.PLAY])
	var refused_probe := BoardIntent.play(0, CardEnums.ActionType.PLAY_BATTLE, "ESD01-008_0_1", 1, BoardIntent.PROBE)
	var allowed_probe := BoardIntent.begin_action(0, CardEnums.ActionType.PLAY_BATTLE, BoardIntent.PROBE)

	assert_bool(_router.allows(refused_probe)).is_false()
	assert_bool(_router.allows(allowed_probe)).is_true()

	assert_array(policy.asked).contains_exactly([refused_probe, allowed_probe])
	assert_array(_refused).is_empty()
	assert_array(_committed).is_empty()
	assert_array(_sel.staged).is_empty()


func test_the_pad_a_twin_of_a_refused_commit_is_signalled_once() -> void:
	_refuse([BoardIntent.Kind.ANSWER])
	_router.submit(_choice_answer(0))
	var twin := _choice_answer(0)
	twin.source = &"pad"
	_router.submit(twin)

	assert_int(_refused.size()).is_equal(1)


func test_the_pad_a_twin_of_a_refused_staging_intent_is_signalled_once() -> void:
	_refuse([BoardIntent.Kind.CANCEL])
	_router.submit(BoardIntent.cancel(0, &"cancel_key"))
	_router.submit(BoardIntent.cancel(0, &"pad"))

	assert_int(_refused.size()).override_failure_message(
			"one gesture (the pad's doubled A) signalled twice").is_equal(1)


# --- Installing a policy ---

func test_installing_a_policy_refreshes_the_offers() -> void:
	_board.trail.clear()
	_router.policy = KindPolicy.new()

	assert_array(_board.trail).contains_exactly(["refresh_actions"])


func test_a_null_policy_means_allow_all() -> void:
	_refuse([BoardIntent.Kind.ANSWER])
	_router.policy = null

	assert_object(_router.policy).is_not_null()
	assert_bool(_router.submit(_choice_answer(0))).is_true()
	assert_array(_refused).is_empty()

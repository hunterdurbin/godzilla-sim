extends GdUnitTestSuite

## GameSession.reset_match (hunterdurbin/godzilla-sim-issue-tracker#276):
## the session forgets the finished match's facts and emits match_reset once,
## and the session layer's own nodes reset themselves on it — MultiplayerSync
## its delta streams and in-flight prompt, EffectUIRouter its ability banner.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _tree: SessionTree
var _session: GameSession


func before_test() -> void:
	_tree = SessionTree.new(self, true)
	_session = _tree.session


func after_test() -> void:
	_tree.board.free()


func test_reset_match_forgets_the_facts_then_emits_once() -> void:
	_session.first_player_id = 1
	_session.match_clock.turn_started(0, 1000)
	_session.client_match.gradients_applied = true
	var seen: Array[int] = []
	_session.match_reset.connect(func() -> void: seen.append(_session.first_player_id))

	_session.reset_match()

	assert_array(seen).contains_exactly([0]) # the facts are gone before anyone resets
	assert_int(_session.match_clock.game_start_ms).is_equal(0)
	assert_bool(_session.client_match.gradients_applied).is_false()


func test_multiplayer_sync_resets_its_streams() -> void:
	var sync: MultiplayerSync = _session.get_node("MultiplayerSync")
	sync._state_version = 7
	sync._client_state_version = 5
	sync._last_sent_versions = {2: 7}
	sync._client_full_state = {"turn": 3}
	sync.prompts.open(&"confirmation", 0, {&"prompt": "STR_DRAW", &"setting": "auto_draw"})

	_session.reset_match()

	assert_int(sync._state_version).is_equal(0)
	assert_int(sync._client_state_version).is_equal(0)
	assert_dict(sync._last_sent_versions).is_empty()
	assert_dict(sync._client_full_state).is_empty()
	assert_bool(sync.prompts.is_open()).is_false()


func test_router_hides_the_ability_banner() -> void:
	var router := _tree.router
	var hidden: Array[bool] = []
	router.ability_banner_hide = func() -> void: hidden.append(true)
	router.set_remote_banner("EBP01-001", "Ability")

	_session.reset_match()

	assert_dict(router._active_summary()).is_empty()
	assert_array(hidden).has_size(1)

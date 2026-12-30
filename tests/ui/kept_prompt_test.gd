extends Node

## A prompt the host sends again keeps what its player has done with it, on the
## real board in both layouts (hunterdurbin/godzilla-sim-issue-tracker#412).
## The host's messages are given to MultiplayerSync by hand, as they arrive.
##   - every prompt with more than one pick (hand discard, zones target, card
##     select, deck arrange), picked to its count: the link drops and comes
##     back and the prompt is sent again, twice. The picks and the controller
##     cursor stay, and Confirm answers with them, once;
##   - answered and sent again (the answer was lost), it opens with no picks,
##     and so does the next prompt, though it asks for the same;
##   - a prompt minimized by View Board stays minimized;
##   - every prompt with one pick stays as it is and answers once;
##   - a play stage gives way to the actions offered after the return.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> KeptPromptTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const MANY: Array[StringName] = [&"hand_discard", &"zones_target", &"card_select", &"deck_arrange"]
const ONE: Array[StringName] = [&"choice", &"hand_card_selection", &"zone_target", &"strategy_target",
		&"deck_search", &"monster_rankup"]


## Records the answers in place of the engine, which asked nothing.
class Answers extends MatchCommands:
	var given: Array = []

	func resolve_choice(_seat: int, index: int) -> void:
		given.append(index)

	func resolve_deck_search(_seat: int, selected: Dictionary) -> void:
		given.append(selected.get("id", ""))

	func resolve_deck_arrange(_seat: int, keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
		given.append([StateCodec.cards_to_ids(keep), StateCodec.cards_to_ids(discard)])

	func resolve_card_select(_seat: int, selected: Array[Dictionary]) -> void:
		given.append(StateCodec.cards_to_ids(selected))

	func resolve_monster_rankup(_seat: int, index: int) -> void:
		given.append(index)

	func resolve_hand_discard(_seat: int, hand_indices: Array[int]) -> void:
		given.append(hand_indices)

	func resolve_hand_card_selection(_seat: int, hand_index: int) -> void:
		given.append(hand_index)

	func resolve_zone_target(_seat: int, zone_index: int) -> void:
		given.append(zone_index)

	func resolve_zones_target(_seat: int, zone_indices: Array[int]) -> void:
		given.append(zone_indices)

	func resolve_strategy_target(_seat: int, strategy_index: int) -> void:
		given.append(strategy_index)


var _board: GameBoard
var _sync: MultiplayerSync
var _nav: Node
var _seat: int
var _pool: Array = []
var _answers: Answers
var _number: int = 0
var _where: String


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	SettingsOverride.enter_memory_only()
	NetworkManager.mode = NetworkManager.Mode.SOLO
	await _tick(1)
	for mobile: bool in [false, true]:
		GameSettings.use_mobile_layout = mobile
		await _boot()
		assert(_board.mobile.is_mobile_layout == mobile, "fixture: the wrong layout")
		for kind in MANY:
			_where = "%s, mobile=%s" % [kind, mobile]
			await _check_picks_stay(kind)
			await _check_minimized(kind)
		for kind in ONE:
			_where = "%s, mobile=%s" % [kind, mobile]
			await _check_one_pick(kind)
		await _check_play_stage()
		_board.queue_free()
		await _tick(5)
	print("KEPT_PROMPT_TEST_PASS")
	AppQuit.quit(get_tree())


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _boot() -> void:
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(_board)
	await _tick(40)
	_sync = _board.get_node("GameSession/MultiplayerSync")
	_nav = _board.get_node("GamepadBoardNav")
	_seat = _board.session.table.viewer()
	var tm := _board.session.turn_manager
	for i in range(600):
		if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			break
		if _board.awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		await _tick(1)
	assert(tm.flow_state == TurnManager.FlowState.AWAITING_ACTION, "fixture: no action awaited")
	assert(_board.hand_for(_seat).managed_cards.size() >= 4, "fixture: too few cards in hand")
	_pool = StateCodec.cards_to_ids(tm.game_state.players[_seat].main_deck.slice(0, 5))
	_answers = Answers.new()
	_board.session.commands = _answers
	_board.reconnect._build_overlay()
	for pressed: bool in [true, false]:
		var press := InputEventJoypadButton.new()
		press.button_index = JOY_BUTTON_DPAD_DOWN
		press.pressed = pressed
		Input.parse_input_event(press)
		await _tick(3)
	assert(GamepadHelper.is_using_gamepad(), "fixture: no gamepad mode")


## The host's messages for prompt `number`, of `kind`.
func _send(kind: StringName, number: int) -> void:
	var ids := JSON.stringify(_pool)
	_sync._rpc_prompt_number(number)
	match kind:
		&"hand_discard":
			_sync._rpc_hand_discard_requested(2)
		&"zones_target":
			_sync._rpc_zones_target_requested(_seat, "[1,2,3]", 2, false, "STR_GB_SELECT_ZONE")
		&"card_select":
			_sync._rpc_card_select_requested(ids, ids, "STR_GB_SELECT_ZONE", 2, 2)
		&"deck_arrange":
			_sync._rpc_deck_arrange_requested(ids, "STR_GB_SELECT_ZONE")
		&"choice":
			_sync._rpc_choice_requested('["a","b","c"]', "STR_GB_SELECT_ZONE")
		&"hand_card_selection":
			_sync._rpc_hand_card_selection_requested("[0,1,2]", "STR_GB_SELECT_ZONE", true)
		&"zone_target":
			_sync._rpc_zone_target_requested(_seat, "[1,2,3]", "STR_GB_SELECT_ZONE", true)
		&"strategy_target":
			_sync._rpc_strategy_target_requested(_seat, "[0,1]", "STR_GB_SELECT_ZONE")
		&"deck_search":
			_sync._rpc_deck_search_requested(ids, ids, "STR_GB_SELECT_ZONE")
		&"monster_rankup":
			_sync._rpc_monster_rankup_requested(ids, "[0,1]", "STR_GB_SELECT_ZONE")
	await _tick(3)


func _ask_new(kind: StringName) -> void:
	_number += 1
	await _send(kind, _number)


## The overlay of a gallery prompt; null for a board prompt.
func _overlay(kind: StringName) -> Control:
	match kind:
		&"card_select":
			return _board.card_pool_select_overlay
		&"deck_arrange":
			return _board.deck_arrange_overlay
		&"deck_search":
			return _board.deck_search_overlay
		&"monster_rankup":
			return _board.monster_deck_view_overlay
	return null


func _is_shown(kind: StringName) -> bool:
	var overlay := _overlay(kind)
	return overlay.visible if overlay else _board.asks.is_open(kind)


func _picks(kind: StringName) -> Array:
	match kind:
		&"card_select":
			return StateCodec.cards_to_ids(_board.card_pool_select_overlay._selected)
		&"deck_arrange":
			return [StateCodec.cards_to_ids(_board.deck_arrange_overlay._keep),
					StateCodec.cards_to_ids(_board.deck_arrange_overlay._discard)]
	return _board.asks.view.picked


func _pick_two(kind: StringName) -> void:
	for i in range(2):
		match kind:
			&"hand_discard":
				_board.hand_for(_seat).select_card_at(i)
			&"zones_target":
				_board.asks.press(BoardGesture.zone(_seat, i + 1, &"zone_slot"))
			&"card_select":
				var pool := OverlayGridUtil.grid_cards(_board.card_pool_select_overlay._pool_grid)
				(pool[0] as Control).emit_signal(&"card_clicked", pool[0])
			&"deck_arrange":
				_board.deck_arrange_overlay._pad_toggle("keep", 0)
		await _tick(2)


## Where the controller is: the board cursor's element, or an overlay's
## focused control.
func _cursor(kind: StringName) -> Variant:
	return _board.get_viewport().gui_get_focus_owner() if _overlay(kind) else _nav.snapshot().element


func _put_cursor(kind: StringName) -> void:
	match kind:
		&"hand_discard", &"hand_card_selection":
			_nav.place_cursor("hand_2")
		&"zones_target", &"zone_target":
			_nav.place_cursor("ap_confirm") # Confirm / Skip, which the drop must not lock
		&"choice":
			_nav.place_cursor("choice_1")
		&"card_select":
			OverlayGridUtil.focus_index(_board.card_pool_select_overlay._pool_grid, 1, null)
		&"deck_arrange":
			OverlayGridUtil.focus_index(_board.deck_arrange_overlay._keep_cards, 1, null)
	await _tick(2)


func _confirm(kind: StringName) -> void:
	var button := _board.btn_confirm
	if kind == &"card_select":
		button = _board.card_pool_select_confirm
	elif kind == &"deck_arrange":
		button = _board.deck_arrange_confirm
	assert(not button.disabled, "Confirm is disabled: %s" % _where)
	button.pressed.emit()
	await _tick(3)


## The client's link drops and is back; the host sends the state again.
func _drop_and_return() -> void:
	var reconnect := _board.reconnect
	NetworkManager.mode = NetworkManager.Mode.ONLINE_CLIENT
	reconnect.attempting = true # no reconnect loop
	reconnect._on_opponent_disconnected(0)
	assert(reconnect.is_overlay_active(), "fixture: no reconnect overlay")
	await _tick(3)
	reconnect.hide_overlay()
	NetworkManager.mode = NetworkManager.Mode.SOLO
	var state := _board.session.turn_manager.game_state
	_sync.client_board.apply_state(state.current_player_id, state.current_phase, state.current_sub_phase)
	await _tick(3)


func _check_picks_stay(kind: StringName) -> void:
	await _ask_new(kind)
	assert(_is_shown(kind), "not shown: %s" % _where)
	var none := _picks(kind)
	await _pick_two(kind)
	await _put_cursor(kind)
	var picks := _picks(kind)
	var cursor: Variant = _cursor(kind)
	assert(picks != none and cursor, "fixture: no picks or no cursor: %s" % _where)

	await _drop_and_return()
	for i in range(2):
		await _send(kind, _number)
		assert(_picks(kind) == picks, "the picks went from %s to %s: %s" % [picks, _picks(kind), _where])
		assert(_cursor(kind) == cursor, "the cursor went from %s to %s: %s" % [cursor, _cursor(kind), _where])
	_answers.given.clear()
	await _confirm(kind)
	assert(_answers.given.size() == 1 and not _is_shown(kind), "not answered once: %s" % _where)
	var answer: Array = _answers.given[0]

	# The answer was lost with the link.
	await _send(kind, _number)
	assert(_is_shown(kind) and _picks(kind) == none, "sent again after its answer, not opened: %s" % _where)
	await _pick_two(kind)
	assert(_picks(kind) == picks, "fixture: other picks: %s" % _where)

	# Another prompt that asks for the same.
	await _ask_new(kind)
	assert(_is_shown(kind) and _picks(kind) == none, "the next prompt has the last one's picks: %s" % _where)
	await _pick_two(kind)
	await _confirm(kind)
	assert(_answers.given.size() == 2 and _answers.given[1] == answer, "answers: %s: %s" % [_answers.given, _where])


func _check_minimized(kind: StringName) -> void:
	var overlay := _overlay(kind)
	if overlay == null:
		return
	await _ask_new(kind)
	await _pick_two(kind)
	var picks := _picks(kind)
	overlay.call(&"_on_view_board")
	await _tick(2)
	await _send(kind, _number)
	assert(not overlay.visible and _board.look.has_minimized(), "it did not stay minimized: %s" % _where)
	_board.look.restore_minimized()
	await _tick(2)
	assert(overlay.visible and _picks(kind) == picks, "minimized, it lost its picks: %s" % _where)
	await _confirm(kind)


## What stands for the prompt as it was opened: a second opening replaces it.
func _instance(kind: StringName) -> Object:
	match kind:
		&"deck_search":
			return OverlayGridUtil.grid_cards(_board.deck_search_overlay._grid)[0]
		&"monster_rankup":
			return OverlayGridUtil.grid_cards(_board.monster_deck_view_overlay._grid)[0]
	return _board.asks._ask


func _check_one_pick(kind: StringName) -> void:
	await _ask_new(kind)
	assert(_is_shown(kind), "not shown: %s" % _where)
	var opened := _instance(kind)
	await _put_cursor(kind)
	var cursor: Variant = _cursor(kind)
	await _drop_and_return()
	await _send(kind, _number)
	assert(is_instance_valid(opened) and _instance(kind) == opened, "opened again: %s" % _where)
	assert(_cursor(kind) == cursor, "the cursor went from %s to %s: %s" % [cursor, _cursor(kind), _where])

	_answers.given.clear()
	match kind:
		&"choice":
			_board.asks.choose_option(1, &"choice_button")
		&"hand_card_selection", &"zone_target":
			assert(not _board.btn_confirm.disabled, "Skip is disabled: %s" % _where)
			_board.btn_confirm.pressed.emit()
		&"strategy_target":
			_board.asks.press(BoardGesture.strategy(_seat, 1, &"strategy_slot"))
		_:
			opened.emit_signal(&"card_clicked", opened)
	await _tick(3)
	assert(_answers.given.size() == 1 and not _is_shown(kind), "not answered once: %s" % _where)

	await _send(kind, _number)
	assert(_is_shown(kind), "sent again after its answer, not opened: %s" % _where)
	if _overlay(kind):
		opened = _instance(kind)
		opened.emit_signal(&"card_clicked", opened)
	else:
		_board.asks.close()
	await _tick(3)


func _check_play_stage() -> void:
	var tm := _board.session.turn_manager
	var actions: Array[int] = []
	actions.assign(tm.rules_engine.get_valid_actions(tm.game_state))
	_board.offer_remote_actions(actions, {})
	_board.asks.open(EndMainConfirmStage.new(_seat))
	await _drop_and_return()
	_board.offer_remote_actions(actions, {})
	await _tick(2)
	assert(not _board.asks.is_open(), "the play stage stayed open")
	assert(not _board.btn_end_main.disabled, "no actions after the return")

extends GdUnitTestSuite

## Each board module that holds match state returns to its fresh state on
## GameSession.match_reset, bound by itself
## (hunterdurbin/godzilla-sim-issue-tracker#276): the reset is
## `session.reset_match()`, emitted here on a stub GameBoard holding the
## session (SessionTree, with this suite's StubBoard), with the module under
## test as its child. SelectionController and
## TurnTrackerModule need the real board's nodes: GamepadBoardNavTest's
## rematch leg checks them, with every module, on the real GameBoard.

const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const BoardReads := preload("res://tests/fixtures/board_reads.gd")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")


## The board fields the modules' reset handlers touch.
class StubBoard extends Node:
	var end_game_panel := Control.new()
	var btn_concede := Button.new()
	var action_panel := Control.new()
	var action_prompt_panel := Control.new()
	var action_buttons_shown := false
	var tracker_collapse_updates := 0
	var _selection := StubSelection.new()

	func _init() -> void:
		for node: Node in [end_game_panel, btn_concede, action_panel, action_prompt_panel]:
			add_child(node)

	func _set_action_buttons_visible(vis: bool) -> void:
		action_buttons_shown = vis

	func _update_tracker_collapse() -> void:
		tracker_collapse_updates += 1


class StubSelection extends RefCounted:
	var stack_hover_cleared := 0

	func clear_stack_hover_preview() -> void:
		stack_hover_cleared += 1


## Stands in for DeckSelect (the rematch deck picker).
class StubDeckSelect extends VBoxContainer:
	var disabled := false

	func set_disabled(on: bool) -> void:
		disabled = on


## A card the attention pulse lit.
class StubCard extends Control:
	var attention := true

	func set_attention_highlight(on: bool) -> void:
		attention = on


## Counts the reconnect session saves instead of writing the settings file.
class SpyReconnect extends ReconnectController:
	var saves := 0

	func save_session() -> void:
		saves += 1


var _board: StubBoard
var _session: GameSession


func before_test() -> void:
	var tree := SessionTree.new(self, false, StubBoard)
	_board = tree.board as StubBoard
	_session = tree.session


func after_test() -> void:
	_board.free()


func _add(module: Node) -> Node:
	_board.add_child(module)
	return module


func test_end_game_controller_forgets_the_finished_match() -> void:
	var end_game: EndGameController = _add(EndGameController.new())
	var deck_select := StubDeckSelect.new()
	_board.add_child(deck_select)
	end_game.rematch_deck_select = deck_select
	deck_select.visible = true
	deck_select.disabled = true
	_board.end_game_panel.visible = true
	end_game.rematch_requested = true
	end_game.opponent_rematch_requested = true
	end_game.game_ended_by_disconnect = true
	end_game.rematch_deck_changed = true
	end_game.rematch_deck_name = "Blue Mech"
	end_game.stats_uploaded = true

	_session.reset_match()

	assert_bool(_board.end_game_panel.visible).is_false()
	assert_bool(end_game.rematch_requested).is_false()
	assert_bool(end_game.opponent_rematch_requested).is_false()
	assert_bool(end_game.game_ended_by_disconnect).is_false()
	assert_bool(deck_select.visible).is_false()
	assert_bool(deck_select.disabled).is_false()
	assert_bool(end_game.rematch_deck_changed).is_false()
	assert_str(end_game.rematch_deck_name).is_empty()
	assert_bool(end_game.stats_uploaded).is_false()


func test_reconnect_controller_restarts_its_disconnect_clock() -> void:
	var reconnect: ReconnectController = _add(ReconnectController.new())
	reconnect.cumulative_seconds = 42.0

	_session.reset_match()

	assert_float(reconnect.cumulative_seconds).is_equal(0.0)


## Online, the next match's reconnect session is saved again (a fresh
## timestamp for app-restart recovery).
func test_reconnect_controller_saves_the_reconnect_session_again() -> void:
	_session.table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL), TableView.Fill.new(TableView.SeatKind.REMOTE)], 0)
	var reconnect: SpyReconnect = _add(SpyReconnect.new())

	_session.reset_match()

	assert_int(reconnect.saves).is_equal(1)


func test_first_player_ui_forgets_the_coin_flip() -> void:
	var first: FirstPlayerUI = _add(FirstPlayerUI.new())
	first.choosing = true
	first.chooser_id = 1
	_board.action_prompt_panel.visible = true
	_board.btn_concede.disabled = true

	_session.reset_match()

	assert_bool(first.choosing).is_false()
	assert_int(first.chooser_id).is_equal(-1)
	assert_bool(_board.action_prompt_panel.visible).is_false()
	assert_bool(_board.action_buttons_shown).is_true()
	assert_bool(_board.btn_concede.disabled).is_false()


func test_log_chat_clears_the_log() -> void:
	var log_chat: LogChat = _add(LogChat.new())
	log_chat.log_tokens.append({"key": "STR_X"})

	_session.reset_match()

	assert_array(log_chat.log_tokens).is_empty()


## The stack empties and the turn tracker is asked again whether it stays
## collapsed: the stack and the open ask decide it, whichever resets last.
func test_effect_stack_panel_empties_and_lets_the_tracker_expand() -> void:
	var stack: EffectStackPanel = _add(EffectStackPanel.new())
	stack._rows = [{"base_id": "EBP01-001"}]

	_session.reset_match()

	assert_bool(stack.has_rows()).is_false()
	assert_int(_board.tracker_collapse_updates).is_equal(1)
	assert_int(_board._selection.stack_hover_cleared).is_equal(1)


func test_effect_highlight_drops_the_attention_pulse() -> void:
	var highlight: EffectHighlightController = _add(EffectHighlightController.new())
	var card := StubCard.new()
	_board.add_child(card)
	highlight._attention_card_node = card

	_session.reset_match()

	assert_bool(card.attention).is_false()
	assert_object(highlight._attention_card_node).is_null()


func test_every_overlay_hides() -> void:
	var overlays: Array[Control] = []
	for path: String in [
			"res://scenes/board/overlays/DeckSearchOverlay.tscn",
			"res://scenes/board/overlays/DeckArrangeOverlay.tscn",
			"res://scenes/board/overlays/CardSelectOverlay.tscn",
			"res://scenes/board/overlays/DiscardViewOverlay.tscn",
			"res://scenes/board/overlays/MonsterDeckViewOverlay.tscn",
			"res://scenes/board/overlays/ZoneStackViewOverlay.tscn",
			"res://scenes/board/overlays/CardZoomOverlay.tscn"]:
		var overlay: Control = load(path).instantiate()
		_board.add_child(overlay)
		overlay.visible = true
		overlays.append(overlay)

	_session.reset_match()

	for overlay in overlays:
		assert_bool(overlay.visible).override_failure_message("%s still shown" % overlay.name).is_false()


## Off the board (a replay viewer, a bare test node) a reusable scene binds
## nothing, and says nothing about it.
func test_an_overlay_off_the_board_binds_nothing() -> void:
	var overlay: Control = auto_free(load("res://scenes/board/overlays/DiscardViewOverlay.tscn").instantiate())
	add_child(overlay)

	# The session's own (its ClientMatchView) and MultiplayerSync's.
	assert_int(_session.match_reset.get_connections().size()).is_equal(2)


func test_player_board_clears_its_cards_and_its_hand() -> void:
	var pboard: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
	_board.add_child(pboard)
	var hand := CardManager.new()
	_board.add_child(hand)
	pboard.hand_manager = hand
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")}, "monster_zone": 1}})
	pboard.sync_to_state(state.players[0], 0, 0, [], [], [], 0, [], [], {})
	assert_bool(pboard.zone_slots[2].has_card()).is_true()
	hand.add_card(Control.new(), false)

	_session.reset_match()

	assert_bool(pboard.zone_slots[2].has_card()).is_false()
	assert_object(pboard.monster_card).is_null()
	assert_int(hand.get_card_count()).is_equal(0)


func test_player_board_drops_its_field_flight_holds_with_no_queue_clear() -> void:
	var pboard: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
	_board.add_child(pboard)
	var stage := Control.new()
	_board.add_child(stage)
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")}, "monster_zone": 1}})
	pboard.sync_to_state(state.players[0], 0, 0, [], [], [], 0, [], [], {})
	var card := BoardReads.card_at(pboard, LogPlace.AREA_ZONE, 2)
	var id := str(card.card_data.get("id", ""))
	var here := LogPlace.location(0, LogPlace.AREA_ZONE, 2)
	var there := LogPlace.location(0, LogPlace.AREA_DISCARD)
	# A card flying to zone 2 (held there) and one leaving it (stood in for).
	var arriving := CardFlight.make([id], there, here, CardFlight.CAUSE_MOVE, 1)
	pboard.flight_place(LogPlace.AREA_ZONE, 2).hold(
			FlightLeg.new(arriving, here, false, FlightQueue.KIND_DIRECT, false, stage))
	var leaving := CardFlight.make([id], here, there, CardFlight.CAUSE_DESTROY, 1)
	pboard.flight_place(LogPlace.AREA_ZONE, 2).hold(
			FlightLeg.new(leaving, here, true, FlightQueue.KIND_DIRECT, false, stage))
	assert_bool(PlayerBoardScript.is_in_flight(card)).is_true()
	assert_int(BoardReads.stand_ins(stage).size()).is_equal(1)

	# A rematch with no FlightQueue.clear before it.
	_session.reset_match()

	assert_int(BoardReads.stand_ins(stage).size()).override_failure_message("stand-in freed") \
			.is_equal(0)
	pboard.sync_to_state(state.players[0], 0, 0, [], [], [], 0, [], [], {})
	assert_bool(PlayerBoardScript.is_in_flight(BoardReads.card_at(pboard, LogPlace.AREA_ZONE, 2))) \
			.override_failure_message("the hold is dropped: the card shows").is_false()

extends GdUnitTestSuite

## PlayerBoard lays itself out for its `viewer_seat`, set by whoever builds
## it, not from NetworkManager (hunterdurbin/godzilla-sim-issue-tracker#286):
## the rage and CP rows, the card backs and its cards' own-card flag for
## custom card-back mode 1 ("myself only"). The replay viewer sets it and
## leaves NetworkManager's seat alone.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

var _saved_back_mode: int = 0
var _saved_local_id: int = -1
var _saved_names: Array[String] = []
var _saved_back_loaded: bool = false
var _saved_custom_back: Texture2D = null
var _saved_default_back: Texture2D = null


func before_test() -> void:
	_saved_back_mode = GameSettings.custom_card_back_mode
	_saved_local_id = NetworkManager.local_player_id
	_saved_names = GameLog.player_names.duplicate()
	_saved_back_loaded = PlayerBoardScript._card_back_cache_loaded
	_saved_custom_back = PlayerBoardScript._custom_card_back_tex
	_saved_default_back = PlayerBoardScript._default_card_back_tex


func after_test() -> void:
	GameSettings.custom_card_back_mode = _saved_back_mode
	NetworkManager.local_player_id = _saved_local_id
	GameLog.player_names = _saved_names
	PlayerBoardScript._card_back_cache_loaded = _saved_back_loaded
	PlayerBoardScript._custom_card_back_tex = _saved_custom_back
	PlayerBoardScript._default_card_back_tex = _saved_default_back
	ReplayData.pending_replay = null


func _board(seat: int, viewer: int) -> Control:
	var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	board.player_id = seat
	board.viewer_seat = viewer
	add_child(board)
	return board


func _rage_order(board: Control) -> Array[String]:
	var out: Array[String] = []
	for child: Node in board.get_node("LayoutContainer/RageDisplay").get_children():
		out.append(String(child.name))
	return out


func _cp_alignment(board: Control) -> BoxContainer.AlignmentMode:
	return (board.get_node("LayoutContainer/CPDisplay") as VBoxContainer).alignment


func test_the_viewers_board_puts_the_rage_title_last_and_an_opponents_the_threat_row() -> void:
	var own := _board(1, 1)
	var other := _board(1, 0)

	assert_bool(own.is_viewers_board()).is_true()
	assert_str(_rage_order(own).back()).is_equal("RageTitle")
	assert_int(_cp_alignment(own)).is_equal(BoxContainer.ALIGNMENT_BEGIN)
	assert_bool(other.is_viewers_board()).is_false()
	assert_str(_rage_order(other).back()).is_equal("ThreatRow")
	assert_int(_cp_alignment(other)).is_equal(BoxContainer.ALIGNMENT_END)


func test_setting_viewer_seat_after_ready_relays_the_board_as_if_built_for_it() -> void:
	# GameBoard binds its Table after the boards' _ready: the late set must
	# land where a board built for that viewer would, and back again.
	var late := _board(1, 0)
	late.viewer_seat = 1
	var built := _board(1, 1)
	assert_array(_rage_order(late)).is_equal(_rage_order(built))
	assert_int(_cp_alignment(late)).is_equal(_cp_alignment(built))

	late.viewer_seat = 0
	var other := _board(1, 0)
	assert_array(_rage_order(late)).is_equal(_rage_order(other))
	assert_int(_cp_alignment(late)).is_equal(_cp_alignment(other))


func test_a_spectator_has_no_board_of_their_own() -> void:
	var board := _board(0, -1)
	assert_bool(board.is_viewers_board()).is_false()
	assert_str(_rage_order(board).back()).is_equal("ThreatRow")


func test_custom_back_mode_1_follows_viewer_seat_on_the_deck_and_the_cards() -> void:
	var custom := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	PlayerBoardScript._card_back_cache_loaded = true
	PlayerBoardScript._custom_card_back_tex = custom
	PlayerBoardScript._default_card_back_tex = null
	GameSettings.custom_card_back_mode = 1
	var board := _board(1, 0)
	var back := board.deck_backs()[0].get_child(0) as TextureRect
	assert_object(back.texture).is_not_same(custom)
	assert_bool(auto_free(board._create_card({})).is_viewers_card).is_false()
	assert_bool(board._discard_card.is_viewers_card).is_false()

	board.viewer_seat = 1
	assert_object(back.texture).is_same(custom)
	assert_bool(auto_free(board._create_card({})).is_viewers_card).is_true()
	assert_bool(board._discard_card.is_viewers_card).is_true()


func test_card_back_mode_1_shows_the_custom_back_only_on_the_viewers_cards() -> void:
	GameSettings.custom_card_back_mode = 1
	var card: Control = auto_free(load("res://scenes/cards/Card.tscn").instantiate())
	# A card no board owns (deck builder, card zoom) keeps the custom back.
	assert_bool(card._should_use_custom_back()).is_true()
	card.is_viewers_card = false
	assert_bool(card._should_use_custom_back()).is_false()
	GameSettings.custom_card_back_mode = 2
	assert_bool(card._should_use_custom_back()).is_true()
	GameSettings.custom_card_back_mode = 0
	card.is_viewers_card = true
	assert_bool(card._should_use_custom_back()).is_false()


func test_the_replay_viewer_sets_viewer_seat_and_leaves_network_managers_seat() -> void:
	# A save loaded as player 2 left the network's seat at 1.
	NetworkManager.local_player_id = 1
	var replay := ReplayData.new()
	replay.player_names = ["Alice", "Bob"] as Array[String]
	var players: Array = []
	for pid in range(2):
		players.append(GameSerializer.serialize_player_state(PlayerState.new(pid)))
	replay.snapshots.append({"turn_number": 1, "current_player_id": 0, "phase": 0,
			"is_boundary": true, "players": players, "log_lines": []})
	ReplayData.pending_replay = replay
	var viewer: Control = auto_free(load("res://scenes/replay/ReplayViewer.tscn").instantiate())
	add_child(viewer)
	await get_tree().process_frame

	assert_int(NetworkManager.local_player_id).is_equal(1)
	assert_int(viewer.player_boards[0].viewer_seat).is_equal(0)
	assert_int(viewer.player_boards[1].viewer_seat).is_equal(0)
	assert_str(_rage_order(viewer.player_boards[0]).back()).is_equal("RageTitle")
	assert_str(_rage_order(viewer.player_boards[1]).back()).is_equal("ThreatRow")

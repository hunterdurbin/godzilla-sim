class_name LogOutline
extends Node

## Board host of the game-log hover outline
## (hunterdurbin/godzilla-sim-issue-tracker#131): feeds the LogPanel's
## GameLogView targets (mouse hover, pad focus, touch pins — the mobile
## tray hosts the same view) to the LogOutlineOverlay above the playmat,
## resolved against the live PlayerStates and both PlayerBoards' rects.
## The overlay is its own layer: prompts keep their slot / card highlights
## (row H7).

var _board: Node
var _overlay: LogOutlineOverlay


func _ready() -> void:
	_board = get_parent()
	_overlay = _board.get_node_or_null("LogOutlineOverlay") as LogOutlineOverlay
	var view: GameLogView = _board.get_node_or_null("LogPanel/LogVBox/LogView") as GameLogView
	if _overlay == null or view == null:
		push_error("[LogOutline] Missing LogOutlineOverlay or LogPanel/LogVBox/LogView.")
		return
	_overlay.players_provider = _players
	_overlay.rect_provider = _rects
	view.log_targets_changed.connect(_overlay.show_targets)


func _players() -> Array:
	var out: Array = []
	for pid in range(2):
		var player: PlayerState = _board._get_player_state(pid) if _has_state() else null
		if player:
			out.append(player)
	return out


func _has_state() -> bool:
	return _board.turn_manager != null or not _board._client_players.is_empty()


func _rects(loc: Dictionary, card: bool) -> Array[Rect2]:
	var side := LogPlace.side_of(loc)
	if side < 0 or side > 1:
		return [] as Array[Rect2]
	var board: Control = _board.player1_board if side == 0 else _board.player2_board
	var rects: Array[Rect2] = board.log_location_rects(LogPlace.area_of(loc), LogPlace.index_of(loc), card)
	if rects.is_empty() and LogPlace.area_of(loc) == LogPlace.AREA_HAND:
		# No hand card shows (a collapsed fan, mobile): the hand's space.
		var space: Control = _board.player1_hand_space if side == 0 else _board.player2_hand_space
		if space and space.is_visible_in_tree() and space.get_global_rect().has_area():
			rects.append(space.get_global_rect())
	return rects

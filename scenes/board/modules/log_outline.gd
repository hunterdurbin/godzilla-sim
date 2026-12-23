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
## The board's session (BoardModule.find_session, kept from _ready).
var _session: GameSession
var _overlay: LogOutlineOverlay


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)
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
	for pid: int in range(_board.player_boards.size()):
		var player: PlayerState = _session.match.player(pid) if _has_state() else null
		if player:
			out.append(player)
	return out


func _has_state() -> bool:
	return _session.match.has_state()


func _rects(loc: Dictionary, card: bool) -> Array[Rect2]:
	var rects := LogOutlineOverlay.board_rects(_board.player_boards, loc, card)
	var side := LogPlace.side_of(loc)
	if rects.is_empty() and LogPlace.area_of(loc) == LogPlace.AREA_HAND:
		# No hand card shows (a collapsed fan, mobile): the hand's space.
		var space: Control = _board.hand_space_for(side)
		if space and space.is_visible_in_tree() and space.get_global_rect().has_area():
			rects.append(space.get_global_rect())
	return rects

class_name ReconnectController
extends Node

## Disconnect/reconnect concern for multiplayer games: the blocking overlay,
## the claim-win countdown, the reconnect retry loop, and the resync handoff
## once the peer returns.
##
## Three flavors:
## - LAN: disconnect ends the game immediately, for good
##   (EndGameController.end_by_disconnect).
## - Relay (legacy): host shows claim-win countdown; client retries the relay.
## - Dedicated server (Mode.ONLINE): symmetric. Your own drop runs the
##   reconnect loop (token re-seat + resync); your opponent's drop arrives as
##   a PEER_PRESENT message with the server's grace window, and claim-win is
##   an RPC the server validates.
##
## Its log lines tell the connection from this screen's side, so they stay in
## this screen's log (LogChat.append_local_entry).
##
## Public as `GameBoard.reconnect`: setup() once per multiplayer board and
## catch_up() at the end of its _ready;
## process_tick() each frame; is_overlay_active() while the overlay blocks
## the board's input.

const CLAIM_WIN_SECONDS: float = 10.0


## The overlay's backdrop: takes every press on the board but one on the open
## mobile chat bar. Its content is clipped, so that `_has_point` holds for the
## buttons on it too: the bar may lie over them.
class Cover extends ColorRect:
	var chat_bar: MobileChatBar

	func _has_point(point: Vector2) -> bool:
		return Rect2(Vector2.ZERO, size).has_point(point) \
				and not (chat_bar != null and chat_bar.covers(get_global_transform() * point))


var _board: Node
var _session: GameSession
var _table: TableView
## The resync, name and claim-win sends.
var _sync: MultiplayerSync

# Dedicated server: when the opponent's grace period ends (survivor side).
var _grace_deadline_ms: int = 0

var waiting_for_reconnect: bool = false
var attempting: bool = false # Guard for client reconnect loop
var cumulative_seconds: float = 0.0 # Cumulative across all disconnects
var _current_start_ms: int = 0
## Host: the opponent dropped and their board is not ready again yet.
var _opponent_away: bool = false
## A drop or a return changes nothing here any more (stand_down).
var _standing_down: bool = false

# Overlay nodes (built in code)
var overlay: ColorRect = null
var _layer: Node = null # holds the overlay
var _taking_the_pad: bool = false # _keep_the_pad's own change is under way
var _label: Label = null
var _timer_label: Label = null
var _claim_btn: Button = null
var _menu_btn: Button = null


func _ready() -> void:
	_board = get_parent()
	_session = _board.get_node_or_null("GameSession")
	_table = BoardModule.find_table(self)
	_sync = BoardModule.find_multiplayer_sync(self)
	_session.match_reset.connect(_on_match_reset)


## The next match starts: its disconnect clock from zero, and the reconnect
## session saved again with a fresh timestamp.
func _on_match_reset() -> void:
	cumulative_seconds = 0.0
	if _table.has_remote_seats():
		save_session()


## Save the reconnect session for app-restart recovery (online only): when
## the board opens (setup) and on every rematch.
func save_session() -> void:
	NetworkManager.save_reconnect_session()


## Build the overlay, listen for peer disconnect/reconnect and keep the
## reconnect session. Multiplayer only.
func setup() -> void:
	_build_overlay()
	_listen_for_the_opponent()
	_keep_session()


## The reconnect session lasts as long as the match: an app closed on the end
## panel is offered no Reconnect
## (hunterdurbin/godzilla-sim-issue-tracker#419).
func _keep_session() -> void:
	save_session()
	_board.end_game.end_shown.connect(GameSettings.clear_reconnect_session)


func _listen_for_the_opponent() -> void:
	NetworkManager.player_disconnected.connect(_on_opponent_disconnected)
	NetworkManager.client_board_ready.connect(_on_client_board_ready)
	if NetworkManager.mode == NetworkManager.Mode.ONLINE:
		NetworkManager.server_peer_present.connect(_on_peer_present)


## The board is ready: a player who left while it loaded is a drop like any
## other, but its signal came before setup() listened.
func catch_up() -> void:
	if NetworkManager.other_player_is_gone():
		_on_opponent_disconnected(0)


## The overlay is up and blocking the board while a dropped peer may
## return.
func is_overlay_active() -> bool:
	return waiting_for_reconnect and overlay and overlay.visible


## This screen's player is leaving for the menu, or the opponent dropped out
## of a LAN match for good: the overlay goes, and a peer that drops or
## returns from here on is ignored.
func stand_down() -> void:
	_standing_down = true
	hide_overlay()


## Stops waiting for the dropped peer and takes the overlay down: the match
## ended, or this screen's player is leaving.
func hide_overlay() -> void:
	waiting_for_reconnect = false
	attempting = false
	if overlay:
		overlay.visible = false


## Per-frame countdown/elapsed label update while the overlay is showing.
func process_tick() -> void:
	if not is_overlay_active():
		return
	var elapsed_ms := Time.get_ticks_msec() - _current_start_ms
	var total_seconds := cumulative_seconds + elapsed_ms / 1000.0
	if _grace_deadline_ms > 0:
		# Dedicated server, survivor side: countdown from the server's grace
		# window until "Claim Win" becomes available.
		var remaining := (_grace_deadline_ms - Time.get_ticks_msec()) / 1000.0
		if remaining > 0:
			_timer_label.text = tr("STR_GB_CLAIM_WIN_TIMER_FMT").replace("{N}", str(ceili(remaining)))
		else:
			_timer_label.text = ""
			if not _claim_btn.visible:
				_claim_btn.visible = true
	elif NetworkManager.is_host():
		# Relay host: show countdown until "Claim Win" becomes available
		var remaining := CLAIM_WIN_SECONDS - total_seconds
		if remaining > 0:
			_timer_label.text = tr("STR_GB_CLAIM_WIN_TIMER_FMT").replace("{N}", str(ceili(remaining)))
		else:
			_timer_label.text = ""
			if not _claim_btn.visible:
				_claim_btn.visible = true
	else:
		# Reconnecting side: show elapsed time
		_timer_label.text = tr("STR_GB_RECONNECTING_FMT").replace("{N}", str(int(total_seconds)))


func _build_overlay() -> void:
	var cover := Cover.new()
	cover.chat_bar = _board.mobile.chat_bar
	overlay = cover
	overlay.color = Color(0, 0, 0, 0.75)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = BoardZ.RECONNECT
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.clip_contents = true
	overlay.visible = false

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 16)
	vbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vbox.grow_vertical = Control.GROW_DIRECTION_BOTH

	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 24)
	vbox.add_child(_label)

	_timer_label = Label.new()
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 20)
	_timer_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(_timer_label)

	_claim_btn = Button.new()
	_claim_btn.text = tr("STR_GB_CLAIM_WIN")
	_claim_btn.custom_minimum_size = Vector2(200, 45)
	_claim_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_claim_btn.add_theme_font_size_override("font_size", 20)
	_claim_btn.visible = false
	_claim_btn.pressed.connect(_on_claim_win)
	vbox.add_child(_claim_btn)

	_menu_btn = Button.new()
	_menu_btn.text = tr("STR_GB_RETURN_TO_MENU")
	_menu_btn.custom_minimum_size = Vector2(200, 45)
	_menu_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_menu_btn.add_theme_font_size_override("font_size", 20)
	_menu_btn.pressed.connect(_board.system_menu.on_main_menu_pressed)
	vbox.add_child(_menu_btn)

	overlay.add_child(vbox)
	# Under a plain Node, last in the tree: Controls under the modules (the
	# choice panel, the mobile action buttons) are picked ahead of the board's
	# own children, whatever their z_index.
	_layer = Node.new()
	_layer.name = "ReconnectLayer"
	_layer.add_child(overlay)
	_board.add_child(_layer)
	overlay.visibility_changed.connect(_on_overlay_shown_or_hidden)
	GamepadHelper.register_modal(overlay, _overlay_button)
	GamepadHelper.context_stack_changed.connect(_keep_the_pad)


## Where the pad goes on the overlay.
func _overlay_button() -> Control:
	return _claim_btn if _claim_btn.visible else _menu_btn


## Shown: in front of everything added since, and a button the mouse left
## focused loses the keyboard. A text field keeps it (the chat); the pad's focus
## moves by itself, and comes back (GamepadHelper).
func _on_overlay_shown_or_hidden() -> void:
	if not overlay.visible:
		return
	_board.move_child(_layer, -1)
	_board.card_zoom_overlay.forget_touches()
	if GamepadHelper.is_using_gamepad():
		return
	var focused := GamepadHelper.gui_focus_owner()
	if focused != null and not focused is LineEdit:
		focused.release_focus()


## A prompt that opens while the overlay is up (a host's engine goes on) takes
## the pad's focus context: the overlay takes it back, and the prompt has it
## once the overlay goes. A dialog keeps it. Taking it back is itself a change
## of the contexts, so it is tried once per change; not at all once the overlay
## has left the tree with the board, where a context doesn't last.
func _keep_the_pad() -> void:
	if _taking_the_pad or not is_overlay_active() or not overlay.is_inside_tree():
		return
	var top := GamepadHelper.top_context()
	if top == overlay or top is Window:
		return
	_taking_the_pad = true
	GamepadHelper.push_focus_context(overlay, _overlay_button)
	_taking_the_pad = false


## Locks the action buttons; after a normal game end, also hides Rematch and
## its deck select (no one left to rematch). True when the game was over. An
## engine prompt open here outlives the drop: the actions are locked under it
## already, and its own Confirm or Skip must work when the overlay goes
## (hunterdurbin/godzilla-sim-issue-tracker#412).
func _lock_board() -> bool:
	var over: bool = _board.end_game_panel.visible
	if over or not _board.asks.is_prompt_open():
		_board.action_offers.disable_action_buttons()
	if not over:
		return false
	_board.end_game.withdraw_rematch()
	return true


func _on_opponent_disconnected(_peer_id: int) -> void:
	if _standing_down:
		return
	_opponent_away = true
	if _lock_board():
		return # The game was already over (normal end)

	# Dedicated server: player_disconnected here means OUR link to the server
	# dropped (the opponent's drop arrives as PEER_PRESENT instead) — run the
	# token reconnect loop.
	if NetworkManager.mode == NetworkManager.Mode.ONLINE:
		_board.auto_steps.drop() # the resync asks the open step again
		_board.log_chat.append_local_entry(GameLog.connection_lost_reconnecting())
		waiting_for_reconnect = true
		_current_start_ms = Time.get_ticks_msec()
		_grace_deadline_ms = 0
		_label.text = tr("STR_GB_CONNECTION_LOST_RECONNECTING")
		_timer_label.text = ""
		_claim_btn.visible = false
		_menu_btn.visible = true
		overlay.visible = true
		if not attempting:
			_attempt_server_reconnect()
		return

	var is_online: bool = NetworkManager.mode in [NetworkManager.Mode.ONLINE_HOST, NetworkManager.Mode.ONLINE_CLIENT]

	# LAN games: immediate disconnect (no reconnect possible)
	if not is_online:
		_handle_final_disconnect()
		return

	# Online HOST side: show overlay and wait for reconnect
	if NetworkManager.is_host():
		if waiting_for_reconnect:
			return # someone who never had a board left again: still waiting
		_board.log_chat.append_local_entry(GameLog.opponent_disconnected_waiting())
		waiting_for_reconnect = true
		_current_start_ms = Time.get_ticks_msec()
		_label.text = tr("STR_GB_OPPONENT_DISCONNECTED_WAIT")
		_timer_label.text = tr("STR_GB_CLAIM_WIN_TIMER_FMT").replace("{N}", str(int(CLAIM_WIN_SECONDS)))
		_claim_btn.visible = false
		overlay.visible = true
		return

	# Online CLIENT side: attempt to reconnect to the host via relay
	_board.auto_steps.drop() # the resync asks the open step again
	_board.log_chat.append_local_entry(GameLog.connection_lost_reconnecting())
	waiting_for_reconnect = true
	_current_start_ms = Time.get_ticks_msec()
	_label.text = tr("STR_GB_CONNECTION_LOST_RECONNECTING")
	_timer_label.text = ""
	_claim_btn.visible = false
	_menu_btn.visible = true
	overlay.visible = true
	if not attempting:
		_attempt_client_reconnect()


func _handle_final_disconnect() -> void:
	_board.action_offers.disable_action_buttons() # an open prompt's too: the match is over
	stand_down()
	_board.end_game.end_by_disconnect()


func _attempt_client_reconnect() -> void:
	attempting = true
	var room_code := NetworkManager.get_game_code()
	while waiting_for_reconnect and is_inside_tree():
		_label.text = tr("STR_GB_CONNECTION_LOST_RECONNECTING")
		var err: Error = await NetworkManager.attempt_reconnect(room_code)
		if err == OK:
			# Reconnected — clear overlay and reset ALL client delta state
			cumulative_seconds += (Time.get_ticks_msec() - _current_start_ms) / 1000.0
			waiting_for_reconnect = false
			attempting = false
			overlay.visible = false
			# Reset delta state so next broadcast is treated as full state
			_sync.reset_client_stream()
			_board.clear_action_pending()
			_board.log_chat.append_local_entry(GameLog.reconnected())
			# Wait a frame for the connection to stabilize before sending RPCs
			await get_tree().process_frame
			if not is_inside_tree():
				return
			# The host begins, or goes on, once it hears the board is ready.
			NetworkManager.announce_board_ready()
			# The host sends the state and the open prompt when asked for
			# them, not by itself.
			_sync.send_to_host(_sync._rpc_send_player_name, [GameSettings.player_name])
			_sync.send_to_host(_sync._rpc_request_resync)
			return
		# Failed — wait 2s and retry
		_label.text = tr("STR_GB_CONNECTION_LOST_RETRYING")
		await get_tree().create_timer(2.0).timeout
	attempting = false


## Dedicated server: reconnect with the seat token, then pull a fresh full
## state through the normal resync path.
func _attempt_server_reconnect() -> void:
	attempting = true
	while waiting_for_reconnect and is_inside_tree():
		_label.text = tr("STR_GB_CONNECTION_LOST_RECONNECTING")
		var err: Error = await NetworkManager.reconnect_to_server()
		if err == OK:
			cumulative_seconds += (Time.get_ticks_msec() - _current_start_ms) / 1000.0
			waiting_for_reconnect = false
			attempting = false
			overlay.visible = false
			_sync.reset_client_stream()
			_board.clear_action_pending()
			_board.log_chat.append_local_entry(GameLog.reconnected())
			await get_tree().process_frame
			if not is_inside_tree():
				return
			_sync.send_to_host(_sync._rpc_request_resync)
			return
		if not waiting_for_reconnect or not is_inside_tree():
			break
		_label.text = tr("STR_GB_CONNECTION_LOST_RETRYING")
		await get_tree().create_timer(2.0).timeout
	attempting = false


## Dedicated server: the opponent dropped or returned (our own link is fine).
func _on_peer_present(player_id: int, connected: bool, grace_s: float) -> void:
	if _standing_down or player_id == _table.viewer():
		return
	if connected:
		if not waiting_for_reconnect:
			return
		cumulative_seconds += (Time.get_ticks_msec() - _current_start_ms) / 1000.0
		waiting_for_reconnect = false
		_grace_deadline_ms = 0
		overlay.visible = false
		_board.log_chat.append_local_entry(GameLog.opponent_reconnected())
		return
	if _lock_board():
		return
	_board.log_chat.append_local_entry(GameLog.opponent_disconnected_waiting())
	waiting_for_reconnect = true
	_current_start_ms = Time.get_ticks_msec()
	_grace_deadline_ms = Time.get_ticks_msec() + int(grace_s * 1000.0)
	_label.text = tr("STR_GB_OPPONENT_DISCONNECTED_WAIT")
	_timer_label.text = tr("STR_GB_CLAIM_WIN_TIMER_FMT").replace("{N}", str(int(grace_s)))
	_claim_btn.visible = false
	_menu_btn.visible = true
	overlay.visible = true


## A player-hosted match's host: the client's board can take messages. After
## a drop that is the opponent's return; their connection alone is not (they
## may be in the lobby or loading), so until then the overlay and Claim Win
## stay (hunterdurbin/godzilla-sim-issue-tracker#397).
func _on_client_board_ready() -> void:
	if not _opponent_away:
		return
	_opponent_away = false
	_on_opponent_reconnected()


## Relay host: the opponent is back. After game over
## (a claimed win, which cleared waiting_for_reconnect), their own resync
## request re-sends them the result
## (MultiplayerSync.resync_client), and Rematch is offered again
## (EndGameController.reoffer_rematch), now that someone is there to accept
## it (hunterdurbin/godzilla-sim-issue-tracker#297).
func _on_opponent_reconnected() -> void:
	if _standing_down:
		return
	var was_waiting := waiting_for_reconnect
	if was_waiting:
		cumulative_seconds += (Time.get_ticks_msec() - _current_start_ms) / 1000.0
		waiting_for_reconnect = false
		overlay.visible = false

	if _session.is_match_over():
		_board.log_chat.append_local_entry(GameLog.opponent_reconnected())
		_board.end_game.reoffer_rematch()
		return
	if not was_waiting:
		return

	# Still in progress: the returning client asks for the state itself.
	_board.log_chat.append_local_entry(GameLog.opponent_reconnected())


func _on_claim_win() -> void:
	if NetworkManager.mode == NetworkManager.Mode.ONLINE:
		# Dedicated server validates grace and ends the game; the result
		# arrives via the normal game-ended RPC.
		waiting_for_reconnect = false
		_grace_deadline_ms = 0
		overlay.visible = false
		_sync.send_to_host(_sync._rpc_claim_win)
		return
	# Relay host: the engine ends the match with this screen's player as the
	# winner (MatchHost.claim_win), so the game-over path shows the end panel
	# ("You Win! Opponent disconnected", no Rematch while the opponent is
	# away), saves the replay and uploads the stats as a disconnect; once
	# the opponent is back (_on_opponent_reconnected) their resync re-sends
	# them the result, Rematch comes back, and a rematch is
	# negotiated as after any other end.
	waiting_for_reconnect = false
	overlay.visible = false
	_board.log_chat.append_local_entry(GameLog.claimed_win_disconnect())
	_session.match_host.claim_win(_table.viewer())

class_name LogChat
extends Node

## Game log + chat concern for the game board. Owns the log token list, the
## broadcast buffer, feeding the LogPanel's GameLogView (one row per entry,
## hunterdurbin/godzilla-sim-issue-tracker#125), and chat dispatch/receive.
##
## Binds to TurnManager/EffectHandler log_message on
## GameSession.session_started (fires on initial start and every rematch;
## connects are idempotent); GameBoard connects MatchHost's log_message to
## `append_message` (host / solo). Public as `GameBoard.log_chat`:
## callers append, dispatch and dim through it directly; received log
## lines and chat arrive through the board's ClientBoard / HostBoard
## adapters.

## A chat line's length cap: the local fields' max_length, and what a
## received line is cut to.
const CHAT_MAX_LENGTH := 200

var _board: Node
var _session: GameSession
var _table: TableView
## The host's log broadcast buffer and the chat send.
var _sync: MultiplayerSync

## Log entries are Dictionaries (tokens rendered by GameLog.render) or
## Strings (legacy/system messages, translated by the board).
var log_tokens: Array = []

var _log_view: GameLogView
var _chat_input: LineEdit
var _chat_char_count: Label

# Prompt-active dim: the log fades to half opacity while a prompt is up so it
# doesn't compete for attention; hovering it restores full opacity.
var _log_panel: Control
var _prompt_dim_active: bool = false
var _dim_target: float = 1.0
var _dim_tween: Tween
# The controller cursor sitting on the panel counts as hover (the dim poll
# only sees the real mouse, which is parked off-screen in gamepad mode).
var _cursor_hover: bool = false


func _ready() -> void:
	_board = get_parent()
	_table = BoardModule.find_table(self)
	_sync = BoardModule.find_multiplayer_sync(self)
	var session_node := _board.get_node_or_null("GameSession")
	if session_node == null:
		push_error("[LogChat] No GameSession sibling — log signals will not bind.")
		return
	_session = session_node
	_session.session_started.connect(_bind_session)
	_session.match_reset.connect(_on_match_reset)
	_log_view = _board.get_node_or_null("LogPanel/LogVBox/LogView")
	_chat_input = _board.get_node_or_null("LogPanel/LogVBox/ChatRow/ChatInput")
	_chat_char_count = _board.get_node_or_null("LogPanel/LogVBox/ChatRow/CharCount")
	if _chat_input:
		_chat_input.max_length = CHAT_MAX_LENGTH
		_chat_input.text_submitted.connect(_on_chat_submitted)
		_chat_input.text_changed.connect(_on_chat_text_changed)
		# Click (or the controller's pad_chat button) only — dpad focus
		# navigation must never wander into the chat field, where the pad
		# goes dead until an escape press.
		_chat_input.focus_mode = Control.FOCUS_CLICK
	if _chat_char_count:
		_chat_char_count.text = str(CHAT_MAX_LENGTH)
	_log_panel = _board.get_node_or_null("LogPanel")
	set_process(false)
	# Zone/strategy/hand prompts all toggle the ActionPrompt panel; mirror its
	# visibility into the dim state (choice prompts drive set_prompt_dim
	# directly since they no longer use ActionPrompt).
	var action_prompt: Control = _board.get_node_or_null("ActionPrompt")
	if action_prompt:
		action_prompt.visibility_changed.connect(
			func() -> void: set_prompt_dim(action_prompt.visible))


func set_prompt_dim(active: bool) -> void:
	if _board.mobile.is_mobile_layout:
		active = false # Mobile log lives in a slide-out tray — never dim it
	if active == _prompt_dim_active:
		return
	_prompt_dim_active = active
	set_process(active)
	_tween_log_alpha(0.5 if active else 1.0)


func _process(_delta: float) -> void:
	if not _prompt_dim_active or _log_panel == null:
		return
	# PanelContainer children swallow mouse_exited, so poll the rect instead
	# of relying on hover signals.
	var inside: bool = _cursor_hover \
			or _log_panel.get_global_rect().has_point(_log_panel.get_global_mouse_position())
	var target: float = 1.0 if inside else 0.5
	if target != _dim_target:
		_tween_log_alpha(target)


## Controller-cursor equivalent of mouse hover: full opacity while the
## cursor rests on the panel (GamepadBoardNav toggles this on LB focus).
func set_cursor_hover(on: bool) -> void:
	if on == _cursor_hover:
		return
	_cursor_hover = on
	if _prompt_dim_active:
		_tween_log_alpha(1.0 if on else 0.5)


## Scroll the log by `lines` (negative = up). Drives the view's own
## scrollbar so it clamps exactly like the wheel; scrolling up unpins it.
func scroll_log(lines: int) -> void:
	if _log_view:
		_log_view.scroll_by(lines * _log_view.line_height())


## Put the caret in the chat entry — the desktop LineEdit (the one sanctioned
## real-focus hole, fenced by GamepadInput's text-editing guard) or the
## mobile floating chat bar. Shared by the pad_chat button and A on the
## LB-focused log panel.
func focus_chat() -> void:
	if _board.mobile.is_mobile_layout:
		_board.mobile.chat_bar.open()
	elif _chat_input and _chat_input.is_visible_in_tree():
		_chat_input.grab_focus()


func _tween_log_alpha(target: float) -> void:
	if _log_panel == null:
		return
	_dim_target = target
	if _dim_tween:
		_dim_tween.kill()
	_dim_tween = create_tween()
	_dim_tween.tween_property(_log_panel, "modulate:a", target, 0.2)


func _bind_session() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: log lines arrive via the state broadcast envelope
	BoardModule.connect_once(tm.log_message, append_message)
	BoardModule.connect_once(tm.action_handler.effect_handler.log_message, append_message)


## Appends a GameLog token, rendered in the local locale via GameLog.render.
## On the multiplayer host the token also rides the next state broadcast
## (MultiplayerSync.queue_log_token requests one, so a log-only event such as
## ESD03-008's announced pick still reaches the client).
func append_message(token: Dictionary) -> void:
	log_tokens.append(token)
	_show(token)
	if _table.has_remote_seats() and NetworkManager.is_host():
		_sync.queue_log_token(token)


## Append an entry received from the host (state-broadcast envelope) — same
## rendering, but never re-buffered for broadcast. A host sends tokens only:
## anything else would reach the BBCode as written, and is dropped.
func append_remote_entry(entry: Variant) -> void:
	if typeof(entry) == TYPE_DICTIONARY:
		append_local_entry(entry)


## Append this screen's own line (a token, or a String the view translates):
## never re-buffered for broadcast. A String is shown as BBCode: pass only a
## constant STR_ key or already-escaped text, never remote or file input.
func append_local_entry(entry: Variant) -> void:
	log_tokens.append(entry)
	_show(entry)


## A rematch (the session's match_reset): the finished match's log goes.
func _on_match_reset() -> void:
	log_tokens.clear()
	if _log_view:
		_log_view.clear()


func _show(entry: Variant) -> void:
	if _log_view:
		_log_view.append(entry)


# --- Chat ---

func _on_chat_submitted(text: String) -> void:
	_chat_input.clear()
	_chat_input.release_focus()
	get_tree().create_timer(0.0).timeout.connect(_chat_input.grab_focus)
	_chat_char_count.text = str(_chat_input.max_length)
	dispatch_chat(text)


func _on_chat_text_changed(new_text: String) -> void:
	_chat_char_count.text = str(_chat_input.max_length - new_text.length())


## Filter, log, and broadcast a chat line. Shared by the desktop field and
## the mobile floating chat bar.
func dispatch_chat(text: String) -> void:
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return
	var filtered := ChatFilter.filter(trimmed)
	var token := {"type": "chat", "sender_id": _table.viewer(), "text": filtered}
	log_tokens.append(token)
	_show(token)
	if _table.has_remote_seats():
		_sync.send_to_peers(_sync._rpc_receive_chat, [_table.viewer(), filtered])


# --- Remote receive (bodies for the MultiplayerSync forwarders) ---

## Host -> Client: log message (legacy raw-string path; kept for compatibility)
func receive_log(text: String) -> void:
	append_local_entry(GameLog.escape_bbcode(text))


## Any peer -> Any peer: chat message
func receive_chat(sender_player_id: int, text: String) -> void:
	if sender_player_id < 0 or sender_player_id > 1:
		return
	var line := ChatFilter.strip_controls(text.left(CHAT_MAX_LENGTH), " ")
	if line.strip_edges().is_empty():
		return
	var filtered := ChatFilter.filter(line)
	var token := {"type": "chat", "sender_id": sender_player_id, "text": filtered}
	log_tokens.append(token)
	_show(token)
	_board.mobile.trays.notify_chat_message()

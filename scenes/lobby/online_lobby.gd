extends Control

## Private online lobby. Two backends, branched on
## NetworkManager.USE_DEDICATED_SERVER:
##
## Relay (default): host-client over the WebSocket relay — the host creates
## a room code, the client joins and sends its deck to the host, and the
## HOST presses Start.
##
## Dedicated server: symmetric — one player creates a room and shares the
## code, the other joins, both submit a deck, and the SERVER starts the
## match (scene change driven by NetworkManager on START; no start button).
##
## Either way the match starts only once both decks are legal (LobbyDecks). A
## private match has no format, so only the deck-building rules apply.

@onready var host_button: Button = $CenterContainer/VBoxContainer/HostPanel/HostButton
@onready var code_label: Label = $CenterContainer/VBoxContainer/HostPanel/CodeLabel
@onready var copy_button: Button = $CenterContainer/VBoxContainer/HostPanel/CopyButton
@onready var join_button: Button = $CenterContainer/VBoxContainer/JoinPanel/JoinButton
@onready var code_edit: LineEdit = $CenterContainer/VBoxContainer/JoinPanel/CodeEdit
@onready var status_label: Label = $CenterContainer/VBoxContainer/StatusLabel
@onready var deck_select: VBoxContainer = $CenterContainer/VBoxContainer/DeckSelect
@onready var start_button: Button = $CenterContainer/VBoxContainer/StartButton
@onready var back_button: Button = $CenterContainer/VBoxContainer/BackButton
@onready var decks: LobbyDecks = $LobbyDecks

# Dedicated-server state
var _seated: bool = false
var _deck_sent: bool = false

var _version_mismatch_shown: bool = false
## Why the last joiner is gone, on a line of its own, "" from the next one on.
var _joiner_left_text: String = ""


func _ready() -> void:
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	copy_button.pressed.connect(_on_copy_pressed)
	start_button.pressed.connect(_on_start_pressed)
	back_button.pressed.connect(_on_back_pressed)
	deck_select.deck_selected.connect(_on_deck_selected)
	GamepadHelper.push_focus_context(self, func() -> Control: return host_button)

	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.version_mismatch.connect(_on_version_mismatch)
	if NetworkManager.USE_DEDICATED_SERVER:
		NetworkManager.server_room_created.connect(_on_room_created)
		NetworkManager.server_seated.connect(_on_seated)
		NetworkManager.server_lobby_update.connect(_on_lobby_update)
		NetworkManager.server_error.connect(_on_server_error)
	else:
		NetworkManager.player_connected.connect(_on_player_connected)
		NetworkManager.player_disconnected.connect(_on_player_disconnected)
		NetworkManager.version_verified_ok.connect(_refresh)
		NetworkManager.room_closed.connect(_on_room_closed)
	decks.changed.connect(_refresh)

	DecklistManager.clear_selections()

	start_button.visible = false
	copy_button.visible = false
	code_label.text = ""
	status_label.text = ""


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


func _on_host_pressed() -> void:
	SfxManager.play("ui_click")
	if NetworkManager.USE_DEDICATED_SERVER:
		if not await _ensure_connected():
			return
		NetworkManager.create_room(false, "")
		return

	_set_buttons_locked(true)
	_show_code("")
	status_label.text = tr("STR_ONLINE_CONNECTING_RELAY")

	var err := await NetworkManager.host_online()
	if err != OK:
		_open_lobby(tr("STR_ONLINE_RELAY_FAILED_FMT") % err)
		return

	_show_code(NetworkManager.get_game_code())

	# Register the already-selected deck now that we know we're the host
	_on_deck_selected(deck_select.current_selection)
	_refresh()


func _on_join_pressed() -> void:
	SfxManager.play("ui_click")
	var code := code_edit.text.strip_edges().to_upper()
	if code.is_empty():
		status_label.text = tr("STR_ONLINE_ENTER_CODE")
		return

	if NetworkManager.USE_DEDICATED_SERVER:
		if not await _ensure_connected():
			return
		NetworkManager.join_room(code)
		return

	_set_buttons_locked(true)
	_show_code("")
	status_label.text = tr("STR_ONLINE_CONNECTING_RELAY")

	_on_join_finished(await NetworkManager.join_online(code))


## A message newer than the join's own (connected, a refused deck, a version
## mismatch) stays.
func _on_join_finished(err: Error) -> void:
	var newer := status_label.text != tr("STR_ONLINE_CONNECTING_RELAY")
	if err != OK:
		_open_lobby(status_label.text if newer else tr("STR_ONLINE_CONNECT_FAILED_FMT") % err)
	elif not newer:
		status_label.text = tr("STR_ONLINE_CONNECTING_HOST")


func _on_deck_selected(deck_name: String) -> void:
	if deck_name.is_empty():
		return

	if NetworkManager.USE_DEDICATED_SERVER:
		if _seated:
			_deck_sent = true
			decks.pick(deck_name)
		return

	if NetworkManager.is_host() or (NetworkManager.is_multiplayer() and NetworkManager.opponent_connected):
		decks.pick(deck_name)


# --- Relay flow (host-client) ---

func _on_player_connected(_peer_id: int) -> void:
	if NetworkManager.is_host():
		_joiner_left_text = ""
		decks.opponent_joined()
	else:
		deck_select.set_header(tr("STR_DS_SELECT_YOUR_DECK"))
		_on_deck_selected(deck_select.current_selection)
	_refresh()


func _on_player_disconnected(_peer_id: int) -> void:
	if not host_button.disabled:
		return # out of the room already, and the lobby keeps saying why
	var message := tr("STR_LAN_OPPONENT_DISCONNECTED") if NetworkManager.version_verified \
			else tr("STR_LAN_OPPONENT_DIFFERENT_VERSION_FMT") % NetworkManager.GAME_VERSION
	if NetworkManager.is_host():
		_wait_for_the_next(message)
	else:
		_open_lobby(message)


## The host's own link closed, and the room with it, whoever was in it.
func _on_room_closed() -> void:
	NetworkManager.disconnect_game()
	_open_lobby(tr("STR_PUBLIC_CONNECTION_FAILED"))
	_show_code("")


## The host's joiner left and the room is still open: Host and Join stay
## locked, and `message` goes above what a waiting host reads.
func _wait_for_the_next(message: String) -> void:
	_joiner_left_text = message + "\n"
	decks.opponent_left()
	_refresh()


## Out of the room (or never in it), whatever the way: `message` says which,
## and Host and Join are open again.
func _open_lobby(message: String) -> void:
	decks.opponent_left()
	_set_buttons_locked(false)
	start_button.visible = false
	status_label.text = message


## The room's code to share, "" when there is no room of ours.
func _show_code(code: String) -> void:
	code_label.text = code
	copy_button.visible = not code.is_empty()


func _on_start_pressed() -> void:
	SfxManager.play("ui_click")
	if not _can_start():
		return
	NetworkManager.start_lan_game()


func _can_start() -> bool:
	return NetworkManager.is_host() and NetworkManager.opponent_connected \
			and NetworkManager.version_verified and decks.both_legal()


## The Start button (relay host) and the status line, from the connection and
## both decks.
func _refresh() -> void:
	start_button.visible = _can_start()
	start_button.disabled = not _can_start()
	if NetworkManager.mode == NetworkManager.Mode.ONLINE:
		_refresh_server_status()
	elif _can_start():
		decks.show_status(status_label, tr("STR_LAN_OPPONENT_DECK_READY"))
	elif NetworkManager.is_host():
		var waiting := not NetworkManager.opponent_connected
		decks.show_status(status_label, _joiner_left_text + tr("STR_ONLINE_SHARE_CODE") if waiting
				else tr("STR_LAN_OPPONENT_CONNECTED_HOST"), waiting)
	elif decks.own_state() == DeckCheck.State.NONE:
		decks.show_status(status_label, tr("STR_LAN_CONNECTED_SELECT_DECK"))
	else:
		decks.show_status(status_label, tr("STR_LAN_DECK_SENT_FMT") % deck_select.current_selection)


# --- Dedicated-server flow (symmetric) ---

## Connect the control-plane bridge (idempotent). Returns false on failure
## with the UI restored.
func _ensure_connected() -> bool:
	if NetworkManager.mode == NetworkManager.Mode.ONLINE and NetworkManager.server_peer != null:
		return true
	_set_buttons_locked(true)
	status_label.text = tr("STR_ONLINE_CONNECTING_RELAY")
	var err := await NetworkManager.connect_to_server()
	if err != OK:
		if not _version_mismatch_shown:
			status_label.text = tr("STR_ONLINE_RELAY_FAILED_FMT") % err
		_set_buttons_locked(false)
		return false
	return true


func _on_room_created(code: String) -> void:
	code_label.text = code
	copy_button.visible = true
	status_label.text = tr("STR_ONLINE_SHARE_CODE")


func _on_seated(_room: String, _player_id: int) -> void:
	_seated = true
	_on_deck_selected(deck_select.current_selection)
	if deck_select.current_selection.is_empty() and not copy_button.visible:
		# Joiner without a deck picked yet
		status_label.text = tr("STR_LAN_CONNECTED_SELECT_DECK")


func _on_lobby_update(info: Dictionary) -> void:
	decks.apply_server_lobby(info)


func _refresh_server_status() -> void:
	if not NetworkManager.opponent_connected:
		if _seated:
			decks.show_status(status_label, tr("STR_LAN_OPPONENT_DISCONNECTED") if _deck_sent
					else tr("STR_ONLINE_SHARE_CODE"), true)
	elif decks.own_state() == DeckCheck.State.NONE:
		decks.show_status(status_label, tr("STR_LAN_CONNECTED_SELECT_DECK"))
	elif decks.both_legal():
		decks.show_status(status_label, tr("STR_LAN_OPPONENT_DECK_READY"))
	else:
		decks.show_status(status_label, tr("STR_ONLINE_WAITING_OPPONENT_DECK"))


func _on_server_error(code: String) -> void:
	match code:
		"not_found":
			status_label.text = tr("STR_ONLINE_ROOM_NOT_FOUND")
			_set_buttons_locked(false)
		"full":
			status_label.text = tr("STR_ONLINE_ROOM_FULL")
			_set_buttons_locked(false)
		"version":
			pass # version_mismatch handler shows the message
		_:
			status_label.text = tr("STR_ONLINE_CONNECTION_FAILED_RETRY")
			_set_buttons_locked(false)


# --- Shared ---

func _on_connection_failed() -> void:
	_open_lobby(tr("STR_ONLINE_CONNECTION_FAILED_RETRY"))
	_show_code("")


func _on_version_mismatch(local_version: String, remote_version: String) -> void:
	_version_mismatch_shown = true
	_open_lobby(tr("STR_LAN_VERSION_MISMATCH_FMT") % [local_version, remote_version])
	_show_code("")


## Host, Join and the code field, locked while in a room. Entering one
## forgets an earlier version mismatch.
func _set_buttons_locked(locked: bool) -> void:
	_joiner_left_text = ""
	if locked:
		_version_mismatch_shown = false
	host_button.disabled = locked
	join_button.disabled = locked
	code_edit.editable = not locked


func _on_copy_pressed() -> void:
	SfxManager.play("ui_click")
	var code := code_label.text if NetworkManager.USE_DEDICATED_SERVER else NetworkManager.get_game_code()
	DisplayServer.clipboard_set(code)
	copy_button.text = tr("STR_COMMON_COPIED")
	await get_tree().create_timer(1.5).timeout
	copy_button.text = tr("STR_COMMON_COPY")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _on_back_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.disconnect_game()
	NetworkManager.change_scene("res://scenes/lobby/OnlinePlay.tscn")

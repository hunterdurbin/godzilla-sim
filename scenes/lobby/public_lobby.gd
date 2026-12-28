extends Control

## Public matchmaking lobby. Two backends, branched on
## NetworkManager.USE_DEDICATED_SERVER:
##
## Relay (default): host-client — creating registers the room in the relay's
## public list; the joiner sends their deck to the host and the HOST
## auto-starts once everything is verified.
##
## Dedicated server: symmetric — both players submit decks after seating and
## the SERVER starts the match. "Play vs Bot While You Wait" gates the room
## via BUSY/READY so a match can't start mid-bot-game.
##
## The match starts once both decks are legal in the room's format
## (LobbyDecks). In a room the deck pick is locked, except while this
## player's deck is refused: they pick another and stay in the room.

@onready var create_button: Button = $CenterContainer/VBoxContainer/ActionRow/CreateButton
@onready var refresh_button: Button = $CenterContainer/VBoxContainer/ActionRow/RefreshButton
@onready var play_bot_button: Button = $CenterContainer/VBoxContainer/ActionRow/PlayBotButton
@onready var status_label: Label = $CenterContainer/VBoxContainer/StatusLabel
@onready var queue_timer_label: Label = $CenterContainer/VBoxContainer/QueueTimerLabel
@onready var room_list: VBoxContainer = $CenterContainer/VBoxContainer/RoomScroll/RoomList
@onready var deck_select: VBoxContainer = $CenterContainer/VBoxContainer/SettingsRow/DeckSelect
@onready var mode_dropdown: OptionButton = $CenterContainer/VBoxContainer/SettingsRow/ModeSelect/ModeDropdown
@onready var back_button: Button = $CenterContainer/VBoxContainer/BackButton
@onready var decks: LobbyDecks = $LobbyDecks

var _version_mismatch_shown: bool = false
## Why the last joiner is gone, on a line of its own, "" from the next one on.
var _joiner_left_text: String = ""
var _is_hosting: bool = false
var _is_joining: bool = false
var _deck_valid: bool = false
var _validation_errors: Array[String] = []

var _queue_timer_active: bool = false
var _queue_start_msec: int = 0


func _ready() -> void:
	create_button.pressed.connect(_on_create_pressed)
	refresh_button.pressed.connect(_on_refresh_pressed)
	play_bot_button.pressed.connect(_on_play_bot_pressed)
	back_button.pressed.connect(_on_back_pressed)
	deck_select.deck_selected.connect(_on_deck_selected)
	GamepadHelper.push_focus_context(self, func() -> Control: return create_button)

	# Populate the format dropdown from the centralized list
	for gm in FormatValidator.FORMATS:
		mode_dropdown.add_item(tr(gm.label))
	var default_idx := 0
	for i in range(FormatValidator.FORMATS.size()):
		if FormatValidator.FORMATS[i]["id"] == GameSettings.default_format:
			default_idx = i
			break
	mode_dropdown.select(default_idx)
	mode_dropdown.item_selected.connect(_on_mode_selected)

	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.version_mismatch.connect(_on_version_mismatch)
	if NetworkManager.USE_DEDICATED_SERVER:
		NetworkManager.server_seated.connect(_on_seated)
		NetworkManager.server_lobby_update.connect(_on_lobby_update)
		NetworkManager.server_error.connect(_on_server_error)
	else:
		NetworkManager.player_connected.connect(_on_player_connected)
		NetworkManager.player_disconnected.connect(_on_player_disconnected)
		NetworkManager.version_verified_ok.connect(_refresh_room)
		NetworkManager.match_declined.connect(_on_match_declined)
		NetworkManager.room_closed.connect(_on_room_closed)

	decks.changed.connect(_refresh_room)

	# Detect re-entry from an in-lobby bot match: the connection and room
	# survive that scene change, so resume waiting without clearing the deck.
	var resuming: bool
	if NetworkManager.USE_DEDICATED_SERVER:
		resuming = NetworkManager.mode == NetworkManager.Mode.ONLINE \
			and NetworkManager.is_public_room \
			and not NetworkManager.get_game_code().is_empty()
	else:
		resuming = NetworkManager.is_public_room and NetworkManager.is_host() and DecklistManager.has_player_deck(0)
	if resuming:
		_resume_hosting_state()
		if not NetworkManager.USE_DEDICATED_SERVER and not NetworkManager.room_is_open():
			_on_room_closed() # during the bot game
			return
		if not NetworkManager.USE_DEDICATED_SERVER and NetworkManager.opponent_connected:
			# Opponent joined while we were in the bot game. Their initial deck
			# RPC was dropped (no listener), so ask them to re-send it now.
			decks.opponent_joined()
			_refresh_room()
			_request_client_deck()
		_fetch_rooms()
		return

	DecklistManager.clear_selections()

	# Require valid deck before Create/Join
	create_button.disabled = true
	status_label.text = tr("STR_PUBLIC_SELECT_DECK")

	# Check if a deck is already selected
	if not deck_select.current_selection.is_empty():
		_on_deck_selected(deck_select.current_selection)

	_fetch_rooms()


func _get_selected_format() -> String:
	return FormatValidator.FORMATS[mode_dropdown.selected].id


func _on_mode_selected(_index: int) -> void:
	if not _is_hosting and not _is_joining:
		_validate_current_deck()
		_update_action_buttons()
		_update_deck_status()
		_fetch_rooms()


func _validate_current_deck() -> void:
	if deck_select.current_selection.is_empty():
		_deck_valid = false
		_validation_errors = []
		return

	var data := DecklistManager.load_decklist(deck_select.current_selection)
	if data.is_empty():
		_deck_valid = false
		_validation_errors = [tr("STR_PUBLIC_DECK_LOAD_FAILED")]
		return

	_validation_errors = FormatValidator.validate(
		_get_selected_format(), data["monster"], data["main"])
	_deck_valid = _validation_errors.is_empty()


func _update_action_buttons() -> void:
	if _is_hosting or _is_joining:
		return
	create_button.disabled = not _deck_valid
	_set_join_buttons_disabled(not _deck_valid)


func _fetch_rooms() -> void:
	refresh_button.disabled = true

	_show_rooms(await NetworkManager.fetch_public_rooms(_get_selected_format()))


func _show_rooms(rooms: Array) -> void:
	refresh_button.disabled = _in_room()

	# Clear existing room entries
	for child in room_list.get_children():
		child.queue_free()

	if rooms.is_empty():
		if _deck_valid and not _is_hosting and not _is_joining:
			status_label.text = tr("STR_PUBLIC_NO_LOBBIES")
		return

	if not _is_hosting and not _is_joining:
		status_label.text = tr("STR_PUBLIC_LOBBIES_FOUND_FMT") % rooms.size()

	for room in rooms:
		var code: String = room.get("code", "")
		var host_name: String = room.get("name", code)
		var room_format: String = FormatValidator.normalize_format_id(room.get("mode", "rumble_west"))
		if code.is_empty():
			continue

		var format_label: String = FormatValidator.get_format_label(room_format)

		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 15)

		var label := Label.new()
		label.text = "%s  [%s]" % [ChatFilter.sanitize_name(host_name, code), format_label]
		label.add_theme_font_size_override("font_size", 18)
		row.add_child(label)

		var join_btn := Button.new()
		join_btn.text = tr("STR_PUBLIC_JOIN")
		join_btn.custom_minimum_size = Vector2(80, 36)
		join_btn.add_theme_font_size_override("font_size", 16)
		join_btn.disabled = not _deck_valid or _is_hosting or _is_joining
		join_btn.pressed.connect(_on_join_room.bind(code))
		row.add_child(join_btn)

		room_list.add_child(row)


func _on_refresh_pressed() -> void:
	SfxManager.play("ui_click")
	if _is_hosting or _is_joining:
		return
	_fetch_rooms()


func _on_create_pressed() -> void:
	SfxManager.play("ui_click")
	_lock_lobby_controls(true)
	_is_hosting = true
	status_label.text = tr("STR_PUBLIC_CREATING")

	if NetworkManager.USE_DEDICATED_SERVER:
		if not await _ensure_connected():
			_is_hosting = false
			_lock_lobby_controls(false)
			return
		NetworkManager.create_room(true, _get_selected_format())
		return

	_on_create_finished(await NetworkManager.host_public(_get_selected_format()))


func _on_create_finished(err: Error) -> void:
	if err != OK:
		_open_lobby(tr("STR_PUBLIC_CREATE_FAILED_FMT") % err)
		return

	play_bot_button.visible = true
	decks.pick(deck_select.current_selection)
	_start_queue_timer()


func _on_join_room(code: String) -> void:
	SfxManager.play("ui_click")
	if not _deck_valid:
		status_label.text = tr("STR_PUBLIC_DECK_INVALID_FORMAT")
		return
	_lock_lobby_controls(true)
	_is_joining = true
	status_label.text = tr("STR_PUBLIC_JOINING_FMT") % code

	if NetworkManager.USE_DEDICATED_SERVER:
		if not await _ensure_connected():
			_is_joining = false
			_lock_lobby_controls(false)
			_fetch_rooms()
			return
		NetworkManager.join_room(code)
		return

	var joining := status_label.text
	_on_join_finished(joining, await NetworkManager.join_online(code))


## `joining` is the message shown when the join began: a newer one (connected,
## a refused deck, a version mismatch) stays.
func _on_join_finished(joining: String, err: Error) -> void:
	var newer := status_label.text != joining
	if err != OK:
		_open_lobby(status_label.text if newer else tr("STR_PUBLIC_JOIN_FAILED_FMT") % err)
		if not newer:
			_fetch_rooms() # its own message would replace a newer one
	elif not newer:
		status_label.text = tr("STR_ONLINE_CONNECTING_HOST")


func _on_deck_selected(deck_name: String) -> void:
	if _in_room():
		# Locked in a room, but for replacing a refused deck
		if decks.own_refused() and not deck_name.is_empty():
			decks.pick(deck_name)
		return
	_validate_current_deck()
	_update_action_buttons()
	_update_deck_status()


func _update_deck_status() -> void:
	if deck_select.current_selection.is_empty():
		status_label.text = tr("STR_PUBLIC_SELECT_DECK")
	elif _deck_valid:
		status_label.text = tr("STR_PUBLIC_DECK_OK")
	else:
		status_label.text = tr("STR_PUBLIC_DECK_INVALID_FMT") % [
			FormatValidator.get_format_label(_get_selected_format()),
			_validation_errors[0]]


# --- Relay flow (host-client) ---

func _on_player_connected(_peer_id: int) -> void:
	if NetworkManager.is_host():
		_joiner_left_text = ""
		decks.opponent_joined()
		_refresh_room()
		# Host-initiated deck pull: avoids the case where the client RPCs the deck
		# while we're elsewhere (e.g. mid-bot-game) and the node isn't loaded.
		_request_client_deck()
	else:
		# Client: wait for host to request the deck — see _rpc_request_deck.
		status_label.text = tr("STR_PUBLIC_CONNECTED_WAITING")
		_start_queue_timer()


## The format dropdown shows the room's own format.
func _show_room_format() -> void:
	for i in FormatValidator.FORMATS.size():
		if FormatValidator.FORMATS[i]["id"] == NetworkManager.format:
			mode_dropdown.select(i)


func _on_player_disconnected(_peer_id: int) -> void:
	if not _in_room():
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


## The host's joiner left and the room is still open, listed again: the lobby
## stays as it was while waiting for the first one, `message` above its status.
func _wait_for_the_next(message: String) -> void:
	_joiner_left_text = message + "\n"
	decks.opponent_left()
	_refresh_room()


## Out of the room (or never in it), whatever the way: `message` says which,
## and Create, Join, the pick and the format are open again.
func _open_lobby(message: String) -> void:
	_is_hosting = false
	_is_joining = false
	_stop_queue_timer()
	decks.opponent_left()
	play_bot_button.visible = false
	_update_play_bot_button()
	_lock_lobby_controls(false)
	status_label.text = message


func _try_auto_start() -> void:
	if not NetworkManager.is_host():
		return
	if NetworkManager.opponent_connected and NetworkManager.version_verified and decks.both_legal():
		status_label.text = tr("STR_PUBLIC_STARTING_GAME")
		_stop_queue_timer()
		_start_match()


## Overridable: a unit test has no board to change to.
func _start_match() -> void:
	NetworkManager.start_lan_game()


## In a room: the status line, the deck pick (open only while our deck is
## refused) and the match's start, from the connection and both decks.
func _refresh_room() -> void:
	if not _in_room():
		return
	deck_select.set_disabled(not decks.own_refused())
	_update_play_bot_button()
	decks.show_status(status_label, _room_status())
	_try_auto_start()


## Play vs Bot is for waiting for an opponent. A relay host with one connected
## stays in the lobby: its LobbyDecks receives their deck. A dedicated
## server's room keeps the decks and holds START meanwhile (BUSY / READY).
func _update_play_bot_button() -> void:
	play_bot_button.disabled = decks.own_refused() \
			or (NetworkManager.is_host() and NetworkManager.opponent_connected)


## Creating, joining or in a room.
func _in_room() -> bool:
	return _is_hosting or _is_joining


func _room_status() -> String:
	if NetworkManager.mode == NetworkManager.Mode.ONLINE and NetworkManager.opponent_connected:
		return tr("STR_PUBLIC_OPPONENT_CONNECTED_STARTING") if decks.opponent_state() == DeckCheck.State.LEGAL \
				else tr("STR_ONLINE_WAITING_OPPONENT_DECK")
	if _is_joining:
		return tr("STR_PUBLIC_CONNECTED_WAITING")
	return tr("STR_PUBLIC_OPPONENT_CONNECTED_STARTING") if NetworkManager.opponent_connected \
			else _joiner_left_text + tr("STR_PUBLIC_LOBBY_CREATED")


func _on_match_declined() -> void:
	# Host kept their bot match — disconnect us from this lobby so we can find
	# another. The host's lobby stays alive on the relay and remains listed.
	NetworkManager.disconnect_game()
	_open_lobby(tr("STR_PUBLIC_HOST_DECLINED_MATCH"))
	# Defer auto-refresh so the decline message stays visible long enough to read.
	# _fetch_rooms() is async; once the HTTP response lands it overwrites status_label.
	await get_tree().create_timer(4.0).timeout
	if status_label.text == tr("STR_PUBLIC_HOST_DECLINED_MATCH"):
		_fetch_rooms()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_deck() -> void:
	# Host returned from a bot game and may have missed our initial deck send.
	# Re-send so the auto-start handshake can complete.
	if not NetworkManager.from_host_only(&"_rpc_request_deck"):
		return
	decks.pick(deck_select.current_selection)


func _request_client_deck() -> void:
	# Find the joined client's peer id from NetworkManager.peer_player_map.
	var client_peer := 0
	for peer_id in NetworkManager.peer_player_map.keys():
		if peer_id != multiplayer.get_unique_id():
			client_peer = peer_id
			break
	if client_peer != 0:
		_rpc_request_deck.rpc_id(client_peer)


# --- Dedicated-server flow (symmetric) ---

## Connect the control-plane bridge (idempotent). Returns false on failure.
func _ensure_connected() -> bool:
	if NetworkManager.mode == NetworkManager.Mode.ONLINE and NetworkManager.server_peer != null:
		return true
	status_label.text = tr("STR_ONLINE_CONNECTING_RELAY")
	var err := await NetworkManager.connect_to_server()
	if err != OK:
		if not _version_mismatch_shown:
			status_label.text = tr("STR_PUBLIC_CONNECTION_FAILED")
		return false
	return true


func _on_seated(_room: String, _player_id: int) -> void:
	play_bot_button.visible = _is_hosting
	decks.pick(deck_select.current_selection)
	_start_queue_timer()


func _on_lobby_update(info: Dictionary) -> void:
	decks.apply_server_lobby(info)


func _on_server_error(code: String) -> void:
	match code:
		"not_found":
			_open_lobby(tr("STR_ONLINE_ROOM_NOT_FOUND"))
		"full":
			_open_lobby(tr("STR_ONLINE_ROOM_FULL"))
		"version":
			return # version_mismatch handler shows the message
		_:
			_open_lobby(tr("STR_PUBLIC_CONNECTION_FAILED"))
	_fetch_rooms()


# --- Shared ---

func _on_connection_failed() -> void:
	_open_lobby(tr("STR_PUBLIC_CONNECTION_FAILED"))


func _on_version_mismatch(local_version: String, remote_version: String) -> void:
	_version_mismatch_shown = true
	_open_lobby(tr("STR_LAN_VERSION_MISMATCH_FMT") % [local_version, remote_version])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


func _on_back_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.disconnect_game()
	NetworkManager.change_scene("res://scenes/lobby/OnlinePlay.tscn")


## Locked from Create or Join on, while in a room. Entering one forgets an
## earlier version mismatch; opening the lobby judges the deck now shown.
func _lock_lobby_controls(locked: bool) -> void:
	_joiner_left_text = ""
	if locked:
		_version_mismatch_shown = false
	else:
		_validate_current_deck()
	create_button.disabled = locked or not _deck_valid
	refresh_button.disabled = locked
	_set_join_buttons_disabled(locked or not _deck_valid)
	deck_select.set_disabled(locked)
	mode_dropdown.disabled = locked
	if locked:
		mode_dropdown.get_popup().hide() # disabling leaves an open list open


func _set_join_buttons_disabled(disabled: bool) -> void:
	for child in room_list.get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is Button:
					sub.disabled = disabled


# --- Play vs Bot While Waiting ---

func _on_play_bot_pressed() -> void:
	SfxManager.play("ui_click")
	if not _is_hosting:
		return
	NetworkManager.enter_lobby_bot_game(GameSettings.bot_difficulty)
	NetworkManager.change_scene("res://scenes/board/GameBoard.tscn")


func _resume_hosting_state() -> void:
	_is_hosting = true
	_show_room_format()
	_lock_lobby_controls(true)
	play_bot_button.visible = true
	if NetworkManager.USE_DEDICATED_SERVER:
		_refresh_room() # the room holds our deck
	else:
		decks.pick(DecklistManager.get_player_deck_name(0))
	_start_queue_timer()


# --- Queue timer ---

func _start_queue_timer() -> void:
	if _queue_timer_active:
		return
	_queue_timer_active = true
	_queue_start_msec = Time.get_ticks_msec()
	queue_timer_label.visible = true
	_update_queue_timer_label()
	set_process(true)


func _stop_queue_timer() -> void:
	_queue_timer_active = false
	queue_timer_label.visible = false
	set_process(false)


func _process(_delta: float) -> void:
	if _queue_timer_active:
		_update_queue_timer_label()


func _update_queue_timer_label() -> void:
	var elapsed: int = int((Time.get_ticks_msec() - _queue_start_msec) / 1000.0)
	queue_timer_label.text = tr("STR_PUBLIC_QUEUE_TIMER_FMT") % [int(elapsed / 60.0), elapsed % 60]

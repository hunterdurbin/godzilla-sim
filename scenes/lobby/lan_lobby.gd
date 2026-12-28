extends Control

## LAN lobby: the host starts the match once both decks are legal
## (LobbyDecks). A LAN match has no format, so only the deck-building rules
## apply.

@onready var host_button: Button = $CenterContainer/VBoxContainer/HostPanel/HostButton
@onready var port_edit: LineEdit = $CenterContainer/VBoxContainer/HostPanel/PortEdit
@onready var join_button: Button = $CenterContainer/VBoxContainer/JoinPanel/JoinButton
@onready var ip_edit: LineEdit = $CenterContainer/VBoxContainer/JoinPanel/IpEdit
@onready var join_port_edit: LineEdit = $CenterContainer/VBoxContainer/JoinPanel/JoinPortEdit
@onready var status_label: Label = $CenterContainer/VBoxContainer/StatusLabel
@onready var deck_select: VBoxContainer = $CenterContainer/VBoxContainer/DeckSelect
@onready var start_button: Button = $CenterContainer/VBoxContainer/StartButton
@onready var back_button: Button = $CenterContainer/VBoxContainer/BackButton
@onready var decks: LobbyDecks = $LobbyDecks

## Where to join, shown while the host waits for a player.
var _hosting_text: String = ""
## Why the last joiner is gone, on a line of its own, "" from the next one on.
var _joiner_left_text: String = ""


func _ready() -> void:
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	start_button.pressed.connect(_on_start_pressed)
	back_button.pressed.connect(_on_back_pressed)
	deck_select.deck_selected.connect(_on_deck_selected)
	GamepadHelper.push_focus_context(self, func() -> Control: return host_button)

	NetworkManager.player_connected.connect(_on_player_connected)
	NetworkManager.player_disconnected.connect(_on_player_disconnected)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.version_mismatch.connect(_on_version_mismatch)
	NetworkManager.version_verified_ok.connect(_refresh)
	decks.changed.connect(_refresh)

	DecklistManager.clear_selections()

	start_button.visible = false
	status_label.text = ""

	# If a deck is already selected, keep it
	if not deck_select.current_selection.is_empty():
		_on_deck_selected(deck_select.current_selection)


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


func _on_host_pressed() -> void:
	SfxManager.play("ui_click")
	var port := int(port_edit.text) if port_edit.text.is_valid_int() else NetworkManager.DEFAULT_PORT
	var err := NetworkManager.host_game(port)
	if err != OK:
		status_label.text = tr("STR_LAN_HOST_FAILED_FMT") % port
		return

	_set_buttons_locked(true)

	_hosting_text = tr("STR_LAN_HOSTING_FMT") % [_get_local_ip(), port]
	# Register the already-selected deck now that we know we're the host
	_on_deck_selected(deck_select.current_selection)
	_refresh()


func _on_join_pressed() -> void:
	SfxManager.play("ui_click")
	var ip := ip_edit.text.strip_edges()
	if ip.is_empty():
		status_label.text = tr("STR_LAN_ENTER_IP")
		return

	var port := int(join_port_edit.text) if join_port_edit.text.is_valid_int() else NetworkManager.DEFAULT_PORT
	var err := NetworkManager.join_game(ip, port)
	if err != OK:
		status_label.text = tr("STR_LAN_CONNECT_FAILED")
		return

	_set_buttons_locked(true)
	status_label.text = tr("STR_LAN_CONNECTING_FMT") % [ip, port]


func _on_player_connected(_peer_id: int) -> void:
	if NetworkManager.is_host():
		_joiner_left_text = ""
		decks.opponent_joined()
	else:
		deck_select.set_header(tr("STR_DS_SELECT_YOUR_DECK"))
		# If the client already has a deck selected, send it now
		_on_deck_selected(deck_select.current_selection)
	_refresh()


func _on_player_disconnected(_peer_id: int) -> void:
	if not host_button.disabled:
		return # out of the room already, and the lobby keeps saying why
	var message := tr("STR_LAN_OPPONENT_DISCONNECTED") if NetworkManager.version_verified \
			else tr("STR_LAN_OPPONENT_DIFFERENT_VERSION_FMT") % NetworkManager.GAME_VERSION
	if NetworkManager.room_is_open():
		_wait_for_the_next(message)
	else:
		_open_lobby(message)


## The host's joiner left and the room is still open: Host and Join stay
## locked, and `message` goes above what a waiting host reads.
func _wait_for_the_next(message: String) -> void:
	_joiner_left_text = message + "\n"
	decks.opponent_left()
	_refresh()


func _on_connection_failed() -> void:
	_open_lobby(tr("STR_LAN_CONNECTION_FAILED_RETRY"))


func _on_version_mismatch(local_version: String, remote_version: String) -> void:
	_open_lobby(tr("STR_LAN_VERSION_MISMATCH_FMT") % [local_version, remote_version])


## Out of the room (or never in it), whatever the way: `message` says which,
## and Host and Join are open again.
func _open_lobby(message: String) -> void:
	decks.opponent_left()
	_set_buttons_locked(false)
	start_button.visible = false
	status_label.text = message


## Host, Join and their fields, locked while in a room.
func _set_buttons_locked(locked: bool) -> void:
	_joiner_left_text = ""
	host_button.disabled = locked
	join_button.disabled = locked
	ip_edit.editable = not locked
	join_port_edit.editable = not locked
	port_edit.editable = not locked


func _on_deck_selected(deck_name: String) -> void:
	if deck_name.is_empty():
		return
	if NetworkManager.is_host() or (NetworkManager.is_multiplayer() and NetworkManager.opponent_connected):
		decks.pick(deck_name)


func _on_start_pressed() -> void:
	SfxManager.play("ui_click")
	if not _can_start():
		return
	NetworkManager.start_lan_game()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _on_back_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.disconnect_game()
	NetworkManager.change_scene("res://scenes/menus/MainMenu.tscn")


func _can_start() -> bool:
	return NetworkManager.is_host() and NetworkManager.opponent_connected \
			and NetworkManager.version_verified and decks.both_legal()


## The Start button and the status line, from the connection and both decks.
func _refresh() -> void:
	start_button.visible = _can_start()
	start_button.disabled = not _can_start()
	if _can_start():
		decks.show_status(status_label, tr("STR_LAN_OPPONENT_DECK_READY"))
	elif NetworkManager.is_host():
		var waiting := not NetworkManager.opponent_connected
		decks.show_status(status_label,
				_joiner_left_text + _hosting_text if waiting else tr("STR_LAN_OPPONENT_CONNECTED_HOST"), waiting)
	elif decks.own_state() == DeckCheck.State.NONE:
		decks.show_status(status_label, tr("STR_LAN_CONNECTED_SELECT_DECK"))
	else:
		decks.show_status(status_label, tr("STR_LAN_DECK_SENT_FMT") % deck_select.current_selection)


func _get_local_ip() -> String:
	for addr in IP.get_local_addresses():
		# Prefer 192.168.x.x or 10.x.x.x LAN addresses
		if addr.begins_with("192.168.") or addr.begins_with("10."):
			return addr
	return "127.0.0.1"

extends Control

@onready var watch_replay_button: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/WatchReplayButton
@onready var load_game_button: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/LoadGameButton
@onready var load_game_online_button: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/LoadGameOnlineButton
@onready var game_logs_button: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/GameLogsButton
@onready var back_button: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/BackButton

var _online_load_popup: PopupPanel = null
var _online_load_status: Label = null
var _online_load_code_label: Label = null
var _online_load_copy_btn: Button = null
var _online_load_start_btn: Button = null
var _online_load_cancel_btn: Button = null
var _load_chosen_seat: int = 0


func _ready() -> void:
	watch_replay_button.pressed.connect(_on_watch_replay_pressed)
	load_game_button.pressed.connect(_on_load_game_pressed)
	load_game_online_button.pressed.connect(_on_load_game_online_pressed)
	game_logs_button.pressed.connect(_on_game_logs_pressed)
	back_button.pressed.connect(_on_back_pressed)
	GamepadHelper.push_focus_context(self, func() -> Control: return watch_replay_button)


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


func _unhandled_input(event: InputEvent) -> void:
	# Pad B (leading pad_cancel) / keyboard ESC goes back to the main menu.
	if event.is_action_pressed("pad_cancel") or event.is_action_pressed("ui_cancel"):
		if GamepadHelper.is_swallowed_cancel(event):
			get_viewport().set_input_as_handled()
			return
		if not GamepadHelper.is_top_context(self):
			return
		get_viewport().set_input_as_handled()
		GamepadHelper.swallow_cancel_twins()
		_on_back_pressed()


func _on_back_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene("res://scenes/menus/MainMenu.tscn")


func _on_watch_replay_pressed() -> void:
	SfxManager.play("ui_click")
	_show_saved_matches(SavedMatchKind.replays(), ReplayData.list_replays(), _launch_replay)


func _on_load_game_pressed() -> void:
	SfxManager.play("ui_click")
	_show_saved_matches(SavedMatchKind.saves(), GameSerializer.list_saves(), _load_save)


func _on_game_logs_pressed() -> void:
	SfxManager.play("ui_click")
	var logs := GameLogExport.list_logs()
	if logs.is_empty():
		_show_message(tr("STR_EXTRAS_NO_GAME_LOGS"))
		return
	_show_game_log_list(logs)


func _on_load_game_online_pressed() -> void:
	SfxManager.play("ui_click")
	_show_saved_matches(SavedMatchKind.saves_to_host(), GameSerializer.list_saves(), _host_save)


## Lists the `entries` the kind offers, or says there are none; `choose` takes
## the chosen entry.
func _show_saved_matches(kind: SavedMatchKind, entries: Array[Dictionary], choose: Callable) -> void:
	if kind.offered(entries).is_empty():
		_show_message(tr(kind.empty_key))
		return
	var list := SavedMatchList.new(kind, choose)
	list.emptied.connect(_show_message.bind(tr(kind.empty_key)))
	add_child(list)
	list.open(entries)


func _load_save(entry: Dictionary) -> void:
	# An All Together table seats its one human where the save says
	# (GameSerializer.human_seat_of_save): no seat to choose.
	if GameSerializer.is_all_together_save(entry):
		NetworkManager.local_player_id = int(entry.get("human_seat", LocalTableSetup.HUMAN_SEAT))
		_launch_load_game(entry["path"])
		return
	_show_player_choice_dialog(entry.get("player_names", ["?", "?"]), func(chosen_id: int):
		NetworkManager.local_player_id = chosen_id
		_launch_load_game(entry["path"])
	)


## Hosts a private online lobby with the save.
func _host_save(entry: Dictionary) -> void:
	_show_player_choice_dialog(entry.get("player_names", ["?", "?"]), func(chosen_id: int):
		_load_chosen_seat = chosen_id
		_host_online_with_save(entry["path"])
	)


func _host_online_with_save(save_path: String) -> void:
	var data := GameSerializer.load_save_file(save_path)
	if data.is_empty() or not AllTogetherSetup.can_open(data):
		_show_message(tr("STR_EXTRAS_LOAD_SAVE_FAILED"))
		return

	# Stage save data for the host GameBoard to pick up
	GameSerializer.pending_load = data

	_show_online_load_lobby()


func _show_online_load_lobby() -> void:
	var popup := PopupPanel.new()
	popup.exclusive = true
	popup.popup_window = false
	_online_load_popup = popup

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.12, 0.12, 0.15, 1.0)
	ps.border_color = Color(0.3, 0.3, 0.35, 1.0)
	ps.set_border_width_all(2)
	ps.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", ps)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 24)
	mg.add_theme_constant_override("margin_top", 24)
	mg.add_theme_constant_override("margin_right", 24)
	mg.add_theme_constant_override("margin_bottom", 24)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)

	var title := Label.new()
	title.text = tr("STR_EXTRAS_HOST_ONLINE_GAME")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.9, 0.7, 0.1, 1))
	vb.add_child(title)

	_online_load_status = Label.new()
	_online_load_status.text = tr("STR_ONLINE_CONNECTING_RELAY")
	_online_load_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_online_load_status.add_theme_font_size_override("font_size", 16)
	vb.add_child(_online_load_status)

	# Code display row
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 8)
	code_row.alignment = BoxContainer.ALIGNMENT_CENTER

	_online_load_code_label = Label.new()
	_online_load_code_label.text = ""
	_online_load_code_label.add_theme_font_size_override("font_size", 28)
	_online_load_code_label.add_theme_color_override("font_color", Color(0.3, 0.9, 0.3))
	code_row.add_child(_online_load_code_label)

	_online_load_copy_btn = Button.new()
	_online_load_copy_btn.text = tr("STR_COMMON_COPY")
	_online_load_copy_btn.custom_minimum_size = Vector2(70, 32)
	_online_load_copy_btn.add_theme_font_size_override("font_size", 14)
	_online_load_copy_btn.visible = false
	_online_load_copy_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		DisplayServer.clipboard_set(NetworkManager.get_game_code())
		_online_load_copy_btn.text = tr("STR_COMMON_COPIED")
		get_tree().create_timer(1.5).timeout.connect(func():
			if is_instance_valid(_online_load_copy_btn):
				_online_load_copy_btn.text = tr("STR_COMMON_COPY")
		)
	)
	code_row.add_child(_online_load_copy_btn)
	vb.add_child(code_row)

	_online_load_start_btn = Button.new()
	_online_load_start_btn.text = tr("STR_LOBBY_START")
	_online_load_start_btn.custom_minimum_size = Vector2(160, 40)
	_online_load_start_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_online_load_start_btn.add_theme_font_size_override("font_size", 18)
	_online_load_start_btn.visible = false
	_online_load_start_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		_cleanup_online_load_signals()
		popup.hide()
		NetworkManager.start_lan_game()
	)
	vb.add_child(_online_load_start_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = tr("STR_COMMON_CANCEL")
	cancel_btn.custom_minimum_size = Vector2(120, 36)
	cancel_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cancel_btn.add_theme_font_size_override("font_size", 16)
	cancel_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		_close_online_load_lobby()
	)
	vb.add_child(cancel_btn)
	_online_load_cancel_btn = cancel_btn

	mg.add_child(vb)
	panel.add_child(mg)
	popup.add_child(panel)
	add_child(popup)
	_wire_online_lobby_pad()
	GamepadHelper.register_modal(popup, func() -> Control: return _online_load_cancel_btn)
	# Cancel semantics, not just hide: an abandoned lobby must tear down the
	# hosting session (B-close mirrors the Cancel button exactly).
	_wire_pad_close(popup, _close_online_load_lobby)
	popup.popup_centered()

	# Start hosting
	_do_host_online_for_load()


## Abandon the hosting lobby: disconnect and drop the staged save.
func _close_online_load_lobby() -> void:
	_cleanup_online_load_signals()
	NetworkManager.disconnect_game()
	GameSerializer.pending_load = {}
	_online_load_popup.hide()


## Copy/Start flip visibility as the lobby progresses; hidden controls are
## skipped by wire_band_stack, so re-mesh on every flip.
func _wire_online_lobby_pad() -> void:
	if _online_load_popup == null or not is_instance_valid(_online_load_popup):
		return
	OverlayGridUtil.wire_band_stack([
		{"row": [_online_load_copy_btn] as Array[Control]},
		{"row": [_online_load_start_btn] as Array[Control]},
		{"row": [_online_load_cancel_btn] as Array[Control]},
	])
	# Hiding Start/Copy can kill the pad focus it held — fall back to Cancel.
	var focus_owner := GamepadHelper.gui_focus_owner()
	if GamepadHelper.is_using_gamepad() \
			and (focus_owner == null or not focus_owner.is_visible_in_tree()):
		GamepadHelper.refocus()


func _do_host_online_for_load() -> void:
	var popup := _online_load_popup
	var err := await NetworkManager.host_online()
	if err != OK:
		if popup.visible: # not cancelled meanwhile
			_end_online_load_wait(tr("STR_ONLINE_RELAY_FAILED_FMT") % err)
		return

	# Override host seat to the player's chosen seat
	NetworkManager.local_player_id = _load_chosen_seat
	NetworkManager.peer_player_map[1] = _load_chosen_seat

	_online_load_code_label.text = NetworkManager.get_game_code()
	_online_load_copy_btn.visible = true
	_online_load_status.text = tr("STR_EXTRAS_SHARE_CODE")
	_wire_online_lobby_pad()

	# Wait for opponent
	NetworkManager.player_connected.connect(_on_online_load_player_connected)
	NetworkManager.player_disconnected.connect(_on_online_load_player_disconnected)
	NetworkManager.version_mismatch.connect(_on_online_load_version_mismatch)
	NetworkManager.version_verified_ok.connect(_on_online_load_version_ok)
	NetworkManager.room_closed.connect(_on_online_load_room_closed)


func _on_online_load_player_connected(_peer_id: int) -> void:
	_online_load_status.text = tr("STR_EXTRAS_OPPONENT_CONNECTED_VERIFYING")


## The room is still open. One whose version never came is read as a
## different version, as in the lobbies (scenes/lobby/README.md § Which message).
func _on_online_load_player_disconnected(_peer_id: int) -> void:
	_online_load_status.text = tr("STR_EXTRAS_OPPONENT_DISCONNECTED_WAITING") if NetworkManager.version_verified \
			else tr("STR_LAN_OPPONENT_DIFFERENT_VERSION_FMT") % NetworkManager.GAME_VERSION \
			+ "\n" + tr("STR_EXTRAS_SHARE_CODE")
	_online_load_start_btn.visible = false
	_wire_online_lobby_pad()


## A joiner with another version (or one that never said its own):
## NetworkManager closes the room with it.
func _on_online_load_version_mismatch(local_ver: String, remote_ver: String) -> void:
	_end_online_load_wait(tr("STR_LAN_VERSION_MISMATCH_FMT") % [local_ver, remote_ver])


func _on_online_load_version_ok() -> void:
	_online_load_status.text = tr("STR_EXTRAS_OPPONENT_VERIFIED")
	_online_load_start_btn.visible = true
	_wire_online_lobby_pad()


## The host's own link closed, and the room with it.
func _on_online_load_room_closed() -> void:
	_end_online_load_wait(tr(NetworkManager.leave_closed_room()))


## The room is closed, or never opened, and `message` says why: the wait is
## over, and the save can be hosted again from the list.
func _end_online_load_wait(message: String) -> void:
	_close_online_load_lobby()
	_show_message(message)


func _cleanup_online_load_signals() -> void:
	if NetworkManager.player_connected.is_connected(_on_online_load_player_connected):
		NetworkManager.player_connected.disconnect(_on_online_load_player_connected)
	if NetworkManager.player_disconnected.is_connected(_on_online_load_player_disconnected):
		NetworkManager.player_disconnected.disconnect(_on_online_load_player_disconnected)
	if NetworkManager.version_mismatch.is_connected(_on_online_load_version_mismatch):
		NetworkManager.version_mismatch.disconnect(_on_online_load_version_mismatch)
	if NetworkManager.version_verified_ok.is_connected(_on_online_load_version_ok):
		NetworkManager.version_verified_ok.disconnect(_on_online_load_version_ok)
	if NetworkManager.room_closed.is_connected(_on_online_load_room_closed):
		NetworkManager.room_closed.disconnect(_on_online_load_room_closed)


func _show_message(text: String) -> void:
	var popup := PopupPanel.new()
	popup.exclusive = true
	popup.popup_window = false
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.12, 0.12, 0.15, 1.0)
	panel_style.border_color = Color(0.3, 0.3, 0.35, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", panel_style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)

	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 20)
	vbox.add_child(label)

	var ok_btn := Button.new()
	ok_btn.text = tr("STR_COMMON_OK")
	ok_btn.custom_minimum_size = Vector2(120, 40)
	ok_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok_btn.add_theme_font_size_override("font_size", 18)
	ok_btn.pressed.connect(func(): popup.hide())
	vbox.add_child(ok_btn)

	margin.add_child(vbox)
	panel.add_child(margin)
	popup.add_child(panel)
	add_child(popup)
	GamepadHelper.register_modal(popup)
	_wire_pad_close(popup)
	popup.popup_centered()


func _launch_replay(entry: Dictionary) -> void:
	var replay := ReplayData.load_from_file(entry["path"])
	if not replay:
		_show_message(tr("STR_EXTRAS_LOAD_REPLAY_FAILED"))
		return
	ReplayData.pending_replay = replay
	NetworkManager.change_scene("res://scenes/replay/ReplayViewer.tscn")


func _show_player_choice_dialog(names: Array, on_chosen: Callable) -> void:
	var popup := PopupPanel.new()
	popup.exclusive = true
	popup.popup_window = false
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.12, 0.12, 0.15, 1.0)
	panel_style.border_color = Color(0.3, 0.3, 0.35, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", panel_style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)

	var label := Label.new()
	label.text = tr("STR_EXTRAS_PLAY_AS_WHICH")
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 20)
	vbox.add_child(label)

	var p1_name: String = str(names[0]) if names.size() > 0 else tr("STR_EXTRAS_PLAYER_1")
	var p2_name: String = str(names[1]) if names.size() > 1 else tr("STR_EXTRAS_PLAYER_2")

	var p1_btn := Button.new()
	p1_btn.text = tr("STR_EXTRAS_PLAY_AS_P1_FMT") % p1_name
	p1_btn.custom_minimum_size = Vector2(0, 44)
	p1_btn.add_theme_font_size_override("font_size", 18)
	p1_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		popup.hide()
		on_chosen.call(0)
	)
	vbox.add_child(p1_btn)

	var p2_btn := Button.new()
	p2_btn.text = tr("STR_EXTRAS_PLAY_AS_P2_FMT") % p2_name
	p2_btn.custom_minimum_size = Vector2(0, 44)
	p2_btn.add_theme_font_size_override("font_size", 18)
	p2_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		popup.hide()
		on_chosen.call(1)
	)
	vbox.add_child(p2_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = tr("STR_COMMON_CANCEL")
	cancel_btn.custom_minimum_size = Vector2(120, 36)
	cancel_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cancel_btn.add_theme_font_size_override("font_size", 16)
	cancel_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		popup.hide()
	)
	vbox.add_child(cancel_btn)

	margin.add_child(vbox)
	panel.add_child(margin)
	popup.add_child(panel)
	add_child(popup)
	OverlayGridUtil.wire_band_stack([
		{"row": [p1_btn] as Array[Control]},
		{"row": [p2_btn] as Array[Control]},
		{"row": [cancel_btn] as Array[Control]},
	])
	GamepadHelper.register_modal(popup)
	_wire_pad_close(popup)
	popup.popup_centered()


func _launch_load_game(path: String) -> void:
	var data := GameSerializer.load_save_file(path)
	if data.is_empty() or not AllTogetherSetup.can_open(data):
		_show_message(tr("STR_EXTRAS_LOAD_SAVE_FAILED"))
		return
	_stage_load(data)
	NetworkManager.change_scene("res://scenes/board/GameBoard.tscn")


## Set the match `data` (a save) goes on as, for the GameBoard that opens next.
func _stage_load(data: Dictionary) -> void:
	print("[Load] Loading save: mode=%s, game_seed=%s" % [data.get("mode", "?"), data.get("game_seed", "MISSING")])
	GameSerializer.pending_load = data
	# Restore seed for deterministic RNG on load
	var saved_seed: int = int(data.get("game_seed", -1))
	if saved_seed > 0:
		NetworkManager.bot_seed = saved_seed
		print("[Load] Restored NetworkManager.bot_seed=%d" % saved_seed)
	# Set network mode based on saved game mode
	# (a lesson's preset board plays as SOLO: GameSerializer.load_mode)
	NetworkManager.mode = GameSerializer.load_mode(str(data.get("mode", "solo")), NetworkManager.Mode.SOLO)
	# An All Together save seats its table again, as the setup screen left it
	# (seats, per-seat bot difficulties, format): SessionConfig.from_singletons
	# reads it for the load and every rematch (local only, a Solo v Bot game).
	# A Head-to-head save seats none. A Solo v Bot save's bot goes on as it was.
	LocalTableSetup.apply_save(data)


func _show_game_log_list(logs: Array[Dictionary]) -> void:
	var popup := PopupPanel.new()
	popup.exclusive = true
	popup.popup_window = false

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.12, 0.12, 0.15, 1.0)
	panel_style.border_color = Color(0.3, 0.3, 0.35, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", panel_style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)

	var title := Label.new()
	title.text = tr("STR_EXTRAS_GAME_LOGS")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.9, 0.7, 0.1, 1))
	vbox.add_child(title)
	vbox.add_child(HSeparator.new())

	# Toolbar row
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)

	var open_folder_btn := Button.new()
	open_folder_btn.text = tr("STR_EXTRAS_OPEN_FOLDER")
	open_folder_btn.custom_minimum_size = Vector2(110, 32)
	open_folder_btn.add_theme_font_size_override("font_size", 14)
	open_folder_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		ExternalConfirm.open_folder(popup, GameLogExport.get_log_base_dir())
	)
	toolbar.add_child(open_folder_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)

	var count_label := Label.new()
	count_label.text = str(logs.size())
	count_label.add_theme_font_size_override("font_size", 14)
	count_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	toolbar.add_child(count_label)

	vbox.add_child(toolbar)

	# Scroll area
	var cancel_btn := Button.new()
	var row_list := PadRowList.new([open_folder_btn] as Array[Control], cancel_btn, 0)
	vbox.add_child(row_list)
	cancel_btn.text = tr("STR_COMMON_CANCEL")
	cancel_btn.custom_minimum_size = Vector2(200, 40)
	cancel_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cancel_btn.add_theme_font_size_override("font_size", 18)
	var close_list := func():
		SfxManager.play("ui_click")
		popup.hide()
		popup.queue_free()
	cancel_btn.pressed.connect(close_list)
	vbox.add_child(cancel_btn)

	margin.add_child(vbox)
	panel.add_child(margin)
	popup.add_child(panel)
	add_child(popup)
	var rows: Array[Control] = []
	for entry in logs:
		rows.append(_build_game_log_row(entry, popup))
	row_list.set_rows(rows)
	GamepadHelper.register_modal(popup, row_list.landing)
	# B is a real close (frees the popup), matching Cancel — unlike the View
	# flow, which only hides so the list can be re-shown.
	_wire_pad_close(popup, close_list)
	popup.popup_centered()


func _build_game_log_row(entry: Dictionary, list_popup: PopupPanel) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var name_label := Label.new()
	name_label.text = str(entry.get("filename", ""))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name_label)

	var date_label := Label.new()
	date_label.text = ReplayData.local_datetime_string_from_unix(float(entry.get("modified_unix", 0)))
	date_label.add_theme_font_size_override("font_size", 14)
	date_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	row.add_child(date_label)

	var view_btn := Button.new()
	view_btn.text = tr("STR_EXTRAS_VIEW")
	view_btn.custom_minimum_size = Vector2(80, 32)
	view_btn.add_theme_font_size_override("font_size", 14)
	view_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		# Only one exclusive child window is allowed per parent — hide the
		# list before opening the content popup; it is re-shown on close.
		list_popup.hide()
		_show_game_log_content(str(entry.get("path", "")), list_popup)
	)
	row.add_child(view_btn)

	return row


func _show_game_log_content(path: String, list_popup: PopupPanel) -> void:
	var popup := PopupPanel.new()
	popup.exclusive = true
	popup.popup_window = false
	popup.popup_hide.connect(func():
		popup.queue_free()
		GamepadHelper.register_modal(list_popup)
		list_popup.popup_centered()
	)

	var panel := PanelContainer.new()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.12, 0.12, 0.15, 1.0)
	panel_style.border_color = Color(0.3, 0.3, 0.35, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", panel_style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 24)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)

	var title := Label.new()
	title.text = path.get_file()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.9, 0.7, 0.1, 1))
	vbox.add_child(title)
	vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(720, 420)
	var text_label := Label.new()
	text_label.text = GameLogExport.load_log_text(path)
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label.add_theme_font_size_override("font_size", 14)
	scroll.add_child(text_label)
	vbox.add_child(scroll)

	var close_btn := Button.new()
	close_btn.text = tr("STR_COMMON_CANCEL")
	close_btn.custom_minimum_size = Vector2(200, 40)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.add_theme_font_size_override("font_size", 18)
	close_btn.pressed.connect(func(): SfxManager.play("ui_click"); popup.hide())
	vbox.add_child(close_btn)

	margin.add_child(vbox)
	panel.add_child(margin)
	popup.add_child(panel)
	add_child(popup)
	GamepadHelper.register_modal(popup)
	_wire_pad_close(popup)
	# The log text isn't focusable — scroll it with the dpad directly.
	popup.window_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_up"):
			popup.set_input_as_handled()
			scroll.scroll_vertical -= 60
		elif event.is_action_pressed("ui_down"):
			popup.set_input_as_handled()
			scroll.scroll_vertical += 60
	)
	popup.popup_centered()


## ---- Controller support ------------------------------------------------


## Pad B / ESC closes an embedded popup Window — acts on the LEADING
## pad_cancel and swallows the mirrored twins (GamepadHelper.wire_pad_close).
## `on_close` replaces the default hide() when Cancel carries extra teardown.
func _wire_pad_close(popup: Window, on_close := Callable()) -> void:
	GamepadHelper.wire_pad_close(popup, on_close)

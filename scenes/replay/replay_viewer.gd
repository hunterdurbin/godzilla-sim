extends Control

## Replay viewer: renders state snapshots with PlayerBoard.sync_to_state().
## Snapshots are captured per-interaction (every board state change), so
## stepping forward/back shows each card play, draw, etc. The CP and threat
## labels show the totals each snapshot recorded (ReplayData.totals_of), the
## printed ones in a replay recorded before them
## (hunterdurbin/godzilla-sim-issue-tracker#359).
##
## Head-to-head: seat 1's board mirrored on top, seat 0's below, both hands
## face up in their own panels, watched from seat 0. All Together
## (hunterdurbin/godzilla-sim-issue-tracker#346, part c of #235; spec Q252–Q255,
## Q259): watched from the recorder's seat (`ReplaySeats.recorder_seat`) and
## switched with the seat picker (one button per seat in the top bar); the
## watched seat's board at the bottom and every other seat's in a row above it
## (ReplayTableLayout, AllTogetherLayout's "Mix" layout); one hand panel,
## face up, showing the watched seat's hand and naming its seat (hidden
## information stays omniscient: switch seats to see another hand); the log
## reads "You" for the watched seat, whose turn banners take the "mine"
## accent; the standings (counter points out of 10, the counter opponent's
## VS, the isolated seats dimmed with their boards greyed out) from each
## snapshot (`ReplaySeats.standings`); Play From Here seats you in the
## watched seat at a full All Together save (`ReplaySeats.play_from_here_save`).
## Desktop only, as the All Together board.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
## The seat a Head-to-head replay is watched from: its boards'
## `viewer_seat` (seat 1's board is mirrored on top), not NetworkManager's
## seat (hunterdurbin/godzilla-sim-issue-tracker#286). An All Together
## replay opens from the recorder's seat (`_seat`).
const REPLAY_VIEWER_SEAT := 0
const ACTIVE_COLOR := Color(0.9, 0.7, 0.1, 1)
const INACTIVE_COLOR := Color(0.7, 0.7, 0.7, 1)
## Room between the hover preview's card and the log panel's edge.
const PREVIEW_MARGIN := 12.0

var _replay: ReplayData
var _snapshot_index: int = 0
## Snapshots whose log lines the log view already shows (0.._log_snapshot_end-1).
var _log_snapshot_end: int = 0
var _auto_playing: bool = false
var _auto_timer: float = 0.0

var player_board_scene: PackedScene = preload("res://scenes/board/PlayerBoard.tscn")
var log_outline_scene: PackedScene = preload("res://scenes/board/hud/LogOutlineOverlay.tscn")
var card_scene: PackedScene = preload("res://scenes/cards/Card.tscn")
## Each seat's PlayerBoard, by seat (index = player id), as
## GameBoard.player_boards (the FlightQueue finds them there). Rebuilt when
## the watched seat changes (`_build_boards`).
var player_boards: Array[Control] = []
## The seat the replay is watched from: every board's `viewer_seat`, the
## log's "You", the one hand panel's seat at an All Together table and the
## seat Play From Here seats you in. Seat 0 at Head-to-head.
var _seat: int = REPLAY_VIEWER_SEAT
## The All Together board's row (null at Head-to-head).
var _table_layout: ReplayTableLayout = null
## The All Together standings (null at Head-to-head), above the log.
var standings: StandingsPanel = null
## The All Together seat picker (null at Head-to-head), in the top bar.
var seat_picker: SeatPicker = null
## The seat picker's buttons by seat ([] at Head-to-head).
var seat_buttons: Array[Button] = []
## Every seat's name as shown (ReplaySeats.display_names), read once.
var _names: Array[String] = []
## Plays the snapshot's recorded card flights when a step shows it (ADR 0012,
## hunterdurbin/godzilla-sim-issue-tracker#239 rows 6, 14); a seek cancels
## whatever is flying and lands on the end state.
var _flights: FlightQueue
## Per seat, its hand panel as its hand's flight place (`_flight_place`;
## docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265).
var _hand_places: Array[HandPanelPlace] = []

# Deserialized player states for current snapshot (used by overlays)
var _player_states: Array = []  # Array of PlayerState

# Hand display
@onready var p1_hand_title: Label = $VBoxContainer/Content/RightPanel/P1HandPanel/P1HandVBox/P1HandTitle
@onready var p1_hand_grid: HBoxContainer = $VBoxContainer/Content/RightPanel/P1HandPanel/P1HandVBox/P1HandScroll/P1HandGrid
@onready var p1_hand_scroll: ScrollContainer = $VBoxContainer/Content/RightPanel/P1HandPanel/P1HandVBox/P1HandScroll
@onready var p2_hand_title: Label = $VBoxContainer/Content/RightPanel/P2HandPanel/P2HandVBox/P2HandTitle
@onready var p2_hand_grid: HBoxContainer = $VBoxContainer/Content/RightPanel/P2HandPanel/P2HandVBox/P2HandScroll/P2HandGrid
@onready var p2_hand_scroll: ScrollContainer = $VBoxContainer/Content/RightPanel/P2HandPanel/P2HandVBox/P2HandScroll
@onready var p1_hand_panel: PanelContainer = $VBoxContainer/Content/RightPanel/P1HandPanel
@onready var p2_hand_panel: PanelContainer = $VBoxContainer/Content/RightPanel/P2HandPanel

@onready var turn_label: Label = $VBoxContainer/TopBar/TurnLabel
@onready var exit_button: Button = $VBoxContainer/TopBar/ExitButton
@onready var board_column: VBoxContainer = $VBoxContainer/Content/BoardColumn
@onready var log_panel: PanelContainer = $VBoxContainer/Content/RightPanel/LogPanel
@onready var log_view: GameLogView = $VBoxContainer/Content/RightPanel/LogPanel/LogVBox/LogView
@onready var prev_turn_button: Button = $VBoxContainer/Controls/PrevTurnButton
@onready var prev_button: Button = $VBoxContainer/Controls/PrevButton
@onready var play_pause_button: Button = $VBoxContainer/Controls/PlayPauseButton
@onready var next_button: Button = $VBoxContainer/Controls/NextButton
@onready var next_turn_button: Button = $VBoxContainer/Controls/NextTurnButton
@onready var play_from_here_button: Button = $VBoxContainer/Controls/PlayFromHereButton
@onready var speed_slider: HSlider = $VBoxContainer/Controls/SpeedSlider
@onready var turn_slider: HSlider = $VBoxContainer/Controls/TurnSlider

const PHASE_KEYS := ["STR_RV_PHASE_START", "STR_RV_PHASE_MAIN", "STR_RV_PHASE_COUNTER", "STR_RV_PHASE_END"]

## The board's looking overlays, mounted here
## (hunterdurbin/godzilla-sim-issue-tracker#360 rows 21-24): one card list for
## every place (zone, strategy card, piles), the card zoom over it, and the
## hover preview over the log.
@onready var card_list: CardGridViewerUI = $CardListOverlay
@onready var card_zoom: CardZoomOverlayUI = $CardZoomOverlay
var hover_preview: HoverPreview

# Controller support
var _pad_hint_row: OverlayHintRow

# Log hover outline (hunterdurbin/godzilla-sim-issue-tracker#131): against the
# snapshot on screen (row H8).
var _log_outline: LogOutlineOverlay


func _ready() -> void:
	_replay = ReplayData.pending_replay
	ReplayData.pending_replay = null

	GamepadHelper.push_focus_context(self, _default_pad_focus)
	GamepadHelper.gamepad_detected.connect(_wire_pad_mesh)
	GamepadHelper.context_stack_changed.connect(_refresh_pad_hints)
	get_viewport().gui_focus_changed.connect(_on_gui_focus_changed)
	_setup_looking()

	if not _replay or _replay.snapshots.is_empty():
		turn_label.text = tr("STR_RV_NO_REPLAY_DATA")
		_build_pad_hint_row()
		_wire_pad_mesh()
		return

	_seat = ReplaySeats.recorder_seat(_replay)
	_names = ReplaySeats.display_names(_replay)
	_build_boards()

	_flights = FlightQueue.new()
	_flights.name = "FlightQueue"
	_build_hand_places()
	_flights.places = _flight_place
	add_child(_flights)
	# A long turn line (a name of 24 letters) is cut, not pushing the picker off.
	turn_label.clip_text = true
	turn_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if _replay.is_all_together():
		# One hand panel, the watched seat's; the standings take the other's place.
		p2_hand_panel.visible = false
		_build_standings()
		_build_seat_picker()
		board_column.resized.connect(_fit_table)
		_fit_table.call_deferred()

	# Set up turn slider
	turn_slider.max_value = _replay.snapshots.size() - 1
	turn_slider.value = 0
	turn_slider.value_changed.connect(_on_turn_slider_changed)

	# Connect controls
	exit_button.pressed.connect(_on_exit_pressed)
	prev_turn_button.pressed.connect(_on_prev_turn_pressed)
	prev_button.pressed.connect(_on_prev_pressed)
	next_button.pressed.connect(_on_next_pressed)
	next_turn_button.pressed.connect(_on_next_turn_pressed)
	play_pause_button.pressed.connect(_on_play_pause_pressed)
	play_from_here_button.pressed.connect(_on_play_from_here_pressed)
	if not _is_mode_offered(): # Off at every step, so it says why at every step.
		play_from_here_button.tooltip_text = tr(AllTogetherSetup.NOT_OFFERED_KEY)

	# Log chip hover previews; a Head-to-head replay names both players (no
	# "You"), an All Together one reads "You" for the watched seat; both name
	# hidden cards as hidden chips (hunterdurbin/godzilla-sim-issue-tracker#123 row 18).
	log_view.viewer_seat = _log_viewer_seat()
	log_view.names_hidden = true
	log_view.card_hovered.connect(_on_log_card_hovered)
	log_view.card_unhovered.connect(_hide_card_preview)
	_build_log_outline()


	# Version mismatch warning
	var current_version: String = ProjectSettings.get_setting("application/config/version", "")
	if not _replay.game_version.is_empty() and _replay.game_version != current_version:
		var warning := Label.new()
		warning.text = tr("STR_RV_VERSION_MISMATCH_FMT") % [_replay.game_version, current_version]
		warning.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2))
		warning.add_theme_font_size_override("font_size", 13)
		$VBoxContainer/TopBar.add_child(warning)
	# Set player names for log display (an All Together clash told apart)
	GameLog.player_names = _names.duplicate()

	# Controller hint row, hidden while an overlay (with its own) is open.
	_build_pad_hint_row()

	# Render first snapshot (meshes the pad focus graph at its end)
	_render_snapshot(0)


## Whether Play From Here may start at `snap`: a boundary snapshot (no
## effect pending); at an All Together table only where the build offers the
## mode (hunterdurbin/godzilla-sim-issue-tracker#406).
func can_play_from(snap: Dictionary) -> bool:
	return bool(snap.get("is_boundary", false)) \
			and _is_mode_offered()


## Whether this build offers the replay's mode: Head-to-head always.
func _is_mode_offered() -> bool:
	return AllTogetherSetup.is_offered() or not _replay.is_all_together()


## The watched seat (`_seat`).
func watched_seat() -> int:
	return _seat


## Watch the replay from `seat` (the seat picker; All Together only): its
## board at the bottom, its hand in the panel, "You" in the log; the step
## shown stays, drawn again with nothing flying.
func watch_seat(seat: int) -> void:
	if not _replay.is_all_together() or seat == _seat \
			or seat < 0 or seat >= ReplaySeats.seat_count(_replay):
		return
	_flights.clear()
	# Whatever was hovered or opened belonged to the old perspective.
	_hide_card_preview()
	card_zoom.hide_zoom()
	card_list.try_close()
	_seat = seat
	_build_boards()
	_build_hand_places()
	_fit_table.call_deferred()
	seat_picker.select(seat)
	log_view.viewer_seat = _log_viewer_seat()
	log_view.clear()
	_log_snapshot_end = 0
	_render_snapshot(_snapshot_index)


## The log's reader: no one at Head-to-head (both players named), the
## watched seat at an All Together table.
func _log_viewer_seat() -> int:
	return _seat if _replay.is_all_together() else GameLog.NO_VIEWER


## Every seat's PlayerBoard as the watched seat sees the table, its signals
## connected (`player_boards`), in place of any built before. Head-to-head:
## seat 1 mirrored on top, a divider, seat 0 below. All Together: the
## opponents' row (ReplayTableLayout) and the watched seat's board under it.
func _build_boards() -> void:
	for child in board_column.get_children():
		board_column.remove_child(child)
		child.queue_free()
	player_boards.clear()
	_table_layout = null
	if not _replay.is_all_together():
		var seat1_board := _new_board(1, true)
		board_column.add_child(seat1_board)
		var divider := ColorRect.new()
		divider.custom_minimum_size = Vector2(0, 2)
		divider.color = Color(0.5, 0.5, 0.6, 0.8)
		board_column.add_child(divider)
		var seat0_board := _new_board(0, false)
		board_column.add_child(seat0_board)
		player_boards.assign([seat0_board, seat1_board])
	else:
		for seat in range(ReplaySeats.seat_count(_replay)):
			player_boards.append(_new_board(seat, seat != _seat))
		_table_layout = ReplayTableLayout.build(board_column, player_boards, _seat)
	for pboard in player_boards:
		_connect_board_signals(pboard)


func _new_board(seat: int, mirrored: bool) -> Control:
	var pboard: Control = player_board_scene.instantiate()
	pboard.name = "Player%dBoard" % (seat + 1)
	pboard.player_id = seat
	pboard.viewer_seat = _seat
	pboard.is_mirrored = mirrored
	pboard.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return pboard


## The All Together row sized for the board column now.
func _fit_table() -> void:
	if _table_layout != null:
		_table_layout.fit(board_column.size)


## Per seat, its hand's flight place (`_flight_place`): each Head-to-head
## seat's own panel; at an All Together table the one panel for the watched
## seat and no row for the others (their hand cards land with no flight).
func _build_hand_places() -> void:
	if not _replay.is_all_together():
		_hand_places.assign([HandPanelPlace.new(p1_hand_grid, REPLAY_VIEWER_SEAT == 0),
				HandPanelPlace.new(p2_hand_grid, REPLAY_VIEWER_SEAT == 1)])
		return
	_hand_places.clear()
	for seat in range(ReplaySeats.seat_count(_replay)):
		_hand_places.append(HandPanelPlace.new(p1_hand_grid if seat == _seat else null, seat == _seat))


## The seat picker in the top bar, before Exit, the watched seat's down.
func _build_seat_picker() -> void:
	seat_picker = SeatPicker.new()
	seat_picker.build(_names, _seat)
	seat_buttons = seat_picker.buttons
	seat_picker.seat_picked.connect(_on_seat_picked)
	var top_bar := $VBoxContainer/TopBar as HBoxContainer
	top_bar.add_child(seat_picker)
	top_bar.move_child(seat_picker, exit_button.get_index())


func _on_seat_picked(seat: int) -> void:
	SfxManager.play("ui_click")
	watch_seat(seat)
	# The rebuilt hand rows re-meshed; the cursor stays on the picker.
	if GamepadHelper.is_using_gamepad() and seat < seat_buttons.size():
		seat_buttons[seat].grab_focus()


## The standings panel above the log (StandingsPanel, as the board's).
func _build_standings() -> void:
	standings = StandingsPanel.new()
	standings.build(ReplaySeats.seat_count(_replay))
	log_panel.get_parent().add_child(standings)
	log_panel.get_parent().move_child(standings, log_panel.get_index())


## The standings and the greyed-out boards at `snap` (ReplaySeats.standings):
## ▶ the turn seat (* the first player), the counter points out of the 10
## that win (AT-3.2.1), the counter opponent's VS (AT-5.4.1) and every
## isolated seat dimmed, its board greyed out (AT-5.4.2). The watched
## seat's name is marked ●.
func _refresh_standings(snap: Dictionary) -> void:
	var entries := ReplaySeats.standings(_replay, snap)
	for entry: Dictionary in entries:
		var seat: int = entry["seat"]
		if seat == _seat:
			entry["name"] = "● " + str(entry["name"])
		var pboard := board_for(seat) as PlayerBoardScript
		if pboard != null:
			pboard.set_isolated(entry["isolated"])
	standings.show_standings(entries)


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)
	if GamepadHelper.gamepad_detected.is_connected(_wire_pad_mesh):
		GamepadHelper.gamepad_detected.disconnect(_wire_pad_mesh)
	if GamepadHelper.context_stack_changed.is_connected(_refresh_pad_hints):
		GamepadHelper.context_stack_changed.disconnect(_refresh_pad_hints)
	if get_viewport().gui_focus_changed.is_connected(_on_gui_focus_changed):
		get_viewport().gui_focus_changed.disconnect(_on_gui_focus_changed)


func _default_pad_focus() -> Control:
	if not _replay or _replay.snapshots.is_empty():
		return exit_button
	return play_pause_button


func _connect_board_signals(board: Control) -> void:
	board.card_preview_requested.connect(_show_card_preview)
	board.card_preview_cleared.connect(_hide_card_preview)
	board.zone_slot_clicked.connect(_on_zone_clicked)
	board.zone_slot_right_clicked.connect(_on_zone_right_clicked)
	board.strategy_slot_clicked.connect(_on_strategy_clicked)
	board.strategy_slot_right_clicked.connect(_on_strategy_right_clicked)
	board.discard_clicked.connect(_on_discard_clicked)
	board.deck_clicked.connect(_on_deck_clicked)
	board.monster_deck_clicked.connect(_on_monster_deck_clicked)


func _process(delta: float) -> void:
	if not _auto_playing:
		return
	if _flights.is_busy():
		return # let the step's cards land before the next one
	_auto_timer += delta
	# Slider left=slow, right=fast; invert to get interval
	var interval: float = speed_slider.max_value - speed_slider.value + speed_slider.min_value
	if _auto_timer >= interval:
		_auto_timer = 0.0
		if _snapshot_index < _replay.snapshots.size() - 1:
			_render_snapshot(_snapshot_index + 1, true)
			turn_slider.set_value_no_signal(float(_snapshot_index))
		else:
			_auto_playing = false
			play_pause_button.text = tr("STR_RV_PLAY")


## Show snapshot `index`. `with_flights`: a one-step play (Next, auto-play)
## flies the cards the snapshot's flights moved; every other call is a seek
## and shows the end state with nothing flying.
func _render_snapshot(index: int, with_flights: bool = false) -> void:
	# A seek (or the next step) lands anything still flying before the state
	# applies: no half-flown card, no held pile count.
	_flights.clear()
	_snapshot_index = index
	var snap: Dictionary = _replay.snapshots[index]
	var total_steps: int = _replay.snapshots.size()

	# Build turn label: step N / total — Turn X — Phase — Player
	var turn_num: int = snap.get("turn_number", 0)
	var current_pid: int = snap.get("current_player_id", 0)
	var phase_idx: int = snap.get("phase", 0)
	var phase_name: String = tr(PHASE_KEYS[phase_idx]) if phase_idx < PHASE_KEYS.size() else "?"
	var player_name: String = _replay.player_names[current_pid] if current_pid < _replay.player_names.size() else "?"
	turn_label.text = tr("STR_RV_TURN_LABEL_FMT") % [index + 1, total_steps, turn_num, phase_name, player_name]

	# Indicate final snapshot
	if index == total_steps - 1 and _replay.winner_id >= 0:
		var winner_name: String = _replay.player_names[_replay.winner_id] if _replay.winner_id < _replay.player_names.size() else "?"
		turn_label.text += tr("STR_RV_GAME_OVER_FMT") % winner_name

	# Deserialize player states and sync boards
	var players_data: Array = snap.get("players", [])
	_player_states.clear()
	var pad_focus := _captured_hand_focus()
	if players_data.size() >= player_boards.size():
		for seat in range(player_boards.size()):
			_player_states.append(GameSerializer.deserialize_to_player_state(players_data[seat]))
		for pboard in player_boards:
			pboard.reset_visuals()
		for seat in range(player_boards.size()):
			board_for(seat).sync_to_state(_player_states[seat], ReplayData.totals_of(snap, seat))

		# Where this step's flights leaving a hand take off: the hand panels
		# as the step before showed them.
		for hand in _hand_places:
			if with_flights:
				hand.remember()
			else:
				hand.forget()
		if _replay.is_all_together():
			_sync_watched_hand(current_pid)
			_table_layout.set_turn(current_pid)
			_refresh_standings(snap)
		else:
			# Sync hand displays
			var p1_name: String = _replay.player_names[0] if _replay.player_names.size() > 0 else "P1"
			var p2_name: String = _replay.player_names[1] if _replay.player_names.size() > 1 else "P2"
			var ps0: PlayerState = _player_states[0]
			var ps1: PlayerState = _player_states[1]
			_sync_hand_display(p1_hand_grid, p1_hand_title, ps0.hand,
					tr("STR_RV_HAND_TITLE_FMT") % [p1_name, ps0.hand.size()])
			_sync_hand_display(p2_hand_grid, p2_hand_title, ps1.hand,
					tr("STR_RV_HAND_TITLE_FMT") % [p2_name, ps1.hand.size()])

			# Highlight active player's hand title
			p1_hand_title.add_theme_color_override("font_color", ACTIVE_COLOR if current_pid == 0 else INACTIVE_COLOR)
			p2_hand_title.add_theme_color_override("font_color", ACTIVE_COLOR if current_pid == 1 else INACTIVE_COLOR)

	# Display accumulated log lines up to (and including) this snapshot:
	# stepping forward appends the new snapshots' lines (the log is
	# append-only); stepping back rebuilds.
	var from_snapshot := _log_snapshot_end
	if index + 1 < _log_snapshot_end:
		log_view.clear()
		from_snapshot = 0
	var lines: Array = []
	for i in range(from_snapshot, index + 1):
		lines.append_array(_replay.snapshots[i].get("log_lines", []))
	log_view.append_all(lines)
	_log_snapshot_end = index + 1

	# Update button states
	prev_button.disabled = index <= 0
	prev_turn_button.disabled = index <= 0
	next_button.disabled = index >= total_steps - 1
	next_turn_button.disabled = index >= total_steps - 1
	play_from_here_button.disabled = not can_play_from(snap)

	# The hand rows were rebuilt — re-mesh and put the pad cursor back.
	_wire_pad_mesh()
	_restore_hand_focus(pad_focus)

	# Queued after the boards and hands show this snapshot: a flight hides its
	# landing cards and holds its piles' counts. A replay recorded before
	# flights existed has none.
	if with_flights:
		for flight in ReplayData.flights_of(snap):
			_flights.enqueue(flight)


# --- Hand display ---

## The flight place at `loc` (FlightQueue.places): a seat's hand panel, else
## its board's place; null off the board (a token's `from`).
func _flight_place(loc: Dictionary) -> FlightPlace:
	var seat := LogPlace.side_of(loc)
	if seat < 0 or seat >= player_boards.size():
		return null
	if LogPlace.area_of(loc) == LogPlace.AREA_HAND:
		return _hand_places[seat]
	return (player_boards[seat] as PlayerBoardScript).flight_place(LogPlace.area_of(loc), LogPlace.index_of(loc))


## The one hand panel at an All Together table: the watched seat's hand,
## its title naming the seat, gold on that seat's turn.
func _sync_watched_hand(turn_seat: int) -> void:
	var ps: PlayerState = _player_states[_seat]
	_sync_hand_display(p1_hand_grid, p1_hand_title, ps.hand, tr("STR_RV_SEAT_HAND_TITLE_FMT")
			.replace("{SEAT}", str(_seat + 1)).replace("{NAME}", _names[_seat])
			.replace("{N}", str(ps.hand.size())))
	p1_hand_title.add_theme_color_override("font_color", ACTIVE_COLOR if turn_seat == _seat else INACTIVE_COLOR)


## `hand_cards` in `grid`, `title` reading `title_text`.
func _sync_hand_display(grid: HBoxContainer, title: Label, hand_cards: Array, title_text: String) -> void:
	# Clear existing cards
	for child in grid.get_children():
		child.queue_free()

	title.text = title_text

	for card_data in hand_cards:
		var card: Control = card_scene.instantiate()
		card.set_card_data_dict(card_data)
		card.drag_enabled = false
		card.is_selectable = false
		card.hover_scale = 1.0
		card.hover_lift = 0.0
		card.custom_minimum_size = Vector2(80, 112)
		card.card_right_clicked.connect(_on_hand_card_right_clicked)
		card.card_hover_started.connect(_on_hand_card_hover_started)
		card.card_hover_ended.connect(_on_hand_card_hover_ended)
		grid.add_child(card)
		# Pad focus mirrors hover: preview + keep the card in view. Y zooms
		# via card.gd's focused pad_inspect → card_right_clicked path.
		GamepadHelper.make_pad_focusable(card)
		card.focus_entered.connect(_on_hand_card_focus_entered.bind(card, grid))
		card.focus_exited.connect(_on_hand_card_hover_ended.bind(card))


func _on_hand_card_focus_entered(card: Control, grid: HBoxContainer) -> void:
	var scroll := p1_hand_scroll if grid == p1_hand_grid else p2_hand_scroll
	scroll.ensure_control_visible(card)
	_on_hand_card_hover_started(card)


func _on_hand_card_right_clicked(card: Control) -> void:
	if "card_data" in card and not card.card_data.is_empty():
		_show_card_zoom(card.card_data)


func _on_hand_card_hover_started(card: Control) -> void:
	if "card_data" in card and not card.card_data.is_empty():
		_show_card_preview(card.card_data)


func _on_hand_card_hover_ended(_card: Control) -> void:
	_hide_card_preview()


# --- Looking ---

func _setup_looking() -> void:
	hover_preview = HoverPreview.new(card_scene)
	hover_preview.area = _preview_area
	hover_preview.z_index = BoardZ.REPLAY_PREVIEW
	add_child(hover_preview)
	card_list.zoom_request = _show_card_zoom
	card_zoom.on_hidden = _on_card_zoom_hidden
	# Focus context only: nothing focusable inside, so focus stays on the
	# card behind the dim and handle_input swallows the pad's moves.
	GamepadHelper.register_modal(card_zoom, func() -> Control: return null)


## The hover preview's place, upright or sideways: over the log.
func _preview_area(_sideways: bool) -> Rect2:
	var rect := log_panel.get_global_rect().grow(-PREVIEW_MARGIN)
	rect.position -= global_position
	return rect


## Badges stay hidden: a replay knows only printed values
## (hunterdurbin/godzilla-sim-issue-tracker#359).
func _show_card_preview(data: Dictionary, _play_cost_modifier: int = 0, _power_preview: int = 0) -> void:
	hover_preview.show_card(data)


func _hide_card_preview() -> void:
	hover_preview.hide()


## No modifier entries, so the zoom's modifier panel stays hidden
## (hunterdurbin/godzilla-sim-issue-tracker#359).
func _show_card_zoom(card_data: Dictionary, _play_cost_modifier: int = 0) -> void:
	if not card_data.is_empty():
		card_zoom.show_card(card_data)


## As on the board: no press held before the zoom fires after it.
func _on_card_zoom_hidden() -> void:
	for pboard in player_boards:
		for slot in (pboard as PlayerBoardScript).zone_slots:
			slot.reset_input_state()


# --- Board signal handlers: a left click lists a place, a right click zooms
# its top card, as on the board (row 22) ---

func _on_zone_clicked(zone_num: int, pid: int) -> void:
	_list_place(pid, BoardIntent.PLACE_ZONE, zone_num - 1,
			tr("STR_RV_ZONE_STACK_TITLE_FMT") % [_player_name(pid), zone_num])


func _on_zone_right_clicked(zone_num: int, pid: int) -> void:
	_zoom_place(pid, BoardIntent.PLACE_ZONE, zone_num - 1)


func _on_strategy_clicked(strategy_idx: int, pid: int) -> void:
	_list_place(pid, BoardIntent.PLACE_STRATEGY, strategy_idx,
			tr("STR_RV_STRATEGY_STACK_TITLE_FMT") % [_player_name(pid), strategy_idx + 1])


func _on_strategy_right_clicked(strategy_idx: int, pid: int) -> void:
	_zoom_place(pid, BoardIntent.PLACE_STRATEGY, strategy_idx)


func _on_discard_clicked(pid: int) -> void:
	# Under the board's own title: it names the player and counts the monsters.
	var content := _place_content(pid, BoardIntent.PLACE_DISCARD, -1)
	if content != null:
		card_list.show_cards(content.cards, content.header, true)


func _on_monster_deck_clicked(pid: int) -> void:
	_list_place(pid, BoardIntent.PLACE_MONSTER_DECK, -1,
			tr("STR_RV_MONSTER_DECK_TITLE_FMT") % _player_name(pid))


## The main deck is the replay's own: the live board never shows it, so
## PlaceContent has no such place.
func _on_deck_clicked(pid: int) -> void:
	if pid < _player_states.size():
		var state: PlayerState = _player_states[pid]
		_show_card_list(state.main_deck.duplicate(true),
				tr("STR_RV_MAIN_DECK_TITLE_FMT") % _player_name(pid), true)


## List the cards at `place` (PlaceContent, as the board does) under the
## replay's own `title`, which names the player; an empty zone or strategy
## slot lists nothing.
func _list_place(pid: int, place: StringName, index: int, title: String) -> void:
	var content := _place_content(pid, place, index)
	if content != null:
		_show_card_list(content.cards, title, place == BoardIntent.PLACE_MONSTER_DECK)


func _zoom_place(pid: int, place: StringName, index: int) -> void:
	var content := _place_content(pid, place, index)
	if content != null:
		_show_card_zoom(content.cards[0])


func _place_content(pid: int, place: StringName, index: int) -> PlaceContent:
	return PlaceContent.of(_player_states[pid], place, index) if pid < _player_states.size() else null


func _show_card_list(cards: Array, title: String, offers_stacked: bool) -> void:
	card_list.show_cards(cards, tr("STR_RV_GALLERY_TITLE_FMT") % [title, cards.size()], offers_stacked)


func _player_name(pid: int) -> String:
	return _replay.player_names[pid] if pid < _replay.player_names.size() else "P%d" % (pid + 1)


# --- Log hover ---

func _build_log_outline() -> void:
	## Above the boards and hand panels, below the card list and the zoom
	## (BoardZ); ignores the mouse.
	_log_outline = log_outline_scene.instantiate() as LogOutlineOverlay
	# Under a hover (BoardZ.REPLAY_LOG_OUTLINE): the scene's LOG_OUTLINE is the board's.
	_log_outline.z_index = BoardZ.REPLAY_LOG_OUTLINE
	add_child(_log_outline)
	_log_outline.players_provider = func() -> Array: return _player_states
	_log_outline.rect_provider = _log_outline_rects
	log_view.log_targets_changed.connect(_log_outline.show_targets)


func _log_outline_rects(loc: Dictionary, card: bool) -> Array[Rect2]:
	var side := LogPlace.side_of(loc)
	if LogPlace.area_of(loc) == LogPlace.AREA_HAND:
		var panel := _hand_panel_of(side)
		# The replay shows a hand face up in its panel; at an All Together
		# table only the watched seat's.
		var rects: Array[Rect2] = []
		if panel != null:
			rects.append(panel.get_global_rect())
		return rects
	return LogOutlineOverlay.board_rects(player_boards, loc, card)


## The panel showing `seat`'s hand, or null for a hand no panel shows.
func _hand_panel_of(seat: int) -> PanelContainer:
	if _replay.is_all_together():
		return p1_hand_panel if seat == _seat else null
	if seat == 0:
		return p1_hand_panel
	return p2_hand_panel if seat == 1 else null


## `seat`'s PlayerBoard (`player_boards`), or null for a seat the replay
## does not have.
func board_for(seat: int) -> Control:
	return player_boards[seat] if seat >= 0 and seat < player_boards.size() else null


func _on_log_card_hovered(card_id: String) -> void:
	var data: Dictionary = CardData.get_card_by_id(card_id)
	if not data.is_empty():
		_show_card_preview(data)


# --- Input handling (Escape dismissal) ---

func _input(event: InputEvent) -> void:
	# B / Esc closes the zoom, then the card list. Act on the LEADING press;
	# its mirrored twins are swallowed so they can't fall through to the list
	# or the exit below.
	if (card_zoom.visible or card_list.visible) and GamepadHelper.is_cancel_press(event):
		if not GamepadHelper.is_swallowed_cancel(event):
			GamepadHelper.swallow_cancel_twins()
			if card_zoom.visible:
				card_zoom.hide_zoom()
			else:
				card_list.try_close()
		get_viewport().set_input_as_handled()
		return
	# The zoom's pinch / pan / magnify / badge toggle / click to close.
	if card_zoom.handle_input(event):
		get_viewport().set_input_as_handled()
		return

	# Keyboard shortcuts for navigation
	if not _replay or _replay.snapshots.is_empty():
		return
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_RIGHT:
				if event.shift_pressed:
					_on_next_turn_pressed()
				else:
					_on_next_pressed()
				get_viewport().set_input_as_handled()
			KEY_LEFT:
				if event.shift_pressed:
					_on_prev_turn_pressed()
				else:
					_on_prev_pressed()
				get_viewport().set_input_as_handled()
			KEY_SPACE:
				if not event.echo:
					_on_play_pause_pressed()
				get_viewport().set_input_as_handled()
			KEY_UP:
				speed_slider.value = minf(speed_slider.max_value, speed_slider.value + speed_slider.step)
				get_viewport().set_input_as_handled()
			KEY_DOWN:
				speed_slider.value = maxf(speed_slider.min_value, speed_slider.value - speed_slider.step)
				get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# Pad B (leading pad_cancel) / Escape at screen level exits to Extras.
	# The overlay dismissals in _input mark their press handled and swallow
	# the twins, so this only fires bare.
	if event.is_action_pressed("pad_cancel") or event.is_action_pressed("ui_cancel"):
		if GamepadHelper.is_swallowed_cancel(event):
			get_viewport().set_input_as_handled()
			return
		if not GamepadHelper.is_top_context(self):
			return
		get_viewport().set_input_as_handled()
		GamepadHelper.swallow_cancel_twins()
		_on_exit_pressed()
		return
	if not _replay or _replay.snapshots.is_empty() \
			or not GamepadHelper.is_top_context(self):
		return
	# Bumpers step one snapshot (LB back, RB forward); triggers jump a whole
	# turn (LT back, RT forward) — the pad twin of the transport buttons.
	if event.is_action_pressed("pad_focus_log"):
		get_viewport().set_input_as_handled()
		_on_prev_pressed()
	elif event.is_action_pressed("pad_focus_tracker"):
		get_viewport().set_input_as_handled()
		_on_next_pressed()
	elif event.is_action_pressed("pad_play_card_rage"):
		get_viewport().set_input_as_handled()
		_on_prev_turn_pressed()
	elif event.is_action_pressed("pad_play_card_invasion"):
		get_viewport().set_input_as_handled()
		_on_next_turn_pressed()


# --- Controller support ---

## Focus mesh over the static chrome and the (rebuilt-per-snapshot) hand
## rows. Sliders consume ←/→ for their value, so each gets its OWN band —
## sharing the transport row would make everything right of a slider
## unreachable (↑/↓ is the only way off one).
func _wire_pad_mesh() -> void:
	if not GamepadHelper.is_using_gamepad():
		return
	var top_row: Array[Control] = []
	top_row.assign(seat_buttons)
	top_row.append(exit_button)
	OverlayGridUtil.wire_band_stack([
		{"row": top_row},
		{"row": _hand_cards(p2_hand_grid)},
		{"row": _hand_cards(p1_hand_grid)},
		{"row": [prev_turn_button, prev_button, play_pause_button, next_button,
				next_turn_button, play_from_here_button] as Array[Control]},
		{"row": [speed_slider] as Array[Control]},
		{"row": [turn_slider] as Array[Control]},
	])


func _hand_cards(grid: HBoxContainer) -> Array[Control]:
	var cards: Array[Control] = []
	for child in grid.get_children():
		if child is Control and not child.is_queued_for_deletion():
			cards.append(child)
	return cards


## (grid, index) of the pad focus if it sits in a hand row — the card nodes
## are freed on every snapshot render, so remember the position, not the node.
func _captured_hand_focus() -> Dictionary:
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner == null:
		return {}
	for grid in [p1_hand_grid, p2_hand_grid]:
		var idx := _hand_cards(grid).find(focus_owner)
		if idx >= 0:
			return {"grid": grid, "index": idx}
	return {}


func _restore_hand_focus(captured: Dictionary) -> void:
	if captured.is_empty() or not GamepadHelper.is_using_gamepad():
		return
	(func() -> void:
		var cards := _hand_cards(captured["grid"])
		if cards.is_empty():
			# Hand emptied — fall back to the transport row.
			if play_pause_button.is_visible_in_tree():
				play_pause_button.grab_focus()
			return
		cards[clampi(int(captured["index"]), 0, cards.size() - 1)].grab_focus()
	).call_deferred()


func _build_pad_hint_row() -> void:
	_pad_hint_row = OverlayHintRow.new()
	_pad_hint_row.z_index = BoardZ.PAD_HINT_ROW
	add_child(_pad_hint_row)
	# Margin 56 clears the transport row that spans the bottom edge.
	_pad_hint_row.set_anchors_and_offsets_preset(
			Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 56)
	_pad_hint_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pad_hint_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_refresh_pad_hints()


func _on_gui_focus_changed(_control: Control) -> void:
	_refresh_pad_hints()


## The bare screen's hints; none while an overlay is open (it shows its own)
## or another modal is on top.
func _refresh_pad_hints() -> void:
	if _pad_hint_row == null:
		return
	if not GamepadHelper.is_top_context(self):
		_pad_hint_row.set_hints([])
		return
	var ctx := {"area": "chrome"}
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner != null:
		if focus_owner.get_parent() == p1_hand_grid \
				or focus_owner.get_parent() == p2_hand_grid:
			ctx["area"] = "card"
		elif focus_owner is HSlider:
			ctx["area"] = "slider"
	var hints: Array[Dictionary] = []
	for h in ReplayViewerPadHints.compute(ctx):
		var hint := {"action": h["action"], "text": tr(h["text_key"])}
		if h.has("action2"):
			hint["action2"] = h["action2"]
		hints.append(hint)
	_pad_hint_row.set_hints(hints)


# --- Navigation ---

func _on_prev_pressed() -> void:
	SfxManager.play("ui_click")
	if _snapshot_index > 0:
		_render_snapshot(_snapshot_index - 1)
		turn_slider.set_value_no_signal(float(_snapshot_index))


func _on_next_pressed() -> void:
	SfxManager.play("ui_click")
	if _snapshot_index < _replay.snapshots.size() - 1:
		_render_snapshot(_snapshot_index + 1, true)
		turn_slider.set_value_no_signal(float(_snapshot_index))


func _on_prev_turn_pressed() -> void:
	SfxManager.play("ui_click")
	if _snapshot_index <= 0:
		return
	var current_turn: int = _replay.snapshots[_snapshot_index].get("turn_number", 0)
	# Walk backward to find the first snapshot of the previous turn
	var target := _snapshot_index - 1
	while target > 0 and _replay.snapshots[target].get("turn_number", 0) == current_turn:
		target -= 1
	_render_snapshot(target)
	turn_slider.set_value_no_signal(float(_snapshot_index))


func _on_next_turn_pressed() -> void:
	SfxManager.play("ui_click")
	var max_idx: int = _replay.snapshots.size() - 1
	if _snapshot_index >= max_idx:
		return
	var current_turn: int = _replay.snapshots[_snapshot_index].get("turn_number", 0)
	# Walk forward to find the first snapshot of the next turn
	var target := _snapshot_index + 1
	while target < max_idx and _replay.snapshots[target].get("turn_number", 0) == current_turn:
		target += 1
	_render_snapshot(target)
	turn_slider.set_value_no_signal(float(_snapshot_index))


func _on_play_pause_pressed() -> void:
	SfxManager.play("ui_click")
	_auto_playing = not _auto_playing
	play_pause_button.text = tr("STR_RV_PAUSE") if _auto_playing else tr("STR_RV_PLAY")
	_auto_timer = 0.0


func _on_turn_slider_changed(value: float) -> void:
	var idx := int(value)
	if idx != _snapshot_index:
		_render_snapshot(idx)


func _on_play_from_here_pressed() -> void:
	SfxManager.play("ui_click")
	var snap: Dictionary = _replay.snapshots[_snapshot_index]
	if not can_play_from(snap):
		return
	# A save of the current snapshot + replay metadata; at an All Together
	# table a full one, you in the watched seat and every other seat a bot.
	# The seat you leave (the recorder's) plays at the menu's bot difficulty.
	var data := ReplaySeats.play_from_here_save(_replay, snap, _seat,
			BotConfig.difficulty_at_table(NetworkManager.bot_difficulty, true))
	NetworkManager.mode = NetworkManager.Mode.SOLO
	# Seats the table again (Solo v Bot) or clears a stale one (Head-to-head).
	LocalTableSetup.apply_save(data)
	NetworkManager.local_player_id = _seat
	GameSerializer.pending_load = data
	NetworkManager.change_scene("res://scenes/board/GameBoard.tscn")


func _on_exit_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene("res://scenes/menus/Extras.tscn")

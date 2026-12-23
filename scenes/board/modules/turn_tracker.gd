class_name TurnTrackerModule
extends Node

## Turn/phase tracker concern for the game board: the phase + sub-phase label
## grid, the queued/animated tracker transitions, and the per-player auto
## setting toggles that live on those labels (clicking a phase/sub-phase
## label toggles its auto setting).
##
## Subscribes itself to TurnManager phase/turn signals on session_started for
## the tracker concern only — game_board.gd keeps its own handlers for the
## sync/broadcast/stats concerns. Binding happens inside start_host_session's
## emit, which runs BEFORE the board connects its own handlers, so
## current_sub_phase is always updated before the board's broadcast fires.
##
## Node references are captured once at _ready — the mobile layout may later
## reparent the TurnTracker container, which doesn't invalidate them.
##
## All Together (`build_table`; hunterdurbin/godzilla-sim-issue-tracker#233)
## swaps the two-seat columns for one column of the turn seat's phases, and
## adds `standings`: a row per seat in seat order (clockwise: the turn
## order) with its counter points
## (AT-3.2, AT-5.4.3) and, in a counter phase, the counter opponent marked
## (AT-5.4.1). The module also greys out the isolated players' boards
## (PlayerBoard.set_isolated, AT-5.4.2; hunterdurbin/godzilla-sim-issue-tracker#211
## row 16). Head-to-head never builds them: the scene's tracker as it is.

## A phase transition (the pause before the tracker moves to a new phase)
## started or ended: a source of the board's PresentationGate
## (hunterdurbin/godzilla-sim-issue-tracker#256).
signal transition_busy_changed(busy: bool)

const PHASE_TRANSITION_DELAY: float = 0.0

const SETTING_KEYS: Array[String] = [
	"auto_draw", "auto_phase_advance", "auto_discard_strategies",
	"auto_reset_rage", "auto_counter_check", "auto_advance",
	"confirm_main_phase_pass",
]

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

# All Together (build_table; hunterdurbin/godzilla-sim-issue-tracker#233).
## A wired label of the All Together column: it toggles the acting seat's
## setting (`_label_seat`).
const TABLE_SEAT := -2
const STANDINGS_WIDTH := 210.0
const STANDING_FONT := 12
const STANDING_SMALL_FONT := 10
const ACTIVE_COLOR := Color(1.0, 0.9, 0.3, 1.0)
const INACTIVE_PHASE_COLOR := Color(0.4, 0.4, 0.5, 1.0)
const INACTIVE_SUB_COLOR := Color(0.35, 0.35, 0.4, 1.0)
const NAME_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const DIM_NAME_COLOR := Color(0.6, 0.6, 0.7, 1.0)
const ISOLATED_NAME_COLOR := Color(0.4, 0.4, 0.45, 1.0)
const COUNTER_OPPONENT_COLOR := Color(1.0, 0.45, 0.35, 1.0)


## One seat's row of the All Together standings (`refresh_table`).
class StandingRow extends RefCounted:
	var marker: Label
	var seat_name: Label
	var tag: Label
	var points: Label

var _board: Node
var _session: GameSession
var _table: TableView

var current_sub_phase: int = 0

# Per-player auto settings (initialized from GameSettings, toggled
# independently). Read by the confirmation flow as
# `GameBoard.turn_tracker.player_settings[seat]`.
var player_settings: Array[Dictionary] = []
var _setting_labels: Dictionary = {} # setting_name -> Array[Label]
var _wired_labels: Array[Label] = [] # every clickable label, wiring order

# Tracker transition queue
var _tracker_queue: Array[Dictionary] = []
var _tracker_draining: bool = false
var _tracker_last_phase: int = -1
var _tracker_last_player: int = -1

# Set by the board before a save-load resume so the first tracker apply never
# toasts (the turn-number check below already covers saves past turn 1; this
# also covers a save made on turn 1).
var suppress_first_toast: bool = false

# Label references [player_id][phase_index] (resolved at _ready)
var headers: Array = []
var _phases: Array = []
var _subs: Array = []
var _turn_label: Label
var _tracker_root: Control
var _collapsed: bool = false

# All Together (build_table): the standings panel AllTogetherLayout places
# under the log (null at Head-to-head), its rows by seat, and the
# turn seat's phase column (header, phases, sub-phases as `_phases[0]`'s).
var standings: PanelContainer = null
var _standing_rows: Array[StandingRow] = []
var _table_header: Label = null
var _table_phases: Array[Label] = []
## Per phase, its sub-phase labels.
var _table_subs: Array[Array] = []


func _ready() -> void:
	_board = get_parent()
	_table = BoardModule.find_table(self)
	var session_node := _board.get_node_or_null("GameSession")
	if session_node == null:
		push_error("[TurnTracker] No GameSession sibling — tracker will not bind.")
		return
	_session = session_node
	_session.session_started.connect(_bind_session)
	_session.match_reset.connect(_on_match_reset)

	var t := _board.get_node("VBoxContainer/BoardArea/RightSpacer/TurnTracker")
	_tracker_root = t
	headers = [t.get_node("P1Header"), t.get_node("P2Header")]
	_turn_label = _board.get_node("VBoxContainer/BoardArea/RightSpacer/TurnLabelMargin/TurnLabel")
	_phases = []
	_subs = []
	for p in ["P1", "P2"]:
		_phases.append([
			t.get_node(p + "Start"), t.get_node(p + "Main"),
			t.get_node(p + "Counter"), t.get_node(p + "End"),
		])
		_subs.append([
			[t.get_node(p + "StartEffects"), t.get_node(p + "StartDraw"),
			 t.get_node(p + "StartDiscard"), t.get_node(p + "StartReset")],
			[t.get_node(p + "MainEffects"), t.get_node(p + "MainActions")],
			[t.get_node(p + "CounterEffects"), t.get_node(p + "CounterCheck")],
			[t.get_node(p + "EndEffects"), t.get_node(p + "EndAdvance"),
			 t.get_node(p + "EndRefill")],
		])


func _bind_session() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: tracker updates arrive via the state broadcast
	BoardModule.connect_once(tm.phase_started, _on_phase_started)
	BoardModule.connect_once(tm.sub_phase_changed, _on_sub_phase_changed)
	BoardModule.connect_once(tm.turn_started, _on_turn_started)
	BoardModule.connect_once(tm.phase_ended, _on_phase_ended)
	BoardModule.connect_once(tm.events.counter_opponent_chosen, _on_counter_opponent_chosen)
	BoardModule.connect_once(tm.events.counter_points_scored, _on_counter_points_scored)
	BoardModule.connect_once(tm.game_ended, _on_game_ended)


func _on_phase_started(phase: CardEnums.GamePhase) -> void:
	current_sub_phase = 0
	queue_phase(_session.game_state.current_player_id, phase, 0)


func _on_sub_phase_changed(sub_index: int) -> void:
	current_sub_phase = sub_index
	queue_phase(
		_session.game_state.current_player_id,
		_session.game_state.current_phase,
		sub_index)


func _on_turn_started(_player_id: int) -> void:
	current_sub_phase = 0


## The counter phase ended (its isolation with it, AT-5.4.2), the counter
## opponent was just chosen or someone scored: the standings and the
## greyed-out boards follow.
func _on_phase_ended(_phase: CardEnums.GamePhase) -> void:
	refresh_table()


func _on_counter_opponent_chosen(_turn_player_id: int, _opponent_id: int) -> void:
	refresh_table()


func _on_counter_points_scored(_player_id: int, _points: int, _total: int) -> void:
	refresh_table()


## The match ended, a counter-point victory in mid counter phase too: the
## game over clears the counter opponent (TurnManager._on_game_over), so
## nobody stays greyed out.
func _on_game_ended(_winner_id: int, _reason_key: String) -> void:
	refresh_table()


## Collapse the phase list to just the turn chip (the TurnLabel line) while
## a prompt panel occupies the right edge. No-op on mobile, where the whole
## tracker column is hidden by the mobile layout.
func set_collapsed(on: bool) -> void:
	if _board.mobile.is_mobile_layout:
		on = false
	if on == _collapsed:
		return
	_collapsed = on
	if _tracker_root:
		_tracker_root.visible = not on
	_refresh_turn_label()


## True while the phase list is collapsed to the turn chip.
func is_collapsed() -> bool:
	return _collapsed


## The TurnLabel line as shown ("" before it resolves).
func turn_label_text() -> String:
	return _turn_label.text if _turn_label != null else ""


## Update the TurnLabel line: plain turn number normally, a compact
## "Turn N · Phase" chip while collapsed (so the phase stays visible).
func _refresh_turn_label(phase_hint: int = -1) -> void:
	if _turn_label == null:
		return
	var turn_num: int = _session.match.turn_number()
	if _collapsed:
		var phase_idx: int = phase_hint
		if phase_idx < 0:
			phase_idx = _tracker_last_phase if _tracker_last_phase >= 0 else int(_session.match.phase())
		var phase_name := CardEnums.phase_to_string(phase_idx as CardEnums.GamePhase)
		_turn_label.text = tr("STR_GB_TURN_CHIP_FMT").replace("{N}", str(turn_num)).replace("{PHASE}", phase_name)
	else:
		_turn_label.text = tr("STR_GB_TURN_FMT").replace("{N}", str(turn_num))


## A rematch (the session's match_reset): the queue and the indicator start
## afresh.
func _on_match_reset() -> void:
	current_sub_phase = 0
	_tracker_queue.clear()
	_tracker_draining = false
	_tracker_last_phase = -1
	_tracker_last_player = -1
	apply_turn_tracker(0, CardEnums.GamePhase.START, 0)


## Write each seat's name into its header (the names changed: a hosted
## match prepared, a remote player's name landed, a client got the host's).
## The next apply adds the first-player marker back.
func show_player_names() -> void:
	for i in range(headers.size()):
		headers[i].text = GameLog.player_name(i)
	refresh_table()


## Queue a tracker move to `player_id`'s `phase` / `sub_phase` (a host's
## phase signals; a client's applied state, GameBoardClientPort).
func queue_phase(player_id: int, phase: CardEnums.GamePhase, sub_phase: int = 0) -> void:
	var phase_int := int(phase)
	# Collapse: if last queued entry has same player+phase, just update its sub_phase
	if _tracker_queue.size() > 0:
		var last := _tracker_queue[_tracker_queue.size() - 1]
		if last.player_id == player_id and last.phase == phase_int:
			last.sub_phase = sub_phase
			return
	_tracker_queue.append({"player_id": player_id, "phase": phase_int, "sub_phase": sub_phase})
	if not _tracker_draining:
		_drain_tracker_queue()


func _drain_tracker_queue() -> void:
	_tracker_draining = true
	while _tracker_queue.size() > 0:
		var entry := _tracker_queue[0]
		_tracker_queue.remove_at(0)
		var first_apply := _tracker_last_player < 0
		var player_changed: bool = entry.player_id != _tracker_last_player
		var phase_changed: bool = _tracker_last_phase >= 0 and (entry.phase != _tracker_last_phase or entry.player_id != _tracker_last_player)
		_tracker_last_phase = entry.phase
		_tracker_last_player = entry.player_id
		if phase_changed:
			transition_busy_changed.emit(true)
			await get_tree().create_timer(PHASE_TRANSITION_DELAY).timeout
			transition_busy_changed.emit(false)
		apply_turn_tracker(entry.player_id, entry.phase as CardEnums.GamePhase, entry.sub_phase)
		if player_changed:
			_maybe_show_turn_toast(entry.player_id, first_apply)
	_tracker_draining = false


func apply_turn_tracker(player_id: int, phase: CardEnums.GamePhase, sub_phase: int = 0) -> void:
	# Update turn number label (chip form while collapsed)
	_refresh_turn_label(int(phase))
	var phase_idx := int(phase)
	if standings != null:
		_apply_table_phases(player_id, phase_idx, sub_phase)
	else:
		_apply_head_to_head_phases(player_id, phase_idx, sub_phase)

	# Update compact mobile phase indicator
	if _board.mobile.is_mobile_layout:
		var phase_name := CardEnums.phase_to_string(phase)
		var pname := GameLog.player_name(player_id)
		_board.mobile.set_phase_text(tr("STR_GB_TURN_HEADER_FMT").replace("{N}", str(_session.match.turn_number())).replace("{PLAYER}", pname).replace("{PHASE}", phase_name))

	# Active-turn playmat glow. Boards are looked up by seat regardless of
	# visual position, so glow-by-pid survives the local-player reordering.
	var glow_on := indicator_applies(player_id, GameSettings.turn_outline_mode)
	for seat in range(_board.player_boards.size()):
		_board.player_boards[seat].set_active_glow(glow_on and player_id == seat)
	refresh_table()


## The two Head-to-head columns: each seat's name (the first player's
## marked), its phases with their stops, the turn seat's phase and
## sub-phase now lit.
func _apply_head_to_head_phases(player_id: int, phase_idx: int, sub_phase: int) -> void:
	for pid in range(headers.size()):
		var first_marker := "* " if pid == _session.first_player_id else "  "
		headers[pid].text = first_marker + GameLog.player_name(pid)
		headers[pid].add_theme_color_override(
			"font_color", NAME_COLOR if pid == player_id else DIM_NAME_COLOR)
		for i in range(4):
			var is_active_phase := pid == player_id and i == phase_idx
			var label: Label = _phases[pid][i]
			label.add_theme_color_override("font_color", ACTIVE_COLOR if is_active_phase else INACTIVE_PHASE_COLOR)
			var show_stop: bool = not _table.is_remote(pid) and not is_setting_auto("auto_phase_advance", pid)
			var auto_indicator := "● " if show_stop else "  "
			label.text = ("► " if is_active_phase else "  ") + auto_indicator + CardEnums.phase_to_string(i as CardEnums.GamePhase)
			var subs: Array = _subs[pid][i]
			for si in range(subs.size()):
				var sub_label: Label = subs[si]
				var is_active_sub := is_active_phase and si == sub_phase
				sub_label.add_theme_color_override("font_color", ACTIVE_COLOR if is_active_sub else INACTIVE_SUB_COLOR)


## Whether a turn indicator configured with `mode` (a
## GameSettings.IndicatorMode) shows for `pid`'s turn. "Own turn" is a seat
## a person plays at this screen (TableView.is_played_here), so in hotseat
## every seat's turn is one's own and "opponent's turn only" shows nothing
## there; a bot's, a lesson script's or a remote seat's turn is the
## opponent's (hunterdurbin/godzilla-sim-issue-tracker#284).
func indicator_applies(pid: int, mode: int) -> bool:
	match mode:
		GameSettings.IndicatorMode.OWN_TURN:
			return _table.is_played_here(pid)
		GameSettings.IndicatorMode.OPPONENT_TURN:
			return not _table.is_played_here(pid)
		GameSettings.IndicatorMode.BOTH:
			return true
		_:
			return false


## The turn toast's text for `pid`'s turn: "YOUR TURN" for a seat a person
## plays here (every seat in hotseat), else "OPPONENT'S TURN".
func turn_toast_text(pid: int) -> String:
	if _table.is_played_here(pid):
		return tr("STR_GB_YOUR_TURN")
	return tr("STR_GB_OPPONENT_TURN")


## Brief center-screen announcement on a real turn change. `first_apply` is
## the tracker's very first entry after (re)start: a genuine game start
## (turn 1) should toast, but a save-load resume or reconnect resync landing
## mid-game must not.
func _maybe_show_turn_toast(pid: int, first_apply: bool) -> void:
	if first_apply:
		var was_suppressed := suppress_first_toast
		suppress_first_toast = false
		if was_suppressed or _session.match.turn_number() > 1:
			return
	if not indicator_applies(pid, GameSettings.turn_alert_mode):
		return
	var toast: Node = _board.get_node_or_null("TurnToast")
	if toast == null:
		return
	toast.show_turn_toast(turn_toast_text(pid))


# --- Per-player auto setting toggles (live on the tracker labels) ---

## Wire setting toggles onto the tracker labels. Called from the board's
## _ready after the multiplayer identity flags are set (the wiring skips the
## remote player's labels in multiplayer).
func setup_settings_toggles() -> void:
	# Initialize per-player settings from GameSettings defaults
	for pid in range(2):
		var d := {}
		for key in SETTING_KEYS:
			d[key] = GameSettings.get(key)
		player_settings.append(d)

	var mappings: Array[Array] = _setting_mappings()

	for pid in range(2):
		# In multiplayer, only make the local player's labels clickable
		if _table.is_remote(pid):
			continue
		for m in mappings:
			_wire_setting_label(_subs[pid][m[0]][m[1]], m[2], pid)
		for i in range(4):
			_wire_setting_label(_phases[pid][i], "auto_phase_advance", pid)

	_update_all_setting_indicators()


## Default auto settings for every seat up to `seats` (an All Together table;
## setup_settings_toggles made the two Head-to-head seats'). The All
## Together column's labels toggle the acting seat's (`build_table`).
func ensure_seat_settings(seats: int) -> void:
	for _seat in range(player_settings.size(), seats):
		var d := {}
		for key in SETTING_KEYS:
			d[key] = GameSettings.get(key)
		player_settings.append(d)


## Sub-phase label → setting mappings: [phase_idx, sub_idx, setting_name].
static func _setting_mappings() -> Array[Array]:
	return [
		[0, 1, "auto_draw"], # Start > Draw Cards
		[0, 2, "auto_discard_strategies"], # Start > Discard Strategies
		[0, 3, "auto_reset_rage"], # Start > Reset Rage
		[1, 1, "confirm_main_phase_pass"], # Main > Player Actions
		[2, 1, "auto_counter_check"], # Counter > Counter Check
		[3, 1, "auto_advance"], # End > Advance
		[3, 2, "auto_draw"], # End > Refill Hand
	]


func _wire_setting_label(label: Label, setting: String, pid: int) -> void:
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	label.set_meta("setting", setting)
	label.set_meta("player_id", pid)
	label.set_meta("base_text", label.text)
	label.gui_input.connect(_on_setting_label_input.bind(label))
	if not _setting_labels.has(setting):
		_setting_labels[setting] = []
	_setting_labels[setting].append(label)
	_wired_labels.append(label)


func _on_setting_label_input(event: InputEvent, label: Label) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		toggle_label(label)


## The clickable auto-setting labels, top to bottom on screen — the
## controller cursor (RB focus) walks this list as trk_<i> graph nodes.
func interactive_labels() -> Array[Label]:
	var out: Array[Label] = []
	for label in _wired_labels:
		if is_instance_valid(label):
			out.append(label)
	out.sort_custom(func(a: Label, b: Label) -> bool:
		return a.global_position.y < b.global_position.y)
	return out


## Flip the auto setting a wired label carries — the exact effect of
## clicking it (the controller cursor calls this instead of synthesizing
## mouse events).
func toggle_label(label: Label) -> void:
	if not label.has_meta("setting"):
		return
	var setting: String = label.get_meta("setting")
	var pid := _label_seat(label)
	if pid < 0 or pid >= player_settings.size():
		return
	player_settings[pid][setting] = not player_settings[pid][setting]
	_update_all_setting_indicators()
	# Re-apply turn tracker so phase label indicators refresh immediately
	if _tracker_last_phase >= 0:
		apply_turn_tracker(_tracker_last_player, _tracker_last_phase as CardEnums.GamePhase, current_sub_phase)


func is_setting_auto(setting: String, pid: int) -> bool:
	# For most settings, true = auto. For confirm_main_phase_pass, true = manual.
	if pid < 0 or pid >= player_settings.size():
		return setting != "confirm_main_phase_pass"
	var value: bool = player_settings[pid].get(setting, false)
	if setting == "confirm_main_phase_pass":
		return not value
	return value


func _update_all_setting_indicators() -> void:
	for setting in _setting_labels:
		for label in _setting_labels[setting]:
			var pid := _label_seat(label)
			if label in _phases[0] or label in _phases[1] or label in _table_phases:
				continue # Phase labels are updated in apply_turn_tracker
			var base: String = label.get_meta("base_text")
			# `base` is captured from .tscn (raw STR_* key). The auto branch can
			# assign it back as-is and let Godot auto-translate at render time.
			# The manual branch composes a new string ("● " + …) that's not a
			# known translation key, so we must resolve it ourselves first.
			if not is_setting_auto(setting, pid):
				var resolved := tr(base)
				var stripped := resolved.strip_edges(true, false)
				var indent_len := resolved.length() - stripped.length()
				label.text = resolved.left(maxi(indent_len - 2, 0)) + "● " + stripped
				label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			else:
				label.text = base
				label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_INHERIT


## The seat whose auto setting a wired label toggles: its own seat, or for
## the All Together column's labels (`TABLE_SEAT`) the seat the pad drives
## now (TableView.acting_seat: yours, the turn seat's in hotseat).
func _label_seat(label: Label) -> int:
	var pid: int = label.get_meta("player_id")
	return _table.acting_seat() if pid == TABLE_SEAT else pid


# --- All Together: the N-seat tracker (hunterdurbin/godzilla-sim-issue-tracker#233) ---



## An All Together table of `seats` (GameBoard, once the host match is
## prepared, after AllTogetherLayout.build and ensure_seat_settings): the
## two-seat columns hide; the turn seat's phase column takes their place,
## its labels the scene's Player 1 ones duplicated (same fonts), clickable
## for the acting seat's auto settings; `standings` lists every seat. Built
## once: a rematch keeps them.
func build_table(seats: int) -> void:
	if standings != null:
		return
	var old_root := _tracker_root
	var column := VBoxContainer.new()
	column.name = "TableTracker"
	column.custom_minimum_size = old_root.custom_minimum_size
	column.size_flags_horizontal = old_root.size_flags_horizontal
	# From the top of the right spacer, not centred: under the taller
	# opponents' row the centred column would run into the action buttons.
	column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	# Tighter than the two-seat columns: the right spacer is shorter under
	# the opponents' row.
	column.add_theme_constant_override("separation", 0)
	old_root.add_sibling(column)
	old_root.visible = false
	_tracker_root = column
	column.visible = not _collapsed
	_table_header = _fresh_copy(headers[0])
	column.add_child(_table_header)
	_table_phases.clear()
	_table_subs.clear()
	for i in range(_phases[0].size()):
		var phase_label := _fresh_copy(_phases[0][i])
		column.add_child(phase_label)
		_table_phases.append(phase_label)
		var subs: Array[Label] = []
		for sub: Label in _subs[0][i]:
			var sub_label := _fresh_copy(sub)
			sub_label.text = sub.get_meta("base_text", sub.text)
			column.add_child(sub_label)
			subs.append(sub_label)
		_table_subs.append(subs)
	if _table.acting_seat() >= 0:
		var mappings: Array[Array] = _setting_mappings()
		for m in mappings:
			_wire_setting_label(_table_subs[m[0]][m[1]], m[2], TABLE_SEAT)
		for label in _table_phases:
			_wire_setting_label(label, "auto_phase_advance", TABLE_SEAT)
	_build_standings(seats)
	_update_all_setting_indicators()
	refresh_table()


## A copy of the scene's tracker label `label` (fonts, colours, text) with
## none of its setting wiring: no metadata, not clickable, translated again.
static func _fresh_copy(label: Label) -> Label:
	var copy := label.duplicate(0) as Label
	for key in copy.get_meta_list():
		copy.remove_meta(key)
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.mouse_default_cursor_shape = Control.CURSOR_ARROW
	copy.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_INHERIT
	return copy


## The All Together phase column (`build_table`): the turn seat's name over
## its phases, the phase and sub-phase now lit, and the acting seat's stops.
func _apply_table_phases(player_id: int, phase_idx: int, sub_phase: int) -> void:
	_table_header.text = GameLog.player_name(player_id)
	_table_header.add_theme_color_override("font_color", NAME_COLOR)
	var stops_seat := _table.acting_seat()
	for i in range(_table_phases.size()):
		var is_active_phase := i == phase_idx
		var label := _table_phases[i]
		label.add_theme_color_override("font_color", ACTIVE_COLOR if is_active_phase else INACTIVE_PHASE_COLOR)
		var show_stop: bool = stops_seat >= 0 and not is_setting_auto("auto_phase_advance", stops_seat)
		label.text = ("► " if is_active_phase else "  ") + ("● " if show_stop else "  ") \
				+ CardEnums.phase_to_string(i as CardEnums.GamePhase)
		var subs: Array[Label] = []
		subs.assign(_table_subs[i])
		for si in range(subs.size()):
			subs[si].add_theme_color_override("font_color",
					ACTIVE_COLOR if is_active_phase and si == sub_phase else INACTIVE_SUB_COLOR)


func _build_standings(seats: int) -> void:
	standings = PanelContainer.new()
	standings.name = "TableStandings"
	standings.mouse_filter = Control.MOUSE_FILTER_IGNORE
	standings.custom_minimum_size = Vector2(STANDINGS_WIDTH, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.05, 0.07, 0.8)
	style.border_color = Color(0.35, 0.35, 0.45, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	standings.add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 1)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	standings.add_child(rows)
	var title := _standing_label("STR_GB_COUNTER_POINTS_TITLE", STANDING_SMALL_FONT, DIM_NAME_COLOR)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rows.add_child(title)
	_standing_rows.clear()
	for seat in range(seats):
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 4)
		var standing := StandingRow.new()
		standing.marker = _standing_label("", STANDING_FONT, ACTIVE_COLOR)
		standing.marker.custom_minimum_size.x = 12.0
		standing.seat_name = _standing_label("", STANDING_FONT, NAME_COLOR)
		standing.seat_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		standing.seat_name.clip_text = true
		standing.seat_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		standing.tag = _standing_label("STR_GB_COUNTER_OPPONENT_TAG", STANDING_SMALL_FONT, COUNTER_OPPONENT_COLOR)
		standing.tag.visible = false
		standing.points = _standing_label("", STANDING_FONT, NAME_COLOR)
		standing.points.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		standing.points.custom_minimum_size.x = 44.0
		for part: Label in [standing.marker, standing.seat_name, standing.tag, standing.points]:
			row.add_child(part)
		rows.add_child(row)
		_standing_rows.append(standing)
	_board.add_child(standings)


func _standing_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


## The standings and the greyed-out boards as the match stands (MatchView):
## each seat's turn marker (► the turn seat, * the first player), counter
## points out of the 10 that win (AT-3.2.1), the counter opponent's "VS"
## in a counter phase, and every isolated seat dimmed with its board greyed
## out (PlayerBoard.set_isolated). No-op at Head-to-head.
func refresh_table() -> void:
	if standings == null or _session == null:
		return
	var view: MatchView = _session.match
	var turn_seat := view.current_seat()
	var counter_opponent := view.counter_opponent()
	for seat in range(_standing_rows.size()):
		var row := _standing_rows[seat]
		var player := view.player(seat)
		var isolated := view.is_isolated(seat)
		row.marker.text = "►" if seat == turn_seat else ("*" if seat == _session.first_player_id else "")
		row.seat_name.text = GameLog.player_name(seat)
		row.seat_name.add_theme_color_override("font_color", NAME_COLOR if seat == turn_seat
				else ISOLATED_NAME_COLOR if isolated else DIM_NAME_COLOR)
		row.tag.visible = seat == counter_opponent and seat != turn_seat
		row.points.text = tr("STR_GB_COUNTER_POINTS_FMT") \
				.replace("{N}", str(player.counter_points if player != null else 0)) \
				.replace("{GOAL}", str(CounterResolver.COUNTER_POINTS_TO_WIN))
		row.points.add_theme_color_override("font_color", ISOLATED_NAME_COLOR if isolated else NAME_COLOR)
		var pboard := _board.board_for(seat) as PlayerBoardScript
		if pboard != null:
			pboard.set_isolated(isolated)

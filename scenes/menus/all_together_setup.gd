class_name AllTogetherSetup
extends Control

## The local All Together setup screen
## (hunterdurbin/godzilla-sim-issue-tracker#234;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 5, 20, 22, 26;
## GLOSSARY: All Together), opened by the main menu's All Together button
## (absent on the mobile layout and where `is_offered` says no). One seat per
## player, in the order added: yours first, then two or three bots, each with
## a deck and a difficulty
## (KAIJU is not offered: it plays Head-to-head only). The table plays the
## chosen format; a deck not legal in it is flagged, not refused, as Solo v
## Bot plays any deck (per-table deck validation is
## hunterdurbin/godzilla-sim-issue-tracker#226). The first player is drawn
## at random when the match starts (MatchFactory).
##
## Start leaves the table on NetworkManager.local_table and the decks on
## DecklistManager's per-seat selections, then opens the board in Solo v Bot
## mode: SessionConfig.from_singletons seats it, every match of the session.
##
## Controller: a focus context over an explicit mesh (format on top, one
## column per seat, the footer below); B = Back to the main menu.

const SCENE_PATH := "res://scenes/menus/AllTogetherSetup.tscn"
const MAIN_MENU := "res://scenes/menus/MainMenu.tscn"
const GAME_BOARD := "res://scenes/board/GameBoard.tscn"
const DECK_SELECT := preload("res://scenes/deck_builder/DeckSelect.tscn")
## The difficulties a seat offers (the bot gear's; KAIJU plays Head-to-head
## only, hunterdurbin/godzilla-sim-issue-tracker#211 row 20).
const DIFFICULTIES: Array[Array] = [
	["STR_MENU_DIFFICULTY_EASY", BotConfig.Difficulty.EASY],
	["STR_MENU_DIFFICULTY_NORMAL", BotConfig.Difficulty.NORMAL],
	["STR_MENU_DIFFICULTY_HARD", BotConfig.Difficulty.HARD],
]
## Each seat's last deck, remembered between visits (DeckListView.persist_key).
const PERSIST_KEY_FMT := "last_selected_deck_all_together_%d"
## What a player reads where a build does not offer the mode.
const NOT_OFFERED_KEY := "STR_AT_NOT_IN_THIS_VERSION"
const GOLD := Color(0.95, 0.75, 0.25)
const WARN := Color(0.95, 0.6, 0.25)
const SEAT_WIDTH := 260.0

## The table as set up so far.
var setup := LocalTableSetup.new()
## Per seat, the deck chosen ("" = none yet).
var seat_decks: Array[String] = []
## Whether a deck of that name is in the player's library: a remembered deck
## since deleted or renamed counts as none. A test may replace it before
## `_ready`. Signature: (deck_name: String) -> bool.
var deck_exists: Callable = func(deck_name: String) -> bool:
	return DecklistManager.get_all_decklists().has(deck_name)
## Per seat: {"panel", "deck_select", "picker", "difficulty", "remove",
## "warning"} (difficulty / remove null at your seat).
var seats: Array[Dictionary] = []

var _hint_row: OverlayHintRow

@onready var format_option: OptionButton = $Margin/VBox/FormatRow/FormatOption
@onready var seats_row: HBoxContainer = $Margin/VBox/Seats
@onready var status_label: Label = $Margin/VBox/Status
@onready var back_button: Button = $Margin/VBox/Footer/BackButton
@onready var add_bot_button: Button = $Margin/VBox/Footer/AddBotButton
@onready var start_button: Button = $Margin/VBox/Footer/StartButton


## Whether this build offers All Together: no exported build until the mode is
## ready, only a run from the editor
## (hunterdurbin/godzilla-sim-issue-tracker#406,
## hunterdurbin/godzilla-sim-issue-tracker#461). Showing it again is one line
## here: `UpdateChecker.is_unstable_build()` for unstable builds, `true` for
## every build (hunterdurbin/godzilla-sim-issue-tracker#211).
static func is_offered() -> bool:
	return UpdateChecker.offers_developer_tools()


## Whether this build may start the match in `save` (a save, or its
## GameSerializer.save_metadata): an All Together one only where the mode is
## offered. Asked before a save is staged for the board.
static func can_open(save: Dictionary) -> bool:
	return is_offered() or not GameSerializer.is_all_together_save(save)


## Why `can_open` refuses `save`, as the translation key of a line for the
## player; "" where it doesn't.
static func why_not_open(save: Dictionary) -> String:
	return "" if can_open(save) else NOT_OFFERED_KEY


func _ready() -> void:
	back_button.pressed.connect(_on_back_pressed)
	add_bot_button.pressed.connect(_on_add_bot_pressed)
	start_button.pressed.connect(_on_start_pressed)
	_fill_formats()
	format_option.item_selected.connect(_on_format_selected)
	var difficulty := GameSettings.bot_difficulty as BotConfig.Difficulty
	while setup.seat_count() < LocalTableSetup.MAX_SEATS:
		setup.add_bot(difficulty)
	_rebuild_seats()
	_build_hint_row()
	GamepadHelper.push_focus_context(self, _focus_target)


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


# --- Format ---

func _fill_formats() -> void:
	for format_def: Dictionary in FormatValidator.FORMATS:
		var idx := format_option.item_count
		format_option.add_item(tr(format_def["label"]), idx)
		format_option.set_item_metadata(idx, format_def["id"])
		if String(format_def["id"]) == GameSettings.default_format:
			format_option.select(idx)
	setup.format = String(format_option.get_selected_metadata()) if format_option.selected >= 0 else ""


func _on_format_selected(_index: int) -> void:
	setup.format = String(format_option.get_selected_metadata())
	_refresh()


# --- Seats ---

## One panel per seat, rebuilt whenever a seat is added or removed (the
## seats after a removed one move up, decks and difficulties with them).
func _rebuild_seats() -> void:
	for child: Node in seats_row.get_children():
		seats_row.remove_child(child)
		child.queue_free()
	seats.clear()
	seat_decks.resize(setup.seat_count())
	for seat in range(setup.seat_count()):
		seats.append(_make_seat(seat))
	_wire_pad_mesh()
	_refresh()


func _make_seat(seat: int) -> Dictionary:
	var panel := PanelContainer.new()
	panel.name = "Seat%d" % (seat + 1)
	panel.custom_minimum_size = Vector2(SEAT_WIDTH, 0)
	panel.size_flags_vertical = Control.SIZE_FILL # every seat as tall as the tallest
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.15, 1.0)
	style.border_color = GOLD if seat == LocalTableSetup.HUMAN_SEAT else Color(0.3, 0.3, 0.35, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)
	seats_row.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = _seat_title(seat)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", GOLD)
	box.add_child(title)

	var deck_select: DeckListView = DECK_SELECT.instantiate()
	deck_select.persist_key = PERSIST_KEY_FMT % (seat + 1)
	box.add_child(deck_select)
	deck_select.set_header_visible(false)
	if seat_decks[seat].is_empty():
		seat_decks[seat] = deck_select.get_selected_deck()
	if not seat_decks[seat].is_empty() and not deck_exists.call(seat_decks[seat]):
		seat_decks[seat] = ""
	if seat_decks[seat].is_empty():
		deck_select.clear_selection()
	else:
		deck_select.select_deck(seat_decks[seat])
	deck_select.deck_selected.connect(_on_deck_selected.bind(seat))
	var entry := {
		"panel": panel, "deck_select": deck_select,
		"picker": deck_select.pad_focus_targets()[0],
		"difficulty": null, "remove": null,
	}

	if setup.is_bot(seat):
		var difficulty := OptionButton.new()
		difficulty.name = "Difficulty"
		difficulty.custom_minimum_size = Vector2(0, 40)
		difficulty.add_theme_font_size_override("font_size", 18)
		for row: Array in DIFFICULTIES:
			var idx := difficulty.item_count
			difficulty.add_item(tr(row[0]), idx)
			difficulty.set_item_metadata(idx, row[1])
			if int(row[1]) == setup.difficulties[seat]:
				difficulty.select(idx)
		difficulty.item_selected.connect(_on_difficulty_selected.bind(seat, difficulty))
		box.add_child(difficulty)
		entry["difficulty"] = difficulty
		var remove := Button.new()
		remove.name = "Remove"
		remove.text = tr("STR_AT_SETUP_REMOVE_BOT")
		remove.custom_minimum_size = Vector2(0, 40)
		remove.add_theme_font_size_override("font_size", 16)
		remove.pressed.connect(_on_remove_pressed.bind(seat))
		box.add_child(remove)
		entry["remove"] = remove

	var warning := Label.new()
	warning.add_theme_font_size_override("font_size", 14)
	warning.add_theme_color_override("font_color", WARN)
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(warning)
	entry["warning"] = warning
	return entry


## "Seat 2 · Bot 1": seat number, then you or the bot's number in seat order.
func _seat_title(seat: int) -> String:
	var who := tr("STR_AT_SETUP_YOU") if seat == LocalTableSetup.HUMAN_SEAT \
			else tr("STR_AT_SETUP_BOT_FMT").replace("{N}", str(seat))
	return tr("STR_AT_SETUP_SEAT_TITLE_FMT").replace("{N}", str(seat + 1)).replace("{WHO}", who)


func _on_deck_selected(deck_name: String, seat: int) -> void:
	seat_decks[seat] = deck_name
	_refresh()


func _on_difficulty_selected(index: int, seat: int, option: OptionButton) -> void:
	SfxManager.play("ui_click")
	setup.set_difficulty(seat, int(option.get_item_metadata(index)) as BotConfig.Difficulty)


func _on_add_bot_pressed() -> void:
	SfxManager.play("ui_click")
	var difficulty := GameSettings.bot_difficulty as BotConfig.Difficulty
	if not setup.add_bot(difficulty):
		return
	_rebuild_seats()
	_focus_after_rebuild(seats.size() - 1)


func _on_remove_pressed(seat: int) -> void:
	SfxManager.play("ui_click")
	if not setup.remove_bot(seat):
		return
	seat_decks.remove_at(seat)
	_rebuild_seats()
	_focus_after_rebuild(mini(seat, seats.size() - 1))


## A rebuild freed the focused control: the pad's focus lands on `seat`'s
## picker (pointer mode keeps no focus).
func _focus_after_rebuild(seat: int) -> void:
	if GamepadHelper.is_using_gamepad():
		(seats[seat]["picker"] as Control).grab_focus.call_deferred()


## The table can start once it seats 3–4 and every seat has a deck.
func can_start() -> bool:
	if not setup.is_full_enough():
		return false
	for deck_name in seat_decks:
		if deck_name.is_empty():
			return false
	return true


func _refresh() -> void:
	for seat in range(seats.size()):
		var warning: Label = seats[seat]["warning"]
		var deck_name := seat_decks[seat]
		var legal := deck_name.is_empty() \
				or DecklistManager.is_decklist_valid_for_format(deck_name, setup.format)
		warning.text = "" if legal else tr("STR_AT_SETUP_NOT_LEGAL_FMT").replace(
				"{FORMAT}", format_option.get_item_text(format_option.selected))
		warning.visible = not legal
		var remove: Button = seats[seat]["remove"]
		if remove != null:
			remove.disabled = setup.seat_count() <= LocalTableSetup.MIN_SEATS
	add_bot_button.disabled = setup.seat_count() >= LocalTableSetup.MAX_SEATS
	start_button.disabled = not can_start()
	status_label.modulate.a = 0.0 if can_start() else 1.0


# --- Start ---

func _on_start_pressed() -> void:
	if not can_start():
		return
	SfxManager.play("ui_click")
	DecklistManager.clear_selections()
	for seat in range(seat_decks.size()):
		if not DecklistManager.select_deck_for_player(seat, seat_decks[seat]):
			push_warning("[AllTogetherSetup] Seat %d's deck %s did not load: it plays the fallback deck."
					% [seat + 1, seat_decks[seat]])
	BotMatchSetup.apply_saved_settings()
	NetworkManager.local_table = setup
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = LocalTableSetup.HUMAN_SEAT
	NetworkManager.change_scene(GAME_BOARD)


func _on_back_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene(MAIN_MENU)


# --- Controller ---

## The format option on top; below it one column per seat (picker,
## difficulty, Remove), ←/→ to the same row of the next seat (clamped to its
## column), ↓ from a column's foot to the footer (your seat → Back, the last
## seat → Start, between → Add Bot); the footer's ↑ back into those columns.
## Outer edges self-loop.
func _wire_pad_mesh() -> void:
	var columns: Array[Array] = []
	for entry: Dictionary in seats:
		var column: Array[Control] = [entry["picker"]]
		for key: String in ["difficulty", "remove"]:
			if entry[key] != null:
				column.append(entry[key])
		columns.append(column)
	var last := columns.size() - 1
	var footer: Array[Control] = [back_button, add_bot_button, start_button]
	var footer_column := func(col: int) -> Control:
		if col == 0:
			return back_button
		return start_button if col == last else add_bot_button
	for col in range(columns.size()):
		var column: Array = columns[col]
		for row in range(column.size()):
			var from: Control = column[row]
			var left: Control = _row_of(columns[col - 1], row) if col > 0 else from
			var right: Control = _row_of(columns[col + 1], row) if col < last else from
			var up: Control = column[row - 1] if row > 0 else format_option
			var down: Control = column[row + 1] if row < column.size() - 1 else footer_column.call(col)
			_link(from, left, right, up, down)
	_link(format_option, format_option, format_option, format_option, columns[0][0])
	var up_targets: Array[Control] = [
		columns[0].back(), columns[mini(1, last)].back(), columns[last].back()]
	for i in range(footer.size()):
		var left: Control = footer[i - 1] if i > 0 else footer[i]
		var right: Control = footer[i + 1] if i < footer.size() - 1 else footer[i]
		_link(footer[i], left, right, up_targets[i], footer[i])


## `column`'s control at `row`, clamped to its foot.
func _row_of(column: Array, row: int) -> Control:
	return column[mini(row, column.size() - 1)]


func _link(from: Control, left: Control, right: Control, up: Control, down: Control) -> void:
	from.focus_neighbor_left = from.get_path_to(left)
	from.focus_neighbor_right = from.get_path_to(right)
	from.focus_neighbor_top = from.get_path_to(up)
	from.focus_neighbor_bottom = from.get_path_to(down)


## Pad focus: Start when the table can start, else the first seat with no
## deck, else your seat's picker.
func _focus_target() -> Control:
	if can_start():
		return start_button
	for seat in range(seats.size()):
		if seat_decks[seat].is_empty():
			return seats[seat]["picker"]
	return seats[0]["picker"] if not seats.is_empty() else back_button


func _build_hint_row() -> void:
	_hint_row = OverlayHintRow.new()
	add_child(_hint_row)
	_hint_row.set_anchors_and_offsets_preset(
			Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 10)
	_hint_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var hints: Array[Dictionary] = [
		{"action": &"pad_confirm", "text": tr("STR_MENU_HINT_CONFIRM")},
		{"action": &"pad_cancel", "text": tr("STR_GENERIC_BACK")},
	]
	_hint_row.set_hints(hints)


func _unhandled_input(event: InputEvent) -> void:
	# Pad B (leading pad_cancel) / keyboard Esc: back to the main menu. An
	# open deck list or dropdown is a context above this one.
	if event.is_action_pressed("pad_cancel") or event.is_action_pressed("ui_cancel"):
		if GamepadHelper.is_swallowed_cancel(event):
			get_viewport().set_input_as_handled()
			return
		if not GamepadHelper.is_top_context(self):
			return
		get_viewport().set_input_as_handled()
		GamepadHelper.swallow_cancel_twins()
		_on_back_pressed()

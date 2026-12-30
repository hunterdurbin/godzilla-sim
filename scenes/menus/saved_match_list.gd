class_name SavedMatchList
extends PopupPanel
## The popup listing saved matches: rows to choose from with their favorite
## star, the favorites and current-version filters, the count and, for a kind
## that manages its files, label, delete, delete all recent and open folder.
## `SavedMatchKind` says what to list; `choose` says what choosing a row does.
## Pad focus, B-close and the label and confirm dialogs are handled here.
##
##   var list := SavedMatchList.new(SavedMatchKind.replays(), _launch_replay)
##   add_child(list)
##   list.open(entries)

## The store ran out of entries to offer (the last was deleted); the list has
## closed.
signal emptied

const _FRAME_MARGIN := 24
const _HEADING_COLOR := Color(0.9, 0.7, 0.1)
const _NOTE_COLOR := Color(0.6, 0.6, 0.65)
const _DANGER_COLOR := Color(1.0, 0.4, 0.4)
const _DELETE_COLOR := Color(1.0, 0.3, 0.3)
const _STAR_ON_COLOR := Color(1.0, 0.85, 0.1)
const _STAR_OFF_COLOR := Color(0.5, 0.5, 0.5)

var _kind: SavedMatchKind
var _choose: Callable
var _entries: Array[Dictionary] = []
var _favorites_only: bool = false
var _current_version_only: bool = false
var _rows: PadRowList
var _count: Label
var _notice: Label  ## Under the title: why rows are greyed out (SavedMatchKind.notice_key).
var _cancel: Button


## `choose` is `(entry: Dictionary) -> void`, called once the list has closed.
func _init(kind: SavedMatchKind, choose: Callable) -> void:
	_kind = kind
	_choose = choose
	_build()


## Shows `entries` (the kind offers at least one). The list must be in the tree.
func open(entries: Array[Dictionary]) -> void:
	_entries = entries
	_show_rows()
	GamepadHelper.register_modal(self, _rows.landing)
	GamepadHelper.wire_pad_close(self)
	popup_centered()


func _build() -> void:
	var vbox := _frame(self, 700, _FRAME_MARGIN, 12)
	var heading := _label(tr(_kind.title_key), 28)
	heading.add_theme_color_override("font_color", _HEADING_COLOR)
	vbox.add_child(heading)
	if not _kind.subtitle_key.is_empty():
		var subtitle := _label(tr(_kind.subtitle_key), 14)
		subtitle.add_theme_color_override("font_color", _NOTE_COLOR)
		vbox.add_child(subtitle)
	_notice = _label("", 14)
	_notice.add_theme_color_override("font_color", _NOTE_COLOR)
	_notice.hide()
	vbox.add_child(_notice)
	vbox.add_child(HSeparator.new())

	var tools: Array[Control] = []
	if _kind.store.manages:
		tools.append(_button(tr("STR_EXTRAS_OPEN_FOLDER"), Vector2(110, 32), 14, func() -> void:
			ExternalConfirm.open_folder(self, _kind.store.folder.call())))
		var delete_all := _button(tr("STR_EXTRAS_DELETE_ALL_RECENT"), Vector2(140, 32), 14, func() -> void:
			_confirm(tr(_kind.store.confirm_delete_all_key), func() -> void:
				_kind.store.delete_all_recent.call()
				_refresh()))
		delete_all.add_theme_color_override("font_color", _DANGER_COLOR)
		tools.append(delete_all)
	tools.append(_filter_button(tr("STR_EXTRAS_FAVORITES_ONLY"), 120, func(on: bool) -> void:
		_favorites_only = on))
	tools.append(_filter_button(tr("STR_EXTRAS_CURRENT_VERSION"), 130, func(on: bool) -> void:
		_current_version_only = on))

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	for tool in tools:
		toolbar.add_child(tool)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(spacer)
	_count = Label.new()
	_count.add_theme_font_size_override("font_size", 14)
	_count.add_theme_color_override("font_color", _NOTE_COLOR)
	toolbar.add_child(_count)
	vbox.add_child(toolbar)

	_cancel = _button(tr("STR_COMMON_CANCEL"), Vector2(200, 40), 18, hide)
	_cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# A pad lands on the button that chooses the row: after the star.
	_rows = PadRowList.new(tools, _cancel, 1)
	vbox.add_child(_rows)
	vbox.add_child(_cancel)


## After a filter or a change to the files.
func _refresh() -> void:
	_entries = _kind.store.read.call()
	if _kind.offered(_entries).is_empty():
		hide()
		emptied.emit()
		return
	_show_rows()


func _show_rows() -> void:
	var shown := _kind.shown(_entries, _favorites_only, _current_version_only)
	_count.text = _kind.count_text(_entries, shown.size())
	var notice := _kind.notice_key(shown)
	_notice.text = "" if notice.is_empty() else tr(notice)
	# Once used, its space stays: a filter must not move the buttons under the
	# pointer.
	_notice.visible = _notice.visible or not notice.is_empty()
	var rows: Array[Control] = []
	for entry in shown:
		rows.append(_row(entry))
	_rows.set_rows(rows)


func _row(entry: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var info := _button(_kind.row_text(entry), Vector2(0, 44), 13, func() -> void:
		hide()
		_choose.call(entry))
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = HORIZONTAL_ALIGNMENT_LEFT
	info.disabled = not _kind.can_choose(entry)

	var path: String = entry["path"]
	var is_favorite: bool = entry.get("is_favorite", false)
	var star := _button("*" if is_favorite else ".", Vector2(30, 30), 18, func() -> void:
		_kind.store.toggle_favorite.call(path)
		_refresh())
	star.add_theme_color_override("font_color", _STAR_ON_COLOR if is_favorite else _STAR_OFF_COLOR)
	row.add_child(star)
	row.add_child(info)
	if not _kind.store.manages:
		return row

	var label := _button(tr("STR_EXTRAS_LABEL"), Vector2(50, 30), 12, func() -> void:
		_ask_label(path, entry.get("label", "")))
	var delete := _button("X", Vector2(30, 30), 14, func() -> void:
		_confirm(tr(_kind.store.confirm_delete_key), func() -> void:
			_kind.store.delete.call(path)
			_refresh()))
	delete.add_theme_color_override("font_color", _DELETE_COLOR)
	row.add_child(label)
	row.add_child(delete)
	return row


func _ask_label(path: String, current_label: String) -> void:
	var dialog := PopupPanel.new()
	var vbox := _frame(dialog, 360, 20, 12)
	vbox.add_child(_label(tr("STR_EXTRAS_SET_LABEL"), 20))

	var line_edit := LineEdit.new()
	line_edit.text = current_label
	line_edit.placeholder_text = tr("STR_EXTRAS_LABEL_PLACEHOLDER")
	line_edit.custom_minimum_size = Vector2(300, 36)
	line_edit.add_theme_font_size_override("font_size", 16)
	vbox.add_child(line_edit)

	var cancel := _button(tr("STR_COMMON_CANCEL"), Vector2(100, 36), 16, dialog.hide)
	var save := _button(tr("STR_DB_SAVE"), Vector2(100, 36), 16, func() -> void:
		_kind.store.set_label.call(path, line_edit.text.strip_edges())
		dialog.hide()
		_refresh())
	vbox.add_child(_button_row(cancel, save))
	# Meshed LineEdit: pad lands on it idle, A starts editing (round 12).
	_open_dialog(dialog, cancel, [
		{"row": [line_edit] as Array[Control]},
		{"row": [cancel, save] as Array[Control]},
	])
	# Pointer/keyboard users type immediately; in pad mode the deferred
	# refocus overrides this with the provider (Cancel).
	line_edit.grab_focus()


func _confirm(text: String, on_confirm: Callable) -> void:
	var dialog := PopupPanel.new()
	var vbox := _frame(dialog, 360, _FRAME_MARGIN, 16)
	vbox.add_child(_label(text, 18))
	var cancel := _button(tr("STR_COMMON_CANCEL"), Vector2(100, 36), 16, dialog.hide)
	var confirm := _button(tr("STR_EXTRAS_CONFIRM"), Vector2(100, 36), 16, func() -> void:
		dialog.hide()
		on_confirm.call())
	confirm.add_theme_color_override("font_color", _DANGER_COLOR)
	vbox.add_child(_button_row(cancel, confirm))
	_open_dialog(dialog, cancel, [{"row": [cancel, confirm] as Array[Control]}])


## Opens a dialog over the list, as its child: a window has one exclusive
## child at most, and the list is its parent's. Closing the dialog frees it.
## The pad lands on `cancel`, so A never lands on a destructive button.
func _open_dialog(dialog: PopupPanel, cancel: Button, bands: Array[Dictionary]) -> void:
	add_child(dialog)
	dialog.popup_hide.connect(dialog.queue_free)
	OverlayGridUtil.wire_band_stack(bands)
	GamepadHelper.register_modal(dialog, func() -> Control: return cancel)
	GamepadHelper.wire_pad_close(dialog)
	dialog.popup_centered()


## Makes `dialog` a bordered panel and returns the column its contents go in.
static func _frame(dialog: PopupPanel, width: int, margin: int, separation: int) -> VBoxContainer:
	dialog.exclusive = true
	dialog.popup_window = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.15)
	style.border_color = Color(0.3, 0.3, 0.35)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	panel.add_theme_stylebox_override("panel", style)
	var margins := MarginContainer.new()
	for side: String in ["left", "top", "right", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", separation)
	margins.add_child(vbox)
	panel.add_child(margins)
	dialog.add_child(panel)
	return vbox


static func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	return label


static func _button(text: String, smallest: Vector2, font_size: int, on_press: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = smallest
	button.add_theme_font_size_override("font_size", font_size)
	button.pressed.connect(func() -> void:
		SfxManager.play("ui_click")
		on_press.call())
	return button


## A toggle that hands its state to `set_filter` and lists again.
func _filter_button(text: String, width: int, set_filter: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(width, 32)
	button.add_theme_font_size_override("font_size", 14)
	button.toggled.connect(func(on: bool) -> void:
		SfxManager.play("ui_click")
		set_filter.call(on)
		_refresh())
	return button


static func _button_row(left: Button, right: Button) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(left)
	row.add_child(right)
	return row

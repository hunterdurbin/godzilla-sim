class_name SeatPicker
extends HBoxContainer

## The replay viewer's seat picker at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#346, spec Q252): "Watch from:"
## and one toggle button per seat ("Seat N · name"), the watched seat's
## down. A long name is cut with an ellipsis (`BUTTON_MAX_WIDTH`) and shown
## whole in the button's tooltip. Controller: the buttons join the viewer's
## top focus row (`buttons`); A picks.

## A seat button's widest, in canvas units.
const BUTTON_MAX_WIDTH := 180.0
const FONT := 14
const CAPTION_COLOR := Color(0.7, 0.7, 0.7, 1)

## A seat button was pressed: watch from `seat`.
signal seat_picked(seat: int)

## The buttons by seat.
var buttons: Array[Button] = []


## A button per name in `names` (by seat), `watched`'s down.
func build(names: Array[String], watched: int) -> void:
	name = "SeatPicker"
	add_theme_constant_override("separation", 4)
	var caption := Label.new()
	caption.text = "STR_RV_WATCH_FROM"
	caption.add_theme_font_size_override("font_size", FONT)
	caption.add_theme_color_override("font_color", CAPTION_COLOR)
	add_child(caption)
	var group := ButtonGroup.new()
	buttons.clear()
	for seat in range(names.size()):
		var btn := Button.new()
		btn.name = "Seat%d" % (seat + 1)
		btn.toggle_mode = true
		btn.button_group = group
		btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		btn.text = tr("STR_RV_SEAT_BUTTON_FMT").replace("{SEAT}", str(seat + 1)).replace("{NAME}", names[seat])
		btn.tooltip_text = btn.text
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.custom_minimum_size = Vector2(0, 36)
		btn.add_theme_font_size_override("font_size", FONT)
		btn.set_pressed_no_signal(seat == watched)
		btn.pressed.connect(func() -> void: seat_picked.emit(seat))
		GamepadHelper.make_pad_focusable(btn)
		add_child(btn)
		buttons.append(btn)
	_cap_widths.call_deferred()


## Press `seat`'s button without a signal (the watched seat changed).
func select(seat: int) -> void:
	for i in range(buttons.size()):
		buttons[i].set_pressed_no_signal(i == seat)


## Every button at most BUTTON_MAX_WIDTH wide: clip_text drops a button's
## minimum width to nothing, so each asks for its text's width up to the cap.
func _cap_widths() -> void:
	for btn in buttons:
		var font := btn.get_theme_font("font")
		var text_w := font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				btn.get_theme_font_size("font_size")).x
		var pad := 0.0
		var style := btn.get_theme_stylebox("normal")
		if style != null:
			pad = style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT)
		btn.custom_minimum_size.x = minf(text_w + pad + 2.0, BUTTON_MAX_WIDTH)

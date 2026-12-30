extends Control


## Static helpers are called through the script, not the UpdateChecker
## autoload instance (STATIC_CALLED_ON_INSTANCE).
const UpdateCheckerScript := preload("res://scripts/services/update_checker.gd")
const PATREON_URL := "https://www.patreon.com/cw/sodabomber/membership"
const DISCORD_URL := "https://discord.gg/fwCaYzWbPw"

@onready var start_button: Button = $CenterContainer/VBoxContainer/StartButton
@onready var solo_bot_button: Button = $CenterContainer/VBoxContainer/SoloBotRow/SoloBotButton
@onready var bot_config_button: Button = $CenterContainer/VBoxContainer/SoloBotRow/BotConfigButton
@onready var all_together_button: Button = $CenterContainer/VBoxContainer/AllTogetherButton
@onready var lan_button: Button = $CenterContainer/VBoxContainer/LanButton
@onready var online_button: Button = $CenterContainer/VBoxContainer/OnlineButton
@onready var deck_builder_button: Button = $CenterContainer/VBoxContainer/DeckBuilderButton
@onready var tutorial_button: Button = $CenterContainer/VBoxContainer/TutorialButton
@onready var extras_button: Button = $ExtrasButton
@onready var options_button: Button = $OptionsButton
@onready var sound_button: Button = $SoundButton
@onready var music_button: Button = $MusicButton
@onready var patreon_button: TextureButton = $PatreonButton
@onready var discord_button: TextureButton = $DiscordButton
@onready var version_label: Label = $VersionLabel
@onready var update_button: Button = $UpdateButton
@onready var deck_select_p1: VBoxContainer = $CenterContainer/VBoxContainer/DeckRow/DeckSelectP1
@onready var deck_select_p2: VBoxContainer = $CenterContainer/VBoxContainer/DeckRow/DeckSelectP2

var _p1_ready: bool = false
var _p2_ready: bool = false
var _pad_hint_row: OverlayHintRow


func _ready() -> void:
	start_button.pressed.connect(_on_start_pressed)
	start_button.disabled = true
	solo_bot_button.pressed.connect(_on_solo_bot_pressed)
	solo_bot_button.disabled = true
	bot_config_button.pressed.connect(_on_bot_config_pressed)
	all_together_button.pressed.connect(_on_all_together_pressed)
	# The mobile layout has no All Together board yet
	# (hunterdurbin/godzilla-sim-issue-tracker#211 row 22).
	all_together_button.visible = AllTogetherSetup.is_offered() \
			and not GameSettings.use_mobile_layout
	lan_button.pressed.connect(_on_lan_pressed)
	online_button.pressed.connect(_on_online_pressed)
	deck_builder_button.pressed.connect(_on_deck_builder_pressed)
	tutorial_button.pressed.connect(_on_tutorial_pressed)
	extras_button.pressed.connect(_on_extras_pressed)
	options_button.pressed.connect(_on_options_pressed)
	sound_button.gui_input.connect(_on_sound_gui_input)
	music_button.gui_input.connect(_on_music_gui_input)
	_update_sound_button()
	_update_music_button()
	patreon_button.pressed.connect(_on_patreon_pressed)
	discord_button.pressed.connect(_on_discord_pressed)

	version_label.text = "v" + ProjectSettings.get_setting("application/config/version", "")

	# Check for updates
	update_button.visible = false
	UpdateChecker.update_available.connect(_on_update_available)
	if not UpdateChecker.pending_update.is_empty():
		_on_update_available(UpdateChecker.pending_update)

	DecklistManager.clear_selections()
	# Every game started from here is Head-to-head unless the All Together
	# setup seats a table again.
	NetworkManager.local_table = null

	deck_select_p1.set_header(tr("STR_DS_P1_DECK"))
	deck_select_p2.set_header(tr("STR_DS_P2_DECK"))

	deck_select_p1.deck_selected.connect(_on_p1_deck_selected)
	deck_select_p2.deck_selected.connect(_on_p2_deck_selected)

	# DeckSelect's _ready fires before ours, so it may have already selected a deck
	if not deck_select_p1.current_selection.is_empty():
		_on_p1_deck_selected(deck_select_p1.current_selection)
	if not deck_select_p2.current_selection.is_empty():
		_on_p2_deck_selected(deck_select_p2.current_selection)

	# Check for saved reconnect session (client only — host has no saved game state after restart)
	if GameSettings.has_valid_reconnect_session() and not GameSettings.reconnect_is_host:
		_show_reconnect_dialog()

	_wire_pad_mesh()
	_build_pad_hint_row()
	GamepadHelper.push_focus_context(self, _default_focus_control)


## Deliberate pad mesh for the whole menu — default spatial nav is replaced by
## an explicit graph so every dpad press is deterministic. Shape: deck pickers
## row on top (P2 exits right to the Options/Sound/Music rail, which returns
## left to P2), the center stack runs top-to-bottom, its left edge lands on
## Discord and its right edge on Extras (except Solo v Bot, whose right is the
## gear), and all three corner buttons (Discord, Patreon, Extras) route back
## into Tutorial, the stack's foot. Outer edges self-loop so the dpad can't fall off the
## mesh. update_button stays unwired: it is hidden by default and a neighbor
## pointing at a hidden control dead-ends navigation.
func _wire_pad_mesh() -> void:
	var p1_picker: Control = deck_select_p1.pad_focus_targets()[0]
	var p2_picker: Control = deck_select_p2.pad_focus_targets()[0]

	_wire_neighbors(p1_picker, p1_picker, p2_picker, p1_picker, start_button)
	_wire_neighbors(p2_picker, p1_picker, options_button, p2_picker, start_button)

	_wire_neighbors(options_button, p2_picker, options_button, options_button, sound_button)
	_wire_neighbors(sound_button, p2_picker, sound_button, options_button, music_button)
	_wire_neighbors(music_button, p2_picker, music_button, sound_button, extras_button)

	# All Together sits below Solo v Bot where it is shown (_ready).
	var below_bot: Control = all_together_button if all_together_button.visible else lan_button
	_wire_neighbors(start_button, discord_button, extras_button, p1_picker, solo_bot_button)
	_wire_neighbors(solo_bot_button, discord_button, bot_config_button, start_button, below_bot)
	_wire_neighbors(bot_config_button, solo_bot_button, bot_config_button, start_button, below_bot)
	_wire_neighbors(all_together_button, discord_button, extras_button, solo_bot_button, lan_button)
	_wire_neighbors(lan_button, discord_button, extras_button,
			all_together_button if all_together_button.visible else solo_bot_button, online_button)
	_wire_neighbors(online_button, discord_button, extras_button, lan_button, deck_builder_button)
	_wire_neighbors(deck_builder_button, discord_button, extras_button, online_button, tutorial_button)
	_wire_neighbors(tutorial_button, discord_button, extras_button, deck_builder_button, discord_button)

	_wire_neighbors(discord_button, discord_button, tutorial_button, tutorial_button, patreon_button)
	_wire_neighbors(patreon_button, patreon_button, tutorial_button, discord_button, patreon_button)
	_wire_neighbors(extras_button, tutorial_button, extras_button, music_button, extras_button)


func _wire_neighbors(from: Control, left: Control, right: Control, top: Control, bottom: Control) -> void:
	from.focus_neighbor_left = from.get_path_to(left)
	from.focus_neighbor_right = from.get_path_to(right)
	from.focus_neighbor_top = from.get_path_to(top)
	from.focus_neighbor_bottom = from.get_path_to(bottom)


## Bottom-center "A Confirm" hint — replaces the old on-button glyph.
## OverlayHintRow hides itself in pointer mode and on mobile.
func _build_pad_hint_row() -> void:
	_pad_hint_row = OverlayHintRow.new()
	add_child(_pad_hint_row)
	_pad_hint_row.set_anchors_and_offsets_preset(
			Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 10)
	_pad_hint_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pad_hint_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var hints: Array[Dictionary] = [{"action": &"pad_confirm", "text": tr("STR_MENU_HINT_CONFIRM")}]
	_pad_hint_row.set_hints(hints)


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


func _default_focus_control() -> Control:
	for btn: Button in [solo_bot_button, start_button, lan_button, online_button, deck_builder_button]:
		if btn.visible and not btn.disabled:
			return btn
	return options_button


func _on_p1_deck_selected(deck_name: String) -> void:
	_p1_ready = not deck_name.is_empty() and DecklistManager.select_deck_for_player(0, deck_name)
	_update_start_button()


func _on_p2_deck_selected(deck_name: String) -> void:
	_p2_ready = not deck_name.is_empty() and DecklistManager.select_deck_for_player(1, deck_name)
	_update_start_button()


func _update_start_button() -> void:
	start_button.disabled = not (_p1_ready and _p2_ready)
	solo_bot_button.disabled = not (_p1_ready and _p2_ready)
	if not start_button.disabled:
		start_button.grab_focus()


func _on_start_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.mode = NetworkManager.Mode.SOLO
	# Reset seat in case a previous load-save session set it to 1 — without this
	# the new solo game inherits the stale id and the board renders mirrored.
	NetworkManager.local_player_id = 0
	NetworkManager.change_scene("res://scenes/board/GameBoard.tscn")


func _on_solo_bot_pressed() -> void:
	SfxManager.play("ui_click")
	# Reconcile saved deck weights against the current on-disk deck list.
	# Catches the case where a deck was added or deleted directly via the
	# filesystem without the gear modal being reopened.
	_reconcile_bot_deck_weights()
	BotMatchSetup.apply_saved_settings()
	# Random deck override (replaces P2 dropdown selection if a deck pool is configured)
	if GameSettings.bot_random_deck_enabled:
		var picked := GameSettings.pick_weighted_random_deck()
		if not picked.is_empty():
			DecklistManager.select_deck_for_player(1, picked)
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = 0
	NetworkManager.change_scene("res://scenes/board/GameBoard.tscn")


func _on_all_together_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene(AllTogetherSetup.SCENE_PATH)


func _on_bot_config_pressed() -> void:
	SfxManager.play("ui_click")
	_show_bot_config_popup()


func _reconcile_bot_deck_weights() -> void:
	# Prune entries pointing at decks/folders that no longer exist on disk so
	# the saved cfg stays in sync with the actual deck list.
	var current_decks := {}
	for d in DecklistManager.get_all_decklists():
		current_decks[d] = true
	var current_folders := {}
	for f in DecklistManager.get_all_folders():
		current_folders[f] = true
	var changed := false
	for key in GameSettings.bot_deck_weights.keys():
		if not current_decks.has(key):
			GameSettings.bot_deck_weights.erase(key)
			changed = true
	for key in GameSettings.bot_folder_weights.keys():
		if not current_folders.has(key):
			GameSettings.bot_folder_weights.erase(key)
			changed = true
	if changed:
		GameSettings.save()


func _show_bot_config_popup() -> void:
	var popup := PopupPanel.new()
	popup.exclusive = true

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 0)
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

	var title := Label.new()
	title.text = tr("STR_MENU_BOT_CONFIG")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.9, 0.7, 0.1, 1))
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	# Two-column body: left = bot tuning, right = deck pool
	var columns_hbox := HBoxContainer.new()
	columns_hbox.add_theme_constant_override("separation", 24)
	columns_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 16)
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	columns_hbox.add_child(left_col)
	columns_hbox.add_child(VSeparator.new())
	columns_hbox.add_child(right_col)
	vbox.add_child(columns_hbox)

	# Seed input (with Clear button)
	var seed_row := HBoxContainer.new()
	seed_row.alignment = BoxContainer.ALIGNMENT_CENTER
	seed_row.add_theme_constant_override("separation", 6)
	var seed_label := Label.new()
	seed_label.text = tr("STR_MENU_SEED")
	seed_label.add_theme_font_size_override("font_size", 16)
	seed_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	seed_row.add_child(seed_label)
	var seed_input := LineEdit.new()
	seed_input.placeholder_text = tr("STR_MENU_SEED_PLACEHOLDER")
	seed_input.custom_minimum_size = Vector2(180, 0)
	seed_input.add_theme_font_size_override("font_size", 16)
	seed_input.text = GameSettings.bot_seed_text
	seed_row.add_child(seed_input)
	var seed_clear_btn := Button.new()
	seed_clear_btn.text = tr("STR_COMMON_CLEAR")
	seed_clear_btn.add_theme_font_size_override("font_size", 14)
	seed_clear_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		seed_input.text = ""
	)
	seed_row.add_child(seed_clear_btn)

	# Action speed slider
	var speed_row := VBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 4)
	var speed_label := Label.new()
	speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	speed_label.add_theme_font_size_override("font_size", 16)
	speed_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	speed_row.add_child(speed_label)
	var speed_slider := HSlider.new()
	speed_slider.min_value = 0
	speed_slider.max_value = 10
	speed_slider.step = 1
	speed_slider.value = GameSettings.bot_speed_value
	speed_slider.custom_minimum_size = Vector2(280, 0)
	var update_speed_label := func(val: float):
		if val == 0:
			speed_label.text = tr("STR_MENU_BOT_SPEED_AUTO")
		else:
			speed_label.text = tr("STR_MENU_BOT_SPEED_FMT") % (val * 0.1)
	speed_slider.value_changed.connect(update_speed_label)
	update_speed_label.call(speed_slider.value)
	speed_row.add_child(speed_slider)

	# Playstyle slider
	var playstyle_row := VBoxContainer.new()
	playstyle_row.add_theme_constant_override("separation", 4)
	var playstyle_label := Label.new()
	playstyle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	playstyle_label.add_theme_font_size_override("font_size", 16)
	playstyle_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	playstyle_row.add_child(playstyle_label)
	var playstyle_keys := ["STR_MENU_PLAYSTYLE_AUTOMATIC", "STR_MENU_PLAYSTYLE_INVASION", "STR_MENU_PLAYSTYLE_COUNTER", "STR_MENU_PLAYSTYLE_BALANCED"]
	var playstyle_slider := HSlider.new()
	playstyle_slider.min_value = 0
	playstyle_slider.max_value = 3
	playstyle_slider.step = 1
	playstyle_slider.value = GameSettings.bot_playstyle_value
	playstyle_slider.custom_minimum_size = Vector2(280, 0)
	var update_ps_label := func(val: float):
		playstyle_label.text = tr("STR_MENU_PLAYSTYLE_FMT") % tr(playstyle_keys[int(val)])
	playstyle_slider.value_changed.connect(update_ps_label)
	update_ps_label.call(playstyle_slider.value)
	playstyle_row.add_child(playstyle_slider)

	# Difficulty selector (toggle group)
	var diff_label := Label.new()
	diff_label.text = tr("STR_MENU_BOT_DIFFICULTY")
	diff_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diff_label.add_theme_font_size_override("font_size", 16)
	diff_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))

	var diff_row := HBoxContainer.new()
	diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	diff_row.add_theme_constant_override("separation", 8)
	var diff_group := ButtonGroup.new()
	var difficulties: Array = [
		[tr("STR_MENU_DIFFICULTY_EASY"), BotConfig.Difficulty.EASY, Color(0.3, 0.8, 0.3)],
		[tr("STR_MENU_DIFFICULTY_NORMAL"), BotConfig.Difficulty.NORMAL, Color(0.9, 0.7, 0.1)],
		[tr("STR_MENU_DIFFICULTY_HARD"), BotConfig.Difficulty.HARD, Color(0.9, 0.3, 0.1)],
	]
	var diff_buttons: Array[Control] = []
	for entry in difficulties:
		var btn := Button.new()
		btn.text = entry[0]
		btn.toggle_mode = true
		btn.button_group = diff_group
		btn.custom_minimum_size = Vector2(96, 40)
		btn.add_theme_font_size_override("font_size", 18)
		btn.add_theme_color_override("font_color", entry[2])
		var difficulty: int = entry[1]
		btn.set_meta("difficulty", difficulty)
		if difficulty == GameSettings.bot_difficulty:
			btn.button_pressed = true
		btn.pressed.connect(func(): SfxManager.play("ui_click"))
		diff_row.add_child(btn)
		diff_buttons.append(btn)

	# Format selector (dropdown) — filters the bot's random deck pool by format
	var format_row := VBoxContainer.new()
	format_row.add_theme_constant_override("separation", 4)
	var format_label := Label.new()
	format_label.text = tr("STR_MENU_BOT_FORMAT")
	format_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	format_label.add_theme_font_size_override("font_size", 16)
	format_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	format_row.add_child(format_label)
	var format_option := OptionButton.new()
	format_option.add_theme_font_size_override("font_size", 16)
	format_option.custom_minimum_size = Vector2(280, 0)
	# Head row is "Any" (empty format id, no filtering); rest mirror FormatValidator.FORMATS.
	format_option.add_item(tr("STR_MENU_FORMAT_ANY"), 0)
	format_option.set_item_metadata(0, "")
	for i in range(FormatValidator.FORMATS.size()):
		var format_def: Dictionary = FormatValidator.FORMATS[i]
		var idx := format_option.item_count
		format_option.add_item(tr(format_def["label"]), idx)
		format_option.set_item_metadata(idx, format_def["id"])
		if String(format_def["id"]) == GameSettings.bot_random_deck_format:
			format_option.select(idx)
	format_row.add_child(format_option)

	# Assemble left column in display order: difficulty → format → speed → playstyle → seed
	left_col.add_child(diff_label)
	left_col.add_child(diff_row)
	left_col.add_child(format_row)
	left_col.add_child(speed_row)
	left_col.add_child(playstyle_row)
	left_col.add_child(seed_row)

	# Bot deck section (right column)
	var deck_header_row := HBoxContainer.new()
	deck_header_row.add_theme_constant_override("separation", 8)
	var deck_header_label := Label.new()
	deck_header_label.text = tr("STR_MENU_BOT_DECK")
	deck_header_label.add_theme_font_size_override("font_size", 16)
	deck_header_label.add_theme_color_override("font_color", Color(0.9, 0.7, 0.1))
	deck_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_header_row.add_child(deck_header_label)
	var random_deck_check := CheckBox.new()
	random_deck_check.text = tr("STR_MENU_BOT_DECK_RANDOM")
	random_deck_check.button_pressed = GameSettings.bot_random_deck_enabled
	deck_header_row.add_child(random_deck_check)
	right_col.add_child(deck_header_row)

	# Staged weights — the Edit Deck Pool modal mutates these; main Save commits.
	# Format is also staged here so the deck-pool view receives the pending
	# value (not the saved one) when the user opens it from this popup.
	var pending := {
		"deck_weights": GameSettings.bot_deck_weights.duplicate(),
		"folder_weights": GameSettings.bot_folder_weights.duplicate(),
		"format": GameSettings.bot_random_deck_format,
	}
	format_option.item_selected.connect(func(_idx):
		SfxManager.play("ui_click")
		pending["format"] = String(format_option.get_selected_metadata())
	)

	var rematch_check := CheckBox.new()
	rematch_check.text = tr("STR_MENU_BOT_DECK_RANDOM_REMATCH")
	rematch_check.button_pressed = GameSettings.bot_random_deck_on_rematch
	rematch_check.disabled = not random_deck_check.button_pressed
	right_col.add_child(rematch_check)

	var edit_pool_btn := Button.new()
	edit_pool_btn.text = tr("STR_MENU_BOT_EDIT_POOL")
	edit_pool_btn.custom_minimum_size = Vector2(0, 44)
	edit_pool_btn.add_theme_font_size_override("font_size", 16)
	edit_pool_btn.disabled = not random_deck_check.button_pressed
	right_col.add_child(edit_pool_btn)

	random_deck_check.toggled.connect(func(p):
		edit_pool_btn.disabled = not p
		rematch_check.disabled = not p
	)

	edit_pool_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		_show_deck_pool_popup(popup, pending, random_deck_check.button_pressed)
	)

	vbox.add_child(HSeparator.new())

	# Save / Cancel buttons
	var btn_box := HBoxContainer.new()
	btn_box.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_box.add_theme_constant_override("separation", 12)

	var save_btn := Button.new()
	save_btn.text = tr("STR_COMMON_SAVE")
	save_btn.custom_minimum_size = Vector2(140, 40)
	save_btn.add_theme_font_size_override("font_size", 18)
	save_btn.add_theme_color_override("font_color", Color(0.3, 0.8, 0.3))
	save_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		# Difficulty
		var pressed_diff_btn := diff_group.get_pressed_button()
		if pressed_diff_btn != null:
			GameSettings.bot_difficulty = int(pressed_diff_btn.get_meta("difficulty"))
		# Seed / speed / playstyle
		GameSettings.bot_seed_text = seed_input.text.strip_edges()
		GameSettings.bot_speed_value = int(speed_slider.value)
		GameSettings.bot_playstyle_value = int(playstyle_slider.value)
		# Deck + folder weights (staged via the Edit Deck Pool modal)
		GameSettings.bot_random_deck_enabled = random_deck_check.button_pressed
		GameSettings.bot_random_deck_on_rematch = rematch_check.button_pressed
		GameSettings.bot_random_deck_format = pending["format"]
		GameSettings.bot_deck_weights = pending["deck_weights"]
		GameSettings.bot_folder_weights = pending["folder_weights"]
		GameSettings.save()
		popup.hide()
	)
	btn_box.add_child(save_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = tr("STR_COMMON_CANCEL")
	cancel_btn.custom_minimum_size = Vector2(140, 40)
	cancel_btn.add_theme_font_size_override("font_size", 18)
	cancel_btn.pressed.connect(func(): SfxManager.play("ui_click"); popup.hide())
	btn_box.add_child(cancel_btn)

	vbox.add_child(btn_box)
	margin.add_child(vbox)
	panel.add_child(margin)
	popup.add_child(panel)

	# --- Controller support ---
	# The format dropdown's popup is a focus context of its own — without the
	# registration the focused popup window swallows joypad input entirely
	# (pad B closes the dropdown, not this modal).
	GamepadHelper.register_modal(format_option.get_popup())
	# D-pad mesh: left column top-to-bottom into the shared Save/Cancel row,
	# right column likewise; the difficulty row also exits right into the
	# deck column. Sliders consume ←/→ for their value — ↑/↓ moves off them.
	OverlayGridUtil.wire_band_stack([
		{"row": diff_buttons},
		{"row": [format_option] as Array[Control]},
		{"row": [speed_slider] as Array[Control]},
		{"row": [playstyle_slider] as Array[Control]},
		{"row": [seed_input, seed_clear_btn] as Array[Control]},
		{"row": [save_btn, cancel_btn] as Array[Control]},
	])
	OverlayGridUtil.wire_band_stack([
		{"row": [random_deck_check] as Array[Control]},
		{"row": [rematch_check] as Array[Control]},
		{"row": [edit_pool_btn] as Array[Control]},
		{"row": [save_btn, cancel_btn] as Array[Control]},
	])
	var last_diff: Control = diff_buttons[-1]
	last_diff.focus_neighbor_right = last_diff.get_path_to(random_deck_check)
	random_deck_check.focus_neighbor_left = random_deck_check.get_path_to(last_diff)
	# Pad B closes (cancel semantics — nothing is committed): acts on the
	# leading pad_cancel; the mirrored twins are swallowed so they can't
	# leak into the screen underneath.
	GamepadHelper.wire_pad_close(popup)

	add_child(popup)
	GamepadHelper.register_modal(popup)
	popup.popup_centered()


func _show_deck_pool_popup(parent_popup: Window, pending: Dictionary, random_enabled: bool) -> void:
	# Nested PopupPanel parented to the Bot Config popup, so it's a child Window
	# of that popup (correct z-ordering and lifecycle). exclusive=true means ESC
	# / clicking outside dismisses only the inner.
	var popup := PopupPanel.new()
	popup.exclusive = true
	popup.transient = true

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(820, 720)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.12, 0.12, 0.15, 1.0)
	panel_style.border_color = Color(0.3, 0.3, 0.35, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", panel_style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = tr("STR_MENU_BOT_DECK")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.9, 0.7, 0.1, 1.0))
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	var pool_view := BotPoolView.new()
	pool_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pool_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(pool_view)

	vbox.add_child(HSeparator.new())

	var btn_box := HBoxContainer.new()
	btn_box.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_box.add_theme_constant_override("separation", 12)

	var save_btn := Button.new()
	save_btn.text = tr("STR_COMMON_SAVE")
	save_btn.custom_minimum_size = Vector2(140, 40)
	save_btn.add_theme_font_size_override("font_size", 18)
	save_btn.add_theme_color_override("font_color", Color(0.3, 0.8, 0.3))
	save_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		var dw := pool_view.get_deck_weights()
		var fw := pool_view.get_folder_weights()
		# Stage into the outer Bot Config's pending dict so its Save sees the
		# same values; also commit to GameSettings immediately so the changes
		# survive even if the user dismisses Bot Config via Cancel.
		pending["deck_weights"] = dw
		pending["folder_weights"] = fw
		GameSettings.bot_deck_weights = dw
		GameSettings.bot_folder_weights = fw
		GameSettings.save()
		popup.hide()
	)
	btn_box.add_child(save_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = tr("STR_COMMON_CANCEL")
	cancel_btn.custom_minimum_size = Vector2(140, 40)
	cancel_btn.add_theme_font_size_override("font_size", 18)
	cancel_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		popup.hide()
	)
	btn_box.add_child(cancel_btn)

	vbox.add_child(btn_box)
	popup.add_child(panel)

	# --- Controller support ---
	# One vertical stack: pool chrome, every visible row, Save/Cancel. The
	# rows are torn down on search/collapse, so re-wire on each rebuild.
	var wire_pool_pad := func() -> void:
		var bands: Array[Dictionary] = [{"row": pool_view.pad_header_controls()}]
		bands.append_array(pool_view.pad_row_bands())
		bands.append({"row": [save_btn, cancel_btn] as Array[Control]})
		OverlayGridUtil.wire_band_stack(bands)
	pool_view.rows_rebuilt.connect(wire_pool_pad)
	# Pad B closes the inner popup only (leading pad_cancel, twins swallowed —
	# the parent Bot Config popup never sees the press).
	GamepadHelper.wire_pad_close(popup)

	# Parent to the bot config popup so Godot treats it as a child Window
	# (proper z-order, won't accidentally close the parent).
	parent_popup.add_child(popup)
	popup.popup_hide.connect(popup.queue_free)
	GamepadHelper.register_modal(popup)
	popup.popup_centered()

	# Setup AFTER the popup is in the tree so BotPoolView._ready has run.
	pool_view.setup(pending["deck_weights"].duplicate(), pending["folder_weights"].duplicate())
	pool_view.set_random_enabled(random_enabled)
	pool_view.set_format(String(pending.get("format", "")))


func _on_lan_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene("res://scenes/lobby/LanLobby.tscn")


func _on_online_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene("res://scenes/lobby/OnlinePlay.tscn")


func _on_deck_builder_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene("res://scenes/deck_builder/DeckBuilder.tscn")


func _on_tutorial_pressed() -> void:
	SfxManager.play("ui_click")
	# By path: naming the LessonSelect class here loads the whole game board
	# with this menu, most of a second at the start
	# (hunterdurbin/godzilla-sim-issue-tracker#464).
	NetworkManager.change_scene("res://scenes/tutorial/LessonSelect.tscn")


func _on_extras_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene("res://scenes/menus/Extras.tscn")


func _on_patreon_pressed() -> void:
	SfxManager.play("ui_click")
	ExternalConfirm.open_url(self, PATREON_URL)


func _on_discord_pressed() -> void:
	SfxManager.play("ui_click")
	ExternalConfirm.open_url(self, DISCORD_URL)


func _on_sound_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			GameSettings.sound_volume = VolumeLevels.step(GameSettings.sound_volume, 1)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			GameSettings.sound_volume = VolumeLevels.step(GameSettings.sound_volume, -1)
		else:
			return
		GameSettings.save()
		_update_sound_button()
		SfxManager.play("ui_click")


func _on_music_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			GameSettings.music_volume = VolumeLevels.step(GameSettings.music_volume, 1)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			GameSettings.music_volume = VolumeLevels.step(GameSettings.music_volume, -1)
		else:
			return
		SfxManager.play("ui_click")
		GameSettings.save()
		MusicManager.set_volume(GameSettings.music_volume)
		_update_music_button()


func _update_sound_button() -> void:
	sound_button.text = tr("STR_MENU_SOUND_FMT").replace("{VAL}", VolumeLevels.label(GameSettings.sound_volume))


func _update_music_button() -> void:
	music_button.text = tr("STR_MENU_MUSIC_FMT").replace("{VAL}", VolumeLevels.label(GameSettings.music_volume))


func _on_options_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene("res://scenes/menus/Options.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and OS.get_name() == "Android":
		AppQuit.quit(get_tree())


# -- Update dialog ------------------------------------------------------------

func _on_update_available(update: Dictionary) -> void:
	var is_skipped := UpdateCheckerScript.skip_key(update) == GameSettings.skipped_version
	if is_skipped or UpdateChecker.later_dismissed:
		_show_update_button()
		return
	_show_update_dialog(update)


func _show_update_button() -> void:
	update_button.visible = true
	# Reconnect in case this is called multiple times
	if update_button.pressed.is_connected(_on_update_button_pressed):
		update_button.pressed.disconnect(_on_update_button_pressed)
	update_button.pressed.connect(_on_update_button_pressed)


func _on_update_button_pressed() -> void:
	SfxManager.play("ui_click")
	_show_update_dialog(UpdateChecker.pending_update)


## One dialog for both offers: the same-channel update ("Update Now") and a
## channel switch ("Switch to Stable" for unstable builds, "Switch to
## Unstable" for release builds that opted in) with a note on whether
## decks/settings carry over on this platform.
func _show_update_dialog(update: Dictionary) -> void:
	var current: String = ProjectSettings.get_setting("application/config/version", "")
	var same: Dictionary = update.get("same_channel", {})
	var cross: Dictionary = update.get("channel_switch", {})
	var popup := PopupPanel.new()
	popup.exclusive = true

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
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

	var title := Label.new()
	title.text = tr("STR_MENU_UPDATE_AVAILABLE")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.9, 0.3, 0.1, 1))
	vbox.add_child(title)

	var info := Label.new()
	if same.is_empty():
		info.text = tr("STR_MENU_UPDATE_CURRENT_FMT") % current
	else:
		info.text = tr("STR_MENU_UPDATE_VERSIONS_FMT") % [current, same["tag"]]
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 18)
	vbox.add_child(info)

	vbox.add_child(HSeparator.new())

	# Everything below the separator; swapped for progress UI once an
	# in-app install starts.
	var choices := VBoxContainer.new()
	choices.add_theme_constant_override("separation", 8)

	var start_offer := func(offer: Dictionary) -> void:
		var url: String = offer["download_url"]
		if UpdateInstaller.can_install(offer):
			_start_in_app_update(popup, vbox, choices, offer)
			return
		OS.shell_open(url if not url.is_empty() else String(offer["release_url"]))
		popup.hide()

	if not same.is_empty():
		var update_btn := _make_update_dialog_button(tr("STR_MENU_UPDATE_NOW"), start_offer.bind(same))
		update_btn.custom_minimum_size = Vector2(200, 45)
		update_btn.add_theme_font_size_override("font_size", 20)
		choices.add_child(update_btn)

	if not cross.is_empty():
		var to_unstable: bool = cross.get("channel", "") == "unstable"
		var cross_label := Label.new()
		cross_label.text = tr("STR_MENU_UPDATE_UNSTABLE_AVAILABLE_FMT" if to_unstable else "STR_MENU_UPDATE_STABLE_AVAILABLE_FMT") % cross["tag"]
		cross_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cross_label.add_theme_font_size_override("font_size", 18)
		choices.add_child(cross_label)

		var keeps_data := UpdateCheckerScript.channel_switch_keeps_data()
		var data_note := Label.new()
		var prefix := "STR_MENU_UPDATE_UNSTABLE_" if to_unstable else "STR_MENU_UPDATE_STABLE_"
		data_note.text = tr(prefix + ("KEEPS_DATA" if keeps_data else "SEPARATE_DATA"))
		data_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		data_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		data_note.custom_minimum_size = Vector2(412, 0)
		data_note.add_theme_font_size_override("font_size", 15)
		data_note.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8) if keeps_data else Color(0.95, 0.7, 0.3))
		choices.add_child(data_note)

		var switch_text := tr("STR_MENU_UPDATE_SWITCH_UNSTABLE" if to_unstable else "STR_MENU_UPDATE_SWITCH_STABLE")
		choices.add_child(_make_update_dialog_button(switch_text, start_offer.bind(cross)))

	var on_skip := func():
		GameSettings.skipped_version = UpdateCheckerScript.skip_key(update)
		GameSettings.save()
		_show_update_button()
		popup.hide()
	choices.add_child(_make_update_dialog_button(tr("STR_MENU_UPDATE_SKIP"), on_skip))

	var on_later := func():
		UpdateChecker.later_dismissed = true
		popup.hide()
	choices.add_child(_make_update_dialog_button(tr("STR_MENU_UPDATE_LATER"), on_later))

	vbox.add_child(choices)
	margin.add_child(vbox)
	panel.add_child(margin)
	popup.add_child(panel)

	add_child(popup)
	GamepadHelper.register_modal(popup)
	popup.popup_centered()


## Replaces the dialog's choices with download progress, then a "Restart
## now" once the new version is staged ("Install" on Android, which opens
## Android's installer and stays for another try). The popup re-opens itself if
## dismissed while an update is in flight; Cancel is the way out.
func _start_in_app_update(popup: PopupPanel, vbox: VBoxContainer, choices: Control, offer: Dictionary) -> void:
	vbox.remove_child(choices)
	choices.queue_free()
	var download_url: String = offer["download_url"]
	var release_url: String = offer["release_url"]

	var status := Label.new()
	status.text = tr("STR_MENU_UPDATE_DOWNLOADING")
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(412, 0)
	status.add_theme_font_size_override("font_size", 18)
	vbox.add_child(status)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(412, 24)
	bar.show_percentage = false
	vbox.add_child(bar)

	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	vbox.add_child(actions)

	var installer := UpdateInstaller.new()
	popup.add_child(installer)
	popup.popup_hide.connect(func():
		if installer.busy:
			popup.popup_centered.call_deferred()
	)

	var set_actions := func(buttons: Array) -> void:
		for child in actions.get_children():
			actions.remove_child(child)
			child.queue_free()
		for b: Button in buttons:
			actions.add_child(b)
		popup.reset_size.call_deferred()
		GamepadHelper.refocus()

	var on_cancel := func():
		installer.cancel()
		UpdateChecker.later_dismissed = true
		_show_update_button()
		popup.hide()
	set_actions.call([_make_update_dialog_button(tr("STR_MENU_UPDATE_CANCEL"), on_cancel)])

	installer.progress.connect(func(downloaded: int, total: int):
		if total > 0:
			bar.max_value = total
			bar.value = downloaded
			status.text = tr("STR_MENU_UPDATE_DOWNLOADING_FMT") % [downloaded / 1048576.0, total / 1048576.0]
		else:
			status.text = tr("STR_MENU_UPDATE_DOWNLOADING")
	)
	installer.status_changed.connect(func(stage: String):
		if stage == UpdateInstaller.STAGE_INSTALLING:
			status.text = tr("STR_MENU_UPDATE_INSTALLING")
			bar.indeterminate = true
	)
	installer.ready_to_restart.connect(func():
		bar.indeterminate = false
		bar.value = bar.max_value
		if installer.opens_package():
			status.text = tr("STR_MENU_UPDATE_READY_ANDROID")
			set_actions.call([
				_make_update_dialog_button(tr("STR_MENU_UPDATE_INSTALL"), installer.open_package),
				_make_update_dialog_button(tr("STR_MENU_UPDATE_CANCEL"), on_cancel),
			])
			return
		status.text = tr("STR_MENU_UPDATE_READY")
		var restart_button := _make_update_dialog_button(tr("STR_MENU_UPDATE_RESTART"), installer.restart)
		# One restart: a second click would swap the install in again.
		restart_button.pressed.connect(func() -> void: restart_button.disabled = true)
		set_actions.call([
			restart_button,
			_make_update_dialog_button(tr("STR_MENU_UPDATE_CANCEL"), on_cancel),
		])
	)
	installer.failed.connect(func(reason: String):
		status.text = tr("STR_MENU_UPDATE_FAILED_FMT") % reason
		bar.indeterminate = false
		bar.hide()
		var on_manual := func():
			OS.shell_open(download_url if not download_url.is_empty() else release_url)
			popup.hide()
		var on_later := func():
			UpdateChecker.later_dismissed = true
			_show_update_button()
			popup.hide()
		set_actions.call([
			_make_update_dialog_button(tr("STR_MENU_UPDATE_MANUAL"), on_manual),
			_make_update_dialog_button(tr("STR_MENU_UPDATE_LATER"), on_later),
		])
	)

	installer.start(offer)


func _make_update_dialog_button(text: String, on_pressed: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(200, 40)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 18)
	btn.pressed.connect(func():
		SfxManager.play("ui_click")
		on_pressed.call()
	)
	return btn


# -- Reconnect dialog ----------------------------------------------------------

func _show_reconnect_dialog() -> void:
	var saved_code := GameSettings.reconnect_room_code

	var popup := PopupPanel.new()
	popup.exclusive = true

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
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

	var title := Label.new()
	title.text = tr("STR_MENU_RECONNECT_TITLE")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.9, 0.7, 0.1, 1))
	vbox.add_child(title)

	var info := Label.new()
	info.text = tr("STR_MENU_RECONNECT_PROMPT")
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 18)
	vbox.add_child(info)

	vbox.add_child(HSeparator.new())

	var btn_box := VBoxContainer.new()
	btn_box.add_theme_constant_override("separation", 8)

	var status_label := Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 16)
	status_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	status_label.visible = false
	vbox.add_child(status_label)

	var reconnect_btn := Button.new()
	reconnect_btn.text = tr("STR_MENU_RECONNECT")
	reconnect_btn.custom_minimum_size = Vector2(200, 45)
	reconnect_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reconnect_btn.add_theme_font_size_override("font_size", 20)
	reconnect_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		reconnect_btn.disabled = true
		reconnect_btn.text = tr("STR_MENU_CONNECTING")
		status_label.text = tr("STR_MENU_RECONNECT_CONNECTING")
		status_label.visible = true

		# Dedicated-server session (seat token saved): rejoin via RECONNECT.
		if not GameSettings.reconnect_token.is_empty():
			print("[Reconnect] Resuming dedicated-server session '%s'" % saved_code)
			var resume_err: Error = await NetworkManager.resume_online_session(
				saved_code,
				GameSettings.reconnect_token,
				GameSettings.reconnect_format,
				GameSettings.reconnect_is_public,
			)
			if resume_err == OK:
				popup.hide()
			else:
				var resume_msg := tr("STR_MENU_ERR_TIMEOUT") if resume_err == ERR_TIMEOUT else tr("STR_MENU_ERR_CODE_FMT") % resume_err
				status_label.text = tr("STR_MENU_RECONNECT_FAILED_FMT") % resume_msg
				reconnect_btn.text = tr("STR_MENU_RETRY")
				reconnect_btn.disabled = false
			return

		print("[Reconnect] Attempting join_online('%s')" % saved_code)
		var err: Error = await NetworkManager.join_online(
			saved_code, GameSettings.reconnect_format, GameSettings.reconnect_is_public, true)
		print("[Reconnect] join_online returned: %d, version_verified=%s" % [err, NetworkManager.version_verified])
		if err == OK:
			NetworkManager.is_in_game = true
			# Version exchange happens during join_online. Poll briefly
			# in case the host's response arrives on the next frame.
			if not NetworkManager.version_verified:
				status_label.text = tr("STR_MENU_RECONNECT_VERIFYING")
				var elapsed := 0.0
				while elapsed < NetworkManager.VERSION_TIMEOUT and not NetworkManager.version_verified:
					await get_tree().create_timer(0.1).timeout
					elapsed += 0.1
			print("[Reconnect] version_verified=%s" % NetworkManager.version_verified)
			if NetworkManager.version_verified:
				popup.hide()
				# The host kept this seat's deck: the menu's pick is not it.
				DecklistManager.clear_selections()
				NetworkManager.change_scene("res://scenes/board/GameBoard.tscn")
			else:
				status_label.text = tr("STR_MENU_RECONNECT_VERSION_MISMATCH")
				reconnect_btn.text = tr("STR_MENU_RECONNECT")
				reconnect_btn.disabled = false
				GameSettings.clear_reconnect_session()
				NetworkManager.disconnect_game()
		else:
			var err_msg := tr("STR_MENU_ERR_TIMEOUT") if err == ERR_TIMEOUT else tr("STR_MENU_ERR_CODE_FMT") % err
			status_label.text = tr("STR_MENU_RECONNECT_FAILED_FMT") % err_msg
			print("[Reconnect] Connection failed: %s" % err_msg)
			reconnect_btn.text = tr("STR_MENU_RETRY")
			reconnect_btn.disabled = false
	)
	btn_box.add_child(reconnect_btn)

	var dismiss_btn := Button.new()
	dismiss_btn.text = tr("STR_MENU_DISMISS")
	dismiss_btn.custom_minimum_size = Vector2(200, 40)
	dismiss_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dismiss_btn.add_theme_font_size_override("font_size", 18)
	dismiss_btn.pressed.connect(func():
		SfxManager.play("ui_click")
		GameSettings.clear_reconnect_session()
		popup.hide()
	)
	btn_box.add_child(dismiss_btn)

	vbox.add_child(btn_box)
	margin.add_child(vbox)
	panel.add_child(margin)
	popup.add_child(panel)

	add_child(popup)
	GamepadHelper.register_modal(popup)
	popup.popup_centered()

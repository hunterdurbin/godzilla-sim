extends GdUnitTestSuite

## Main-menu pad mesh: the whole screen is deliberately wired into an
## explicit focus graph (not just default spatial nav) — deck pickers, the
## Options/Sound/Music rail, the center stack (Tutorial at its foot), and
## the corner buttons — and
## pressing Patreon/Discord prompts a leave-the-game confirmation instead of
## opening the browser directly. All Together is in the mesh only where it is
## offered: in a run from the editor, never in an exported build
## (hunterdurbin/godzilla-sim-issue-tracker#461), nor on the mobile layout.

const BuildKind := preload("res://tests/fixtures/build_kind.gd")
const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const MODAL_META := &"_gamepad_modal"

var _menu: Control
var _opened: Array = []
var _build: Dictionary = {}
var _settings: Dictionary = {}


func before_test() -> void:
	GamepadHelper._cancel_swallow_frame = -100  # no stale twin swallow
	var opened: Array = []
	_opened = opened
	ExternalConfirm._shell_open = func(target: String) -> void: opened.append(target)
	_build = BuildKind.enter(BuildKind.EDITOR)
	_settings = SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = false
	_open_menu()


func _open_menu() -> void:
	_menu = auto_free(load("res://scenes/menus/MainMenu.tscn").instantiate())
	add_child(_menu)


## The menu as a `build` kind shows it, in place of the one open.
func _reopen(build: String, mobile: bool = false) -> void:
	_menu.free()
	BuildKind.enter(build)
	GameSettings.use_mobile_layout = mobile
	_open_menu()


func after_test() -> void:
	BuildKind.restore(_build)
	SettingsOverride.restore(_settings)
	ExternalConfirm._shell_open = Callable(OS, "shell_open")


func _neighbor(from: Control, path: NodePath) -> Control:
	assert_bool(path.is_empty()) \
		.override_failure_message("no focus neighbor wired on %s" % from.name).is_false()
	return from.get_node(path) as Control


func test_social_buttons_are_meshed() -> void:
	for button: Control in [_menu.patreon_button, _menu.discord_button]:
		assert_bool(GamepadHelper.has_focus_neighbors(button)) \
			.override_failure_message("unmeshed social button: %s" % button.name).is_true()
	assert_object(_neighbor(_menu.discord_button, _menu.discord_button.focus_neighbor_bottom)) \
		.is_same(_menu.patreon_button)
	assert_object(_neighbor(_menu.patreon_button, _menu.patreon_button.focus_neighbor_top)) \
		.is_same(_menu.discord_button)
	assert_object(_neighbor(_menu.patreon_button, _menu.patreon_button.focus_neighbor_right)) \
		.is_same(_menu.tutorial_button)
	assert_object(_neighbor(_menu.extras_button, _menu.extras_button.focus_neighbor_left)) \
		.is_same(_menu.tutorial_button)
	assert_object(_neighbor(_menu.tutorial_button, _menu.tutorial_button.focus_neighbor_bottom)) \
		.is_same(_menu.discord_button)


func test_full_menu_mesh() -> void:
	assert_bool(_menu.all_together_button.is_visible_in_tree()).is_true()
	_assert_full_mesh(true)


func test_without_all_together_the_stack_closes_up() -> void:
	for kind: Array in [[BuildKind.STABLE, false], [BuildKind.HOTFIX, false],
			[BuildKind.UNSTABLE, false], [BuildKind.STABLE, true],
			[BuildKind.UNSTABLE, true], [BuildKind.EDITOR, true]]:
		_reopen(kind[0], kind[1])
		assert_bool(_menu.all_together_button.is_visible_in_tree()) \
			.override_failure_message("All Together shown: %s" % [kind]).is_false()
		_assert_full_mesh(false)


## Tab and Shift+Tab walk every focusable control; neither they nor the
## arrows may land on the hidden button.
func test_no_key_reaches_all_together_in_an_exported_build(kind: String, test_parameters := [
		[BuildKind.STABLE], [BuildKind.UNSTABLE]]) -> void:
	_reopen(kind)
	var seen: Array[Control] = [_menu.solo_bot_button]
	while not seen.is_empty():
		var from: Control = seen.pop_back()
		if from.has_meta(&"_walked"):
			continue
		from.set_meta(&"_walked", true)
		assert_object(from).is_not_same(_menu.all_together_button)
		for next: Control in [from.find_next_valid_focus(), from.find_prev_valid_focus(),
				from.find_valid_focus_neighbor(SIDE_LEFT), from.find_valid_focus_neighbor(SIDE_RIGHT),
				from.find_valid_focus_neighbor(SIDE_TOP), from.find_valid_focus_neighbor(SIDE_BOTTOM)]:
			if next != null:
				seen.append(next)
	assert_bool(_menu.lan_button.has_meta(&"_walked")).is_true()


func test_an_exported_build_leaves_no_gap_in_the_stack(kind: String, test_parameters := [
		[BuildKind.STABLE], [BuildKind.UNSTABLE]]) -> void:
	await get_tree().process_frame
	var step: float = _menu.online_button.global_position.y - _menu.lan_button.global_position.y
	_reopen(kind)
	await get_tree().process_frame
	assert_float(_menu.lan_button.global_position.y - _menu.solo_bot_button.global_position.y) \
		.is_equal_approx(step, 1.0)


func _assert_full_mesh(with_all_together: bool) -> void:
	var p1: Control = _menu.deck_select_p1.pad_focus_targets()[0]
	var p2: Control = _menu.deck_select_p2.pad_focus_targets()[0]
	var start: Control = _menu.start_button
	var bot: Control = _menu.solo_bot_button
	var gear: Control = _menu.bot_config_button
	var together: Control = _menu.all_together_button
	var lan: Control = _menu.lan_button
	var online: Control = _menu.online_button
	var builder: Control = _menu.deck_builder_button
	var tutorial: Control = _menu.tutorial_button
	var options: Control = _menu.options_button
	var sound: Control = _menu.sound_button
	var music: Control = _menu.music_button
	var discord: Control = _menu.discord_button
	var patreon: Control = _menu.patreon_button
	var extras: Control = _menu.extras_button
	# Without All Together, Solo v Bot and LAN are each other's neighbours.
	var below_bot: Control = together if with_all_together else lan
	var above_lan: Control = together if with_all_together else bot

	# {node: [left, right, top, bottom]} — self means the edge self-loops.
	var mesh := {
		p1: [p1, p2, p1, start],
		p2: [p1, options, p2, start],
		options: [p2, options, options, sound],
		sound: [p2, sound, options, music],
		music: [p2, music, sound, extras],
		start: [discord, extras, p1, bot],
		bot: [discord, gear, start, below_bot],
		gear: [bot, gear, start, below_bot],
		lan: [discord, extras, above_lan, online],
		online: [discord, extras, lan, builder],
		builder: [discord, extras, online, tutorial],
		tutorial: [discord, extras, builder, discord],
		discord: [discord, tutorial, tutorial, patreon],
		patreon: [patreon, tutorial, discord, patreon],
		extras: [tutorial, extras, music, extras],
	}
	if with_all_together:
		mesh[together] = [discord, extras, bot, lan]
	for from: Control in mesh:
		var expected: Array = mesh[from]
		var paths: Array[NodePath] = [
			from.focus_neighbor_left, from.focus_neighbor_right,
			from.focus_neighbor_top, from.focus_neighbor_bottom,
		]
		for i in range(4):
			assert_object(_neighbor(from, paths[i])) \
				.override_failure_message("%s neighbor %d wrong on %s" % [
					["left", "right", "top", "bottom"][i], i, from.name]) \
				.is_same(expected[i])


func _last_confirm_dialog() -> ConfirmationDialog:
	var dialog: ConfirmationDialog = null
	for child in _menu.get_children():
		if child is ConfirmationDialog:
			dialog = child
	assert_object(dialog).override_failure_message("no confirm dialog opened").is_not_null()
	return dialog


func test_patreon_press_prompts_instead_of_opening() -> void:
	_menu._on_patreon_pressed()
	var dialog := _last_confirm_dialog()
	assert_bool(dialog.has_meta(MODAL_META)) \
		.override_failure_message("leave-game confirm is not a registered modal").is_true()
	assert_str(dialog.dialog_text).contains("patreon.com")
	assert_array(_opened) \
		.override_failure_message("Patreon opened without confirmation").is_empty()
	dialog.confirmed.emit()
	assert_array(_opened).contains_exactly([_menu.PATREON_URL])


func test_discord_press_prompts_instead_of_opening() -> void:
	_menu._on_discord_pressed()
	var dialog := _last_confirm_dialog()
	assert_str(dialog.dialog_text).contains("discord.gg")
	assert_array(_opened).is_empty()

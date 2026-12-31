extends GdUnitTestSuite

## The in-app update on Android: the .apk is downloaded and checked like the
## desktop zip, then opened in Android's installer while the game keeps
## running, as often as the player asks
## (hunterdurbin/godzilla-sim-issue-tracker#447). The build kind, the platform
## and the OS call are stand-ins; the download comes from this machine.

const FileServer := preload("res://tests/fixtures/file_server.gd")
const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const APK := "the new version"
const STAGING := "user://.update_staging"

var _opened: Array[String] = []
var _open_result: Error = OK
var _server: FileServer
var _settings: Dictionary = {}
var _later: bool = false


func before_test() -> void:
	_opened = []
	_open_result = OK
	_settings = SettingsOverride.enter_memory_only()
	_later = UpdateChecker.later_dismissed
	UpdateInstaller._os_name = "Android"
	UpdateInstaller._exported = true
	UpdateInstaller._shell_open = func(path: String) -> Error:
		_opened.append(path)
		return _open_result
	_server = auto_free(FileServer.new())
	add_child(_server)


func after_test() -> void:
	UpdateInstaller._os_name = OS.get_name()
	UpdateInstaller._exported = OS.has_feature("template") and not OS.has_feature("editor")
	UpdateInstaller._shell_open = Callable(OS, "shell_open")
	UpdateInstaller.remove_recursive(STAGING)
	UpdateChecker.later_dismissed = _later
	SettingsOverride.restore(_settings)


func _offer(switch_channel := false, sha := APK.sha256_text()) -> Dictionary:
	var content := APK.to_utf8_buffer()
	return {
		"tag": "v0.1.13-unstable.1", "channel": "unstable",
		"download_url": _server.serve(content), "release_url": "https://x/release",
		"size": content.size(), "sha256": sha, "switch_channel": switch_channel,
	}


func _staged_files() -> PackedStringArray:
	return DirAccess.get_files_at(STAGING) if DirAccess.dir_exists_absolute(STAGING) else PackedStringArray()


## An installer whose download of `offer` has ended, and what it said.
func _downloaded(offer: Dictionary) -> Array:
	var installer: UpdateInstaller = auto_free(UpdateInstaller.new())
	add_child(installer)
	var said: Array[String] = []
	installer.ready_to_restart.connect(func() -> void: said.append("ready"))
	installer.failed.connect(func(reason: String) -> void: said.append(reason))
	installer.start(offer)
	await _until(func() -> bool: return not said.is_empty())
	return [installer, said]


func _until(done: Callable) -> void:
	for i in 600:
		if done.call():
			return
		await get_tree().process_frame


# -- Which offers ------------------------------------------------------------

func test_an_exported_android_build_updates_itself() -> void:
	assert_bool(UpdateInstaller.can_self_update()).is_true()
	UpdateInstaller._os_name = "iOS"
	assert_bool(UpdateInstaller.can_self_update()).is_false()
	UpdateInstaller._os_name = "Android"
	UpdateInstaller._exported = false
	assert_bool(UpdateInstaller.can_self_update()).is_false()


func test_the_other_channel_stays_in_the_browser_on_android_only() -> void:
	var same := {"download_url": "https://x/a", "switch_channel": false}
	var other := {"download_url": "https://x/a", "switch_channel": true}
	assert_bool(UpdateInstaller.can_install(same)).is_true()
	assert_bool(UpdateInstaller.can_install(other)).is_false()
	assert_bool(UpdateInstaller.can_install({"download_url": "", "switch_channel": false})).is_false()
	UpdateInstaller._os_name = "macOS" if OS.get_name() == "macOS" else "Linux"
	assert_bool(UpdateInstaller.can_install(other)).is_equal(UpdateInstaller.can_self_update())


func test_the_update_is_staged_in_the_games_own_folder() -> void:
	var target := UpdateInstaller.install_target("", "Android")
	assert_str(target.get("kind", "")).is_equal("apk")
	assert_str(String(target.get("dir", "")).path_join(UpdateInstaller.STAGING_DIR_NAME)).is_equal(STAGING)


# -- Download, open, open again -----------------------------------------------

func test_the_checked_apk_opens_in_androids_installer() -> void:
	var run: Array = await _downloaded(_offer())
	assert_array(run[1]).is_equal(["ready"])
	assert_array(_opened).is_empty()  # the player asks for it

	run[0].open_package()
	assert_int(_opened.size()).is_equal(1)
	# Godot hands a path from "/" to Android as a file; the type comes from .apk.
	assert_str(_opened[0]).is_equal(ProjectSettings.globalize_path(STAGING.path_join("update.apk")))
	assert_bool(_opened[0].is_absolute_path()).is_true()
	assert_str(FileAccess.get_file_as_string(_opened[0])).is_equal(APK)


func test_opening_again_downloads_nothing() -> void:
	var run: Array = await _downloaded(_offer())
	run[0].open_package()
	run[0].open_package()
	assert_int(_opened.size()).is_equal(2)
	assert_str(_opened[1]).is_equal(_opened[0])
	assert_int(_server.requests).is_equal(1)
	assert_array(run[1]).is_equal(["ready"])
	assert_bool(run[0].busy).is_true()


func test_an_apk_with_the_wrong_checksum_is_never_opened() -> void:
	var run: Array = await _downloaded(_offer(false, "0".repeat(64)))
	assert_str(run[1][0]).contains("checksum")
	run[0].open_package()
	assert_array(_opened).is_empty()
	assert_array(_staged_files()).is_empty()


func test_an_installer_that_does_not_open_fails_the_update() -> void:
	var run: Array = await _downloaded(_offer())
	_open_result = ERR_CANT_OPEN
	run[0].open_package()
	assert_int(run[1].size()).is_equal(2)
	assert_bool(run[0].busy).is_false()
	assert_array(_staged_files()).is_empty()


func test_a_file_that_is_gone_fails_the_update() -> void:
	var run: Array = await _downloaded(_offer())
	DirAccess.remove_absolute(STAGING.path_join("update.apk"))
	run[0].open_package()
	assert_int(run[1].size()).is_equal(2)
	assert_array(_opened).is_empty()


func test_cancel_deletes_the_download() -> void:
	var run: Array = await _downloaded(_offer())
	assert_array(_staged_files()).contains(["update.apk"])
	run[0].cancel()
	assert_array(_staged_files()).is_empty()
	assert_bool(run[0].busy).is_false()


func test_the_next_start_deletes_the_download() -> void:
	await _downloaded(_offer())
	assert_array(_staged_files()).contains(["update.apk"])
	UpdateInstaller.cleanup_leftovers()
	assert_bool(DirAccess.dir_exists_absolute(STAGING)).is_false()
	assert_bool(DirAccess.dir_exists_absolute("user://")).is_true()


# -- The dialog ---------------------------------------------------------------

func _buttons(popup: Node) -> Dictionary:
	var found := {}
	for button: Button in popup.find_children("*", "Button", true, false):
		if not button.is_queued_for_deletion():
			found[button.text] = button
	return found


## The main menu's dialog after "Update Now", once the download is over.
func _dialog_after_download() -> PopupPanel:
	var menu: Control = auto_free(load("res://scenes/menus/MainMenu.tscn").instantiate())
	add_child(menu)
	menu._show_update_dialog({"same_channel": _offer(), "channel_switch": {}})
	var popup: PopupPanel = menu.get_children().filter(func(c: Node) -> bool: return c is PopupPanel).back()
	_buttons(popup)[tr("STR_MENU_UPDATE_NOW")].pressed.emit()
	await _until(func() -> bool: return _buttons(popup).has(tr("STR_MENU_UPDATE_INSTALL")))
	return popup


func test_the_dialog_opens_the_installer_as_often_as_asked() -> void:
	var popup := await _dialog_after_download()
	var labels := popup.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	assert_array(labels).contains([tr("STR_MENU_UPDATE_READY_ANDROID")])
	assert_bool(_buttons(popup).has(tr("STR_MENU_UPDATE_RESTART"))).is_false()

	var closed: Array[bool] = []
	popup.popup_hide.connect(func() -> void: closed.append(true))
	for times in [1, 2]:
		var install: Button = _buttons(popup)[tr("STR_MENU_UPDATE_INSTALL")]
		assert_bool(install.disabled).is_false()
		install.pressed.emit()
		assert_int(_opened.size()).is_equal(times)
		# Android's installer takes the focus from the game, which closes popups.
		popup.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
		await get_tree().process_frame
		await get_tree().process_frame
		assert_int(closed.size()).is_equal(times)
		assert_bool(popup.visible).is_true()
	assert_int(_server.requests).is_equal(1)


func test_the_dialog_offers_the_browser_when_the_installer_does_not_open() -> void:
	var popup := await _dialog_after_download()
	_open_result = ERR_CANT_OPEN
	_buttons(popup)[tr("STR_MENU_UPDATE_INSTALL")].pressed.emit()
	assert_array(_buttons(popup).keys()).contains_exactly_in_any_order(
			[tr("STR_MENU_UPDATE_MANUAL"), tr("STR_MENU_UPDATE_LATER")])


# -- The Android presets --------------------------------------------------------

func test_the_android_builds_with_updates_may_ask_android_to_install() -> void:
	var presets := ConfigFile.new()
	assert_int(presets.load("res://export_presets.cfg")).is_equal(OK)
	var names: Array[String] = []
	for section in presets.get_sections():
		if presets.get_value(section, "platform", "") != "Android":
			continue
		names.append(presets.get_value(section, "name"))
		var options := section + ".options"
		# A Preview build is offered no update.
		if names.back() == "Android Preview":
			assert_array(Array(presets.get_value(options, "permissions/custom_permissions"))).is_empty()
			continue
		assert_array(Array(presets.get_value(options, "permissions/custom_permissions"))) \
			.contains(["android.permission.REQUEST_INSTALL_PACKAGES"])
		# Another permission, for system apps only.
		assert_bool(presets.get_value(options, "permissions/install_packages")).is_false()
	assert_array(names).contains_exactly_in_any_order(["Android", "Android Unstable", "Android Preview"])

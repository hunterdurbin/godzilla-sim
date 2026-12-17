extends GdUnitTestSuite

## Saved data written before the Format rename
## (hunterdurbin/godzilla-sim-issue-tracker#214: `game_mode` → `format`)
## still loads with its format intact, and is written back under the new keys.

const GameSettingsScript := preload("res://scripts/settings/game_settings.gd")
const DecklistManagerScript := preload("res://scripts/cards/decklist_manager.gd")

## The format-carrying sections of a settings.cfg as `main` wrote them.
const MAIN_SETTINGS_CFG := """[gameplay]

default_game_mode="unrestricted"

[reconnect]

room_code="ABCD"
game_mode="bulkzilla"
"""

## A .deck exactly as `main`'s DecklistManager.save_decklist writes it: the
## file has no format field (legality is computed per format from the cards),
## so nothing in it was renamed.
const MAIN_DECK_FILE := """[monster deck]
1 ESD01-001
1 ESD01-002
1 ESD01-003
1 ESD01-004

[main deck]
2 ESD01-002
4 ESD01-005
2 ESD01-003
4 ESD01-006
2 ESD01-004
4 ESD01-007
4 ESD01-008
4 ESD01-009
4 ESD01-011
4 ESD01-010
4 ESD01-012
2 EPR-004
4 ESD01-013
2 ESD01-014
4 ESD01-015
"""


func _settings_from(cfg_text: String) -> Node:
	var config := ConfigFile.new()
	assert_int(config.parse(cfg_text)).is_equal(OK)
	var settings: Node = auto_free(GameSettingsScript.new())
	settings._apply_config(config)
	return settings


func test_main_settings_cfg_keeps_its_formats() -> void:
	var settings := _settings_from(MAIN_SETTINGS_CFG)
	assert_str(settings.default_format).is_equal("unrestricted")
	assert_str(settings.reconnect_format).is_equal("bulkzilla")


func test_main_settings_cfg_legacy_format_id_is_normalized() -> void:
	var settings := _settings_from("[gameplay]\n\ndefault_game_mode=\"no_rules\"\n")
	assert_str(settings.default_format).is_equal("unrestricted")


func test_new_keys_win_over_legacy_keys() -> void:
	var settings := _settings_from(MAIN_SETTINGS_CFG
			+ "\n[gameplay]\n\ndefault_format=\"rumble_east\"\n"
			+ "\n[reconnect]\n\nformat=\"rumble_west\"\n")
	assert_str(settings.default_format).is_equal("rumble_east")
	assert_str(settings.reconnect_format).is_equal("rumble_west")


func test_saved_settings_use_only_the_new_keys() -> void:
	var config: ConfigFile = _settings_from(MAIN_SETTINGS_CFG)._to_config()
	assert_str(config.get_value("gameplay", "default_format", "")).is_equal("unrestricted")
	assert_str(config.get_value("reconnect", "format", "")).is_equal("bulkzilla")
	assert_bool(config.has_section_key("gameplay", "default_game_mode")).is_false()
	assert_bool(config.has_section_key("reconnect", "game_mode")).is_false()


func test_main_deck_file_validates_under_its_format() -> void:
	var data: Dictionary = DecklistManagerScript.parse_decklist_text(MAIN_DECK_FILE)
	assert_int(data["monster"].size()).is_equal(4)
	for format_id: String in ["rumble_west", "rumble_east", "unrestricted"]:
		assert_array(FormatValidator.validate(format_id, data["monster"], data["main"])) \
				.override_failure_message("main's .deck should be legal in %s" % format_id) \
				.is_empty()

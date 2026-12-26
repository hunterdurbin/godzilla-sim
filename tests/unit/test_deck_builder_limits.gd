extends GdUnitTestSuite

## Deck-building over-limit workflow: adding past 50 main-deck cards / 10
## Step-2 cards is allowed (over-fill then shave down), the per-card copy
## cap still applies, and over-limit decks save normally — legality is
## flagged at deck-select time, not at save time.

const SAVE_NAME := "__gdunit_over_limit_deck__"

var _builder: Control


func before_test() -> void:
	_builder = auto_free(load("res://scenes/deck_builder/DeckBuilder.tscn").instantiate())
	add_child(_builder)
	_builder._format = "rumble_west"


func after_test() -> void:
	DecklistManager.delete_decklist(SAVE_NAME)


func test_main_deck_can_exceed_50() -> void:
	_builder._main_entries = [
		{"card_number": "ESD01-008", "quantity": 46},
		{"card_number": "ESD01-009", "quantity": 4},
	]
	_builder._add_to_main_deck("ESD01-010")
	assert_int(_builder._get_main_deck_total()).is_equal(51)


func test_step2_can_exceed_10() -> void:
	_builder._main_entries = [{"card_number": "ESD01-004", "quantity": 10}]
	_builder._add_to_main_deck("ESD01-012")
	assert_int(_builder._get_step2_count()).is_equal(11)


func test_copy_cap_still_enforced() -> void:
	_builder._main_entries = [{"card_number": "ESD01-010", "quantity": 4}]
	_builder._add_to_main_deck("ESD01-010")
	assert_int(_builder._get_main_deck_total()).is_equal(4)


func test_copy_cap_enforced_in_unrestricted() -> void:
	_builder._format = "unrestricted"
	_builder._main_entries = [{"card_number": "ESD01-010", "quantity": 4}]
	_builder._add_to_main_deck("ESD01-010")
	assert_int(_builder._get_main_deck_total()).is_equal(4)


func test_over_limit_deck_saves_normally() -> void:
	_builder._main_entries = [
		{"card_number": "ESD01-008", "quantity": 46},
		{"card_number": "ESD01-009", "quantity": 4},
		{"card_number": "ESD01-010", "quantity": 1},
	]
	_builder.deck_name_edit.text = SAVE_NAME
	_builder._on_save_pressed()
	assert_bool(SAVE_NAME in DecklistManager.get_all_decklists()).is_true()
	assert_bool(DecklistManager.validate_decklist(SAVE_NAME).is_empty()).is_false()


# --- Format restricted lists (hunterdurbin/godzilla-sim-issue-tracker#343) ---

func test_restricted_0_card_cannot_be_added() -> void:
	_builder._main_entries = []
	assert_bool(_builder._add_to_main_deck("EBP01-079")).is_false()
	assert_int(_builder._get_main_deck_total()).is_equal(0)
	assert_bool(_builder.limit_notice_label.visible).is_true()
	assert_str(_builder.limit_notice_label.text).contains("EBP01-079")


func test_restricted_1_card_stops_at_one() -> void:
	_builder._main_entries = []
	assert_bool(_builder._add_to_main_deck("EBP01-077")).is_true()
	assert_bool(_builder._add_to_main_deck("EBP01-077")).is_false()
	assert_int(_builder._get_main_deck_total()).is_equal(1)


func test_choice_partner_is_blocked() -> void:
	_builder._main_entries = [{"card_number": "EBP02-003", "quantity": 1}]
	assert_bool(_builder._add_to_main_deck("EBP03-035")).is_false()
	assert_str(_builder.limit_notice_label.text).contains("EBP02-003")
	assert_bool(_builder._add_to_main_deck("EBP02-003")).is_true()


func test_restricted_cards_can_be_added_in_unrestricted() -> void:
	_builder._format = "unrestricted"
	_builder._main_entries = []
	for i in 5:
		_builder._add_to_main_deck("EBP01-079")
	assert_int(_builder._get_main_deck_total()).is_equal(4)


func test_blocked_click_leaves_the_deck_unchanged() -> void:
	_builder._showing_monster_tab = false
	_builder._main_entries = []
	var card: Control = auto_free(load("res://scenes/cards/Card.tscn").instantiate())
	card.set_card_data_dict(CardData.CARD_TEMPLATES["EBP01-079"])
	_builder._on_pool_card_clicked(card)
	assert_bool(_builder._has_unsaved_changes).is_false()


func test_banned_monster_cannot_enter_the_monster_deck() -> void:
	_builder._monster_entries = []
	_builder._main_entries = [{"card_number": "EBP03-035", "quantity": 1}]
	_builder._add_to_monster_deck("EBP02-003")
	_builder._add_to_monster_deck("EBP03-016")
	assert_array(_builder._monster_entries).is_empty()


func test_moving_between_decks_never_drops_an_over_limit_card() -> void:
	# A deck built in another format may hold restricted cards; moving one
	# between decks adds no copy, so it must not vanish.
	_builder._monster_entries = [{"card_number": "EBP03-016", "quantity": 1}]
	_builder._main_entries = []
	_builder._move_monster_to_main("EBP03-016")
	assert_int(_builder._get_card_count_in_deck("EBP03-016")).is_equal(1)


func test_monster_tab_stops_at_the_plain_copy_limit() -> void:
	_builder._format = "unrestricted"
	_builder._monster_entries = []
	_builder._main_entries = [{"card_number": "EBP02-003", "quantity": 4}]
	assert_bool(_builder._add_to_monster_deck("EBP02-003")).is_false()
	assert_array(_builder._monster_entries).is_empty()
	assert_bool(_builder.limit_notice_label.visible).is_true()


func test_repicking_the_monster_in_its_slot_adds_no_copy() -> void:
	_builder._monster_entries = [{"card_number": "EBP02-003", "quantity": 1}]
	_builder._main_entries = [{"card_number": "EBP02-003", "quantity": 3}]
	assert_bool(_builder._add_to_monster_deck("EBP02-003")).is_true()
	assert_int(_builder._get_card_count_in_deck("EBP02-003")).is_equal(4)


func test_move_to_main_takes_the_monster_printing_that_is_there() -> void:
	_builder._monster_entries = [{"card_number": "EBP02-003+", "quantity": 1}]
	_builder._main_entries = [{"card_number": "EBP02-003", "quantity": 1}]
	_builder._move_monster_to_main("EBP02-003")
	assert_array(_builder._monster_entries).is_empty()
	assert_int(_builder._get_card_count_in_deck("EBP02-003")).is_equal(2)


func test_move_to_main_without_a_monster_copy_adds_nothing() -> void:
	_builder._monster_entries = []
	_builder._main_entries = []
	_builder._move_monster_to_main("EBP02-003")
	assert_array(_builder._main_entries).is_empty()
	assert_bool(_builder._has_unsaved_changes).is_false()


func test_a_later_change_hides_the_notice() -> void:
	_builder._main_entries = []
	_builder._add_to_main_deck("EBP01-079")
	_builder._update_pool_badges()
	assert_bool(_builder.limit_notice_label.visible).is_false()


func test_pool_badges_show_the_format_limit() -> void:
	_builder._main_entries = [{"card_number": "EBP02-003", "quantity": 1}]
	var wrappers := {}
	for id in ["EBP01-079", "EBP01-077", "EBP02-003", "EBP03-035", "ESD01-010"]:
		var wrapper: Control = _builder._create_card_wrapper(CardData.CARD_TEMPLATES[id], true)
		wrappers[id] = wrapper
		add_child(auto_free(wrapper))
	assert_str(_badge(wrappers["EBP01-079"])).is_equal("0/0")
	assert_str(_badge(wrappers["EBP01-077"])).is_equal("0/1")
	assert_str(_badge(wrappers["EBP02-003"])).is_equal("1/4")
	assert_str(_badge(wrappers["EBP03-035"])).is_equal("0/0")
	assert_str(_badge(wrappers["ESD01-010"])).is_empty()


func _badge(wrapper: Control) -> String:
	for child in wrapper.get_children():
		if child is Label and not child.is_queued_for_deletion():
			return child.text
	return ""

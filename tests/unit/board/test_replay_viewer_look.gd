extends GdUnitTestSuite

## Looking in the replay viewer, with the board's own overlays
## (hunterdurbin/godzilla-sim-issue-tracker#360 rows 21-24): a left click
## lists a place, a right click zooms its top card, an empty zone or strategy
## slot does nothing. The cards come from PlaceContent, so those under a
## monster or a strategy card show too (ADR 0003). The board is a snapshot
## read back from JSON, as a saved replay is.

const BATTLE_A := "ESD01-008_0_1"
const BATTLE_B := "ESD01-009_0_2"
const BATTLE_C := "ESD01-008_0_3"
const STRATEGY := "EBP05-058_0_4"
const SKELETON := "EBP03-071_0_5"

var _viewer: Control
var _monster: String
var _under_monster: String
## The viewer sets the global GameLog.player_names from the replay; restore
## it so later log suites see their own names.
var _saved_names: Array[String] = []


func before_test() -> void:
	_saved_names = GameLog.player_names.duplicate()
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	var monsters: Array[String] = []
	for id: String in CardData.CARD_TEMPLATES.keys():
		if CardData.CARD_TEMPLATES[id].get("card_type", -1) == CardEnums.CardType.MONSTER:
			monsters.append(id)
			if monsters.size() == 2:
				break
	_monster = monsters[0]
	_under_monster = monsters[1]


func after_test() -> void:
	FlightQueue.forced_mode = -1
	ReplayData.pending_replay = null
	GameLog.player_names = _saved_names


func _card(id: String) -> Dictionary:
	return GameSerializer.id_to_card(id)


## Opens a one-snapshot replay of `player` (seat 0).
func _open(player: PlayerState) -> void:
	var snap := {
		"turn_number": 1, "current_player_id": 0, "phase": 1, "is_boundary": true,
		"players": [GameSerializer.serialize_player_state(player),
				GameSerializer.serialize_player_state(PlayerState.new(1))],
		"log_lines": [],
	}
	var replay := ReplayData.new()
	replay.player_names = ["Alice", "Bob"] as Array[String]
	replay.snapshots.append(JSON.parse_string(JSON.stringify(snap)))
	ReplayData.pending_replay = replay
	_viewer = auto_free(load("res://scenes/replay/ReplayViewer.tscn").instantiate())
	add_child(_viewer)
	await get_tree().process_frame
	await get_tree().process_frame


## The card list shows `ids` under `title`, and nothing is zoomed; closes it.
func _assert_listed(title: String, ids: Array) -> void:
	_assert_listed_as(TranslationServer.translate("STR_RV_GALLERY_TITLE_FMT") % [title, ids.size()], ids)


## As `_assert_listed`, a discard pile under the board's title for it, with
## its `monsters` (EBP03-071 counts as one there).
func _assert_discard_listed(player_name: String, ids: Array, monsters: int) -> void:
	_assert_listed_as(_title("STR_GB_DISCARD_TITLE_FMT", [player_name, ids.size(), monsters]), ids)


func _assert_listed_as(title: String, ids: Array) -> void:
	assert_bool(_viewer.card_list.visible).override_failure_message("no card list opened").is_true()
	assert_bool(_viewer.card_zoom.visible).is_false()
	assert_str(_list_title()).is_equal(title)
	assert_array(GameSerializer.cards_to_ids(_viewer.card_list.cards)).is_equal(ids)
	_viewer.card_list.try_close()


## `id` is zoomed, and no list is open; closes it.
func _assert_zoomed(id: String) -> void:
	assert_bool(_viewer.card_list.visible).is_false()
	assert_str(str(_viewer.card_zoom.zoomed_card_data().get("id", ""))).is_equal(id)
	_viewer.card_zoom.hide_zoom()


func _assert_nothing_open() -> void:
	assert_bool(_viewer.card_list.visible).is_false()
	assert_bool(_viewer.card_zoom.visible).is_false()


func _list_title() -> String:
	return str(_viewer.card_list.get_minimize_info()["title"])


## How many cards the open list draws (stacked copies are one).
func _drawn() -> int:
	return OverlayGridUtil.grid_cards(_viewer.card_list.find_child("CardGrid")).size()


func _stacked_toggle() -> CheckButton:
	return _viewer.card_list.find_child("StackedToggle")


func _title(key: String, args: Array) -> String:
	return TranslationServer.translate(key) % args


func _zone_title(zone_num: int) -> String:
	return _title("STR_RV_ZONE_STACK_TITLE_FMT", ["Alice", zone_num])


func test_a_monster_s_zone_lists_the_cards_under_it_and_zooms_the_monster() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 3
	player.current_monster = _card(_monster)
	player.monster_stack = [_card(_under_monster)]
	await _open(player)

	_viewer.board_for(0).zone_slot_clicked.emit(3, 0)
	_assert_listed(_zone_title(3), [_monster, _under_monster])
	_viewer.board_for(0).zone_slot_right_clicked.emit(3, 0)
	_assert_zoomed(_monster)


func test_a_monster_sharing_its_zone_shows_with_the_battle_card() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 3
	player.current_monster = _card(_monster)
	player.zones[2] = [_card(BATTLE_A)]
	await _open(player)

	_viewer.board_for(0).zone_slot_clicked.emit(3, 0)
	_assert_listed(_zone_title(3), [_monster, BATTLE_A])
	_viewer.board_for(0).zone_slot_right_clicked.emit(3, 0)
	_assert_zoomed(_monster)


## The monster's badge: the cards under it, not counting it
## (hunterdurbin/godzilla-sim-issue-tracker#454).
func test_the_monster_shows_how_many_cards_are_under_it() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 3
	player.current_monster = _card(_monster)
	player.monster_stack = [_card(_under_monster), _card(BATTLE_A)]
	await _open(player)

	var badge: Label = _viewer.board_for(0).monster_card.get_node("UnderBadge")
	assert_bool(badge.visible).is_true()
	assert_str(badge.text).is_equal(TranslationServer.translate("STR_PB_UNDER_BADGE").format({"N": 2}))


func test_a_battle_card_stack_lists_and_its_top_card_zooms() -> void:
	var player := PlayerState.new(0)
	player.zones[4] = [_card(BATTLE_A), _card(BATTLE_B)]
	await _open(player)

	_viewer.board_for(0).zone_slot_clicked.emit(5, 0)
	_assert_listed(_zone_title(5), [BATTLE_A, BATTLE_B])
	_viewer.board_for(0).zone_slot_right_clicked.emit(5, 0)
	_assert_zoomed(BATTLE_A)


## As on the board: a left click lists even one card.
func test_a_single_card_in_a_zone_lists_and_zooms() -> void:
	var player := PlayerState.new(0)
	player.zones[4] = [_card(BATTLE_A)]
	await _open(player)

	_viewer.board_for(0).zone_slot_clicked.emit(5, 0)
	_assert_listed(_zone_title(5), [BATTLE_A])
	_viewer.board_for(0).zone_slot_right_clicked.emit(5, 0)
	_assert_zoomed(BATTLE_A)


## A strategy card holds cards two ways: its zone's stack (EBP04-089's RAGE
## markers) and the stacks keyed by the card (EBP05-058, ADR 0003). A stack
## lists every copy in order, with no stacked toggle.
func test_a_strategy_card_lists_the_stacks_under_it_and_zooms() -> void:
	var player := PlayerState.new(0)
	player.strategy_zones[1] = _card(STRATEGY)
	player.strategy_zone_stacks[1] = [_card(BATTLE_A)]
	player.place_stack_under_strategy(STRATEGY, [_card(BATTLE_B), _card(BATTLE_C)])
	await _open(player)

	_viewer.board_for(0).strategy_slot_clicked.emit(1, 0)
	assert_bool(_stacked_toggle().visible).is_false()
	assert_int(_drawn()).is_equal(4)
	_assert_listed(_title("STR_RV_STRATEGY_STACK_TITLE_FMT", ["Alice", 2]),
			[STRATEGY, BATTLE_A, BATTLE_B, BATTLE_C])
	_viewer.board_for(0).strategy_slot_right_clicked.emit(1, 0)
	_assert_zoomed(STRATEGY)


func test_an_empty_zone_or_strategy_slot_shows_nothing() -> void:
	await _open(PlayerState.new(0))
	var board: Control = _viewer.board_for(0)

	board.zone_slot_clicked.emit(5, 0)
	_assert_nothing_open()
	board.zone_slot_right_clicked.emit(5, 0)
	_assert_nothing_open()
	board.strategy_slot_clicked.emit(0, 0)
	_assert_nothing_open()
	board.strategy_slot_right_clicked.emit(0, 0)
	_assert_nothing_open()


## The piles name their player; the main deck is the replay's own list, which
## the live board never shows. An empty pile still opens.
func test_the_piles_list_under_their_player_s_name() -> void:
	var player := PlayerState.new(0)
	player.discard_pile.assign([_card(BATTLE_A), _card(BATTLE_B), _card(SKELETON), _card(_monster)])
	player.main_deck.assign([_card(BATTLE_C), _card(BATTLE_A), _card(BATTLE_B)])
	player.monster_deck.assign([_card(_monster), _card(_under_monster)])
	await _open(player)
	var board: Control = _viewer.board_for(0)

	board.discard_clicked.emit(0)
	_assert_discard_listed("Alice", [_monster, SKELETON, BATTLE_B, BATTLE_A], 2)
	board.deck_clicked.emit(0)
	_assert_listed(_title("STR_RV_MAIN_DECK_TITLE_FMT", ["Alice"]), [BATTLE_C, BATTLE_A, BATTLE_B])
	board.monster_deck_clicked.emit(0)
	_assert_listed(_title("STR_RV_MONSTER_DECK_TITLE_FMT", ["Alice"]), [_monster, _under_monster])
	_viewer.board_for(1).discard_clicked.emit(1)
	_assert_discard_listed("Bob", [], 0)


## A pile opens with every card in order; Stacked groups the copies, and the
## next pile opens as the person left the toggle.
func test_a_pile_s_stacked_toggle_groups_copies_and_stays() -> void:
	var player := PlayerState.new(0)
	player.main_deck.assign([_card(BATTLE_A), _card(BATTLE_B), _card(BATTLE_C)])
	await _open(player)

	_viewer.board_for(0).deck_clicked.emit(0)
	assert_bool(_stacked_toggle().visible).is_true()
	assert_int(_drawn()).is_equal(3)
	_stacked_toggle().button_pressed = true
	assert_int(_drawn()).is_equal(2)
	_viewer.card_list.try_close()
	_viewer.board_for(0).deck_clicked.emit(0)
	assert_int(_drawn()).is_equal(2)


## A card of the open list zooms over it; Esc closes the zoom, then the list.
func test_escape_closes_the_zoom_then_the_list() -> void:
	var player := PlayerState.new(0)
	player.discard_pile.assign([_card(BATTLE_A)])
	await _open(player)
	_viewer.board_for(0).discard_clicked.emit(0)
	var card: Control = OverlayGridUtil.grid_cards(_viewer.card_list.find_child("CardGrid"))[0]
	card.card_right_clicked.emit(card)
	assert_str(str(_viewer.card_zoom.zoomed_card_data().get("id", ""))).is_equal(BATTLE_A)

	await _press_escape()
	assert_bool(_viewer.card_zoom.visible).is_false()
	assert_bool(_viewer.card_list.visible).is_true()
	await _press_escape()
	_assert_nothing_open()
	assert_bool(_viewer.is_inside_tree()).is_true()


func _press_escape() -> void:
	# Past the window that swallows one press's twins (GamepadHelper).
	for _i in range(4):
		await get_tree().process_frame
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	_viewer._input(event)


## The board's zoom gestures reach the replay's zoom, which has no modifier
## panel (hunterdurbin/godzilla-sim-issue-tracker#359).
func test_the_zoom_pinches_pans_and_hides_badges() -> void:
	var player := PlayerState.new(0)
	player.zones[4] = [_card(BATTLE_A)]
	await _open(player)
	_viewer.board_for(0).zone_slot_right_clicked.emit(5, 0)
	var container: Control = _viewer.card_zoom.get_node("CardContainer")
	assert_bool(_viewer.card_zoom.get_node("ModifierSourcesPanel").visible).is_false()

	var pinch := InputEventMagnifyGesture.new()
	pinch.factor = 2.0
	_viewer._input(pinch)
	assert_float(container.scale.x).is_equal_approx(2.0, 0.001)

	var from := container.position
	Input.action_press(&"controller_lstick_right")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release(&"controller_lstick_right")
	assert_float(container.position.x).is_greater(from.x)

	# A replay's zoom has no badge of its own today: give it one.
	_viewer.card_zoom.show_card(_card(BATTLE_A), 0, [], 3000)
	var badge := _badge_with("3000")
	assert_object(badge).is_not_null()
	var inspect := InputEventAction.new()
	inspect.action = &"pad_inspect"
	inspect.pressed = true
	_viewer._input(inspect)
	assert_bool(badge.is_visible_in_tree()).is_false()
	_viewer._input(inspect)
	assert_bool(badge.is_visible_in_tree()).is_true()


func _badge_with(text: String) -> Label:
	for label: Label in _viewer.card_zoom.get_node("CardContainer").find_children("*", "Label", true, false):
		if text in label.text.replace(",", "") and not label.is_queued_for_deletion():
			return label
	return null


## Hovering a slot shows the card over the log, inside its panel.
func test_the_hover_preview_lies_over_the_log() -> void:
	await _open(PlayerState.new(0))
	var log_rect: Rect2 = _viewer.log_panel.get_global_rect()
	for id: String in [BATTLE_A, STRATEGY]:
		_viewer.board_for(0).card_preview_requested.emit(_card(id), 0, 0)
		var preview: HoverPreview = _viewer.hover_preview
		assert_bool(preview.visible).is_true()
		assert_str(str(preview.card.card_data.get("id", ""))).is_equal(id)
		assert_bool(log_rect.encloses(preview.get_global_rect())).is_true()
		_viewer.board_for(0).card_preview_cleared.emit()
		assert_bool(preview.visible).is_false()

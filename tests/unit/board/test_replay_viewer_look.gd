extends GdUnitTestSuite

## Looking at a zone or strategy slot in the replay viewer: its cards come
## from LookController.place_content, so the cards under a monster or a
## strategy card show too (ADR 0003;
## hunterdurbin/godzilla-sim-issue-tracker#360 row 14, #361). More than one
## card opens the gallery, one card zooms, an empty place does nothing. The
## board is a snapshot read back from JSON, as a saved replay is.

const BATTLE_A := "ESD01-008_0_1"
const BATTLE_B := "ESD01-009_0_2"
const BATTLE_C := "ESD01-008_0_3"
const STRATEGY := "EBP05-058_0_4"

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


func _assert_gallery(title: String, ids: Array[String]) -> void:
	assert_bool(_viewer._gallery_overlay.visible).override_failure_message("no gallery opened").is_true()
	assert_bool(_viewer._zoom_overlay.visible).is_false()
	assert_str(_viewer._gallery_title.text).is_equal(
			TranslationServer.translate("STR_RV_GALLERY_TITLE_FMT") % [title, ids.size()])
	assert_array(GameSerializer.cards_to_ids(_viewer._gallery_cards)).is_equal(ids)
	_viewer._hide_gallery()


func _assert_zoom(id: String) -> void:
	assert_bool(_viewer._gallery_overlay.visible).is_false()
	assert_bool(_viewer._zoom_overlay.visible).override_failure_message("no zoom opened").is_true()
	assert_str(_zoomed_id()).is_equal(id)
	_viewer._hide_card_zoom()


## The zoomed card's id ("" for none). A strategy card sits in a wrapper that
## turns it; a card from an earlier zoom is still there, queued to go.
func _zoomed_id() -> String:
	for child: Node in _viewer._zoom_container.get_children():
		if child.is_queued_for_deletion():
			continue
		var card: Node = child if "card_data" in child else child.get_child(0)
		return str(card.card_data.get("id", ""))
	return ""


func _zone_title(zone_num: int) -> String:
	return TranslationServer.translate("STR_RV_ZONE_STACK_TITLE_FMT") % ["Alice", zone_num]


## Both mouse buttons look at a zone the same way.
func _zone_clicks() -> Array[Signal]:
	var board: Control = _viewer.board_for(0)
	return [board.zone_slot_clicked, board.zone_slot_right_clicked]


func test_a_monster_with_cards_under_it_opens_the_gallery() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 3
	player.current_monster = _card(_monster)
	player.monster_stack = [_card(_under_monster)]
	await _open(player)

	for click in _zone_clicks():
		click.emit(3, 0)
		_assert_gallery(_zone_title(3), [_monster, _under_monster])


func test_a_monster_sharing_its_zone_shows_with_the_battle_card() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 3
	player.current_monster = _card(_monster)
	player.zones[2] = [_card(BATTLE_A)]
	await _open(player)

	for click in _zone_clicks():
		click.emit(3, 0)
		_assert_gallery(_zone_title(3), [_monster, BATTLE_A])


func test_a_battle_card_stack_opens_the_gallery() -> void:
	var player := PlayerState.new(0)
	player.zones[4] = [_card(BATTLE_A), _card(BATTLE_B)]
	await _open(player)

	for click in _zone_clicks():
		click.emit(5, 0)
		_assert_gallery(_zone_title(5), [BATTLE_A, BATTLE_B])


func test_a_single_card_in_a_zone_zooms() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 3
	player.current_monster = _card(_monster)
	player.zones[4] = [_card(BATTLE_A)]
	await _open(player)

	for click in _zone_clicks():
		click.emit(3, 0)
		_assert_zoom(_monster)
		click.emit(5, 0)
		_assert_zoom(BATTLE_A)


## A strategy card holds cards two ways: its zone's stack (EBP04-089's RAGE
## markers) and the stacks keyed by the card (EBP05-058, ADR 0003).
func test_a_strategy_card_with_stacks_under_it_opens_the_gallery() -> void:
	var player := PlayerState.new(0)
	player.strategy_zones[1] = _card(STRATEGY)
	player.strategy_zone_stacks[1] = [_card(BATTLE_A)]
	player.place_stack_under_strategy(STRATEGY, [_card(BATTLE_B), _card(BATTLE_C)])
	await _open(player)

	_viewer.board_for(0).strategy_slot_right_clicked.emit(1, 0)

	_assert_gallery(TranslationServer.translate("STR_RV_STRATEGY_STACK_TITLE_FMT") % ["Alice", 2],
			[STRATEGY, BATTLE_A, BATTLE_B, BATTLE_C])


func test_a_single_strategy_card_zooms() -> void:
	var player := PlayerState.new(0)
	player.strategy_zones[1] = _card(STRATEGY)
	await _open(player)

	_viewer.board_for(0).strategy_slot_right_clicked.emit(1, 0)

	_assert_zoom(STRATEGY)


func test_an_empty_place_shows_nothing() -> void:
	await _open(PlayerState.new(0))

	for click in _zone_clicks():
		click.emit(5, 0)
	_viewer.board_for(0).strategy_slot_right_clicked.emit(0, 0)

	assert_bool(_viewer._gallery_overlay.visible).is_false()
	assert_bool(_viewer._zoom_overlay.visible).is_false()

extends GdUnitTestSuite

## The end screen's rematch deck pick when the seat's pick is not on disk (a
## loaded save whose deck was since deleted or renamed): the saved deck's name
## is the current entry, marked "(from save)", and the player can still pick
## another deck (hunterdurbin/godzilla-sim-issue-tracker#350). A deck edited
## on disk since the save counts as not on disk, with the disk deck as its own
## row; a seat with no pick shows none
## (hunterdurbin/godzilla-sim-issue-tracker#356).

const SEAT := 0
const GONE := "Gone Deck (350)"
const CFG := "user://deck_select.cfg"
const TEMP_ILLEGAL := "zz Illegal Pick (356)"
const TEMP_LEGAL: Array[String] = ["zz Legal A (356)", "zz Legal B (356)"]


## The real EndGameController with the decks on disk chosen by the test.
class ListedEndGame extends EndGameController:
	var listed: Variant = null # Array[String]; null = the real disk

	func _listed_decks() -> Array[String]:
		return super() if listed == null else listed

var _end_game: ListedEndGame
var _saved_cfg: Variant # the file's text, null when there was none
var _picker: VBoxContainer
var _on_disk: String
var _saved_deck: Variant


func before_test() -> void:
	_saved_cfg = null
	if FileAccess.file_exists(CFG):
		_saved_cfg = FileAccess.get_file_as_string(CFG)
	_saved_deck = DecklistManager._player_decks[SEAT]
	_on_disk = DecklistManager.get_all_decklists()[0]
	_picker = auto_free(load("res://scenes/deck_builder/DeckSelect.tscn").instantiate())
	_picker.persist_key = "rematch_deck"
	add_child(_picker)
	_end_game = auto_free(ListedEndGame.new())
	_end_game._table = TableView.new()
	_end_game._table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.LOCAL)] as Array[TableView.Fill], SEAT)
	_end_game.rematch_deck_select = _picker


func after_test() -> void:
	DecklistManager._player_decks[SEAT] = _saved_deck
	for deck_name: String in [TEMP_ILLEGAL] + TEMP_LEGAL:
		if not DecklistManager.load_decklist(deck_name).is_empty():
			DecklistManager.delete_decklist(deck_name)
	if _saved_cfg == null:
		DirAccess.remove_absolute(CFG)
	else:
		FileAccess.open(CFG, FileAccess.WRITE).store_string(_saved_cfg)


func test_a_pick_that_is_not_on_disk_is_the_current_entry_marked_from_save() -> void:
	_pick_from_save()

	_end_game.populate_rematch_deck_select()

	assert_bool(_picker.visible).is_true()
	assert_str(_picker.current_selection).is_equal(DeckListView.FROM_SAVE_KEY)
	assert_str(_picker._picker_label.text).is_equal(GONE)
	assert_str(_picker._picker_folder_label.text).is_equal(tr("STR_DLV_FROM_SAVE"))
	assert_bool(_end_game.rematch_deck_changed).is_false()


func test_the_from_save_entry_replaces_a_remembered_pick_of_the_same_name() -> void:
	_pick_from_save()
	_picker.select_deck(GONE) # the remembered rematch pick, since deleted

	_end_game.populate_rematch_deck_select()

	assert_str(_picker._picker_folder_label.text).is_equal(tr("STR_DLV_FROM_SAVE"))


func test_one_other_deck_is_enough_to_offer_the_pick() -> void:
	_pick_from_save()
	_end_game.listed = ["Only Other"] as Array[String]

	_end_game.populate_rematch_deck_select()

	assert_bool(_picker.visible).is_true()


func test_no_other_deck_hides_the_pick() -> void:
	_pick_from_save()
	_end_game.listed = [] as Array[String]

	_end_game.populate_rematch_deck_select()

	assert_bool(_picker.visible).is_false()


func test_choosing_the_saved_deck_in_the_expanded_list_remembers_nothing() -> void:
	_picker.select_deck(_on_disk)
	_pick_from_save()
	_end_game.populate_rematch_deck_select()
	var remembered := FileAccess.get_file_as_string(CFG)

	_picker._on_picker_pressed()
	var overlay: Control = _picker._active_overlay
	var list: DeckListView = overlay.find_children("*", "VBoxContainer", true, false) \
			.filter(func(n: Node) -> bool: return n is DeckListView)[0]
	list._on_row_selected(DeckListView.FROM_SAVE_KEY)
	await await_idle_frame() # the pick closed the overlay

	assert_str(FileAccess.get_file_as_string(CFG)).is_equal(remembered)
	assert_str(_picker.current_selection).is_equal(DeckListView.FROM_SAVE_KEY)


func test_another_deck_can_be_picked_and_the_saved_one_taken_back() -> void:
	_pick_from_save()
	_end_game.populate_rematch_deck_select()

	_end_game._on_rematch_deck_selected(_on_disk)
	assert_bool(_end_game.rematch_deck_changed).is_true()

	_end_game._on_rematch_deck_selected(DeckListView.FROM_SAVE_KEY)
	assert_bool(_end_game.rematch_deck_changed).is_false()


func test_the_from_save_name_is_not_remembered_as_the_last_pick() -> void:
	_picker.select_deck(_on_disk)
	_pick_from_save()

	_end_game.populate_rematch_deck_select()

	assert_str(_picker._load_last_selected()).is_equal(_on_disk)


func test_a_pick_on_disk_is_not_marked() -> void:
	_pick_from_save()
	_end_game.populate_rematch_deck_select()
	DecklistManager.select_deck_for_player(SEAT, _on_disk)

	_end_game.populate_rematch_deck_select()

	assert_str(_picker.from_save_deck).is_empty()
	assert_str(_picker._picker_folder_label.text).is_not_equal(tr("STR_DLV_FROM_SAVE"))


func test_the_expanded_list_offers_the_saved_deck_first() -> void:
	var list: DeckListView = auto_free(DeckListView.new())
	list.from_save_deck = GONE
	add_child(list)

	var first := list.first_row() as DeckRow
	assert_str(first.deck_name).is_equal(DeckListView.FROM_SAVE_KEY)
	assert_str(first._name_label.text).is_equal(GONE)
	assert_str(first._note_label.text).is_equal(tr("STR_DLV_FROM_SAVE"))
	assert_bool(first._note_label.visible).is_true()


func test_a_seat_with_no_pick_shows_none_instead_of_the_remembered_deck() -> void:
	_picker.select_deck(_on_disk) # the remembered rematch pick
	DecklistManager._player_decks[SEAT] = null

	_end_game.populate_rematch_deck_select()

	assert_bool(_picker.visible).is_true()
	assert_str(_picker.current_selection).is_empty()
	assert_str(_picker._picker_label.text).is_equal(tr("STR_DLV_PICKER_PLACEHOLDER"))
	assert_bool(_end_game.rematch_deck_changed).is_false()
	assert_str(_picker._load_last_selected()).is_equal(_on_disk)


func test_a_pick_edited_on_disk_since_the_save_is_marked_from_save() -> void:
	_pick_edited()

	_end_game.populate_rematch_deck_select()

	assert_str(_picker.current_selection).is_equal(DeckListView.FROM_SAVE_KEY)
	assert_str(_picker._picker_label.text).is_equal(_on_disk)
	assert_str(_picker._picker_folder_label.text).is_equal(tr("STR_DLV_FROM_SAVE"))


func test_an_edited_pick_offers_the_saved_and_the_disk_deck() -> void:
	_pick_edited()
	_end_game.listed = [_on_disk] as Array[String]
	_end_game.populate_rematch_deck_select()
	assert_bool(_picker.visible).is_true()

	_picker._on_picker_pressed()
	var overlay: Control = _picker._active_overlay
	var list: DeckListView = overlay.find_children("*", "VBoxContainer", true, false) \
			.filter(func(n: Node) -> bool: return n is DeckListView)[0]

	assert_bool(list._row_buttons.has(DeckListView.FROM_SAVE_KEY)).is_true()
	assert_bool(list._row_buttons.has(_on_disk)).is_true()
	overlay.queue_free()
	await await_idle_frame()


func test_picking_the_disk_deck_of_an_edited_pick_is_a_change() -> void:
	_pick_edited()
	_end_game.populate_rematch_deck_select()

	_end_game._on_rematch_deck_selected(_on_disk)
	assert_bool(_end_game.rematch_deck_changed).is_true()
	assert_str(_end_game.rematch_deck_name).is_equal(_on_disk)

	_end_game._on_rematch_deck_selected(DeckListView.FROM_SAVE_KEY)
	assert_bool(_end_game.rematch_deck_changed).is_false()


func test_a_pick_with_the_disk_contents_in_another_order_is_not_marked() -> void:
	var data := DecklistManager.load_decklist(_on_disk)
	var main: Array = data["main"].duplicate(true)
	main.reverse()
	var split: Dictionary = main[0]
	assert_int(split["quantity"]).is_greater(1)
	main[0] = {"card_number": split["card_number"], "quantity": split["quantity"] - 1}
	main.append({"card_number": split["card_number"], "quantity": 1})
	DecklistManager.set_player_deck_from_entries(SEAT, _on_disk, data["monster"], main)

	_end_game.populate_rematch_deck_select()

	assert_str(_picker.from_save_deck).is_empty()
	assert_str(_picker.current_selection).is_equal(_on_disk)


func test_a_same_count_card_swap_is_marked_from_save() -> void:
	var data := DecklistManager.load_decklist(_on_disk)
	var main: Array = data["main"].duplicate(true)
	var in_deck: Dictionary = {}
	for entry: Dictionary in main:
		in_deck[str(entry["card_number"]).to_upper()] = true
	var swap_in := ""
	for card_number: String in CardData.CARD_TEMPLATES:
		if not in_deck.has(card_number.to_upper()):
			swap_in = card_number
			break
	main[0] = {"card_number": swap_in, "quantity": main[0]["quantity"]}
	DecklistManager.set_player_deck_from_entries(SEAT, _on_disk, data["monster"], main)

	_end_game.populate_rematch_deck_select()

	assert_str(_picker.current_selection).is_equal(DeckListView.FROM_SAVE_KEY)
	assert_str(_picker.from_save_deck).is_equal(_on_disk)


func test_a_monster_deck_only_edit_is_marked_from_save() -> void:
	var data := DecklistManager.load_decklist(_on_disk)
	var monsters: Array = data["monster"].duplicate(true)
	monsters[0] = {"card_number": monsters[0]["card_number"], "quantity": int(monsters[0]["quantity"]) + 1}
	DecklistManager.set_player_deck_from_entries(SEAT, _on_disk, monsters, data["main"])

	_end_game.populate_rematch_deck_select()

	assert_str(_picker.current_selection).is_equal(DeckListView.FROM_SAVE_KEY)
	assert_str(_picker.from_save_deck).is_equal(_on_disk)


func test_a_pick_not_legal_at_this_table_clears_the_picker() -> void:
	# A remote seat: the listed decks are checked against the format.
	_end_game._table = TableView.new()
	_end_game._table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.REMOTE)] as Array[TableView.Fill], SEAT)
	var legal := _first_legal_deck()
	assert_str(legal).is_not_empty()
	var data := DecklistManager.load_decklist(legal)
	for deck_name: String in TEMP_LEGAL:
		DecklistManager.save_decklist(deck_name, data["monster"], data["main"])
	DecklistManager.save_decklist(TEMP_ILLEGAL, data["monster"], [])
	DecklistManager.select_deck_for_player(SEAT, TEMP_ILLEGAL) # matches its disk deck
	_picker.select_deck(TEMP_LEGAL[0]) # the remembered rematch pick
	_end_game.listed = [TEMP_ILLEGAL, TEMP_LEGAL[0], TEMP_LEGAL[1]] as Array[String]

	_end_game.populate_rematch_deck_select()

	assert_bool(_picker.visible).is_true()
	assert_str(_picker.from_save_deck).is_empty()
	assert_str(_picker.current_selection).is_empty()
	assert_str(_picker._picker_label.text).is_equal(tr("STR_DLV_PICKER_PLACEHOLDER"))


func _first_legal_deck() -> String:
	for deck_name in DecklistManager.get_all_decklists():
		var data := DecklistManager.load_decklist(deck_name)
		if FormatValidator.validate(NetworkManager.format, data["monster"], data["main"]).is_empty():
			return deck_name
	return ""


func _pick_edited() -> void:
	var data := DecklistManager.load_decklist(_on_disk)
	var main: Array = data["main"].duplicate(true)
	main.pop_back()
	DecklistManager.set_player_deck_from_entries(SEAT, _on_disk, data["monster"], main)


func _pick_from_save() -> void:
	DecklistManager.set_player_deck_from_entries(SEAT, GONE, [], [])

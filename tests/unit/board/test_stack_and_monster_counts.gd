extends GdUnitTestSuite

## The two counts card texts ask for, on the drawn board
## (hunterdurbin/godzilla-sim-issue-tracker#454): how many cards are under
## the monster card (its badge; the monster itself is not counted, as "5 or
## more cards under this card" counts), and how many monster cards are in the
## discard pile (beside the hover badge's total and in the viewer's title;
## EBP03-071 counts as one there). Both are public areas (4.7.3, 4.10.2).

const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const GODZILLA := CardEnums.CardTrait.GODZILLA
const MONSTER := "ESD01-001"
const BATTLE := "ESD01-008"
const SKELETON := "EBP03-071"


func before_test() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF


func after_test() -> void:
	FlightQueue.forced_mode = -1


func _board(mirrored: bool = false) -> Control:
	var board: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
	board.is_mirrored = mirrored
	auto_free(board)
	add_child(board)
	board.size = Vector2(640, 300)
	return board


func _battles(n: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(n):
		out.append(Cards.battle(1, 1000, "B%d" % i))
	return out


## The monster card's "cards under it" badge ("" when hidden or none).
func _under(board: Control) -> String:
	var badge := board.monster_card.get_node_or_null("UnderBadge") as Label
	return badge.text if badge and badge.visible else ""


func _under_text(n: int) -> String:
	return tr("STR_PB_UNDER_BADGE").format({"N": n})


## The hover badge's monster line.
func _monsters(board: Control) -> String:
	var label := board.discard_display.get_node_or_null("DiscardMonsterCount") as Label
	return label.text if label else "<none>"


func _monsters_text(n: int) -> String:
	return tr("STR_PB_DISCARD_MONSTERS").format({"N": n})


func _header(player: PlayerState) -> String:
	return PlaceContent.of(player, BoardIntent.PLACE_DISCARD).header


func _title(player: PlayerState, total: int, monsters: int) -> String:
	return TranslationServer.translate("STR_GB_DISCARD_TITLE_FMT") \
			% [GameLog.player_name(player.player_id), total, monsters]


# --- Cards under the monster ----------------------------------------------

func test_the_monster_shows_how_many_cards_are_under_it() -> void:
	for mirrored: bool in [false, true]:
		var board := _board(mirrored)
		var state := States.make_state()
		var player := state.players[1 if mirrored else 0]
		for n: int in [0, 1, 5, 12, 0]:
			player.monster_stack.assign(_battles(n))
			board.sync_to_state(player)
			assert_str(_under(board)).override_failure_message("%d under, mirrored %s: %s" % [n, mirrored, _under(board)]) \
					.is_equal(_under_text(n) if n > 0 else "")
			assert_object(board.monster_card.get_node_or_null("StackBadge")).is_null()


func test_a_rank_up_puts_the_old_monster_under_the_new_one() -> void:
	var rank2 := Cards.monster(2, 2000, [GODZILLA], "RANK2")
	var state := States.make_state({"p0": {"monster_deck": [rank2]}})
	var p0 := state.players[0]
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var board := _board()
	board.sync_to_state(p0)
	assert_str(_under(board)).is_empty()

	assert_bool(handler.enter_zone.play_monster(0, rank2, EnterZone.MonsterSource.MONSTER_DECK)).is_true()
	board.sync_to_state(p0)
	assert_str(_under(board)).is_equal(_under_text(1))

	p0.discard_pile.append(Cards.battle(1, 1000, "PLACED"))
	handler.place_cards_under_monster(0, [p0.discard_pile[0]])
	board.sync_to_state(p0)
	assert_str(_under(board)).is_equal(_under_text(2))
	handler.teardown()


## The number is the one "N or more cards under this card" reads.
func test_the_badge_agrees_with_the_card_texts_rule() -> void:
	var player := States.make_state().players[0]
	var board := _board()
	player.monster_stack.assign(_battles(5))
	board.sync_to_state(player)
	assert_bool(player.has_monster_stack(5)).is_true()
	assert_bool(player.has_monster_stack(6)).is_false()
	assert_str(_under(board)).is_equal(_under_text(5))


## A monster's other badges and this one never share a place.
func test_the_under_badge_covers_no_other_monster_badge() -> void:
	var board := _board()
	var player := States.make_state().players[0]
	board.sync_to_state(player)
	var marks := CardBadges.Marks.new()
	marks.threat_mod = 25000
	marks.monster_cp_mod = 10000
	marks.under = 12
	board._card_badges.show(board.monster_card, marks)
	await await_idle_frame()
	var under := board.monster_card.get_node_or_null("UnderBadge") as Label
	assert_object(under).is_not_null()
	if under == null:
		return
	for other: String in ["ThreatModifierBadge", "MonsterCPBadge"]:
		var badge := board.monster_card.get_node(other) as Label
		assert_bool(under.get_rect().intersects(badge.get_rect())).override_failure_message(other).is_false()


## An All Together mini board's cards are ~22px wide: both counts take their
## short form there, and the full one again when the board grows.
func test_a_mini_board_shows_the_short_forms() -> void:
	var board := _board()
	var player := States.make_state().players[0]
	player.monster_stack.assign(_battles(5))
	player.discard_pile.assign([Real.instance(MONSTER)])
	board.sync_to_state(player)
	for step: Array in [[Vector2(282, 132), "_SHORT"], [Vector2(640, 300), ""]]:
		board.size = step[0]
		await await_idle_frame()
		var suffix: String = step[1]
		assert_str(_under(board)).is_equal(tr("STR_PB_UNDER_BADGE" + suffix).format({"N": 5}))
		assert_str(_monsters(board)).is_equal(tr("STR_PB_DISCARD_MONSTERS" + suffix).format({"N": 1}))
		var badge := board.monster_card.get_node("UnderBadge") as Label
		assert_int(badge.get_theme_font_size("font_size")).is_greater_equal(CardBadges.FIT_SHORT_UNDER)


# --- Monster cards in the discard pile ------------------------------------

func test_the_discard_pile_says_how_many_monsters_are_in_it() -> void:
	for mirrored: bool in [false, true]:
		var board := _board(mirrored)
		var player := States.make_state().players[1 if mirrored else 0]
		for n: int in [0, 1, 12]:
			player.discard_pile.assign(_battles(2))
			for i in range(n):
				player.discard_pile.append(Cards.monster(1, 5000, [GODZILLA], "M%d" % i))
			board.sync_to_state(player)
			assert_str(board._discard_count_badge.text).is_equal(str(n + 2))
			assert_str(_monsters(board)).is_equal(_monsters_text(n))
			assert_str(_header(player)).is_equal(_title(player, n + 2, n))


func test_ebp03_071_counts_as_a_monster_there() -> void:
	var board := _board()
	var player := States.make_state().players[0]
	player.discard_pile.assign([Real.instance(BATTLE), Real.instance(SKELETON), Real.instance(MONSTER)])
	board.sync_to_state(player)
	assert_bool(CardUtils.is_monster(player.discard_pile[1])).is_false()
	assert_str(_monsters(board)).is_equal(_monsters_text(2))
	assert_str(_header(player)).is_equal(_title(player, 3, 2))


func test_a_monster_leaving_the_pile_is_counted_out() -> void:
	var state := States.make_state()
	var p0 := state.players[0]
	p0.discard_pile.assign([Real.instance(BATTLE), Real.instance(MONSTER)])
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var board := _board()
	board.sync_to_state(p0)
	assert_str(_monsters(board)).is_equal(_monsters_text(1))

	handler.place_cards_under_monster(0, [p0.discard_pile[1]])
	board.sync_to_state(p0)
	assert_str(_monsters(board)).is_equal(_monsters_text(0))
	assert_str(_header(p0)).is_equal(_title(p0, 1, 0))
	assert_str(_under(board)).is_equal(_under_text(1))
	handler.teardown()


func test_the_monster_line_shows_and_hides_with_the_hover() -> void:
	var board := _board()
	board.sync_to_state(States.make_state().players[0])
	var label := board.discard_display.get_node_or_null("DiscardMonsterCount") as Label
	assert_object(label).is_not_null()
	if label == null:
		return
	assert_bool(label.visible).is_false()
	board.discard_display.mouse_entered.emit()
	assert_bool(label.visible).is_true()
	board.discard_display.mouse_exited.emit()
	assert_bool(label.visible).is_false()


## Both lines of the hover badge inside the pile, which clips its contents,
## and clear of each other: every width test_board_text_scale.gd draws, and
## the opponents' boards at a three- and a four-seat table.
func test_both_discard_counts_stay_inside_the_pile() -> void:
	var widths: Array[float] = [110.0, 164.0, 224.0, 282.0, 382.0, 456.0, 493.0, 640.0, 960.0, 1280.0]
	for height: float in [40.0, 60.0, 130.0]:
		widths.append(height * _aspect())
	widths.append_array(_table_widths())
	var player := States.make_state().players[0]
	for i in range(12):
		player.discard_pile.append(Cards.monster(1, 5000, [GODZILLA], "M%d" % i))
	for language: String in ["en", "ja"]:
		TranslationServer.set_locale(language)
		for mirrored: bool in [false, true]:
			var board := _board(mirrored)
			board.set_anchors_preset(Control.PRESET_TOP_LEFT)
			for width: float in widths:
				board.size = Vector2(width, width / board.VISIBLE_ASPECT)
				board.sync_to_state(player)
				await await_idle_frame()
				await await_idle_frame()
				var clip := Rect2(Vector2.ZERO, board.discard_display.size).grow(0.01)
				var monsters: Rect2 = board.discard_display.get_node("DiscardMonsterCount").get_rect()
				var total: Rect2 = board._discard_count_badge.get_rect()
				var where := "%s, %.0f wide, mirrored %s: pile %s, monsters %s, total %s" \
						% [language, width, mirrored, clip, monsters, total]
				assert_bool(clip.encloses(monsters)).override_failure_message(where).is_true()
				assert_bool(clip.encloses(total)).override_failure_message(where).is_true()
				assert_bool(monsters.grow(-0.01).intersects(total)).override_failure_message(where).is_false()
				if width >= 164.0: # no board is drawn narrower
					for label: Label in [board._discard_monster_count, board._discard_count_badge]:
						var text := BoardTextScale.text_width(label, label.get_theme_font_size("font_size"))
						assert_float(text).override_failure_message("%s: '%s' %.1f" % [where, label.text, text]) \
								.is_less_equal(clip.size.x)
	TranslationServer.set_locale("en")


## The widths the opponents' boards are drawn at in a 1280x720 window, on
## your turn and on an opponent's: the board's row (the same with the mobile
## setting: a table has the desktop layout only) and the replay viewer's,
## whose column is 704 wide and draws the smallest boards there are.
func _table_widths() -> Array[float]:
	var out: Array[float] = []
	for seats: int in [3, 4]:
		var order: Array[int] = []
		order.assign(range(1, seats))
		for table: Array in [[1280.0, 720.0 * AllTogetherLayout.ROW_SHARE, AllTogetherLayout.RIGHT_INSET],
				[704.0, 640.0 * ReplayTableLayout.ROW_SHARE, ReplayTableLayout.RIGHT_INSET]]:
			var height := AllTogetherLayout.needed_row_height(order, table[0], table[1], table[2])
			for turn: int in [0, 1]:
				for rect: Rect2 in AllTogetherLayout.row_rects(order, turn, Vector2(table[0], height), table[2]).values():
					out.append(minf(rect.size.x, rect.size.y * _aspect()))
	return out


func _aspect() -> float:
	return load("res://scenes/board/player_board.gd").VISIBLE_ASPECT


# --- A multiplayer client -------------------------------------------------

## Each seat's state over the wire (JSON), read by either client: the same
## texts as on the host's board.
func test_a_client_shows_what_the_host_shows() -> void:
	var state := States.make_state()
	for player: PlayerState in state.players:
		player.current_monster = Real.instance(MONSTER)
		player.monster_stack.assign([Real.instance(MONSTER), Real.instance(BATTLE)])
		player.discard_pile.assign([Real.instance(BATTLE), Real.instance(SKELETON), Real.instance(MONSTER)])
		var host := _board(player.player_id == 1)
		host.sync_to_state(player)
		assert_str(_under(host)).is_equal(_under_text(2))
		assert_str(_monsters(host)).is_equal(_monsters_text(2))
		var wire: Variant = JSON.parse_string(JSON.stringify(StateCodec.serialize_player_state(player)))
		for is_local: bool in [true, false]:
			var seen := StateCodec.dict_to_player_state(wire, is_local)
			var client := _board(not is_local)
			client.sync_to_state(seen)
			assert_str(_under(client)).is_equal(_under(host))
			assert_str(_monsters(client)).is_equal(_monsters(host))
			assert_str(_header(seen)).is_equal(_header(player))

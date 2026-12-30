extends GdUnitTestSuite

## What a place shows (PlaceContent.of,
## hunterdurbin/godzilla-sim-issue-tracker#279): one pure query on a bare
## PlayerState per place — a zone's stack with the monster and its monster
## stack when it stands there, a strategy card with its stacked cards and
## the battle-card stacks under it (EBP05-058), the discard pile newest
## first, the monster deck — and the viewer's header, which for the discard
## pile also counts its monster cards
## (hunterdurbin/godzilla-sim-issue-tracker#454).

const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _ids(content: PlaceContent) -> Array[String]:
	var ids: Array[String] = []
	for card: Dictionary in content.cards:
		ids.append(str(card.get("id", "")))
	return ids


func _tr(key: String) -> String:
	return TranslationServer.translate(key)


func _discard_title(player: PlayerState, total: int, monsters: int) -> String:
	return _tr("STR_GB_DISCARD_TITLE_FMT") % [GameLog.player_name(player.player_id), total, monsters]


func test_an_empty_zone_shows_nothing() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 1

	assert_object(PlaceContent.of(player, BoardIntent.PLACE_ZONE, 3)).is_null()


func test_an_index_off_the_board_shows_nothing() -> void:
	var player := PlayerState.new(0)
	player.zones[0] = [Cards.battle(1, 5000, "B-1")]

	assert_object(PlaceContent.of(player, BoardIntent.PLACE_ZONE, -1)).is_null()
	assert_object(PlaceContent.of(player, BoardIntent.PLACE_ZONE, 8)).is_null()
	assert_object(PlaceContent.of(player, BoardIntent.PLACE_STRATEGY, 2)).is_null()
	assert_object(PlaceContent.of(null, BoardIntent.PLACE_DISCARD)).is_null()
	assert_object(PlaceContent.of(player, &"rage")).is_null()


func test_a_zone_shows_its_stack_top_first() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 1
	player.zones[2] = [Cards.battle(2, 5000, "B-TOP"), Cards.battle(1, 3000, "B-UNDER")]

	var content := PlaceContent.of(player, BoardIntent.PLACE_ZONE, 2)

	assert_array(_ids(content)).contains_exactly(["B-TOP", "B-UNDER"])
	assert_str(content.header).is_equal(_tr("STR_GB_ZONE_HEADER_UNDER_FMT")
			.replace("{N}", "3").replace("{C}", "2").replace("{U}", "1"))


func test_a_one_card_zone_uses_the_single_header() -> void:
	var player := PlayerState.new(0)
	player.monster_zone = 1
	player.zones[4] = [Cards.battle(1, 5000, "B-1")]

	var content := PlaceContent.of(player, BoardIntent.PLACE_ZONE, 4)

	assert_str(content.header).is_equal(_tr("STR_GB_ZONE_HEADER_FMT").replace("{N}", "5").replace("{C}", "1"))


func test_the_monsters_zone_shows_the_monster_and_its_monster_stack_first() -> void:
	var player := PlayerState.new(0)
	player.current_monster = Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "M-RANK2")
	player.monster_stack = [Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M-RANK1")]
	player.monster_zone = 3
	player.zones[2] = [Cards.battle(1, 5000, "B-UNDER-MONSTER")]

	var content := PlaceContent.of(player, BoardIntent.PLACE_ZONE, 2)

	assert_array(_ids(content)).contains_exactly(["M-RANK2", "M-RANK1", "B-UNDER-MONSTER"])
	assert_str(content.header).is_equal(_tr("STR_GB_ZONE_HEADER_UNDER_FMT")
			.replace("{N}", "3").replace("{C}", "3").replace("{U}", "2"))


func test_the_monster_alone_in_its_zone_is_shown() -> void:
	var player := PlayerState.new(0)
	player.current_monster = Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M-1")
	player.monster_zone = 6

	assert_array(_ids(PlaceContent.of(player, BoardIntent.PLACE_ZONE, 5))).contains_exactly(["M-1"])
	# Another zone shows nothing of the monster.
	assert_object(PlaceContent.of(player, BoardIntent.PLACE_ZONE, 4)).is_null()


func test_an_empty_strategy_slot_shows_nothing() -> void:
	var player := PlayerState.new(0)

	assert_object(PlaceContent.of(player, BoardIntent.PLACE_STRATEGY, 0)).is_null()


func test_a_strategy_slot_shows_the_card_then_its_stacked_cards() -> void:
	var player := PlayerState.new(0)
	player.strategy_zones[1] = Cards.strategy(1, "S-1")
	player.strategy_zone_stacks[1] = [Cards.battle(1, 5000, "B-STACKED")]

	var content := PlaceContent.of(player, BoardIntent.PLACE_STRATEGY, 1)

	assert_array(_ids(content)).contains_exactly(["S-1", "B-STACKED"])
	assert_str(content.header).is_equal(_tr("STR_GB_STRATEGY_HEADER_UNDER_FMT")
			.replace("{N}", "2").replace("{C}", "2").replace("{U}", "1"))


## EBP05-058 places battle-card stacks under the strategy card: each shows
## after the strategy card's own stacked cards, top first.
func test_a_strategy_slot_shows_the_battle_card_stacks_placed_under_it() -> void:
	var player := PlayerState.new(0)
	player.strategy_zones[0] = Cards.strategy(1, "EBP05-058_0_1")
	player.strategy_zone_stacks[0] = [Cards.battle(1, 5000, "B-STACKED")]
	player.place_stack_under_strategy("EBP05-058_0_1", [Cards.battle(2, 5000, "B-A-TOP"), Cards.battle(1, 5000, "B-A-UNDER")])
	player.place_stack_under_strategy("EBP05-058_0_1", [Cards.battle(1, 5000, "B-B")])

	var content := PlaceContent.of(player, BoardIntent.PLACE_STRATEGY, 0)

	assert_array(_ids(content)).contains_exactly(
			["EBP05-058_0_1", "B-STACKED", "B-A-TOP", "B-A-UNDER", "B-B"])
	assert_str(content.header).is_equal(_tr("STR_GB_STRATEGY_HEADER_UNDER_FMT")
			.replace("{N}", "1").replace("{C}", "5").replace("{U}", "4"))


func test_the_discard_pile_shows_newest_first_and_leaves_the_pile_alone() -> void:
	var player := PlayerState.new(1)
	player.discard_pile = [Cards.battle(1, 5000, "D-OLDEST"), Cards.battle(1, 5000, "D-MID"), Cards.battle(1, 5000, "D-NEWEST")]

	var content := PlaceContent.of(player, BoardIntent.PLACE_DISCARD)

	assert_array(_ids(content)).contains_exactly(["D-NEWEST", "D-MID", "D-OLDEST"])
	assert_str(str(player.discard_pile[0].get("id"))).is_equal("D-OLDEST")
	assert_str(content.header).is_equal(_discard_title(player, 3, 0))


func test_an_empty_discard_pile_still_shows() -> void:
	var content := PlaceContent.of(PlayerState.new(0), BoardIntent.PLACE_DISCARD)

	assert_object(content).is_not_null()
	assert_array(content.cards).is_empty()
	assert_str(content.header).is_equal(_discard_title(PlayerState.new(0), 0, 0))


func test_the_discard_piles_title_counts_its_monsters() -> void:
	for seat: int in [0, 1]:
		for monsters: int in [0, 1, 12]:
			var player := PlayerState.new(seat)
			for i in range(4):
				player.discard_pile.append(Cards.battle(1, 5000, "B-%d" % i))
			for i in range(monsters):
				player.discard_pile.append(Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M-%d" % i))

			assert_str(PlaceContent.of(player, BoardIntent.PLACE_DISCARD).header) \
					.is_equal(_discard_title(player, 4 + monsters, monsters))


## The whole title, in both languages.
func test_the_discard_piles_title_reads_in_both_languages() -> void:
	var player := PlayerState.new(1)
	player.discard_pile = [Cards.battle(1, 5000, "B"), Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M")]
	var titles := {"en": "%s Discard Pile (2, Monsters: 1)", "ja": "%s の捨て札 (2、怪獣: 1)"}
	for language: String in titles:
		TranslationServer.set_locale(language)
		assert_str(PlaceContent.of(player, BoardIntent.PLACE_DISCARD).header).is_equal(titles[language] % GameLog.player_name(1))
	TranslationServer.set_locale("en")


## EBP03-071 is a battle card that counts as a monster card in the discard
## pile, as the card texts count it (CardUtils.count_monsters_in_discard).
func test_ebp03_071_counts_as_a_monster_in_the_discard_pile() -> void:
	var player := PlayerState.new(0)
	player.discard_pile = [Real.instance("ESD01-008"), Real.instance("EBP03-071"), Real.instance("ESD01-001")]

	assert_bool(CardUtils.is_monster(player.discard_pile[1])).is_false()
	assert_str(PlaceContent.of(player, BoardIntent.PLACE_DISCARD).header).is_equal(_discard_title(player, 3, 2))


func test_a_monster_leaving_the_discard_pile_is_counted_out() -> void:
	var state := States.make_state()
	var player := state.players[0]
	player.discard_pile.assign([Real.instance("ESD01-008"), Real.instance("ESD01-001")])
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	assert_str(PlaceContent.of(player, BoardIntent.PLACE_DISCARD).header).is_equal(_discard_title(player, 2, 1))

	handler.place_cards_under_monster(0, [player.discard_pile[1]])

	assert_str(PlaceContent.of(player, BoardIntent.PLACE_DISCARD).header).is_equal(_discard_title(player, 1, 0))
	handler.teardown()


## A client reads each seat's state off the wire (JSON): the host's title.
func test_a_client_reads_the_hosts_discard_title() -> void:
	for player: PlayerState in States.make_state().players:
		player.discard_pile.assign([Real.instance("ESD01-008"), Real.instance("EBP03-071"), Real.instance("ESD01-001")])
		var wire: Variant = JSON.parse_string(JSON.stringify(StateCodec.serialize_player_state(player)))
		for is_local: bool in [true, false]:
			var seen := StateCodec.dict_to_player_state(wire, is_local)
			assert_str(PlaceContent.of(seen, BoardIntent.PLACE_DISCARD).header).is_equal(_discard_title(player, 3, 2))


func test_the_monster_deck_shows_in_order() -> void:
	var player := PlayerState.new(0)
	player.monster_deck = [Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "MD-2"),
			Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "MD-3")]

	var content := PlaceContent.of(player, BoardIntent.PLACE_MONSTER_DECK)

	assert_array(_ids(content)).contains_exactly(["MD-2", "MD-3"])
	assert_str(content.header).is_equal(_tr("STR_GB_MONSTER_DECK_TITLE_FMT") % 2)

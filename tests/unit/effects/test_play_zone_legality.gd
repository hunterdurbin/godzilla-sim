extends GdUnitTestSuite

## Play-zone legality (5.11.1.1): a battle card an effect plays into a
## specific zone that holds its master's invading monster is not played.
## Every engine play primitive enforces this, so card scripts never check
## monster_zone themselves; legal_play_zones lets them offer legal zones only.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const MONSTER_ZONE_IDX := 3  # monster in zone 4


func _setup(opts: Dictionary = {}) -> Dictionary:
	var p0: Dictionary = {"monster_zone": MONSTER_ZONE_IDX + 1}
	p0.merge(opts)
	var state := States.make_state({"p0": p0})
	var s := States.make_session(state)
	s["state"] = state
	return s


func test_legal_play_zones_excludes_the_monsters_zone() -> void:
	var s := _setup()
	var handler: EffectHandler = s["effect_handler"]
	assert_array(handler.legal_play_zones(0, {})).contains_exactly([0, 1, 2, 4, 5, 6, 7])
	# The opponent's monster doesn't restrict this player's zones.
	assert_array(handler.legal_play_zones(1, {})).contains([MONSTER_ZONE_IDX])


func test_legal_play_zones_near_a_zone_keeps_only_its_legal_neighbours() -> void:
	var s := _setup()
	var handler: EffectHandler = s["effect_handler"]
	# Zone 3 neighbours zones 2, 4 and 8; zone 4 holds the monster.
	assert_array(handler.legal_play_zones(0, {}, 2)).contains_exactly([1, 7])
	# Zone 1 neighbours only zone 2.
	assert_array(handler.legal_play_zones(0, {}, 0)).contains_exactly([1])


func test_legal_play_zones_keeps_to_the_cards_required_zones() -> void:
	# EBP04-067 "This card can only be played in zone 8." binds a play by an
	# effect too (JA 「これはエリア８にしか出現できない。」, the verb of every
	# play; hunterdurbin/godzilla-sim-issue-tracker#387, EC-1 in
	# comprehensive_rules/edge-cases.md). Closest ruling, Q215 (EBP01-073):
	# "Q: Even when played by another effect or swapped with a card in hand,
	# must this card still meet its appearance conditions? A: Yes, it does."
	var s := _setup()
	var handler: EffectHandler = s["effect_handler"]
	assert_array(handler.legal_play_zones(0, Real.instance("EBP04-067"))).contains_exactly([7])
	# Near zone 3 (neighbours 2, 4, 8) only zone 8; near zone 1 none.
	assert_array(handler.legal_play_zones(0, Real.instance("EBP04-067"), 2)).contains_exactly([7])
	assert_array(handler.legal_play_zones(0, Real.instance("EBP04-067"), 0)).is_empty()


func test_a_card_whose_required_zone_is_not_legal_cannot_be_played() -> void:
	# Q269 (EBP02-055): "Q: If there is a mandatory effect to “play” a card and
	# another effect that says it “cannot be played,” what happens? A: It cannot
	# be played. In general, “cannot” takes priority."
	var s := _setup()
	s["state"].players[0].monster_zone = 8
	var handler: EffectHandler = s["effect_handler"]
	assert_array(handler.legal_play_zones(0, Real.instance("EBP04-067"))).is_empty()
	assert_bool(handler.can_card_be_played(0, Real.instance("EBP04-067"))).is_false()
	assert_bool(handler.can_card_be_played(0, Cards.battle(1, 3000, "ANY"))).is_true()


func test_play_from_hand_into_monster_zone_is_not_played() -> void:
	var card := Cards.battle(1, 3000, "HAND")
	var s := _setup({"hand": [card]})
	var p0: PlayerState = s["state"].players[0]

	var played: bool = await s["effect_handler"].play_battle_card_from_hand(0, card, MONSTER_ZONE_IDX)

	assert_bool(played).is_false()
	assert_bool(p0.zone_has_cards(MONSTER_ZONE_IDX)).is_false()
	assert_array(p0.hand).contains_exactly([card])


func test_play_from_deck_into_monster_zone_is_not_played() -> void:
	var card := Cards.battle(1, 3000, "DECK")
	var s := _setup()
	var p0: PlayerState = s["state"].players[0]

	var played: bool = await s["effect_handler"].play_battle_card_from_deck(0, card, MONSTER_ZONE_IDX)

	assert_bool(played).is_false()
	assert_bool(p0.zone_has_cards(MONSTER_ZONE_IDX)).is_false()
	# Not played → it never left the deck (callers have already taken it out).
	assert_array(p0.main_deck).contains([card])


func test_play_from_discard_into_monster_zone_is_not_played() -> void:
	var card := Cards.battle(1, 3000, "DISCARD")
	var s := _setup()
	var p0: PlayerState = s["state"].players[0]
	p0.discard_pile.append(card)

	var zone: int = await s["effect_handler"].play_from_discard(0, card, MONSTER_ZONE_IDX)

	assert_int(zone).is_equal(-1)
	assert_bool(p0.zone_has_cards(MONSTER_ZONE_IDX)).is_false()
	assert_array(p0.discard_pile).contains_exactly([card])


func test_token_into_monster_zone_is_not_played() -> void:
	var s := _setup()
	var p0: PlayerState = s["state"].players[0]

	var placed: bool = await s["effect_handler"].create_token_in_zone(p0, "EBP02-T03", MONSTER_ZONE_IDX)

	assert_bool(placed).is_false()
	assert_bool(p0.zone_has_cards(MONSTER_ZONE_IDX)).is_false()


func test_play_into_a_legal_zone_still_plays() -> void:
	var card := Cards.battle(1, 3000, "HAND")
	var s := _setup({"hand": [card]})
	var p0: PlayerState = s["state"].players[0]

	var played: bool = await s["effect_handler"].play_battle_card_from_hand(0, card, 0)

	assert_bool(played).is_true()
	assert_str(str(p0.get_zone_top_card(0).get("id"))).is_equal("HAND")
	assert_array(p0.hand).is_empty()

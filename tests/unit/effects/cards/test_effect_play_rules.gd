extends GdUnitTestSuite

## Effect plays and the "when played" watchers, with the real cards, driven
## through the effect-play primitives (play from hand / deck / discard, a
## token, Evolve). The Japanese rules use one verb, 出現, for every one of
## them (5.11 "play", 5.11.4 "play a token", 5.17.1 Evolve "重ねて出現させます"
## — comprehensive_rules/rules-ja.txt), and so do the cards:
##   - EBP02-073 "あなたの交戦カードが出現するたび" fires for every play;
##   - EBP04-028 / EBP04-072 "相手が山札から交戦カードを出現させるたび" fire
##     for deck plays: an effect playing from the deck (Q530) and Evolve
##     (Q176: "山札から…重ねて出現させる");
##   - EBP02-055 "交戦カードを出現させることができない" refuses every effect
##     play, Evolve included (Q270: "この効果は【進化】などのカードの効果による
##     出現も「できない」のですか？ A: はい、そうです。");
##   - a stack-on-play card (Godzilla Jr.) stacks through an effect play too.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const Source := EnterZone.Source

const TOKEN_ID := "EBP02-T03"  # Crystals, a battle token
const EVO_TRAIT := CardEnums.CardTrait.MOTHRA


func _session(state: GameState, input: ScriptedPlayerInput = null) -> Dictionary:
	var s := States.make_session(state, input)
	s["state"] = state
	return s


func _teardown(s: Dictionary) -> void:
	var ah: ActionHandler = s["action_handler"]
	ah.teardown()
	var handler: EffectHandler = s["effect_handler"]
	handler.teardown()


## `pid` plays a battle card into `zone` from `from` through the engine
## primitive, then the check timing resolves. Returns whether it was played.
## Evolve: an Evolution card is put in `zone` first and the played card
## waits in the deck for the search.
func _play(s: Dictionary, pid: int, from: Source, zone: int, card: Dictionary = {}) -> bool:
	var handler: EffectHandler = s["effect_handler"]
	var player: PlayerState = s["state"].players[pid]
	if card.is_empty():
		card = Cards.battle(3, 3000, "PLAYED", [EVO_TRAIT])
	var played := false
	match from:
		Source.HAND:
			player.hand.append(card)
			played = handler.play_battle_card_from_hand(pid, card, zone)
		Source.DECK:
			played = handler.play_battle_card_from_deck(pid, card, zone)
		Source.DISCARD:
			player.discard_pile.append(card)
			played = await handler.play_from_discard(pid, card, zone) == zone
		Source.TOKEN:
			played = handler.create_token_in_zone(player, TOKEN_ID, zone)
		Source.EVOLUTION:
			var base := Cards.battle(2, 2000, "BASE")
			base["evolution_rank"] = 5
			base["evolution_trait"] = EVO_TRAIT
			player.push_zone_card(zone, base)
			player.main_deck.append(card)
			played = await handler.perform_evolution(pid, zone)
	await handler.check_timing.resolve()
	return played


# --- EBP02-073 Bloody Chainsaw: "あなたの交戦カードが出現するたび" ---

func test_ebp02_073_fires_for_every_play(from: int,
		test_parameters := [
			[Source.HAND],
			[Source.DECK],
			[Source.DISCARD],
			[Source.TOKEN],
			[Source.EVOLUTION],
		]) -> void:
	var state := States.make_state({
		"p0": {"strategy_zones": [Real.instance("EBP02-073")]},
		"p1": {"zone_cards": {2: Cards.battle(6, 5000, "OPP-R6")}},
	})
	var s := _session(state)

	assert_bool(await _play(s, 0, from, 2)).is_true()

	# Column idx 2 → the opponent's zone idx 2 holds a rank 6 card.
	assert_bool(state.players[1].zone_has_cards(2)) \
		.override_failure_message("EBP02-073 from %s" % Source.keys()[from]) \
		.is_false()
	_teardown(s)


# --- EBP04-028 Gigan(2004): "相手が山札から交戦カードを出現させるたび" (Q530) ---

func test_ebp04_028_fires_only_for_a_deck_play(from: int, expect_fire: bool,
		test_parameters := [
			[Source.HAND, false],
			[Source.DECK, true],
			[Source.DISCARD, false],
			[Source.TOKEN, false],
			[Source.EVOLUTION, true],
		]) -> void:
	var state := States.make_state({
		"current_player_id": 1,
		"p0": {"current_monster": Real.instance("EBP04-028")},
		"p1": {"hand": [Cards.battle(1, 1000, "H1"), Cards.battle(1, 1000, "H2")]},
	})
	var s := _session(state)

	assert_bool(await _play(s, 1, from, 2)).is_true()

	assert_int(state.players[1].hand.size()) \
		.override_failure_message("EBP04-028 from %s" % Source.keys()[from]) \
		.is_equal(1 if expect_fire else 2)
	_teardown(s)


# --- EBP04-072 Sanda: "相手が山札から交戦カードを出現させるたび" (Q530) ---

func test_ebp04_072_fires_only_for_a_deck_play(from: int, expect_fire: bool,
		test_parameters := [
			[Source.HAND, false],
			[Source.DECK, true],
			[Source.DISCARD, false],
			[Source.TOKEN, false],
			[Source.EVOLUTION, true],
		]) -> void:
	var state := States.make_state({
		"current_player_id": 1,
		"p0": {"zone_cards": {4: Real.instance("EBP04-072")},
				"main_deck": [Cards.battle(2, 2000, "W1")]},
	})
	var input := ScriptedPlayerInput.new()
	var s := _session(state, input)

	assert_bool(await _play(s, 1, from, 2)).is_true()

	var sanda_searches := input.calls.filter(func(c: Dictionary) -> bool:
		return c["kind"] == "search_cards" and c["player_id"] == 0)
	assert_int(sanda_searches.size()) \
		.override_failure_message("EBP04-072 from %s" % Source.keys()[from]) \
		.is_equal(1 if expect_fire else 0)
	_teardown(s)


# --- EBP02-055 SpaceGodzilla: "相手は…交戦カードを出現させることができない" (Q270) ---

## p1's SpaceGodzilla at zone 4 with 3 Crystals blocks p0's zone idx 1.
func _spacegodzilla_state() -> GameState:
	var crystals := {}
	for i in range(3):
		crystals[5 + i] = Real.instance(TOKEN_ID, i)
	return States.make_state({"p1": {
		"current_monster": Real.instance("EBP02-055"),
		"monster_zone": 4,
		"zone_cards": crystals,
	}})


func test_ebp02_055_blocks_an_effect_play(from: int,
		test_parameters := [
			[Source.HAND],
			[Source.DECK],
			[Source.DISCARD],
			[Source.TOKEN],
			[Source.EVOLUTION],
		]) -> void:
	var state := _spacegodzilla_state()
	var input := ScriptedPlayerInput.new()
	var s := _session(state, input)
	var handler: EffectHandler = s["effect_handler"]
	var blocked: Array[int] = [1]
	assert_array(handler.queries.get_opponent_blocked_zones(1)).is_equal(blocked)

	assert_bool(await _play(s, 0, from, 1)) \
		.override_failure_message("EBP02-055 vs %s" % Source.keys()[from]).is_false()

	# Nothing was played there (Evolve leaves its base card alone; its
	# search and shuffle: test_a_refused_evolve_*).
	var top: Dictionary = state.players[0].get_zone_top_card(1)
	assert_bool(top.get("id", "") in ["", "BASE"]).is_true()
	assert_array(handler.legal_play_zones(0, {})).not_contains([1])
	assert_array(handler.legal_play_zones(0, {})).contains([2])
	assert_array(handler.legal_play_zones(0, {}, 2)).contains_exactly([3, 7])
	_teardown(s)


## An Evolve into a zone it can't be played into plays nothing, but its
## search and shuffle stay the player's to make
## (hunterdurbin/godzilla-sim-issue-tracker#328): 12.6.2 "山札から…交戦カードを
## 1 枚探して公開してよい。公開した場合、このカードをその公開したカードに
## 進化させる。探した場合、山札をシャッフルする" — the shuffle follows the
## search, not the evolve; a search needs no playable target (Q123/Q697
## "Nothing will happen. Shuffle the deck and continue the game."); and the
## player may skip it all (Q124 "…can I choose not to activate Evolution at
## all, including the searching and shuffling of my deck? A: Yes, you may.").
## The deck search opens with nothing to pick and offers "Don't evolve"
## beside Skip, as a playable Evolve's does
## (hunterdurbin/godzilla-sim-issue-tracker#341).
## A state where p0's zone `["zone"]` can't be played into, by `blocker`:
##   spacegodzilla — p1's EBP02-055 (Head-to-head);
##   monster_zone — p0's own monster's zone (5.11.1.1). The base card sits
##     in the monster's zone, which a check timing would crush (11.3), so the
##     state is built with allow_illegal and no check timing runs;
##   all_together — p2's EBP02-055 at a 3-seat All Together table, on p0's
##     turn: p2 is not the seat after p0, and its block still applies.
func _blocked_evolve_state(blocker: String) -> Dictionary:
	var base := Cards.battle(2, 2000, "BASE")
	base["evolution_rank"] = 5
	base["evolution_trait"] = EVO_TRAIT
	var zone: int = 1
	var crystals := {}
	for i in range(3):
		crystals[5 + i] = Real.instance(TOKEN_ID, i)
	var space := {"current_monster": Real.instance("EBP02-055"), "monster_zone": 4,
			"zone_cards": crystals}
	var state: GameState
	match blocker:
		"spacegodzilla":
			state = States.make_state({"p0": {"zone_cards": {zone: base}}, "p1": space})
		"monster_zone":
			zone = 2
			state = States.make_state({"allow_illegal": true,
					"p0": {"monster_zone": zone + 1, "zone_cards": {zone: base}}})
		_:
			state = States.make_table(3, {"p0": {"zone_cards": {zone: base}}, "p2": space})
	return {"state": state, "zone": zone, "base": base}


func _run_blocked_evolve(blocker: String, answer: Dictionary) -> Dictionary:
	var built := _blocked_evolve_state(blocker)
	var state: GameState = built["state"]
	var zone: int = built["zone"]
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [answer]}
	var s := _session(state, input)
	var handler: EffectHandler = s["effect_handler"]
	var p0: PlayerState = state.players[0]
	assert_bool(zone in handler.legal_play_zones(0, {})) \
		.override_failure_message("%s: zone %d should be blocked" % [blocker, zone + 1]).is_false()
	var target := Cards.battle(3, 3000, "TARGET", [EVO_TRAIT])
	var filler := Cards.battle(1, 1000, "FILLER")
	p0.main_deck.assign([filler, target])
	var shuffles: Array[int] = [0]
	p0.deck_changed.connect(func() -> void: shuffles[0] += 1)

	assert_bool(await handler.perform_evolution(0, zone)) \
		.override_failure_message("evolve vs %s" % blocker).is_false()

	assert_int(input.count_calls("choose_option")).override_failure_message(blocker).is_equal(0)
	var searches := input.calls_of("search_cards")
	assert_int(searches.size()).override_failure_message(blocker).is_equal(1)
	if searches.size() == 1:  # an index error would abort the whole run
		assert_array(searches[0]["matching"]).override_failure_message(blocker).is_empty()
		assert_bool(searches[0]["allow_skip"]).override_failure_message(blocker).is_true()
		assert_int(searches[0]["decline"]).override_failure_message(blocker) \
			.is_equal(PlayerInput.SearchDecline.EVOLVE_BLOCKED)
		assert_str(searches[0]["prompt"]).is_equal(
				PromptText.of("STR_EFF_EVOLVE_BLOCKED_FMT", [zone + 1]))
	assert_array(p0.zones[zone]).contains_exactly([built["base"]])
	assert_array(p0.main_deck).contains_exactly_in_any_order([filler, target])
	return {"s": s, "shuffles": shuffles[0]}


func test_a_refused_evolve_skipped_shuffles(blocker: String,
		test_parameters := [
			["spacegodzilla"],
			["monster_zone"],
			["all_together"],
		]) -> void:
	var run := await _run_blocked_evolve(blocker, {})
	assert_int(run["shuffles"]).override_failure_message(blocker).is_equal(1)
	_teardown(run["s"])


func test_a_refused_evolve_declined_does_not_shuffle(blocker: String,
		test_parameters := [
			["spacegodzilla"],
			["monster_zone"],
			["all_together"],
		]) -> void:
	var run := await _run_blocked_evolve(blocker, PlayerInput.DECLINED_SEARCH)
	assert_int(run["shuffles"]).override_failure_message(blocker).is_equal(0)
	_teardown(run["s"])


## A playable Evolve's search: Skip is "searched, found nothing" (Q798 "If a
## valid card exists in the deck when searching, can you choose not to find
## it? A: Yes, you may." — 12.6.2 探した場合、山札をシャッフルする), "Don't
## evolve" is Q124 (no search, no shuffle: the deck keeps its order).
## hunterdurbin/godzilla-sim-issue-tracker#341.
func test_a_playable_evolve_skip_shuffles_and_decline_does_not(decline: bool,
		test_parameters := [[false], [true]]) -> void:
	var base := Cards.battle(2, 2000, "BASE")
	base["evolution_rank"] = 5
	base["evolution_trait"] = EVO_TRAIT
	var state := States.make_state({"p0": {"zone_cards": {1: base}}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [PlayerInput.DECLINED_SEARCH if decline else {}]}
	var s := _session(state, input)
	var handler: EffectHandler = s["effect_handler"]
	var p0: PlayerState = state.players[0]
	var target := Cards.battle(3, 3000, "TARGET", [EVO_TRAIT])
	var filler := Cards.battle(1, 1000, "FILLER")
	p0.main_deck.assign([filler, target])
	var shuffles: Array[int] = [0]
	p0.deck_changed.connect(func() -> void: shuffles[0] += 1)

	assert_bool(await handler.perform_evolution(0, 1)).is_false()

	var searches := input.calls_of("search_cards")
	assert_int(searches.size()).is_equal(1)
	if searches.size() == 1:
		assert_int(searches[0]["decline"]).is_equal(PlayerInput.SearchDecline.EVOLVE)
	assert_int(shuffles[0]).is_equal(0 if decline else 1)
	assert_array(p0.zones[1]).contains_exactly([base])
	if decline:
		assert_array(p0.main_deck).contains_exactly([filler, target])
	_teardown(s)


## A "don't evolve" answer to a search that offers no decline is taken as a
## skip (searched, nothing chosen: shuffled), never as a card
## (hunterdurbin/godzilla-sim-issue-tracker#341). It also push_errors.
func test_an_unoffered_decline_is_a_skip() -> void:
	var state := States.make_state({})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [PlayerInput.DECLINED_SEARCH]}
	var s := _session(state, input)
	var handler: EffectHandler = s["effect_handler"]
	var p0: PlayerState = state.players[0]
	var target := Cards.battle(3, 3000, "TARGET")
	p0.main_deck.assign([target])
	var hand_before := p0.hand.size()
	var shuffles: Array[int] = [0]
	p0.deck_changed.connect(func() -> void: shuffles[0] += 1)

	var found: Dictionary = await handler.search_deck(0, func(_c: Dictionary) -> bool: return true, "search")

	assert_dict(found).is_empty()
	assert_int(shuffles[0]).is_equal(1)
	assert_array(p0.main_deck).contains_exactly([target])
	assert_int(p0.hand.size()).is_equal(hand_before)
	_teardown(s)


# --- EBP03-051 Godzilla Jr.: stacks on Little Godzilla when played by an effect ---

func test_ebp03_051_stacks_on_little_godzilla_through_an_effect_play(from: int,
		test_parameters := [
			[Source.HAND],
			[Source.DECK],
			[Source.DISCARD],
		]) -> void:
	var little := Real.instance("EBP02-033")
	var state := States.make_state({"p0": {"zone_cards": {2: little}}})
	var s := _session(state)
	var jr := Real.instance("EBP03-051")

	assert_bool(await _play(s, 0, from, 2, jr)).is_true()

	assert_array(state.players[0].zones[2]) \
		.override_failure_message("Godzilla Jr. from %s" % Source.keys()[from]) \
		.contains_exactly([jr, little])
	assert_bool(state.players[0].discard_pile.has(little)).is_false()
	_teardown(s)

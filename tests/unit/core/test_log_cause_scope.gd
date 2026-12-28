extends GdUnitTestSuite

## The game log's cause scope (ADR 0007; hunterdurbin/godzilla-sim-issue-tracker#124):
## every log entry carries an entry id (`eid`) and the `eid` of the player
## action or ability resolution it belongs to (`cause`); an automatic ability's
## ability resolution entry also names the entry that triggered it (`from`).
## Driven through the engine with synthetic card effects and a
## ScriptedPlayerInput; tokens are read off TurnManager / EffectHandler
## log_message exactly as the board, replay recorder and sim runner see them.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const PATH_A := "test://log_scope_a"
const PATH_B := "test://log_scope_b"
const PATH_C := "test://log_scope_c"
const PATH_D := "test://log_scope_d"
const PATH_MAY := "test://log_scope_may"
const PATH_E1 := "test://log_scope_e1"
const PATH_E2 := "test://log_scope_e2"
const PATH_F := "test://log_scope_f"
const PATH_CRUSHER := "test://log_scope_crusher"
const PATH_DISCARD := "test://log_scope_discard"
const PATH_ADVANCER := "test://log_scope_advancer"
const PATH_ADVANCE_WATCH := "test://log_scope_advance_watch"
const PATH_CRUSH_REVENGE := "test://log_scope_crush_revenge"
const PATH_KEYWORD := "test://log_scope_keyword"
const PATH_PROTECTED := "test://log_scope_protected"
const PATH_DESTROYER := "test://log_scope_destroyer"
const PATH_CUSTOM_SKIP := "test://log_scope_custom_skip"
const PATH_COST := "test://log_scope_cost"
const PATH_PLAYER := "test://log_scope_player"
const PATH_LEAVE := "test://log_scope_leave"


# --- Synthetic effects -------------------------------------------------------

## A: "<Enter> Destroy B and C. Then, draw 1." / "When this card is
## destroyed, draw 1."
class EffectA:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		await ctx.effect_handler.destroy_zones(ctx.opponent, [2, 3] as Array[int])
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)

	func on_destroy(ctx: EffectContext, _zone_idx: int) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


## B: "<Revenge> Your Rage +1."
class EffectB:
	extends CardEffect

	func on_revenge(ctx: EffectContext) -> void:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data["id"])


## C: a <Destroy> replacement (to the deck bottom instead).
class EffectC:
	extends CardEffect

	func on_would_be_destroyed(_ctx: EffectContext) -> bool:
		return true


## D (strategy): "When your Rage increases, destroy A (zone 3 of the
## opponent)."
class EffectD:
	extends CardEffect

	func on_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
		await ctx.effect_handler.destroy_zones(ctx.opponent, [2] as Array[int])


## "<Enter> You may draw 1." (Yes / No).
class EffectMay:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		var choice: int = await ctx.effect_handler.select_choice(ctx.owner.player_id,
				["STR_EFF_BTN_YES", "STR_EFF_BTN_NO"] as Array[String], "Draw 1?")
		if choice == 0:
			ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


## E1: "<Enter> Rage +1." — the Rage increase triggers F.
class EffectE1:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data["id"])


## E2: "<Enter> Rage +1." (a sibling of E1 in the same pool).
class EffectE2:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data["id"])


## F (strategy): "When your Rage increases, draw 1."
class EffectF:
	extends CardEffect

	func on_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


## "<Enter> Move your monster to zone 3." — the move crushes the battle
## card there (11.3).
class EffectCrusher:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.advance_monster_to_zone(ctx.owner.player_id, 3)


## "When this card is discarded from your hand, Rage +1."
class EffectDiscard:
	extends CardEffect

	func on_discard_from_hand(ctx: EffectContext) -> void:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data["id"])


## "<Enter> Advance your monster to zone 4."
class EffectAdvancer:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.advance_monster_to_zone(ctx.owner.player_id, 4)


## (strategy) "When your monster advances, draw 1."
class EffectAdvanceWatch:
	extends CardEffect

	func on_monster_advance(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


## "When this card is crushed, draw 1." / "<Revenge> Your Rage +1."
class EffectCrushRevenge:
	extends CardEffect

	func on_crush(ctx: EffectContext) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)

	func on_revenge(ctx: EffectContext) -> void:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data["id"])


## "<Enter> Draw 1." — declared with a condition keyword by each test.
class EffectKeyword:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


## "This card cannot be <Destroy> by effects."
class EffectProtected:
	extends CardEffect

	func can_be_destroyed(_ctx: EffectContext) -> bool:
		return false


## "<Enter> <Destroy> the battle card in your opponent's zone 3."
class EffectDestroyer:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		await ctx.effect_handler.destroy_zones(ctx.opponent, [2] as Array[int])


## "<Enter> You may draw 1." asked with its own labels; option 1 declines.
class EffectCustomSkip:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		var choice: int = await ctx.effect_handler.select_choice(ctx.owner.player_id,
				["Draw 1", "Keep my hand"] as Array[String], "Draw 1?", [], 1)
		if choice == 0:
			ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


## "To play this card, you may place the top card of your monster deck under
## your monster." (the primitive EBP04-012's alternate cost uses); "<Enter> Draw 1."
class EffectCost:
	extends CardEffect

	func apply_play_cost(ctx: EffectContext, _zone_index: int) -> bool:
		var choice: int = await ctx.effect_handler.select_choice(ctx.owner.player_id,
				["Pay", "Cancel"] as Array[String], "Pay the cost?")
		if choice != 0:
			return false
		ctx.effect_handler.place_cards_under_monster(ctx.owner.player_id,
				[ctx.owner.monster_deck[0]] as Array[Dictionary])
		return true

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


## "<Enter> Play the card in your hand into your zone 3."
class EffectPlayer:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.play_battle_card_from_hand(ctx.owner.player_id, ctx.owner.hand[0], 2)


## "When this card leaves play, draw 1."
class EffectLeave:
	extends CardEffect

	func on_leave_play(ctx: EffectContext, _zone_idx: int) -> void:
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


# --- Helpers -----------------------------------------------------------------

## Every TurnManager a test builds, torn down after it (CLAUDE.md: every
## TurnManager owner calls teardown() or the cyclic engine graph leaks).
var _tms: Array[TurnManager] = []


func after_test() -> void:
	for tm in _tms:
		tm.teardown()
	_tms.clear()


func _turn_manager(state: GameState, input: ScriptedPlayerInput) -> TurnManager:
	var tm := States.make_turn_manager(state, input)
	_tms.append(tm)
	return tm

func _card(id: String, path: String, strategy: bool = false) -> Dictionary:
	var card := Cards.strategy(1, id) if strategy else Cards.battle(1, 5000, id)
	card["effect_script"] = path
	return card


func _deck(n: int) -> Array:
	var deck: Array = []
	for i in range(n):
		deck.append(Cards.battle(1, 5000, "DECK-%d" % i))
	return deck


## A TurnManager over `state` with the given synthetic effects registered,
## and every log token it emits appended to the returned array (the
## board's / replay recorder's view: TurnManager + EffectHandler log_message).
func _match(state: GameState, input: ScriptedPlayerInput, effects: Dictionary) -> Dictionary:
	var tm := _turn_manager(state, input)
	for path: String in effects:
		var entry: Array = effects[path]
		tm.effect_handler.registry.register_for_test(path, entry[0], entry[1],
				entry[2] if entry.size() > 2 else {})
	var tokens: Array[Dictionary] = []
	tm.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	tm.effect_handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	return {"tm": tm, "tokens": tokens}


## The one token of `type` (with `card_id` when given); fails the test when
## there is not exactly one.
func _one(tokens: Array[Dictionary], type: String, card_id: String = "", key: String = "card_id") -> Dictionary:
	var found: Array[Dictionary] = []
	for t in tokens:
		if t.get("type", "") == type and (card_id.is_empty() or str(t.get(key, "")) == card_id):
			found.append(t)
	assert_int(found.size()).override_failure_message(
			"expected one %s %s in %s" % [type, card_id, str(tokens)]).is_equal(1)
	return found[0] if found.size() == 1 else {}


## The one ability resolution entry of `card_id`'s `method` ability.
func _resolution(tokens: Array[Dictionary], card_id: String, method: String) -> Dictionary:
	var found: Array[Dictionary] = []
	for t in tokens:
		if t.get("type", "") == "ability_resolved" and str(t.get("card_id", "")) == card_id \
				and str(t.get("ability", "")) == method:
			found.append(t)
	assert_int(found.size()).override_failure_message(
			"expected one %s %s entry in %s" % [card_id, method, str(tokens)]).is_equal(1)
	return found[0] if found.size() == 1 else {}


func _eid(token: Dictionary) -> int:
	return int(token.get("eid", -100))


func _cause(token: Dictionary) -> int:
	return int(token.get("cause", -1))


func _from(token: Dictionary) -> int:
	return int(token.get("from", -1))


# --- The hunterdurbin/godzilla-sim-issue-tracker#123 extreme case ---------------------------------------------------

func test_extreme_case_nests_each_entry_inside_its_cause() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#123, grilling rendering 3:
	# play A (Enter: destroy B and C, then draw 1); C has a replacement
	# effect; B's Revenge gives +1 Rage; strategy D triggers on that increase
	# and destroys A; A's on-destroy draws 1.
	var a := _card("A", PATH_A)
	var b := _card("B", PATH_B)
	var c := _card("C", PATH_C)
	var d := _card("D", PATH_D, true)
	var state := States.make_state({
		"p0": {"hand": [a], "main_deck": _deck(5)},
		"p1": {"zone_cards": {2: b, 3: c}, "strategy_zones": [d], "main_deck": _deck(5)},
	})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_A: [EffectA.new(), ["on_enter", "on_destroy"]],
		PATH_B: [EffectB.new(), ["on_revenge"]],
		PATH_C: [EffectC.new(), ["on_would_be_destroyed"]],
		PATH_D: [EffectD.new(), ["on_rage_changed"]],
	})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]

	await tm.execute_action(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 0, "zone_index": 2})

	var played_a := _one(tokens, "played_battle", "A")
	var a_enter := _resolution(tokens, "A", "on_enter")
	var destroyed_b := _one(tokens, "effect_destroyed_card", "B", "destroyed_id")
	var b_revenge := _resolution(tokens, "B", "on_revenge")
	var d_res := _resolution(tokens, "D", "on_rage_changed")
	var destroyed_a := _one(tokens, "effect_destroyed_card", "A", "destroyed_id")
	var a_on_destroy := _resolution(tokens, "A", "on_destroy")
	# The play is an action at turn level; it opens the scope.
	assert_bool(played_a.has("cause")).is_false()
	# A's Enter is under "played A".
	assert_int(_cause(a_enter)).is_equal(_eid(played_a))
	assert_int(_cause(destroyed_b)).is_equal(_eid(a_enter))
	# B's Revenge is under A's Enter, from "destroyed B".
	assert_int(_cause(b_revenge)).is_equal(_eid(a_enter))
	assert_int(_from(b_revenge)).is_equal(_eid(destroyed_b))
	# D is under B's Revenge, from B's Rage increase.
	var rage_up := _one(tokens, "rage_gained")
	assert_int(_cause(rage_up)).is_equal(_eid(b_revenge))
	assert_int(_cause(d_res)).is_equal(_eid(b_revenge))
	assert_int(_from(d_res)).is_equal(_eid(rage_up))
	# A's on-destroy is under D (resolved on the spot inside D's effect).
	assert_int(_cause(destroyed_a)).is_equal(_eid(d_res))
	assert_int(_cause(a_on_destroy)).is_equal(_eid(d_res))
	_assert_ids_in_order(tokens)


func _assert_ids_in_order(tokens: Array[Dictionary]) -> void:
	## Every token is stamped, entry ids strictly increase in emission order,
	## and every cause / from names an entry already in the log.
	var seen: Dictionary = {}
	var last := -1
	for t in tokens:
		assert_bool(t.has("eid")).override_failure_message("unstamped %s" % str(t)).is_true()
		var eid := _eid(t)
		assert_int(eid).override_failure_message("eid out of order at %s" % str(t)).is_greater(last)
		last = eid
		if t.has("cause"):
			assert_bool(seen.has(_cause(t))).override_failure_message("unknown cause in %s" % str(t)).is_true()
		if t.has("from"):
			assert_bool(seen.has(_from(t))).override_failure_message("unknown from in %s" % str(t)).is_true()
		seen[eid] = true


# --- Check-timing reorder ----------------------------------------------------

func test_ability_resolved_after_a_sibling_keeps_its_cause_and_ids_stay_in_order() -> void:
	# E1 and E2 enter standby together; E1's Rage increase triggers F. The
	# turn player resolves E1, then picks E2 before F: F is still logged
	# inside E1 (hunterdurbin/godzilla-sim-issue-tracker#123 row 3), after E2's lines, from E1's Rage line.
	var e1 := _card("E1", PATH_E1)
	var e2 := _card("E2", PATH_E2)
	var f := _card("F", PATH_F, true)
	var state := States.make_state({
		"p0": {"zone_cards": {2: e1, 3: e2}, "strategy_zones": [f], "main_deck": _deck(5)},
	})
	var input := ScriptedPlayerInput.new()
	# E1 before E2; then E2 (seq 1) before F (seq 2); then the F copies.
	input.answers = {"choose_option": [0, 0, 0]}
	var m := _match(state, input, {
		PATH_E1: [EffectE1.new(), ["on_enter"]],
		PATH_E2: [EffectE2.new(), ["on_enter"]],
		PATH_F: [EffectF.new(), ["on_rage_changed"]],
	})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.dispatcher.trigger_enter(0, e1)
	tm.effect_handler.dispatcher.trigger_enter(0, e2)

	await tm.effect_handler.check_timing.resolve()

	var e1_res := _resolution(tokens, "E1", "on_enter")
	var e2_res := _resolution(tokens, "E2", "on_enter")
	var e1_rage := _one(tokens, "rage_gained", "E1", "source_id")
	var f_entries: Array[Dictionary] = []
	for t in tokens:
		if t.get("type", "") == "ability_resolved" and t.get("card_id", "") == "F":
			f_entries.append(t)
	assert_int(f_entries.size()).is_equal(2)
	if f_entries.size() < 2:
		return
	# The first F resolved was triggered by E1 and resolves after E2.
	assert_int(_eid(f_entries[0])).is_greater(_eid(e2_res))
	assert_int(_cause(f_entries[0])).is_equal(_eid(e1_res))
	assert_int(_from(f_entries[0])).is_equal(_eid(e1_rage))
	assert_int(_cause(f_entries[1])).is_equal(_eid(e2_res))
	# Neither E is inside anything: they resolved at turn level.
	assert_bool(e1_res.has("cause")).is_false()
	assert_bool(e2_res.has("cause")).is_false()
	_assert_ids_in_order(tokens)


# --- Declined / no effect ----------------------------------------------------

func _may_match(answer: int) -> Dictionary:
	var card := _card("MAY", PATH_MAY)
	var state := States.make_state({"p0": {"hand": [card], "main_deck": _deck(5)}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [answer]}
	var m := _match(state, input, {PATH_MAY: [EffectMay.new(), ["on_enter"]]})
	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 2})
	return m


func test_a_refused_may_is_logged_declined_inside_the_play() -> void:
	var m: Dictionary = await _may_match(1)
	var tokens: Array[Dictionary] = m["tokens"]
	var entry := _resolution(tokens, "MAY", "on_enter")
	assert_str(str(entry.get("result", ""))).is_equal("declined")
	assert_int(_cause(entry)).is_equal(_eid(_one(tokens, "played_battle", "MAY")))
	assert_str(GameLog.render_plain(entry)).contains(TranslationServer.translate("STR_LOG_ABILITY_DECLINED").strip_edges())
	_assert_ids_in_order(tokens)


func test_an_accepted_may_shows_what_it_did_inside_it() -> void:
	# Accepted: its draw is logged inside it (hunterdurbin/godzilla-sim-issue-tracker#127),
	# so it is neither declined nor no_effect. (An empty resolution reads
	# no_effect: test_log_coverage's Revenge.)
	var m: Dictionary = await _may_match(0)
	var tokens: Array[Dictionary] = m["tokens"]
	var entry := _resolution(tokens, "MAY", "on_enter")
	assert_bool(entry.has("result")).is_false()
	assert_int(_cause(_one(tokens, "cards_drawn"))).is_equal(_eid(entry))


func test_a_resolution_with_child_entries_has_no_result() -> void:
	var e1 := _card("E1", PATH_E1)
	var state := States.make_state({"p0": {"zone_cards": {2: e1}}})
	var m2 := _match(state, ScriptedPlayerInput.new(), {PATH_E1: [EffectE1.new(), ["on_enter"]]})
	(m2["tm"] as TurnManager).effect_handler.dispatcher.trigger_enter(0, e1)
	await (m2["tm"] as TurnManager).effect_handler.check_timing.resolve()
	var entry := _resolution(m2["tokens"], "E1", "on_enter")
	assert_bool(entry.has("result")).is_false()


# --- Rule actions ------------------------------------------------------------

func test_a_crush_is_logged_inside_the_resolution_that_caused_it() -> void:
	# The Enter moves the monster onto zone 3's battle card: the crush (an
	# interrupt rule action, 11.1.2.1) is logged inside that resolution, and
	# the crushed card's Revenge resolves inside it too, from the crush line.
	var crusher := _card("CRUSHER", PATH_CRUSHER)
	var victim := _card("VICTIM", PATH_B)
	var state := States.make_state({
		"p0": {"hand": [crusher], "zone_cards": {2: victim}, "main_deck": _deck(5)},
	})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_CRUSHER: [EffectCrusher.new(), ["on_enter"]],
		PATH_B: [EffectB.new(), ["on_revenge"]],
	})
	var tokens: Array[Dictionary] = m["tokens"]

	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 4})

	var enter := _resolution(tokens, "CRUSHER", "on_enter")
	var crushed := _one(tokens, "battle_card_crushed", "VICTIM")
	var revenge := _resolution(tokens, "VICTIM", "on_revenge")
	assert_int(_cause(crushed)).is_equal(_eid(enter))
	assert_int(_cause(revenge)).is_equal(_eid(enter))
	assert_int(_from(revenge)).is_equal(_eid(crushed))
	_assert_ids_in_order(tokens)


# --- Action first; replacements (hunterdurbin/godzilla-sim-issue-tracker#123 rows 27, 28) ---

func test_a_play_that_overloads_logs_the_play_first_with_the_overload_under_it() -> void:
	# Overload happens at placement (ADR 0001), before the card lands, but the
	# play's own entry comes first and the overload nests under it (row 27).
	var old := Cards.battle(1, 5000, "OLD")
	var new_card := Cards.battle(1, 5000, "NEW")
	var state := States.make_state({"p0": {"hand": [new_card], "zone_cards": {2: old}, "main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {})
	var tokens: Array[Dictionary] = m["tokens"]

	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 2})

	var played := _one(tokens, "played_battle", "NEW")
	var overloaded := _one(tokens, "battle_card_overloaded", "OLD")
	assert_bool(played.has("cause")).is_false()
	assert_int(_cause(overloaded)).is_equal(_eid(played))
	assert_int(_eid(overloaded)).is_greater(_eid(played))
	assert_int(tokens.find(played)).is_equal(0)
	# Emitted while the card is in flight, it still points at where it lands.
	assert_dict((played[LogPlace.KEY_PLACES] as Dictionary)["card_id"]).is_equal({
		LogPlace.KEY_ORIGIN: LogPlace.location(0, LogPlace.AREA_HAND),
		LogPlace.KEY_DEST: LogPlace.location(0, LogPlace.AREA_ZONE, 2)})
	_assert_ids_in_order(tokens)


func test_an_enter_after_an_overload_belongs_to_the_play_without_a_from_caption() -> void:
	# The play's own entry, not the overload line above the card's landing,
	# made its <Enter> trigger.
	var old := Cards.battle(1, 5000, "OLD")
	var new_card := _card("NEW", PATH_KEYWORD)
	var state := States.make_state({"p0": {"hand": [new_card], "zone_cards": {2: old}, "main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {PATH_KEYWORD: [EffectKeyword.new(), ["on_enter"]]})
	var tokens: Array[Dictionary] = m["tokens"]

	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 2})

	var played := _one(tokens, "played_battle", "NEW")
	var enter := _resolution(tokens, "NEW", "on_enter")
	assert_int(_cause(enter)).is_equal(_eid(played))
	assert_bool(enter.has("from")).is_false()
	assert_int(_one(tokens, "battle_card_overloaded", "OLD").size()).is_greater(0)
	_assert_ids_in_order(tokens)


func test_a_replaced_overload_is_a_would_be_entry_with_the_replacement_under_it() -> void:
	# Row 28: play › "OLD would be overloaded" › "OLD's effect: it went to the
	# bottom of the deck instead".
	var old := _card("OLD", PATH_C)
	var new_card := Cards.battle(1, 5000, "NEW")
	var state := States.make_state({"p0": {"hand": [new_card], "zone_cards": {2: old}, "main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {PATH_C: [EffectC.new(), ["on_would_be_destroyed"]]})
	var tokens: Array[Dictionary] = m["tokens"]

	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 2})

	var played := _one(tokens, "played_battle", "NEW")
	var would := _one(tokens, "would_be_destroyed", "OLD")
	var replacement := _one(tokens, "destroy_replacement", "OLD", "replacer_id")
	assert_int(_cause(would)).is_equal(_eid(played))
	assert_int(_cause(replacement)).is_equal(_eid(would))
	assert_int(tokens.filter(func(t: Dictionary) -> bool:
			return t.get("type", "") == "battle_card_overloaded").size()).is_equal(0)
	assert_str(GameLog.render_plain(would, 0)).is_equal("❰OLD❱ in your Zone 3 would be overloaded")
	assert_str(GameLog.render_plain(replacement, 0)) \
			.is_equal("❰OLD❱'s effect: it went to the bottom of the deck instead")
	assert_int(GameLog.kind_of(would)).is_equal(GameLog.Kind.RULE_ACTION)
	assert_int(GameLog.kind_of(replacement)).is_equal(GameLog.Kind.ABILITY)
	assert_str(str(state.players[0].main_deck[-1].get("id", ""))).is_equal("OLD")
	_assert_ids_in_order(tokens)


func test_an_effect_destroy_that_is_replaced_nests_under_the_ability() -> void:
	# ability › "would be destroyed" › replacement.
	var destroyer := _card("DESTROYER", PATH_DESTROYER)
	var replacer := _card("REPL", PATH_C)
	var state := States.make_state({"p0": {"zone_cards": {3: destroyer}},
		"p1": {"zone_cards": {2: replacer}, "main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_DESTROYER: [EffectDestroyer.new(), ["on_enter"]],
		PATH_C: [EffectC.new(), ["on_would_be_destroyed"]],
	})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.dispatcher.trigger_enter(0, destroyer)
	await tm.effect_handler.check_timing.resolve()

	var enter := _resolution(tokens, "DESTROYER", "on_enter")
	var would := _one(tokens, "would_be_destroyed", "REPL")
	var replacement := _one(tokens, "destroy_replacement", "REPL", "replacer_id")
	assert_int(_cause(would)).is_equal(_eid(enter))
	assert_int(_cause(replacement)).is_equal(_eid(would))
	assert_str(GameLog.render_plain(would, 0)).is_equal("❰REPL❱ in Player 2's Zone 3 would be destroyed")
	_assert_ids_in_order(tokens)


## An effect play: Player's <Enter> plays NEW from the hand onto `old` in
## zone 3 (an empty zone when `old` is {}). Returns the match.
func _effect_play_onto(old: Dictionary, effects: Dictionary) -> Dictionary:
	var player := _card("PLAYER", PATH_PLAYER)
	var new_card := _card("NEW", PATH_KEYWORD)
	var zone_cards := {4: player}
	if not old.is_empty():
		zone_cards[2] = old
	var state := States.make_state({"p0": {"hand": [new_card], "zone_cards": zone_cards,
		"main_deck": _deck(5)}})
	effects[PATH_PLAYER] = [EffectPlayer.new(), ["on_enter"]]
	effects[PATH_KEYWORD] = [EffectKeyword.new(), ["on_enter"]]
	var m := _match(state, ScriptedPlayerInput.new(), effects)
	var tm: TurnManager = m["tm"]
	tm.effect_handler.dispatcher.trigger_enter(0, player)
	await tm.effect_handler.check_timing.resolve()
	return m


func test_an_effect_play_that_overloads_logs_the_play_first_with_the_overload_under_it() -> void:
	# ability › "played NEW" › "OLD was overloaded"
	# (hunterdurbin/godzilla-sim-issue-tracker#136, on the principle of
	# hunterdurbin/godzilla-sim-issue-tracker#123 row 27): the overloaded
	# card's leave-play ability is under the play too; NEW's <Enter> was
	# triggered by the play line.
	var m: Dictionary = await _effect_play_onto(_card("OLD", PATH_LEAVE), {PATH_LEAVE: [EffectLeave.new(), ["on_leave_play"]]})
	var tokens: Array[Dictionary] = m["tokens"]
	var ability := _resolution(tokens, "PLAYER", "on_enter")
	var played := _one(tokens, "effect_played_card", "NEW")
	var overloaded := _one(tokens, "battle_card_overloaded", "OLD")
	var leave := _resolution(tokens, "OLD", "on_leave_play")
	var enter := _resolution(tokens, "NEW", "on_enter")
	assert_int(_cause(played)).is_equal(_eid(ability))
	assert_int(_cause(overloaded)).is_equal(_eid(played))
	assert_int(_eid(overloaded)).is_greater(_eid(played))
	assert_int(_cause(leave)).is_equal(_eid(played))
	# Triggered as the old stack left, before its overload line: the play
	# it sits under is its trigger, so no `⤷ from` caption.
	assert_bool(leave.has("from")).is_false()
	assert_int(_cause(enter)).is_equal(_eid(ability))
	assert_int(_from(enter)).is_equal(_eid(played))
	# Emitted while the card is in flight, it still points at where it lands.
	assert_dict((played[LogPlace.KEY_PLACES] as Dictionary)["card_id"]).is_equal({
		LogPlace.KEY_ORIGIN: LogPlace.location(0, LogPlace.AREA_HAND),
		LogPlace.KEY_DEST: LogPlace.location(0, LogPlace.AREA_ZONE, 2)})
	_assert_ids_in_order(tokens)


func test_an_effect_play_whose_overload_is_replaced_nests_the_would_be_entry_under_the_play() -> void:
	# ability › "played NEW" › "OLD would be overloaded" › replacement.
	var m: Dictionary = await _effect_play_onto(_card("OLD", PATH_C), {PATH_C: [EffectC.new(), ["on_would_be_destroyed"]]})
	var tokens: Array[Dictionary] = m["tokens"]
	var played := _one(tokens, "effect_played_card", "NEW")
	var would := _one(tokens, "would_be_destroyed", "OLD")
	var replacement := _one(tokens, "destroy_replacement", "OLD", "replacer_id")
	assert_int(_cause(would)).is_equal(_eid(played))
	assert_int(_cause(replacement)).is_equal(_eid(would))
	assert_int(_from(_resolution(tokens, "NEW", "on_enter"))).is_equal(_eid(played))
	_assert_ids_in_order(tokens)


func test_an_effect_play_into_an_empty_zone_is_unchanged() -> void:
	var m: Dictionary = await _effect_play_onto({}, {})
	var tokens: Array[Dictionary] = m["tokens"]
	var played := _one(tokens, "effect_played_card", "NEW")
	assert_int(_cause(played)).is_equal(_eid(_resolution(tokens, "PLAYER", "on_enter")))
	assert_int(_from(_resolution(tokens, "NEW", "on_enter"))).is_equal(_eid(played))
	assert_dict((played[LogPlace.KEY_PLACES] as Dictionary)["card_id"]).is_equal({
		LogPlace.KEY_ORIGIN: LogPlace.location(0, LogPlace.AREA_HAND),
		LogPlace.KEY_DEST: LogPlace.location(0, LogPlace.AREA_ZONE, 2)})
	_assert_ids_in_order(tokens)


func test_a_stack_played_from_under_a_strategy_logs_the_play_before_its_overload() -> void:
	# EBP05-058's play of a held stack (EnterZone.enter_stack) onto OLD.
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 5000, "OLD")}, "main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.enter_zone.enter_stack(0, [Cards.battle(1, 5000, "TOP"), Cards.battle(1, 5000, "UNDER")], 2)
	var played := _one(tokens, "effect_played_card", "TOP")
	var overloaded := _one(tokens, "battle_card_overloaded", "OLD")
	assert_int(_cause(overloaded)).is_equal(_eid(played))
	assert_int(_eid(overloaded)).is_greater(_eid(played))
	assert_dict((played[LogPlace.KEY_PLACES] as Dictionary)["card_id"]).is_equal(
			{LogPlace.KEY_DEST: LogPlace.location(0, LogPlace.AREA_ZONE, 2)})
	_assert_ids_in_order(tokens)


func test_a_replaced_crush_is_a_would_be_crushed_entry() -> void:
	var crusher := _card("CRUSHER", PATH_CRUSHER)
	var victim := _card("VICTIM", PATH_C)
	var state := States.make_state({
		"p0": {"hand": [crusher], "zone_cards": {2: victim}, "main_deck": _deck(5)},
	})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_CRUSHER: [EffectCrusher.new(), ["on_enter"]],
		PATH_C: [EffectC.new(), ["on_would_be_destroyed"]],
	})
	var tokens: Array[Dictionary] = m["tokens"]

	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 4})

	var enter := _resolution(tokens, "CRUSHER", "on_enter")
	var would := _one(tokens, "would_be_destroyed", "VICTIM")
	var replacement := _one(tokens, "destroy_replacement", "VICTIM", "replacer_id")
	assert_int(_cause(would)).is_equal(_eid(enter))
	assert_int(_cause(replacement)).is_equal(_eid(would))
	assert_str(GameLog.render_plain(would, 0)).is_equal("❰VICTIM❱ in your Zone 3 would be crushed")
	_assert_ids_in_order(tokens)


func test_a_paid_cost_nests_under_its_play() -> void:
	var payer := _card("PAYER", PATH_COST)
	var state := States.make_state({"p0": {"hand": [payer], "main_deck": _deck(5),
			"monster_deck": [Cards.monster(3, 5000, [CardEnums.CardTrait.GODZILLA], "UNDER")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]}
	var m := _match(state, input, {PATH_COST: [EffectCost.new(), ["apply_play_cost", "on_enter"]]})
	var tokens: Array[Dictionary] = m["tokens"]

	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 2})

	var played := _one(tokens, "played_battle", "PAYER")
	assert_int(tokens.find(played)).is_equal(0)
	assert_bool(bool(played.get("has_enter", false))).is_true()
	assert_int(tokens.size()).is_greater(1)
	if tokens.size() < 2:
		return
	var cost: Dictionary = tokens[1]
	assert_str(str(cost.get("type", ""))).is_equal("effect_placed_under_monster")
	assert_int(_cause(cost)).is_equal(_eid(played))
	_assert_ids_in_order(tokens)


func test_a_declined_cost_logs_the_cancel_and_no_play() -> void:
	# Rank 3 against the opponent's zone 1: declined, the play cannot go
	# ahead without the cost (hunterdurbin/godzilla-sim-issue-tracker#333).
	var payer := _card("PAYER", PATH_COST)
	payer["rank"] = 3
	var state := States.make_state({"p0": {"hand": [payer], "main_deck": _deck(5),
			"monster_deck": [Cards.monster(3, 5000, [CardEnums.CardTrait.GODZILLA], "UNDER")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var m := _match(state, input, {PATH_COST: [EffectCost.new(), ["apply_play_cost", "on_enter"]]})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]

	await tm.execute_action(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 0, "zone_index": 2})
	tm.effect_handler.log_message.emit(GameLog.player_pass(0))

	assert_int(tokens.size()).is_equal(2)
	var cancelled := _one(tokens, "play_cancelled")
	assert_bool(cancelled.has("cause")).is_false()
	# The reserved entry id was given back: no gap.
	assert_int(_eid(tokens[1])).is_equal(_eid(cancelled) + 1)
	_assert_ids_in_order(tokens)


func test_a_monster_play_with_a_paid_alternate_cost_logs_the_play_first() -> void:
	var monster := Cards.monster(3, 5000, [CardEnums.CardTrait.GODZILLA], "NEWMON")
	monster["effect_script"] = PATH_COST
	var state := States.make_state({"p0": {"hand": [monster], "main_deck": _deck(5),
			"monster_deck": [Cards.monster(3, 5000, [CardEnums.CardTrait.GODZILLA], "UNDER")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]}
	var m := _match(state, input, {PATH_COST: [EffectCost.new(), ["apply_play_cost"]]})
	var tokens: Array[Dictionary] = m["tokens"]

	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": 0})

	var played := _one(tokens, "played_monster", "NEWMON")
	assert_int(tokens.find(played)).is_equal(0)
	assert_dict(((played[LogPlace.KEY_PLACES] as Dictionary)["card_id"] as Dictionary)[LogPlace.KEY_DEST]) \
			.is_equal(LogPlace.location(0, LogPlace.AREA_MONSTER))
	assert_int(tokens.size()).is_greater(1)
	if tokens.size() < 2:
		return
	assert_int(_cause(tokens[1])).is_equal(_eid(played))
	_assert_ids_in_order(tokens)


# --- Turn level and copies ---------------------------------------------------

func test_turn_and_phase_tokens_sit_at_depth_zero_and_the_action_scope_closes() -> void:
	var state := States.make_state({"p0": {"hand": [_card("MAY", PATH_MAY)], "main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {PATH_MAY: [EffectMay.new(), ["on_enter"]]})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	await tm.execute_action(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 0, "zone_index": 2})
	# A line after the action and its check timing is at turn level again.
	tm.log_message.emit(GameLog.phase_start(CardEnums.GamePhase.COUNTER))
	tm.effect_handler.log_message.emit(GameLog.invade1_blocked("BLOCK"))
	var phase := _one(tokens, "phase_start")
	assert_bool(phase.has("cause")).is_false()
	assert_bool(tokens[-1].has("cause")).is_false()
	assert_str(GameLog.render_plain(phase)).contains(TranslationServer.translate("STR_PHASE_COUNTER"))
	_assert_ids_in_order(tokens)


func test_the_counter_line_opens_the_counter_action() -> void:
	# The engine writes the counter line itself (CounterResolver): it opens
	# the counter action, so the counter-phase abilities and the retreat
	# nest under it on every listener — board, recorder, server, sim.
	var state := States.make_state({"current_player_id": 0})
	var tm := _turn_manager(state, ScriptedPlayerInput.new())
	var tokens: Array[Dictionary] = []
	tm.effect_handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	var scope := tm.effect_handler.log_scope
	scope.begin_action()
	await tm.action_handler.resolve_counter(state)
	tm.effect_handler.check_timing.submit([StandbyEntry.new(0, Cards.battle(1, 5000, "W"), func() -> void: pass)])
	await tm.effect_handler.check_timing.resolve()
	scope.end_action()
	var counter: Dictionary = tokens.filter(func(t: Dictionary) -> bool:
			return str(t.get("type", "")).begins_with("counter_"))[0]
	assert_bool(counter.has("cause")).is_false()
	var entry := _resolution(tokens, "W", "")
	assert_int(_cause(entry)).is_equal(_eid(counter))
	_assert_ids_in_order(tokens)


func test_an_ability_a_cost_triggers_belongs_to_the_action() -> void:
	# Gain Rage discards its card before the Rage line opens the action: the
	# discard's watcher still resolves inside the action.
	var cost := _card("COST", PATH_DISCARD)
	var state := States.make_state({"p0": {"hand": [cost], "main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {PATH_DISCARD: [EffectDiscard.new(), ["on_discard_from_hand"]]})
	var tokens: Array[Dictionary] = m["tokens"]
	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.GAIN_RAGE, {"hand_index": 0})
	var gained := _one(tokens, "gained_rage")
	var watcher := _resolution(tokens, "COST", "on_discard_from_hand")
	assert_int(_cause(watcher)).is_equal(_eid(gained))
	_assert_ids_in_order(tokens)


# --- Folded monster moves (hunterdurbin/godzilla-sim-issue-tracker#123 row 24) ---

func test_abilities_a_folded_move_triggers_point_at_its_one_entry() -> void:
	# A 3-step advance is one entry; the watcher triggers on every step, and
	# each copy resolves inside the Enter with its caption on that entry.
	var advancer := _card("ADV", PATH_ADVANCER)
	var watcher := _card("WATCH", PATH_ADVANCE_WATCH, true)
	var state := States.make_state({"p0": {"hand": [advancer], "strategy_zones": [watcher],
		"main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_ADVANCER: [EffectAdvancer.new(), ["on_enter"]],
		PATH_ADVANCE_WATCH: [EffectAdvanceWatch.new(), ["on_monster_advance"]],
	})
	var tokens: Array[Dictionary] = m["tokens"]
	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 6})
	var enter := _resolution(tokens, "ADV", "on_enter")
	var moved := _one(tokens, "monster_moved")
	assert_int((moved["steps"] as Array).size()).is_equal(3)
	assert_int(_cause(moved)).is_equal(_eid(enter))
	var watches := tokens.filter(func(t: Dictionary) -> bool:
		return t.get("type") == "ability_resolved" and t.get("card_id") == "WATCH")
	assert_int(watches.size()).is_equal(3)
	for w: Dictionary in watches:
		assert_int(_cause(w)).is_equal(_eid(enter))
		assert_int(_from(w)).is_equal(_eid(moved))
	_assert_ids_in_order(tokens)


# --- Crush and Revenge in one standby entry ------------------------------------

func test_a_crushed_card_with_crush_and_revenge_shows_both_on_its_entry() -> void:
	var crusher := _card("CRUSHER", PATH_CRUSHER)
	var victim := _card("VICTIM", PATH_CRUSH_REVENGE)
	var state := States.make_state({
		"p0": {"hand": [crusher], "zone_cards": {2: victim}, "main_deck": _deck(5)},
	})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_CRUSHER: [EffectCrusher.new(), ["on_enter"]],
		PATH_CRUSH_REVENGE: [EffectCrushRevenge.new(), ["on_crush", "on_revenge"]],
	})
	var tokens: Array[Dictionary] = m["tokens"]
	await (m["tm"] as TurnManager).execute_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 4})
	var entry := _one(tokens, "ability_resolved", "VICTIM")
	assert_str(GameLog.render_plain(entry)).contains("Crush · Revenge")
	assert_int(_cause(_one(tokens, "cards_drawn"))).is_equal(_eid(entry))


# --- Keyword on the resolution entry (hunterdurbin/godzilla-sim-issue-tracker#123 row 25) ---

func _keyword_entry(filters: Dictionary, monster_zone: int) -> Dictionary:
	var card := _card("KW", PATH_KEYWORD)
	var state := States.make_state({"p0": {"monster_zone": monster_zone, "zone_cards": {0: card},
		"main_deck": _deck(5)}})
	var m := _match(state, ScriptedPlayerInput.new(), {PATH_KEYWORD: [EffectKeyword.new(), ["on_enter"],
		{"on_enter": [filters]}]})
	var tm: TurnManager = m["tm"]
	tm.effect_handler.dispatcher.trigger_enter(0, card)
	await tm.effect_handler.check_timing.resolve()
	return _resolution(m["tokens"], "KW", "on_enter")


func test_an_awakening_ability_shows_its_keyword_on_its_entry() -> void:
	var entry: Dictionary = await _keyword_entry({"awakening": 6}, 6)
	assert_int(int(entry.get("awakening", 0))).is_equal(6)
	assert_str(GameLog.render_plain(entry)).is_equal("✦ ❰KW❱ · Enter · Awakening 6")


func test_a_dominate_ability_shows_its_keyword_on_its_entry() -> void:
	var entry: Dictionary = await _keyword_entry({"dominate": true}, 3)
	assert_bool(bool(entry.get("dominate", false))).is_true()
	assert_str(GameLog.render_plain(entry)).is_equal("✦ ❰KW❱ · Enter · Dominate")


func test_an_ability_without_a_keyword_shows_none() -> void:
	var entry: Dictionary = await _keyword_entry({"played_from_hand": true}, 6)
	assert_bool(entry.has("awakening") or entry.has("dominate")).is_false()


# --- Continuous effects that stop something (hunterdurbin/godzilla-sim-issue-tracker#123 row 22) ---

func test_a_protection_that_stops_a_destroy_is_logged_inside_the_stopped_resolution() -> void:
	var destroyer := _card("DESTROYER", PATH_DESTROYER)
	var protected := _card("PROT", PATH_PROTECTED)
	var state := States.make_state({"p0": {"zone_cards": {3: destroyer}},
		"p1": {"zone_cards": {2: protected}}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_DESTROYER: [EffectDestroyer.new(), ["on_enter"]],
		PATH_PROTECTED: [EffectProtected.new(), []],
	})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.dispatcher.trigger_enter(0, destroyer)
	await tm.effect_handler.check_timing.resolve()
	var enter := _resolution(tokens, "DESTROYER", "on_enter")
	var stop := _one(tokens, "continuous_stop", "PROT")
	assert_str(str(stop["kind"])).is_equal(GameEvents.PASSIVE_DESTROY_PROTECTION)
	assert_int(_cause(stop)).is_equal(_eid(enter))
	assert_bool(enter.has("result")).is_false()
	assert_str(GameLog.render_plain(stop)).is_equal("❰PROT❱ prevented the destroy")
	assert_int(GameLog.kind_of(stop)).is_equal(GameLog.Kind.RULE_ACTION)
	assert_int(state.players[1].get_zone_top_card(2).size()).is_greater(0)


# --- A "may" declined through a custom-labelled option -----------------------

func test_a_may_declined_through_its_own_label_is_logged_declined() -> void:
	var card := _card("SKIP", PATH_CUSTOM_SKIP)
	var state := States.make_state({"p0": {"zone_cards": {3: card}, "main_deck": _deck(5)}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var m := _match(state, input, {PATH_CUSTOM_SKIP: [EffectCustomSkip.new(), ["on_enter"]]})
	var tm: TurnManager = m["tm"]
	tm.effect_handler.dispatcher.trigger_enter(0, card)
	await tm.effect_handler.check_timing.resolve()
	var entry := _resolution(m["tokens"], "SKIP", "on_enter")
	assert_str(str(entry.get("result", ""))).is_equal(CauseScope.RESULT_DECLINED)


# --- Yes/no blocks name their card (hunterdurbin/godzilla-sim-issue-tracker#130) ---

## (strategy) "Your monster cannot advance."
class EffectNoAdvance:
	extends CardEffect

	func can_monster_advance(_ctx: EffectContext) -> bool:
		return false


## (monster) "This card cannot invade."
class EffectNoInvade:
	extends CardEffect

	func can_monster_invade(_ctx: EffectContext) -> bool:
		return false


## "Your opponent cannot invade."
class EffectInvasionLock:
	extends CardEffect

	func prevents_opponent_invasion(_ctx: EffectContext) -> bool:
		return true


## (strategy) "Your monster cannot be moved by your opponent's effects."
class EffectMoveLock:
	extends CardEffect

	func prevents_opponent_monster_move(_ctx: EffectContext) -> bool:
		return true


## "Your Rage cannot be reduced by your opponent's effects."
class EffectRageGuard:
	extends CardEffect

	const PREVENTS_RAGE_REDUCTION_ABILITIES := [{"caused_by_opponent": true}]
	func prevents_rage_reduction(_ctx: EffectContext) -> bool:
		return true


## "<Enter> Move your opponent's monster to zone 5."
class EffectOpponentMover:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.teleport_monster(ctx.opponent.player_id, 5)


## "<Enter> Reduce your opponent's Rage by 1."
class EffectRageReducer:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)


const PATH_NO_ADVANCE := "test://log_scope_no_advance"
const PATH_NO_INVADE := "test://log_scope_no_invade"
const PATH_INVASION_LOCK := "test://log_scope_invasion_lock"
const PATH_MOVE_LOCK := "test://log_scope_move_lock"
const PATH_RAGE_GUARD := "test://log_scope_rage_guard"
const PATH_OPPONENT_MOVER := "test://log_scope_opponent_mover"
const PATH_RAGE_REDUCER := "test://log_scope_rage_reducer"


## The one stop line, checked: its card's kind, master and rendering.
func _stop(tokens: Array[Dictionary], card_id: String, kind: String, master: int, text: String) -> Dictionary:
	var stop := _one(tokens, "continuous_stop", card_id)
	assert_str(str(stop.get("kind", ""))).is_equal(kind)
	assert_int(int(stop.get("player_id", -1))).is_equal(master)
	assert_str(GameLog.render_plain(stop)).is_equal(text)
	assert_int(GameLog.kind_of(stop)).is_equal(GameLog.Kind.RULE_ACTION)
	return stop


func test_an_advance_block_is_logged_inside_the_stopped_resolution() -> void:
	var advancer := _card("ADV", PATH_ADVANCER)
	var lock := _card("NOADV", PATH_NO_ADVANCE, true)
	var state := States.make_state({"p0": {"zone_cards": {5: advancer}, "strategy_zones": [lock]}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_ADVANCER: [EffectAdvancer.new(), ["on_enter"]],
		PATH_NO_ADVANCE: [EffectNoAdvance.new(), ["can_monster_advance"]],
	})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.dispatcher.trigger_enter(0, advancer)
	await tm.effect_handler.check_timing.resolve()
	var stop := _stop(tokens, "NOADV", GameEvents.PASSIVE_ADVANCE_BLOCK, 0, "❰NOADV❱ prevented the advance")
	assert_int(_cause(stop)).is_equal(_eid(_resolution(tokens, "ADV", "on_enter")))
	assert_int(state.players[0].monster_zone).is_equal(1)


func test_the_end_phase_advance_block_is_logged_at_phase_level() -> void:
	var lock := _card("NOADV", PATH_NO_ADVANCE, true)
	var state := States.make_state({"p0": {"strategy_zones": [lock]}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_NO_ADVANCE: [EffectNoAdvance.new(), ["can_monster_advance"]],
	})
	var tm: TurnManager = m["tm"]
	tm.action_handler.execute_end_phase_advance(state)
	var stop := _stop(m["tokens"], "NOADV", GameEvents.PASSIVE_ADVANCE_BLOCK, 0, "❰NOADV❱ prevented the advance")
	assert_int(_cause(stop)).is_equal(-1)
	assert_int(state.players[0].monster_zone).is_equal(1)


func test_no_end_phase_advance_block_line_at_zone_8() -> void:
	# The 7.5.2 advance stops at zone 8 anyway: the block stopped nothing.
	var lock := _card("NOADV", PATH_NO_ADVANCE, true)
	var state := States.make_state({"p0": {"strategy_zones": [lock], "monster_zone": 8}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_NO_ADVANCE: [EffectNoAdvance.new(), ["can_monster_advance"]],
	})
	var tm: TurnManager = m["tm"]
	tm.action_handler.execute_end_phase_advance(state)
	var tokens: Array[Dictionary] = m["tokens"]
	assert_array(tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == "continuous_stop")).is_empty()
	assert_int(state.players[0].monster_zone).is_equal(8)


func test_a_monster_move_block_is_logged_inside_the_stopped_resolution() -> void:
	var mover := _card("MOVER", PATH_OPPONENT_MOVER)
	var lock := _card("DORMANT", PATH_MOVE_LOCK, true)
	var state := States.make_state({"p0": {"zone_cards": {3: mover}},
		"p1": {"monster_zone": 2, "strategy_zones": [lock]}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_OPPONENT_MOVER: [EffectOpponentMover.new(), ["on_enter"]],
		PATH_MOVE_LOCK: [EffectMoveLock.new(), ["prevents_opponent_monster_move"]],
	})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.dispatcher.trigger_enter(0, mover)
	await tm.effect_handler.check_timing.resolve()
	var stop := _stop(tokens, "DORMANT", GameEvents.PASSIVE_MONSTER_MOVE_BLOCK, 1,
			"❰DORMANT❱ prevented moving the monster")
	var enter := _resolution(tokens, "MOVER", "on_enter")
	assert_int(_cause(stop)).is_equal(_eid(enter))
	assert_bool(enter.has("result")).is_false()
	assert_int(state.players[1].monster_zone).is_equal(2)


func test_a_rage_reduction_prevention_is_logged_inside_the_stopped_resolution() -> void:
	var reducer := _card("REDUCER", PATH_RAGE_REDUCER)
	var guard := _card("GUARD", PATH_RAGE_GUARD, true)
	var state := States.make_state({"p0": {"zone_cards": {3: reducer}},
		"p1": {"rage": 3, "strategy_zones": [guard]}})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_RAGE_REDUCER: [EffectRageReducer.new(), ["on_enter"]],
		PATH_RAGE_GUARD: [EffectRageGuard.new(), ["prevents_rage_reduction"]],
	})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.dispatcher.trigger_enter(0, reducer)
	await tm.effect_handler.check_timing.resolve()
	var stop := _stop(tokens, "GUARD", GameEvents.PASSIVE_RAGE_REDUCTION_BLOCK, 1,
			"❰GUARD❱ prevented the Rage reduction")
	assert_int(_cause(stop)).is_equal(_eid(_resolution(tokens, "REDUCER", "on_enter")))
	assert_int(state.players[1].rage).is_equal(3)


## Pass the main phase of p0 (with `p0` / `p1` state options) and return
## the log tokens.
func _pass_main_phase(p0: Dictionary, p1: Dictionary) -> Dictionary:
	var deck := _deck(10)
	p0["main_deck"] = deck
	p1["main_deck"] = _deck(10)
	var state := States.make_state({"p0": p0, "p1": p1})
	state.current_phase = CardEnums.GamePhase.MAIN
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_NO_INVADE: [EffectNoInvade.new(), ["can_monster_invade"]],
		PATH_INVASION_LOCK: [EffectInvasionLock.new(), ["prevents_opponent_invasion"]],
	})
	var tm: TurnManager = m["tm"]
	tm.flow_state = TurnManager.FlowState.AWAITING_ACTION
	await tm.submit_action(CardEnums.ActionType.PASS)
	return m


func _no_invade_monster() -> Dictionary:
	var monster := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "ROSE")
	monster["effect_script"] = PATH_NO_INVADE
	return monster


func test_the_monsters_own_invasion_block_is_logged_inside_the_pass() -> void:
	var m: Dictionary = await _pass_main_phase(
			{"current_monster": _no_invade_monster(), "hand": [Cards.battle(1, 5000, "INV")]}, {})
	var tokens: Array[Dictionary] = m["tokens"]
	var stop := _stop(tokens, "ROSE", GameEvents.PASSIVE_INVASION_BLOCK, 0, "❰ROSE❱ prevented the invasion")
	assert_int(_cause(stop)).is_equal(_eid(_one(tokens, "player_pass", "")))


func test_the_opponents_invasion_block_is_logged_inside_the_pass() -> void:
	var m: Dictionary = await _pass_main_phase({"hand": [Cards.battle(1, 5000, "INV")]},
			{"zone_cards": {4: _card("LOCK", PATH_INVASION_LOCK)}})
	var tokens: Array[Dictionary] = m["tokens"]
	var stop := _stop(tokens, "LOCK", GameEvents.PASSIVE_INVASION_BLOCK, 1, "❰LOCK❱ prevented the invasion")
	assert_int(_cause(stop)).is_equal(_eid(_one(tokens, "player_pass", "")))


func _stops(m: Dictionary) -> Array:
	return (m["tokens"] as Array).filter(func(t: Dictionary) -> bool: return t.get("type") == "continuous_stop")


func test_an_invasion_block_is_logged_whatever_the_hand_holds() -> void:
	# A line only when the hand could pay the cost would reveal the hidden
	# hand (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	for hand: Array in [[], [Cards.strategy(1, "NOICON")]]:
		var m: Dictionary = await _pass_main_phase({"current_monster": _no_invade_monster(),
			"hand": hand}, {})
		var tokens: Array[Dictionary] = m["tokens"]
		var stop := _stop(tokens, "ROSE", GameEvents.PASSIVE_INVASION_BLOCK, 0, "❰ROSE❱ prevented the invasion")
		assert_int(_cause(stop)).is_equal(_eid(_one(tokens, "player_pass", "")))


func test_an_invasion_block_after_the_invasion_is_not_logged() -> void:
	# A player who already invaded (public) has nothing left to stop.
	var invaded: Dictionary = await _pass_main_phase({"current_monster": _no_invade_monster(),
		"hand": [Cards.battle(1, 5000, "INV")], "has_invaded_this_turn": true}, {})
	assert_array(_stops(invaded)).is_empty()


func test_the_strategy_lock_is_logged_inside_the_pass() -> void:
	# EBP02-070 (player 1's strategy) locks player 0's strategy plays.
	var m: Dictionary = await _pass_main_phase({"hand": [Cards.strategy(1, "STRAT")]},
			{"strategy_zones": [Real.instance("EBP02-070")]})
	var tokens: Array[Dictionary] = m["tokens"]
	var stop := _stop(tokens, "EBP02-070_T_0", GameEvents.PASSIVE_STRATEGY_LOCK, 1,
			"❰%s❱ prevented playing a strategy card" % GameLog.card_label("EBP02-070"))
	assert_int(_cause(stop)).is_equal(_eid(_one(tokens, "player_pass", "")))


func test_the_strategy_lock_is_logged_whatever_the_hand_holds() -> void:
	# An empty hand, no strategy card, or one whose rank does not fit: a
	# line only for a playable strategy card would reveal the hidden hand
	# (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	for hand: Array in [[], [Cards.battle(1, 5000, "BTL")], [Cards.strategy(9, "BIG")]]:
		var m: Dictionary = await _pass_main_phase({"hand": hand},
				{"strategy_zones": [Real.instance("EBP02-070")]})
		var tokens: Array[Dictionary] = m["tokens"]
		var stop := _stop(tokens, "EBP02-070_T_0", GameEvents.PASSIVE_STRATEGY_LOCK, 1,
				"❰%s❱ prevented playing a strategy card" % GameLog.card_label("EBP02-070"))
		assert_int(_cause(stop)).is_equal(_eid(_one(tokens, "player_pass", "")))


func test_a_strategy_lock_with_no_empty_strategy_zone_is_not_logged() -> void:
	# No empty strategy zone (public): no strategy card could be played, so
	# the lock kept nothing out.
	var full: Dictionary = await _pass_main_phase({"hand": [Cards.strategy(1, "STRAT")],
		"strategy_zones": [Cards.strategy(1, "S1"), Cards.strategy(1, "S2")]},
			{"strategy_zones": [Real.instance("EBP02-070")]})
	assert_array(_stops(full)).is_empty()


## Gigan(1972)'s per-card lock line: EBP05-045 in player 1's zone 3 locks
## player 0's rank-3 strategy plays (hunterdurbin/godzilla-sim-issue-tracker#134).
func _gigan_stop(tokens: Array[Dictionary]) -> Dictionary:
	return _stop(tokens, "EBP05-045_T_0", GameEvents.PASSIVE_STRATEGY_LOCK, 1,
			"❰%s❱ stopped rank-3 strategy plays" % GameLog.card_label("EBP05-045"))


func test_a_rank_strategy_lock_is_logged_inside_the_pass() -> void:
	var m: Dictionary = await _pass_main_phase({"monster_zone": 5, "hand": [Cards.strategy(3, "R3")]},
			{"zone_cards": {2: Real.instance("EBP05-045")}})
	var tokens: Array[Dictionary] = m["tokens"]
	assert_int(_cause(_gigan_stop(tokens))).is_equal(_eid(_one(tokens, "player_pass", "")))


func test_a_rank_strategy_lock_is_logged_whatever_the_hand_holds() -> void:
	# An empty hand, or a rank-3 strategy the monster zone does not reach
	# yet: a line only for a playable rank-3 card would reveal the hidden
	# hand (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	for p0: Dictionary in [{"hand": []}, {"monster_zone": 1, "hand": [Cards.strategy(3, "R3")]}]:
		var m: Dictionary = await _pass_main_phase(p0, {"zone_cards": {2: Real.instance("EBP05-045")}})
		var tokens: Array[Dictionary] = m["tokens"]
		assert_int(_cause(_gigan_stop(tokens))).is_equal(_eid(_one(tokens, "player_pass", "")))


func test_a_rank_strategy_lock_is_not_logged_while_the_player_has_a_strategy_in_play() -> void:
	# Gigan's own condition: "If your opponent has no strategy cards in play".
	var m: Dictionary = await _pass_main_phase({"hand": [Cards.strategy(3, "R3")],
		"strategy_zones": [Cards.strategy(1, "S1")]}, {"zone_cards": {2: Real.instance("EBP05-045")}})
	assert_array(_stops(m)).is_empty()


func test_a_rank_strategy_lock_is_not_logged_on_its_owners_turn() -> void:
	# <Opponent's Turn>: Gigan in the passing player's own zone 3 locks nothing.
	var m: Dictionary = await _pass_main_phase({"zone_cards": {2: Real.instance("EBP05-045")}},
			{"hand": [Cards.strategy(3, "R3")]})
	assert_array(_stops(m)).is_empty()


func test_a_rank_strategy_lock_reads_the_same_for_both_players() -> void:
	# A public line: no hidden-card marks, and each seat renders the same text.
	var m: Dictionary = await _pass_main_phase({"hand": [Cards.strategy(3, "R3")]},
			{"zone_cards": {2: Real.instance("EBP05-045")}})
	var stop := _gigan_stop(m["tokens"])
	assert_bool(stop.has(GameLog.KEY_HIDDEN) or stop.has(GameLog.KEY_HIDDEN_IDS)).is_false()
	assert_str(GameLog.render_plain(stop, 0)).is_equal(GameLog.render_plain(stop, 1))


func test_each_rank_strategy_lock_gets_its_own_line() -> void:
	var m: Dictionary = await _pass_main_phase({},
			{"zone_cards": {1: Real.instance("EBP05-045", 1), 2: Real.instance("EBP05-045")}})
	var tokens: Array[Dictionary] = m["tokens"]
	_gigan_stop(tokens)
	_stop(tokens, "EBP05-045_T_1", GameEvents.PASSIVE_STRATEGY_LOCK, 1,
			"❰%s❱ stopped rank-2 strategy plays" % GameLog.card_label("EBP05-045"))
	assert_array(_stops(m)).has_size(2)


func test_both_strategy_locks_are_logged_inside_the_pass() -> void:
	# EBP02-070 locks every strategy play, Gigan(1972) rank 3: a line each.
	var m: Dictionary = await _pass_main_phase({"hand": [Cards.strategy(3, "R3")]},
			{"strategy_zones": [Real.instance("EBP02-070")], "zone_cards": {2: Real.instance("EBP05-045")}})
	var tokens: Array[Dictionary] = m["tokens"]
	var pass_eid := _eid(_one(tokens, "player_pass", ""))
	assert_int(_cause(_gigan_stop(tokens))).is_equal(pass_eid)
	var lock := _stop(tokens, "EBP02-070_T_0", GameEvents.PASSIVE_STRATEGY_LOCK, 1,
			"❰%s❱ prevented playing a strategy card" % GameLog.card_label("EBP02-070"))
	assert_int(_cause(lock)).is_equal(pass_eid)
	assert_array(_stops(m)).has_size(2)


func test_a_strategy_lock_on_an_effect_play_is_logged_inside_the_stopped_resolution() -> void:
	# Q354: Destoroyah Perfect Form's <Enter> cannot play the chosen
	# "Godzilla vs. Destoroyah" while EBP02-070 locks player 0's strategy plays
	# (hunterdurbin/godzilla-sim-issue-tracker#133).
	var destoroyah := Real.instance("EBP01-060")
	var gvd := Real.instance("EBP01-065")
	var state := States.make_state({"p0": {"zone_cards": {4: destoroyah}},
		"p1": {"strategy_zones": [Real.instance("EBP02-070")]}})
	state.players[0].discard_pile.append(gvd)
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": gvd.get("id")}]}
	var m := _match(state, input, {})
	var tm: TurnManager = m["tm"]
	var tokens: Array[Dictionary] = m["tokens"]
	tm.effect_handler.dispatcher.trigger_enter(0, destoroyah, true, true)
	await tm.effect_handler.check_timing.resolve()
	var stop := _stop(tokens, "EBP02-070_T_0", GameEvents.PASSIVE_STRATEGY_LOCK, 1,
			"❰%s❱ prevented playing a strategy card" % GameLog.card_label("EBP02-070"))
	assert_int(_cause(stop)).is_equal(_eid(_resolution(tokens, "EBP01-060_T_0", "on_enter")))
	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()


func test_asking_the_strategy_lock_logs_nothing() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.strategy(1, "STRAT")]},
		"p1": {"strategy_zones": [Real.instance("EBP02-070")]}})
	var m := _match(state, ScriptedPlayerInput.new(), {})
	var tm: TurnManager = m["tm"]
	var q := tm.effect_handler.queries
	assert_str(str(q.opponent_strategy_plays_blocker(0).get("id", ""))).is_equal("EBP02-070_T_0")
	assert_bool(q.are_opponent_strategy_plays_blocked(0)).is_true()
	assert_array(tm.rules_engine.get_playable_strategy_cards(state.players[0])).is_empty()
	assert_bool(tm.rules_engine.strategy_lock_blocker(state.players[0]).is_empty()).is_false()
	assert_array(m["tokens"]).is_empty()


func test_asking_the_block_queries_logs_nothing() -> void:
	# The board and the bots ask the same queries hypothetically; only the
	# engine site that applies a stop logs it.
	var state := States.make_state({
		"p0": {"current_monster": _no_invade_monster(), "rage": 2, "hand": [Cards.battle(1, 5000, "INV")],
			"strategy_zones": [_card("NOADV", PATH_NO_ADVANCE, true), _card("DORMANT", PATH_MOVE_LOCK, true)],
			"zone_cards": {3: _card("GUARD", PATH_RAGE_GUARD)}},
		"p1": {"zone_cards": {4: _card("LOCK", PATH_INVASION_LOCK)}},
	})
	var m := _match(state, ScriptedPlayerInput.new(), {
		PATH_NO_INVADE: [EffectNoInvade.new(), ["can_monster_invade"]],
		PATH_INVASION_LOCK: [EffectInvasionLock.new(), ["prevents_opponent_invasion"]],
		PATH_NO_ADVANCE: [EffectNoAdvance.new(), ["can_monster_advance"]],
		PATH_MOVE_LOCK: [EffectMoveLock.new(), ["prevents_opponent_monster_move"]],
		PATH_RAGE_GUARD: [EffectRageGuard.new(), ["prevents_rage_reduction"]],
	})
	var tm: TurnManager = m["tm"]
	var q := tm.effect_handler.queries
	assert_bool(q.is_monster_advance_blocked(0)).is_true()
	assert_bool(q.is_own_invasion_blocked(0)).is_true()
	assert_bool(q.is_invasion_blocked(1)).is_true()
	assert_bool(q.is_opponent_monster_move_blocked(0)).is_true()
	assert_bool(q.rage_reduction_preventer_for(0, 1).is_empty()).is_false()
	assert_int(q.get_reducible_rage_by_opponent(0)).is_equal(0)
	assert_bool(tm.rules_engine.get_valid_actions(state).has(CardEnums.ActionType.INVADE)).is_false()
	assert_array(m["tokens"]).is_empty()

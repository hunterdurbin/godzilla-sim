extends GdUnitTestSuite

## The play stages as BoardAsks asks (hunterdurbin/godzilla-sim-issue-tracker#260):
## the card pick (CardPickStage), the slot picks (ZoneSlotStage,
## StrategySlotStage) and the End Main confirmation (EndMainConfirmStage),
## driven through BoardAsks' interface on a fake AskContext — what each
## stage offers, which gestures it takes, how the card pick hands on to its
## slot pick, CANCEL bringing the action buttons back, and a prompt opening
## over a stage quietly.


## Seat 0 at the turn; records what the stages drew and submitted.
class FakeContext:
	extends AskContext

	## The policy refuses intents of these kinds.
	var refused_kinds: Array[int] = []
	var refused_cards: Array[String] = [] # cards whose pick (or play) the policy refuses
	var refused_zones: Array[int] = [] # zones / strategy slots whose play the policy refuses
	var submitted: Array[BoardIntent] = []
	## Seat 0's hand: the engine's order, and the fan's (drawn right to left).
	var hand_ids: Array[String] = ["c0", "c1", "c2", "c3"]
	var fan_ids: Array[String] = ["c3", "c2", "c1", "c0"]
	var playable: Dictionary = {} # action -> hand indices
	var zones_for_card: Array[int] = [0, 1, 2]
	var free_strategy: Array[int] = [0, 1]
	var lit_hand: Dictionary = {} # seat -> fan indices selectable
	var lit_zones: Dictionary = {} # seat -> zones
	var lit_slots: Dictionary = {} # seat -> strategy slots
	var prompt_text := ""
	var cancel_enabled := false
	var confirm_enabled := false
	var highlighted := "" # the picked card's id ("" none)
	var collapsed: Array[int] = [] # seats whose hand collapsed for a placement
	var hands_restored := 0
	var actions_disabled := 0
	var actions_restored := 0

	func _init() -> void:
		super(null)

	func allows(probe: BoardIntent) -> bool:
		if probe.kind in refused_kinds or probe.card_id in refused_cards:
			return false
		if probe.kind == BoardIntent.Kind.PLAY or probe.kind == BoardIntent.Kind.PICK_STRATEGY:
			return probe.zone not in refused_zones and probe.strategy_idx not in refused_zones
		return true

	## The router's submit: the policy first, then the step cleanup, then a
	## staging intent is staged in BoardAsks when it takes it (`owns`).
	func submit(intent: BoardIntent, before_run: Callable = Callable()) -> bool:
		if not allows(intent):
			return false
		if before_run.is_valid():
			before_run.call()
		submitted.append(intent)
		if not intent.is_commit() and asks.owns(intent):
			asks.stage(intent)
		return true

	func playable_hand(_seat: int, action: int) -> Array[int]:
		var indices: Array[int] = []
		indices.assign(playable.get(action, []))
		return indices

	func battle_zones(_seat: int, _card_id: String) -> Array[int]:
		return zones_for_card.duplicate()

	func free_strategy_zones(_seat: int) -> Array[int]:
		return free_strategy.duplicate()

	func holds_card(seat: int, card_id: String) -> bool:
		return seat == 0 and card_id in hand_ids

	func hand_card_ids(seat: int, hand_indices: Array[int]) -> Array[String]:
		var ids: Array[String] = []
		for i in hand_indices:
			if seat == 0 and i < hand_ids.size():
				ids.append(hand_ids[i])
		return ids

	func hand_fan_indices(seat: int, card_ids: Array[String]) -> Array[int]:
		var fan: Array[int] = []
		for card_id in card_ids:
			if seat == 0 and card_id in fan_ids:
				fan.append(fan_ids.find(card_id))
		return fan

	func light_hand_cards(seat: int, cards: Array[int]) -> void:
		lit_hand[seat] = cards.duplicate()

	func unlight_hand(seat: int) -> void:
		lit_hand.erase(seat)

	func light_zone_slots(seat: int, zones: Array[int]) -> void:
		lit_zones[seat] = zones.duplicate()

	func light_strategy_slots(seat: int, slots: Array[int]) -> void:
		lit_slots[seat] = slots.duplicate()

	func show_prompt_row(text: String) -> void:
		prompt_text = text

	func translate(text: String) -> String:
		return text

	func disable_actions() -> void:
		actions_disabled += 1

	func restore_actions() -> void:
		actions_restored += 1

	func show_cancel_button(enabled: bool) -> void:
		cancel_enabled = enabled

	func show_confirm_button(enabled: bool) -> void:
		confirm_enabled = enabled

	func highlight_hand_card(_seat: int, card_id: String) -> void:
		highlighted = card_id

	func clear_card_highlight() -> void:
		highlighted = ""

	func collapse_hand_for_placement(seat: int) -> void:
		collapsed.append(seat)

	func restore_hands() -> void:
		hands_restored += 1

	func show_previews(_source_id: String, _placed_id: String) -> void:
		pass

	func clear_previews() -> void:
		pass

	func using_gamepad() -> bool:
		return false


var _ctx: FakeContext
var _asks: BoardAsks
var _views: Array[AskView] = []


func before_test() -> void:
	_ctx = FakeContext.new()
	_ctx.playable = {
		CardEnums.ActionType.PLAY_BATTLE: [0, 1],
		CardEnums.ActionType.PLAY_STRATEGY: [2],
		CardEnums.ActionType.GAIN_RAGE: [3],
	}
	_asks = auto_free(BoardAsks.new())
	_asks.ctx = _ctx
	_views.clear()
	_asks.view_changed.connect(func(view: AskView) -> void: _views.append(view))
	add_child(_asks)


## An action button pressed: its BEGIN_ACTION, through the router.
func _begin(action: CardEnums.ActionType) -> void:
	_ctx.submit(BoardIntent.begin_action(0, action, &"action_button"))


func _press_card(card_id: String) -> bool:
	return _asks.press(BoardGesture.hand_card(0, card_id, &"hand_card"))


func _kinds() -> Array:
	return _views.map(func(view: AskView) -> String: return String(view.kind))


func _submitted_kinds() -> Array:
	return _ctx.submitted.map(func(intent: BoardIntent) -> String: return BoardIntent.Kind.keys()[intent.kind])


# --- The card pick ---

func test_a_begin_action_opens_the_card_pick_with_the_playable_cards() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)

	assert_bool(_asks.is_open(CardPickStage.KIND)).is_true()
	var view := _asks.view
	assert_bool(view.play_stage).is_true()
	assert_int(view.chooser).is_equal(0)
	assert_int(view.hand_pid).is_equal(0)
	assert_array(view.offered).contains_exactly_in_any_order([3, 2]) # c0, c1 in fan order
	assert_array(_ctx.lit_hand[0]).is_equal(view.offered)
	assert_str(_ctx.prompt_text).is_equal("STR_GB_SELECT_BATTLE_TO_PLAY")
	assert_bool(_ctx.cancel_enabled).is_true()
	assert_int(_ctx.actions_disabled).is_equal(1)
	assert_bool(view.can_skip or view.mandatory).is_false()


func test_a_begin_action_with_nothing_playable_opens_nothing() -> void:
	_begin(CardEnums.ActionType.INVADE)

	assert_bool(_asks.is_open()).is_false()
	assert_array(_views).is_empty()


func test_the_policy_narrows_the_cards_offered_and_cancel() -> void:
	_ctx.refused_cards = ["c1"] as Array[String]
	_ctx.refused_kinds = [BoardIntent.Kind.CANCEL] as Array[int]

	_begin(CardEnums.ActionType.PLAY_BATTLE)

	assert_array(_asks.view.offered).is_equal([3]) # c0
	assert_bool(_ctx.cancel_enabled).is_false()


func test_a_card_the_rules_do_not_offer_is_not_the_card_picks() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)

	assert_object(_asks.intent_for(BoardGesture.hand_card(0, "c3", &"hand_card"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.hand_card(1, "c0", &"hand_card"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.zone(0, 1, &"zone_slot"))).is_null()


func test_picking_a_battle_card_hands_on_to_its_zone_slot_pick() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	_views.clear()

	assert_bool(_press_card("c1")).is_true()

	assert_array(_submitted_kinds()).is_equal(["BEGIN_ACTION", "PICK_HAND_CARD"])
	assert_int(_ctx.submitted[1].action).is_equal(CardEnums.ActionType.PLAY_BATTLE)
	assert_bool(_asks.is_open(ZoneSlotStage.KIND)).is_true()
	# Straight on: the cursor hears the zone pick, with no `none` between.
	assert_array(_kinds()).is_equal(["card_to_zone"])
	assert_str(_ctx.highlighted).is_equal("c1")
	assert_bool(_ctx.lit_hand.has(0)).is_false()
	assert_array(_ctx.collapsed).is_equal([0])


func test_picking_a_rage_card_plays_it_and_closes() -> void:
	_begin(CardEnums.ActionType.GAIN_RAGE)

	_press_card("c3")

	assert_array(_submitted_kinds()).is_equal(["BEGIN_ACTION", "PICK_HAND_CARD", "PLAY"])
	var play: BoardIntent = _ctx.submitted[2]
	assert_int(play.action).is_equal(CardEnums.ActionType.GAIN_RAGE)
	assert_str(play.card_id).is_equal("c3")
	assert_str(String(play.source)).is_equal("hand_card")
	assert_bool(_asks.is_open()).is_false()
	assert_int(_ctx.actions_restored).is_equal(0)


func test_a_refused_play_from_the_card_pick_keeps_it_open_with_nothing_picked() -> void:
	_begin(CardEnums.ActionType.GAIN_RAGE)
	_ctx.refused_kinds = [BoardIntent.Kind.PLAY] as Array[int]

	_press_card("c3")

	assert_bool(_asks.is_open(CardPickStage.KIND)).is_true()
	assert_str(_ctx.highlighted).is_empty()


func test_a_picked_card_no_longer_in_the_hand_closes_the_pick() -> void:
	_begin(CardEnums.ActionType.GAIN_RAGE)
	_ctx.hand_ids = ["c0", "c1", "c2"] as Array[String]

	_asks.stage(BoardIntent.pick_hand_card(0, "c3", CardEnums.ActionType.GAIN_RAGE, &"", &"hand_card"))

	assert_bool(_asks.is_open()).is_false()
	assert_array(_submitted_kinds()).is_equal(["BEGIN_ACTION"])


# --- Cancel ---

func test_cancel_backs_out_of_a_play_stage_and_brings_the_actions_back() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	_press_card("c0")
	_views.clear()

	_ctx.submit(BoardIntent.cancel(0, &"cancel_button"))

	assert_bool(_asks.is_open()).is_false()
	assert_array(_kinds()).is_equal(["none"])
	assert_int(_ctx.actions_restored).is_equal(1)
	assert_str(_ctx.highlighted).is_empty()
	assert_int(_ctx.hands_restored).is_equal(1)
	assert_array(_ctx.lit_zones[0]).is_empty()
	assert_bool(_ctx.cancel_enabled).is_false()


func test_esc_and_b_cancel_a_play_stage_through_the_policy() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)

	assert_bool(_asks.cancel_key()).is_true()

	assert_object(_ctx.submitted[-1]).is_not_null()
	assert_str(String(_ctx.submitted[-1].source)).is_equal("cancel_key")
	assert_bool(_asks.is_open()).is_false()


func test_a_refused_cancel_key_keeps_the_stage_open() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	_ctx.refused_kinds = [BoardIntent.Kind.CANCEL] as Array[int]

	assert_bool(_asks.cancel_key()).is_true()

	assert_bool(_asks.is_open(CardPickStage.KIND)).is_true()
	assert_int(_ctx.actions_restored).is_equal(0)


func test_no_ask_open_takes_no_cancel_key() -> void:
	assert_bool(_asks.cancel_key()).is_false()


# --- The zone slot pick ---

func test_the_zone_slot_pick_offers_the_rules_zones_the_policy_allows() -> void:
	_ctx.refused_zones = [1] as Array[int]
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	_press_card("c0")

	var view := _asks.view
	assert_int(view.board_pid).is_equal(0)
	assert_array(view.offered).is_equal([0, 2])
	assert_array(_ctx.lit_zones[0]).is_equal([0, 2])
	assert_bool(view.takes_zone_slots and view.takes_strategy_slots).is_true()
	assert_str(_ctx.prompt_text).is_equal("STR_GB_SELECT_ZONE")


func test_a_press_on_a_zone_plays_the_card_there_and_closes() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	_press_card("c0")

	assert_bool(_asks.press(BoardGesture.zone(0, 2, &"zone_click"))).is_true()

	var play: BoardIntent = _ctx.submitted[-1]
	assert_int(play.kind).is_equal(BoardIntent.Kind.PLAY)
	assert_int(play.zone).is_equal(2)
	assert_str(play.card_id).is_equal("c0")
	assert_str(String(play.source)).is_equal("zone_click")
	assert_bool(_asks.is_open()).is_false()
	assert_str(_ctx.highlighted).is_empty()
	assert_int(_ctx.hands_restored).is_equal(1)
	assert_int(_ctx.actions_restored).is_equal(0)


func test_a_refused_zone_play_keeps_the_zone_pick_open() -> void:
	_ctx.refused_zones = [1] as Array[int]
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	_press_card("c0")

	assert_bool(_asks.press(BoardGesture.zone(0, 1, &"zone_click"))).is_true()

	assert_bool(_asks.is_open(ZoneSlotStage.KIND)).is_true()
	assert_str(_ctx.highlighted).is_equal("c0")


func test_other_zones_and_boards_are_not_the_zone_picks() -> void:
	_asks.open(ZoneSlotStage.new(0, "c0", [4]))

	assert_object(_asks.intent_for(BoardGesture.zone(1, 4, &"pad"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.zone(0, 3, &"pad"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.strategy(0, 0, &"pad"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.zone(0, 4, &"pad"))).is_not_null()


# --- The strategy slot pick ---

func test_a_strategy_card_with_two_free_slots_hands_on_to_its_slot_pick() -> void:
	_begin(CardEnums.ActionType.PLAY_STRATEGY)
	_press_card("c2")

	assert_bool(_asks.is_open(StrategySlotStage.KIND)).is_true()
	assert_array(_asks.view.offered).is_equal([0, 1])
	assert_array(_ctx.lit_slots[0]).is_equal([0, 1])


func test_a_slot_press_picks_it_then_plays_the_card_there() -> void:
	_begin(CardEnums.ActionType.PLAY_STRATEGY)
	_press_card("c2")

	assert_bool(_asks.press(BoardGesture.strategy(0, 1, &"strategy_slot"))).is_true()

	assert_array(_submitted_kinds()).is_equal(["BEGIN_ACTION", "PICK_HAND_CARD", "PICK_STRATEGY", "PLAY"])
	assert_str(String(_ctx.submitted[2].prompt)).is_equal("play_strategy")
	assert_int(_ctx.submitted[3].strategy_idx).is_equal(1)
	assert_bool(_asks.is_open()).is_false()
	assert_array(_ctx.lit_slots[0]).is_empty()


func test_a_strategy_card_with_one_free_slot_plays_there_at_once() -> void:
	_ctx.free_strategy = [2] as Array[int]
	_begin(CardEnums.ActionType.PLAY_STRATEGY)

	_press_card("c2")

	var play: BoardIntent = _ctx.submitted[-1]
	assert_int(play.kind).is_equal(BoardIntent.Kind.PLAY)
	assert_int(play.strategy_idx).is_equal(2)
	assert_bool(_asks.is_open()).is_false()


func test_a_card_whose_one_slot_play_is_refused_is_not_offered() -> void:
	_ctx.free_strategy = [2] as Array[int]
	_ctx.refused_zones = [2] as Array[int]

	_begin(CardEnums.ActionType.PLAY_STRATEGY)

	assert_array(_asks.view.offered).is_empty()
	assert_bool(CardPickStage.offers_pick(_ctx, 0, "c2", CardEnums.ActionType.PLAY_STRATEGY)).is_false()


# --- The End Main confirmation ---

func test_a_begin_end_main_opens_the_confirmation_and_confirm_ends_main() -> void:
	_ctx.submit(BoardIntent.begin_end_main(0, &"end_main_button"))

	assert_bool(_asks.is_open(EndMainConfirmStage.KIND)).is_true()
	assert_str(_ctx.prompt_text).is_equal("STR_GB_END_MAIN_QUESTION")
	assert_bool(_ctx.confirm_enabled and _ctx.cancel_enabled).is_true()

	assert_bool(_asks.confirm(&"confirm_button")).is_true()

	assert_int(_ctx.submitted[-1].kind).is_equal(BoardIntent.Kind.END_MAIN)
	assert_str(String(_ctx.submitted[-1].source)).is_equal("confirm_button")
	assert_bool(_asks.is_open()).is_false()
	assert_bool(_ctx.confirm_enabled).is_false()


func test_the_policy_narrows_the_confirmations_buttons() -> void:
	_ctx.refused_kinds = [BoardIntent.Kind.END_MAIN] as Array[int]

	_ctx.submit(BoardIntent.begin_end_main(0, &"end_main_button"))

	assert_bool(_ctx.confirm_enabled).is_false()
	assert_bool(_ctx.cancel_enabled).is_true()
	assert_bool(_asks.skip(&"skip")).is_false()


# --- Stages among asks ---

func test_a_prompt_opens_over_a_play_stage_quietly() -> void:
	_begin(CardEnums.ActionType.PLAY_BATTLE)

	_asks.open(StrategyTargetAsk.new(0, 1, [0], "Pick"))

	assert_bool(_asks.is_open(StrategyTargetAsk.KIND)).is_true()
	assert_bool(_ctx.lit_hand.has(0)).is_false()
	assert_int(_ctx.actions_restored).is_equal(0)


func test_close_stage_closes_only_a_play_stage() -> void:
	_asks.open(StrategyTargetAsk.new(0, 1, [0], "Pick"))
	_asks.close_stage()
	assert_bool(_asks.is_open(StrategyTargetAsk.KIND)).is_true()

	_asks.close()
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	_asks.close_stage()
	assert_bool(_asks.is_open()).is_false()
	assert_int(_ctx.actions_restored).is_equal(0)


func test_an_open_prompt_does_not_take_a_play_stages_intents() -> void:
	_asks.open(StrategyTargetAsk.new(0, 1, [0], "Pick"))

	assert_bool(_asks.owns(BoardIntent.cancel(0, &"cancel_button"))).is_false()
	assert_bool(_asks.owns(BoardIntent.begin_action(0, CardEnums.ActionType.PLAY_BATTLE, &"pad"))).is_false()
	assert_bool(_asks.owns(BoardIntent.pick_strategy(0, 1, 0, StrategyTargetAsk.KIND, &"strategy_slot"))).is_true()


func test_a_drag_pickup_is_never_the_asks() -> void:
	var pickup := BoardIntent.pick_hand_card(0, "c0", -1, &"", &"drag")
	assert_bool(_asks.owns(pickup)).is_false()
	_begin(CardEnums.ActionType.PLAY_BATTLE)
	assert_bool(_asks.owns(pickup)).is_false()

extends GdUnitTestSuite

## BoardAsks, the board's one open ask (hunterdurbin/godzilla-sim-issue-tracker#259),
## driven through its interface on a fake AskContext, with the All Together
## choose-opponent prompt (OpponentChoiceAsk) as the ask: what its view
## offers, which gestures answer it, the card a TARGET_BOARD answer hands on
## to the zone prompt that follows, and the one-open-ask rule.


const PlayerBoardScript := preload("res://scenes/board/player_board.gd")


## Board seats 1-3 as rects on one line; zone z of a board at x = 10 + 45 z
## along its top. Records what the ask drew and submitted.
class FakeContext:
	extends AskContext

	const RECTS := {
		1: Rect2(10, 0, 400, 200),
		2: Rect2(420, 0, 400, 200),
		3: Rect2(830, 0, 400, 200),
	}

	var refused: Array[int] = [] # seats / slots / zones whose answer the policy refuses
	var refuse_skip := false # the policy refuses a zone prompt's skip
	var refuse_answer := false # the policy refuses a zones prompt's answer
	var refuse_submit := false
	var submitted: Array[BoardIntent] = []
	var rings: Dictionary = {} # seat -> PlayerBoardScript.ChoiceRing
	var lit: Dictionary = {} # seat -> zones
	var picked: Dictionary = {} # seat -> zones shown picked
	var prompt_text := ""
	var previews: Array = [] # [source_id, placed_id] while shown
	var lit_slots: Dictionary = {} # seat -> strategy slots
	var step_buttons := true
	var skip_button := [false, false] # [shown, enabled]
	var confirm_enabled := false # Confirm (not Skip) pressable
	var pointer := Vector2(-1, -1)
	var on_submitted: Callable = Callable() # runs as an intent is executed
	## Seat 0's hand: the engine's order, and the fan's (drawn right to left).
	var hand_ids: Array[String] = ["c0", "c1", "c2", "c3"]
	var fan_ids: Array[String] = ["c3", "c2", "c1", "c0"]
	var refused_cards: Array[String] = [] # cards whose pick the policy refuses
	var lit_hand: Dictionary = {} # seat -> fan indices selectable
	var revealed_hands: Array[int] = [] # seats whose hand was turned face up
	var hand_visibility_restored := 0
	var hand_picked: Dictionary = {} # seat -> card ids shown picked
	## The choice panel while shown: options, prompt, card ids, source refs.
	var choice_panel: Dictionary = {}
	var choice_panels_shown := 0
	var choice_enabled: Array[int] = [] # option indices pressable

	func _init() -> void:
		super(null)

	func allows(probe: BoardIntent) -> bool:
		if probe.prompt == &"strategy_target":
			return probe.strategy_idx not in refused
		if probe.prompt == &"zone_target":
			return not refuse_skip if probe.zone < 0 else probe.zone not in refused
		if probe.prompt == &"zones_target":
			return not refuse_answer if probe.is_commit() else probe.zone not in refused
		if probe.prompt == &"hand_card_selection":
			return not refuse_skip if probe.card_id.is_empty() else probe.card_id not in refused_cards
		if probe.prompt == &"hand_discard":
			return not refuse_answer if probe.is_commit() else probe.card_id not in refused_cards
		return int(probe.value) not in refused

	## The router's submit: the policy first, then the step cleanup, then a
	## staging intent is staged in the ask it belongs to (`owns`).
	func submit(intent: BoardIntent, before_run: Callable = Callable()) -> bool:
		if refuse_submit or not allows(intent):
			return false
		if before_run.is_valid():
			before_run.call()
		submitted.append(intent)
		if on_submitted.is_valid():
			on_submitted.call(intent)
		if not intent.is_commit() and asks.owns(intent):
			asks.stage(intent)
		return true

	func seats() -> Array[int]:
		return [0, 1, 2, 3]

	func gesture_at(point: Vector2, source: StringName) -> BoardGesture:
		for seat: int in RECTS:
			var rect: Rect2 = RECTS[seat]
			if rect.has_point(point):
				for zone in range(8):
					if zone_rect(seat, zone).has_point(point):
						return BoardGesture.zone(seat, zone, source)
				return BoardGesture.board(seat, source)
		return null

	func zone_rect(seat: int, zone: int) -> Rect2:
		var rect: Rect2 = RECTS[seat]
		return Rect2(rect.position + Vector2(10 + 45 * zone, 10), Vector2(40, 40))

	func set_ring(seat: int, ring: int) -> void:
		rings[seat] = ring

	func light_zones(seat: int, zones: Array[int]) -> void:
		lit[seat] = zones.duplicate()

	func show_picked(seat: int, zone: int, on: bool) -> void:
		var zones: Array = picked.get(seat, [])
		if on and zone not in zones:
			zones.append(zone)
		elif not on:
			zones.erase(zone)
		picked[seat] = zones

	func show_prompt_row(text: String) -> void:
		prompt_text = text

	func show_previews(source_id: String, placed_id: String) -> void:
		previews = [source_id, placed_id]

	func clear_previews() -> void:
		previews = []

	func light_zone_slots(seat: int, zones: Array[int]) -> void:
		lit[seat] = zones.duplicate()

	func light_strategy_slots(seat: int, slots: Array[int]) -> void:
		lit_slots[seat] = slots.duplicate()

	func translate(text: String) -> String:
		return text

	func disable_actions() -> void:
		pass

	func show_step_buttons(on: bool) -> void:
		step_buttons = on

	func show_skip_button(shown: bool, enabled: bool) -> void:
		skip_button = [shown, enabled]
		confirm_enabled = false

	func show_confirm_button(enabled: bool) -> void:
		skip_button = [false, false]
		confirm_enabled = enabled

	func pointer_position() -> Vector2:
		return pointer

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

	func hand_fan_ids(seat: int) -> Array[String]:
		return fan_ids.duplicate() if seat == 0 else ([] as Array[String])

	func show_hand_picked(seat: int, card_id: String, on: bool) -> void:
		var ids: Array = hand_picked.get(seat, [])
		if on and card_id not in ids:
			ids.append(card_id)
		elif not on:
			ids.erase(card_id)
		hand_picked[seat] = ids

	func light_hand_cards(seat: int, cards: Array[int]) -> void:
		lit_hand[seat] = cards.duplicate()

	func unlight_hand(seat: int) -> void:
		lit_hand.erase(seat)

	func reveal_hand(seat: int) -> void:
		revealed_hands.append(seat)

	func restore_hand_visibility() -> void:
		hand_visibility_restored += 1

	func using_gamepad() -> bool:
		return false

	func show_choice_panel(options: Array[String], prompt: String, card_ids: Array[String],
			source_refs: Array) -> void:
		choice_panels_shown += 1
		choice_panel = {"options": options.duplicate(), "prompt": prompt,
				"card_ids": card_ids.duplicate(), "source_refs": source_refs.duplicate()}

	func offer_choice_options(offered: Array[int]) -> void:
		choice_enabled = offered.duplicate()

	func hide_choice_panel() -> void:
		choice_panel = {}
		choice_enabled = []


var _ctx: FakeContext
var _asks: BoardAsks
var _views: Array[AskView] = []


func before_test() -> void:
	_ctx = FakeContext.new()
	_asks = auto_free(BoardAsks.new())
	_asks.ctx = _ctx
	_views.clear()
	_asks.view_changed.connect(func(view: AskView) -> void: _views.append(view))
	add_child(_asks)


func _choose_player(choices: Array[int]) -> void:
	_asks.open(OpponentChoiceAsk.new(0, choices, "Choose", PlayerInput.OpponentChoice.PLAYER))


## A GvKG-style pick: seat -> lit zones, seat 1's Zone 6 already picked,
## three to pick.
func _open_target_pick(choices: Array[int], zones: Dictionary) -> void:
	var pick := TargetBoardPick.new()
	pick.zones.assign(zones)
	pick.picked = [Vector2i(1, 5)] as Array[Vector2i]
	pick.count = 3
	_asks.open(OpponentChoiceAsk.new(0, choices, "Destroy", PlayerInput.OpponentChoice.TARGET_BOARD, pick))


## The gesture a press at the centre of `seat`'s zone `zone` makes, as the
## router passes it on.
func _press_zone(seat: int, zone: int) -> bool:
	var gesture := _ctx.gesture_at(_ctx.zone_rect(seat, zone).get_center(), &"board_click")
	return _press(gesture)


## A press on `gesture`'s element, as BoardInputRouter.ask_gesture passes it on.
func _press(gesture: BoardGesture) -> bool:
	return _asks.press(gesture)


func test_no_ask_is_open_at_first() -> void:
	assert_bool(_asks.is_open()).is_false()
	assert_str(_asks.view.kind).is_equal("none")
	assert_bool(_asks.view.holds_hand).is_false()
	assert_object(_asks.intent_for(BoardGesture.board(1, &"pad"))).is_null()


func test_an_opened_choose_opponent_prompt_offers_the_engines_choices() -> void:
	_choose_player([1, 2] as Array[int])

	assert_bool(_asks.is_open(&"opponent_choice")).is_true()
	assert_bool(_asks.is_open(&"zone_target")).is_false()
	var view := _asks.view
	assert_str(view.kind).is_equal("opponent_choice")
	assert_int(view.chooser).is_equal(0)
	assert_array(view.offered).is_equal([1, 2])
	assert_bool(view.mandatory).is_true()
	assert_bool(view.can_skip).is_false()
	assert_object(_views.back()).is_same(view)
	assert_int(_ctx.rings[1]).is_equal(PlayerBoardScript.ChoiceRing.CANDIDATE)
	assert_bool(_ctx.rings.has(3)).is_false()
	assert_bool(_ctx.step_buttons).is_false()


func test_the_policy_narrows_the_candidates_offered() -> void:
	_ctx.refused = [2] as Array[int]
	_choose_player([1, 2, 3] as Array[int])
	assert_array(_asks.view.offered).is_equal([1, 3])
	assert_int(_ctx.rings[2]).is_equal(PlayerBoardScript.ChoiceRing.NONE)
	# A press on the unoffered board is not the ask's.
	assert_object(_asks.intent_for(BoardGesture.board(2, &"pad"))).is_null()
	# The policy changes its answer: a refresh re-derives the offer.
	_ctx.refused.clear()
	_asks.refresh()
	assert_array(_asks.view.offered).is_equal([1, 2, 3])


func test_a_press_on_a_candidates_board_answers_with_that_seat() -> void:
	_choose_player([1, 2] as Array[int])
	assert_bool(_press(BoardGesture.board(2, &"pad"))).is_true()

	assert_int(_ctx.submitted.size()).is_equal(1)
	if _ctx.submitted.is_empty():
		return
	var answer: BoardIntent = _ctx.submitted[0]
	assert_int(answer.kind).is_equal(BoardIntent.Kind.ANSWER)
	assert_str(answer.prompt).is_equal("opponent_choice")
	assert_int(answer.seat).is_equal(0)
	assert_int(int(answer.value)).is_equal(2)
	assert_str(answer.source).is_equal("pad")
	# Closed: the view says so, and the Cancel / Confirm row is back.
	assert_bool(_asks.is_open()).is_false()
	assert_str(_views.back().kind).is_equal("none")
	assert_bool(_ctx.step_buttons).is_true()
	assert_str(_ctx.prompt_text).is_empty()
	assert_int(_ctx.rings[2]).is_equal(PlayerBoardScript.ChoiceRing.NONE)


func test_a_press_on_a_lit_card_answers_its_board_and_hands_the_card_on() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	assert_array(_ctx.lit[2]).is_equal([1, 4])
	assert_array(_asks.view.lit[2]).is_equal([1, 4])

	assert_bool(_press_zone(2, 4)).is_true()

	assert_int(_ctx.submitted.size()).is_equal(1)
	if _ctx.submitted.is_empty():
		return
	assert_int(int(_ctx.submitted[0].value)).is_equal(2)
	assert_int(_ctx.submitted[0].zone).is_equal(4)
	# The zone prompt that follows on that board takes the card.
	assert_int(OpponentChoiceAsk.pre_pick_zone(_asks.take_handed(), 2, [1, 4] as Array[int])).is_equal(4)


func test_a_press_elsewhere_on_a_candidates_board_answers_the_board_alone() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	# Zone 7 of seat 3's board is not lit: the board is answered, no card.
	assert_bool(_press_zone(3, 6)).is_true()
	assert_int(_ctx.submitted.size()).is_equal(1)
	if _ctx.submitted.is_empty():
		return
	assert_int(int(_ctx.submitted[0].value)).is_equal(3)
	assert_int(_ctx.submitted[0].zone).is_equal(-1)
	assert_object(_asks.take_handed()).is_null()


func test_the_handed_card_answers_only_its_own_board_and_zone_once() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_press_zone(2, 4)
	# Another board: not this card's — and used up.
	assert_int(OpponentChoiceAsk.pre_pick_zone(_asks.take_handed(), 1, [4] as Array[int])).is_equal(-1)
	assert_object(_asks.take_handed()).is_null()

	# A zone the prompt does not take: not this card's.
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_press_zone(2, 4)
	assert_int(OpponentChoiceAsk.pre_pick_zone(_asks.take_handed(), 2, [1] as Array[int])).is_equal(-1)


func test_closing_every_ask_forgets_the_handed_card() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_press_zone(1, 2)
	_asks.close() # a rematch reset
	assert_object(_asks.take_handed()).is_null()


func test_close_clears_the_open_ask_and_announces_none() -> void:
	_open_hand_discard()
	_press(BoardGesture.hand_card(0, "c1", &"hand_card"))
	var drawn := _views.size()

	_asks.close()

	assert_bool(_asks.is_open()).is_false()
	assert_str(_asks.view.kind).is_equal("none")
	assert_int(_views.size()).is_equal(drawn + 1)
	assert_str(_views.back().kind).is_equal("none")
	assert_array(_ctx.hand_picked[0]).is_empty()
	assert_bool(_ctx.lit_hand.has(0)).is_false()
	assert_int(_ctx.hand_visibility_restored).is_equal(1)
	assert_str(_ctx.prompt_text).is_empty()
	assert_array(_ctx.previews).is_empty()


func test_close_with_no_ask_open_announces_nothing() -> void:
	_asks.close()
	assert_bool(_asks.is_open()).is_false()
	assert_array(_views).is_empty()


func test_a_refused_answer_keeps_the_ask_open_and_hands_nothing_on() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_ctx.refuse_submit = true
	assert_bool(_press_zone(2, 1)).is_true()
	assert_bool(_asks.is_open(&"opponent_choice")).is_true()
	assert_object(_asks.take_handed()).is_null()


func test_only_the_boards_the_engine_offers_are_candidates() -> void:
	# The pick still holds seat 3's card, but the engine no longer offers its
	# board (e.g. one card per opponent): not lit, not ringed, not pressable.
	_open_target_pick([1, 2] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	assert_array(_asks.view.lit.keys()).contains_exactly_in_any_order([1, 2])
	assert_bool(_ctx.lit.has(3)).is_false()
	assert_bool(_ctx.rings.has(3)).is_false()
	assert_bool(_press_zone(3, 0)).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_the_picked_cards_show_and_the_hint_counts_them() -> void:
	_open_target_pick([1, 2] as Array[int], {1: [2], 2: [1, 4]})
	assert_array(_ctx.picked[1]).is_equal([5])
	assert_str(_ctx.prompt_text).contains(tr("STR_GB_PICKED_PROGRESS_FMT") % [1, 3])
	_asks.open(null)
	assert_array(_ctx.picked[1]).is_empty()


func test_the_board_under_the_cursor_is_ringed_bold() -> void:
	_choose_player([1, 2] as Array[int])
	_asks.point(BoardGesture.zone(2, 3, &"pad"))
	assert_int(_ctx.rings[2]).is_equal(PlayerBoardScript.ChoiceRing.FOCUSED)
	assert_int(_ctx.rings[1]).is_equal(PlayerBoardScript.ChoiceRing.CANDIDATE)
	_asks.point(null) # off every board
	assert_int(_ctx.rings[2]).is_equal(PlayerBoardScript.ChoiceRing.CANDIDATE)


func test_the_board_under_the_pointer_at_open_is_ringed_bold() -> void:
	_ctx.pointer = Vector2(500, 150) # seat 2's board
	_choose_player([1, 2] as Array[int])
	assert_int(_ctx.rings[2]).is_equal(PlayerBoardScript.ChoiceRing.FOCUSED)


func test_cursor_lands_on_the_first_lit_zone_of_a_target_pick() -> void:
	var zones: Dictionary[int, Array] = {}
	zones.assign({2: [4, 1], 3: [0]})
	assert_that(OpponentChoiceAsk.landing([2, 3] as Array[int], zones)).is_equal(Vector2i(2, 1))
	assert_that(OpponentChoiceAsk.landing([3, 2] as Array[int], zones)).is_equal(Vector2i(3, 0))


func test_cursor_lands_mid_board_on_the_first_candidate_without_lit_zones() -> void:
	# A player pick (SINGLE opponent, counter tie): no zones are lit; Zone 3,
	# the middle of the board's line by the screen's top edge.
	var none: Dictionary[int, Array] = {}
	assert_that(OpponentChoiceAsk.landing([2, 3] as Array[int], none)).is_equal(Vector2i(2, 2))
	assert_that(OpponentChoiceAsk.landing([] as Array[int], none)).is_equal(Vector2i(-1, -1))


# --- Strategy target ---------------------------------------------------------

func _open_strategy_target(valid: Array[int]) -> void:
	_asks.open(StrategyTargetAsk.new(0, 1, valid, "Return a strategy card", "EBP01-001"))


func _submitted_lines() -> Array[String]:
	var lines: Array[String] = []
	for intent in _ctx.submitted:
		lines.append("%s board=%d strategy=%d prompt=%s source=%s" % [
				BoardIntent.Kind.keys()[intent.kind], intent.board_pid, intent.strategy_idx,
				intent.prompt, intent.source])
	return lines


func test_a_strategy_target_offers_the_valid_slots_on_the_target_board() -> void:
	_open_strategy_target([0, 2] as Array[int])

	var view := _asks.view
	assert_str(view.kind).is_equal("strategy_target")
	assert_int(view.chooser).is_equal(0)
	assert_int(view.board_pid).is_equal(1)
	assert_array(view.offered).is_equal([0, 2])
	assert_bool(view.mandatory).is_false()
	assert_array(_ctx.lit_slots[1]).is_equal([0, 2])
	assert_str(_ctx.prompt_text).is_equal("Return a strategy card")
	assert_array(_ctx.previews).is_equal(["EBP01-001", ""])


func test_the_policy_narrows_the_strategy_slots_offered() -> void:
	_ctx.refused = [2] as Array[int]
	_open_strategy_target([0, 2] as Array[int])
	assert_array(_asks.view.offered).is_equal([0])
	assert_array(_ctx.lit_slots[1]).is_equal([0])


func test_a_click_on_a_valid_slot_picks_it_then_answers_and_closes() -> void:
	_open_strategy_target([0, 2] as Array[int])

	assert_bool(_press(BoardGesture.strategy(1, 2, &"strategy_slot"))).is_true()

	# The golden pair BoardIntentTraceTest pins: the pick, then its answer.
	assert_array(_submitted_lines()).is_equal([
		"PICK_STRATEGY board=1 strategy=2 prompt=strategy_target source=strategy_slot",
		"ANSWER board=1 strategy=2 prompt=strategy_target source=strategy_slot",
	])
	assert_bool(_asks.is_open()).is_false()
	assert_array(_ctx.lit_slots[1]).is_empty()
	assert_array(_ctx.previews).is_empty()
	assert_str(_ctx.prompt_text).is_empty()


func test_the_ask_has_closed_before_its_answer_runs() -> void:
	# The engine may ask the next prompt inside the answer: by then the old
	# ask must be gone, or the next one would open over it.
	_open_strategy_target([0, 2] as Array[int])
	var open_when_answered: Array[bool] = []
	_ctx.on_submitted = func(intent: BoardIntent) -> void:
		if intent.is_commit():
			open_when_answered.append(_asks.is_open())
	_press(BoardGesture.strategy(1, 0, &"strategy_slot"))
	assert_array(open_when_answered).is_equal([false])


func test_slots_the_rules_do_not_offer_and_other_boards_are_not_the_asks() -> void:
	_open_strategy_target([0, 2] as Array[int])
	assert_bool(_press(BoardGesture.strategy(1, 1, &"strategy_slot"))).is_false()
	assert_bool(_press(BoardGesture.strategy(0, 0, &"strategy_slot"))).is_false()
	assert_bool(_press(BoardGesture.zone(1, 0, &"zone_slot"))).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_a_refused_strategy_answer_keeps_the_ask_open() -> void:
	_open_strategy_target([0, 2] as Array[int])
	_ctx.refused = [2] as Array[int] # after the offer: the pad's A on an unlit slot
	assert_bool(_press(BoardGesture.strategy(1, 2, &"strategy_slot"))).is_true()
	assert_bool(_asks.is_open(&"strategy_target")).is_true()
	assert_array(_ctx.submitted).is_empty()


# --- Zone target -------------------------------------------------------------

func _open_zone_target(valid: Array[int], allow_skip: bool = false) -> void:
	_asks.open(ZoneTargetAsk.new(0, 1, valid, "Destroy a card", allow_skip, "EBP02-010", "EBP01-001"))


func _zone_lines() -> Array[String]:
	var lines: Array[String] = []
	for intent in _ctx.submitted:
		lines.append("%s board=%d zone=%d prompt=%s source=%s" % [
				BoardIntent.Kind.keys()[intent.kind], intent.board_pid, intent.zone,
				intent.prompt, intent.source])
	return lines


func test_a_zone_target_offers_the_valid_zones_on_the_target_board() -> void:
	_open_zone_target([0, 2] as Array[int])

	var view := _asks.view
	assert_str(view.kind).is_equal("zone_target")
	assert_int(view.chooser).is_equal(0)
	assert_int(view.board_pid).is_equal(1)
	assert_array(view.offered).is_equal([0, 2])
	assert_bool(view.can_skip).is_false()
	assert_bool(view.mandatory).is_false()
	assert_array(_ctx.lit[1]).is_equal([0, 2])
	assert_str(_ctx.prompt_text).is_equal("Destroy a card")
	assert_array(_ctx.previews).is_equal(["EBP01-001", "EBP02-010"])
	assert_array(_ctx.skip_button).is_equal([false, false])


func test_the_policy_narrows_the_zones_offered() -> void:
	_ctx.refused = [2] as Array[int]
	_open_zone_target([0, 2] as Array[int])
	assert_array(_asks.view.offered).is_equal([0])
	assert_array(_ctx.lit[1]).is_equal([0])


func test_a_press_on_a_valid_zone_picks_it_then_answers_and_closes() -> void:
	_open_zone_target([0, 2] as Array[int], true)

	assert_bool(_press(BoardGesture.zone(1, 2, &"zone_slot"))).is_true()

	# The golden pair BoardIntentTraceTest pins: the pick, then its answer.
	assert_array(_zone_lines()).is_equal([
		"PICK_ZONE board=1 zone=2 prompt=zone_target source=zone_slot",
		"ANSWER board=1 zone=2 prompt=zone_target source=zone_slot",
	])
	assert_bool(_asks.is_open()).is_false()
	assert_array(_ctx.lit[1]).is_empty()
	assert_array(_ctx.previews).is_empty()
	assert_str(_ctx.prompt_text).is_empty()
	assert_array(_ctx.skip_button).is_equal([false, false])


func test_zones_the_rules_do_not_offer_and_other_boards_are_not_the_asks() -> void:
	_open_zone_target([0, 2] as Array[int])
	assert_bool(_press(BoardGesture.zone(1, 1, &"zone_slot"))).is_false()
	assert_bool(_press(BoardGesture.zone(0, 2, &"zone_slot"))).is_false()
	assert_bool(_press(BoardGesture.board(1, &"board_click"))).is_false()
	assert_bool(_press(BoardGesture.strategy(1, 0, &"strategy_slot"))).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_a_refused_zone_answer_keeps_the_ask_open() -> void:
	_open_zone_target([0, 2] as Array[int])
	_ctx.refused = [2] as Array[int] # after the offer: the pad's A on an unlit zone
	assert_bool(_press(BoardGesture.zone(1, 2, &"zone_slot"))).is_true()
	assert_bool(_asks.is_open(&"zone_target")).is_true()
	assert_array(_ctx.submitted).is_empty()


func test_a_skippable_zone_target_shows_skip_and_skips_with_no_zone() -> void:
	_open_zone_target([0, 2] as Array[int], true)
	assert_bool(_asks.view.can_skip).is_true()
	assert_array(_ctx.skip_button).is_equal([true, true])

	assert_bool(_asks.skip(&"skip")).is_true()

	assert_array(_zone_lines()).is_equal(["ANSWER board=1 zone=-1 prompt=zone_target source=skip"])
	assert_int(_ctx.submitted[0].seat).is_equal(0)
	assert_bool(_asks.is_open()).is_false()


func test_skip_is_not_the_asks_when_the_prompt_allows_none() -> void:
	_open_zone_target([0, 2] as Array[int])
	assert_bool(_asks.skip(&"skip")).is_false()
	assert_object(_asks.intent_for(BoardGesture.skip(0, &"skip"))).is_null()
	assert_bool(_asks.is_open(&"zone_target")).is_true()
	assert_array(_ctx.submitted).is_empty()


func test_a_skip_the_policy_refuses_disables_skip_and_keeps_the_ask_open() -> void:
	_ctx.refuse_skip = true
	_open_zone_target([0, 2] as Array[int], true)
	assert_array(_ctx.skip_button).is_equal([true, false])
	# Esc / B still take the key: the refusal is signalled, the ask stays.
	assert_bool(_asks.skip(&"skip")).is_true()
	assert_bool(_asks.is_open(&"zone_target")).is_true()
	assert_array(_ctx.submitted).is_empty()


func test_no_ask_open_takes_no_skip() -> void:
	assert_bool(_asks.skip(&"skip")).is_false()
	_open_strategy_target([0] as Array[int])
	assert_bool(_asks.skip(&"skip")).is_false()


# --- Zones target ------------------------------------------------------------

func _open_zones_target(valid: Array[int], count: int, up_to: bool = false,
		constraints: Dictionary = {}) -> void:
	_asks.open(ZonesTargetAsk.new(0, 1, valid, count, up_to, "Destroy cards", "EBP01-001", constraints))


func _zones_lines() -> Array[String]:
	var lines: Array[String] = []
	for intent in _ctx.submitted:
		lines.append("%s board=%d zone=%d value=%s prompt=%s source=%s" % [
				BoardIntent.Kind.keys()[intent.kind], intent.board_pid, intent.zone,
				str(intent.value), intent.prompt, intent.source])
	return lines


func _status(n: int, most: int) -> String:
	return "Destroy cards\n" + tr("STR_GB_SELECTED_FMT").replace("{N}", str(n)).replace("{MAX}", str(most))


func test_a_zones_target_offers_the_valid_zones_and_must_be_answered() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)

	var view := _asks.view
	assert_str(view.kind).is_equal("zones_target")
	assert_int(view.chooser).is_equal(0)
	assert_int(view.board_pid).is_equal(1)
	assert_array(view.offered).is_equal([0, 2, 3])
	assert_array(view.picked).is_empty()
	assert_bool(view.mandatory).is_true()
	assert_bool(view.can_skip).is_false()
	assert_array(_ctx.lit[1]).is_equal([0, 2, 3])
	assert_str(_ctx.prompt_text).is_equal(_status(0, 2))
	assert_array(_ctx.previews).is_equal(["EBP01-001", ""])
	assert_bool(_ctx.confirm_enabled).is_false()


func test_the_policy_narrows_the_zones_a_zones_target_offers() -> void:
	_ctx.refused = [2] as Array[int]
	_open_zones_target([0, 2, 3] as Array[int], 2)
	assert_array(_asks.view.offered).is_equal([0, 3])
	assert_array(_ctx.lit[1]).is_equal([0, 3])


func test_each_press_toggles_a_pick_and_the_ask_stays_open() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	var opened := _views.size()

	assert_bool(_press(BoardGesture.zone(1, 0, &"zone_slot"))).is_true()
	assert_bool(_press(BoardGesture.zone(1, 3, &"zone_slot"))).is_true()

	assert_array(_zones_lines()).is_equal([
		"TOGGLE_PICK board=1 zone=0 value=<null> prompt=zones_target source=zone_slot",
		"TOGGLE_PICK board=1 zone=3 value=<null> prompt=zones_target source=zone_slot",
	])
	assert_bool(_asks.is_open(&"zones_target")).is_true()
	assert_array(_asks.view.picked).is_equal([0, 3])
	assert_int(_views.size()).is_equal(opened + 2) # redrawn after each toggle
	assert_object(_views.back()).is_same(_asks.view)
	assert_array(_ctx.picked[1]).is_equal([0, 3])
	assert_str(_ctx.prompt_text).is_equal(_status(2, 2))
	assert_bool(_ctx.confirm_enabled).is_true()

	# A second press on a pick unpicks it.
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	assert_array(_asks.view.picked).is_equal([3])
	assert_array(_ctx.picked[1]).is_equal([3])
	assert_bool(_ctx.confirm_enabled).is_false()


func test_a_press_past_the_count_is_ignored() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 1)
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	_press(BoardGesture.zone(1, 2, &"zone_slot"))
	assert_array(_asks.view.picked).is_equal([0])


func test_zones_the_rules_do_not_offer_are_not_the_zones_targets() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	assert_bool(_press(BoardGesture.zone(1, 1, &"zone_slot"))).is_false()
	assert_bool(_press(BoardGesture.zone(0, 0, &"zone_slot"))).is_false()
	assert_bool(_press(BoardGesture.board(1, &"board_click"))).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_confirm_at_the_count_answers_with_the_picks_and_closes() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	_press(BoardGesture.zone(1, 3, &"zone_slot"))
	_ctx.submitted.clear()

	assert_bool(_asks.confirm(&"confirm_button")).is_true()

	# The answer BoardIntentTraceTest pins.
	assert_array(_zones_lines()).is_equal([
		"ANSWER board=1 zone=-1 value=[0, 3] prompt=zones_target source=confirm_button",
	])
	assert_int(_ctx.submitted[0].seat).is_equal(0)
	assert_bool(_asks.is_open()).is_false()
	assert_array(_ctx.lit[1]).is_empty()
	assert_array(_ctx.picked[1]).is_empty()
	assert_array(_ctx.previews).is_empty()
	assert_str(_ctx.prompt_text).is_empty()
	assert_bool(_ctx.confirm_enabled).is_false()


func test_confirm_below_the_count_is_not_the_asks() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	_ctx.submitted.clear()
	assert_bool(_asks.confirm(&"confirm_button")).is_false()
	assert_bool(_asks.is_open(&"zones_target")).is_true()
	assert_array(_ctx.submitted).is_empty()


func test_an_up_to_zones_target_confirms_with_any_number_of_picks() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2, true)
	assert_bool(_ctx.confirm_enabled).is_true()
	assert_bool(_asks.confirm(&"confirm_button")).is_true()
	assert_array(_zones_lines()).is_equal([
		"ANSWER board=1 zone=-1 value=[] prompt=zones_target source=confirm_button",
	])
	assert_bool(_asks.is_open()).is_false()


func test_esc_and_b_are_refused_by_a_zones_target() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2, true)
	assert_bool(_asks.skip(&"skip")).is_false()
	assert_bool(_asks.view.mandatory).is_true()
	assert_bool(_asks.is_open(&"zones_target")).is_true()
	assert_array(_ctx.submitted).is_empty()


func test_a_refused_zones_answer_keeps_the_ask_and_its_picks() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 1)
	_press(BoardGesture.zone(1, 2, &"zone_slot"))
	_ctx.refuse_answer = true
	_asks.refresh()
	assert_bool(_ctx.confirm_enabled).is_false() # the policy refuses the answer
	assert_bool(_asks.confirm(&"confirm_button")).is_true()
	assert_bool(_asks.is_open(&"zones_target")).is_true()
	assert_array(_asks.view.picked).is_equal([2])
	assert_array(_ctx.picked[1]).is_equal([2])


func test_a_rank_budget_caps_the_picks_and_shows_the_total() -> void:
	var constraints := ZoneSelectConstraints.rank_budget({0: 3, 2: 2, 3: 2}, 4)
	_open_zones_target([0, 2, 3] as Array[int], 3, true, constraints)
	_press(BoardGesture.zone(1, 2, &"zone_slot"))
	_press(BoardGesture.zone(1, 0, &"zone_slot")) # 2 + 3 > 4: ignored
	_press(BoardGesture.zone(1, 3, &"zone_slot"))
	assert_array(_asks.view.picked).is_equal([2, 3])
	assert_str(_ctx.prompt_text).is_equal("Destroy cards\n"
			+ tr("STR_GB_RANK_TOTAL_FMT").replace("{N}", "4").replace("{MAX}", "4"))


func test_lowest_first_lights_only_what_is_pickable_and_unpicks_what_depended() -> void:
	var constraints := ZoneSelectConstraints.lowest_first({0: 1, 2: 2, 3: 3})
	_open_zones_target([0, 2, 3] as Array[int], 3, false, constraints)
	assert_array(_ctx.lit[1]).is_equal([0])
	_press(BoardGesture.zone(1, 3, &"zone_slot")) # not the lowest yet: ignored
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	_press(BoardGesture.zone(1, 2, &"zone_slot"))
	assert_array(_asks.view.picked).is_equal([0, 2])
	assert_array(_ctx.lit[1]).is_equal([3])
	# Unpicking the lowest unpicks the pick that depended on it.
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	assert_array(_asks.view.picked).is_empty()
	assert_array(_ctx.picked[1]).is_empty()
	assert_array(_ctx.lit[1]).is_equal([0])


func test_a_zones_target_view_carries_its_count_and_up_to() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	assert_int(_asks.view.count).is_equal(2)
	assert_bool(_asks.view.up_to).is_false()
	_asks.open(ZonesTargetAsk.new(0, 1, [0, 2] as Array[int], 2, true, "Destroy cards"))
	assert_bool(_asks.view.up_to).is_true()


# --- Hand card selection ------------------------------------------------------

## Seat 0 picks from its own hand: the engine offers hand indices 1 and 3
## (cards c1, c3; fan slots 2 and 0).
func _open_hand_card(allow_skip: bool = false) -> void:
	_asks.open(HandCardAsk.new(0, [1, 3] as Array[int], "Choose a card", allow_skip, "EBP01-001"))


func _hand_lines() -> Array[String]:
	var lines: Array[String] = []
	for intent in _ctx.submitted:
		lines.append("%s seat=%d card=%s prompt=%s source=%s" % [
				BoardIntent.Kind.keys()[intent.kind], intent.seat, intent.card_id,
				intent.prompt, intent.source])
	return lines


func test_a_hand_card_prompt_offers_the_valid_cards_of_the_choosers_hand() -> void:
	_open_hand_card()

	var view := _asks.view
	assert_str(view.kind).is_equal(HandCardAsk.KIND)
	assert_int(view.chooser).is_equal(0)
	assert_int(view.hand_pid).is_equal(0)
	assert_int(view.board_pid).is_equal(-1)
	assert_array(view.offered).is_equal([2, 0]) # fan slots, in the engine's order
	assert_bool(view.can_skip).is_false()
	assert_bool(view.mandatory).is_false()
	assert_bool(view.holds_hand).is_false() # a sync may rebuild the hand under it, as before
	assert_array(_ctx.lit_hand[0]).is_equal([2, 0])
	assert_array(_ctx.revealed_hands).is_equal([0])
	assert_str(_ctx.prompt_text).is_equal("Choose a card")
	assert_array(_ctx.previews).is_equal(["EBP01-001", ""])
	assert_array(_ctx.skip_button).is_equal([false, false])


func test_the_policy_narrows_the_hand_cards_offered() -> void:
	_ctx.refused_cards = ["c3"] as Array[String]
	_open_hand_card()
	assert_array(_asks.view.offered).is_equal([2])
	assert_array(_ctx.lit_hand[0]).is_equal([2])


func test_a_press_on_a_valid_hand_card_picks_it_then_answers_and_closes() -> void:
	_open_hand_card(true)

	assert_bool(_press(BoardGesture.hand_card(0, "c3", &"hand_card"))).is_true()

	# The golden pair BoardIntentTraceTest pins: the pick, then its answer.
	assert_array(_hand_lines()).is_equal([
		"PICK_HAND_CARD seat=0 card=c3 prompt=hand_card_selection source=hand_card",
		"ANSWER seat=0 card=c3 prompt=hand_card_selection source=hand_card",
	])
	assert_bool(_asks.is_open()).is_false()
	assert_bool(_ctx.lit_hand.has(0)).is_false()
	assert_int(_ctx.hand_visibility_restored).is_equal(1)
	assert_array(_ctx.previews).is_empty()
	assert_str(_ctx.prompt_text).is_empty()
	assert_array(_ctx.skip_button).is_equal([false, false])


func test_cards_the_rules_do_not_offer_and_other_hands_are_not_the_asks() -> void:
	_open_hand_card()
	assert_bool(_press(BoardGesture.hand_card(0, "c0", &"hand_card"))).is_false()
	assert_bool(_press(BoardGesture.hand_card(1, "c3", &"hand_card"))).is_false()
	assert_bool(_press(BoardGesture.zone(0, 0, &"zone_slot"))).is_false()
	assert_bool(_press(BoardGesture.board(0, &"board_click"))).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_a_hand_card_is_not_the_zone_prompts() -> void:
	_open_zone_target([0, 2] as Array[int])
	assert_bool(_press(BoardGesture.hand_card(1, "c0", &"hand_card"))).is_false()
	_open_zones_target([0, 2] as Array[int], 1)
	assert_bool(_press(BoardGesture.hand_card(1, "c0", &"hand_card"))).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_a_refused_hand_card_answer_keeps_the_ask_open() -> void:
	_open_hand_card()
	_ctx.refused_cards = ["c1"] as Array[String] # after the offer: the pad's A on an unlit card
	assert_bool(_press(BoardGesture.hand_card(0, "c1", &"hand_card"))).is_true()
	assert_bool(_asks.is_open(HandCardAsk.KIND)).is_true()
	assert_array(_ctx.submitted).is_empty()


func test_a_skippable_hand_card_prompt_shows_skip_and_skips_with_no_card() -> void:
	_open_hand_card(true)
	assert_bool(_asks.view.can_skip).is_true()
	assert_array(_ctx.skip_button).is_equal([true, true])

	assert_bool(_asks.skip(&"skip")).is_true()

	assert_array(_hand_lines()).is_equal(["ANSWER seat=0 card= prompt=hand_card_selection source=skip"])
	assert_bool(_asks.is_open()).is_false()
	assert_array(_ctx.skip_button).is_equal([false, false])


func test_a_hand_card_prompt_without_skip_takes_no_skip() -> void:
	_open_hand_card()
	assert_bool(_asks.skip(&"skip")).is_false()
	assert_object(_asks.intent_for(BoardGesture.skip(0, &"skip"))).is_null()
	assert_bool(_asks.is_open(HandCardAsk.KIND)).is_true()


func test_a_hand_card_skip_the_policy_refuses_disables_skip_and_keeps_the_ask_open() -> void:
	_ctx.refuse_skip = true
	_open_hand_card(true)
	assert_array(_ctx.skip_button).is_equal([true, false])
	assert_bool(_asks.skip(&"skip")).is_true()
	assert_bool(_asks.is_open(HandCardAsk.KIND)).is_true()
	assert_array(_ctx.submitted).is_empty()


# --- Hand discard ---------------------------------------------------------------

## Seat 0 discards `count` cards from its own hand (fan c3 c2 c1 c0).
func _open_hand_discard(count: int = 2) -> void:
	_asks.open(HandDiscardAsk.new(0, count, "EBP01-001"))


func _discard_lines() -> Array[String]:
	var lines: Array[String] = []
	for intent in _ctx.submitted:
		lines.append("%s seat=%d card=%s value=%s prompt=%s source=%s" % [
				BoardIntent.Kind.keys()[intent.kind], intent.seat, intent.card_id,
				str(intent.value), intent.prompt, intent.source])
	return lines


func _discard_text(key: String, n: int = -1) -> String:
	return tr(key) if n < 0 else tr(key).replace("{N}", str(n))


func test_a_hand_discard_offers_every_card_of_the_choosers_hand() -> void:
	_open_hand_discard()

	var view := _asks.view
	assert_str(view.kind).is_equal(HandDiscardAsk.KIND)
	assert_str(view.kind).is_equal("hand_discard")
	assert_int(view.chooser).is_equal(0)
	assert_int(view.hand_pid).is_equal(0)
	assert_int(view.board_pid).is_equal(-1)
	assert_array(view.offered).is_equal([0, 1, 2, 3])
	assert_array(view.picked).is_empty()
	assert_int(view.count).is_equal(2)
	assert_bool(view.can_skip).is_false()
	assert_bool(view.mandatory).is_false()
	assert_bool(view.holds_hand).is_true()
	assert_array(_ctx.lit_hand[0]).is_equal([0, 1, 2, 3])
	assert_array(_ctx.revealed_hands).is_equal([0])
	assert_str(_ctx.prompt_text).is_equal(_discard_text("STR_GB_SELECT_DISCARD_FMT", 2))
	assert_array(_ctx.previews).is_equal(["EBP01-001", ""])
	assert_bool(_ctx.confirm_enabled).is_false()


func test_the_policy_narrows_the_cards_a_hand_discard_offers() -> void:
	_ctx.refused_cards = ["c2"] as Array[String]
	_open_hand_discard()
	assert_array(_asks.view.offered).is_equal([0, 2, 3])
	assert_array(_ctx.lit_hand[0]).is_equal([0, 2, 3])


func test_each_press_toggles_a_discard_pick_and_the_ask_stays_open() -> void:
	_open_hand_discard()
	var opened := _views.size()

	assert_bool(_press(BoardGesture.hand_card(0, "c1", &"hand_card"))).is_true()

	# The toggle BoardIntentTraceTest pins.
	assert_array(_discard_lines()).is_equal([
		"TOGGLE_PICK seat=0 card=c1 value=<null> prompt=hand_discard source=hand_card",
	])
	assert_bool(_asks.is_open(HandDiscardAsk.KIND)).is_true()
	assert_array(_asks.view.picked).is_equal([2]) # fan slot of c1
	assert_int(_views.size()).is_equal(opened + 1)
	assert_array(_ctx.hand_picked[0]).is_equal(["c1"])
	assert_str(_ctx.prompt_text).is_equal(_discard_text("STR_GB_SELECT_MORE_DISCARD_FMT", 1))
	assert_bool(_ctx.confirm_enabled).is_false()

	_press(BoardGesture.hand_card(0, "c3", &"hand_card"))
	assert_array(_asks.view.picked).is_equal([2, 0])
	assert_str(_ctx.prompt_text).is_equal(_discard_text("STR_GB_PRESS_CONFIRM_DISCARD"))
	assert_bool(_ctx.confirm_enabled).is_true()

	# A second press on a pick unpicks it.
	_press(BoardGesture.hand_card(0, "c1", &"hand_card"))
	assert_array(_asks.view.picked).is_equal([0])
	assert_array(_ctx.hand_picked[0]).is_equal(["c3"])
	assert_str(_ctx.prompt_text).is_equal(_discard_text("STR_GB_SELECT_MORE_DISCARD_FMT", 1))
	assert_bool(_ctx.confirm_enabled).is_false()


func test_a_discard_toggle_redraw_differs_only_in_its_picks() -> void:
	_open_hand_discard()
	var unpicked := _asks.view
	_press(BoardGesture.hand_card(0, "c1", &"hand_card"))
	assert_bool(_asks.view.only_picks_changed_from(unpicked)).is_true()


func test_a_discard_press_past_the_count_is_ignored() -> void:
	_open_hand_discard(1)
	_press(BoardGesture.hand_card(0, "c0", &"hand_card"))
	assert_bool(_press(BoardGesture.hand_card(0, "c2", &"hand_card"))).is_true()
	assert_array(_asks.view.picked).is_equal([3])
	assert_array(_ctx.hand_picked[0]).is_equal(["c0"])


func test_a_picked_card_stays_offered_when_the_policy_turns_on_it() -> void:
	_open_hand_discard()
	_press(BoardGesture.hand_card(0, "c1", &"hand_card"))
	_ctx.refused_cards = ["c1", "c2"] as Array[String]
	_asks.refresh()
	assert_array(_asks.view.offered).is_equal([0, 2, 3]) # c1 (slot 2) stays: it can be unpicked
	assert_array(_ctx.lit_hand[0]).is_equal([0, 2, 3])


func test_other_hands_and_zones_are_not_the_hand_discards() -> void:
	_open_hand_discard()
	assert_bool(_press(BoardGesture.hand_card(1, "c1", &"hand_card"))).is_false()
	assert_bool(_press(BoardGesture.hand_card(0, "x9", &"hand_card"))).is_false()
	assert_bool(_press(BoardGesture.zone(0, 0, &"zone_slot"))).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_confirm_at_the_count_answers_with_the_discards_and_closes() -> void:
	_open_hand_discard()
	_press(BoardGesture.hand_card(0, "c2", &"hand_card"))
	_press(BoardGesture.hand_card(0, "c0", &"hand_card"))
	_ctx.submitted.clear()

	assert_bool(_asks.confirm(&"confirm_button")).is_true()

	# The answer BoardIntentTraceTest pins: the cards by id, in pick order.
	assert_array(_discard_lines()).is_equal([
		"ANSWER seat=0 card= value=[\"c2\", \"c0\"] prompt=hand_discard source=confirm_button",
	])
	assert_bool(_asks.is_open()).is_false()
	assert_bool(_ctx.lit_hand.has(0)).is_false()
	assert_array(_ctx.hand_picked[0]).is_empty()
	assert_int(_ctx.hand_visibility_restored).is_equal(1)
	assert_array(_ctx.previews).is_empty()
	assert_str(_ctx.prompt_text).is_empty()
	assert_bool(_ctx.confirm_enabled).is_false()


func test_confirm_below_the_count_is_not_the_hand_discards() -> void:
	_open_hand_discard()
	_press(BoardGesture.hand_card(0, "c2", &"hand_card"))
	_ctx.submitted.clear()
	assert_bool(_asks.confirm(&"confirm_button")).is_false()
	assert_bool(_asks.is_open(HandDiscardAsk.KIND)).is_true()
	assert_array(_ctx.submitted).is_empty()


func test_a_refused_discard_answer_keeps_the_ask_and_its_picks() -> void:
	_open_hand_discard(1)
	_press(BoardGesture.hand_card(0, "c2", &"hand_card"))
	_ctx.refuse_answer = true
	_asks.refresh()
	assert_bool(_ctx.confirm_enabled).is_false() # the policy refuses the answer
	assert_bool(_asks.confirm(&"confirm_button")).is_true()
	assert_bool(_asks.is_open(HandDiscardAsk.KIND)).is_true()
	assert_array(_asks.view.picked).is_equal([1])
	assert_array(_ctx.hand_picked[0]).is_equal(["c2"])


func test_a_hand_discard_takes_no_skip_and_is_not_mandatory() -> void:
	# Esc / B fall through to the board's next rung, as before the ask.
	_open_hand_discard()
	assert_bool(_asks.skip(&"skip")).is_false()
	assert_object(_asks.intent_for(BoardGesture.skip(0, &"skip"))).is_null()
	assert_bool(_asks.view.mandatory).is_false()
	assert_bool(_asks.is_open(HandDiscardAsk.KIND)).is_true()
	assert_array(_ctx.submitted).is_empty()


# --- AskView.only_picks_changed_from ---------------------------------------

func test_a_toggle_redraw_differs_from_the_last_view_only_in_its_picks() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	var unpicked := _asks.view
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	assert_bool(_asks.view.only_picks_changed_from(unpicked)).is_true()


func test_an_identical_view_is_not_a_picks_only_change() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	var again := _asks.view
	_asks.refresh()
	assert_bool(_asks.view.only_picks_changed_from(again)).is_false()


func test_a_change_to_any_field_besides_the_picks_is_not_a_picks_only_change() -> void:
	var changed: Dictionary = {
		&"kind": &"zone_target", &"chooser": 3, &"board_pid": 2, &"hand_pid": 2,
		&"offered": [9] as Array[int], &"lit": {2: [1]} as Dictionary[int, Array],
		&"can_skip": true, &"mandatory": true, &"count": 4, &"up_to": true,
		&"holds_hand": true, &"options": ["a"] as Array[String], &"fixed_stops": true,
		&"takes_zone_slots": true, &"takes_strategy_slots": true, &"collapses_tracker": true,
		&"play_stage": true,
	}
	for prop in AskView.new().get_property_list():
		var field: StringName = prop.name
		if not (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or field == &"picked":
			continue
		# A new AskView field needs a row above (and a look at the method).
		assert_bool(changed.has(field)).override_failure_message("no row for AskView.%s" % field).is_true()
		var old_view := AskView.new()
		var new_view := AskView.new()
		new_view.picked = [1] as Array[int]
		new_view.set(field, changed.get(field))
		assert_bool(new_view.only_picks_changed_from(old_view)).override_failure_message(field).is_false()
	var last := AskView.new()
	var picks_only := AskView.new()
	picks_only.picked = [1] as Array[int]
	assert_bool(picks_only.only_picks_changed_from(last)).is_true()
	assert_bool(picks_only.only_picks_changed_from(null)).is_false()


# --- ChoiceAsk ---------------------------------------------------------------

func _open_choice(refs: Array = []) -> void:
	var options: Array[String] = ["first", "second", "third"]
	var card_ids: Array[String] = ["EBP01-001", "", "EBP01-002"]
	_asks.open(ChoiceAsk.new(0, options, "Choose", card_ids, refs))


func _choice_lines() -> Array[String]:
	var lines: Array[String] = []
	for intent in _ctx.submitted:
		lines.append("%s seat=%d prompt=%s value=%s source=%s" % [
				BoardIntent.Kind.keys()[intent.kind], intent.seat, intent.prompt,
				str(intent.value), intent.source])
	return lines


func test_a_choice_shows_its_options_in_the_panel_and_offers_each() -> void:
	var refs: Array = [{"player_id": 0, "location": "zone", "index": 2}, {}, {}]
	_open_choice(refs)

	assert_bool(_asks.is_open(ChoiceAsk.KIND)).is_true()
	var view := _asks.view
	assert_str(view.kind).is_equal("choice")
	assert_int(view.chooser).is_equal(0)
	assert_array(view.options).is_equal(["first", "second", "third"])
	assert_array(view.offered).is_equal([0, 1, 2])
	assert_bool(view.mandatory).is_true()
	assert_bool(view.can_skip).is_false()
	assert_array(_ctx.choice_panel["options"]).is_equal(["first", "second", "third"])
	assert_str(_ctx.choice_panel["prompt"]).is_equal("Choose")
	assert_array(_ctx.choice_panel["card_ids"]).is_equal(["EBP01-001", "", "EBP01-002"])
	assert_array(_ctx.choice_panel["source_refs"]).is_equal(refs)
	assert_array(_ctx.choice_enabled).is_equal([0, 1, 2])


func test_the_policy_narrows_the_options_offered_and_a_refresh_redraws_no_new_panel() -> void:
	_ctx.refused = [1] as Array[int]
	_open_choice()
	assert_array(_asks.view.offered).is_equal([0, 2])
	assert_array(_ctx.choice_enabled).is_equal([0, 2])

	_ctx.refused.clear()
	_asks.refresh()
	assert_array(_asks.view.offered).is_equal([0, 1, 2])
	assert_array(_ctx.choice_enabled).is_equal([0, 1, 2])
	assert_int(_ctx.choice_panels_shown).is_equal(1)


func test_a_press_on_an_option_answers_with_its_index_and_closes() -> void:
	_open_choice()

	assert_bool(_press(BoardGesture.choice_option(0, 1, &"choice_button"))).is_true()

	# The answer BoardIntentTraceTest pins.
	assert_array(_choice_lines()).is_equal(["ANSWER seat=0 prompt=choice value=1 source=choice_button"])
	assert_bool(_asks.is_open()).is_false()
	assert_dict(_ctx.choice_panel).is_empty()


func test_a_refused_option_press_is_signalled_and_leaves_the_choice_open() -> void:
	# A pad press on a disabled option still asks the policy (IntentPolicyBoardTest).
	_ctx.refused = [1] as Array[int]
	_open_choice()

	assert_bool(_press(BoardGesture.choice_option(0, 1, &"choice_button"))).is_true()

	assert_array(_ctx.submitted).is_empty()
	assert_bool(_asks.is_open(ChoiceAsk.KIND)).is_true()
	assert_dict(_ctx.choice_panel).is_not_empty()


func test_a_choice_is_mandatory_and_other_gestures_are_not_its() -> void:
	_open_choice()
	assert_bool(_asks.skip(&"skip")).is_false()
	assert_object(_asks.intent_for(BoardGesture.skip(0, &"skip"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.choice_option(1, 0, &"choice_button"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.choice_option(0, 3, &"choice_button"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.choice_option(0, -1, &"choice_button"))).is_null()
	assert_object(_asks.intent_for(BoardGesture.zone(0, 0, &"zone_slot"))).is_null()
	assert_bool(_asks.is_open(ChoiceAsk.KIND)).is_true()


func test_a_panel_press_is_the_open_choices_option_for_its_chooser() -> void:
	# The panel knows no seat: BoardAsks builds the gesture from the open ask.
	_asks.open(ChoiceAsk.new(2, ["first", "second"] as Array[String], "Choose"))

	assert_bool(_asks.choose_option(1, &"choice_button")).is_true()

	assert_array(_choice_lines()).is_equal(["ANSWER seat=2 prompt=choice value=1 source=choice_button"])
	assert_bool(_asks.is_open()).is_false()


func test_a_panel_press_with_no_choice_open_is_nobodys() -> void:
	assert_bool(_asks.choose_option(0, &"choice_button")).is_false()
	_open_zone_target([0, 2] as Array[int])
	assert_bool(_asks.choose_option(0, &"choice_button")).is_false()
	assert_array(_ctx.submitted).is_empty()


func test_closing_a_choice_hides_its_panel() -> void:
	_open_choice()
	_asks.close()
	assert_dict(_ctx.choice_panel).is_empty()
	assert_bool(_asks.is_open()).is_false()


# --- AskView.keeps_cursor_from -----------------------------------------------

func test_a_choice_redraw_that_changes_its_offers_keeps_the_cursor() -> void:
	# The cursor's stops are the option buttons, not `offered`: re-announcing
	# would yank it back to the first option (and end a board roam).
	_ctx.refused = [0, 1, 2] as Array[int] # card flights playing: nothing offered
	_open_choice()
	var held := _asks.view
	_ctx.refused.clear()
	_asks.refresh()
	assert_bool(_asks.view.keeps_cursor_from(held)).is_true()
	var same := _asks.view
	_asks.refresh()
	assert_bool(_asks.view.keeps_cursor_from(same)).is_true()


func test_a_zone_ask_redraw_that_changes_its_offers_moves_the_cursor() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	var unnarrowed := _asks.view
	_ctx.refused = [2] as Array[int]
	_asks.refresh()
	assert_bool(_asks.view.keeps_cursor_from(unnarrowed)).is_false()


func test_a_toggle_redraw_keeps_the_cursor_and_a_new_ask_does_not() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	var unpicked := _asks.view
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	assert_bool(_asks.view.keeps_cursor_from(unpicked)).is_true()
	_open_choice()
	assert_bool(_asks.view.keeps_cursor_from(AskView.new())).is_false()
	assert_bool(_asks.view.keeps_cursor_from(null)).is_false()


func test_a_fixed_stops_view_keeps_the_cursor_only_when_its_offers_alone_changed() -> void:
	var changed: Dictionary = {
		&"kind": &"zone_target", &"chooser": 3, &"board_pid": 2, &"hand_pid": 2,
		&"lit": {2: [1]} as Dictionary[int, Array], &"can_skip": true, &"mandatory": true,
		&"count": 4, &"up_to": true, &"holds_hand": true, &"options": ["a"] as Array[String],
		&"takes_zone_slots": true, &"takes_strategy_slots": true, &"collapses_tracker": true,
		&"play_stage": true,
	}
	for prop in AskView.new().get_property_list():
		var field: StringName = prop.name
		if not (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) \
				or field in [&"offered", &"picked", &"fixed_stops"]:
			continue
		# A new AskView field needs a row above (and a look at the method).
		assert_bool(changed.has(field)).override_failure_message("no row for AskView.%s" % field).is_true()
		var old_view := AskView.new()
		old_view.fixed_stops = true
		var new_view := AskView.new()
		new_view.fixed_stops = true
		new_view.offered = [1] as Array[int]
		new_view.set(field, changed.get(field))
		assert_bool(new_view.keeps_cursor_from(old_view)).override_failure_message(field).is_false()
	var last := AskView.new()
	var offers_only := AskView.new()
	offers_only.offered = [1] as Array[int]
	# Not fixed_stops: the cursor's stops are what it offers.
	assert_bool(offers_only.keeps_cursor_from(last)).is_false()
	last.fixed_stops = true
	offers_only.fixed_stops = true
	assert_bool(offers_only.keeps_cursor_from(last)).is_true()
	# One side fixed_stops only: a different ask.
	last.fixed_stops = false
	assert_bool(offers_only.keeps_cursor_from(last)).is_false()


# --- What GameBoard does for the open ask (AskView capabilities) --------------

## [fixed_stops, takes_zone_slots, takes_strategy_slots, collapses_tracker]
func _caps() -> Array[bool]:
	var view := _asks.view
	return [view.fixed_stops, view.takes_zone_slots, view.takes_strategy_slots, view.collapses_tracker]


func test_no_open_ask_asks_the_board_for_anything() -> void:
	assert_array(_caps()).is_equal([false, false, false, false])


func test_a_zone_target_takes_zone_and_strategy_slot_clicks() -> void:
	_open_zone_target([0, 2] as Array[int])
	assert_array(_caps()).is_equal([false, true, true, false])


func test_a_zones_target_takes_zone_and_strategy_slot_clicks() -> void:
	_open_zones_target([0, 2, 3] as Array[int], 2)
	assert_array(_caps()).is_equal([false, true, true, false])
	_press(BoardGesture.zone(1, 0, &"zone_slot"))
	assert_array(_caps()).is_equal([false, true, true, false])


func test_a_strategy_target_takes_strategy_slot_clicks_only() -> void:
	_open_strategy_target([0, 2] as Array[int])
	assert_array(_caps()).is_equal([false, false, true, false])


func test_a_choice_has_fixed_stops_and_collapses_the_tracker() -> void:
	_open_choice()
	assert_array(_caps()).is_equal([true, false, false, true])
	_ctx.refused = [1] as Array[int]
	_asks.refresh()
	assert_array(_caps()).is_equal([true, false, false, true])


func test_the_hand_prompts_and_the_opponent_choice_leave_slot_clicks_to_the_board() -> void:
	# A slot click during a hand prompt keeps the zone zoom (GameBoard).
	_open_hand_card()
	assert_array(_caps()).is_equal([false, false, false, false])
	_asks.close()
	_open_hand_discard()
	assert_array(_caps()).is_equal([false, false, false, false])
	_asks.close()
	_choose_player([1, 2] as Array[int])
	assert_array(_caps()).is_equal([false, false, false, false])


# --- The match reset (hunterdurbin/godzilla-sim-issue-tracker#276) ---

## A fresh BoardAsks (on the same fake context) under a stub GameBoard
## holding a GameSession, so it binds the session's match_reset as it does on
## the real board.
func _asks_on_a_session() -> GameSession:
	var board := Node.new()
	board.name = "GameBoard"
	var session := GameSession.new()
	session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	board.add_child(session)
	_asks = BoardAsks.new()
	_asks.ctx = _ctx
	_asks.view_changed.connect(func(view: AskView) -> void: _views.append(view))
	board.add_child(_asks)
	add_child(auto_free(board))
	return session


func test_the_match_reset_closes_the_open_ask_and_announces_none() -> void:
	var session := _asks_on_a_session()
	_choose_player([1, 2] as Array[int])
	_views.clear()

	session.reset_match()

	assert_bool(_asks.is_open()).is_false()
	assert_array(_view_kinds()).contains_exactly(["none"])
	assert_object(_asks.take_handed()).is_null()


## A play stage is an ask (hunterdurbin/godzilla-sim-issue-tracker#260),
## so a match ending mid stage closes it like any other: with no ask open
## there is nothing to announce.
func test_the_match_reset_announces_nothing_with_no_ask_open() -> void:
	var session := _asks_on_a_session()

	session.reset_match()

	assert_array(_view_kinds()).is_empty()


func _view_kinds() -> Array:
	return _views.map(func(view: AskView) -> String: return String(view.kind))


# --- An ask the engine moved past (hunterdurbin/godzilla-sim-issue-tracker#336) ---

## The session's input, watched as BoardAsks watches it on session start.
func _watched_input() -> SignalPlayerInput:
	var pin := SignalPlayerInput.new()
	_asks.watch_decisions(pin)
	return pin


func test_an_ask_the_engine_moved_past_closes_and_clears_its_prompt() -> void:
	var pin := _watched_input()
	_open_strategy_target([0, 2] as Array[int])

	pin.decision_settled.emit("strategy_target", 0)
	assert_bool(_asks.is_open()).is_true() # deferred: its own answer closes it first
	await get_tree().process_frame

	assert_bool(_asks.is_open()).is_false()
	assert_array(_ctx.previews).is_empty() # the "Effect source" row too (AskPrompt.clear)


func test_another_seats_or_kinds_settled_decision_leaves_the_ask_open() -> void:
	var pin := _watched_input()
	_open_strategy_target([0, 2] as Array[int])

	pin.decision_settled.emit("strategy_target", 1)
	pin.decision_settled.emit("zone_target", 0)
	await get_tree().process_frame

	assert_bool(_asks.is_open(&"strategy_target")).is_true()


func test_a_fresh_ask_of_the_same_kind_stays_open() -> void:
	var pin := _watched_input()
	_open_strategy_target([0, 2] as Array[int])
	pin.decision_settled.emit("strategy_target", 0)
	_asks.close() # answered: closed as its step cleanup
	_open_strategy_target([0] as Array[int]) # the engine's next one, same frame
	await get_tree().process_frame

	assert_bool(_asks.is_open(&"strategy_target")).is_true()

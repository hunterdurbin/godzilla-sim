class_name CardPickStage
extends PlayStage

## The card pick of a main-phase action: an action button (or the pad's
## play of a hovered card) began `action`, and the player picks the hand
## card to take it with. A PlayStage of kind `hand_select`
## (hunterdurbin/godzilla-sim-issue-tracker#260); BoardAsks opens it on the
## action's BEGIN_ACTION, with the rules' playable cards
## (AskContext.playable_hand).
##
## The seat's hand goes into selection mode with the cards the policy lets
## it pick selectable (`offers_pick`). A press on a playable card (a click,
## the pad's A) is its PICK_HAND_CARD; staged here, it:
## - for a battle card, hands on to the zone slot pick (ZoneSlotStage);
## - for a strategy card, hands on to the strategy slot pick
##   (StrategySlotStage) when more than one strategy zone is free, else
##   plays the card into the free one (rule 10.5.2.1.3);
## - for Gain Rage, Play Monster and Invade, plays it at once.
## A play the policy refuses leaves the pick open with nothing picked; a
## card that has left the hand closes it.

const KIND := &"hand_select"

const PROMPTS := {
	CardEnums.ActionType.PLAY_BATTLE: "STR_GB_SELECT_BATTLE_TO_PLAY",
	CardEnums.ActionType.PLAY_STRATEGY: "STR_GB_SELECT_STRATEGY_TO_ACTIVATE",
	CardEnums.ActionType.GAIN_RAGE: "STR_GB_SELECT_RAGE_CARD",
	CardEnums.ActionType.PLAY_MONSTER: "STR_GB_SELECT_MONSTER_TO_PLAY",
	CardEnums.ActionType.INVADE: "STR_GB_SELECT_INVASION_CARD",
}

## The action begun (CardEnums.ActionType).
var action: CardEnums.ActionType
## The hand indices the rules let the action take (the engine's order).
var playable: Array[int] = []

## The playable cards' ids (resolved on the first render).
var _playable_ids: Array[String] = []


func _init(player_id: int, begun: CardEnums.ActionType, hand_indices: Array) -> void:
	super(player_id)
	action = begun
	playable.assign(hand_indices)


## Whether picking `card_id` for `action` gets through the policy: its
## PICK_HAND_CARD and, when the pick plays at once, the PLAY it makes. The
## board's hovered-card play hints and the pad's play ask it too
## (SelectionController).
static func offers_pick(ctx: AskContext, player_id: int, card_id: String,
		picked_for: CardEnums.ActionType) -> bool:
	if not ctx.allows(_pick(player_id, card_id, picked_for, BoardIntent.PROBE)):
		return false
	var play := _play(player_id, card_id, picked_for, ctx.free_strategy_zones(player_id), BoardIntent.PROBE)
	return play == null or ctx.allows(play)


## The PICK_HAND_CARD of `card_id` for `picked_for`.
static func _pick(player_id: int, card_id: String, picked_for: CardEnums.ActionType,
		source: StringName) -> BoardIntent:
	return BoardIntent.pick_hand_card(player_id, card_id, picked_for, &"", source)


## The PLAY a pick of `card_id` for `picked_for` makes at once, or null
## when the pick hands on to a slot pick instead (a battle card; a strategy
## card with more than one of `free_slots`). A strategy card with one free
## slot plays there (rule 10.5.2.1.3), with none at -1 (the host refuses it).
static func _play(player_id: int, card_id: String, picked_for: CardEnums.ActionType,
		free_slots: Array[int], source: StringName) -> BoardIntent:
	match picked_for:
		CardEnums.ActionType.PLAY_BATTLE:
			return null
		CardEnums.ActionType.PLAY_STRATEGY:
			if free_slots.size() > 1:
				return null
			return BoardIntent.play_strategy(player_id, card_id, free_slots[0] if not free_slots.is_empty() else -1, source)
	return BoardIntent.play(player_id, picked_for, card_id, -1, source)


func _prompt_key() -> String:
	return str(PROMPTS.get(action, ""))


func _open(ctx: AskContext) -> void:
	_playable_ids = ctx.hand_card_ids(seat, playable)


func _render_stage(ctx: AskContext) -> AskView:
	var offered_ids: Array[String] = []
	for card_id in _playable_ids:
		if offers_pick(ctx, seat, card_id, action):
			offered_ids.append(card_id)
	var offered := ctx.hand_fan_indices(seat, offered_ids)
	ctx.light_hand_cards(seat, offered)
	var view := AskView.new()
	view.kind = KIND
	view.hand_pid = seat
	view.offered = offered
	# A slot click does nothing while the card is being picked (it opens no
	# stack viewer).
	view.takes_zone_slots = true
	view.takes_strategy_slots = true
	return view


## A press on a playable card of the seat's hand is its pick.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.HAND_CARD or gesture.seat != seat \
			or gesture.card_id not in _playable_ids:
		return null
	return _pick(seat, gesture.card_id, action, gesture.source)


func stage(intent: BoardIntent, ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.PICK_HAND_CARD:
			return _take(intent.card_id, ctx)
		BoardIntent.Kind.PLAY:
			return null
	return self


func _clear_stage(ctx: AskContext) -> void:
	ctx.unlight_hand(seat)


## Runs the pick of `card_id`: hands on to its slot pick, or submits the
## PLAY it makes at once, which closes the stage once the policy accepts it
## — refused, the pick stays open with nothing picked. A card that has left
## the hand closes the stage.
func _take(card_id: String, ctx: AskContext) -> BoardAsk:
	if not ctx.holds_card(seat, card_id):
		return null
	ctx.highlight_hand_card(seat, card_id)
	var free_slots := ctx.free_strategy_zones(seat)
	var play := _play(seat, card_id, action, free_slots, &"hand_card")
	if play != null:
		if not ctx.answer(play):
			ctx.clear_card_highlight()
		return self
	if action == CardEnums.ActionType.PLAY_BATTLE:
		return hand_on(ZoneSlotStage.new(seat, card_id, ctx.battle_zones(seat, card_id)))
	return hand_on(StrategySlotStage.new(seat, card_id, free_slots))

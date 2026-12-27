class_name HandPlays
extends RefCounted

## What a hand card of the turn seat can do now by the rules: the one
## calculation the drag (PlayDrag) and the hand hints and pad play
## (SelectionController) share (hunterdurbin/godzilla-sim-issue-tracker#367;
## hunterdurbin/godzilla-sim-issue-tracker#360 row 26). It reads only the
## MatchView. The policy, the action buttons and the open ask are each
## caller's own to ask.

## Each main-phase action's hand-index list in MatchView.playable().
const LISTS := {
	CardEnums.ActionType.PLAY_BATTLE: "battle_cards",
	CardEnums.ActionType.PLAY_STRATEGY: "strategy_cards",
	CardEnums.ActionType.GAIN_RAGE: "rage_cards",
	CardEnums.ActionType.PLAY_MONSTER: "monster_cards",
	CardEnums.ActionType.INVADE: "invade_cards",
}

## The action that plays a card of each type.
const PLAY_BY_TYPE := {
	CardEnums.CardType.MONSTER: CardEnums.ActionType.PLAY_MONSTER,
	CardEnums.CardType.BATTLE: CardEnums.ActionType.PLAY_BATTLE,
	CardEnums.CardType.STRATEGY: CardEnums.ActionType.PLAY_STRATEGY,
}


## The actions the rules let `card_data` (a card of the turn seat's hand) be
## used for now: its type's play, GAIN_RAGE, INVADE, in that order. [] for a
## card not in that hand.
static func by_rules(view: MatchView, card_data: Dictionary) -> Array[int]:
	var actions: Array[int] = []
	var index := hand_index(view, str(card_data.get("id", "")))
	if index < 0:
		return actions
	var playable := view.playable()
	var candidates: Array[int] = [CardEnums.ActionType.GAIN_RAGE, CardEnums.ActionType.INVADE]
	var card_type := int(card_data.get("card_type", -1))
	if PLAY_BY_TYPE.has(card_type):
		candidates.push_front(PLAY_BY_TYPE[card_type])
	for action: int in candidates:
		if index in _listed(playable, action):
			actions.append(action)
	return actions


## The hand indices of the turn seat's cards the rules let `action` take now;
## [] for an action that takes no hand card.
static func cards_for(view: MatchView, action: int) -> Array[int]:
	return _listed(view.playable(), action)


## The turn seat's hand index of the card `card_id` (instance id), -1 if absent.
static func hand_index(view: MatchView, card_id: String) -> int:
	if card_id.is_empty():
		return -1
	var hand := view.player(view.current_seat()).hand
	for i in range(hand.size()):
		if hand[i].get("id", "") == card_id:
			return i
	return -1


static func _listed(playable: Dictionary, action: int) -> Array[int]:
	var cards: Array[int] = []
	cards.assign(playable.get(LISTS.get(action, ""), []))
	return cards

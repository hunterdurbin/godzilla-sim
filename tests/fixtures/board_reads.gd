extends RefCounted

## What a PlayerBoard shows, read back for a test through its public
## read-backs, and the flying cards drawn on a flight stage.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## Whether a card back of `board`'s main deck is slid off its place (a
## shuffle's jostle playing, DeckPlace.jostle).
static func deck_jostled(board: PlayerBoardScript) -> bool:
	for back: Control in board.deck_backs():
		if not is_zero_approx(back.offset_left):
			return true
	return false


## How many rage-card faces `board`'s rage stack draws (at most
## PlayerBoard.RAGE_STACK_LAYERS; its badge counts every card).
static func rage_faces_shown(board: PlayerBoardScript) -> int:
	return board.rage_faces().filter(func(face: Control) -> bool: return face.visible).size()


## The card control on top of `board`'s field place `area` / `index` (a
## zone's top battle card, a strategy card; the monster's card whatever
## `index`), or null for none.
static func card_at(board: PlayerBoardScript, area: String, index: int) -> Control:
	if area == LogPlace.AREA_MONSTER:
		return board.monster_card if is_instance_valid(board.monster_card) else null
	var slots: Array[Slot] = board.zone_slots if area == LogPlace.AREA_ZONE \
			else board.strategy_slots
	if index < 0 or index >= slots.size() or not slots[index].has_card():
		return null
	var card := slots[index].get_card()
	return null if card == board.monster_card else card


## The flying cards drawn on `stage` (top_level, not freed), in tree order:
## the stand-ins places made and have not handed over, and the queue's
## flights.
static func stand_ins(stage: Node) -> Array[Control]:
	var out: Array[Control] = []
	for child in stage.get_children():
		if child is Control and (child as Control).top_level and not child.is_queued_for_deletion():
			out.append(child as Control)
	return out

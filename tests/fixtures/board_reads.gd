extends RefCounted

## What a PlayerBoard shows, read back for a test through its public
## read-backs.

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

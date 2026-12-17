class_name TargetBoardPick
extends RefCounted
## What a PICK_ANY target pick shows while it asks for the board
## (PlayerInput.choose_opponent, OpponentChoice.TARGET_BOARD;
## DestructionEngine._pick_zone_refs): the cards each board offers, the cards
## already picked and how many the pick takes. Presentation only — the
## engine never reads it back: the choose_opponent port names the candidate
## boards alone, and the board prompt lights every candidate's cards at once
## from this (OpponentChoicePrompt; hunterdurbin/godzilla-sim-issue-tracker#232).
## EffectHandler.target_board_pick holds it while the board is asked, null
## otherwise.

## Player id -> the zones (0-based) of that player's board the pick may take.
var zones: Dictionary[int, Array] = {}
## The (player id, zone) cards already picked, in pick order.
var picked: Array[Vector2i] = []
## The cards the pick takes in all (at most; `up_to` picks may stop sooner).
var count: int = 0

class_name StandbyEntry
extends RefCounted

## One automatic ability waiting in standby (10.6.2) for CheckTiming to
## resolve it. Built only by TriggerDispatcher's _collect_* functions (and by
## tests); CheckTiming is the only reader.

## Owner of the ability (the player who plays it, 10.4.3.2 / 10.4.3.3).
var player_id: int
## Source card — drives the order-choice label and highlighting. It may have
## changed areas since; the ability still resolves (10.6.7).
var card: Dictionary
## The ability itself; awaited when the entry resolves.
var callback: Callable
## Optional gate re-checked just before the order prompt (10.6.3.2): returning
## false means the ability cannot be played and ceases to exist. Empty
## Callable = always applies. The only way an entry is dropped.
var still_applies: Callable
## Index of the printed ability this entry plays (TriggerMatch.ability); the
## order prompt and stack rows tell one card's entries apart by it.
var ability: int = 0
## Submission sequence number, stamped by CheckTiming.submit (-1 = not yet
## submitted). The order-choice prompt (10.4.3) lists a player's abilities in
## this order.
var seq: int = -1
## Non-empty on an ability that can be pending several times at once (a Rage
## increase of N triggers an increase watcher N times, Q381): the key names
## the (card, ability), so every pending copy of it shares the key, whichever
## increase triggered it. The order prompt lists a key once and resolves one
## copy per pick. Empty = this entry is its own ability.
var copy_key: String = ""
## Optional, with copy_key: returns what tells this copy's play apart from
## its other pending copies ("" = plays like them). Read at the order prompt,
## after the trigger's outcome is stamped (an invasion step's crush): copies
## of one key are listed once only while this agrees (a <When Invading> copy
## per zone, hunterdurbin/godzilla-sim-issue-tracker#176).
var copy_variant: Callable
## Non-empty on an ability that "can only activate once per turn"
## ("once_per_turn", EBP05-013): names the (card, ability).
## CheckTiming records it on the master's PlayerState when it plays the entry
## (note_ability_activated); the dispatcher's still_applies gate drops a copy
## whose ability already activated this turn (10.6.3.2).
var once_per_turn_key: String = ""
## The CardEffect method that resolves ("on_enter", "on_revenge", …): the
## ability label of its ability resolution entry (GameLog.ability_resolved).
## An entry that plays two methods names both, joined by
## GameLog.ABILITY_JOIN ("on_crush+on_revenge").
var method: String = ""
## The condition keywords that gated the ability (TriggerMatch.keywords),
## shown on its ability resolution entry.
var keywords: Dictionary = {}
## Game log cause scope (ADR 0007), captured by CheckTiming.submit when the
## entry enters standby: the eid of the action or resolution open then
## (`cause`, -1 = turn level) and of the last entry emitted inside it, the
## one that made it trigger (`from`, -1 = none). The resolution reopens
## `cause`, so the ability is logged inside it.
var cause: int = -1
var from: int = -1
## Whether its own card's play set the ability off (an <Enter>, a strategy
## card's placement text; TriggerDispatcher.trigger_enter): its activation
## flight is marked CardFlight.KEY_BY_PLAY, as that play's Showcase already
## showed the card (hunterdurbin/godzilla-sim-issue-tracker#239 row 24).
var by_play: bool = false


func _init(p_player_id: int, p_card: Dictionary, p_callback: Callable,
		p_still_applies: Callable = Callable()) -> void:
	player_id = p_player_id
	card = p_card
	callback = p_callback
	still_applies = p_still_applies


func applies() -> bool:
	## False when the still_applies gate reports the ability ceased (10.6.3).
	return not still_applies.is_valid() or bool(still_applies.call())

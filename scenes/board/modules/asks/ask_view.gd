class_name AskView
extends RefCounted

## What the board's open ask offers, as a read-only snapshot
## (`BoardAsks.view`, `view_changed`): the controller cursor, the hint bar
## and tests read it instead of a controller's mode flags
## (hunterdurbin/godzilla-sim-issue-tracker#259). A fresh one is made on
## every render; never mutate one.

## The ask open: the prompt's answer kind (`&"opponent_choice"`, …, as
## BoardIntent.prompt names it), a play stage's kind (`&"hand_select"`,
## `&"card_to_zone"`, `&"play_strategy"`, `&"confirm"`), `&"none"` when no
## ask is open.
var kind: StringName = &"none"
## The seat answering.
var chooser: int = -1
## Whose board the offered zones / slots are on (-1: none, or several:
## `lit`).
var board_pid: int = -1
## Whose hand the offered cards are in (-1: none).
var hand_pid: int = -1
## The ask holds `hand_pid`'s hand as it stands: its picks live on those
## card nodes, face up. While it is open GameBoard neither syncs that seat's
## board (which would rebuild the hand under the picks) nor re-flips the
## hands, and a fresh action context from the host closes it as stale. Only
## the hand discard sets it.
var holds_hand: bool = false
## What the player may pick now: the rules' set narrowed by the
## IntentPolicy (hunterdurbin/godzilla-sim-issue-tracker#184). Its meaning
## follows `kind` — seats for `opponent_choice`, 0-based zones for a zone
## prompt.
var offered: Array[int] = []
## What a multi-pick ask has picked so far, in pick order (0-based zones
## for `zones_target`, hand fan slots for `hand_discard`); empty for a
## single-pick ask.
var picked: Array[int] = []
## An ask spanning several boards (a TARGET_BOARD opponent choice): seat →
## the zones (0-based) lit on that board. Empty otherwise.
var lit: Dictionary[int, Array] = {}
## Picks a multi-pick ask requires (exact) or allows at most (`up_to`);
## 0 for a single-pick ask.
var count: int = 0
## "Up to": a multi-pick ask answers with any number of picks up to `count`
## (none declines).
var up_to: bool = false
## An option ask (the choice): its options' texts, untranslated, in the
## engine's order (`offered` holds the indices of those pressable now).
## Empty for every other ask.
var options: Array[String] = []
## The ask may be skipped (Skip / Esc / B answer it with nothing).
var can_skip: bool = false
## The ask must be answered: Esc / B do nothing.
var mandatory: bool = false
## The controller cursor's stops are the ask's own widgets, which stay
## whatever it offers (the choice's option buttons, disabled or not): a
## redraw that changes only `offered` leaves the cursor where it is
## (`keeps_cursor_from`).
var fixed_stops: bool = false
## A click on a zone slot is the ask's gesture (GameBoard routes it to
## BoardInputRouter) instead of opening that zone's stack viewer: the zone
## prompts, whose picks are zone slots. False for every other ask — a hand
## prompt keeps the zone viewer.
var takes_zone_slots: bool = false
## A click on a strategy slot goes to BoardInputRouter instead of opening
## the slot's stack viewer: the strategy target, whose picks are strategy
## slots, and the zone prompts, which take it as no gesture of theirs (the
## click does nothing while they are open).
var takes_strategy_slots: bool = false
## The turn tracker collapses while the ask is open (its panel takes the
## tracker's room): the choice.
var collapses_tracker: bool = false
## The ask is a play stage (PlayStage: the card pick, a slot pick, the End
## Main confirmation), not an engine prompt: Cancel / Esc / B back out of it
## and bring the action buttons back, a prompt opens over it quietly, and a
## fresh action prompt closes it.
var play_stage: bool = false


## Whether this view differs from `other` in `picked` alone — a toggle's
## redraw of the same ask. Compares every script field (a field added later
## counts too); false for a null `other` or an unchanged pick list.
func only_picks_changed_from(other: AskView) -> bool:
	return other != null and other.picked != picked and _same_but(other, [&"picked"])


## Whether a redraw from `other` to this view leaves the controller cursor
## where it is (GameBoard re-announces the ask otherwise, which lands the
## cursor on its first element): a toggle that changed only the picks, or a
## `fixed_stops` ask whose redraw changed at most what it offers (a card
## flight ending, a policy change). False for a null `other`.
func keeps_cursor_from(other: AskView) -> bool:
	if only_picks_changed_from(other):
		return true
	return other != null and fixed_stops and _same_but(other, [&"offered"])


## Whether every script field but `skipped` is equal in `other`.
func _same_but(other: AskView, skipped: Array[StringName]) -> bool:
	for prop in get_property_list():
		var field: StringName = prop.name
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and field not in skipped \
				and get(field) != other.get(field):
			return false
	return true


func _to_string() -> String:
	return "AskView(%s chooser=%d offered=%s)" % [kind, chooser, offered]

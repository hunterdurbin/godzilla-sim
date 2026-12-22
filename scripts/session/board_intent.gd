class_name BoardIntent
extends RefCounted

## What the player asked the board for, in game terms (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#178): "place card X in zone N",
## "end the main phase", "answer the zone choice with 2". Named by seat, card
## instance id and zone — never by screen position or device — so mouse,
## touch, drag, controller and the mobile menu produce the same intent.
## BoardInputRouter is the only place that runs one; an IntentPolicy may
## refuse it first.
##
## Fields a kind does not use keep their unset value (-1, "", &"", null).

## `source` of an offer probe: an intent the board only asks the policy
## about (`BoardInputRouter.allows`) to decide what to light or enable, never
## submits (hunterdurbin/godzilla-sim-issue-tracker#184). Like every source it
## is diagnostic: a policy answers a probe as it would the gesture.
const PROBE := &"probe"

## INSPECT places (`place`): a zone or a strategy slot (`place_index`),
## the discard pile, the monster deck — each on `board_pid`'s board
## (hunterdurbin/godzilla-sim-issue-tracker#279).
const PLACE_ZONE := &"zone"
const PLACE_STRATEGY := &"strategy"
const PLACE_DISCARD := &"discard"
const PLACE_MONSTER_DECK := &"monster_deck"

enum Kind {
	# Staging: a step on the way to a game action or answer; the router hands
	# it to SelectionController's state machine (`stage`), which commits.
	BEGIN_ACTION, ## press an action button (`action`)
	PICK_HAND_CARD, ## pick a hand card (`card_id`) for the pending `action`, or for the hand-card `prompt`; with neither, pick it up to drag (the drop is the PLAY)
	PICK_ZONE, ## pick a zone (`board_pid`, `zone`) for the zone-target `prompt`
	PICK_STRATEGY, ## pick a strategy slot (`board_pid`, `strategy_idx`) for the strategy-target `prompt`, or (`&"play_strategy"`) for the strategy card being played
	TOGGLE_PICK, ## toggle one pick of the multi-pick `prompt`: a hand card (`card_id`) or a zone (`board_pid`, `zone`)
	CANCEL, ## back out of the staged action or the pass confirmation
	BEGIN_END_MAIN, ## End Main pressed with the pass confirmation on
	# Commit: a game action (GLOSSARY) or engine-choice answer; the router
	# hands it to its executor, which sends it through MatchCommands.
	PLAY, ## take `action` with `card_id` (into `zone` for a battle card, strategy zone `strategy_idx` for a strategy card)
	END_MAIN, ## pass the main phase
	ANSWER, ## answer the engine choice `prompt` (`value` / `card_id` / `zone` / `strategy_idx`); `opponent_choice`: `value` = the seat, `zone` = the lit card it was picked on (-1 none)
	CONFIRM_ADVANCE, ## answer the advance confirmation: the engine waits for the player before the game advances (PlayerInput.confirm_step: the draw, the next turn)
	CHOOSE_FIRST_PLAYER, ## the coin-flip winner's choice: `value` = seat going first
	CONCEDE, ## give up the match: `seat` concedes. Never refused — a player can always leave (a lesson hides the button instead)
	# Read-only: looking (zoom, viewers, the log, hand sort). Never refused.
	INSPECT, ## look at `place` (`place_index`) on `board_pid`'s board (LookController): its viewer (`inspect`), or with `zoom` its top card's zoom (`look_zoom`)
	CHROME,
}

var kind: Kind
## The seat taking the intent.
var seat: int = -1
## CardEnums.ActionType of a PLAY / BEGIN_ACTION, else -1.
var action: int = -1
## Card instance id (`EBP04-067_0_3`). Hand indices are resolved from it at
## commit time, so an intent stays valid while the hand fan is re-sorted.
var card_id: String = ""
var zone: int = -1
## Seat whose board `zone` / `strategy_idx` is on.
var board_pid: int = -1
var strategy_idx: int = -1
## ANSWER: the engine choice answered — the MatchCommands `resolve_<prompt>`
## kind (`&"zone_target"`, `&"choice"`, ...). A prompt pick (PICK_* /
## TOGGLE_PICK) names the prompt it picks for the same way.
var prompt: StringName = &""
## INSPECT: the place looked at (a PLACE_* constant), its zone or strategy
## slot (-1 for a pile), and whether its top card is zoomed rather than its
## viewer opened.
var place: StringName = &""
var place_index: int = -1
var zoom: bool = false
## ANSWER / CHOOSE_FIRST_PLAYER payload (a choice index, zone indices, card
## ids, a seat). Gallery-overlay answers carry the card dictionaries the
## engine offered (shapes: EffectUIRouter's header), since only the prompt
## holds the pool their ids would resolve against.
var value: Variant = null
## Diagnostic only — which widget produced it (`&"hand_card"`, `&"pad"`,
## `&"zone_slot"`, ...). Policies never branch on it.
var source: StringName = &""


func _init(intent_kind: Kind = Kind.INSPECT, intent_seat: int = -1, intent_source: StringName = &"") -> void:
	kind = intent_kind
	seat = intent_seat
	source = intent_source


## Game actions and engine-choice answers: the kinds the router executes.
func is_commit() -> bool:
	return kind >= Kind.PLAY and kind <= Kind.CONCEDE


## A PICK_HAND_CARD with no pending action and no prompt: a hand card
## picked up to drag (its drop on a target is the PLAY).
func is_drag_pickup() -> bool:
	return kind == Kind.PICK_HAND_CARD and action < 0 and prompt == &""


func is_read_only() -> bool:
	return kind == Kind.INSPECT or kind == Kind.CHROME


## The kinds no policy may refuse, so the router never asks about them:
## looking (read-only) and conceding.
func is_never_refused() -> bool:
	return is_read_only() or kind == Kind.CONCEDE


## Staging: an action button pressed (Play Battle, Gain Rage, ...).
static func begin_action(begin_seat: int, begin_action_type: CardEnums.ActionType,
		begin_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.BEGIN_ACTION, begin_seat, begin_source)
	intent.action = begin_action_type
	return intent


## Staging: a hand card picked for the pending action (`pick_prompt` = &"")
## or for an engine prompt. `pick_action` is the pending CardEnums.ActionType,
## -1 for a prompt pick (hence int). A drag pickup has neither (-1, &"").
static func pick_hand_card(pick_seat: int, pick_card_id: String, pick_action: int,
		pick_prompt: StringName, pick_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.PICK_HAND_CARD, pick_seat, pick_source)
	intent.card_id = pick_card_id
	intent.action = pick_action
	intent.prompt = pick_prompt
	return intent


## Staging: a zone picked for a single-zone prompt.
static func pick_zone(pick_seat: int, pick_board: int, pick_zone_idx: int,
		pick_prompt: StringName, pick_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.PICK_ZONE, pick_seat, pick_source)
	intent.board_pid = pick_board
	intent.zone = pick_zone_idx
	intent.prompt = pick_prompt
	return intent


## Staging: a strategy slot picked for the strategy-target prompt.
static func pick_strategy(pick_seat: int, pick_board: int, pick_idx: int,
		pick_prompt: StringName, pick_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.PICK_STRATEGY, pick_seat, pick_source)
	intent.board_pid = pick_board
	intent.strategy_idx = pick_idx
	intent.prompt = pick_prompt
	return intent


## Staging: one hand card of a multi-pick hand prompt toggled.
static func toggle_hand_pick(toggle_seat: int, toggle_prompt: StringName, toggle_card_id: String,
		toggle_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.TOGGLE_PICK, toggle_seat, toggle_source)
	intent.prompt = toggle_prompt
	intent.card_id = toggle_card_id
	return intent


## Staging: one zone of a multi-zone prompt toggled.
static func toggle_zone_pick(toggle_seat: int, toggle_prompt: StringName, toggle_board: int,
		toggle_zone: int, toggle_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.TOGGLE_PICK, toggle_seat, toggle_source)
	intent.prompt = toggle_prompt
	intent.board_pid = toggle_board
	intent.zone = toggle_zone
	return intent


## Staging: back out of the staged action or the pass confirmation.
static func cancel(cancel_seat: int, cancel_source: StringName) -> BoardIntent:
	return BoardIntent.new(Kind.CANCEL, cancel_seat, cancel_source)


## Staging: End Main pressed with the pass confirmation on.
static func begin_end_main(begin_seat: int, begin_source: StringName) -> BoardIntent:
	return BoardIntent.new(Kind.BEGIN_END_MAIN, begin_seat, begin_source)


static func play(play_seat: int, play_action: CardEnums.ActionType, play_card_id: String,
		play_zone: int, play_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.PLAY, play_seat, play_source)
	intent.action = play_action
	intent.card_id = play_card_id
	intent.zone = play_zone
	return intent


## Commit: play strategy card `play_card_id` into the seat's strategy zone
## `play_strategy_idx` — the zone the player indicated (rule 10.5.2.1.3,
## hunterdurbin/godzilla-sim-issue-tracker#189).
static func play_strategy(play_seat: int, play_card_id: String, play_strategy_idx: int,
		play_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.PLAY, play_seat, play_source)
	intent.action = CardEnums.ActionType.PLAY_STRATEGY
	intent.card_id = play_card_id
	intent.strategy_idx = play_strategy_idx
	return intent


static func end_main(end_seat: int, end_source: StringName) -> BoardIntent:
	return BoardIntent.new(Kind.END_MAIN, end_seat, end_source)


## An engine-choice answer; set the payload field the prompt uses on the result.
static func answer(answer_seat: int, answer_prompt: StringName, answer_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.ANSWER, answer_seat, answer_source)
	intent.prompt = answer_prompt
	return intent


static func confirm_advance(confirm_seat: int, confirm_source: StringName) -> BoardIntent:
	return BoardIntent.new(Kind.CONFIRM_ADVANCE, confirm_seat, confirm_source)


static func choose_first_player(chooser: int, first_seat: int, choose_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.CHOOSE_FIRST_PLAYER, chooser, choose_source)
	intent.value = first_seat
	return intent


## Read-only: open the viewer of `look_place` (a PLACE_*) on
## `look_board`'s board — `look_index` is its zone or strategy slot, -1 for a
## pile (a slot or pile click, the pad's A).
static func inspect(look_seat: int, look_board: int, look_place: StringName, look_index: int,
		look_source: StringName) -> BoardIntent:
	var intent := BoardIntent.new(Kind.INSPECT, look_seat, look_source)
	intent.board_pid = look_board
	intent.place = look_place
	intent.place_index = look_index
	return intent


## Read-only: zoom the top card of `look_place` on `look_board`'s board (a
## right-click, the pad's Y); arguments as `inspect`.
static func look_zoom(look_seat: int, look_board: int, look_place: StringName, look_index: int,
		look_source: StringName) -> BoardIntent:
	var intent := inspect(look_seat, look_board, look_place, look_index, look_source)
	intent.zoom = true
	return intent


static func concede(loser: int, concede_source: StringName) -> BoardIntent:
	return BoardIntent.new(Kind.CONCEDE, loser, concede_source)


## Whether `other` asks for the same thing: every field equal but the
## source (diagnostic only). BoardInputRouter's pad-A twin guard compares
## commits with it — a new field belongs here too.
func same_request(other: BoardIntent) -> bool:
	return other != null and kind == other.kind and seat == other.seat and action == other.action \
			and card_id == other.card_id and zone == other.zone and board_pid == other.board_pid \
			and strategy_idx == other.strategy_idx and prompt == other.prompt \
			and place == other.place and place_index == other.place_index and zoom == other.zoom \
			and var_to_str(value) == var_to_str(other.value)


func _to_string() -> String:
	return "BoardIntent(%s seat=%d action=%d card=%s zone=%d board=%d strategy=%d prompt=%s place=%s/%d%s value=%s source=%s)" % [
		Kind.keys()[kind], seat, action, card_id, zone, board_pid, strategy_idx, prompt, place, place_index,
		" zoom" if zoom else "", value, source]

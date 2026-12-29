class_name CauseScope
extends RefCounted

## The game log's cause scope (docs/adr/0007; GLOSSARY "Cause"). One per
## match, owned by EffectHandler (`log_scope`) and shared by both log
## emitters: it is the first listener of EffectHandler.log_message and
## TurnManager.log_message and stamps every token in place before anyone
## else sees it:
##   - `eid`   — per-match entry id, increasing in emission order;
##   - `cause` — the `eid` of the open player action or ability resolution
##               (absent at turn level; turn and phase tokens never have one);
##   - `from`  — on an ability resolution entry only: the entry that made the
##               automatic ability trigger (row 2's `⤷ from` caption).
## All three are optional: a token without `cause` sits at depth 0
## (hunterdurbin/godzilla-sim-issue-tracker#123 row 7). The ~50 emit sites
## and the card scripts pass no cause (row 6).
##
## Openers:
##   - a player action: TurnManager brackets it with begin_action /
##     end_action (the action and the check timing after it); the action's
##     own token (ACTION_OPENERS) opens the scope, and it always comes
##     first (hunterdurbin/godzilla-sim-issue-tracker#123 row 27). An
##     action whose cost or placement logs lines before its own line is
##     known (a play cost, Overload at placement, ADR 0001) announces it
##     first (announce_action): the entry's eid is reserved and the
##     announced token is emitted just before the first line inside it, so
##     costs, Overload and replacements nest under it. When no such line
##     came, the action's own line takes the reserved eid as it is emitted
##     (its content final); when one did, the emit site skips its line
##     (action_line_due). A cancelled action gives its eid back
##     (cancel_action). An action that announces nothing and logs a line
##     before its own leaves that line at the outer level, but abilities
##     put in standby before the opener belong to the action
##     (CAUSE_PENDING_ACTION).
##   - an ability resolution: CheckTiming brackets it with open_resolution /
##     close_resolution. Its ability resolution entry (`ability_resolved`)
##     reserves its eid when the resolution starts but is emitted only just
##     before its first child entry — or, when the resolution emitted none,
##     when it ends, marked `declined` (a prompt inside it was skipped:
##     a refused "may", note_declined) or `no_effect` (row 4; also when an
##     optional pick from hidden cards took none,
##     CardMover._note_pick_declined). An Evolve that is not allowed marks its
##     card's entry `blocked` (note_blocked).
##     The log stays append-only and every client sees the final token.
##   - rule actions take the scope of the resolution that just finished
##     (row 5): CheckTiming reopens it with push / pop around them.
##   - an entry whose operation logs lines under it opens their scope on
##     itself (push_last_entry / pop): a replaced destroy's "would be …"
##     entry (row 28), and an effect play that overloads — its line is
##     written before the Overload, which nests under it (pop_to_entry;
##     hunterdurbin/godzilla-sim-issue-tracker#136). So does a deck's
##     shuffle under the line that put cards into it (log_aside).
## A StandbyEntry captures `standby_cause()` and `trigger_entry()` when it
## enters standby (CheckTiming.submit); the resolution reopens that cause.
##
## Folded monster moves (hunterdurbin/godzilla-sim-issue-tracker#123 row 24):
## MonsterMover hands each step to hold_move instead of emitting it. The
## steps of one move that follow each other in the log become one
## `monster_moved` entry with every step in its `steps`. The entry is
## stamped when its first step is held, so an ability a later step triggers
## still names it (trigger_entry), and it is emitted when the move ends
## (end_move) or just before any other entry — a crush between two steps
## ends it there, and the steps after the crush start a new entry. The log
## stays append-only and in eid order.
##
## Every log line comes from the engine itself (GameEvents notifications
## are not turned into lines anywhere else: the crush, counter and
## reshuffle lines are the engine's too, hunterdurbin/godzilla-sim-issue-tracker#123
## row 20), so every listener — board, replay recorder, dedicated server,
## sim — sees the same stamped token.
##
## Public cards in flight (hunterdurbin/godzilla-sim-issue-tracker#123 row 16):
## a card an effect revealed (5.10.1) or took out of a public area is in the
## public state while the effect goes on, so the line that moves it on names
## it. note_public records such cards in the innermost open scope; they
## return to their own visibility (5.10.1.1) when they move on
## (forget_public) or when that scope closes. CardMover asks is_public to
## decide whether a hidden → hidden move is named or only counted.

const KEY_EID := "eid"
const KEY_CAUSE := "cause"
const KEY_FROM := "from"
const KEY_RESULT := "result"
const RESULT_DECLINED := "declined"
const RESULT_NO_EFFECT := "no_effect"
const RESULT_BLOCKED := "blocked"

## Token types that open a player action's scope (hunterdurbin/godzilla-sim-issue-tracker#123 row 1: play battle /
## strategy / monster, Gain Rage, invade, counter, pass).
const ACTION_OPENERS: Dictionary[String, bool] = {
	"played_battle": true, "played_strategy": true, "played_monster": true,
	"burst_played": true, "gained_rage": true, "invaded": true,
	"invade1_blocked": true, "player_pass": true, "counter_succeeded": true,
	"counter_failed": true, "counter_immunity": true, "counter_prevented": true,
}
## Token types always at depth 0.
const TURN_LEVEL: Dictionary[String, bool] = {"turn_start": true, "phase_start": true, "turn_end": true}
## standby_cause() of an ability that entered standby during a player action
## before its opener line (a cost discard): the action, once it opens.
const CAUSE_PENDING_ACTION := -3

## Emits a pending ability resolution entry (EffectHandler.log_message.emit).
var emit_entry: Callable = Callable()
## Stamps the places of the cards a new token names (LogPlaces.stamp,
## hunterdurbin/godzilla-sim-issue-tracker#131); called before the token takes its eid, so before
## any pending entry it flushes. Unset (a bare scope in a test): no places.
var stamp_places: Callable = Callable()


## One open scope.
class Frame:
	extends RefCounted
	var eid: int
	## The pending ability resolution entry ({} for an action or a reopened
	## scope); emitted (flushed) before its first child or at close.
	var resolution_entry: Dictionary = {}
	var flushed: bool = true
	## A prompt was declined while this resolution was innermost.
	var declined: bool = false
	## Instance ids of the cards note_public recorded in this scope.
	var public_ids: Dictionary[String, bool] = {}
	## An announced action entry (announce_action) that still stands for the
	## action's own line: cleared once that line is emitted or skipped. Its
	## places are stamped when it is emitted (its card moves between the
	## announcement and the first child).
	var announced: bool = false

	func _init(p_eid: int) -> void:
		eid = p_eid


var _next_eid: int = 0
var _last_eid: int = -1
var _frames: Array[Frame] = []
## True between begin_action and the action's opener token.
var _action_armed: bool = false
## The open action's frame (null when none, or not opened yet).
var _action_frame: Frame = null
## The first eid taken after begin_action (trigger_entry while armed).
var _action_start_eid: int = 0
## note_public's cards while no scope is open (until the next turn).
var _turn_public_ids: Dictionary[String, bool] = {}
## The monster move hold_move is folding ({} when none): stamped, not yet
## emitted.
var _held_move: Dictionary = {}


func teardown() -> void:
	emit_entry = Callable()
	stamp_places = Callable()
	_frames.clear()
	_action_frame = null
	_held_move = {}


func reset() -> void:
	## A new turn: nothing is open.
	_emit_held_move()
	_frames.clear()
	_action_armed = false
	_action_frame = null
	_turn_public_ids.clear()


## The eid entries emitted now belong to (-1 = turn level).
func current_cause() -> int:
	return _frames[-1].eid if not _frames.is_empty() else -1


## The cause an ability entering standby now captures: current_cause(), or
## CAUSE_PENDING_ACTION inside a player action whose line is not out yet.
func standby_cause() -> int:
	return CAUSE_PENDING_ACTION if _action_armed else current_cause()


## The entry that made an ability trigger now: the last entry emitted inside
## the open scope or the armed action (-1 when none was, or at turn level).
func trigger_entry() -> int:
	if _action_armed:
		return _last_eid if _last_eid >= _action_start_eid else -1
	var cause := current_cause()
	return _last_eid if cause >= 0 and _last_eid > cause else -1


# --- Stamping ----------------------------------------------------------------

func on_entry(token: Dictionary) -> void:
	## Stamp a token emitted on a log_message signal (connected first).
	## Already-stamped tokens (a flushed resolution entry) pass through.
	if token.has(KEY_EID):
		return
	_stamp_new(token)


func _stamp_new(token: Dictionary) -> void:
	var type := str(token.get("type", ""))
	if _claims_announced_action(token, type):
		return
	# Emit what is pending (an announced action's places are stamped as it
	# goes) before this token's places are stamped.
	_flush()
	if stamp_places.is_valid():
		stamp_places.call(token)
	_stamp_eid(token, not TURN_LEVEL.has(type))
	if TURN_LEVEL.has(type):
		return
	if _action_armed and ACTION_OPENERS.has(type) and not bool(token.get(GameLog.KEY_BY_EFFECT, false)):
		_action_armed = false
		_action_frame = Frame.new(int(token[KEY_EID]))
		_frames.append(_action_frame)


func _stamp_eid(token: Dictionary, with_cause: bool) -> void:
	## Emit what is pending, then give `token` the next eid and, `with_cause`,
	## the open scope's cause.
	_flush()
	var eid := _take_eid()
	token[KEY_EID] = eid
	_last_eid = eid
	var cause := current_cause()
	if with_cause and cause >= 0:
		token[KEY_CAUSE] = cause


func _take_eid() -> int:
	var eid := _next_eid
	_next_eid += 1
	return eid


func _flush() -> void:
	## Emit the held move, then every pending ability resolution entry,
	## outermost first: an entry is about to be emitted inside them.
	_emit_held_move()
	for frame in _frames:
		if frame.flushed:
			continue
		frame.flushed = true
		_last_eid = frame.eid
		if frame.announced and stamp_places.is_valid():
			stamp_places.call(frame.resolution_entry)
		if emit_entry.is_valid():
			emit_entry.call(frame.resolution_entry)


# --- Folded monster moves ----------------------------------------------------

func hold_move(step: Dictionary) -> void:
	## One step of a monster move (an unstamped GameLog.monster_moved token).
	## It joins the held entry when it carries on from it, else it becomes
	## the held entry, stamped now.
	if _continues_held_move(step):
		var steps: Array = _held_move.get(GameLog.KEY_STEPS, [])
		if steps.is_empty():
			steps.append([int(_held_move["from_zone"]), int(_held_move["to_zone"])])
		steps.append([int(step["from_zone"]), int(step["to_zone"])])
		_held_move[GameLog.KEY_STEPS] = steps
		_held_move["to_zone"] = int(step["to_zone"])
		return
	_stamp_eid(step, true)
	_held_move = step


func end_move() -> void:
	## The move finished: emit its entry.
	_emit_held_move()


func _continues_held_move(step: Dictionary) -> bool:
	return not _held_move.is_empty() \
			and int(_held_move["player_id"]) == int(step["player_id"]) \
			and int(_held_move["to_zone"]) == int(step["from_zone"]) \
			and int(_held_move.get(KEY_CAUSE, -1)) == current_cause()


func _emit_held_move() -> void:
	if _held_move.is_empty():
		return
	var token := _held_move
	_held_move = {}
	if emit_entry.is_valid():
		emit_entry.call(token)


# --- Player actions ----------------------------------------------------------

func begin_action() -> void:
	## A player action starts: its own token (ACTION_OPENERS) opens the scope.
	_action_armed = true
	_action_start_eid = _next_eid


func announce_action(token: Dictionary) -> void:
	## The action begin_action started is `token` (an unstamped
	## ACTION_OPENERS token, its content as known now). Its entry's eid is
	## reserved and the scope opens on it; the token is emitted just before
	## the first line inside the action — unless the action's own line comes
	## first and takes the eid (_claims_announced_action). Outside
	## begin_action (an action run on its own, in a test) it does nothing.
	if not _action_armed:
		return
	_emit_held_move()
	_action_armed = false
	var eid := _take_eid()
	token[KEY_EID] = eid
	_action_frame = Frame.new(eid)
	_action_frame.resolution_entry = token
	_action_frame.flushed = false
	_action_frame.announced = true
	_frames.append(_action_frame)


func action_line_due() -> bool:
	## Whether the emit site of the action's own line still has to
	## emit it: false when the announced entry is out already (a line inside
	## the action came first). Then the announced entry stands for that line
	## from here on: an ability the action triggers now (a played card's
	## <Enter>) has the action as its cause and no other entry as its
	## trigger (trigger_entry), as when its line had just been emitted.
	if _action_frame == null or not _action_frame.announced or not _action_frame.flushed:
		return true
	_action_frame.announced = false
	_last_eid = _action_frame.eid
	return false


func cancel_action() -> void:
	## The announced action was called off before anything was logged inside
	## it (a declined play cost): drop its entry and give its eid back, so the
	## next entry takes it. Re-arms the action (its cancel line sits at the
	## outer level). An entry already out stays.
	if _action_frame == null or _action_frame.flushed:
		return
	_frames.erase(_action_frame)
	if _next_eid == _action_frame.eid + 1:
		_next_eid = _action_frame.eid
	_action_frame = null
	_action_armed = true


func _claims_announced_action(token: Dictionary, type: String) -> bool:
	## The action's own line arrives while its announced entry is still
	## pending: it becomes that entry, with the reserved eid. Returns whether
	## it did.
	if _action_frame == null or _action_frame.flushed or not _action_frame.announced \
			or not ACTION_OPENERS.has(type) or bool(token.get(GameLog.KEY_BY_EFFECT, false)):
		return false
	_emit_held_move()
	if stamp_places.is_valid():
		stamp_places.call(token)
	token[KEY_EID] = _action_frame.eid
	_last_eid = _action_frame.eid
	_action_frame.flushed = true
	_action_frame.announced = false
	_action_frame.resolution_entry = {}
	return true


func end_action() -> void:
	## The action and the check timing after it finished: close its scope.
	## An announced entry nothing emitted yet is emitted now.
	_action_armed = false
	if _action_frame == null:
		return
	if not _action_frame.flushed:
		_flush()
	var at := _frames.find(_action_frame)
	if at >= 0:
		_frames.resize(at)
	_action_frame = null


# --- Ability resolutions -----------------------------------------------------

func open_resolution(entry: Dictionary, cause: int, from: int) -> int:
	## An ability starts resolving. `entry` is its unstamped
	## GameLog.ability_resolved token; `cause` the scope it belongs in (the
	## one its standby entry captured, or current_cause() for one resolved on
	## the spot), `from` the entry that triggered it (-1 = none). Returns
	## the entry's eid.
	if cause == CAUSE_PENDING_ACTION:
		cause = _action_frame.eid if _action_frame != null else -1
	if stamp_places.is_valid():
		stamp_places.call(entry) # the Source card where it starts resolving
	_emit_held_move()
	var eid := _take_eid()
	entry[KEY_EID] = eid
	if cause >= 0:
		entry[KEY_CAUSE] = cause
	if from >= 0:
		entry[KEY_FROM] = from
	var frame := Frame.new(eid)
	frame.resolution_entry = entry
	frame.flushed = false
	_frames.append(frame)
	return eid


func close_resolution(eid: int, drop_if_empty: bool = false) -> void:
	## The resolution `eid` finished. With no child entry its ability
	## resolution entry is emitted now, `declined` or `no_effect` — or,
	## with `drop_if_empty` and nothing declined, not at all: a replacement
	## effect whose condition was not met did not resolve (apply_rage_reset).
	var at := -1
	for i in range(_frames.size() - 1, -1, -1):
		if _frames[i].eid == eid:
			at = i
			break
	if at < 0:
		return
	var frame := _frames[at]
	if not frame.flushed and not (drop_if_empty and not frame.declined):
		frame.resolution_entry[KEY_RESULT] = RESULT_DECLINED if frame.declined else RESULT_NO_EFFECT
		_frames.resize(at + 1)
		_flush()
	_frames.resize(at)


func note_declined() -> void:
	## A player declined an optional prompt ("may": No, skip, none chosen)
	## inside the innermost resolution. The prompt primitives call it, but not
	## for a pick from hidden cards (CardMover._note_pick_declined;
	## hunterdurbin/godzilla-sim-issue-tracker#436).
	if not _frames.is_empty() and not _frames[-1].resolution_entry.is_empty():
		_frames[-1].declined = true


func note_blocked(entry: Dictionary) -> void:
	## An Evolve is not allowed. `entry` is the unstamped
	## GameLog.ability_resolved token of the card that can't evolve. When the
	## innermost resolution is that card's own and has logged nothing yet, its
	## entry is emitted now as `blocked`; else (an effect told the card to
	## evolve) `entry` is, inside the open scope.
	if not _frames.is_empty() and not _frames[-1].flushed:
		var own := _frames[-1].resolution_entry
		if own.get("type") == entry["type"] and own.get("card_id") == entry["card_id"]:
			own[KEY_RESULT] = RESULT_BLOCKED
			_flush()
			return
	entry[KEY_RESULT] = RESULT_BLOCKED
	if emit_entry.is_valid():
		emit_entry.call(entry)


# --- Reopened scopes (rule actions) -----------------------------------------

func push(eid: int) -> void:
	## Reopen the scope `eid` (rule actions after the resolution `eid`).
	_frames.append(Frame.new(eid))


func push_last_entry() -> int:
	## Open the scope of the entry just emitted (a replaced destroy's "would
	## be …" entry, hunterdurbin/godzilla-sim-issue-tracker#123 row 28) and
	## return its eid for pop.
	push(_last_eid)
	return _last_eid


func pop(eid: int) -> void:
	## Close the scope push(eid) reopened.
	if not _frames.is_empty() and _frames[-1].eid == eid and _frames[-1].resolution_entry.is_empty():
		_frames.pop_back()


func pop_to_entry(eid: int) -> void:
	## Close the scope push_last_entry opened on entry `eid` and make that
	## entry the last one again: an ability triggered from here on was
	## triggered by it, not by the lines inside it (an effect play's
	## <Enter> after its Overload, EnterZone.enter).
	pop(eid)
	_last_eid = eid


func log_aside(token: Dictionary, under_last_entry: bool) -> void:
	## Emit `token`, a line about the entry just emitted (`under_last_entry`:
	## one level below it, else beside it) that triggers nothing: that entry
	## stays the last one, which an ability triggered from here on names
	## (trigger_entry). A deck's shuffle.
	var last := _last_eid
	if under_last_entry:
		push(last)
	if emit_entry.is_valid():
		emit_entry.call(token)
	if under_last_entry:
		pop(last)
	_last_eid = last


# --- Public cards in flight --------------------------------------------------

func note_public(cards: Array[Dictionary]) -> void:
	## `cards` are in the public state for the rest of the innermost open
	## scope: an effect revealed them (5.10.1) or took them out of a public
	## area.
	var ids: Dictionary[String, bool] = _frames[-1].public_ids if not _frames.is_empty() else _turn_public_ids
	for card: Dictionary in cards:
		ids[str(card.get("id", ""))] = true


func is_public(card: Dictionary) -> bool:
	## Whether note_public recorded `card` in a scope still open.
	var id := str(card.get("id", ""))
	if _turn_public_ids.has(id):
		return true
	for frame in _frames:
		if frame.public_ids.has(id):
			return true
	return false


func forget_public(card: Dictionary) -> void:
	## `card` moved on: it returns to its own visibility (5.10.1.1).
	var id := str(card.get("id", ""))
	_turn_public_ids.erase(id)
	for frame in _frames:
		frame.public_ids.erase(id)

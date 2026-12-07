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
##     own token (ACTION_OPENERS) opens the scope. Tokens before it (a play
##     cost) stay at the level they were emitted at.
##   - an ability resolution: CheckTiming brackets it with open_resolution /
##     close_resolution. Its ability resolution entry (`ability_resolved`)
##     reserves its eid when the resolution starts but is emitted only just
##     before its first child entry — or, when the resolution emitted none,
##     when it ends, marked `declined` (a prompt inside it was skipped:
##     a refused "may", note_declined) or `no_effect` (row 4). The log
##     stays append-only and every client sees the final token.
##   - rule actions take the scope of the resolution that just finished
##     (row 5): CheckTiming reopens it with push / pop around them.
## A StandbyEntry captures `current_cause()` and `trigger_entry()` when it
## enters standby (CheckTiming.submit); the resolution reopens that cause.
##
## Tokens other code builds from a GameEvents notification (the board's and
## the replay recorder's crush / counter lines) go through `stamp`: the board
## and the recorder each build their own copy of one entry, so consecutive
## equal copies share one stamp.

const KEY_EID := "eid"
const KEY_CAUSE := "cause"
const KEY_FROM := "from"
const KEY_RESULT := "result"
const RESULT_DECLINED := "declined"
const RESULT_NO_EFFECT := "no_effect"

## Token types that open a player action's scope (hunterdurbin/godzilla-sim-issue-tracker#123 row 1: play battle /
## strategy / monster, Gain Rage, invade, counter, pass).
const ACTION_OPENERS: Dictionary[String, bool] = {
	"played_battle": true, "played_strategy": true, "played_monster": true,
	"burst_played": true, "gained_rage": true, "invaded": true,
	"invade1_blocked": true, "player_pass": true, "counter_succeeded": true,
	"counter_failed": true, "counter_immunity": true, "counter_prevented": true,
}
## Token types always at depth 0.
const TURN_LEVEL: Dictionary[String, bool] = {"turn_start": true, "phase_start": true}

## Emits a pending ability resolution entry (EffectHandler.log_message.emit).
var emit_entry: Callable = Callable()


## One open scope.
class Frame:
	extends RefCounted
	var eid: int
	## The pending ability resolution entry ({} for an action or a reopened
	## scope); emitted (flushed) before its first child or at close.
	var header: Dictionary = {}
	var flushed: bool = true
	## A prompt was declined while this resolution was innermost.
	var declined: bool = false

	func _init(p_eid: int) -> void:
		eid = p_eid


var _next_eid: int = 0
var _last_eid: int = -1
var _frames: Array[Frame] = []
## True between begin_action and the action's opener token.
var _action_armed: bool = false
## The open action's frame (null when none, or not opened yet).
var _action_frame: Frame = null
## The last token stamped through `stamp` (stamp fields stripped) and its
## stamp; cleared by any other entry.
var _last_copy: Dictionary = {}
var _last_copy_stamp: Dictionary = {}


func teardown() -> void:
	emit_entry = Callable()
	_frames.clear()
	_action_frame = null


func reset() -> void:
	## A new turn: nothing is open.
	_frames.clear()
	_action_armed = false
	_action_frame = null


## The eid entries emitted now belong to (-1 = turn level).
func current_cause() -> int:
	return _frames[-1].eid if not _frames.is_empty() else -1


## The entry that made an ability trigger now: the last entry emitted inside
## the open scope (-1 when none was, or at turn level).
func trigger_entry() -> int:
	var cause := current_cause()
	return _last_eid if cause >= 0 and _last_eid > cause else -1


# --- Stamping ----------------------------------------------------------------

func on_entry(token: Dictionary) -> void:
	## Stamp a token emitted on a log_message signal (connected first).
	## Already-stamped tokens (a flushed resolution entry) pass through.
	if token.has(KEY_EID):
		return
	_last_copy = {}
	_stamp_new(token)


func stamp(token: Dictionary) -> Dictionary:
	## Stamp a token built outside the log_message signals from a GameEvents
	## notification and return it. A copy equal to the previous `stamp`
	## token, with no entry in between, is the same entry: same stamp.
	if token.has(KEY_EID):
		return token
	if not _last_copy.is_empty() and _last_copy == token:
		token.merge(_last_copy_stamp, true)
		return token
	var content := token.duplicate()
	_stamp_new(token)
	_last_copy = content
	_last_copy_stamp = {}
	for key: String in [KEY_EID, KEY_CAUSE]:
		if token.has(key):
			_last_copy_stamp[key] = token[key]
	return token


func _stamp_new(token: Dictionary) -> void:
	var type := str(token.get("type", ""))
	_flush()
	var eid := _take_eid()
	token[KEY_EID] = eid
	_last_eid = eid
	if TURN_LEVEL.has(type):
		return
	var cause := current_cause()
	if cause >= 0:
		token[KEY_CAUSE] = cause
	if _action_armed and ACTION_OPENERS.has(type):
		_action_armed = false
		_action_frame = Frame.new(eid)
		_frames.append(_action_frame)


func _take_eid() -> int:
	var eid := _next_eid
	_next_eid += 1
	return eid


func _flush() -> void:
	## Emit every pending ability resolution entry, outermost first: an entry
	## is about to be emitted inside them.
	for frame in _frames:
		if frame.flushed:
			continue
		frame.flushed = true
		_last_eid = frame.eid
		if emit_entry.is_valid():
			emit_entry.call(frame.header)


# --- Player actions ----------------------------------------------------------

func begin_action() -> void:
	## A player action starts: its own token (ACTION_OPENERS) opens the scope.
	_action_armed = true


func end_action() -> void:
	## The action and the check timing after it finished: close its scope.
	_action_armed = false
	if _action_frame == null:
		return
	var at := _frames.find(_action_frame)
	if at >= 0:
		_frames.resize(at)
	_action_frame = null


# --- Ability resolutions -----------------------------------------------------

func open_resolution(header: Dictionary, cause: int, from: int) -> int:
	## An ability starts resolving. `header` is its unstamped
	## GameLog.ability_resolved token; `cause` the scope it belongs in (the
	## one its standby entry captured, or current_cause() for one resolved on
	## the spot), `from` the entry that triggered it (-1 = none). Returns
	## the entry's eid.
	var eid := _take_eid()
	header[KEY_EID] = eid
	if cause >= 0:
		header[KEY_CAUSE] = cause
	if from >= 0:
		header[KEY_FROM] = from
	var frame := Frame.new(eid)
	frame.header = header
	frame.flushed = false
	_frames.append(frame)
	return eid


func close_resolution(eid: int) -> void:
	## The resolution `eid` finished. With no child entry its ability
	## resolution entry is emitted now, `declined` or `no_effect`.
	var at := -1
	for i in range(_frames.size() - 1, -1, -1):
		if _frames[i].eid == eid:
			at = i
			break
	if at < 0:
		return
	var frame := _frames[at]
	if not frame.flushed:
		frame.header[KEY_RESULT] = RESULT_DECLINED if frame.declined else RESULT_NO_EFFECT
		_frames.resize(at + 1)
		_flush()
	_frames.resize(at)


func note_declined() -> void:
	## A player declined an optional prompt ("may": No, skip, none chosen)
	## inside the innermost resolution. The prompt primitives call it.
	if not _frames.is_empty() and not _frames[-1].header.is_empty():
		_frames[-1].declined = true


# --- Reopened scopes (rule actions) -----------------------------------------

func push(eid: int) -> void:
	## Reopen the scope `eid` (rule actions after the resolution `eid`).
	_frames.append(Frame.new(eid))


func pop(eid: int) -> void:
	## Close the scope push(eid) reopened.
	if not _frames.is_empty() and _frames[-1].eid == eid and _frames[-1].header.is_empty():
		_frames.pop_back()

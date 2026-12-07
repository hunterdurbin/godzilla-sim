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
##     own token (ACTION_OPENERS) opens the scope. Lines before it (a play or
##     invasion cost) stay at the level they were emitted at, but abilities
##     they put in standby belong to the action (CAUSE_PENDING_ACTION).
##   - an ability resolution: CheckTiming brackets it with open_resolution /
##     close_resolution. Its ability resolution entry (`ability_resolved`)
##     reserves its eid when the resolution starts but is emitted only just
##     before its first child entry — or, when the resolution emitted none,
##     when it ends, marked `declined` (a prompt inside it was skipped:
##     a refused "may", note_declined) or `no_effect` (row 4). The log
##     stays append-only and every client sees the final token.
##   - rule actions take the scope of the resolution that just finished
##     (row 5): CheckTiming reopens it with push / pop around them.
## A StandbyEntry captures `standby_cause()` and `trigger_entry()` when it
## enters standby (CheckTiming.submit); the resolution reopens that cause.
##
## Tokens other code builds from a GameEvents notification (the board's
## crush and reshuffle lines, the board's and replay recorder's counter
## lines) go through `stamp`. The counter line is announced by the engine
## (`reserve_entry`, CounterResolver) just before its notification, so the
## counter action opens even where nothing builds the line (sim, dedicated
## server) and the board's and recorder's copies share the reserved stamp.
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
## standby_cause() of an ability that entered standby during a player action
## before its opener line (a cost discard): the action, once it opens.
const CAUSE_PENDING_ACTION := -3

## Emits a pending ability resolution entry (EffectHandler.log_message.emit).
var emit_entry: Callable = Callable()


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
## The entry reserve_entry announced ({type, eid, cause}; {} = none): the
## `stamp` copies of that type get its stamp. Cleared by any other entry.
var _reserved: Dictionary = {}
## note_public's cards while no scope is open (until the next turn).
var _turn_public_ids: Dictionary[String, bool] = {}


func teardown() -> void:
	emit_entry = Callable()
	_frames.clear()
	_action_frame = null


func reset() -> void:
	## A new turn: nothing is open.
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
	_reserved = {}
	_stamp_new(token)


func stamp(token: Dictionary) -> Dictionary:
	## Stamp a token built outside the log_message signals from a GameEvents
	## notification and return it. A copy of the entry reserve_entry just
	## announced gets its stamp.
	if token.has(KEY_EID):
		return token
	if not _reserved.is_empty() and str(token.get("type", "")) == _reserved["type"]:
		token[KEY_EID] = _reserved["eid"]
		if int(_reserved["cause"]) >= 0:
			token[KEY_CAUSE] = _reserved["cause"]
		return token
	_reserved = {}
	_stamp_new(token)
	return token


func reserve_entry(type: String) -> void:
	## The engine announces an entry of `type` that only other code builds
	## (from the GameEvents notification it is about to send): take its eid,
	## open the action it is the line of, and stamp its `stamp` copies.
	var token := {"type": type}
	_stamp_new(token)
	_reserved = {"type": type, "eid": token[KEY_EID], "cause": int(token.get(KEY_CAUSE, -1))}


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
			emit_entry.call(frame.resolution_entry)


# --- Player actions ----------------------------------------------------------

func begin_action() -> void:
	## A player action starts: its own token (ACTION_OPENERS) opens the scope.
	_action_armed = true
	_action_start_eid = _next_eid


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

func open_resolution(entry: Dictionary, cause: int, from: int) -> int:
	## An ability starts resolving. `entry` is its unstamped
	## GameLog.ability_resolved token; `cause` the scope it belongs in (the
	## one its standby entry captured, or current_cause() for one resolved on
	## the spot), `from` the entry that triggered it (-1 = none). Returns
	## the entry's eid.
	if cause == CAUSE_PENDING_ACTION:
		cause = _action_frame.eid if _action_frame != null else -1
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
		frame.resolution_entry[KEY_RESULT] = RESULT_DECLINED if frame.declined else RESULT_NO_EFFECT
		_frames.resize(at + 1)
		_flush()
	_frames.resize(at)


func note_declined() -> void:
	## A player declined an optional prompt ("may": No, skip, none chosen)
	## inside the innermost resolution. The prompt primitives call it.
	if not _frames.is_empty() and not _frames[-1].resolution_entry.is_empty():
		_frames[-1].declined = true


# --- Reopened scopes (rule actions) -----------------------------------------

func push(eid: int) -> void:
	## Reopen the scope `eid` (rule actions after the resolution `eid`).
	_frames.append(Frame.new(eid))


func pop(eid: int) -> void:
	## Close the scope push(eid) reopened.
	if not _frames.is_empty() and _frames[-1].eid == eid and _frames[-1].resolution_entry.is_empty():
		_frames.pop_back()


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

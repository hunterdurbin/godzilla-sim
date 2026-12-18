class_name TableView
extends RefCounted

## The Table and its seats, as the board asks about them (GLOSSARY: Table,
## Scripted seat; maintainability T3,
## hunterdurbin/godzilla-sim-issue-tracker#263): which Table this is, how
## each seat is filled, whose side this screen watches from. Owned by
## GameSession as `table`; the board and its modules read it instead of
## seat flags on the board.
##
## Two inputs, kept apart:
## - **Seat geometry** (the Table, the seats, their order, isolation) is read
##   from the GameState on every call, never copied (presentation → session
##   → core). With no GameState (a client: it has none until online All
##   Together, hunterdurbin/godzilla-sim-issue-tracker#236) it assumes
##   Head-to-head, one seat per fill.
## - **Fills** (how each seat is filled) and the viewer come from
##   SeatFillPolicy, the only code that reads NetworkManager / SessionConfig
##   for them; `bind` installs them. for_fills builds a view directly, for
##   tests and the replay viewer.
##
## Calls before binding return -1 / [] / false, with no error.
##
## A Spectator (GLOSSARY) is planned for, not built: their screen has a
## viewer() but no seat of its own (no fill is LOCAL), so acting_seat() is -1
## and every seat is_remote.

## How a seat is filled. Hotseat = two LOCAL seats; a lobby bot (Play vs Bot
## While You Wait) = a tag on a BOT fill (is_lobby_bot).
enum SeatKind { LOCAL, REMOTE, BOT, SCRIPTED }
## How a rematch starts once the match is over: not at all (a lesson, a
## screen with no seat), at once (every seat here or automated), or once
## every player has asked for one (GLOSSARY: Rematch; a remote seat).
enum Rematch { NONE, IMMEDIATE, NEGOTIATED }

## Only when the Table, a seat's kind or the viewer actually changed: a
## `bind` or `refresh` that changes nothing stays silent.
signal changed

const _KEY_KIND := "kind"
const _KEY_LOBBY := "lobby_bot"

## Returns the GameState seat geometry is read from, or null.
var _state_source: Callable
## One normalized fill per seat: {kind: SeatKind, lobby_bot: bool}.
var _fills: Array[Dictionary] = []
var _viewer: int = -1
var _bound: bool = false
## What `changed` compares against: the last-announced table, fills and viewer.
var _last_snapshot: Array = []


func _init(state_source: Callable = Callable()) -> void:
	_state_source = state_source


## A view over `state` with these fills (one per seat: a SeatKind, or a
## fill() Dictionary) watched from `viewer`. Tests and the replay viewer.
## `state` may be null: Head-to-head is assumed, as on a client.
static func for_fills(state: GameState, fills: Array, viewer_seat: int) -> TableView:
	var view := TableView.new(func() -> GameState: return state)
	view.bind(fills, viewer_seat)
	return view


## One seat's fill: its kind, and for a BOT the lobby-bot tag.
static func fill(seat_kind: SeatKind, lobby_bot: bool = false) -> Dictionary:
	return {_KEY_KIND: seat_kind, _KEY_LOBBY: lobby_bot and seat_kind == SeatKind.BOT}


## Install the seat fills and the viewer (SeatFillPolicy builds them).
## Emits `changed` when that changes what the view answers.
func bind(fills: Array, viewer_seat: int) -> void:
	_fills.clear()
	for entry: Variant in fills:
		if entry is Dictionary:
			var d: Dictionary = entry
			_fills.append(fill(int(d.get(_KEY_KIND, SeatKind.REMOTE)) as SeatKind, bool(d.get(_KEY_LOBBY, false))))
		else:
			_fills.append(fill(int(entry) as SeatKind))
	_viewer = viewer_seat
	_bound = true
	refresh()


## Re-read the GameState's Table (a new match, a rematch) and emit `changed`
## if it, a seat's kind or the viewer differs from what was last announced.
func refresh() -> void:
	var snapshot: Array = [table(), seat_count(), _viewer, _fills.duplicate(true)]
	if snapshot == _last_snapshot:
		return
	_last_snapshot = snapshot
	changed.emit()


## The seat this screen watches from (a Spectator has no seat of their own).
func viewer() -> int:
	return _viewer if _bound else -1


## The seat the pad drives: the viewer, or the turn seat in hotseat; -1 for
## a Spectator (and the dedicated server).
func acting_seat() -> int:
	if not _is_local(_viewer):
		return -1
	if _local_seat_count() < 2:
		return _viewer
	var state := _state()
	if state == null or not _is_local(state.current_player_id):
		return _viewer
	return state.current_player_id


## `seat`'s opponents, clockwise from its left, less the isolated players
## (GameState.get_opponents); never contains `seat`.
func opponents_of(seat: int = viewer()) -> Array[int]:
	var out: Array[int] = []
	if not _has_seat(seat):
		return out
	var state := _state()
	if state != null:
		for player in state.get_opponents(seat):
			out.append(player.player_id)
		return out
	for offset in range(1, seat_count()):
		out.append((seat + offset) % seat_count())
	return out


## Whether `seat`'s engine choices open on another screen.
func is_remote(seat: int) -> bool:
	return _has_seat(seat) and kind(seat) == SeatKind.REMOTE


## Whether any seat's engine choices open on another screen.
func has_remote_seats() -> bool:
	for seat in range(seat_count()):
		if is_remote(seat):
			return true
	return false


## Whether this screen may show `seat`'s hand: a seat played here. (Whether a
## Spectator sees hidden cards is a rules decision for later; it lives here.)
func shows_hand(seat: int) -> bool:
	return _is_local(seat)


## How `seat` is filled. A seat with no fill (before binding, out of range)
## is REMOTE: nobody at this screen plays it.
func kind(seat: int) -> SeatKind:
	if seat < 0 or seat >= _fills.size():
		return SeatKind.REMOTE
	return _fills[seat][_KEY_KIND]


## A tutorial lesson: a seat is played by the lesson script.
func is_lesson() -> bool:
	return _any_kind(SeatKind.SCRIPTED)


## Play vs Bot While You Wait: the bot fills in while a lobby stays open
## behind the match (the lobby-bot tag on a BOT fill).
func is_lobby_bot() -> bool:
	for f in _fills:
		if f[_KEY_LOBBY]:
			return true
	return false


## How a rematch starts once this match is over.
func rematch() -> Rematch:
	if not _bound or is_lesson() or not _is_local(_viewer):
		return Rematch.NONE
	return Rematch.NEGOTIATED if has_remote_seats() else Rematch.IMMEDIATE


## Which Table the match seats: the GameState's, else Head-to-head.
func table() -> GameState.Table:
	var state := _state()
	return state.table if state != null else GameState.Table.HEAD_TO_HEAD


## How many seats the Table has: the GameState's, else one per fill.
func seat_count() -> int:
	var state := _state()
	return state.seat_count() if state != null else _fills.size()


func _state() -> GameState:
	if not _bound or not _state_source.is_valid():
		return null
	return _state_source.call()


func _has_seat(seat: int) -> bool:
	return _bound and seat >= 0 and seat < seat_count()


func _is_local(seat: int) -> bool:
	return _has_seat(seat) and seat < _fills.size() and kind(seat) == SeatKind.LOCAL


func _local_seat_count() -> int:
	var n := 0
	for seat in range(_fills.size()):
		if _is_local(seat):
			n += 1
	return n


func _any_kind(seat_kind: SeatKind) -> bool:
	for f in _fills:
		if f[_KEY_KIND] == seat_kind:
			return true
	return false

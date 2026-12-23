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
## Calls before binding return -1 / [] / false, with no error. A seat of the
## Table with no fill is a SeatFillPolicy bug: kind() reports it
## (push_error) and answers UNFILLED_KIND, never REMOTE, so a local game with
## more seats than fills cannot read as online.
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

## What kind() answers for a seat of the Table with no fill (after its
## error): played by nobody here and by nobody on another screen, so the
## screen neither waits on the network for it nor shows its hand.
const UNFILLED_KIND := SeatKind.BOT


## One seat's fill: its kind and, for a BOT, the lobby-bot tag.
class Fill:
	extends RefCounted
	var kind: TableView.SeatKind
	## Play vs Bot While You Wait; only ever true on a BOT fill.
	var lobby_bot: bool

	func _init(seat_kind: TableView.SeatKind, is_lobby_bot: bool = false) -> void:
		kind = seat_kind
		lobby_bot = is_lobby_bot and seat_kind == TableView.SeatKind.BOT


## Only when the Table (its kind or its seats), a seat's fill (its kind or
## its lobby-bot tag) or the viewer actually changed: a `bind` or `refresh`
## that changes nothing stays silent.
signal changed

## Returns the GameState seat geometry is read from, or null.
var _state_source: Callable
## One fill per seat, in seat order (SeatFillPolicy).
var _fills: Array[Fill] = []
var _viewer: int = -1
var _bound: bool = false
## What `changed` compares against: the last-announced _snapshot().
var _last_snapshot: Array = []


func _init(state_source: Callable = Callable()) -> void:
	_state_source = state_source


## A view over `state` with these fills (one per seat) watched from
## `viewer_seat`. Tests and the replay viewer. `state` may be null:
## Head-to-head is assumed, as on a client.
static func for_fills(state: GameState, fills: Array[Fill], viewer_seat: int) -> TableView:
	var view := TableView.new(func() -> GameState: return state)
	view.bind(fills, viewer_seat)
	return view


## Install the seat fills and the viewer (GameSession, from SeatFillPolicy).
## Emits `changed` when that changes what the view answers.
func bind(fills: Array[Fill], viewer_seat: int) -> void:
	_fills = fills.duplicate()
	_viewer = viewer_seat
	_bound = true
	refresh()


## Re-read the GameState's Table (a new match, a rematch) and emit `changed`
## if it, a seat's fill or the viewer differs from what was last announced.
func refresh() -> void:
	var snapshot := _snapshot()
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


## `seat`'s one opponent at a Head-to-head table (the other seat); -1 at an
## All Together table, which has no one opponent, and for a seat that is not
## the Table's (a Spectator's or the dedicated server's viewer, before
## binding). For what only Head-to-head has: the opponent hand and its
## buttons, the mobile layout's other board, a client's one peer.
func head_to_head_opponent_seat(seat: int = viewer()) -> int:
	if not is_head_to_head():
		return -1
	var opponents := opponents_of(seat)
	return opponents[0] if not opponents.is_empty() else -1


## Whether `seat`'s engine choices open on another screen.
func is_remote(seat: int) -> bool:
	return _has_seat(seat) and kind(seat) == SeatKind.REMOTE


## Whether `seat` is played at this screen but is not the viewer's: the
## other seat of a hotseat game, or the seat a bot or a lesson script plays
## (the board hands its turn over to it). False for the viewer, a remote
## seat, and a seat that is not one of the Table's (before binding too).
func is_other_seat_here(seat: int) -> bool:
	return _has_seat(seat) and not is_remote(seat) and seat != _viewer


## Whether a person plays `seat` at this screen: a LOCAL seat (the
## viewer's, or either seat of a hotseat game, whoever's turn it is).
## False for a bot's, a lesson script's or a remote seat, and for a seat
## off the Table (kind() answers REMOTE there, before binding too). The
## turn indicators ask it: every local seat's turn is "your turn"
## (hunterdurbin/godzilla-sim-issue-tracker#284). Same answer as
## shows_hand today, a different question: see scripts/session/README.md.
func is_played_here(seat: int) -> bool:
	return _is_local(seat)


## Whether any seat's engine choices open on another screen.
func has_remote_seats() -> bool:
	return has_kind(SeatKind.REMOTE)


## Whether any seat of the Table is filled as `seat_kind`.
func has_kind(seat_kind: SeatKind) -> bool:
	return _any_seat(func(f: Fill) -> bool: return f.kind == seat_kind)


## Whether this screen may show `seat`'s hand: a seat played here. (Whether a
## Spectator sees hidden cards is a rules decision for later; it lives here.)
func shows_hand(seat: int) -> bool:
	return _is_local(seat)


## How `seat` is filled. A seat that is not one of the Table's (before
## binding, out of range) is REMOTE: nobody at this screen plays it. A seat of
## the Table with no fill is an error, answered UNFILLED_KIND.
func kind(seat: int) -> SeatKind:
	if not _has_seat(seat):
		return SeatKind.REMOTE
	return _fill_of(seat).kind


## The hotseat question: every seat is played at this screen (every seat of
## the Table is LOCAL, isolated seats included). False before binding.
func plays_every_seat() -> bool:
	return _bound and not _any_seat(func(f: Fill) -> bool: return f.kind != SeatKind.LOCAL)


## A tutorial lesson: a seat is played by the lesson script.
func is_lesson() -> bool:
	return has_kind(SeatKind.SCRIPTED)


## Play vs Bot While You Wait: the bot fills in while a lobby stays open
## behind the match (the lobby-bot tag on a BOT fill). Table-wide, not per
## seat: the lobby is the screen's, whichever seat the bot fills.
func is_lobby_bot() -> bool:
	return _any_seat(func(f: Fill) -> bool: return f.lobby_bot)


## How a rematch starts once this match is over.
func rematch() -> Rematch:
	if not _bound or is_lesson() or not _is_local(_viewer):
		return Rematch.NONE
	return Rematch.NEGOTIATED if has_remote_seats() else Rematch.IMMEDIATE


## Whether the match seats a Head-to-head table (two players, one opponent
## each), as table() reads it: a client with no GameState is. False before
## binding, like every other answer then (so neither Head-to-head nor All
## Together code runs on an unbound view's say-so).
func is_head_to_head() -> bool:
	return _bound and table() == GameState.Table.HEAD_TO_HEAD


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
	return kind(seat) == SeatKind.LOCAL


func _local_seat_count() -> int:
	var n := 0
	for seat in range(seat_count()):
		if _is_local(seat):
			n += 1
	return n


## The one scan over the Table's seats: whether any seat's fill matches.
func _any_seat(matches: Callable) -> bool:
	for seat in range(seat_count()):
		if matches.call(_fill_of(seat)):
			return true
	return false


## `seat`'s fill (a seat of the Table); a missing one is reported and stands
## in as UNFILLED_KIND.
func _fill_of(seat: int) -> Fill:
	if seat < _fills.size():
		return _fills[seat]
	push_error("[TableView] Seat %d of %d has no fill (%d bound): SeatFillPolicy must fill every seat of the GameState the session runs." % [seat, seat_count(), _fills.size()])
	return Fill.new(UNFILLED_KIND)


## What `changed` compares: the Table, every seat's kind and lobby-bot tag
## (-1 for a seat with no fill, without reporting it again), the viewer.
func _snapshot() -> Array:
	var seats: Array = []
	for seat in range(seat_count()):
		if seat < _fills.size():
			seats.append([_fills[seat].kind, _fills[seat].lobby_bot])
		else:
			seats.append(-1)
	return [table(), seats, _viewer]

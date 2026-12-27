class_name LobbyDecks
extends Node

## Both players' decks in a lobby, checked before a match starts
## (hunterdurbin/godzilla-sim-issue-tracker#383): the one deck exchange of
## LanLobby, OnlineLobby and PublicLobby (a node of that name in each).
##
## A pick is checked on its owner's machine first (DeckCheck), and only a
## legal deck is sent; the host, or the dedicated server's room, checks what
## it receives the same way. A deck that doesn't pass replaces the one
## accepted before it: `both_legal()` is false until another is picked. The
## owner's screen says what is wrong with it; the other player's machine is
## told only that it isn't legal.
##
## Host-client (LAN, WebSocket relay): the client sends its deck, the host
## answers every change with both states. Dedicated server: a DECK message
## each way, and the room's LOBBY message carries both states.

## Either deck's state changed: read `own_state()`, `opponent_state()`,
## `problem_text()`.
signal changed

## Sent for a deck its owner's own check refused.
const NO_DECK := "{}"
## The joiner's seat: the host seats itself 0 and its one client 1
## (NetworkManager._on_peer_connected).
const CLIENT_SEAT := 1

# This screen's pick, as checked here; null before one.
var _own: DeckCheck = null
# What the host or server answered about our deck.
var _verdict: DeckCheck.State = DeckCheck.State.NONE
var _opponent: DeckCheck.State = DeckCheck.State.NONE
# Client: the host's lobby has spoken. A host resuming a saved match
# (Extras) has no LobbyDecks and uses no deck, so nothing is refused there.
var _host_checks: bool = false


func own_state() -> DeckCheck.State:
	if _own == null:
		return DeckCheck.State.NONE
	if _own.is_legal() and _refused(_verdict):
		return _verdict
	return _own.state


func opponent_state() -> DeckCheck.State:
	return _opponent


func own_refused() -> bool:
	return _refused(own_state()) and (_host_checks or not _is_client())


func both_legal() -> bool:
	return own_state() == DeckCheck.State.LEGAL and _opponent == DeckCheck.State.LEGAL


## This player picked `deck_name`: check it, record it for its seat (a deck
## that isn't legal leaves the seat with none) and tell the other side.
func pick(deck_name: String) -> void:
	var payload := DecklistManager.load_decklist(deck_name)
	payload["deck_name"] = deck_name
	_own = DeckCheck.check(NetworkManager.format, payload)
	_verdict = DeckCheck.State.NONE
	_record(_own_seat(), _own)
	if NetworkManager.is_host():
		_tell_client()
	elif NetworkManager.mode == NetworkManager.Mode.ONLINE:
		_send_to_server(_own.to_payload() if _own.is_legal() else {})
	else:
		_send_to_host(JSON.stringify(_own.to_payload()) if _own.is_legal() else NO_DECK)
	changed.emit()


## Host: a player joined, with no deck yet.
func opponent_joined() -> void:
	_forget_opponent()
	_tell_client()


## The other player is gone, and their deck with them.
func opponent_left() -> void:
	_forget_opponent()
	_verdict = DeckCheck.State.NONE
	_host_checks = false


## The dedicated server's LOBBY message.
func apply_server_lobby(info: Dictionary) -> void:
	_verdict = _state_of(info.get("you_deck", 0))
	_opponent = _state_of(info.get("opponent_deck", 0))
	changed.emit()


## What to tell this player about a deck that isn't legal, "" when neither
## is refused. Their own first, with the reason.
func problem_text() -> String:
	if own_refused():
		if own_state() == DeckCheck.State.UNREADABLE:
			return tr("STR_LOBBY_DECK_UNREADABLE")
		if _own.errors.is_empty():
			return tr("STR_PUBLIC_DECK_INVALID_FORMAT") # refused by the host's check only
		return tr("STR_LOBBY_DECK_REFUSED_FMT") % _own.errors[0]
	if _refused(_opponent) and own_state() != DeckCheck.State.NONE:
		return tr("STR_LOBBY_OPPONENT_DECK_REFUSED")
	return ""


## Show `text` on a lobby's status label, or the deck problem in its place
## (under it, when `keep` says the player still needs `text`). A problem
## wraps to the lobby's width.
func show_status(label: Label, text: String, keep: bool = false) -> void:
	var problem := problem_text()
	label.autowrap_mode = TextServer.AUTOWRAP_OFF if problem.is_empty() else TextServer.AUTOWRAP_WORD_SMART
	if problem.is_empty():
		label.text = text
	elif keep:
		label.text = "%s\n%s" % [text, problem]
	else:
		label.text = problem


static func _refused(state: DeckCheck.State) -> bool:
	return state == DeckCheck.State.NOT_LEGAL or state == DeckCheck.State.UNREADABLE


## A state as another machine sent it (JSON sends 1.0); NONE for any other
## value.
static func _state_of(value: Variant) -> DeckCheck.State:
	if (value is int or value is float) and int(value) in DeckCheck.State.values():
		return int(value) as DeckCheck.State
	return DeckCheck.State.NONE


func _is_client() -> bool:
	return not NetworkManager.is_host() and NetworkManager.mode != NetworkManager.Mode.ONLINE


func _own_seat() -> int:
	return CLIENT_SEAT if _is_client() else NetworkManager.local_player_id


## Record a seat's deck in DecklistManager, which the match (on a host) and
## this screen's rematch pick read (hunterdurbin/godzilla-sim-issue-tracker#356).
func _record(seat: int, deck: DeckCheck) -> void:
	if seat < 0:
		return
	if deck.is_legal():
		DecklistManager.set_player_deck_from_entries(seat, deck.deck_name, deck.monster, deck.main)
	else:
		DecklistManager.clear_player_deck(seat)


func _forget_opponent() -> void:
	_opponent = DeckCheck.State.NONE
	if NetworkManager.is_host():
		DecklistManager.clear_player_deck(CLIENT_SEAT)


func _tell_client() -> void:
	if NetworkManager.opponent_connected:
		_send_to_client(_opponent, DeckCheck.shown_to_others(own_state()))


# --- The wire (overridable: unit tests have no connection) ---

func _send_to_host(payload_json: String) -> void:
	_rpc_send_deck_data.rpc_id(NetworkManager.host_peer_id, payload_json)


func _send_to_client(your_deck: DeckCheck.State, host_deck: DeckCheck.State) -> void:
	_rpc_deck_states.rpc(your_deck, host_deck)


func _send_to_server(payload: Dictionary) -> void:
	NetworkManager.submit_deck(payload)


## Client -> Host: the client's deck, or NO_DECK.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_send_deck_data(payload_json: String) -> void:
	if not NetworkManager.is_host():
		return
	var deck := DeckCheck.from_json(NetworkManager.format, payload_json)
	if not deck.is_legal() and payload_json != NO_DECK:
		push_warning("[LobbyDecks] Refused the opponent's deck")
	_opponent = deck.state
	_record(CLIENT_SEAT, deck)
	_tell_client()
	changed.emit()


## Host -> Client: both decks' states, on joining and after every change.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_deck_states(your_deck: int, host_deck: int) -> void:
	if not NetworkManager.from_host_only(&"_rpc_deck_states"):
		return
	_host_checks = true
	_verdict = _state_of(your_deck)
	_opponent = _state_of(host_deck)
	changed.emit()

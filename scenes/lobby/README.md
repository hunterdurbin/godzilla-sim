# scenes/lobby/ — multiplayer entry screens

| Scene | Role |
|---|---|
| `LanLobby.tscn` | Host/join on the local network (ENet); embeds DeckSelect |
| `OnlinePlay.tscn` | Online hub: choose private room vs public lobby |
| `OnlineLobby.tscn` | Private room (code-based) via relay/dedicated server; embeds DeckSelect |
| `PublicLobby.tscn` | Public room list + queue (with lobby-bot fallback); embeds DeckSelect |

## Screen flow

```
MainMenu ─┬─ LAN Multiplayer ──→ LanLobby ──────────────┐
          └─ Online Multiplayer → OnlinePlay ─┬→ OnlineLobby ──┼→ GameBoard
                                              └→ PublicLobby ──┘
(Back: LanLobby→MainMenu, OnlineLobby/PublicLobby→OnlinePlay→MainMenu;
 post-game "play again" returns to PublicLobby)
```

All connection state lives in the `NetworkManager` autoload
(`scripts/net/README.md`) — these scenes are thin UI over its signals
(`game_starting`, `server_seated`, `server_lobby_update`,
`connection_failed`, `version_mismatch`, …). The match itself starts when
NetworkManager loads `scenes/board/GameBoard.tscn`.

## Both decks are checked before a match starts

`lobby_decks.gd` (`LobbyDecks`, a node of that name in LanLobby, OnlineLobby
and PublicLobby) is the lobbies' one deck exchange
(hunterdurbin/godzilla-sim-issue-tracker#383). The match can start only while
`both_legal()`: a Start button (LAN, private relay host), an auto-start
(public relay host) or the server's START.

- **The check** is `DeckCheck` (`scripts/cards/deck_check.gd`) against the
  room's format; LAN and private rooms have none, so only the deck-building
  rules apply (every way into a room sets `NetworkManager.format`, so an
  earlier room's is never used). The host's own deck follows the same rule.
- **A pick is checked on its owner's machine first**; only a legal deck is
  sent. The host, or the server's room, checks what it receives again.
- **A refused deck replaces the accepted one**: its seat has no deck until
  its owner picks another, in the same room (PublicLobby opens its locked
  pick for that).
- **After a joiner leaves** the host is still in its room: Host, Join,
  Create and the public deck and format picks stay locked, and the status line says why the joiner is
  gone above what a waiting host reads (`_wait_for_the_next(message)`;
  hunterdurbin/godzilla-sim-issue-tracker#413). PublicLobby keeps its Play vs
  Bot button and queue timer, and the relay lists the room again. The next
  joiner finds the lobby as the first did; Back closes the room.
- **A relay room closes with the host's own link** (the relay's 30-minute
  limit, a network or relay failure), with or without a player in it:
  `NetworkManager.room_closed`, on which OnlineLobby and PublicLobby end the
  session and open, and Extras' online host closes its wait. All three call
  `NetworkManager.leave_closed_room()`, which gives the one message they show
  (hunterdurbin/godzilla-sim-issue-tracker#427). A bot game goes on;
  PublicLobby asks `room_is_open()` when the host is back.
- **Leaving a room** (the host left, a version mismatch, declined, a failed
  connection, a closed relay room) goes through each lobby's
  `_open_lobby(message)`, so every way out ends with the same open controls;
  PublicLobby judges the deck shown then. The message stays until the player
  hosts or joins again: a disconnect heard while the lobby is open is ignored.
  Extras' online host has the same for a closed room, a version mismatch or no
  relay: `_end_online_load_wait(message)` closes the wait, and the save can be
  hosted again (hunterdurbin/godzilla-sim-issue-tracker#440,
  hunterdurbin/godzilla-sim-issue-tracker#446).
- **Which message:** a player who left after the versions agreed
  (`NetworkManager.version_verified`, still true while `player_disconnected`
  is emitted) disconnected; one whose version never came is read as a
  different version, since that build may not be able to send it
  (hunterdurbin/godzilla-sim-issue-tracker#414). Extras' online host follows
  the same rule.
- **How long a version may take:** `NetworkManager.VERSION_TIMEOUT`, counted
  for each connection from its own start; then the room closes as on a
  mismatch, the opponent's version "unknown". The wait ends with the
  connection (hunterdurbin/godzilla-sim-issue-tracker#446).
- **Locking** closes an open deck list or format list, so what the lobby
  shows is what is in use.
- **Who sees what:** the owner reads the exact reason (`problem_text()`);
  the other machine is sent only a `DeckCheck.State`, never the reason.
- **Play vs Bot** (PublicLobby) is for waiting for an opponent: a relay
  host's button is disabled while one is connected, because their deck
  arrives at this lobby's `LobbyDecks`. An opponent who joins during a bot
  game is asked for their deck when the host is back. A dedicated server's
  room keeps the decks itself and holds START meanwhile (BUSY / READY). Both:
  disabled while the player's own deck is refused.
- Hosting a saved match (Extras) exchanges no decks: that host has no
  `LobbyDecks`, never answers, and refuses nothing.

## Deck picks

Every lobby records this screen's own legal pick in `DecklistManager` under its
own seat, not only the host's: the host as seat 0; a LAN or relay client as
seat 1 (`CLIENT_SEAT`, the seat `NetworkManager._on_peer_connected` gives
the joiner), besides sending it to the host, which records it there too;
a dedicated-server or public-lobby player under the seat the server gave it
(`NetworkManager.local_player_id`). The end screen's rematch deck pick reads
it, so it shows the deck Rematch plays
(hunterdurbin/godzilla-sim-issue-tracker#356).

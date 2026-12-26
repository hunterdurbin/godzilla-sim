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

## Deck picks

Every lobby records this screen's own pick in `DecklistManager` under its
own seat, not only the host's: the host as seat 0; a LAN or relay client as
seat 1 (`CLIENT_SEAT`, the seat `NetworkManager._on_peer_connected` gives
the joiner), besides sending it to the host, which records it there too;
a dedicated-server or public-lobby player under the seat the server gave it
(`NetworkManager.local_player_id`). The end screen's rematch deck pick reads
it, so it shows the deck Rematch plays
(hunterdurbin/godzilla-sim-issue-tracker#356).

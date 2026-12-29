# scripts/server/ — dedicated headless server

Runs full matches server-side so clients can't cheat and can reconnect.
Entry scene: `scenes/server/ServerMain.tscn` →

```
ServerMain            (server_main.gd — boot, CLI flags: --port=N --no-stats)
└── ConnectionManager (connection_manager.gd — WebSocket accept, HELLO/WELCOME,
    │                  room codes, seat assignment, version gate)
    └── GameRoom      (game_room.gd — one per match: owns a GameSession +
        │              HeadlessBoard, relays SceneMultiplayer RPC frames)
        ├── HeadlessBoard    (headless_board.gd — MatchHost's server adapter:
        │                     the HostBoard port's HostPort, stall watchdog,
        │                     log / flight wiring, stats details; no UI)
        └── RoomVirtualPeer  (room_virtual_peer.gd — per-client virtual
                              MultiplayerPeer inside the room)
```

Clients connect via `GameServerPeer` (`scripts/net/`): text WebSocket frames
carry the JSON control plane, binary frames carry SceneMultiplayer RPCs.

## Run & test

```bash
# Local run:
<godot> --headless --path . scenes/server/ServerMain.tscn -- --port=12091 --no-stats

# Integration harness (server + paired headless clients, DESYNC grep):
./tests/harness/run_harness.sh 3 <godot>
```

Deployment (systemd, ports 12101 stable / 12111 unstable, versioned
side-by-side): see [deploy/server/README.md](../../deploy/server/README.md).

## Contract notes

- The match flow (start, coin flip, broadcast on change, routing each
  seat-addressed event to its client, the match end with its result and
  stats report, rematch negotiation and restart) is
  `MatchHost`'s (`scripts/session/README.md` § The host's match flow, ADR
  0014). `headless_board.gd` is its adapter: it keeps the no-op `LocalSeats`
  (the server seats nobody), implements the `HostBoard` port (inner
  `HostPort`, which hands the match calls to MatchHost) and keeps the no-op
  `ClientBoard` — it is never a client. It keeps the server's own: the stall
  watchdog, the log / flight wiring, the room's part of the stats report
  (none with `--no-stats`), telling the room the match is over, and the room
  parts of a rematch (a changed deck goes on the room's seat; the room
  builds the next config). A port change must
  hit GameBoard, the harness stub and this board (see
  `scripts/session/README.md`).
- Both decks are checked before the match starts: `GameRoom.set_deck` takes
  a seat's deck only when `DeckCheck` passes it in the room's format, and
  START waits for two. The LOBBY message carries each deck's state, the other
  player's without the reason (`scenes/lobby/README.md`).
- The server validates actions via the pure `RulesEngine` before applying —
  never trust client-sent actions.

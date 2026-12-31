# scripts/net/ — transport layer

Connection plumbing only — no game logic (that's `session/` and `core/`).

| File | Role |
|---|---|
| `network_manager.gd` | **Autoload `NetworkManager`** — the connection lifecycle brain: LAN (ENet) via `host_game()/join_game()`, online relay via `host_online()/join_online()/host_public()`, dedicated server via `connect_to_server()/create_room()/join_room()`, plus reconnect (`resume_online_session()`, `save_reconnect_session()`: `scripts/session/README.md` § The host's match flow), version gating, one room at a time (every host and join call closes the earlier room first; a room outlives its joiner; a relay room closes with the host's own link, `room_closed` before the match, `room_is_open`, `leave_closed_room` for every screen that hosts one), the connection RPCs' sender gates (`from_host_only` for host -> client, `from_authority` for the two-way version exchange and leaving, `from_seated_client` for the client -> host `_rpc_board_ready`; `RpcSenderGuard`), the start of a LAN or relay match (`start_lan_game`; the host waits for the client's board, `awaits_client_board` / `client_board_ready`: `scripts/session/README.md` § The host's match flow), keepalive, seat signals (`game_starting`, `server_seated`, …), and the `Mode` enum (SOLO/SOLO_BOT/HOST/CLIENT/ONLINE_*). Loads `res://scenes/board/GameBoard.tscn` when a game starts. CLI: `--server-host=`, `--server-port=`. `USE_DEDICATED_SERVER` master switch. |
| `game_server_peer.gd` | `GameServerPeer` (MultiplayerPeerExtension) — client bridge to the dedicated server: text WS frames = JSON control plane, binary frames = SceneMultiplayer RPCs |
| `relay_multiplayer_peer.gd` | `RelayMultiplayerPeer` (MultiplayerPeerExtension) — 2-player WebSocket relay transport (host id 1, client id 2) |
| `rpc_logger.gd` | `RpcLogger` — **static** debug per-RPC send/receive byte tallies (`log_send`/`log_receive`/`print_summary`); demoted from autoload 2026-07 |
| `rpc_sender_guard.gd` | `RpcSenderGuard` — who may send an RPC (hunterdurbin/godzilla-sim-issue-tracker#204): `allows` (a client takes it only from the host, peer 1, or a direct call), `host_only` (the host never takes it), `two_way` (the host takes its client's), `seated_client` (only the host takes it, from its seated client); one `[RpcGuard]` warning per refused sender and RPC, at most `MAX_WARNED` remembered. Held by MultiplayerSync and NetworkManager; `scripts/tools/check_rpc_sender_guard.py` requires the gate on every `@rpc` |
| `chat_filter.gd` | `ChatFilter.filter(text)` — static profanity mask with leetspeak/separator evasion handling; used for public-room player names |

Endpoints: relay `ws://godzillatcg.com:12090/<room>`; dedicated server
`ws://<host>:12101` (stable) / `:12111` (unstable and Preview builds); public-room list over
HTTP on the same hosts. The actual gameplay RPCs live in
`scripts/session/multiplayer_sync.gd` — this layer moves bytes, plus
NetworkManager's connection RPCs.

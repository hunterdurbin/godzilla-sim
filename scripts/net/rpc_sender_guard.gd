class_name RpcSenderGuard
extends RefCounted

## The one rule for an RPC only the host or dedicated server may send
## (hunterdurbin/godzilla-sim-issue-tracker#204): every `@rpc` here is
## `any_peer`, and the dedicated server relays one client's RPC to the other
## under the original sender's peer id, so a client must check the sender
## itself. `allows` passes the host (`host_peer_id`: peer 1 in every mode —
## LAN host, relay host, dedicated server) and a direct call (sender 0:
## Godot's `get_remote_sender_id()` outside an RPC, this peer's own call,
## which no remote peer can produce). Anything else is refused with one
## warning per sender and RPC, so a flooding peer can't flood the log.
## MultiplayerSync (`_from_authority`) and NetworkManager (`from_authority`)
## each hold one; check_rpc_sender_guard.py requires the call as the first
## statement of every host -> client handler.

# "<method>:<sender>" of every refused call, so each is warned about once.
var _rejected: Dictionary = {}


## Whether `method`, sent by peer `sender`, is the host's (or no RPC at all).
func allows(method: StringName, sender: int, host_peer_id: int) -> bool:
	if sender == 0 or sender == host_peer_id:
		return true
	var key := "%s:%d" % [method, sender]
	if not _rejected.has(key):
		_rejected[key] = true
		push_warning("[Sync] Rejected client RPC %s from peer %d: only the host (peer %d) sends it" % [
			method, sender, host_peer_id])
	return false


## The refused calls so far, each "<method>:<sender>" once.
func rejected() -> Array:
	return _rejected.keys()

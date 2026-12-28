class_name RpcSenderGuard
extends RefCounted

## The rule for who may send an RPC (hunterdurbin/godzilla-sim-issue-tracker#204):
## every `@rpc` here is `any_peer`, and the dedicated server relays one
## client's RPC to the other under the original sender's peer id, so the
## receiver must check the sender itself. The host is `host_peer_id`, peer 1
## in every mode (LAN host, relay host, dedicated server); a direct call is
## sender 0 (Godot's `get_remote_sender_id()` outside an RPC: this peer's own
## call, which no remote peer can produce). A refused call is warned about
## once per sender and RPC (at most MAX_WARNED pairs remembered), so a
## flooding peer can't flood the log or grow memory. MultiplayerSync
## (`_from_authority`) and NetworkManager (`from_host_only`,
## `from_authority`, `from_seated_client`) each hold one; check_rpc_sender_guard.py requires the
## call as the first statement of every guarded handler.

## The most "<method>:<sender>" pairs remembered for warn-once; past it a
## refusal is still refused, just not warned about again.
const MAX_WARNED: int = 128

# "<method>:<sender>" of the refused calls warned about.
var _rejected: Dictionary = {}


## A host -> client RPC as a client receives it: true when `sender` is the
## host or the call is a direct one.
func allows(method: StringName, sender: int, host_peer_id: int) -> bool:
	if sender == 0 or sender == host_peer_id:
		return true
	_refuse(method, sender, host_peer_id)
	return false


## A host -> client RPC where this peer (`self_id`) may be the host: the host
## never takes one (whoever sent it), a client only from the host (allows).
func host_only(method: StringName, sender: int, self_id: int, host_peer_id: int) -> bool:
	if self_id == host_peer_id:
		_refuse(method, sender, host_peer_id)
		return false
	return allows(method, sender, host_peer_id)


## An RPC either side sends: the host takes it from its client, a client only
## from the host (allows). Asked of the peer id, not a mode.
func two_way(method: StringName, sender: int, self_id: int, host_peer_id: int) -> bool:
	if self_id == host_peer_id:
		return true
	return allows(method, sender, host_peer_id)


## A client -> host RPC: only the host takes it, and only from the peer
## seated as its client (`seated`: the caller's seat map says so).
func seated_client(method: StringName, sender: int, self_id: int, host_peer_id: int, seated: bool) -> bool:
	if self_id == host_peer_id and seated:
		return true
	_refuse(method, sender, host_peer_id, "only the host takes it, from its seated client")
	return false


## The refused calls warned about so far, each "<method>:<sender>" once.
func rejected() -> Array[String]:
	var out: Array[String] = []
	for key: String in _rejected:
		out.append(key)
	return out


func _refuse(method: StringName, sender: int, host_peer_id: int, rule: String = "") -> void:
	var key := "%s:%d" % [method, sender]
	if _rejected.has(key) or _rejected.size() >= MAX_WARNED:
		return
	_rejected[key] = true
	if rule.is_empty():
		rule = "only the host (peer %d) sends it" % host_peer_id
	push_warning("[RpcGuard] Rejected RPC %s from peer %d: %s" % [method, sender, rule])

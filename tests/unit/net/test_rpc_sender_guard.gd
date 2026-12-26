extends GdUnitTestSuite

## RpcSenderGuard, the rule MultiplayerSync and NetworkManager share for who
## may send an RPC (hunterdurbin/godzilla-sim-issue-tracker#204), and
## NetworkManager's two gates on it: host -> client RPCs (`from_host_only`)
## and the two-way ones (`from_authority`).

const HOST := 1
const CLIENT := 3


func test_a_client_takes_the_host_and_a_direct_call() -> void:
	var guard := RpcSenderGuard.new()

	assert_bool(guard.allows(&"_rpc_start_game", HOST, HOST)).is_true()
	assert_bool(guard.allows(&"_rpc_start_game", 0, HOST)).is_true()
	assert_array(guard.rejected()).is_empty()


func test_another_peer_is_refused_and_recorded_once() -> void:
	var guard := RpcSenderGuard.new()

	assert_bool(guard.allows(&"_rpc_start_game", CLIENT, HOST)).is_false()
	assert_bool(guard.allows(&"_rpc_start_game", CLIENT, HOST)).is_false()
	assert_bool(guard.allows(&"_rpc_exchange_version", CLIENT, HOST)).is_false()

	assert_array(guard.rejected()).contains_exactly(["_rpc_start_game:3", "_rpc_exchange_version:3"])


## A flooding peer (a new sender id per call) can't grow the warn-once set
## without bound; every call is still refused.
func test_the_warned_set_is_capped() -> void:
	var guard := RpcSenderGuard.new()

	for sender in range(2, RpcSenderGuard.MAX_WARNED + 50):
		assert_bool(guard.allows(&"_rpc_start_game", sender, HOST)).is_false()

	assert_int(guard.rejected().size()).is_equal(RpcSenderGuard.MAX_WARNED)


## Host -> client only: the host never takes one, whoever sent it; a client
## only from the host.
func test_host_only_refuses_on_the_host() -> void:
	var guard := RpcSenderGuard.new()

	assert_bool(guard.host_only(&"_rpc_assign_format", CLIENT, HOST, HOST)).is_false()
	assert_bool(guard.host_only(&"_rpc_assign_format", HOST, CLIENT, HOST)).is_true()
	assert_bool(guard.host_only(&"_rpc_assign_format", CLIENT + 1, CLIENT, HOST)).is_false()
	assert_array(guard.rejected()).contains_exactly_in_any_order(
		["_rpc_assign_format:3", "_rpc_assign_format:4"])


## Two-way: the host takes its client's, a client only the host's.
func test_two_way_lets_the_host_take_its_client() -> void:
	var guard := RpcSenderGuard.new()

	assert_bool(guard.two_way(&"_rpc_exchange_version", CLIENT, HOST, HOST)).is_true()
	assert_bool(guard.two_way(&"_rpc_exchange_version", HOST, CLIENT, HOST)).is_true()
	assert_bool(guard.two_way(&"_rpc_exchange_version", CLIENT + 1, CLIENT, HOST)).is_false()


## Unit tests run with no network peer: this process is peer 1, the host.
## A host -> client RPC is refused there (the format stays) while the
## two-way gate passes — also in a lobby's bot game (Mode SOLO_BOT on the
## host's peer 1), where the joiner's version exchange must still be taken.
func test_network_manager_gates_by_direction_on_the_host() -> void:
	var saved_mode: int = NetworkManager.mode
	var saved_format: String = NetworkManager.format
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.format = "kept"

	NetworkManager._rpc_assign_format("forged", true)

	assert_str(NetworkManager.format).is_equal("kept")
	assert_bool(NetworkManager.from_host_only(&"_rpc_start_game")).is_false()
	assert_bool(NetworkManager.from_authority(&"_rpc_exchange_version")).is_true()
	NetworkManager.mode = saved_mode as NetworkManager.Mode
	NetworkManager.format = saved_format

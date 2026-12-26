extends GdUnitTestSuite

## RpcSenderGuard, the rule MultiplayerSync and NetworkManager share for an
## RPC only the host or dedicated server may send
## (hunterdurbin/godzilla-sim-issue-tracker#204).

const HOST := 1


func test_the_host_and_a_direct_call_pass() -> void:
	var guard := RpcSenderGuard.new()

	assert_bool(guard.allows(&"_rpc_start_game", HOST, HOST)).is_true()
	assert_bool(guard.allows(&"_rpc_start_game", 0, HOST)).is_true()
	assert_array(guard.rejected()).is_empty()


func test_another_peer_is_refused_and_recorded_once() -> void:
	var guard := RpcSenderGuard.new()

	assert_bool(guard.allows(&"_rpc_start_game", 3, HOST)).is_false()
	assert_bool(guard.allows(&"_rpc_start_game", 3, HOST)).is_false()
	assert_bool(guard.allows(&"_rpc_exchange_version", 3, HOST)).is_false()

	assert_array(guard.rejected()).contains_exactly(["_rpc_start_game:3", "_rpc_exchange_version:3"])

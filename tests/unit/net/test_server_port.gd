extends GdUnitTestSuite

## Which dedicated server a build looks for: its own channel's. A Preview build
## is made of code that is not out, so it stays off the stable one
## (hunterdurbin/godzilla-sim-issue-tracker#482).

const NetworkManagerScript := preload("res://scripts/net/network_manager.gd")


func test_each_kind_of_build_has_its_port() -> void:
	for version: String in ["0.1.12-unstable.17", "0.1.12-preview.482.7"]:
		assert_int(NetworkManagerScript.server_port_for(version)) \
			.override_failure_message(version).is_equal(NetworkManagerScript.SERVER_PORT_UNSTABLE)
	for version: String in ["0.1.12-release", "0.1.12-release-hotfix.1", "0.1.12", "unknown"]:
		assert_int(NetworkManagerScript.server_port_for(version)) \
			.override_failure_message(version).is_equal(NetworkManagerScript.SERVER_PORT_STABLE)

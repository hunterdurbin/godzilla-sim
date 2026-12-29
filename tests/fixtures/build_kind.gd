extends RefCounted
## Makes this run look like an exported build of a given version, for what the
## game offers by build kind (UpdateChecker.is_unstable_build,
## offers_developer_tools). In memory only: project.godot's version is left
## alone.

const UNSTABLE := "0.1.12-unstable.16"
const STABLE := "0.1.12-release"
const HOTFIX := "0.1.12-release-hotfix.1"


## An exported `version` build from now on; returns what `restore` puts back.
static func enter(version: String) -> Dictionary:
	var snapshot := {
		"version": UpdateChecker._current_version,
		"from_editor": UpdateChecker._from_editor,
	}
	UpdateChecker._current_version = version
	UpdateChecker._from_editor = false
	return snapshot


static func restore(snapshot: Dictionary) -> void:
	UpdateChecker._current_version = snapshot["version"]
	UpdateChecker._from_editor = snapshot["from_editor"]

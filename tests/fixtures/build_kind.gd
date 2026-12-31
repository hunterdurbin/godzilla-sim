extends RefCounted
## Makes this run look like a build of a given kind, for what the game offers
## by build kind (UpdateChecker.is_unstable_build, offers_developer_tools): an
## exported build of a version, or a run from the editor. In memory only:
## project.godot's version is left alone.

## A run from the editor, here of a project at a stable version.
const EDITOR := "editor"
const UNSTABLE := "0.1.12-unstable.16"
const PREVIEW := "0.1.12-preview.482.7"
const STABLE := "0.1.12-release"
const HOTFIX := "0.1.12-release-hotfix.1"


## A `kind` build from now on (EDITOR, or the version of an exported build);
## returns what `restore` puts back.
static func enter(kind: String) -> Dictionary:
	var snapshot := {
		"version": UpdateChecker._current_version,
		"from_editor": UpdateChecker._from_editor,
	}
	UpdateChecker._current_version = STABLE if kind == EDITOR else kind
	UpdateChecker._from_editor = kind == EDITOR
	return snapshot


static func restore(snapshot: Dictionary) -> void:
	UpdateChecker._current_version = snapshot["version"]
	UpdateChecker._from_editor = snapshot["from_editor"]

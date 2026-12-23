extends RefCounted

## A GameSession in the board's tree contract, for the session suites in
## tests/unit/session/ and the board-module suites: a stub GameBoard holding
## the GameSession, which holds its MultiplayerSync (and, with `with_router`,
## its EffectUIRouter), all added under `parent` (the suite) so the session's
## _ready runs. `board_script` swaps the stub board for the suite's own (a
## Node script with the board fields its modules read; built with no
## arguments, its `_init` may add its child nodes); a module the suite adds
## under `board` then finds the session as it does on the real GameBoard.
## Pass `sync` to stand a recording MultiplayerSync subclass in for the real
## one.
##
## The suite owns the board: free it (or auto_free it) when the test ends.
##
##   const SessionTree := preload("res://tests/fixtures/session_tree.gd")
##   var _tree: SessionTree
##   func before_test() -> void:
##       _tree = SessionTree.new(self)
##   func after_test() -> void:
##       _tree.board.free()


## Stands in for GameBoard by name only: the session layer reads no board
## field (it asks its TableView; hunterdurbin/godzilla-sim-issue-tracker#264).
class StubBoard extends Node:
	pass


var board: Node
var session: GameSession
## Null unless built `with_router`.
var router: EffectUIRouter


func _init(parent: Node, with_router: bool = false, board_script: GDScript = null,
		sync: MultiplayerSync = null) -> void:
	board = board_script.new() if board_script else StubBoard.new()
	board.name = "GameBoard"
	session = GameSession.new()
	session.name = "GameSession"
	if sync == null:
		sync = MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	if with_router:
		router = EffectUIRouter.new()
		router.name = "EffectUIRouter"
		session.add_child(router)
	board.add_child(session)
	parent.add_child(board)

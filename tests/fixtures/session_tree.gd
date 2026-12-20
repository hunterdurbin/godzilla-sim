extends RefCounted

## A GameSession in the board's tree contract, for the session suites in
## tests/unit/session/: a stub GameBoard holding the GameSession, which holds
## its MultiplayerSync (and, with `with_router`, its EffectUIRouter), all
## added under `parent` (the suite) so the session's _ready runs.
##
## The suite owns the board: free it (or auto_free it) when the test ends.
##
##   const SessionTree := preload("res://tests/fixtures/session_tree.gd")
##   var _tree: SessionTree
##   func before_test() -> void:
##       _tree = SessionTree.new(self)
##   func after_test() -> void:
##       _tree.board.free()


## The one board field the session layer reads.
class StubBoard extends Node:
	var local_player_id: int = 0


var board: StubBoard
var session: GameSession
## Null unless built `with_router`.
var router: EffectUIRouter


func _init(parent: Node, with_router: bool = false) -> void:
	board = StubBoard.new()
	board.name = "GameBoard"
	session = GameSession.new()
	session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	if with_router:
		router = EffectUIRouter.new()
		router.name = "EffectUIRouter"
		session.add_child(router)
	board.add_child(session)
	parent.add_child(board)

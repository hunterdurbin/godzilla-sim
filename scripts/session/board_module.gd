class_name BoardModule

## Static helpers for modules dropped into a GameBoard scene tree.
##
## A "module" is any node a designer adds as a child somewhere under the
## GameBoard root — overlays, HUD components, custom action panels, etc.
## In its _ready() it can locate the GameSession / EffectUIRouter /
## MultiplayerSync without needing the parent scene's controller script
## to wire it manually.
##
## Cross-scene contract: every GameBoard scene that wants multiplayer must
## have its root node named "GameBoard" with a `GameSession/MultiplayerSync`
## subtree (and `GameSession/EffectUIRouter` if it consumes effect prompts).
## The .tscn file name and visuals can differ — only the named subtree must
## match between peers so RPCs route correctly.
##
## Usage from any module:
##   func _ready() -> void:
##       var router := BoardModule.find_router(self)
##       if router:
##           router.register_handler("deck_search", _show)


## The group every PlayerBoard joins as it is made (player_board.gd `_init`):
## how one is found in a scene (`find_player_boards`). The script has no
## `class_name` to match on, and neither this script nor SeatContainer loads
## it or PlayerBoard.tscn: that would close a load cycle
## (hunterdurbin/godzilla-sim-issue-tracker#380).
const PLAYER_BOARD_GROUP := &"player_board"


## Every PlayerBoard below `root`, at any depth, in tree order; works before
## `root` enters the tree.
static func find_player_boards(root: Node) -> Array[Node]:
	return root.find_children("*", "Control", true, false).filter(
			func(n: Node) -> bool: return n.is_in_group(PLAYER_BOARD_GROUP))


## Walk up to the GameBoard root (or start from it), then down to
## GameSession. Returns null + push_warning if the contract is violated;
## `quiet`: no warning when `node` is not under a GameBoard at all (a scene
## that also lives off the board), only when the GameBoard lacks its session.
static func find_session(node: Node, quiet: bool = false) -> GameSession:
	var root := node if node.name == "GameBoard" else node.find_parent("GameBoard")
	if root == null:
		if not quiet:
			push_warning("[BoardModule] No 'GameBoard' ancestor found for %s. Every GameBoard scene's root node must be named 'GameBoard'." % node.get_path())
		return null
	var session := root.get_node_or_null("GameSession")
	if session == null:
		push_warning("[BoardModule] GameBoard root is missing 'GameSession' child. Required scene-tree contract.")
		return null
	return session as GameSession


## Find the EffectUIRouter for this scene tree, or null if not present.
static func find_router(node: Node) -> EffectUIRouter:
	var session := find_session(node)
	if session == null:
		return null
	return session.get_node_or_null("EffectUIRouter") as EffectUIRouter


## The board's MultiplayerSync (GameSession/MultiplayerSync): never null on
## a real GameBoard scene (the scene-tree contract above), null only off the
## board or under a stub board with no sync. A module that sends an RPC
## itself (the chat, the game end, a resync) keeps it from _ready as `_sync`;
## prompt traffic routes through the router.
static func find_multiplayer_sync(node: Node) -> MultiplayerSync:
	var session := find_session(node)
	if session == null:
		return null
	return session.get_node_or_null("MultiplayerSync") as MultiplayerSync


## The session's TableView (GameSession.table: which Table, how each seat is
## filled, whose side this screen shows), or an unbound one (every query
## -1 / [] / false) when the scene-tree contract is broken: the one place that
## makes the unbound view. The same object for the session's lifetime, so a
## module may keep it from its _ready, before the board binds it. (GameBoard,
## which owns the session, reads `session.table`.)
static func find_table(node: Node) -> TableView:
	var session := find_session(node)
	return session.table if session else TableView.new()


## Connect `sig` to `cb` unless it already is: a module binding a session's
## or a match's signals on session_started, which fires again for each
## hosted match (and a client's once), connects each one once.
static func connect_once(sig: Signal, cb: Callable) -> void:
	if not sig.is_connected(cb):
		sig.connect(cb)


## Connect `on_reset` to the session's match_reset (GameSession: every peer,
## before a rematch's next match starts) when `node` sits in a GameBoard
## scene tree; quietly nothing outside one (a replay viewer's PlayerBoard, an
## overlay a unit test builds bare), a push_warning when the GameBoard has no
## session. Only for the board's reusable scenes (PlayerBoard, the overlays):
## a board module holds its session and connects match_reset beside
## session_started.
static func bind_match_reset(node: Node, on_reset: Callable) -> void:
	var session := find_session(node, true)
	if session:
		session.match_reset.connect(on_reset)


## Walk up to the nearest SeatContainer ancestor. If found, the module
## should use `seat.get_player_id()` instead of its own `@export player_id`.
## Returns null if no SeatContainer is in the ancestor chain — module
## then falls back to its inspector-configured player_id.
##
## Walks up the parent chain (NOT through find_parent("GameBoard")) — seat
## containers can be at any depth under the board root.
static func find_seat(node: Node) -> SeatContainer:
	var n := node.get_parent()
	while n:
		if n is SeatContainer:
			return n as SeatContainer
		n = n.get_parent()
	return null


## Locate the Card prefab to instantiate for any module that renders cards
## (overlays, hand managers, etc.). Reads `card_scene` from the GameBoard's
## first PlayerBoard descendant, so a board variant that swaps the prefab is
## followed. Falls back to the default Card.tscn when no
## PlayerBoard is reachable (spectator scene, ReplayViewer, etc.).
static func get_card_scene(node: Node) -> PackedScene:
	var board := node.find_parent("GameBoard")
	if board:
		for child in find_player_boards(board):
			if "card_scene" in child and child.card_scene:
				return child.card_scene
	return preload("res://scenes/cards/Card.tscn")

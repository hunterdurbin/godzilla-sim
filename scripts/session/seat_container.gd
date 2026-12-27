class_name SeatContainer
extends Control

## Marks a subtree of a GameBoard scene as belonging to a particular
## seat. Modules placed under this container (RageDisplay, ThreatDisplay,
## DeckCountLabel, DiscardCountLabel, ...) auto-resolve their player_id
## from this seat's `role` instead of needing per-module inspector
## configuration, and follow a role change. Its PlayerBoard is given the
## seat's values as it enters the tree (one placed by hand under PLAYER_0 or
## PLAYER_1 keeps its own `is_mirrored`); a later role change moves only the
## board's `viewer_seat`, not its `player_id` or `is_mirrored`.
##
## Seat is a UI concept only — the engine and multiplayer sync still
## know just player_id 0 and 1. SeatContainer is the layer that maps
## "which side of the screen is this" to a concrete player_id at scene
## load, using NetworkManager.local_player_id.
##
## Usage in a scene:
##   GameBoard
##   ├── GameSession ...
##   └── BoardLayoutSlot
##       ├── LocalSeat       (SeatContainer, role=LOCAL)
##       │   ├── PlayerBoard
##       │   ├── RageDisplay
##       │   └── DiscardCountLabel
##       └── OpponentSeat    (SeatContainer, role=OPPONENT)
##           └── PlayerBoard
##
## See docs/new_game_board.md for the full pattern.

enum Role {
	LOCAL,      # this peer's player — resolves to NetworkManager.local_player_id
	OPPONENT,   # the other player — resolves to 1 - NetworkManager.local_player_id
	PLAYER_0,   # explicit player 0 — for spectator / replay scenes
	PLAYER_1,   # explicit player 1
}

## Fired when the seat's role changes after _ready (e.g. spectator
## clicks a "swap sides" button). Modules subscribe in their _try_bind()
## and re-resolve / re-bind. Carries the newly-resolved player_id.
signal role_changed(new_player_id: int)

@export var role: Role = Role.LOCAL:
	set(value):
		if role == value:
			return
		role = value
		if _board and "viewer_seat" in _board:
			_board.viewer_seat = _viewer_seat_for(_board)
		role_changed.emit(get_player_id())

## Optional explicit references for the two main module classes a seat
## typically contains. Populating these in the inspector documents the
## seat's contents at design-time.
@export_group("Wiring (optional — for designer reference)")
## The PlayerBoard rendering this seat's player. Auto-resolved as the seat
## enters the tree: prefers a manually-dropped PlayerBoard child (WYSIWYG),
## otherwise falls back to instantiating `player_board_scene` below.
@export var player_board: Node
## The HUD container (HBox/VBox) holding RageDisplay, ThreatDisplay,
## DeckCountLabel, etc. for this seat.
@export var hud_bar: Node
@export_group("")

## Path of the PlayerBoard scene to instantiate at runtime when this seat
## has no manually-dropped PlayerBoard child. Set per-seat (LocalSeat vs
## OpponentSeat) to use a different variant per side.
##
## Default points at the standard PlayerBoard.tscn so out-of-the-box
## seats just work. Clear it if you want this seat to remain empty until
## something else populates it.
##
## A manually-dropped PlayerBoard child takes priority — designer who
## wants WYSIWYG editing can keep an inspector-visible child and ignore
## this slot.
##
## A path, not a PackedScene: PlayerBoard's script reaches this one through
## BoardModule, so a `preload` default closes a load cycle that can cache
## PlayerBoard.tscn without its script
## (hunterdurbin/godzilla-sim-issue-tracker#380), and a `load()` default is
## recorded as null, so a cleared slot would not be saved with the scene.
@export_group("Auto-instantiation")
@export_file("*.tscn") var player_board_scene: String = "res://scenes/board/PlayerBoard.tscn"
@export_group("")

## The PlayerBoard this seat gave its values to (`_seat_board`), placed by
## hand or instantiated here, whose `viewer_seat` it keeps; null for none.
var _board: Node = null


## A PlayerBoard placed by hand under the seat (the WYSIWYG path) gets the
## seat's values here: the tree enters parents first and readies children
## first, so this is before the board lays itself out.
func _enter_tree() -> void:
	if _board:
		return
	var placed := BoardModule.find_player_boards(self)
	if placed.is_empty():
		return
	_seat_board(placed[0], true)
	if player_board == null:
		player_board = placed[0]


func _ready() -> void:
	call_deferred("_auto_instantiate_player_board")


## If the seat has no PlayerBoard descendant, instantiate one from
## `player_board_scene`, filling the seat, with the seat's values. A board
## placed by hand wins and keeps the position it was given.
func _auto_instantiate_player_board() -> void:
	if player_board_scene.is_empty():
		return
	var existing := BoardModule.find_player_boards(self)
	if not existing.is_empty():
		# One added after the seat entered the tree (`_enter_tree` saw none).
		if player_board == null:
			player_board = existing[0]
		return
	var pb: Node = (load(player_board_scene) as PackedScene).instantiate()
	# Before add_child: the board's _ready runs the moment it enters the tree.
	_seat_board(pb, false)
	if pb is Control:
		var c := pb as Control
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(pb)
	player_board = pb


## Give `pb`, not yet ready, the seat-derived `player_id`, `is_mirrored` and
## `viewer_seat` (and `auto_bind`, for a scene that has it), and keep it as
## the board a role change reaches. LOCAL and OPPONENT name a side of the
## screen, so they decide the mirroring; PLAYER_0 and PLAYER_1 name a player
## only, so a board placed by hand (`placed`) keeps the side it was given.
func _seat_board(pb: Node, placed: bool) -> void:
	if "auto_bind" in pb:
		pb.auto_bind = true
	if "player_id" in pb:
		pb.player_id = get_player_id()
	var names_a_side := role == Role.LOCAL or role == Role.OPPONENT
	if "is_mirrored" in pb and (names_a_side or not placed):
		pb.is_mirrored = (role == Role.OPPONENT)
	if "viewer_seat" in pb:
		pb.viewer_seat = _viewer_seat_for(pb)
	_board = pb


## Resolve this seat's role to a concrete player_id at the current
## NetworkManager state. Modules call this in `_try_bind()` to set their
## initial `player_id`, then re-call from `role_changed` to update.
func get_player_id() -> int:
	var local := _local_seat()
	match role:
		Role.LOCAL: return local
		Role.OPPONENT: return 1 - local
		Role.PLAYER_0: return 0
		Role.PLAYER_1: return 1
	return 0


## Programmatic setter (equivalent to assigning `role = ...` but more
## explicit at call sites that swap sides). Triggers the role_changed
## signal so modules re-resolve.
func set_role(new_role: Role) -> void:
	role = new_role


## Convenience for spectator UIs: swap PLAYER_0 ↔ PLAYER_1, or LOCAL ↔
## OPPONENT. No-op for already-symmetric configurations.
func swap() -> void:
	match role:
		Role.LOCAL: role = Role.OPPONENT
		Role.OPPONENT: role = Role.LOCAL
		Role.PLAYER_0: role = Role.PLAYER_1
		Role.PLAYER_1: role = Role.PLAYER_0


## This peer's seat at the current NetworkManager state (0 before one is set).
func _local_seat() -> int:
	return NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0


## The seat `board` is drawn for (PlayerBoard.viewer_seat): the seat the
## bottom side shows. A board at the bottom (unmirrored) is drawn for this
## seat's player, the mirrored top one for the other seat's. So a side swap
## (`role`, `swap()`) moves the viewer (maintainability-patterns.md § T3).
## Two seats only, as `get_player_id`.
func _viewer_seat_for(board: Node) -> int:
	var seat := get_player_id()
	var mirrored: bool = "is_mirrored" in board and board.is_mirrored
	return 1 - seat if mirrored else seat

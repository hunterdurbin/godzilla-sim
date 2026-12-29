class_name LessonScene
extends Node

## Plays one lesson file on the real board
## (hunterdurbin/godzilla-sim-issue-tracker#190; GLOSSARY § Learning). The
## entry point the lesson menu (hunterdurbin/godzilla-sim-issue-tracker#159)
## calls:
##
##     LessonScene.open("res://assets/tutorial/lessons/05_battle_card.json", 5, 16)
##
## It loads the lesson (`Lesson.load_file`), and its LessonRunner builds
## every match through `match_builder` = `_mount_board`: a fresh GameBoard
## in `NetworkManager.Mode.LESSON`, booted from the lesson's snapshot
## (`GameSerializer.pending_load`) by `GameSession.start_host_session`, with
## the board's IntentPolicy set to a LessonPolicy. The runner then scripts
## the seat, arms its first wait and resumes the match (GameBoard leaves a
## lesson's resume to it). The LessonLayer (a CanvasLayer after the board,
## so its `_input` runs first) shows the steps.
##
## Restart (the board's system menu) = `LessonRunner.restart()`: the old
## match torn down, a fresh board from the same snapshot and seed, step 1
## (row 19). Exit (dialog, system menu, leave dialog) = `LessonRunner.exit()`
## and the board freed; progress is dropped (row 23). Exit, Lessons and
## Continue emit `exit_requested` / `lessons_requested` /
## `continue_requested`; with nothing connected they return to the main menu
## (`RETURN_SCENE`), so hunterdurbin/godzilla-sim-issue-tracker#159 decides where they lead by connecting them or
## replacing that default.

## Exit pressed (dialog, system menu or leave dialog): the lesson is over.
signal exit_requested
## Lesson complete: Lessons pressed.
signal lessons_requested
## Lesson complete: Continue pressed.
signal continue_requested

const BOARD_SCENE := preload("res://scenes/board/GameBoard.tscn")
const LAYER_SCENE := preload("res://scenes/tutorial/LessonLayer.tscn")
const SCENE_PATH := "res://scenes/tutorial/LessonScene.tscn"
const RETURN_SCENE := "res://scenes/menus/MainMenu.tscn"

## Set by `open` for the next LessonScene to load.
static var pending_lesson_path: String = ""
static var pending_lesson_number: int = 0
static var pending_lesson_count: int = 0
static var pending_has_next: bool = true

var lesson: Lesson
var runner: LessonRunner
var board: GameBoard
var layer: LessonLayer
## NetworkManager.mode before the lesson set LESSON; restored on exit.
var _mode_before: int = -1


## Switch to a LessonScene playing `lesson_path`; `number` of `count` is
## the course position shown as "Lesson N of M" (0 hides it); `has_next`
## false hides Lesson complete's Continue (the last lesson, row 12).
static func open(lesson_path: String, number: int = 0, count: int = 0, has_next: bool = true) -> void:
	pending_lesson_path = lesson_path
	pending_lesson_number = number
	pending_lesson_count = count
	pending_has_next = has_next
	NetworkManager.change_scene(SCENE_PATH)


func _ready() -> void:
	var path := pending_lesson_path
	pending_lesson_path = ""
	if path.is_empty():
		return # instantiated by a test: it calls start() itself
	start(path, pending_lesson_number, pending_lesson_count, pending_has_next)


## Load and play `lesson_path` (`number`, `count`, `has_next` as `open`).
## False (and an error) when the lesson file is broken or its match cannot
## be built.
func start(lesson_path: String, number: int = 0, count: int = 0, has_next: bool = true) -> bool:
	lesson = Lesson.load_file(lesson_path)
	if not lesson.is_valid():
		push_error("[LessonScene] %s: %s" % [lesson_path, "; ".join(lesson.errors)])
		return false
	_mode_before = NetworkManager.mode
	NetworkManager.mode = NetworkManager.Mode.LESSON
	NetworkManager.local_player_id = NetworkManager.LESSON_HUMAN_SEAT
	layer = LAYER_SCENE.instantiate()
	layer.lesson_number = number
	layer.lesson_count = count
	layer.has_next = has_next
	add_child(layer)
	layer.exit_requested.connect(_on_exit_pressed)
	layer.lessons_requested.connect(_finish.bind(lessons_requested))
	layer.continue_requested.connect(_finish.bind(continue_requested))
	runner = LessonRunner.new(lesson)
	runner.match_builder = _mount_board
	layer.bind_runner(runner)
	return runner.start()


## Back to the preset board and step 1 (row 19).
func restart() -> void:
	if runner != null:
		runner.restart()


## Tear the lesson down (its match and board); progress is dropped (row 23).
## Idempotent.
func exit_lesson() -> void:
	if runner != null:
		runner.exit()
	_unmount_board()


func _exit_tree() -> void:
	exit_lesson()
	if _mode_before >= 0 and NetworkManager.mode == NetworkManager.Mode.LESSON:
		NetworkManager.mode = _mode_before as NetworkManager.Mode


## LessonRunner.match_builder: a fresh lesson board on the lesson's
## snapshot; returns its set-up, not yet resumed match.
func _mount_board(the_lesson: Lesson) -> TurnManager:
	_unmount_board()
	GameSerializer.pending_load = the_lesson.snapshot.duplicate(true)
	board = BOARD_SCENE.instantiate()
	add_child(board) # GameBoard._ready: start_host_session (LESSON, the snapshot's seed)
	move_child(board, 0) # before the layer: the layer's _input runs first
	# The board's own buttons emit these: act once their press has returned.
	board.lesson_exit_requested.connect(_on_exit_pressed, CONNECT_DEFERRED)
	board.lesson_restart_requested.connect(restart, CONNECT_DEFERRED)
	board.input_router.policy = LessonPolicy.new(runner)
	layer.bind_board(board)
	return board.session.turn_manager


func _unmount_board() -> void:
	if board == null:
		return
	if is_instance_valid(board):
		if board.is_inside_tree():
			remove_child(board)
		board.queue_free()
	board = null


func _on_exit_pressed() -> void:
	exit_lesson()
	_finish(exit_requested)


## Emit `which`, or with nothing connected to it go back to RETURN_SCENE.
func _finish(which: Signal) -> void:
	exit_lesson()
	if which.get_connections().is_empty():
		NetworkManager.change_scene(RETURN_SCENE)
	else:
		which.emit()

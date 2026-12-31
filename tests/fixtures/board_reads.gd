extends RefCounted

## What a PlayerBoard shows, read back for a test through its public
## read-backs, and the flying cards drawn on a flight stage.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## Whether a card back of `board`'s main deck is slid off its place (a
## shuffle's jostle playing, DeckPile.jostle).
static func deck_jostled(board: PlayerBoardScript) -> bool:
	for back: Control in board.deck_pile().get_children():
		if not is_zero_approx(back.offset_left):
			return true
	return false


## The textures on the whole card backs under `display`
## (`PlayerBoard.deck_display`, its `monster_info_display`).
static func pile_card_backs(display: Control) -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	for back: TextureRect in display.find_children("*", "TextureRect", true, false):
		out.append(back.texture)
	return out


## How many rage-card faces `board`'s rage stack draws (at most
## PlayerBoard.RAGE_STACK_LAYERS; its badge counts every card).
static func rage_faces_shown(board: PlayerBoardScript) -> int:
	return board.rage_faces().filter(func(face: Control) -> bool: return face.visible).size()


## The names of `board`'s RageDisplay rows, top first (the viewer's board
## puts RageTitle last, another seat's ThreatRow; PlayerBoard.viewer_seat).
static func rage_row_order(board: PlayerBoardScript) -> Array[String]:
	var out: Array[String] = []
	for child: Node in board.get_node("LayoutContainer/RageDisplay").get_children():
		out.append(String(child.name))
	return out


## How `board`'s CPDisplay aligns its rows (another seat's board: to the
## bottom, toward the centre divider).
static func cp_alignment(board: PlayerBoardScript) -> BoxContainer.AlignmentMode:
	return (board.get_node("LayoutContainer/CPDisplay") as VBoxContainer).alignment


## The card control on top of `board`'s field place `area` / `index` (a
## zone's top battle card, a strategy card; the monster's card whatever
## `index`), or null for none.
static func card_at(board: PlayerBoardScript, area: String, index: int) -> Control:
	if area == LogPlace.AREA_MONSTER:
		return board.monster_card if is_instance_valid(board.monster_card) else null
	var place := board.flight_place(area, index) as FieldPlace
	return place.slot_card() if place else null


## The texture a Card shows as its back (Background/CardBack): the custom
## or the default back, for custom card-back mode 1; null for none.
static func card_back_texture(card: Control) -> Texture2D:
	var back := card.get_node_or_null("Background/CardBack") as TextureRect
	return back.texture if back else null


## The flying cards drawn on `stage` (top_level, not freed), in tree order:
## the stand-ins places made and have not handed over, and the queue's
## flights.
static func stand_ins(stage: Node) -> Array[Control]:
	var out: Array[Control] = []
	for child in stage.get_children():
		if child is Control and (child as Control).top_level and not child.is_queued_for_deletion():
			out.append(child as Control)
	return out

class_name BoardZ
extends RefCounted

## The board's draw layers: every `z_index` the game board, its cards and
## the replay viewer set comes from here
## (hunterdurbin/godzilla-sim-issue-tracker#255; `check_board_z.py` bans a
## raw number). The board has no CanvasLayer: everything is a Control under
## the GameBoard (z 0), so these values are absolute, and a tie is drawn in
## tree order. A `top_level` item (every flight card) at a tie draws over a
## non-top-level one, and over an earlier-added top_level sibling: never
## rely on a tie between bands.
##
## Bands, bottom to top:
##
## | z | Band | What |
## |---|---|---|
## | 0 | BOARD | the board, its slots, the cards in them |
## | 0..49 | HAND_FAN_MAX | a hand card: its index in the fan, capped |
## | 50 | HOVER, MOBILE_CHROME | a lifted (hovered) card; mobile "..." button, phase label |
## | 55 | HUD | effect stack, first-player UI |
## | 56 | CHOICE | choice panel, selection rows, mobile stacks/prompt, FAB backdrop |
## | 57 | MOBILE_FAB | mobile action buttons |
## | 58 | TOTAL_BREAKDOWN | a CP / threat total's breakdown: scrim, corner badges, pill (TotalBreakdownBadges) |
## | 60 | LOG_OUTLINE | the log's hover outline |
## | 61 | MOBILE_VIEW_TOGGLE | |
## | 90 / 91 | TOAST / TOAST_TOGGLE | turn toast, mobile log/CP/tracker panels / their toggles |
## | 100 | DRAG | a dragged card |
## | 120 | FLIGHT_STAND_IN | a flight card waiting to take off; a landed card parked for its next flight |
## | 105..119 | stand_in_z(depth) | a field place's stand-in, `depth` (1 and up) under FLIGHT_STAND_IN |
## | 125 | FLIGHT | a flight card on its way (direct, vanish, reveal, rage face) |
## | 130 | SHOWCASE | the card a Showcase plays |
## | 140 | PROMPT_OVERLAY, HOVER_PREVIEW, END_GAME, GAMEPAD_CURSOR | the surfaces a person opens: card select, deck search, deck arrange, grid viewer, board editor; the hover preview; the end-game panel; the pad cursor |
## | 145 | MINIMIZE_CHIP | above the passive viewers, so it stays clickable |
## | 150 | BANNER | the active-ability banner: it labels a prompt overlay (140), so it sits over the prompts and so over the flights too |
## | 160 / 161 | MOBILE_MENU_BACKDROP / MOBILE_MENU | the open mobile "..." menu: its backdrop takes every press beside it, so it covers all a press could seem to reach |
## | 200 | CARD_ZOOM | card zoom |
## | 210 | RECONNECT | the reconnect overlay: over all of the match, and clear of the zoomed card's adornments |
## | 220 | MOBILE_CHAT | the open mobile chat bar, usable while the reconnect overlay is up (hunterdurbin/godzilla-sim-issue-tracker#412) |
## | 250 | NAV_DEBUG, PAD_HINT_ROW | the pad-nav debug overlay; the replay viewer's pad hints |
##
## Flights sit above the board, the hand, the HUD and a drag, and below
## everything a person opens (Q306): a card never flies across a deck
## search or a zoomed card. Inside the flight band a Showcase tops every
## other flight card, and a card on its way tops every card still waiting,
## whatever order they were made in (a top_level card's tie goes to the
## later one: a follow-up's stand-in, made when its flight is queued, used
## to cover the Showcase before it).
##
## Adornments are relative to their card or slot (z_as_relative): SLOT_HIGHLIGHT
## over a held card (0), CARD_ATTENTION over the card's art.
##
## Replay viewer (the board's card list and zoom over the same flights):
## REPLAY_LOG_OUTLINE under a hover, REPLAY_PREVIEW just under the card list
## (PROMPT_OVERLAY).
##
## The higher-z-is-not-input-priority gotcha still holds: GUI picking is
## tree order (scenes/README.md § Presentation gotchas).
##
## Shared beyond the board: scenes/cards (Card, CardManager), scenes/slots
## (Slot), the replay viewer and, through Card, the deck builder draw with
## these values too, so a change here moves them as well (Q320). It lives in
## scenes/board because the board is what the bands are ordered for.

const BOARD := 0
const HAND_FAN_MAX := 49
const HOVER := 50
const MOBILE_CHROME := 50
const HUD := 55
const CHOICE := 56
const MOBILE_FAB := 57
const TOTAL_BREAKDOWN := 58
const LOG_OUTLINE := 60
const MOBILE_VIEW_TOGGLE := 61
const TOAST := 90
const TOAST_TOGGLE := 91
const DRAG := 100
## A waiting flight card, and a landed card parked for its next flight.
const FLIGHT_STAND_IN := 120
## How far down a field place's stand-in goes (`stand_in_z`): the band stays
## above DRAG.
const STAND_IN_DEPTH_MAX := 15
const FLIGHT := 125
const SHOWCASE := 130
const PROMPT_OVERLAY := 140
const HOVER_PREVIEW := 140
const END_GAME := 140
const GAMEPAD_CURSOR := 140
const MINIMIZE_CHIP := 145
const BANNER := 150
const MOBILE_MENU_BACKDROP := 160
const MOBILE_MENU := 161
const CARD_ZOOM := 200
const RECONNECT := 210
const MOBILE_CHAT := 220
const NAV_DEBUG := 250
## The replay viewer's pad hint row.
const PAD_HINT_ROW := 250

## Relative adornments.
const SLOT_HIGHLIGHT := 2
const CARD_ATTENTION := 3
## A caption over its selection row (relative).
const CAPTION := 1

const REPLAY_LOG_OUTLINE := HOVER - 1
const REPLAY_PREVIEW := PROMPT_OVERLAY - 1


## A hand card's z: its fan index, capped under HOVER.
static func hand_fan_z(index: int) -> int:
	return clampi(index, BOARD, HAND_FAN_MAX)


## A field place's stand-in's z, `depth` stand-ins down (clamped to
## 1..STAND_IN_DEPTH_MAX). Depth starts at 1 (FieldHolds.depth), so the first
## stand-in is drawn under FLIGHT_STAND_IN and never ties with a landed card
## parked there (Q321).
static func stand_in_z(depth: int) -> int:
	return FLIGHT_STAND_IN - clampi(depth, 1, STAND_IN_DEPTH_MAX)

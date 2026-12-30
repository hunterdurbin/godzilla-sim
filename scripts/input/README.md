# scripts/input — Controller/Gamepad Input

Two-layer action design (ported from Slay the Spire 2's input architecture):
physical `controller_*` actions are the ONLY ones bound to joypad events in
`project.godot`; game code listens exclusively to logical `pad_*` actions,
which `GamepadInput` injects at runtime. Rebinding is therefore a dictionary
swap, and every glyph re-resolves through one `input_rebound` signal.

## Files

| File | Role |
|---|---|
| `gamepad_input.gd` | Autoload **GamepadInput**. Translates physical presses/releases into logical `InputEventAction`s (`Input.parse_input_event`), mirrors `pad_confirm`/`pad_cancel`/`pad_nav_*` onto `ui_accept`/`ui_cancel`/`ui_*` (those ui_ actions are keyboard-only in `[input]`, so the mirror is the only joypad path — no double-firing), injects left-stick nav, runs the hold-repeat timer (joypad events never echo), detects the controller type from the joy name, and owns rebinding (`rebind`, `begin_capture`, `reset_to_defaults`; persisted per controller type in GameSettings `[controller]`). **`set_stick_nav_suppressed(bool)`** turns the left-stick→`pad_nav_*` injection off while a surface polls the raw axes itself (the card zoom overlay pans with it; dpad nav is unaffected) — flushing held directions with release twins so hold-repeat can't fire phantoms; `GLYPH_ONLY` maps the display-only `pad_stick_pan`/`pad_stick_zoom` pseudo-actions to the lstick/rstick glyphs for hint rows. Text fields: LineEdits fence pad actions only while `is_editing()` — a **meshed** field (focus_neighbor wired) can hold pad focus idle (GamepadHelper unedits it on arrival so passing through never pops a virtual keyboard), A starts editing (swallowed; this is where platform OSKs appear), and any dpad/B/select press while editing unedits in place, keeping the cursor on the field. Unmeshed fields (board chat, dialog inputs) keep focus-means-typing and the escape releases focus. Editable TextEdits always fence while focused. |
| `glyph_db.gd` | `@tool` static lookup: physical action → glyph texture per controller type, joy-name → type detection, default logical→physical map. @tool-safe (no autoloads) so the editor can preview real glyphs. Steam Input aware: "Steam Virtual Gamepad" names resolve the real hardware via `Input.get_joy_info()` vendor ids (fallback xbox — Steam emulates XInput); "Steam Deck" maps to the `generic` set, which is Kenney's Steam Deck art. Options → Controller has a manual "Button Icons" override (`GameSettings.controller_glyph_style`) for masked devices. Full Steam Input API is a future stage: `docs/steam_input_api.md`. |
| `android_joy_axes.gd` | `class_name AndroidJoyAxes` — static fix for Android pads on Godot's "Default Android Gamepad" fallback (godotengine/godot#56181): Godot numbers Android axes by SORTED `AXIS_*` id, so pads reporting triggers as GAS/BRAKE arrive with LT/RT swapped. `query_device_axes()` reads each device's real axes through `JavaClassWrapper` (`toArray()`, not `List.get` — `Object.get` shadows it); `mapping_for()` builds a per-GUID mapping only when the fallback would misread the pad. `GamepadInput._fix_android_axis_order()` applies it on startup/connect to pads with `is_joy_known() == false` and logs the axes either way. Pure logic unit-tested in `tests/unit/gamepad/test_android_joy_axes.gd`; the Java query only runs on device. |
| `controller_glyph.gd` | `class_name ControllerGlyph` — the WYSIWYG scene-embedded glyph (`TextureRect`). In the editor it previews the actual Kenney texture for its exported `action` (`preview_type` flips art sets). At runtime it is visible only in gamepad mode, hides while its parent button is disabled, and refreshes on device switch / type change / rebind. Runtime-built UI constructs it with `ControllerGlyph.new()`. A glyph on a button's left edge lies over the button, not beside its label: `ControllerGlyph.label_room(button)` is the width the label must leave it (0 without a controller); the board's desktop action buttons do (`BoardLayoutController.keep_labels_beside_glyphs`). |

Related pieces elsewhere:

- `scripts/services/gamepad_helper.gd` — autoload **GamepadHelper**: last-used-
  device detection (gamepad vs mouse/touch; desktop-only mouse warp + cursor
  hide), the LIFO **focus-context stack** (screens/modals push a provider
  Callable; `refocus()` grabs focus only in gamepad mode so pointer users
  never see rings), **the waking press** (after the mouse or a touch, the
  first A or dpad press only shows the cursor, on the board as on the menu
  screens; the next one acts: the flip releases focus before the injected
  twins land, and the board skips them for `TAKEOVER_GRACE_FRAMES`;
  hunterdurbin/godzilla-sim-issue-tracker#358),
  `make_pad_focusable(control)` for controls that must
  stay `FOCUS_NONE` under the mouse, and **`register_modal(surface)`** — the
  one-liner every dialog/popup/prompt uses to take controller focus while
  visible (default providers: ConfirmationDialog → Cancel, AcceptDialog →
  OK, PopupMenu → self-navigating). `gui_focus_owner()` is the
  embedded-window-aware focus lookup (dialogs are their own viewports).
  For Window surfaces, `register_modal` also forwards `window_input` back
  through the device tracker and `GamepadInput.translate_event` — a focused
  embedded Window swallows input BEFORE the root viewport's
  `_input`/`_unhandled_input` stages, so without the forwarding the pad is
  dead inside every dialog — and hooks the window's own `gui_focus_changed`
  into the LineEdit unedit fence (an embedded Window is its own viewport,
  invisible to the root-viewport hook, so meshed fields inside dialogs
  would otherwise start editing when the dpad lands on them).
  **`wire_pad_close(popup, on_close)`** is the one-liner B-close: it acts on
  the LEADING cancel press (`is_cancel_press` — the raw physical button
  pad_cancel is bound to, the injected `pad_cancel`, or a keyboard-ESC
  `ui_cancel`) and calls `swallow_cancel_twins()` so the mirrored twins that
  follow die everywhere (`is_swallowed_cancel` checks in handlers plus a
  root `_input` eater) instead of leaking into the surface underneath. It
  refuses to close while a text field is editing — B escapes the field
  instead, and `GamepadInput._escape_text_field` stamps the same swallow so
  the escape press can't also close. Screen-level back handlers follow the
  same pattern in `_unhandled_input` (act on `pad_cancel`/`ui_cancel`,
  check `is_swallowed_cancel` first, stamp on action). A on the focused
  button remains a valid pad path out of any dialog (`close_on_escape`
  only reacts to real key events, not the mirrored `ui_cancel` action).
- `scenes/deck_builder/` — the deck builder meshes both card grids and all
  chrome with `OverlayGridUtil.wire_band_stack` (wrappers opt in via
  `GRID_CARD_META`), LB/RB cycle left panel / deck / pool,
  X (`pad_end_main`) is the contextual secondary (remove-all / To Main /
  To Monster / remove-from-pool), and `DeckBuilderPadHints` feeds the
  bottom hint row. Regression test:
  `tests/ui/DeckBuilderPadNavTest.tscn` (headless).
- `scenes/deck_builder/deck_list_view.gd` — the deck-picker expanded gallery
  (opened from the pickers on the main menu, lobbies, and deck builder)
  self-meshes on every rebuild (`_wire_pad_mesh`): the host `✕` band
  (injected via `extra_top_band`), the search/format/density row, then one
  band per folder header / deck row (rows carry their `⋯` button, exposed by
  `DeckRow.pad_focus_targets()`). The outer view's `_unhandled_input` closes
  the overlay on the LEADING `pad_cancel` (swallowing twins; text editing
  defers to the escape fence). `FolderPickerDialog` meshes its folder
  choices / new-folder edit / OK-Cancel and gets `wire_pad_close`
  (`queue_free` — the dialog is transient). Covered by the gallery tour in
  `tests/ui/DeckBuilderPadNavTest.tscn`.
- `scenes/menus/extras.gd` — the Extras screen and all of its runtime-built
  PopupPanel sub-views (replay/save/log lists, hosting lobby, confirm/label/
  player-choice dialogs) are pad-navigable: each popup passes a provider to
  `register_modal` (lists land on the first row's info button, confirms on
  Cancel), `PadRowList` (`scenes/menus/pad_row_list.gd`) re-meshes the rows
  of every list after each rebuild (with (row, col) pad-cursor restore and
  scroll follow-focus), `SavedMatchList` wires the replay and save lists and
  their dialogs with it, and
  `GamepadHelper.wire_pad_close` gives every popup the leading-pad_cancel
  B-close — with real teardown where Cancel has one (hosting lobby
  disconnects, log list frees). Regression test:
  `tests/ui/ExtrasPadNavTest.tscn`.
- `scenes/tutorial/lesson_select.gd` — lesson select: a screen focus
  context landing on the lesson last played (else the first available one
  not completed); an explicit mesh, rows column-major in two columns (↑/↓
  in a column, Back below it; ←/→ to the same line, clamped), outer edges
  self-loop; "Coming soon" rows take focus but are disabled. A starts the
  lesson, B (leading `pad_cancel`, twins swallowed) → main menu; while a
  lesson is hosted the board and the lesson layer own the pad. Regression
  test: `tests/ui/LessonSelectPadNavTest.tscn`.
- `scenes/board/modules/end_game_controller.gd` — the end panel's rematch
  deck pick: no explicit neighbours: Godot's geometric focus takes the
  pad from Rematch (focused at the match end, the end panel's
  `register_modal` provider) to the picker button
  (`DeckListView.pad_focus_targets()`) on D-pad up or left, and back on
  down or right; A opens the
  deck list, A on a row picks it and focus returns to the picker.
  Regression test: `tests/ui/RematchPickerPadNavTest.tscn` (solo desktop
  layout; hunterdurbin/godzilla-sim-issue-tracker#356).
- `scenes/replay/replay_viewer.gd` — screen focus context landing on
  Play/Pause; one `wire_band_stack` mesh over Exit / both hand rows /
  transport buttons / the two sliders (sliders sit in their OWN bands —
  they consume ←/→ for their value, so ↑/↓ is the only way on and off).
  Hand rows rebuild every snapshot: `_render_snapshot` re-meshes and
  restores the pad cursor by (grid, index). Bumpers step one snapshot
  (LB back / RB forward) and triggers jump a whole turn (LT / RT) from
  anywhere on the screen, gated on being the top context. Hand cards are
  `make_pad_focusable`d — focus mirrors hover (preview + scroll-into-view),
  Y zooms via the card's focused `pad_inspect` path. The board's
  `CardZoomOverlay` is registered here as a null-provider modal and its
  `handle_input` swallows the pad twins (focus stays on the card behind the
  dim); the card list is the board's `card_grid_viewer.gd`, with its own
  mesh and focus context. `_input` closes the zoom, then the list, on B /
  Esc. Each overlay shows its own hint row; `ReplayViewerPadHints` feeds
  the bare screen's, hidden while one is open. At an All Together
  table the seat picker's buttons join the top row beside Exit (A picks a
  seat and the cursor stays on its button) and the one hand panel is the
  watched seat's (hunterdurbin/godzilla-sim-issue-tracker#346). Regression
  tests: `tests/ui/ReplayViewerPadNavTest.tscn`,
  `tests/ui/ReplayViewerAtPadNavTest.tscn` (All Together).
- `scripts/input/cursor_map.gd` — **CursorMap**: generic directional
  navigation graph (element id → up/right/down/left candidate lists).
  Multi-candidate directions tie-break by the **last-10-visited history**
  (the cursor returns where it came from), then list order; invalid/hidden
  elements are traversed *through* (same direction, bounded, cycle-guarded)
  rather than blocking. `set_map()` swaps edges without losing history.
  Menu/UI maps plug into the same class later.
- `scenes/board/modules/board_nav_graph.gd` — **BoardNavGraph**: builds the
  ONE graph covering everything the cursor can rest on — both playmats
  (`bot_*`/`top_*` visual ids), hand cards (`hand_<i>`), the opponent's
  fan (`opp_hand_<i>`, above the top playmat — wired in ALL play modes so
  the graph never splits by mode; roam/zoom only, plays stay prefix-gated
  to `hand_<i>`), action-panel
  buttons + hand stacks (`ap_*`), the corner utility column (`sys_*` — on
  mobile the runtime-built chrome instead: `sys_menu` "..." menu, `sys_cp` /
  `sys_log` / `sys_turns` tray toggles, `sys_view` board-view cycle, resolved
  to MobileLayout's and MobileTrays' buttons), the
  log/chat panel (`log_panel`), tracker labels (`trk_<i>`), choice
  buttons (`choice_<i>`), pending-effect stack rows (`stack_<i>`, chained
  into `choice_0` while a choice is open) and the prompt-preview mini cards
  (`hint_<i>`, the "Effect source" row above the action prompt — only
  mapped while a prompt shows them). To change where the cursor goes,
  edit its tables (`PLAYMAT`, `DESKTOP_UI`, `MOBILE_UI`; `ZONE_JAIL_EDGES`
  is dormant — zone prompts free-roam now, see below); the
  `"hand"`/`"opp_hand"`/`"tracker"` sentinels expand at build time
  (nearest-card-by-X fan entry). @tool-safe and pure — unit tests and the
  editor overlay feed it fake rects.
  **All Together** (ctx `row_boards` ≥ 2; hunterdurbin/godzilla-sim-issue-tracker#232,
  hunterdurbin/godzilla-sim-issue-tracker#211 row 22): the `top_*` table is
  copied once per opponent board of the row, `top0_*` (the next player, left)
  … `top<n-1>_*` (the previous player, right), BoardTargets resolving each
  to its seat. Right off a board's right column (monster deck / strategy
  column) enters the next board's left column (discard / deck) and left
  comes back; the row's top line has nothing above it; the row's lower line
  and your board's upper line meet at the nearest element by center X
  (`ROW_LOWER_LINE` / `BOT_UPPER_LINE`), and every other edge into the
  two-seat `top` board (log, system column, stack, tracker) goes to its
  nearest copy. The opponents' hands are no cursor stops there (face down
  over their own boards; no `opp_hand_<i>` row) and the acting hand is the
  bottom fan. Tests: `tests/unit/gamepad/test_board_nav_graph.gd`
  (`test_all_together_*`).
- `scenes/board/modules/gamepad_board_nav.gd` — board cursor driven by the
  graph; consumes `pad_nav_*`/`pad_confirm`/`pad_end_main`/LT/RT and names
  the element under the cursor to `BoardInputRouter` (ADR 0009,
  hunterdurbin/godzilla-sim-issue-tracker#182), which makes the intent a
  click there makes: `press_button` (a router-owned button runs its own
  handler, a choice button is the open ChoiceAsk's CHOICE_OPTION gesture
  (`ChoicePanel.option_of`), so it answers; chrome — hand sort/toggles, trays,
  menus — is the one press still synthesized, inside the router),
  `pick_hand_card`, `zone_slot_clicked` / `strategy_slot_clicked` /
  `pile_clicked` / `place_zoomed`, and
  `play_hand_card` for the hovered play (A / LT / RT on a hand card in free
  browse: `BEGIN_ACTION` with `source=pad`, then the card's pick; a pick the
  IntentPolicy refuses is refused, and a card the action's card pick would
  not offer (`ActionOffers.offers_hand_play`: rules + policy) opens
  nothing, both before the action begins,
  hunterdurbin/godzilla-sim-issue-tracker#184). The nav fakes no pointer
  press — `pressed.emit()`, `simulate_click()` or `select_card_at()` in it
  fails `scripts/tools/check_board_intents.py`. Free-browse A on a slot,
  the discard or the monster deck makes the click the pointer makes there
  (the router's order: the F4 editor, an ask that takes the slot, else a
  read-only `INSPECT`, which opens LookController's viewer), and Y on a
  slot or the discard pile its `place_zoomed` (an `INSPECT` zoom;
  hunterdurbin/godzilla-sim-issue-tracker#279). **THE FOCUS INVARIANT**: while
  the board is the top focus context, no control holds real focus (its
  provider answers null) — mirrored `ui_*` events therefore can't
  double-drive anything. Pad A still arrives twice (`pad_confirm` + the
  mirrored `ui_accept`), so should focus ever leak onto a board button the
  router's twin guard backs the invariant up: a commit identical to one
  already submitted that frame is dropped before the policy sees it. Real focus
  exists only inside registered modals and the chat LineEdit while typing.
  Device takeover enforces it symmetrically (GamepadHelper): flipping to
  pointer releases focus, and flipping back to gamepad releases whatever a
  mouse click focused in between (the pointer-flip release runs BEFORE the
  click lands on its button) — otherwise the `ui_*` mirrors walk a second
  focus ring around the panel next to the cursor. Provider-backed contexts
  re-grab via the deferred `refocus()`.
  The open ask (BoardAsks: an engine prompt or a play stage; GameBoard
  announces it as `ActionOffers.selection_context_changed`, mode =
  its kind) picks where the cursor lands and which elements confirm acts
  on. Zone and strategy targeting
  (`card_to_zone`/`zone_target`/`zones_target`/`strategy_target`/`play_strategy`)
  leave the WHOLE board walkable — the player can inspect any state
  mid-decision; the prompt's element set only picks the landing element and
  gates confirm (A off the valid set is a no-op — the router makes no pick
  for a slot the ask does not take; every gesture names its board, so an
  opponent zone at the same index can't misplay a `card_to_zone`).
  The cursor can also rest on the prompt's own `hint_<i>` preview cards
  (effect source / card being placed): landing mirrors the card to the big
  right-side preview, and A and Y both open the read-only zoom — never a
  selection.
  Hand picks (`hand_select`, and the hand card and hand discard prompts
  `hand_card_selection` / `hand_discard`, HandCardAsk / HandDiscardAsk in
  BoardAsks) jail the cursor to the hand row and land it on the first
  selectable card; A on one is the click's pick
  (`BoardInputRouter.pick_hand_card`, which tries the open ask's
  `BoardGesture.hand_card` first). A hand discard's toggle leaves the
  cursor where it is (a picks-only redraw is not re-announced); End Main /
  Confirm confirms the picks.
  The All Together **choose-opponent** prompt (`opponent_choice`,
  OpponentChoiceAsk in BoardAsks) free-roams too: the cursor lands on the first lit
  card of a target pick (else Zone 3 of the first candidate) and stays on
  the board it is on for the next card of a pick; the candidate whose board
  the cursor is on is ringed bold, and A anywhere on a candidate's board
  picks that player (on a lit card, the card too): the cursor's element is
  a `BoardGesture` on its board, `BoardAsks.point` while it rests there and
  `BoardInputRouter.ask_gesture` on A, as the pointer's hover and click
  are. B does nothing — the choice is mandatory.
  The **choice** prompt (`choice`, ChoiceAsk in BoardAsks) jails the
  cursor onto its panel's `choice_<i>` buttons (and the `stack_<i>` rows),
  landing on `choice_0`; A on one is its click (the option's gesture, a
  disabled one refused by the policy). The ask's redraws (a card flight
  ending, a policy change) only re-enable options and are not
  re-announced, so the cursor and a Select-toggle roam stay put. B does
  nothing — the choice is mandatory.
  **Opponent hand** (`opp_hand_<i>`): the other seat's fan is a nav row in
  every play mode, and it behaves like the local hand — no auto-expand, the
  hover raise is the indicator (the toggle button expands the fan
  manually). A and Y both open the read-only zoom on face-up cards and are
  no-ops on face-down ones (multiplayer), so the row can never play or
  select anything. The two fan rows are placed GEOMETRICALLY (`hand_at_top`
  ctx flag, derived from `_side_for_pid(_hand_pid())`): whichever fan
  physically sits below the bottom board takes the bottom slot and the one
  above the top board the top slot — so in a hotseat P2 turn the acting
  `hand_<i>` row (P2's top fan) wires to the top board and `opp_hand_<i>`
  (P1's bottom fan) to the bottom board, while every play/prompt gate keeps
  keying off the `hand_` prefix.
  The old sealed-graph jail (`BoardNavGraph.ZONE_JAIL_EDGES` via the
  `zone_jail_side` ctx key) is dormant: the live board always passes `""`.
  The remaining prompts still jail movement — hand modes to the valid
  cards, choice/confirm onto the `choice_<i>` / Confirm button nodes (the
  choice jail also spans the `stack_<i>` rows).
  **Finalizing multi-selects**: X (`pad_end_main` →
  `GamepadBoardNav._press_primary()`) presses Confirm/Skip from
  anywhere (`zones_target`, hand multi-discard, skip-able prompts) — no
  need to walk to the button, though during free-roam prompts the cursor
  can also reach Confirm and press it with A. The Confirm button's
  ControllerGlyph is context-aware (`_emit_ctx` flips its `action`):
  it shows `pad_end_main` during those prompts and `pad_confirm` only in
  the pass-confirmation jail, where the cursor sits on the button itself.
  **Select toggle**: while the effects area is up (choice prompt, or
  pending-effect rows in free browse), Select cycles the cursor between it
  and the board, remembering both sides; during a mandatory choice the
  board side is a READ-ONLY roam (dpad + Y; A opens the pile/stack viewers
  like the mouse; X/LT/RT dead, B or Select
  returns) — `OverlayHintRow`s inside both panels show the Select glyph
  naming the destination. Free browse covers every stop with live top-card
  preview; hovering a hand card raises it via the card's own mouse-hover
  handlers, and the cursor follows its card ref across sorts. When the
  hovered card is played, the cursor moves to the card on its left, else
  its right, else the Sort button; when the button under the cursor
  disables (`action_buttons_changed`), it relocates deterministically
  (history → spatial neighbor → End Main → Z2).
- `scenes/board/modules/hand_hint_bar.gd` — **HandHintBar**: bottom-left
  glyph+label cluster (A Play / LT Rage / RT Invade) while the cursor
  free-browses a hand card on the local player's action; rows filtered per
  card through `ActionOffers.hand_card_hint_actions()` (button-enabled
  state doubles as the "awaiting main-phase action" gate, so pending
  effects/prompts and the opponent's turn blank it). Hidden on mobile and in
  pointer mode.
- `scenes/board/modules/nav_debug_overlay.gd` — **NavDebugOverlay**: F3 in
  a run from the editor paints the live graph over the board (green = cursor,
  blue = valid, red = prompt-jailed, gray = hidden; edge arrows + state
  HUD). In the editor, check `editor_preview` on the GameBoard.tscn node to
  render the static tables. `scripts/tools/nav_graph_audit.gd` (File > Run)
  lints the tables for dangling/one-way/unreachable edges.
- `scenes/board/overlays/` — every in-game modal overlay is pad-navigable:
  card grids + their chrome (toggles / Skip / Confirm / Close) mesh into one
  focus_neighbor cycle via `OverlayGridUtil.wire_overlay_focus`, each
  overlay is a registered modal (focus context suspends the board cursor,
  View Board minimize pops it, B restores via the chip), deck arrange has an
  A-toggle + LB/RB-reorder model, and the card zoom routes dpad/A/Y
  manually. Details: `scenes/board/overlays/README.md`.
- `scripts/tools/glyph_audit.gd` — EditorScript (File > Run on an open
  scene): lists/audits every ControllerGlyph and batch-switches previews.
- Glyph art: `assets/ui/input_glyphs/<type>/<position>.png` (Kenney Input
  Prompts, CC0 — see ATTRIBUTION.md there). Files are named by PHYSICAL
  position (`face_south.png`); the Switch label swap is baked into the slice.

## Default mapping

A/south = confirm (and, on a hovered hand card, PLAYS it by its type —
monster/battle/strategy) · B/east = cancel · Y/north = inspect/zoom ·
X/west = primary phase button · **LB = focus game log/chat** (lands on the newest
row; dpad up/down steps rows, left/right a row's card chips, the focused
chip shows in the card preview; A enters the chat field, LB/B returns the cursor where it was) · **RB =
focus turn tracker** (dpad walks the labels, A toggles that auto setting,
RB/B returns) — both bumpers work DURING prompts (movement stays inside the
bumper region until return; any prompt jail is restored after) and slide the matching tray open
on mobile. On mobile the tray toggle buttons are also spatial cursor stops
(`sys_log`/`sys_turns`, left/right edge chrome columns) and A on one takes
the SAME bumper path (tray slides in, B returns to the toggle); `sys_cp` /
`sys_view` press like ordinary buttons, and A on `sys_menu` opens the "..."
menu as a registered modal (vertical wrap focus mesh over its six options,
B closes on the leading cancel and the cursor returns to `sys_menu`) ·
LT = pad_play_card_rage (discard hovered monster for rage) ·
RT = pad_play_card_invasion (discard hovered card to invade) · start =
system menu · select = chat, or — while the effects area (choice prompt /
pending-effects panel) is up — cycles the cursor between it and the board
(chat stays reachable via LB → A) · dpad + left stick = navigation (fixed) ·
**sticks in the card zoom**: while the zoom overlay is open the left stick
pans the card (grab-style, dragging the card like touch; nav injection is
suppressed, dpad still browses the modifier rows), the right stick zooms
(up in / down out), and R3 (right-stick press) rotates the card 90° — all
fixed, not rebindable (R3 is deliberately absent from REBIND_CAPTURABLE).
There is NO region/group cycling — the screen layout IS the navigation:
walking off any edge crosses into the neighboring area (board rows ↕ hand ↔
hand buttons ↔ action panel; opponent fan above the top row; log panel
left, tracker/system column right).
Everything except nav is rebindable in Options → Controller. Discard piles
are cursor stops on the board map — confirm on one opens its viewer.

## Testing

`tests/unit/gamepad/` (glyph files exist per type, detect_type table, rebind
swap-on-conflict + persistence, the nav graph incl. the All Together row);
`tests/ui/GamepadBoardNavTest.tscn` boots a solo board and drives the cursor
with injected actions, ending on a four-seat All Together board (the
choose-opponent prompt by pad: landing, walking the row, the next pick
staying on its board, A on an unlit zone and on a lit card). The same runs
headfully, with screenshots, in the verify scenario
`.claude/skills/verify/scenarios/at_choose_opponent.gd`. Headful glyph
placement: the `verify` skill with a synthetic `InputEventJoypadButton` to
force gamepad mode (`GameSettings.use_mobile_layout = true` for mobile).

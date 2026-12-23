class_name IntentPolicy
extends RefCounted

## Decides whether the board runs a BoardIntent (ADR 0009). BoardInputRouter
## asks it before every intent but a read-only one (INSPECT, CHROME: looking
## is never refused) and CONCEDE (a player can always leave; a lesson that
## must not offer it hides the button); this base is the default AllowAll.
## A tutorial lesson installs a subclass naming the one game action its step
## teaches (`GameBoard.input_router.policy`), so the blocking decision stays
## outside GameBoard. A refused intent runs nothing and is signalled
## (`BoardInputRouter.intent_refused`).
##
## The board also asks it, through `BoardInputRouter.allows`, what to offer
## (button enables, selectable hand cards, zone and strategy highlights;
## hunterdurbin/godzilla-sim-issue-tracker#184). Such a probe names only what
## the gesture has chosen so far — a BEGIN_ACTION has no card, a
## PICK_HAND_CARD no zone — so answer each kind for the game action it leads
## to, with the unchosen fields left open. Answer a probe as the gesture
## itself; `BoardInputRouter.policy_answers_changed()` re-asks after your
## answers change.
##
## A policy judges what the intent asks for (kind, seat, action, card, zone,
## prompt, value), never `source`. It does not check legality: the board's
## executors keep the rules gates. Keep it cheap and side-effect free: the
## offer probes call it often.


func allows(_intent: BoardIntent) -> bool:
	return true

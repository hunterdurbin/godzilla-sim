class_name IntentPolicy
extends RefCounted

## Decides whether the board runs a BoardIntent (ADR 0009). BoardInputRouter
## asks it before every intent; this base is the default AllowAll. A tutorial
## lesson installs a subclass naming the one game action its step teaches,
## so the blocking decision stays outside GameBoard.
##
## A policy judges what the intent asks for (kind, seat, action, card, zone,
## prompt, value), never `source`. It does not check legality: the board's
## executors keep the rules gates.


func allows(_intent: BoardIntent) -> bool:
	return true

extends RefCounted
## A mandatory deck search (allow_skip false) with nothing matching still shows
## the deck with a Skip button (CardMover.search_deck; EBP05-014 / Q799), so a
## human is not stuck on dimmed cards. The search then only shuffles.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/search_deck_no_match_skip.gd


func run(v: Node) -> void:
	var never := func(_card: Dictionary) -> bool: return false
	var deck_before: int = v.gs.players[0].main_deck.size()
	var task: Array = [false]
	var search := func() -> void:
		await v.h.search_deck(0, never, "Search for a King Ghidorah card", false)
		task[0] = true
	search.call()  # not awaited: the overlay waits
	await v.wait(2.5)
	v.shot("no_match_search")
	var overlay: Control = v.board.deck_search_overlay
	v.note("OVERLAY_VISIBLE=%s SKIP_VISIBLE=%s" % [overlay.visible, v.board.deck_search_skip.is_visible_in_tree()])
	v.close_overlays()
	await v.wait(1.0)
	v.note("RESOLVED=%s deck %d->%d" % [task[0], deck_before, v.gs.players[0].main_deck.size()])

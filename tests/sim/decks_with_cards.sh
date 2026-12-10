#!/bin/bash
# Rank decklists by how many copies of the given cards they run — pick
# deck1/deck2 (or --pair) for run_sim_diff.sh so the sim actually plays the
# cards a change touched (the default starters rarely do).
#
# Usage: ./tests/sim/decks_with_cards.sh <card_id> [card_id ...]
#   e.g. ./tests/sim/decks_with_cards.sh EBP03-080 ESD01-012 EBP02-077
# Output: copies  distinct/N  deck   (best first; decks with 0 hits omitted)
#   then "NOT IN ANY DECK: <ids>" for cards no deck runs.
#   The deck column is what run_sim_diff.sh / --deck1= expects: a decklist
#   name, @/abs/path for a decklist the game does not read under its name
#   (a same-name one shadows it, or it is only in $SIM_DECKLIST_DIR), or
#   @tests/sim/decks/<file>.deck for the committed decks.
# Scans every folder of the user's decklists (the Godot user-data decklists
# dir on macOS / Linux, then $SIM_DECKLIST_DIR when set; decklists.py) and
# tests/sim/decks/. Card ids are base ids
# (EBP03-080). A card in no deck: add a coverage deck to tests/sim/decks/
# (see tests/sim/README.md) rather than a throwaway in the user's decklists.
set -u

[ "$#" -ge 1 ] || { sed -n '2,19p' "$0"; exit 2; }

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
DECKLISTS="$(python3 "$REPO/tests/sim/decklists.py" list)" || exit 1
[ -n "$DECKLISTS" ] || echo "No user decklists in: $(python3 "$REPO/tests/sim/decklists.py" dirs | paste -sd ',' -) (set SIM_DECKLIST_DIR); scanning tests/sim/decks only" >&2

# One space-separated list, whatever whitespace the caller used: ids built
# with `grep | tr` arrive newline-separated, which awk -v rejects.
IDS=$(printf '%s ' "$@" | tr -s '[:space:]' ' ')
IDS="${IDS% }"
IDS="${IDS# }"
[ -n "$IDS" ] || { echo "decks_with_cards.sh: no card ids given" >&2; sed -n '2,19p' "$0"; exit 2; }
RANKED=$(
	{
		for f in "$REPO"/tests/sim/decks/*.deck; do
			[ -e "$f" ] && printf '@%s\t%s\n' "${f#"$REPO"/}" "$f"
		done
		# A user decklist with a committed copy (tests/sim/README.md § Decks) is
		# listed once, under the committed spec.
		[ -n "$DECKLISTS" ] && printf '%s\n' "$DECKLISTS" | while IFS=$'\t' read -r name f; do
			for c in "$REPO"/tests/sim/decks/*.deck; do
				cmp -s "$f" "$c" && continue 2
			done
			printf '%s\t%s\n' "$name" "$f"
		done
	} | while IFS=$'\t' read -r name f; do
		awk -v ids="$IDS" -v name="$name" '
			BEGIN { n = split(ids, want, " "); for (i = 1; i <= n; i++) w[want[i]] = 1 }
			$2 in w { copies += $1; if (!seen[$2]++) distinct++; hit[$2] = 1 }
			END {
				if (copies > 0) {
					printf "%3d  %d/%d  %s\t", copies, distinct, n, name
					for (id in hit) printf "%s ", id
					printf "\n"
				}
			}
		' "$f"
	done | sort -k2,2nr -k1,1nr
)
[ -n "$RANKED" ] && printf '%s\n' "$RANKED" | cut -f1

MISSING=""
for id in $IDS; do
	printf '%s\n' "$RANKED" | cut -f2 | grep -qw -- "$id" || MISSING="$MISSING $id"
done
[ -z "$MISSING" ] || echo "NOT IN ANY DECK:$MISSING"

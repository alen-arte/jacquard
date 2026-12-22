#!/bin/sh
# Jacquard: git's merge driver for a project's roadmap in the personal layer (layer-git.sh). The status index is worked
# out from the items, and every session rewrites it: it is left out of the three versions, the rest is merged, and it
# is written again. When the same lines changed on both sides the index stays empty until the join is finished
# (wait.sh › finish_waiting).
# Usage: roadmap-merge.sh <base> <ours> <theirs>   the result goes to <ours>; exit 0 merged, 1–127 conflicts, more: an error
here="$(cd "$(dirname "$0")" && pwd)"
t="$(mktemp -d)" || exit 129
trap 'rm -rf "$t"' EXIT
# without_index <file>: the file with nothing between its index marks; as it is when it has not exactly one pair
without_index() {
  if awk -v s="$start" -v e="$end" '$0 == s { o = o "s" } $0 == e { o = o "e" } END { exit (o != "se") }' "$1"
  then awk -v s="$start" -v e="$end" '$0 == s { print; skip = 1; next } $0 == e { skip = 0 } !skip' "$1"
  else cat "$1"; fi
}
start='<!-- status-index:start -->'; end='<!-- status-index:end -->'
without_index "$1" > "$t/base" && without_index "$2" > "$t/ours" && without_index "$3" > "$t/theirs" || exit 129
st=0; git merge-file -q -L "one side" -L before -L "the other side" "$t/ours" "$t/base" "$t/theirs" || st=$?
[ "$st" -lt 128 ] || exit "$st"
cat "$t/ours" > "$2" || exit 129
[ "$st" != 0 ] || sh "$here/../roadmap-index.sh" --write "$2" >/dev/null 2>&1 || true   # a roadmap without the marks has none
exit "$st"

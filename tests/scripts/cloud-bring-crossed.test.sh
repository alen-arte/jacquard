#!/bin/sh
# Tests for `cloud.sh bring` of the personal layer with a crossed history: this computer and a cloud session joined the
# same layer branch, each on its own. It is joined too, and what is checked is the result. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
d=projects/demo/docs
psync() { in_cloud "$cs" sh "$sync" "$@" > "$tmp/out" 2>&1; }
lgit() { (cd "$layer" && git "$@"); }
# crossing <name> [<file for the cloud's own commit> <text>]: a layer branch claude/<name>-left, then a commit both sides
# have; this computer joins the branch over a commit of its own, a cloud session (--start) over another one, and sends it
crossing() {
  other_session "$d/$1-left.md" left "claude/$1-left"
  other_session "$d/$1-both.md" both; run bring || fail "$1 setup: the commit both have: $(cat "$tmp/out")"
  other_session "${2:-$d/$1-cloud.md}" "${3:-cloud}"
  echo here > "$p/docs/$1-here.md"; commit_layer "$1 here"
  lgit fetch -q origin "+refs/heads/claude/$1-left:refs/remotes/origin/claude/$1-left"
  lgit merge -q --no-edit "origin/claude/$1-left" || fail "$1 setup: the computer's join"
  cloud_session "claude/$1"; cloud_link; psync --start || fail "$1 setup: the cloud's join: $(cat "$tmp/out")"
  lgit fetch -q origin
  [ "$(lgit merge-base --all main origin/main | grep -c .)" -gt 1 ] || fail "$1 setup: the history is not crossed"
}

# X1 it comes, this computer's work and the cloud's are both here, and it goes up again
crossing x1
run status || fail "X1 status fails: $(cat "$tmp/out")"
out_has 'stops on' && fail "X1 status says bring would stop: $(cat "$tmp/out")"
run bring || fail "X1 the crossed history stops the bring: $(cat "$tmp/out")"
[ -f "$p/docs/x1-left.md" ] && [ -f "$p/docs/x1-here.md" ] && [ -f "$p/docs/x1-cloud.md" ] || fail "X1 a file is missing here"
lgit merge-base --is-ancestor "$(rmain)" main || fail "X1 the cloud's main is not in this computer's"
(cd "$w" && sh "$sync" > "$tmp/out" 2>&1) || fail "X1 the backup does not go up after: $(cat "$tmp/out")"
[ "$(rmain)" = "$(lhead)" ] || fail "X1 both mains are not the same"

# X2 the check is on the result: a change this computer never takes is still refused, whichever base it hides behind
crossing x2 "$d/x2-cloud.md" fine
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"; cloud_commit "$tmp/os" "$d/api.key" k; cloud_send "$tmp/os" main
h="$(lhead)"; run bring && fail "X2 a key comes in through a crossed history"
[ "$(lhead)" = "$h" ] && [ ! -e "$p/docs/api.key" ] || fail "X2 the layer changed"
out_has 'api.key' || fail "X2 names it: $(cat "$tmp/out")"
(cd "$tmp/os" && git rm -q "$d/api.key" && git commit -q -m out); cloud_send "$tmp/os" main
run bring || fail "X2 without the key it does not come: $(cat "$tmp/out")"
(cd "$w" && sh "$sync" > "$tmp/out" 2>&1) || fail "X2 the backup does not go up: $(cat "$tmp/out")"

# X3 another project's changes not backed up stay as they are
crossing x3; echo dirty >> "$layer/projects/other/index.md"
run bring || fail "X3 stops: $(cat "$tmp/out")"
grep -q dirty "$layer/projects/other/index.md" || fail "X3 the other project's change is lost"
lgit checkout -q -- projects/other/index.md; (cd "$w" && sh "$sync" > "$tmp/out" 2>&1) || fail "X3 the backup does not go up: $(cat "$tmp/out")"

# X4 the same lines on both sides: nothing done, the files named, nothing half done
printf 'a\nb\nc\n' > "$p/docs/x4.md"; commit_layer x4; lgit push -q origin main
crossing x4 "$d/x4.md" "$(printf 'a\ncloud\nc')"
printf 'a\nhere\nc\n' > "$p/docs/x4.md"; commit_layer "x4 here too"; h="$(lhead)"
run bring && fail "X4 the same lines come in"
[ "$(lhead)" = "$h" ] && out_has "$d/x4.md" || fail "X4 the layer stays, the file is named: $(cat "$tmp/out")"
[ -z "$(lgit status --porcelain)" ] || fail "X4 something was left half done: $(lgit status --porcelain)"
printf 'a\ncloud\nc\n' > "$p/docs/x4.md"; commit_layer "x4 settled"; run bring || fail "X4 settled, it does not come: $(cat "$tmp/out")"
(cd "$w" && sh "$sync" > "$tmp/out" 2>&1) || fail "X4 the backup does not go up: $(cat "$tmp/out")"

# X5 the roadmap's index, rewritten on both sides (no crossing): both items come, the index is right
rmap() { printf '<!-- status-index:start -->\nx\n<!-- status-index:end -->\n\n- %s **R1 · One.**\n  a\n  b\n  c\n  d\n- %s **R2 · Two.**\n' "$1" "$2" > "$3"; sh "$kit/scripts/roadmap-index.sh" --write "$3" >/dev/null; }
rmap ⬜ ⬜ "$p/docs/roadmap.md"; commit_layer x5; lgit push -q origin main
rmap ✅ ⬜ "$tmp/theirs"; other_session "$d/roadmap.md" "$(cat "$tmp/theirs")"
rmap ⬜ 🚀 "$p/docs/roadmap.md"; commit_layer "x5 here"
run bring || fail "X5 the index stops the bring: $(cat "$tmp/out")"
grep -q '^- ✅ \*\*R1' "$p/docs/roadmap.md" && grep -q '^- 🚀 \*\*R2' "$p/docs/roadmap.md" || fail "X5 both items are here"
sh "$kit/scripts/roadmap-index.sh" --check "$p/docs/roadmap.md" >/dev/null || fail "X5 the index is not up to date"

# X6 a layer branch with a crossed history against main: bring --layer reads the result, not one of the bases
lgit push -q origin main
other_session "$d/x6-a.md" a claude/x6-a; other_session projects/other/x6.md theirs
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/x6 origin/claude/x6-a && git merge -q --no-edit origin/main && echo x6 > "$d/x6.md" && git add -A && git commit -q -m x6 && git push -q origin claude/x6)
run bring || fail "X6 setup: main does not come: $(cat "$tmp/out")"
run bring --layer claude/x6-a || fail "X6 setup: the first branch does not come: $(cat "$tmp/out")"
lgit fetch -q origin claude/x6; [ "$(lgit merge-base --all main FETCH_HEAD | grep -c .)" -gt 1 ] || fail "X6 setup: not crossed"
run bring --layer claude/x6 || fail "X6 stops on what main already has: $(cat "$tmp/out")"
[ -f "$p/docs/x6.md" ] || fail "X6 its document is not here"

# X7 status reads the result too: a change of this computer both sides already have (the preferences), newer than the
# base git names first, is not taken for the cloud's
run bring; (cd "$w" && sh "$sync" >/dev/null 2>&1)
export GIT_COMMITTER_DATE='2037-01-01T00:00:00Z'; other_session "$d/x7-left.md" left claude/x7-left; unset GIT_COMMITTER_DATE
echo 'a new rule' >> "$layer/preferences.md"; commit_layer x7; lgit push -q origin main
other_session "$d/x7-cloud.md" cloud; echo here > "$p/docs/x7-here.md"; commit_layer "x7 here"
lgit fetch -q origin "+refs/heads/claude/x7-left:refs/remotes/origin/claude/x7-left"; lgit merge -q --no-edit origin/claude/x7-left
cloud_session claude/x7; cloud_link; psync --start || fail "X7 setup: the cloud's join: $(cat "$tmp/out")"
lgit fetch -q origin; [ "$(lgit merge-base main origin/main)" = "$(lgit rev-parse origin/claude/x7-left)" ] || fail "X7 setup: git names the other base"
run status; out_has 'stops on' && fail "X7 status says bring would stop: $(cat "$tmp/out")"
run bring || fail "X7 the bring stops: $(cat "$tmp/out")"

# X8 status with a git that cannot work a merge out (older than 2.38): it tells what came, never this computer's own
# work as deleted, and says part may be here already
mkdir -p "$tmp/oldgit"
printf '#!/bin/sh\nfor a; do [ "$a" = merge-tree ] && exit 129; done\nexec %s "$@"\n' "$(command -v git)" > "$tmp/oldgit/git"; chmod +x "$tmp/oldgit/git"
other_session "$d/x8-s.md" s claude/x8-s; other_session "$d/x8-b.md" b; run bring || fail "X8 setup: $(cat "$tmp/out")"
echo here > "$p/docs/x8-here.md"; commit_layer "x8 here"; lgit fetch -q origin "+refs/heads/claude/x8-s:refs/remotes/origin/claude/x8-s"; lgit merge -q --no-edit origin/claude/x8-s
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && echo t > "$d/x8-theirs.md" && git add -A && git commit -q -m theirs && git merge -q --no-edit origin/claude/x8-s && git push -q origin main) || fail "X8 setup"
(cd "$layer" && git fetch -q origin); [ "$(lgit merge-base --all main origin/main | grep -c .)" -gt 1 ] || fail "X8 setup: the history is not crossed"
PATH="$tmp/oldgit:$PATH" run status
out_has 'deleted' && fail "X8 this computer's work shows as deleted in the cloud: $(cat "$tmp/out")"
out_has 'older than 2.38' || fail "X8 does not say what it could not work out: $(cat "$tmp/out")"
run status; out_has 'older than 2.38' && fail "X8 says so with a git that can: $(cat "$tmp/out")"

finish cloud-bring-crossed

#!/bin/sh
# Tests for scripts/personal-sync.sh --start: a cloud session that starts, or goes on after a pause, gets what other
# sessions left on the layer's main and on its claude/ branches. Setup: cloud-lib.sh (the layer's clones have their
# history cut short).
. "$(dirname "$0")/cloud-lib.sh"
start() { in_cloud "$cs" sh "$sync" --start "$@" > "$tmp/out" 2>&1; }
settled() { in_cloud "$cs" sh "$sync" --settled > "$tmp/out" 2>&1; }
rm -f "$tmp/bin/gh"   # no gh in the cloud
d=projects/demo/docs
mshow() { git --git-dir="$lr" show "main:$1"; }
half() { (cd "$cl" && git rev-parse -q --verify MERGE_HEAD >/dev/null); }
session() { cloud_session "claude/$1"; cloud_link; }
for i in 1 2 3 4 5 6 7 8 9; do echo "line $i"; done > "$p/docs/note.md"; cp "$p/docs/note.md" "$p/docs/old.md"
commit_layer base; (cd "$layer" && git push -q origin main)

# B1 nothing new: one line, nothing changes
session b1; m="$(rmain)"
start || fail "B1 fails: $(cat "$tmp/out")"
[ "$(grep -c . "$tmp/out")" = 1 ] && [ "$(rmain)" = "$m" ] || fail "B1 one line, nothing moved: $(cat "$tmp/out")"

# B2 after a pause: main moved, it comes here and names this project's files; another project's come unnamed
session b2; other_session "$d/b2.md" theirs; other_session projects/other/b2.md x
start || fail "B2 fails: $(cat "$tmp/out")"
[ -f "$cl/$d/b2.md" ] && [ -f "$cl/projects/other/b2.md" ] || fail "B2 main came here"
out_has "$d/b2.md" && ! out_has 'other/b2.md' || fail "B2 names this project's files only: $(cat "$tmp/out")"

# B3 with documents not backed up yet: they go up, joined with main
session b3; other_session "$d/b3.md" theirs; echo mine > "$cl/$d/b3-mine.md"
start || fail "B3 fails: $(cat "$tmp/out")"
[ -f "$cl/$d/b3.md" ] && mshow "$d/b3-mine.md" | grep -q mine || fail "B3 both here and on main: $(cat "$tmp/out")"

# B4 a branch another session left: said which, from when and with what, joined, sent to main; the branch stays, and
# the next start has nothing to say about it
other_session "$d/b4.md" left claude/b4-left; session b4
start || fail "B4 fails: $(cat "$tmp/out")"
out_has 'claude/b4-left' && out_has "$(date +%Y)" && out_has "$d/b4.md" || fail "B4 says what comes: $(cat "$tmp/out")"
mshow "$d/b4.md" | grep -q left || fail "B4 main has it"
git --git-dir="$lr" rev-parse -q --verify claude/b4-left >/dev/null || fail "B4 the branch was deleted"
start; out_has 'b4-left' && fail "B4 said again: $(cat "$tmp/out")"

# B5 a branch of another project: not joined, not named
other_session projects/other/b5.md x claude/b5-other; session b5
start || fail "B5 fails: $(cat "$tmp/out")"
out_has 'b5-other' && fail "B5 another project's branch is named: $(cat "$tmp/out")"
mshow projects/other/b5.md >/dev/null 2>&1 && fail "B5 another project's branch was joined"

# B6 an old branch whose file main changed later, on other lines: what it changes is shown and nothing goes up until
# the next run
other_session "$d/note.md" "$(sed 's/line 1/line 1 from the branch/' "$p/docs/note.md")" claude/b6-old
other_session "$d/note.md" "$(sed 's/line 9/line 9 newer/' "$p/docs/note.md")"; m="$(rmain)"
session b6; start; [ $? = 3 ] || fail "B6 does not wait: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] || fail "B6 went up before being shown"
out_has '+line 1 from the branch' && out_has 'Show the user' || fail "B6 shows what changes: $(cat "$tmp/out")"
echo x > "$cl/$d/b6-x.md"; for again in '' --start; do   # what runs by itself never counts as the yes
  in_cloud "$cs" sh "$sync" $again > "$tmp/out" 2>&1; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "B6 '$again' finishes it without the yes: $(cat "$tmp/out")"
  out_has '+line 1 from the branch' || fail "B6 '$again' does not show it again: $(cat "$tmp/out")"
done
settled || fail "B6 the yes does not go on: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -q 'line 1 from the branch' && mshow "$d/note.md" | grep -q 'line 9 newer' || fail "B6 main has both"

# B7 branches whose work reached main under other commit ids (a computer's rebase), its text deleted since: skipped.
# One main holds commit by commit, over other changes in the file; one with a merge in it, whose file main once had so
other_session "$d/old.md" "$(sed 's/line 1/line 1 deleted later/' "$p/docs/old.md")" claude/b7-copied
other_session "$d/b7.md" 'deleted later' claude/b7-merged
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && sed 's/line 9/line 9 newer/' "$d/old.md" > "$tmp/n" && cat "$tmp/n" > "$d/old.md" && git commit -q -am newer &&
  git cherry-pick origin/claude/b7-copied >/dev/null && git cherry-pick origin/claude/b7-merged >/dev/null &&
  sed 's/ deleted later//' "$d/old.md" > "$tmp/n" && cat "$tmp/n" > "$d/old.md" && echo trimmed > "$d/b7.md" && git commit -q -am trim &&
  git push -q origin main && git switch -q -c claude/b7-merged origin/claude/b7-merged &&
  git merge -q --no-edit main~3 && git push -q origin claude/b7-merged) || fail "B7 setup"
[ -n "$(cd "$tmp/os" && git rev-list --merges main..claude/b7-merged)" ] || fail "B7 setup: no merge in the branch"
session b7; m="$(rmain)"; start || fail "B7 waits or fails: $(cat "$tmp/out")"
grep -q 'deleted later' "$cl/$d/old.md" "$cl/$d/b7.md" && fail "B7 brings back text deleted since"
out_has 'b7-' && fail "B7 names a branch already in main: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] || fail "B7 main moved"

# B8 the same lines in a branch and in main: both versions, waits, then goes on with the branches left
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 5/line 5 branch/')" claude/b8-a
other_session "$d/b8.md" next claude/b8-b
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 5/line 5 main/')"; m="$(rmain)"
session b8; start; [ $? = 3 ] || fail "B8 does not wait: $(cat "$tmp/out")"
grep -q 'line 5 branch' "$cl/$d/note.md" && grep -q 'line 5 main' "$cl/$d/note.md" || fail "B8 both versions are in the file"
sed '/^<<<<<<< /d; /^=======$/,/^>>>>>>> /d' "$cl/$d/note.md" > "$tmp/n"; cat "$tmp/n" > "$cl/$d/note.md"
out_has 'personal-sync.sh --settled' || fail "B8 names the command that goes on: $(cat "$tmp/out")"
settled || fail "B8 does not go on: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -q 'line 5 main' && mshow "$d/b8.md" | grep -q next || fail "B8 main has what was settled and the next branch"

# B9 a branch with more than this project's plain documents: left alone, named; the others still come
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/b9-mixed && echo k > "$d/api.key" && git add -A && git commit -q -m key && git push -q origin claude/b9-mixed)
other_session "$d/b9.md" fine claude/b9-ok
session b9; start || fail "B9 fails: $(cat "$tmp/out")"
mshow "$d/api.key" >/dev/null 2>&1 && fail "B9 a key reached main"
out_has 'b9-mixed' && out_has 'Not joined' || fail "B9 names it: $(cat "$tmp/out")"
[ ! -e "$cl/$d/api.key" ] && ! half || fail "B9 left the refused branch here"
mshow "$d/b9.md" | grep -q fine || fail "B9 the next branch did not come: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/b9-mixed

# B10 a machine made again: the session's own branch holds work this one lacks
other_session "$d/b10.md" 'before the pause' claude/b10; session b10
start || fail "B10 fails: $(cat "$tmp/out")"
mshow "$d/b10.md" | grep -q 'before the pause' && [ -f "$cl/$d/b10.md" ] || fail "B10 its own earlier work is back: $(cat "$tmp/out")"

# B11 GitHub out of reach: one line, and the session goes on
session b11; echo b11 > "$cl/$d/b11.md"; printf '#!/bin/sh\nexit 1\n' > "$tmp/on-git"; chmod +x "$tmp/on-git"
start || fail "B11 stops the session: $(cat "$tmp/out")"
out_has 'could not reach' || fail "B11 says so: $(cat "$tmp/out")"
rm -f "$tmp/on-git"

# B12 main brings a file that is here and git does not follow: not written over
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
echo theirs > "$tmp/os/$d/private.md"; (cd "$tmp/os" && git add -f "$d/private.md" && git commit -q -m private)
session b12; cloud_send "$tmp/os" main; echo 'only here' > "$cl/$d/private.md"
start || fail "B12 fails: $(cat "$tmp/out")"
grep -q 'only here' "$cl/$d/private.md" && out_has 'private.md' || fail "B12 the file here stays, and is named: $(cat "$tmp/out")"

# B13 a machine made again on its own claude/ branch, cut short, its work already in main and main ahead: main comes
rm -f "$cl/$d/private.md"; other_session "$d/b13.md" mine claude/b13; session b13
start || fail "B13 setup: $(cat "$tmp/out")"
other_session "$d/b13-new.md" newer; other_session projects/other/b13.md x; other_session "$d/b13-left.md" left claude/b13-left
session b13b; (cd "$cl" && git switch -q -C claude/b13 origin/claude/b13)
start || fail "B13 fails: $(cat "$tmp/out")"
[ -f "$cl/$d/b13-new.md" ] && out_has "$d/b13-new.md" || fail "B13 says up to date without main: $(cat "$tmp/out")"
mshow "$d/b13-left.md" >/dev/null 2>&1 || fail "B13 a good branch was refused: $(cat "$tmp/out")"

# B14 a branch copied to main in part, that part deleted since: shown, not joined unseen
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/b14 && echo 'DELETED ON PURPOSE' > "$d/b14a.md" && git add -A && git commit -q -m A && echo b > "$d/b14b.md" && git add -A && git commit -q -m B && git push -q origin claude/b14 &&
  git switch -q main && git commit -q --allow-empty -m computer && git cherry-pick claude/b14~1 >/dev/null && git rm -q "$d/b14a.md" && git commit -q -m 'delete it' && git push -q origin main) || fail "B14 setup"
session b14; m="$(rmain)"; start; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "B14 does not wait: $(cat "$tmp/out")"
out_has 'b14a.md (new)' && out_has 'DELETED ON PURPOSE' || fail "B14 shows what comes back: $(cat "$tmp/out")"
rm "$cl/$d/b14a.md"; settled || fail "B14 the yes does not go on: $(cat "$tmp/out")"
mshow "$d/b14a.md" >/dev/null 2>&1 && fail "B14 the deleted file is back"
mshow "$d/b14b.md" >/dev/null 2>&1 || fail "B14 the rest came"

# B15 a branch with more than plain documents that also conflicts: refused before anybody has to choose; the same for
# one that added a key and deleted it later
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/b15 && sed 's/line 3/line 3 branch/' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && echo 'cloud pref' >> preferences.md && git commit -q -am mixed && git push -q origin claude/b15 &&
  git switch -q -c claude/b15-key main && echo k > "$d/api.key" && echo t > "$d/b15.md" && git add -A && git commit -q -m key && git rm -q "$d/api.key" && git commit -q -m out && git push -q origin claude/b15-key)
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 3/line 3 main/')"
session b15; start || fail "B15 makes the user choose: $(cat "$tmp/out")"
out_has 'claude/b15 .*Not joined' && out_has 'claude/b15-key .*Not joined' && ! half || fail "B15 names both: $(cat "$tmp/out")"
[ -z "$(git --git-dir="$lr" log main --format=%h -- "$d/api.key")" ] || fail "B15 a key reached main's history"
git --git-dir="$lr" branch -q -D claude/b15 claude/b15-key

# B16 main renamed the file the branch changed: what it changes is shown under the new name
seq 1 40 > "$tmp/n"; other_session "$d/long.md" "$(cat "$tmp/n")"
other_session "$d/long.md" "$(sed 's/^20$/20 branch/' "$tmp/n")" claude/b16
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"; (cd "$tmp/os" && git mv "$d/long.md" "$d/renamed.md" && git commit -q -m mv && git push -q origin main)
session b16; start; [ $? = 3 ] && out_has 'renamed.md' && out_has '+20 branch' || fail "B16 shows nothing: $(cat "$tmp/out")"
settled || fail "B16 the yes does not go on: $(cat "$tmp/out")"
mshow "$d/renamed.md" | grep -q '20 branch' || fail "B16 the change landed"

# B17 a key that came in with a merge's own commit: the join's result is checked too
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/b17 main~1 && echo t > "$d/b17.md" && git add -A && git commit -q -m b17 &&
  git merge -q --no-commit main >/dev/null 2>&1; echo k > "$d/api.key"; git add -A && git commit -q -m merged && git push -q origin claude/b17)
session b17; start || fail "B17 fails: $(cat "$tmp/out")"
mshow "$d/api.key" >/dev/null 2>&1 && fail "B17 a key reached main"
out_has 'claude/b17.*' && out_has 'Not joined' && ! half || fail "B17 names it: $(cat "$tmp/out")"

finish personal-sync-start

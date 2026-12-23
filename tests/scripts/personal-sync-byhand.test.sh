#!/bin/sh
# Tests for scripts/personal-sync.sh in a cloud session when somebody ran git by hand in the layer: a merge commit of
# their own, or a join that waited for the user finished with git commit. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
psync() { in_cloud "$cs" sh "$sync" "$@" > "$tmp/out" 2>&1; }
rm -f "$tmp/bin/gh"   # no gh in the cloud
d=projects/demo/docs
mshow() { git --git-dir="$lr" show "main:$1"; }
half() { (cd "$cl" && git rev-parse -q --verify MERGE_HEAD >/dev/null); }
session() { cloud_session "claude/$1"; cloud_link; }
key_out() { git --git-dir="$lr" log --all --format=%h -- "$d/api.key" | grep -q .; }   # in any history of GitHub's
for i in 1 2 3 4 5 6 7 8 9; do echo "line $i"; done > "$p/docs/note.md"
commit_layer base; (cd "$layer" && git push -q origin main)
refuse_main() { printf '#!/bin/sh\nwhile read o n ref; do [ "$ref" != refs/heads/main ] || exit 1; done\n' > "$lr/hooks/pre-receive"; chmod +x "$lr/hooks/pre-receive"; }

# key_merge: in the session's layer, two lines of work of its own and the merge of both, which adds a key
key_merge() {
  (cd "$cl" && b="$(git symbolic-ref --short HEAD)" && git switch -q -c side && echo a > "$d/$1-a.md" && git add -A && git commit -q -m a &&
    git switch -q "$b" && echo b > "$d/$1-b.md" && git add -A && git commit -q -m b && git merge -q --no-commit side >/dev/null 2>&1
    echo k > "$d/api.key"; git add -A && git commit -q -m merged) || fail "$1 setup"
}
# H1 a key that came in with a merge made by hand goes nowhere: main as it was, main moved, main refusing the session
session h1; key_merge h1; m="$(rmain)"
psync && fail "H1 a key goes up with a merge by hand"
[ "$(rmain)" = "$m" ] && ! key_out && out_has 'api.key' || fail "H1 main has it, or it is not named: $(cat "$tmp/out")"
session h1b; key_merge h1b; other_session projects/other/h1.md x
psync && fail "H1 main moved: a key goes up"; key_out && fail "H1 main moved: GitHub has the key: $(cat "$tmp/out")"
session h1c; key_merge h1c; refuse_main; psync && fail "H1 main refusing: a key goes to a branch"; rm -f "$lr/hooks/pre-receive"
key_out && fail "H1 main refusing: GitHub has the key: $(cat "$tmp/out")"
session h1d; key_merge h1d; (cd "$cl" && git rm -q "$d/api.key" && git commit -q -m out)   # deleted later: still in the history
psync && fail "H1 a key deleted after the merge goes up"; key_out && fail "H1 deleted later: GitHub has the key"
session h1e; key_merge h1e   # taken out by another merge: no plain commit ever names it
(cd "$cl" && b="$(git symbolic-ref --short HEAD)" && git switch -q -c side2 HEAD~1 && echo c > "$d/h1e-c.md" && git add -A && git commit -q -m c && git switch -q "$b" && git merge -q --no-commit side2 >/dev/null 2>&1
  rm "$d/api.key"; git add -A && git commit -q -m merged-again) || fail "H1e setup"
psync && fail "H1 a key that only merges name goes up"; key_out && fail "H1 only merges name it: GitHub has the key: $(cat "$tmp/out")"

# H2 the same in a branch another session left, the key deleted later: not joined, and named
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/h2 && echo t > "$d/h2.md" && git add -A && git commit -q -m h2 && git switch -q -c x main && echo u > "$d/h2x.md" && git add -A && git commit -q -m x &&
  git switch -q claude/h2 && git merge -q --no-commit x >/dev/null 2>&1; echo k > "$d/api.key"; git add -A && git commit -q -m merged && git rm -q "$d/api.key" && git commit -q -m out && git push -q origin claude/h2) || fail "H2 setup"
session h2; psync --start || fail "H2 fails: $(cat "$tmp/out")"
out_has 'claude/h2 .*Not joined' && [ -z "$(git --git-dir="$lr" log main --format=%h -- "$d/api.key")" ] || fail "H2 a key in a merge's history reaches main: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/h2

# H3 a merge by hand that undoes another project's work: nothing goes up, main moved or not, and nobody is told that the
# next session will join it
for moved in no yes; do
  session "h3$moved"; other_session projects/other/h3.md "their work $moved"
  (cd "$cl" && echo h3 > "$d/h3.md" && git add -A && git commit -q -m h3 && git fetch -q --unshallow origin main && git merge -q -s ours -m ours FETCH_HEAD) || fail "H3 setup"
  [ "$moved" = no ] || other_session projects/other/h3b.md again
  m="$(rmain)"; psync && fail "H3 ($moved) goes on: $(cat "$tmp/out")"
  [ "$(rmain)" = "$m" ] && out_has 'other/h3.md' && ! out_has 'Nothing for the user to do' || fail "H3 ($moved) goes up, or says it will be joined: $(cat "$tmp/out")"
  [ -z "$(git --git-dir="$lr" for-each-ref "refs/heads/claude/h3$moved")" ] || fail "H3 ($moved) left on a branch no session can join"
done

# H4 a crossed history that is right: from the older of the two points in common, another project's change that came
# through main shows as this side's. It goes up
cross() { # <session> <how the session joins main>: both join the same two commits, each by itself
  export GIT_COMMITTER_DATE='2037-01-01T00:00:00Z'; other_session "$d/$1.md" mine "claude/$1"; unset GIT_COMMITTER_DATE   # S1, on the session's branch, the one git names first
  other_session "projects/other/$1.md" theirs   # M1, on main
  rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
  (cd "$tmp/os" && git merge -q --no-edit "origin/claude/$1" && echo more > "projects/other/$1b.md" && git add -A && git commit -q -m more) || fail "$1 setup"
  session "$1"; (cd "$cl" && git fetch -q --unshallow origin main && git switch -q -C "claude/$1" "origin/claude/$1" && git merge -q --no-edit $2 origin/main) || fail "$1 setup: the join"
  (cd "$tmp/os" && git push -q origin main)
  [ "$(cd "$cl" && git fetch -q origin main && git merge-base --all HEAD FETCH_HEAD | grep -c .)" = 2 ] || fail "$1 setup: the history is not crossed"
}
cross h4 ''
echo h4 > "$cl/$d/h4c.md"; psync || fail "H4 stops: $(cat "$tmp/out")"
mshow "$d/h4c.md" >/dev/null 2>&1 && mshow projects/other/h4b.md >/dev/null 2>&1 || fail "H4 main has both: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/h4
# the same with a join by hand that undid the other project's work: main stays, and nobody is told a session will join it
cross h4x '-s ours'; echo x > "$cl/$d/h4x2.md"; m="$(rmain)"; psync
[ "$(rmain)" = "$m" ] && ! half && out_has 'other/h4x.md' && ! out_has 'Nothing for the user to do' || fail "H4 work undone by hand goes up, or is said to wait for the next session: $(cat "$tmp/out")"
# a branch nobody can join says nothing about this session's own work, which main refuses for another reason
export GIT_COMMITTER_DATE='2020-01-01T00:00:00Z'; other_session "$d/h4z.md" z claude/h4z; unset GIT_COMMITTER_DATE
session h4y; refuse_main; psync --start || fail "H4 --start stops: $(cat "$tmp/out")"; rm -f "$lr/hooks/pre-receive"
out_has 'claude/h4z joined' && out_has 'h4x.* Not joined\|Not joined' && out_has 'Nothing for the user to do' && ! out_has 'no session can join' || fail "H4 this session's work is said to be stuck: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/h4x; git --git-dir="$lr" branch -q -D claude/h4z; git --git-dir="$lr" for-each-ref --format='%(refname:short)' 'refs/heads/claude/' | grep h4y | while read -r b; do git --git-dir="$lr" branch -q -D "$b"; done

# H5 the history cut short hides a key added and deleted before the cut, with the session ahead of main: completed first
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/h5 main~1 && echo k > "$d/api.key" && git add -A && git commit -q -m k && git rm -q "$d/api.key" && echo h5 > "$d/h5.md" && git add -A && git commit -q -m out &&
  git merge -q --no-edit main && git push -q origin claude/h5) || fail "H5 setup"
session h5; rm -rf "$cl"; git clone -q --depth 2 --no-single-branch -b claude/h5 "$lurl" "$cl"
(cd "$cl" && git merge-base --is-ancestor origin/main HEAD) && [ "$(cd "$cl" && git rev-parse --is-shallow-repository)" = true ] || fail "H5 setup: not ahead with a cut history"
m="$(rmain)"; psync && fail "H5 a key before the cut goes up"
[ "$(rmain)" = "$m" ] && out_has 'api.key' || fail "H5 names it: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/h5

# H6 a join that waits, clean and without marks, finished by hand: it has not had the yes. It is shown and waits, an
# Away closing included; only --settled goes on
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 1/line 1 branch/')" claude/h6-old
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 9/line 9 newer/')"; m="$(rmain)"
session h6; psync --start; [ $? = 3 ] || fail "H6 setup: nothing waits: $(cat "$tmp/out")"
(cd "$cl" && git commit -q -m 'by hand')
for how in '' --start --closing; do
  psync $how; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "H6 '$how' sends it without the yes: $(cat "$tmp/out")"
done
psync; out_has '+line 1 branch' && out_has 'personal-sync.sh --settled' || fail "H6 it is not shown: $(cat "$tmp/out")"
psync --settled || fail "H6 the yes does not go on: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -q 'line 1 branch' || fail "H6 main has it after the yes"
echo later > "$cl/$d/h6.md"; psync || fail "H6 it still asks: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/h6-old

# H7 a join with its marks still in the file, finished by hand: the marks never reach main, not even with --settled;
# a document that shows marks as an example, which no merge touched, goes up
session h7; other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 5/line 5 theirs/')"; m="$(rmain)"
sed_i 's/line 5/line 5 mine/' "$cl/$d/note.md"; psync; [ $? = 3 ] || fail "H7 setup: $(cat "$tmp/out")"
(cd "$cl" && git add -A && git commit -q -m 'by hand'); psync; psync --settled
[ "$(rmain)" = "$m" ] && out_has "$d/note.md" && out_has 'two versions' || fail "H7 the marks reach main, or it does not say what to do: $(cat "$tmp/out")"
psync; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "H7 a second run sends the marks, or forgets the yes is pending: $(cat "$tmp/out")"
sed '/^<<<<<<< /d; /^=======$/,/^>>>>>>> /d' "$cl/$d/note.md" > "$tmp/n"; cat "$tmp/n" > "$cl/$d/note.md"
echo later > "$cl/$d/h7-later.md"; psync; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "H7 the settled text goes up without the yes: $(cat "$tmp/out")"
out_has '+line 5 mine' && out_has 'h7-later.md (new' || fail "H7 what would go up is not all shown: $(cat "$tmp/out")"
psync --settled || fail "H7 settled, it does not go up: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -q 'line 5 mine' || fail "H7 main has what was settled"
session h7b; printf 'An example:\n<<<<<<< one\na\n=======\nb\n>>>>>>> two\n' > "$cl/$d/h7-example.md"; psync || fail "H7 an example of marks stops the backup: $(cat "$tmp/out")"

# H8 a join that waited and was taken back by hand (git merge --abort): nothing to ask about it, it is done again
session h8; other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 6/line 6 theirs/')"
sed_i 's/line 6/line 6 mine/' "$cl/$d/note.md"; psync; [ $? = 3 ] || fail "H8 setup: $(cat "$tmp/out")"
(cd "$cl" && git merge --abort); psync; [ $? = 3 ] && half && out_has "$d/note.md: both inside" || fail "H8 is not done again: $(cat "$tmp/out")"
choose() { sed '/^<<<<<<< /d; /^=======$/,/^>>>>>>> /d' "$cl/$d/note.md" > "$tmp/n"; cat "$tmp/n" > "$cl/$d/note.md"; }
choose; psync --settled || fail "H8 the yes does not go on: $(cat "$tmp/out")"
echo h9 > "$cl/$d/h9.md"; psync || fail "H8 it asks again about a join that had its yes: $(cat "$tmp/out")"

finish personal-sync-byhand

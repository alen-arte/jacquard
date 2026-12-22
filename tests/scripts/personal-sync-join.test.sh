#!/bin/sh
# Tests for scripts/personal-sync.sh in a cloud session when the layer's main moved: other sessions' work is joined
# here, the result checked, and only then sent. Setup: cloud-lib.sh (the layer's clones have their history cut short).
. "$(dirname "$0")/cloud-lib.sh"
psync() { in_cloud "$cs" sh "$sync" "$@" > "$tmp/out" 2>&1; }
rm -f "$tmp/bin/gh"   # no gh in the cloud
d=projects/demo/docs
mshow() { git --git-dir="$lr" show "main:$1"; }
rbranch() { git --git-dir="$lr" rev-parse -q --verify "refs/heads/$1" >/dev/null; }
half() { (cd "$cl" && git rev-parse -q --verify MERGE_HEAD >/dev/null); }
# session <name>: a cloud session, its local folder linked
session() { cloud_session "claude/$1"; cloud_link; }

# a roadmap with its index, a note of ten lines and a picture, for every case
roadmap() { # roadmap <text of R1> <text of R2>
  printf '# Roadmap\n\n<!-- status-index:start -->\nold\n<!-- status-index:end -->\n\n- %s\n  one\n  two\n  three\n  four\n- %s\n' "$1" "$2"
}
roadmap '⬜ **R1 · First.**' '⬜ **R2 · Second.**' > "$p/docs/roadmap.md"
sh "$kit/scripts/roadmap-index.sh" --write "$p/docs/roadmap.md" >/dev/null
for i in 1 2 3 4 5 6 7 8 9 10; do echo "line $i"; done > "$p/docs/note.md"
printf 'PNG\000\001base' > "$p/docs/pic.png"; echo gone > "$p/docs/gone.md"; echo gone > "$p/docs/gone2.md"
commit_layer base; (cd "$layer" && git push -q origin main)

# J0 setup: the layer's clone is cut short, as the cloud's
session j0; [ "$(cd "$cl" && git rev-parse --is-shallow-repository)" = true ] || fail "J0 setup: the clone is not cut short"

# J1 another project moved main: both go up, no branch left
session j1; other_session projects/other/j1.md theirs; echo mine > "$cl/$d/j1.md"
psync 'demo: j1' || fail "J1 the backup fails: $(cat "$tmp/out")"
mshow projects/other/j1.md | grep -q theirs && mshow "$d/j1.md" | grep -q mine || fail "J1 main has both"
! rbranch claude/j1 || fail "J1 a branch was left"
half && fail "J1 the join was left half done"
out_has 'other/j1.md' && fail "J1 another project's file is named: $(cat "$tmp/out")"

# J2 the same project, another file: named, to be read again
session j2; other_session "$d/j2-theirs.md" theirs; echo mine > "$cl/$d/j2.md"
psync || fail "J2 the backup fails: $(cat "$tmp/out")"
[ -f "$cl/$d/j2-theirs.md" ] || fail "J2 the other session's file is here"
out_has 'read each again' && out_has "$d/j2-theirs.md" || fail "J2 names what changed here: $(cat "$tmp/out")"

# J3 the same file, other lines
session j3; other_session "$d/note.md" "$(sed 's/line 1$/line 1 theirs/' "$cl/$d/note.md")"
sed_i 's/line 10/line 10 mine/' "$cl/$d/note.md"
psync || fail "J3 the backup fails: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -q 'line 1 theirs' && mshow "$d/note.md" | grep -q 'line 10 mine' || fail "J3 main has both lines"

# J4 two items of the same roadmap, both rewriting its index: no question, and the index is right
session j4
roadmap '✅ **R1 · First.**' '⬜ **R2 · Second.**' > "$tmp/theirs"; sh "$kit/scripts/roadmap-index.sh" --write "$tmp/theirs" >/dev/null
other_session "$d/roadmap.md" "$(cat "$tmp/theirs")"
roadmap '⬜ **R1 · First.**' '🚀 **R2 · Second.**' > "$cl/$d/roadmap.md"; sh "$kit/scripts/roadmap-index.sh" --write "$cl/$d/roadmap.md" >/dev/null
psync || fail "J4 the backup asks: $(cat "$tmp/out")"
mshow "$d/roadmap.md" > "$tmp/r"
grep -q '^- ✅ \*\*R1' "$tmp/r" && grep -q '^- 🚀 \*\*R2' "$tmp/r" || fail "J4 main has both items: $(cat "$tmp/r")"
sh "$kit/scripts/roadmap-index.sh" --check "$tmp/r" >/dev/null || fail "J4 the index is not up to date: $(cat "$tmp/r")"

# J5 the same lines: the session's commits go up on its branch, without the join; both versions stay in the file; it
# waits (exit 3) until the file is settled, and then main gets it
session j5; other_session "$d/j5-clean.md" clean; other_session "$d/note.md" "$(sed 's/line 5/line 5 theirs/' "$cl/$d/note.md")"; m="$(rmain)"
sed_i 's/line 5/line 5 mine/' "$cl/$d/note.md"
psync 'demo: j5'; [ $? = 3 ] || fail "J5 does not wait: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] || fail "J5 main moved before the user chose"
rbranch claude/j5 && [ "$(git --git-dir="$lr" log -1 --format=%s claude/j5)" = 'demo: j5' ] || fail "J5 the session's own commit is safe on its branch"
grep -q 'line 5 mine' "$cl/$d/note.md" && grep -q 'line 5 theirs' "$cl/$d/note.md" && grep -q '^<<<<<<< ' "$cl/$d/note.md" || fail "J5 both versions are in the file"
out_has "$d/note.md" && out_has 'Show the user' && out_has 'personal-sync.sh --settled' || fail "J5 says what to do: $(cat "$tmp/out")"
out_has "$d/j5-clean.md" || fail "J5 names the other files that changed here: $(cat "$tmp/out")"
psync --settled; [ $? = 3 ] || fail "J5 goes on with the marks still there: $(cat "$tmp/out")"
(cd "$cl" && git add "$d/note.md"); psync --settled; [ $? = 3 ] || fail "J5 goes on with the marks added to git: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] || fail "J5 main moved with the marks"
sed '/^<<<<<<< /d; /^=======$/,/^>>>>>>> /d' "$cl/$d/note.md" > "$tmp/n"; cat "$tmp/n" > "$cl/$d/note.md"; echo 'and theirs' >> "$cl/$d/note.md"
psync; [ $? = 3 ] && half && [ "$(rmain)" = "$m" ] && out_has '+and theirs' || fail "J5 a plain backup finishes it, or does not show it again: $(cat "$tmp/out")"
psync --closing; [ $? = 3 ] && half && [ "$(rmain)" = "$m" ] || fail "J5 an Away closing finishes a join that waits for the user's yes: $(cat "$tmp/out")"
echo k > "$cl/$d/api.key"; psync --settled; [ $? = 1 ] && half && out_has 'api.key' || fail "J5 a key comes in with the settled join: $(cat "$tmp/out")"
rm "$cl/$d/api.key"; echo new > "$cl/$d/j5-new.csv"
psync --settled || fail "J5 the settled join does not go up: $(cat "$tmp/out")"
out_has 'first time' && out_has 'j5-new.csv' || fail "J5 a file made while it waited goes up unnamed: $(cat "$tmp/out")"
out_has "$d/j5-clean.md" || fail "J5 the finished join names what changed: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -q 'line 5 mine' && mshow "$d/note.md" | grep -q 'and theirs' || fail "J5 main has what was settled"
git --git-dir="$lr" merge-base --is-ancestor "$m" main || fail "J5 main keeps the other session's history"
half && fail "J5 the join is still half done"

# J6 the same item of the roadmap: settled by hand, its index comes out right
session j6
sed 's/🚀 \*\*R2 · Second/🚀 **R2 · Theirs/' "$cl/$d/roadmap.md" > "$tmp/theirs"; other_session "$d/roadmap.md" "$(cat "$tmp/theirs")"
sed_i 's/🚀 \*\*R2 · Second/✅ **R2 · Mine/' "$cl/$d/roadmap.md"; sh "$kit/scripts/roadmap-index.sh" --write "$cl/$d/roadmap.md" >/dev/null
psync; [ $? = 3 ] || fail "J6 does not wait: $(cat "$tmp/out")"
[ "$(grep -c '^<<<<<<< ' "$cl/$d/roadmap.md")" = 1 ] || fail "J6 only the item is in question: $(cat "$cl/$d/roadmap.md")"
sed '/^<<<<<<< /d; /^=======$/,/^>>>>>>> /d' "$cl/$d/roadmap.md" > "$tmp/n"; cat "$tmp/n" > "$cl/$d/roadmap.md"
psync --settled || fail "J6 the settled join does not go up: $(cat "$tmp/out")"
mshow "$d/roadmap.md" > "$tmp/r"; grep -q 'R2 · Mine' "$tmp/r" && sh "$kit/scripts/roadmap-index.sh" --check "$tmp/r" >/dev/null || fail "J6 the index is not up to date: $(cat "$tmp/r")"

# J7 a picture on both sides: this session's stays, the other one beside it; it waits while that one is there, and
# it never goes up
session j7; rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
printf 'PNG\000\001theirs' > "$tmp/os/$d/pic.png"; (cd "$tmp/os" && git commit -q -am pic); cloud_send "$tmp/os" main
printf 'PNG\000\001mine' > "$cl/$d/pic.png"
psync; [ $? = 3 ] || fail "J7 does not wait: $(cat "$tmp/out")"
grep -q mine "$cl/$d/pic.png" && grep -q theirs "$cl/$d/pic.png.from-main" || fail "J7 the two pictures are here"
psync --settled; [ $? = 3 ] || fail "J7 goes on with .from-main still there: $(cat "$tmp/out")"
rm -f "$cl/$d/pic.png.from-main"; psync --settled || fail "J7 the settled join does not go up: $(cat "$tmp/out")"
mshow "$d/pic.png" | grep -q mine || fail "J7 main has the picture that stayed"
mshow "$d/pic.png.from-main" >/dev/null 2>&1 && fail "J7 .from-main went up"

# J8 deleted on one side, changed on the other, both ways
session j8; rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git rm -q "$d/gone.md" && echo 'their change' >> "$d/gone2.md" && git commit -q -am del); cloud_send "$tmp/os" main
echo 'my change' >> "$cl/$d/gone.md"; rm "$cl/$d/gone2.md"
psync; [ $? = 3 ] || fail "J8 does not wait: $(cat "$tmp/out")"
grep -q 'my change' "$cl/$d/gone.md" && [ -f "$cl/$d/gone.md.from-main" ] || fail "J8 the changed file stays, with a note"
[ ! -e "$cl/$d/gone2.md" ] && grep -q 'their change' "$cl/$d/gone2.md.from-main" || fail "J8 the deleted file stays out, theirs beside"
rm "$cl/$d/gone.md.from-main"; mv "$cl/$d/gone2.md.from-main" "$cl/$d/gone2.md"
psync --settled || fail "J8 the settled join does not go up: $(cat "$tmp/out")"
mshow "$d/gone.md" | grep -q 'my change' && mshow "$d/gone2.md" | grep -q 'their change' || fail "J8 main has what was settled"

# J9 an Away block's closing: nobody to choose, so the work goes to its branch and the files stay as they were
session j9; other_session "$d/note.md" "$(sed 's/line 7/line 7 theirs/' "$cl/$d/note.md")"; m="$(rmain)"
sed_i 's/line 7/line 7 mine/' "$cl/$d/note.md"; cp "$cl/$d/note.md" "$tmp/n"
psync --closing 'demo: Away closed' || fail "J9 the closing fails: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] && rbranch claude/j9 || fail "J9 main stays, the branch went up"
cmp -s "$tmp/n" "$cl/$d/note.md" || fail "J9 the file is not as it was"
half && fail "J9 a join was left half done"

# J10 main brings a file that is here, ignored by git: not written over; the work goes to its branch
session j10; rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
echo theirs > "$tmp/os/$d/private.md"; (cd "$tmp/os" && git add -f "$d/private.md" && git commit -q -m private); cloud_send "$tmp/os" main
echo 'only here' > "$cl/$d/private.md"; echo j10 > "$cl/$d/j10.md"
psync || fail "J10 the backup fails: $(cat "$tmp/out")"
grep -q 'only here' "$cl/$d/private.md" || fail "J10 the file here was written over"
rbranch claude/j10 && out_has 'private.md' || fail "J10 the work is on its branch and the file is named: $(cat "$tmp/out")"

# race <times>: another session moves main right before this one's send, that many times
race() {
  echo "$1" > "$tmp/races"
  cat > "$tmp/on-git" <<EOF
#!/bin/sh
[ "\$1" = git-receive-pack ] || exit 0
n="\$(cat "$tmp/races")"; [ "\$n" -gt 0 ] || exit 0
echo \$((n - 1)) > "$tmp/races"
cd "$lr" && t="\$(git rev-parse 'main^{tree}')" && git update-ref refs/heads/main "\$(git commit-tree -p main -m "race \$n" "\$t")"
EOF
  chmod +x "$tmp/on-git"
}
# J11 two sessions at once: it joins again and goes up; after three lost races, the work goes to its branch
session j11; echo j11 > "$cl/$d/j11.md"; race 2
psync || fail "J11 the backup fails: $(cat "$tmp/out")"
mshow "$d/j11.md" >/dev/null 2>&1 || fail "J11 main has it after two races: $(cat "$tmp/out")"
session j11b; echo j11b > "$cl/$d/j11b.md"; race 3
psync || fail "J11 the third lost race fails: $(cat "$tmp/out")"
mshow "$d/j11b.md" >/dev/null 2>&1 && fail "J11 went on after three races"
rbranch claude/j11b && out_has 'personal-sync.sh --start' || fail "J11 the work is on its branch: $(cat "$tmp/out")"
rm -f "$tmp/on-git"

# J12 a file shaped like a key goes nowhere, main moved or not, with or without a conflict
session j12; other_session "$d/note.md" "$(sed 's/line 9/line 9 theirs/' "$cl/$d/note.md")"; m="$(rmain)"
sed_i 's/line 9/line 9 mine/' "$cl/$d/note.md"; echo k > "$cl/$d/api.key"
psync && fail "J12 a key goes up"
[ "$(rmain)" = "$m" ] && ! rbranch claude/j12 || fail "J12 something went up: $(cat "$tmp/out")"
out_has 'api.key' || fail "J12 names it: $(cat "$tmp/out")"
half && fail "J12 a join was left half done"
rm "$cl/$d/api.key"; (cd "$cl" && git checkout -q -- "$d/note.md"); echo j12 > "$cl/$d/j12.md"
psync || fail "J12 without the key it does not go up: $(cat "$tmp/out")"
[ -z "$(git --git-dir="$lr" log --all --format=%h -- "$d/api.key")" ] || fail "J12 the key went up in the history"
# and one committed by hand, then deleted, stays out too
session j12b; cloud_commit "$cl" "$d/api.key" k; (cd "$cl" && git rm -q "$d/api.key" && git commit -q -m out); echo x > "$cl/$d/j12b.md"
psync && fail "J12 a key in the session's history goes up"
[ -z "$(git --git-dir="$lr" log --all --format=%h -- "$d/api.key")" ] || fail "J12 the key went up in the history: $(cat "$tmp/out")"

# J13 the rest of the history cannot be read: nothing is joined, the work goes to its branch
session j13; other_session projects/other/j13.md x; m="$(rmain)"; echo j13 > "$cl/$d/j13.md"
printf '#!/bin/sh\n[ "$1" = git-upload-pack ] || exit 0\n[ -e "%s" ] && exit 1; : > "%s"\n' "$tmp/once" "$tmp/once" > "$tmp/on-git"; chmod +x "$tmp/on-git"
psync || fail "J13 the backup fails: $(cat "$tmp/out")"
rm -f "$tmp/on-git"
[ "$(rmain)" = "$m" ] && rbranch claude/j13 && out_has 'history' || fail "J13 the work is on its branch, saying why: $(cat "$tmp/out")"

# J14 a machine made again: GitHub's copy of the session's branch went another way, and main refuses the work: it goes
# to a branch of its own, nothing is written over
other_session "$d/j14-lost.md" lost claude/j14; was="$(git --git-dir="$lr" rev-parse claude/j14)"
session j14; echo j14 > "$cl/$d/j14.md"
printf '#!/bin/sh\nwhile read o n ref; do [ "$ref" != refs/heads/main ] || exit 1; done\n' > "$lr/hooks/pre-receive"; chmod +x "$lr/hooks/pre-receive"
psync || fail "J14 the backup fails: $(cat "$tmp/out")"
rm -f "$lr/hooks/pre-receive"
[ "$(git --git-dir="$lr" rev-parse claude/j14)" = "$was" ] && out_has 'claude/layer-demo-' || fail "J14 the other branch stays, the work has its own: $(cat "$tmp/out")"

# J15 a merge someone else left half done is not this script's to finish
session j15; other_session "$d/note.md" "$(sed 's/line 2/line 2 theirs/' "$cl/$d/note.md")"
(cd "$cl" && sed_i 's/line 2/line 2 mine/' "$d/note.md" && git commit -q -am mine && git fetch -q --unshallow origin main && git merge -q FETCH_HEAD >/dev/null 2>&1)
half || fail "J15 setup: no merge half done"
psync; [ $? = 1 ] && half && out_has 'half done' || fail "J15 a merge by hand is touched: $(cat "$tmp/out")"

finish personal-sync-join

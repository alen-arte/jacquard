#!/bin/sh
# Tests for scripts/personal-sync.sh in a cloud session: approved work left on a claude/ branch is never skipped in
# silence, text deleted on main never comes back unseen, and two sessions that did the same are not asked about it.
# Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
psync() { in_cloud "$cs" sh "$sync" "$@" > "$tmp/out" 2>&1; }
mv "$tmp/bin/gh" "$tmp/gh"   # no gh in the cloud; the computer's cases put it back
d=projects/demo/docs
mshow() { git --git-dir="$lr" show "main:$1"; }
half() { (cd "$cl" && git rev-parse -q --verify MERGE_HEAD >/dev/null); }
session() { cloud_session "claude/$1"; cloud_link; }
for i in 1 2 3 4 5 6 7 8 9; do echo "line $i"; done > "$p/docs/note.md"; echo gone > "$p/docs/gone.md"
{ echo '# Item 1'; printf 'state\nowner\nnext\n'; seq 1 20; echo '# Item 2'; printf 'state\nowner\ncheck it twice\nnext\n'; } > "$p/docs/items.md"
commit_layer base; (cd "$layer" && git push -q origin main)
refuse_main() { printf '#!/bin/sh\nwhile read o n ref; do [ "$ref" != refs/heads/main ] || exit 1; done\n' > "$lr/hooks/pre-receive"; chmod +x "$lr/hooks/pre-receive"; }
# choose <mine|theirs>: the waiting join's note.md keeps one side
choose() {
  if [ "$1" = mine ]; then sed '/^<<<<<<< /d; /^=======$/,/^>>>>>>> /d' "$cl/$d/note.md" > "$tmp/n"
  else sed '/^<<<<<<< /,/^=======$/d; /^>>>>>>> /d' "$cl/$d/note.md" > "$tmp/n"; fi
  cat "$tmp/n" > "$cl/$d/note.md"
}

# L1 a join finished with the user's yes, with a document written while it waited, goes to a branch because main moved in
# the same lines: the next session gets both, or asks; it never says "up to date" without them. On the computer,
# status names the branch
session l1; other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 5/line 5 theirs/')"
sed_i 's/line 5/line 5 mine/' "$cl/$d/note.md"; psync; [ $? = 3 ] || fail "L1 setup: $(cat "$tmp/out")"
choose theirs; echo agreed > "$cl/$d/l1.md"
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 5 theirs/line 5 a third one/')"
refuse_main; psync --settled || fail "L1 setup: $(cat "$tmp/out")"; rm -f "$lr/hooks/pre-receive"
mshow "$d/l1.md" >/dev/null 2>&1 && fail "L1 setup: it is on main"
mv "$tmp/gh" "$tmp/bin/gh"; run status; out_has 'claude/l1:' || fail "L1 status does not name the branch: $(cat "$tmp/out")"; mv "$tmp/bin/gh" "$tmp/gh"
session l1b; psync --start; st=$?   # the first session's machine is gone
[ $st = 0 ] || { [ $st = 3 ] && psync --settled; } || fail "L1 stops ($st): $(cat "$tmp/out")"
mshow "$d/l1.md" | grep -q agreed || fail "L1 the document written while it waited did not reach main: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -qx 'line 5 a third one' || fail "L1 main's newer line is gone"
git --git-dir="$lr" branch -q -D claude/l1

# L2 the same with a crossed history: another session joined the first commits into main, and the yes kept main's version
# of them. The branch is joined, asked about or named, never passed over
session l2; sed_i 's/line 3/line 3 mine/' "$cl/$d/note.md"; other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 3/line 3 theirs/')"
psync; [ $? = 3 ] || fail "L2 setup: $(cat "$tmp/out")"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"   # another session joins that branch, and keeps its lines
(cd "$tmp/os" && git merge -q --no-edit -X theirs origin/claude/l2 >/dev/null 2>&1 && git push -q origin main) || fail "L2 setup: the other join"
choose theirs
refuse_main; psync --settled; rm -f "$lr/hooks/pre-receive"
(cd "$cl" && git merge --abort 2>/dev/null; git push -q origin HEAD:refs/heads/claude/l2) || fail "L2 setup: the branch"
[ "$(git --git-dir="$lr" merge-base --all main claude/l2 | grep -c .)" -gt 1 ] || fail "L2 setup: the history is not crossed"
session l2b; psync --start; out_has 'claude/l2[^b]' || fail "L2 the branch is passed over in silence: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/l2

# L3 this session's line reached main by a copy and was deleted there, in a file that has the same line elsewhere: what
# comes back is shown, not sent
session l3; awk '{ print } /^owner$/ && !n++ { print "check it twice" }' "$p/docs/items.md" > "$cl/$d/items.md"
refuse_main; psync || fail "L3 setup: $(cat "$tmp/out")"; rm -f "$lr/hooks/pre-receive"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git commit -q --allow-empty -m computer && sed 's/^20$/20 newer/' "$d/items.md" > "$tmp/n" && cat "$tmp/n" > "$d/items.md" && git commit -q -am newer &&
  git cherry-pick origin/claude/l3 >/dev/null && awk '!/^check it twice$/ || seen++ { print }' "$d/items.md" > "$tmp/n" && cat "$tmp/n" > "$d/items.md" && git commit -q -am 'taken out' && git push -q origin main) || fail "L3 setup"
[ "$(mshow "$d/items.md" | grep -c 'check it twice')" = 1 ] || fail "L3 setup: main still has the line"
m="$(rmain)"; echo l3 > "$cl/$d/l3.md"; psync; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "L3 a deleted line comes back unseen: $(cat "$tmp/out")"
out_has '+check it twice' || fail "L3 shows it: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/l3

# L4 two sessions made the same change and deleted the same file: nothing to ask, in this session or in a branch
session l4; other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 7/line 7 same/')"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"; (cd "$tmp/os" && git rm -q "$d/gone.md" && git commit -q -m gone && git push -q origin main)
sed_i 's/line 7/line 7 same/' "$cl/$d/note.md"; rm "$cl/$d/gone.md"; echo l4 > "$cl/$d/l4.md"
psync || fail "L4 asks about the same change on both sides: $(cat "$tmp/out")"
mshow "$d/l4.md" >/dev/null 2>&1 && ! half || fail "L4 main has the rest: $(cat "$tmp/out")"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/l4b && sed 's/line 8/line 8 same/' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && echo l4b > "$d/l4b.md" && git add -A && git commit -q -m l4b && git push -q origin claude/l4b)
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 8/line 8 same/')"
session l4b; psync --start || fail "L4 asks about a branch with the same change: $(cat "$tmp/out")"
mshow "$d/l4b.md" >/dev/null 2>&1 || fail "L4 the branch's own document came: $(cat "$tmp/out")"

# the same change in a commit of its own, still on main, beside new work; and a branch that also changes another file
session l4c; sed_i 's/line 9/line 9 same/' "$cl/$d/note.md"; (cd "$cl" && git commit -q -am same); echo l4c > "$cl/$d/l4c.md"
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 9/line 9 same/')"
psync || fail "L4 asks about a commit main still has as it is: $(cat "$tmp/out")"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git switch -q -c claude/l4d && sed 's/line 1$/line 1 same/' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && echo l4d >> "$d/items.md" && git commit -q -am l4d && git push -q origin claude/l4d)
other_session "$d/note.md" "$(mshow "$d/note.md" | sed 's/line 1$/line 1 same/')"
session l4d; psync --start || fail "L4 asks about a branch whose other change nobody touched: $(cat "$tmp/out")"
mshow "$d/items.md" | grep -qx l4d || fail "L4 that change came: $(cat "$tmp/out")"
# the same in the roadmap, whose index changed since with another item: nothing to ask
rmap() { printf '# Roadmap\n<!-- status-index:start -->\n<!-- status-index:end -->\n- %s **R1 · One.** Text%s.\n\n\n\n- %s **R2 · Two.** Text.\n' "$1" "$2" "$3" > "$tmp/rm.md"; sh "$kit/scripts/roadmap-index.sh" --write "$tmp/rm.md" || fail "L4e setup: the index"; cat "$tmp/rm.md"; }
other_session "$d/roadmap.md" "$(rmap ⬜ '' ⬜)"
session l4e; rmap 👀 ' same' ⬜ > "$cl/$d/roadmap.md"; (cd "$cl" && git commit -q -am same); echo l4e > "$cl/$d/l4e.md"
other_session "$d/roadmap.md" "$(rmap 👀 ' same' ⬜)"; other_session "$d/roadmap.md" "$(rmap 👀 ' same' ✅)"
psync || fail "L4 asks about a roadmap where only the index moved: $(cat "$tmp/out")"
mshow "$d/roadmap.md" | grep -q '✅ \*\*R2' && mshow "$d/l4e.md" >/dev/null 2>&1 || fail "L4 main has both: $(cat "$tmp/out")"

# L5 a branch whose every file main already had so, and changed since, where somebody chose in a merge: not joined, and
# said in one line, with what ends it
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && was="$(git rev-parse main)" && git switch -q -c claude/l5 && sed 's/line 2/line 2 branch/' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && git commit -q -am branch &&
  git switch -q -c other "$was" && sed 's/line 2/line 2 other/' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && git commit -q -am other &&
  git switch -q claude/l5 && { git merge -q other >/dev/null 2>&1; sed '/^<<<<<<< /d; /^=======$/d; /^>>>>>>> /d' "$d/note.md" > "$tmp/chosen"; cat "$tmp/chosen" > "$d/note.md"; git commit -q -am chosen; } && git push -q origin claude/l5) || fail "L5 setup"
other_session "$d/note.md" "$(cat "$tmp/chosen")"; other_session "$d/note.md" "$(sed '/line 2/d' "$tmp/chosen")"; m="$(rmain)"
session l5; psync --start || fail "L5 fails: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] && [ "$(grep -c 'claude/l5' "$tmp/out")" = 1 ] || fail "L5 is not named in one line: $(cat "$tmp/out")"
out_has 'claude/l5.*until they delete that branch' || fail "L5 does not say what ends it: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/l5

# L5c somebody chose in the branch, and main has that very text: nothing is missing, nothing to say
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && was="$(git rev-parse main)" && git switch -q -c claude/l5c && echo branch > "$d/l5c.md" && git add -A && git commit -q -m branch && git switch -q -c other "$was" && echo other > "$d/l5c.md" && git add -A && git commit -q -m other &&
  git switch -q claude/l5c && { git merge -q other >/dev/null 2>&1; echo chosen > "$d/l5c.md"; git add -A && git commit -q -m chosen; } && git push -q origin claude/l5c) || fail "L5c setup"
other_session "$d/l5c.md" chosen; session l5d; psync --start || fail "L5c fails: $(cat "$tmp/out")"
out_has 'claude/l5c' && fail "L5c a branch main holds as it is, is named: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/l5c

# L5b a branch that differs from what main took only in its spaces (a list item nested otherwise): not passed over
other_session "$d/list.md" "$(printf -- '- one\n- two')"
other_session "$d/list.md" "$(printf -- '- one\n  - nested\n- two')" claude/l5b
other_session "$d/list.md" "$(printf -- '- one\n      - nested\n- two')"
session l5b; psync --start; out_has 'claude/l5b' || fail "L5b passed over in silence: $(cat "$tmp/out")"
half && (cd "$cl" && git merge --abort); git --git-dir="$lr" branch -q -D claude/l5b

# L6 a history that cannot be completed does not share anything with main as it is seen: the work goes to a branch,
# with the real reason
session l6; echo l6 > "$cl/$d/l6.md"; other_session "$d/l6-other.md" x; other_session "$d/l6-other.md" y
printf '#!/bin/sh\n[ "$1" = git-upload-pack ] || exit 0\n[ -e "%s" ] && exit 1; : > "%s"\n' "$tmp/once" "$tmp/once" > "$tmp/on-git"; chmod +x "$tmp/on-git"
(cd "$cl" && git -c protocol.version=2 fetch -q --depth 1 origin main); rm -f "$tmp/once"
psync || fail "L6 stops the backup: $(cat "$tmp/out")"; rm -f "$tmp/on-git"
out_has 'whole history' && [ -n "$(git --git-dir="$lr" for-each-ref refs/heads/claude/l6)" ] || fail "L6 is not on its branch, or the reason is another: $(cat "$tmp/out")"

# L7 main moves while the history is being completed for a branch another session left: the branch is still joined
other_session "$d/l7.md" left claude/l7; session l7; echo 0 > "$tmp/reads"
cat > "$tmp/on-git" <<EOF
#!/bin/sh
[ "\$1" = git-upload-pack ] || exit 0
n="\$((\$(cat "$tmp/reads") + 1))"; echo "\$n" > "$tmp/reads"; [ "\$n" = 3 ] || exit 0
rm -rf "$tmp/race"; git clone -q "$lr" "$tmp/race" && cd "$tmp/race" && echo r > projects/other/race.md && git add -A && git commit -q -m race && git push -q origin main
EOF
chmod +x "$tmp/on-git"; psync --start || fail "L7 fails: $(cat "$tmp/out")"; rm -f "$tmp/on-git"
[ "$(cat "$tmp/reads")" -ge 3 ] && mshow projects/other/race.md >/dev/null 2>&1 || fail "L7 setup: main did not move meanwhile"
mshow "$d/l7.md" >/dev/null 2>&1 || fail "L7 the branch was refused because main moved: $(cat "$tmp/out")"

finish personal-sync-left

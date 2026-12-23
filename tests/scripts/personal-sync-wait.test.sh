#!/bin/sh
# Tests for scripts/personal-sync.sh in a cloud session: a join never goes on by itself when its run was cut half way, or
# when it would bring back text deleted on the layer's main. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
psync() { in_cloud "$cs" sh "$sync" "$@" > "$tmp/out" 2>&1; }
rm -f "$tmp/bin/gh"   # no gh in the cloud
d=projects/demo/docs
mshow() { git --git-dir="$lr" show "main:$1"; }
half() { (cd "$cl" && git rev-parse -q --verify MERGE_HEAD >/dev/null); }
session() { cloud_session "claude/$1"; cloud_link; }
for i in 1 2 3 4 5 6 7 8 9; do echo "line $i"; done > "$p/docs/note.md"; printf 'PNG\000\001base' > "$p/docs/pic.png"
{ printf 'PNG\000\001'; seq 1 60; } > "$p/docs/large.png"
commit_layer base; (cd "$layer" && git push -q origin main)

# cut_at <git command>: the script is killed when it first runs that command against GitHub
cut_at() {
  cat > "$tmp/on-git" <<EOF
#!/bin/sh
[ "\$1" = $1 ] || exit 0
p=\$PPID; while [ "\$p" -gt 1 ]; do case "\$(ps -o args= -p \$p)" in "sh $sync"*) kill -KILL \$p ;; esac; p=\$(ps -o ppid= -p \$p | tr -d ' '); done; exit 1
EOF
  chmod +x "$tmp/on-git"
}
# W1 cut half way through a conflict: the next run asks again, neither side is lost, not even with --settled
for how in '' --settled; do
  session "w1$how"; rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
  printf 'PNG\000\001theirs%s' "$how" > "$tmp/os/$d/pic.png"; (cd "$tmp/os" && git commit -q -am pic); cloud_send "$tmp/os" main; m="$(rmain)"
  printf 'PNG\000\001mine%s' "$how" > "$cl/$d/pic.png"
  cut_at git-receive-pack; psync >/dev/null 2>&1; rm -f "$tmp/on-git"
  half || fail "W1 setup: it was not cut half way"
  rm -f "$cl/$d/pic.png.from-main"   # cut before it was written
  psync $how; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "W1 ($how) goes on without asking: $(cat "$tmp/out")"
  grep -q theirs "$cl/$d/pic.png.from-main" && grep -q mine "$cl/$d/pic.png" || fail "W1 ($how) a version is lost"
  rm "$cl/$d/pic.png.from-main"; psync --settled || fail "W1 ($how) the settled join does not go up: $(cat "$tmp/out")"
done

# W2 this session's work reached main under other ids and was trimmed there: it does not come back unseen; an Away
# block's closing leaves it on its branch
printf '#!/bin/sh\nwhile read o n ref; do [ "$ref" != refs/heads/main ] || exit 1; done\n' > "$tmp/refuse"; chmod +x "$tmp/refuse"
session w2; sed_i 's/line 3/line 3 TRIMMED LATER/' "$cl/$d/note.md"
cp "$tmp/refuse" "$lr/hooks/pre-receive"; psync || fail "W2 setup: $(cat "$tmp/out")"; rm -f "$lr/hooks/pre-receive"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git commit -q --allow-empty -m computer && git cherry-pick origin/claude/w2 >/dev/null && sed 's/ TRIMMED LATER//' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && git commit -q -am trim && git push -q origin main) || fail "W2 setup"
m="$(rmain)"; echo w2 > "$cl/$d/w2.md"
psync --closing || fail "W2 the closing fails: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] && ! half || fail "W2 the closing sends it, or leaves it half done: $(cat "$tmp/out")"
psync; [ $? = 3 ] && [ "$(rmain)" = "$m" ] || fail "W2 does not wait: $(cat "$tmp/out")"
out_has '+.*TRIMMED LATER' || fail "W2 shows what would come back: $(cat "$tmp/out")"
sed_i 's/ TRIMMED LATER//' "$cl/$d/note.md"; psync --settled || fail "W2 the yes does not go on: $(cat "$tmp/out")"
mshow "$d/note.md" | grep -q 'TRIMMED LATER' && fail "W2 the trimmed text is back"
mshow "$d/w2.md" >/dev/null 2>&1 || fail "W2 the rest went up"

# W3 the same join, cut before it was shown, and a file of it edited since: git cannot take it back. It is shown and
# waits; an Away block's closing touches nothing and says so. A conflict cut half way waits in a closing too
trimmed() { # <session>: its line reached main as a copy and was trimmed there
  session "$1"; sed_i "s/line 4/line 4 TRIMMED $1/" "$cl/$d/note.md"
  cp "$tmp/refuse" "$lr/hooks/pre-receive"; psync || fail "$1 setup: $(cat "$tmp/out")"; rm -f "$lr/hooks/pre-receive"
  rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
  (cd "$tmp/os" && git commit -q --allow-empty -m computer && git cherry-pick "origin/claude/$1" >/dev/null && sed "s/ TRIMMED $1//" "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && echo new > "$d/$1-new.md" && git add -A && git commit -q -m trim && git push -q origin main) || fail "$1 setup"
  m="$(rmain)"
}
trimmed w3; cut_at git-receive-pack; psync >/dev/null 2>&1; rm -f "$tmp/on-git"; half || fail "W3 setup: it was not cut half way"
echo 'edited since' >> "$cl/$d/w3-new.md"; cp "$cl/$d/w3-new.md" "$tmp/n"
in_cloud "$cs" timeout 20 sh "$sync" --closing > "$tmp/out" 2>&1; st=$?
[ $st = 3 ] && half && cmp -s "$tmp/n" "$cl/$d/w3-new.md" && out_has 'nothing was touched' && ! out_has 'as they were' || fail "W3 the closing ($st) touches it, or says otherwise: $(cat "$tmp/out")"
in_cloud "$cs" timeout 20 sh "$sync" > "$tmp/out" 2>&1; st=$?
[ $st = 3 ] && [ "$(rmain)" = "$m" ] && out_has '+.*TRIMMED w3' && out_has '+edited since' || fail "W3 ($st) is not shown: $(cat "$tmp/out")"
sed_i 's/ TRIMMED w3//' "$cl/$d/note.md"; psync --settled || fail "W3 the yes does not go on: $(cat "$tmp/out")"
mshow "$d/w3-new.md" | grep -q 'edited since' && ! mshow "$d/note.md" | grep -q TRIMMED || fail "W3 main has what was settled"
session w3b; rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && sed 's/line 1/line 1 theirs/' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && git commit -q -am t && git push -q origin main); m="$(rmain)"
sed_i 's/line 1/line 1 mine/' "$cl/$d/note.md"; cp "$cl/$d/note.md" "$tmp/n"
cut_at git-receive-pack; psync >/dev/null 2>&1; rm -f "$tmp/on-git"; half || fail "W3b setup: it was not cut half way"
in_cloud "$cs" timeout 20 sh "$sync" --closing > "$tmp/out" 2>&1 || fail "W3b the closing fails: $(cat "$tmp/out")"
! half && cmp -s "$tmp/n" "$cl/$d/note.md" && [ "$(rmain)" = "$m" ] && [ -n "$(git --git-dir="$lr" for-each-ref refs/heads/claude/w3b)" ] || fail "W3b the closing leaves it half done, or the work only here: $(cat "$tmp/out")"

# W5 a conflict cut half way and settled before the script could show it: the settled text stays, added to git or not
git --git-dir="$lr" branch -q -D claude/w3b
for how in left added; do
  s="w5$how"; session "$s"; n="$(cat "$cl/$d/note.md" | sed "s/line 7.*/line 7 theirs $how/")"; sed_i "s/line 7.*/line 7 mine $how/" "$cl/$d/note.md"; other_session "$d/note.md" "$n"; m="$(rmain)"
  cut_at git-receive-pack; psync >/dev/null 2>&1; rm -f "$tmp/on-git"; half || fail "W5 setup: it was not cut half way"
  printf 'settled %s\n' "$how" > "$cl/$d/note.md"; [ "$how" = left ] || (cd "$cl" && git add -- "$d/note.md")
  psync --closing; [ $? = 3 ] && grep -qx "settled $how" "$cl/$d/note.md" && out_has 'nothing was touched' || fail "W5 ($how) the closing loses it: $(cat "$tmp/out")"
  psync; [ $? = 3 ] && [ "$(rmain)" = "$m" ] && grep -qx "settled $how" "$cl/$d/note.md" || fail "W5 ($how) the settled text is lost, or goes up unseen: $(cat "$tmp/out")"
  [ "$how" = added ] || grep -q 'theirs left' "$cl/$d/note.md.from-main" || fail "W5 the other side is not beside it: $(cat "$tmp/out")"
  rm -f "$cl/$d/note.md.from-main"; psync --settled || fail "W5 ($how) the yes does not go on: $(cat "$tmp/out")"
  mshow "$d/note.md" | grep -qx "settled $how" || fail "W5 ($how) main has it"
  git --git-dir="$lr" branch -q -D "claude/$s"
  for i in 1 2 3 4 5 6 7 8 9; do echo "line $i"; done > "$tmp/n"; other_session "$d/note.md" "$(cat "$tmp/n")"
done

# W6 the same with two files, one settled and added, the other still with its marks: a closing takes nothing back
session w6; n="$(sed 's/line 7.*/line 7 theirs/' "$cl/$d/note.md")"; echo mine > "$cl/$d/w6.md"; sed_i 's/line 7.*/line 7 mine/' "$cl/$d/note.md"
other_session "$d/w6.md" theirs; other_session "$d/note.md" "$n"
cut_at git-receive-pack; psync >/dev/null 2>&1; rm -f "$tmp/on-git"; half || fail "W6 setup: it was not cut half way"
echo settled > "$cl/$d/w6.md"; (cd "$cl" && git add -- "$d/w6.md")
psync --closing; [ $? = 3 ] && half && grep -qx settled "$cl/$d/w6.md" && out_has 'nothing was touched' || fail "W6 the closing loses the settled file: $(cat "$tmp/out")"

# W4 what waits names every change, those with no lines to show too: an image, an empty file, a new name for the same
# text, and a file written while it waited
session w4; sed_i 's/line 5/line 5 TRIMMED/' "$cl/$d/note.md"; cp "$tmp/refuse" "$lr/hooks/pre-receive"; psync; rm -f "$lr/hooks/pre-receive"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && git commit -q --allow-empty -m computer && git cherry-pick origin/claude/w4 >/dev/null && sed 's/ TRIMMED//' "$d/note.md" > "$tmp/n" && cat "$tmp/n" > "$d/note.md" && git commit -q -am trim && git push -q origin main) || fail "W4 setup"
printf 'PNG\000\001w4' > "$cl/$d/pic.png"; printf 'PNG\000\001new' > "$cl/$d/new.png"; : > "$cl/$d/w4-empty.md"; mv "$cl/$d/w2.md" "$cl/$d/w4 moved.md"
mv "$cl/$d/large.png" "$cl/$d/larger.png"; echo more >> "$cl/$d/larger.png"
psync; [ $? = 3 ] || fail "W4 does not wait: $(cat "$tmp/out")"
echo x > "$cl/$d/w4-later.md"; psync
for what in 'docs/pic.png (changed, not text)' 'docs/new.png (new, not text)' 'docs/w4-empty.md (new, empty)' 'docs/w4 moved.md (was projects/demo/docs/w2.md, the same text)' 'docs/w4-later.md (new, written while it waited)' 'docs/larger.png (was projects/demo/docs/large.png, changed, not text)'; do
  out_has "$what" || fail "W4 does not name $what: $(cat "$tmp/out")"
done
[ "$(grep -c 'docs/note.md$' "$tmp/out")" = 1 ] || fail "W4 a file with lines is named once: $(cat "$tmp/out")"

finish personal-sync-wait

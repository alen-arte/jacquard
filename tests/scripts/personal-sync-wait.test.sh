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

finish personal-sync-wait

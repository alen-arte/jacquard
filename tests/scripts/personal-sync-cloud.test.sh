#!/bin/sh
# Tests for scripts/personal-sync.sh in a cloud session: the layer is the second repo attached to the session, on its
# own claude/… branch, with no gh there. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
psync() { in_cloud "$cs" sh "$sync" "$@" > "$tmp/out" 2>&1; }
rm -f "$tmp/bin/gh"   # no gh in the cloud

# C1 this project's documents go to the layer's main, fast-forward
cloud_session claude/c1; cloud_link
echo 'from the cloud' >> "$cl/projects/demo/docs/roadmap.md"
psync 'demo: roadmap' || fail "C1 the backup fails: $(cat "$tmp/out")"
[ "$(git --git-dir="$lr" log -1 --format=%s main)" = 'demo: roadmap' ] || fail "C1 the layer's main has the commit"
git --git-dir="$lr" show main:projects/demo/docs/roadmap.md | grep -q 'from the cloud' || fail "C1 with the document"

# C2 another project's change stays out of the commit, not named (each project sees only its own)
echo x >> "$cl/projects/other/index.md"; echo y >> "$cl/projects/demo/project.md"
psync || fail "C2 the backup fails: $(cat "$tmp/out")"
git --git-dir="$lr" show main:projects/other/index.md | grep -q x && fail "C2 another project's change went up"
out_has 'other' && fail "C2 the other project's change is not named: $(cat "$tmp/out")"
(cd "$cl" && git checkout -q -- projects/other/index.md)

# C3 cloud-session.json is the computer's: a change to it stops the backup, nothing goes up
echo '{}' > "$cl/projects/demo/cloud-session.json"; echo z >> "$cl/projects/demo/project.md"; m="$(rmain)"
h="$(cd "$cl" && git rev-parse HEAD)"
psync && fail "C3 the backup takes a change to cloud-session.json"
[ "$(rmain)" = "$m" ] || fail "C3 nothing went up"
[ "$(cd "$cl" && git rev-parse HEAD)" = "$h" ] || fail "C3 nothing was committed in the layer either"
out_has 'cloud-session.json' || fail "C3 says why: $(cat "$tmp/out")"
rm -f "$cl/projects/demo/cloud-session.json"; psync || fail "C3 then the backup goes on: $(cat "$tmp/out")"

# C4 the layer's main refuses it with the layer here on main, or on a branch that is not claude/…: it goes up on a
# claude/ branch named after the project and the commit, which the next session and the computer's bring --layer take
printf '#!/bin/sh\nwhile read o n ref; do [ "$ref" != refs/heads/main ] || exit 1; done\n' > "$lr/hooks/pre-receive"
chmod +x "$lr/hooks/pre-receive"
for on in main work; do
  cloud_session "claude/c4-$on"; cloud_link; (cd "$cl" && git switch -q main && { [ "$on" = main ] || git switch -q -c work; })
  m="$(rmain)"; echo "late $on" > "$cl/projects/demo/docs/late-$on.md"
  psync || fail "C4 ($on) the backup fails: $(cat "$tmp/out")"
  [ "$(rmain)" = "$m" ] || fail "C4 ($on) the layer's main did not move"
  b="$(sed -n 's/.*cloud\.sh bring --layer \(claude\/layer-demo-[0-9a-f]*\).*/\1/p' "$tmp/out")"
  [ -n "$b" ] && git --git-dir="$lr" rev-parse -q --verify "$b" >/dev/null || fail "C4 ($on) a claude/layer-demo-<commit> branch went up and is named: $(cat "$tmp/out")"
done
rm -f "$lr/hooks/pre-receive"

# C4b options: an unknown one is a usage error, never a message; --start is not for the computer
cloud_session claude/c4b; cloud_link; h="$(cd "$cl" && git rev-parse HEAD)"; echo z >> "$cl/projects/demo/project.md"
psync --strat; [ $? = 2 ] || fail "C4b an unknown option is not a usage error"
[ "$(cd "$cl" && git rev-parse HEAD)" = "$h" ] || fail "C4b nothing was committed"
(cd "$w" && sh "$sync" --start > "$tmp/out" 2>&1) && fail "C4b --start runs on the computer"
out_has 'cloud.sh' || fail "C4b names the computer's command: $(cat "$tmp/out")"

# C5 a commit in the session's layer branch outside this project's folder: nothing goes to main
cloud_session claude/c5; cloud_link; cloud_commit "$cl" preferences.md 'by hand'; m="$(rmain)"
echo w >> "$cl/projects/demo/project.md"
psync && fail "C5 the backup sends a change outside the project's folder to main"
[ "$(rmain)" = "$m" ] || fail "C5 the layer's main did not move"

# C7 the layer's main refuses the backup though it did not move: the session's branch goes up, and the message says
# the send failed, not that main moved
printf '#!/bin/sh\nwhile read o n ref; do [ "$ref" != refs/heads/main ] || exit 1; done\n' > "$lr/hooks/pre-receive"
chmod +x "$lr/hooks/pre-receive"
cloud_session claude/c7; cloud_link; echo c7 > "$cl/projects/demo/docs/c7.md"; m="$(rmain)"
psync || fail "C7 the backup fails: $(cat "$tmp/out")"
[ "$(rmain)" = "$m" ] || fail "C7 the layer's main did not move"
git --git-dir="$lr" rev-parse -q --verify claude/c7 >/dev/null || fail "C7 the session's layer branch went up"
out_has 'moved since' && fail "C7 does not blame a move: $(cat "$tmp/out")"
out_has 'could not send' || fail "C7 says the send failed: $(cat "$tmp/out")"
rm -f "$lr/hooks/pre-receive"

# C8 the preferences changed here: the cloud never sends them and says so; the documents still go up
cloud_session claude/c8; cloud_link; echo 'cloud rule' >> "$cl/preferences.md"; echo c8 > "$cl/projects/demo/docs/c8.md"
psync || fail "C8 the backup fails: $(cat "$tmp/out")"
git --git-dir="$lr" show main:projects/demo/docs/c8.md | grep -q c8 || fail "C8 the document went up"
git --git-dir="$lr" show main:preferences.md | grep -q 'cloud rule' && fail "C8 the preferences went up from the cloud"
out_has 'preferences.md.*not backed up' || fail "C8 says so: $(cat "$tmp/out")"

# C6 never during Away
cloud_session claude/c6; cloud_link; mkdir -p "$cl/projects/demo/away"; printf 'on\n9999999999\n' > "$cl/projects/demo/away/.away-active"
psync && fail "C6 the backup runs during Away"

finish personal-sync-cloud

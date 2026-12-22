#!/bin/sh
# Tests for `cloud.sh bring` and `cloud.sh accept-runs`: the cloud's work comes to the computer by merging branches,
# never by copying commits. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"

# --- the layer's main ---
# L1 documents the cloud sent to the layer's main come forward; instruction files are named first
cloud_session claude/docs; cloud_commit "$cl" projects/demo/docs/roadmap.md 'from the cloud'
cloud_commit "$cl" projects/demo/index.md 'index from the cloud'; cloud_send "$cl" main
run bring || fail "L1 bring fails: $(cat "$tmp/out")"
[ "$(lhead)" = "$(rmain)" ] || fail "L1 the layer's main came forward"
grep -qx 'from the cloud' "$p/docs/roadmap.md" || fail "L1 the document is here"
out_has 'projects/demo/index.md' || fail "L1 an instruction file is named: $(cat "$tmp/out")"
run bring; out_has 'up to date' || fail "L1 a second bring says the layer is up to date: $(cat "$tmp/out")"

# L2 the two sides went apart: the same check on what the cloud sent, then this computer's commits go on top of it,
# hooks off; nothing reaches the layer unchecked
echo here >> "$p/project.md"; echo mine >> "$layer/preferences.md"; commit_layer here   # as personal-sync.sh leaves them
cloud_session claude/apart; cloud_commit "$cl" projects/demo/docs/x.md x; cloud_send "$cl" main
run bring || fail "L2 bring fails when the layer went apart: $(cat "$tmp/out")"
(cd "$layer" && git merge-base --is-ancestor "$(rmain)" main) || fail "L2 the cloud's commit is under this computer's"
[ -f "$p/docs/x.md" ] && grep -qx here "$p/project.md" && grep -qx mine "$layer/preferences.md" || fail "L2 both sides' changes are here"
(cd "$layer" && git rev-parse -q --verify main^2 >/dev/null) && fail "L2 no merge commit: this computer's commits go on top"
(cd "$layer" && git push -q origin main)
echo there >> "$p/project.md"; commit_layer there
cloud_session claude/apart2; cloud_commit "$cl" preferences.md 'from the cloud'; cloud_send "$cl" main
h="$(lhead)"; m="$(rmain)"
run bring && fail "L2 bring takes a change outside the projects when the layer went apart"
[ "$(lhead)" = "$h" ] || fail "L2 the layer's main did not move"
out_has preferences.md || fail "L2 the stop names it: $(cat "$tmp/out")"
out_has 'another of your computers' || fail "L2 says where changed preferences may come from: $(cat "$tmp/out")"
out_has 'pull --rebase' && fail "L2 never sends the user to a pull that skips the check: $(cat "$tmp/out")"
git --git-dir="$lr" update-ref refs/heads/main "$(cd "$layer" && git rev-parse main~1)"
(cd "$layer" && git reset -q --hard main~1 && git push -q origin main)

# L5 a change here not backed up that coming forward would overwrite: stops, the change stays
cloud_session claude/over; cloud_commit "$cl" projects/demo/docs/roadmap.md 'cloud roadmap'; cloud_send "$cl" main
echo 'mine, not backed up' > "$p/docs/roadmap.md"; h="$(lhead)"
run bring && fail "L5 bring overwrites a change not backed up"
[ "$(lhead)" = "$h" ] && grep -qx 'mine, not backed up' "$p/docs/roadmap.md" || fail "L5 nothing moved, the change stays"
(cd "$layer" && git checkout -q -- projects/demo/docs/roadmap.md)
run bring || fail "L5 then it comes forward: $(cat "$tmp/out")"

# L7 files the cloud deleted are counted before they go
cloud_session claude/del; (cd "$cl" && git rm -q projects/demo/docs/x.md && git commit -q -m del); cloud_send "$cl" main
run bring || fail "L7 bring fails: $(cat "$tmp/out")"
out_has '1 file(s) deleted' || fail "L7 deletions are counted: $(cat "$tmp/out")"

# L3 changes the layer's main never takes from the cloud: each stops the bring, named, nothing moves
confine_case() {  # <case> <what> : the cloud session's last commit is sent to the layer's main, then taken back
  h="$(lhead)"
  run bring && fail "$1 bring takes $2"
  [ "$(lhead)" = "$h" ] || fail "$1 the layer's main did not move ($2)"
  out_has "$3" || fail "$1 the stop names it ($2): $(cat "$tmp/out")"
  git --git-dir="$lr" update-ref refs/heads/main "$h"
}
cloud_session claude/c1; cloud_commit "$cl" preferences.md 'new prefs'; cloud_send "$cl" main
confine_case L3a 'a file outside the projects' preferences.md
cloud_session claude/c2; cloud_commit "$cl" projects/demo/cloud-session.json '{}'; cloud_send "$cl" main
confine_case L3b 'cloud-session.json' cloud-session.json
cloud_session claude/c3; (cd "$cl" && ln -s /etc/passwd projects/demo/docs/l.md && git add -A && git commit -q -m l); cloud_send "$cl" main
confine_case L3c 'a link' docs/l.md
cloud_session claude/c4; cloud_commit "$cl" projects/demo/run.md x; (cd "$cl" && chmod +x projects/demo/run.md && git add -A && git commit -q -m x); cloud_send "$cl" main
confine_case L3d 'an executable file' run.md
cloud_session claude/c5; cloud_commit "$cl" .gitignore 'nothing'; cloud_send "$cl" main
confine_case L3e "the layer's .gitignore" .gitignore
cloud_session claude/c6; cloud_commit "$cl" projects/demo/docs/.hidden.md x; cloud_send "$cl" main
confine_case L3f 'a name that starts with a dot' .hidden.md
cloud_session claude/c7; cloud_commit "$cl" projects/demo/Cloud-Session.json '{}'; cloud_send "$cl" main
confine_case L3g 'cloud-session.json in another case' Cloud-Session.json

# L4 a layer branch: merged when it only touches this project's folder, refused when it touches anything else
cloud_session claude/lb1; cloud_commit "$cl" projects/demo/docs/lb.md lb; cloud_send "$cl"
run bring --layer claude/lb1 || fail "L4 a layer branch inside the project's folder is merged: $(cat "$tmp/out")"
[ -f "$p/docs/lb.md" ] || fail "L4 its document is here"
cloud_session claude/lb2; cloud_commit "$cl" projects/other/index.md o; cloud_send "$cl"
h="$(lhead)"; run bring --layer claude/lb2 && fail "L4 a layer branch touching another project is merged"
[ "$(lhead)" = "$h" ] || fail "L4 the refused branch moved nothing"
cloud_session claude/lb3; cloud_commit "$cl" projects/demo/cloud-session.json '{}'; cloud_send "$cl"
run bring --layer claude/lb3 && fail "L4 a layer branch touching cloud-session.json is merged"
run bring --layer main && fail "L4 --layer takes only a claude/ branch"

# L6 a layer branch built on an older main: merged, both sides kept; one that conflicts leaves the layer as it was
cloud_session claude/lb4; cloud_commit "$cl" projects/demo/docs/lb4.md lb4; cloud_send "$cl"
echo computer > "$p/docs/here.md"; commit_layer here
run bring --layer claude/lb4 || fail "L6 a layer branch on an older main is merged: $(cat "$tmp/out")"
(cd "$layer" && git rev-parse -q --verify main^2 >/dev/null) || fail "L6 a merge commit"
[ -f "$p/docs/lb4.md" ] && [ -f "$p/docs/here.md" ] || fail "L6 both sides' files"
cloud_session claude/lb5; cloud_commit "$cl" projects/demo/project.md 'cloud'; cloud_send "$cl"
echo computer > "$p/project.md"; commit_layer here; h="$(lhead)"
run bring --layer claude/lb5 && fail "L6 a conflicting layer branch is merged"
[ "$(lhead)" = "$h" ] || fail "L6 the layer's main did not move"
(cd "$layer" && git rev-parse -q --verify MERGE_HEAD >/dev/null) && fail "L6 no merge left half done"

# --- code ---
(cd "$layer" && git push -q origin main)
mkdir -p .git/hooks; for k in pre-merge-commit commit-msg post-merge post-checkout; do
  printf '#!/bin/sh\ntouch "%s/hook-ran"\n' "$tmp" > ".git/hooks/$k"; chmod +x ".git/hooks/$k"; done

# K1 on a work branch, a cloud branch that only adds commits comes forward
cloud_session claude/k1 r1-feat; cloud_commit "$cs" app.txt 'cloud line' 'cloud: k1'; cloud_send "$cs"
run bring claude/k1 || fail "K1 bring fails: $(cat "$tmp/out")"
[ "$(git rev-parse HEAD)" = "$(git --git-dir="$r" rev-parse claude/k1)" ] || fail "K1 r1-feat came forward to the cloud's tip"
[ "$(git symbolic-ref --short HEAD)" = r1-feat ] || fail "K1 still on r1-feat"

# K2 both sides moved: one merge, the project's hooks off
echo local > local.txt; git add local.txt; git commit -q -m local; rm -f "$tmp/hook-ran"
cloud_session claude/k2 r1-feat; cloud_commit "$cs" cloud.txt c; cloud_send "$cs"
run bring claude/k2 || fail "K2 bring fails: $(cat "$tmp/out")"
git rev-parse -q --verify HEAD^2 >/dev/null || fail "K2 a merge commit"
[ -f cloud.txt ] && [ -f local.txt ] || fail "K2 both sides' files"
[ -e "$tmp/hook-ran" ] && fail "K2 a project hook ran during the merge"

# K3 a conflict: stops halfway with the next steps, the merge left to resolve
cloud_session claude/k3 r1-feat; cloud_commit "$cs" local.txt cloud; cloud_send "$cs"
echo mine > local.txt; git commit -q -am mine
run bring claude/k3 && fail "K3 a conflict does not stop"
[ -f .git/MERGE_HEAD ] || fail "K3 the merge waits to be resolved"
out_has 'git commit' || fail "K3 says how to finish: $(cat "$tmp/out")"
git merge --abort

# K4 on the main branch: never merges there; a local branch of the same name, switched to, main unchanged
git switch -q main; m="$(git rev-parse main)"; rm -f "$tmp/hook-ran"
cloud_session claude/k4; cloud_commit "$cs" k4.txt k; cloud_send "$cs"
run bring claude/k4 || fail "K4 bring on main fails: $(cat "$tmp/out")"
[ "$(git symbolic-ref --short HEAD)" = claude/k4 ] || fail "K4 switched to claude/k4"
[ "$(git rev-parse main)" = "$m" ] || fail "K4 main did not move"
[ -e "$tmp/hook-ran" ] && fail "K4 a project hook ran on the switch"

# K8 on main, a local branch of that name already here: refused, nothing moves
git switch -q main
run bring claude/k4 && fail "K8 bring on main replaces a local branch of the same name"
[ "$(git symbolic-ref --short HEAD)" = main ] || fail "K8 still on main"
out_has 'switch to it' || fail "K8 says what to do instead: $(cat "$tmp/out")"

# K9 the main branch is the one project.md names: never merged into either
git switch -q -c trunk; printf -- '- **Main branch:** `trunk`\n' >> "$p/project.md"; t="$(git rev-parse trunk)"
cloud_session claude/k9; cloud_commit "$cs" k9.txt k; cloud_send "$cs"
run bring claude/k9 || fail "K9 bring on the project's main branch fails: $(cat "$tmp/out")"
[ "$(git rev-parse trunk)" = "$t" ] || fail "K9 trunk, the project's main branch, did not move"
[ "$(git symbolic-ref --short HEAD)" = claude/k9 ] || fail "K9 a branch of its own"
(cd "$layer" && git checkout -q -- projects/demo/project.md)
git switch -q r1-feat

# K5 files that run or give instructions stop the bring (exit 3): named, nothing merged; accept-runs goes on, for the
# tip the user was shown only
for f in .claude/settings.json .vscode/tasks.json package.json .npmrc vite.config.ts .husky/pre-commit \
    sub/.claude/skills/z/SKILL.md '.claude/skills/x"y/SKILL.md' scripts/lint.sh yarn.lock .gitattributes \
    .devcontainer/devcontainer.json .mcp.json conftest.py CLAUDE.md; do
  b="claude/run-$(printf '%s' "$f" | tr -c 'a-z0-9' -)"
  cloud_session "$b" r1-feat; cloud_commit "$cs" "$f" x; cloud_send "$cs"
  h="$(git rev-parse HEAD)"
  run bring "$b"; st=$?
  [ "$st" = 3 ] || fail "K5 $f stops the bring with exit 3 (got $st)"
  [ "$(git rev-parse HEAD)" = "$h" ] || fail "K5 $f: nothing merged"
  out_has "$(printf '%s' "${f##*/}" | sed 's/"/./')" || fail "K5 $f is named: $(cat "$tmp/out")"
  out_has "cloud.sh accept-runs $b [0-9a-f]\{7,\}" || fail "K5 names the command that goes on, with the tip: $(cat "$tmp/out")"
done
special_case() {  # <label> <command run in the cloud clone>
  b="claude/run-$1"; cloud_session "$b" r1-feat; (cd "$cs" && eval "$2" && git add -A && git commit -q -m "$1"); cloud_send "$cs"
  run bring "$b"; st=$?; [ "$st" = 3 ] || fail "K5 $1 stops the bring with exit 3 (got $st): $(cat "$tmp/out")"
}
special_case link 'mkdir cfg && echo x > cfg/tasks.json && ln -s cfg .vscode'
special_case exec 'mkdir tools && echo x > tools/run && chmod +x tools/run'
b="claude/run-$(printf '%s' CLAUDE.md | tr -c 'a-z0-9' -)"
run accept-runs "$b" && fail "K5 accept-runs without the tip the user saw"
tip="$(git --git-dir="$r" rev-parse "$b")"
cloud_session "$b-later" r1-feat; (cd "$cs" && git fetch -q origin "$b" && git reset -q --hard FETCH_HEAD); cloud_commit "$cs" later.sh x; cloud_send "$cs" "$b"
h="$(git rev-parse HEAD)"
run accept-runs "$b" "$tip" && fail "K5 accept-runs takes a tip the user was not shown"
[ "$(git rev-parse HEAD)" = "$h" ] || fail "K5 nothing merged when the branch moved"
tip="$(git --git-dir="$r" rev-parse "$b")"
run accept-runs "$b" "$tip" || fail "K5 accept-runs merges: $(cat "$tmp/out")"
[ -f CLAUDE.md ] && grep -qx x CLAUDE.md || fail "K5 accept-runs brought the branch"

# K6 refusals: a tree with changes, a branch the remote lacks, an unusual name, the main branch, an option
echo dirty >> app.txt
run bring claude/k1 && fail "K6 bring runs with uncommitted changes"
git checkout -q -- app.txt
run bring claude/none && fail "K6 bring takes a branch the remote does not have"
run bring 'claude/a;b' && fail "K6 bring takes an unusual name"
run bring main && fail "K6 bring takes the main branch"
run bring --force && fail "K6 bring takes an option as a branch"
run bring claude/k1 extra && fail "K6 bring takes an extra argument"

# K7 never in a cloud session, never during Away
CLAUDE_CODE_REMOTE=true run bring && fail "K7 bring runs in a cloud session"
printf 'on\n9999999999\n' > "$p/away/.away-active"
run bring && fail "K7 bring runs during Away"
rm -f "$p/away/.away-active"

finish cloud-bring

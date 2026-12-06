#!/bin/sh
# Tests for `cloud.sh bring` and `cloud.sh accept-runs`: the cloud's work comes to the computer by merging branches,
# never by copying commits. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
lhead() { (cd "$layer" && git rev-parse main); }
rmain() { git --git-dir="$lr" rev-parse main; }

# --- the layer's main ---
# L1 documents the cloud sent to the layer's main come forward; instruction files are named first
cloud_session claude/docs; cloud_commit "$cl" projects/demo/docs/roadmap.md 'from the cloud'
cloud_commit "$cl" projects/demo/index.md 'index from the cloud'; cloud_send "$cl" main
run bring || fail "L1 bring fails: $(cat "$tmp/out")"
[ "$(lhead)" = "$(rmain)" ] || fail "L1 the layer's main came forward"
grep -qx 'from the cloud' "$p/docs/roadmap.md" || fail "L1 the document is here"
out_has 'projects/demo/index.md' || fail "L1 an instruction file is named: $(cat "$tmp/out")"
run bring; out_has 'up to date' || fail "L1 a second bring says the layer is up to date: $(cat "$tmp/out")"

# L2 the two sides went apart: stops, asks for a rebase in the user's terminal, nothing moves
echo here >> "$p/project.md"; commit_layer here
cloud_session claude/apart; cloud_commit "$cl" projects/demo/docs/x.md x; cloud_send "$cl" main
h="$(lhead)"
run bring && fail "L2 bring goes on when the layer went apart"
out_has 'pull --rebase' || fail "L2 asks for git pull --rebase: $(cat "$tmp/out")"
[ "$(lhead)" = "$h" ] || fail "L2 the layer's main did not move"
(cd "$layer" && git pull -q --rebase && git push -q origin main)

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
git switch -q r1-feat

# K5 files that run or give instructions stop the bring (exit 3): named, nothing merged; accept-runs goes on
for f in .claude/settings.json .vscode/tasks.json package.json .npmrc vite.config.ts .husky/pre-commit CLAUDE.md; do
  b="claude/run-$(printf '%s' "$f" | tr -c 'a-z0-9' -)"
  cloud_session "$b" r1-feat; cloud_commit "$cs" "$f" x; cloud_send "$cs"
  h="$(git rev-parse HEAD)"
  run bring "$b"; st=$?
  [ "$st" = 3 ] || fail "K5 $f stops the bring with exit 3 (got $st)"
  [ "$(git rev-parse HEAD)" = "$h" ] || fail "K5 $f: nothing merged"
  out_has "$f" || fail "K5 $f is named: $(cat "$tmp/out")"
  out_has "cloud.sh accept-runs $b" || fail "K5 names the command that goes on: $(cat "$tmp/out")"
done
run accept-runs "$b" || fail "K5 accept-runs merges: $(cat "$tmp/out")"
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

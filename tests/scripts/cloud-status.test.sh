#!/bin/sh
# Tests for `cloud.sh status`: what the cloud brought, read on the computer and never changed. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
heads() { git for-each-ref --format='%(refname) %(objectname)' refs/heads; (cd "$layer" && git rev-parse HEAD); }

# T1 nothing new: one line says so, and the computer's branches stay where they were
before="$(heads)"
run status || fail "T1 status with nothing new fails: $(cat "$tmp/out")"
out_has 'nothing new from the cloud' || fail "T1 says nothing new: $(cat "$tmp/out")"

# T2 a cloud session's own branch, grown from r1-feat, with a commit no branch here has: named, with where it grew
# from and the command that brings it
cloud_session claude/fix-a r1-feat; cloud_commit "$cs" app.txt three "cloud: fix"; cloud_send "$cs"
run status || fail "T2 status fails: $(cat "$tmp/out")"
out_has 'claude/fix-a' || fail "T2 the cloud branch is named: $(cat "$tmp/out")"
out_has '1 commit' || fail "T2 its commits are counted: $(cat "$tmp/out")"
out_has 'from r1-feat' || fail "T2 the branch it grew from is named: $(cat "$tmp/out")"
out_has 'cloud.sh bring claude/fix-a' || fail "T2 the command that brings it: $(cat "$tmp/out")"

# T3 a session that pushed to an existing branch: that branch, ahead of its twin here, is named
cloud_session claude/other r1-feat; cloud_commit "$cs" more.txt x; cloud_send "$cs" r1-feat
run status
out_has 'r1-feat.*ahead' || fail "T3 a branch ahead of its twin is named: $(cat "$tmp/out")"
out_has 'cloud.sh bring r1-feat' || fail "T3 with the command that brings it: $(cat "$tmp/out")"

# T4 the layer's main moved in the cloud: commits counted, instruction files named (any project's: what comes in is
# always checked), other projects' plain documents not counted (each project sees only its own)
cloud_commit "$cl" projects/demo/docs/roadmap.md 'roadmap from the cloud'
cloud_commit "$cl" projects/demo/index.md 'index from the cloud'
cloud_commit "$cl" projects/other/index.md 'other from the cloud'
cloud_send "$cl" main
run status
out_has 'layer.*3 commit' || fail "T4 the layer's new commits are counted: $(cat "$tmp/out")"
out_has 'preferences.md' && fail "T4 the preferences are named without a change: $(cat "$tmp/out")"
out_has 'projects/demo/index.md' || fail "T4 an instruction file is named: $(cat "$tmp/out")"
out_has 'other project' && fail "T4 other projects' documents are not counted: $(cat "$tmp/out")"
out_has 'cloud.sh bring$\|cloud.sh bring ' || fail "T4 the command that brings the layer: $(cat "$tmp/out")"
out_has 'this computer has its own' && fail "T4 a layer only behind is not said to have commits of its own: $(cat "$tmp/out")"

# T5 a layer branch left by a session whose main moved: named with its command
(cd "$cl" && git switch -q -c claude/docs-b && echo note > projects/demo/docs/note.md && git add -A && git commit -q -m note)
cloud_send "$cl"
run status
out_has 'cloud.sh bring --layer claude/docs-b' || fail "T5 a layer branch outside main is named: $(cat "$tmp/out")"

# T5b each project sees only its own: a layer branch that only touches another project's folder is left for that
# project; one that also touches this project's, or a file no project owns, is still named
layer_branch() { (cd "$cl" && git fetch -q origin && git switch -q -c "$1" origin/main); }
layer_branch claude/other-only; cloud_commit "$cl" projects/other/docs/x.md x; cloud_send "$cl"
layer_branch claude/mixed; cloud_commit "$cl" projects/other/docs/y.md y; cloud_commit "$cl" projects/demo/docs/y.md y; cloud_send "$cl"
layer_branch claude/outside; cloud_commit "$cl" preferences.md p; cloud_send "$cl"
layer_branch claude/moved; (cd "$cl" && mkdir -p projects/other/docs && git mv projects/demo/docs/roadmap.md projects/other/docs/roadmap.md && git commit -q -m move); cloud_send "$cl"
layer_branch claude/merged; cloud_commit "$cl" projects/other/docs/m.md m
(cd "$cl" && git switch -q -c side HEAD~1 && echo n > projects/other/n.md && git add -A && git commit -q -m n \
  && git switch -q claude/merged && git merge -q --no-ff --no-commit side >/dev/null 2>&1 && echo z > projects/demo/docs/z.md \
  && git add -A && git commit -q -m 'merge that also writes this project'); cloud_send "$cl"
run status
out_has 'claude/other-only' && fail "T5b another project's layer branch is not named: $(cat "$tmp/out")"
out_has 'cloud.sh bring --layer claude/mixed' || fail "T5b a branch that also touches this project is named: $(cat "$tmp/out")"
out_has 'cloud.sh bring --layer claude/outside' || fail "T5b a branch outside the project folders is named: $(cat "$tmp/out")"
out_has 'cloud.sh bring --layer claude/docs-b' || fail "T5b this project's branch is still named: $(cat "$tmp/out")"
out_has 'cloud.sh bring --layer claude/moved' || fail "T5b a move out of this project's folder is named: $(cat "$tmp/out")"
out_has 'cloud.sh bring --layer claude/merged' || fail "T5b a merge bringing this project's file is named: $(cat "$tmp/out")"

# T5c the preferences on the layer's main: named with the instruction files, and nothing says bring would stop
layer_branch claude/prefs; cloud_commit "$cl" preferences.md 'from the cloud or another computer'; cloud_send "$cl" main
run status
out_has 'instruction files.*preferences.md' && ! out_has 'stops on' || fail "T5c the preferences are not named, or said to stop: $(cat "$tmp/out")"

# T6 status only reads: no branch here and no layer commit moved
[ "$(heads)" = "$before" ] || fail "T6 status moved a branch or the layer"

# T7 a file name with terminal controls in the layer reaches the output without them
cloud_session claude/ctl; cloud_commit "$cl" "projects/demo/docs/a$(printf '\033')[31mb.md" x; cloud_send "$cl" main
run status
raw_controls && fail "T7 raw terminal controls in the output"

# T8 the layer's remote is no longer private: said loudly, whatever else status says
GH_VISIBILITY=PUBLIC run status
out_has '⚠.*layer.*private' || fail "T8 a layer remote that is not private is said: $(cat "$tmp/out")"

# T9 a cloud-session.json from another kit version or other permissions is named, with the command that renews it
run setup || fail "T9 setup fails: $(cat "$tmp/out")"
run status
out_has 'cloud.sh setup' && fail "T9 a fresh cloud-session.json is not named as stale: $(cat "$tmp/out")"
sed_i 's/9\.9\.9/9.9.8/' "$p/cloud-session.json"
run status
out_has 'cloud-session.json.*cloud.sh setup' || fail "T9 another kit version is named: $(cat "$tmp/out")"
run setup
sed_i 's/"Bash(npx supabase db reset\*)", //' .claude/settings.local.json
run status
out_has 'cloud-session.json.*cloud.sh setup' || fail "T9 other permissions are named (mutation: a rule taken out): $(cat "$tmp/out")"

# T11 a branch on the remote that no cloud session made and that has no twin here (a bot's, a teammate's, one
# deleted here) is not offered as cloud work
cloud_session claude/bot; cloud_commit "$cs" bot.txt x; cloud_send "$cs" dependabot/npm-x
run status
out_has 'dependabot' && fail "T11 a branch that is not claude/ and has no twin here is named: $(cat "$tmp/out")"

# T12 the layer and its remote went apart: what the cloud sent is described, and bring is the way (never a pull)
(cd "$layer" && git fetch -q && git merge -q --ff-only origin/main)
echo local >> "$p/project.md"; commit_layer local
cloud_session claude/apart; cloud_commit "$cl" projects/demo/docs/apart.md x
(cd "$cl" && git rm -q projects/demo/docs/roadmap.md && git commit -q -m del); cloud_send "$cl" main
run status
out_has 'layer.*cloud.sh bring' || fail "T12 a layer that went apart: cloud.sh bring: $(cat "$tmp/out")"
out_has 'puts these on top' || fail "T12 says this computer's commits go on top: $(cat "$tmp/out")"
out_has 'pull --rebase' && fail "T12 never a pull that skips the check: $(cat "$tmp/out")"
out_has '1 file(s) deleted' || fail "T12 deletions from the cloud are counted: $(cat "$tmp/out")"

# T13 a layer it cannot read (not on main): one warning, and the code branches are still named; exit 0
(cd "$layer" && git switch -q -c side)
run status || fail "T13 status fails when the layer is not on main: $(cat "$tmp/out")"
out_has '⚠.*layer' || fail "T13 says the layer was not checked: $(cat "$tmp/out")"
out_has 'claude/fix-a' || fail "T13 the code branches are still named: $(cat "$tmp/out")"
(cd "$layer" && git switch -q main)

# T10 never in the cloud, never during Away
CLAUDE_CODE_REMOTE=true run status && fail "T10 status runs in a cloud session"
mkdir -p "$p/away"; printf 'on\n9999999999\n' > "$p/away/.away-active"
run status && fail "T10 status runs during Away"
rm -f "$p/away/.away-active"

finish cloud-status

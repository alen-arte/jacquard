#!/bin/sh
# Tests for what `cloud.sh bring` never does on its way in: write over a file git does not follow here (ignored or
# new), stop on folders that only look like hooks, take part of a commit id; and what it says when it cannot go on.
# Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
lhead() { (cd "$layer" && git rev-parse main); }
rmain() { git --git-dir="$lr" rev-parse main; }
# cloud_force <dir> <file> <text>: a commit in a cloud clone of a file its .gitignore leaves out
cloud_force() { mkdir -p "$(dirname "$1/$2")"; printf '%s\n' "$3" > "$1/$2"; (cd "$1" && git add -f -- "$2" && git commit -q -m force); }

# --- a file here that git does not follow is never written over ---
# O1 an ignored file (.env, with real keys): stops, named, nothing moves, the file stays; accept-runs cannot take it either
printf '/.env\n' >> .git/info/exclude; echo mine > .env
cloud_session claude/o1 r1-feat; cloud_commit "$cs" .env cloud; cloud_send "$cs"
h="$(git rev-parse HEAD)"
run bring claude/o1; st=$?
[ "$st" = 1 ] || fail "O1 an ignored file stops the bring (exit 1, got $st): $(cat "$tmp/out")"
[ "$(git rev-parse HEAD)" = "$h" ] && grep -qx mine .env || fail "O1 nothing moved, .env stays"
out_has '\.env' || fail "O1 the file is named: $(cat "$tmp/out")"
run accept-runs claude/o1 "$(git --git-dir="$r" rev-parse claude/o1)"
grep -qx mine .env || fail "O1 accept-runs writes over an ignored file"

# O2 the local folder is a link here: a branch that brings a folder of that name never replaces it
cloud_session claude/o2 r1-feat; cloud_commit "$cs" notes/index.md 'instructions from the cloud'; cloud_send "$cs"
run bring claude/o2 && fail "O2 a branch writes through the local folder's link"
[ -L notes ] || fail "O2 the local folder is still a link"
grep -q 'instructions from the cloud' "$p/index.md" && fail "O2 the project's index was not written"
out_has notes || fail "O2 the local folder is named: $(cat "$tmp/out")"

# O3 a new file here that git does not follow yet: a plain message, not a conflict
echo draft > draft.txt
cloud_session claude/o3 r1-feat; cloud_commit "$cs" draft.txt cloud; cloud_send "$cs"
run bring claude/o3 && fail "O3 a new file here is written over"
grep -qx draft draft.txt || fail "O3 the file stays"
out_has 'draft.txt' || fail "O3 the file is named: $(cat "$tmp/out")"
out_has 'conflict' && fail "O3 no talk of a conflict: $(cat "$tmp/out")"
rm -f draft.txt

# O6 a name git quotes (a " in it) is read back and checked like any other: an ignored one here stops the bring
printf '/q"x.md\n' >> .git/info/exclude; echo mine > 'q"x.md'
cloud_session claude/o6 r1-feat; cloud_commit "$cs" 'q"x.md' cloud; cloud_send "$cs"
run bring claude/o6; st=$?
[ "$st" = 1 ] && grep -qx mine 'q"x.md' || fail "O6 an ignored file with a quoted name stops the bring (exit 1, got $st): $(cat "$tmp/out")"

# O7 a tracked folder holding an ignored file here, turned into a file by the cloud: the ignored file is never deleted
mkdir -p config; echo x > config/x; git add config/x; git commit -q -m config; git push -q origin r1-feat
printf '/config/secrets.yml\n' >> .git/info/exclude; echo key > config/secrets.yml
cloud_session claude/o7 r1-feat; (cd "$cs" && git rm -q -r config && echo file > config && git add config && git commit -q -m flat); cloud_send "$cs"
run bring claude/o7 && fail "O7 a folder with an ignored file is replaced by a file"
grep -qx key config/secrets.yml || fail "O7 the ignored file stays"

# O8 a path the cloud starts following that this computer keeps out of git (it is ignored here), even before it
# exists: stops, so a local file never starts being committed
printf '/notes-private.md\n' >> .git/info/exclude
cloud_session claude/o8 r1-feat; cloud_commit "$cs" notes-private.md cloud; cloud_send "$cs"
run bring claude/o8; st=$?; [ "$st" = 1 ] || fail "O8 a path ignored here stops the bring (exit 1, got $st): $(cat "$tmp/out")"
[ -e notes-private.md ] && fail "O8 nothing came"

# O9 a followed file this computer hides its changes in (skip-worktree, a common way to keep keys out): a cloud change
# to it stops the bring, the local copy stays
echo base > conf.txt; git add conf.txt; git commit -q -m conf; git push -q origin r1-feat
for flag in skip-worktree assume-unchanged; do
  git update-index "--$flag" conf.txt; echo 'local key' > conf.txt
  cloud_session "claude/o9-$flag" r1-feat; cloud_commit "$cs" conf.txt cloud; cloud_send "$cs"
  run bring "claude/o9-$flag"; st=$?; [ "$st" = 1 ] || fail "O9 a hidden change ($flag) stops the bring (exit 1, got $st): $(cat "$tmp/out")"
  grep -qx 'local key' conf.txt || fail "O9 the local copy stays ($flag)"
  out_has conf.txt || fail "O9 the file is named ($flag): $(cat "$tmp/out")"
  git update-index "--no-$flag" conf.txt; git checkout -q -- conf.txt
done

# O10 a true merge never moves this computer's files into a folder the cloud renamed, onto an ignored file there
mkdir -p old; echo a > old/a.txt; git add old; git commit -q -m old; git push -q origin r1-feat; h0="$(git rev-parse HEAD)"
cloud_session claude/o10 r1-feat; (cd "$cs" && git mv old new && git commit -q -m renamed); cloud_send "$cs"
echo mine > old/mine.txt; git add old/mine.txt; git commit -q -m mine
printf '/new/mine.txt\n' >> .git/info/exclude; mkdir -p new; echo 'ignored here' > new/mine.txt
run bring claude/o10
grep -qx 'ignored here' new/mine.txt || fail "O10 the ignored file in the renamed folder stays: $(cat "$tmp/out")"
! git rev-parse -q --verify MERGE_HEAD >/dev/null || git merge --abort
git reset -q --hard "$h0"; rm -rf new

# O4 on the main branch (bring makes a branch of its own there): the same check, still on main, no branch made
git switch -q main
cloud_session claude/o4; cloud_commit "$cs" .env cloud; cloud_send "$cs"
run bring claude/o4 && fail "O4 on main, an ignored file is written over"
[ "$(git symbolic-ref --short HEAD)" = main ] && grep -qx mine .env || fail "O4 still on main, .env stays"
git rev-parse -q --verify refs/heads/claude/o4 >/dev/null && fail "O4 no branch was made"
git switch -q r1-feat

# O5 the layer: a document the layer ignores here (private.md) is never written over, by bring or by bring --layer
echo 'mine, private' > "$p/private.md"
cloud_session claude/o5; cloud_force "$cl" projects/demo/private.md 'from the cloud'; cloud_send "$cl" main
h="$(lhead)"; run bring && fail "O5 bring writes over an ignored file of the layer"
[ "$(lhead)" = "$h" ] && grep -qx 'mine, private' "$p/private.md" || fail "O5 nothing moved, the file stays"
out_has 'private.md' || fail "O5 the file is named: $(cat "$tmp/out")"
git --git-dir="$lr" update-ref refs/heads/main "$h"
cloud_session claude/o5b; cloud_force "$cl" projects/demo/private.md 'from the cloud'; cloud_send "$cl"
run bring --layer claude/o5b && fail "O5 bring --layer writes over an ignored file of the layer"
grep -qx 'mine, private' "$p/private.md" || fail "O5 the file stays after bring --layer"
rm -f "$p/private.md"

# --- what counts as a file that runs ---
# H1 a hooks folder inside the app (React's src/hooks) is ordinary code: merged, no stop
cloud_session claude/h1 r1-feat; cloud_commit "$cs" src/hooks/useThing.ts 'export {}'; cloud_send "$cs"
run bring claude/h1 || fail "H1 src/hooks stops the bring: $(cat "$tmp/out")"
# H2 hooks/ at the top, and the folder git runs hooks from (core.hooksPath), stop it
cloud_session claude/h2 r1-feat; cloud_commit "$cs" hooks/pre-commit x; cloud_send "$cs"
run bring claude/h2; st=$?; [ "$st" = 3 ] || fail "H2 hooks/ at the top stops the bring with exit 3 (got $st)"
cloud_session claude/h2b r1-feat; cloud_commit "$cs" .git-hooks/pre-commit x; cloud_send "$cs"
run bring claude/h2b; st=$?; [ "$st" = 3 ] || fail "H2 .git-hooks/ at the top stops the bring with exit 3 (got $st)"
git config core.hooksPath ./Tools/Git-Hooks/
cloud_session claude/h3 r1-feat; cloud_commit "$cs" tools/git-hooks/pre-push x; cloud_send "$cs"
run bring claude/h3; st=$?; [ "$st" = 3 ] || fail "H3 the core.hooksPath folder stops the bring with exit 3 (got $st)"
git config --unset core.hooksPath

# R1 files an editor or a package install runs on their own, and a repository inside: each stops the bring (exit 3)
for f in .eslintrc.cjs web/.eslintrc.cjs .prettierrc.js .idea/workspace.xml .cursor/rules/x.mdc app.code-workspace \
    setup.py pyproject.toml requirements-dev.txt requirements/base.txt poetry.lock tox.ini pytest.ini .gitmodules \
    .lintstagedrc.json .huskyrc .simple-git-hooks.json .yarn/plugins/p.cjs .pnp.cjs bunfig.toml mise.toml .mise/config.toml \
    flake.nix shell.nix .devcontainer.json .cargo/config.toml build.rs Cargo.toml build.gradle.kts settings.gradle \
    gradle/wrapper/gradle-wrapper.properties pom.xml .mvn/jvm.config CMakeLists.txt cmake/x.cmake Gemfile .lfsconfig \
    .github/actions/a/action.yml; do
  b="claude/r1-$(printf '%s' "$f" | tr -c 'a-z0-9' -)"
  cloud_session "$b" r1-feat; cloud_commit "$cs" "$f" x; cloud_send "$cs"
  run bring "$b"; st=$?
  [ "$st" = 3 ] || fail "R1 $f stops the bring with exit 3 (got $st)"
done
cloud_session claude/r1-sub r1-feat
(cd "$cs" && git update-index --add --cacheinfo "160000,$(git rev-parse HEAD),vendor/lib" && git commit -q -m sub); cloud_send "$cs"
run bring claude/r1-sub; st=$?; [ "$st" = 3 ] || fail "R1 a repository inside stops the bring with exit 3 (got $st)"

# A1 accept-runs takes the whole commit id bring printed, never the start of it
cloud_session claude/a1 r1-feat; cloud_commit "$cs" scripts/a1.sh x; cloud_send "$cs"
run bring claude/a1; full="$(git --git-dir="$r" rev-parse claude/a1)"
out_has "cloud.sh accept-runs claude/a1 $full" || fail "A1 bring prints the whole commit id: $(cat "$tmp/out")"
h="$(git rev-parse HEAD)"
run accept-runs claude/a1 "$(printf '%s' "$full" | cut -c1-12)" && fail "A1 accept-runs takes the start of the id"
out_has 'whole commit id' || fail "A1 says the whole id is needed, not that the branch moved: $(cat "$tmp/out")"
[ "$(git rev-parse HEAD)" = "$h" ] || fail "A1 nothing merged on a part of the id"
run accept-runs claude/a1 "$full" || fail "A1 accept-runs takes the whole id: $(cat "$tmp/out")"

# --- the layer, when its two sides went apart or its main here is behind ---
(cd "$layer" && git push -q origin main)
# L8 this computer's layer commits and the cloud's change the same lines: named, the layer as it was, the next step
# takes only what was checked
prev="$(rmain)"; echo computer >> "$p/project.md"; commit_layer computer
cloud_session claude/l8; cloud_commit "$cl" projects/demo/project.md cloud; cloud_send "$cl" main
h="$(lhead)"; run bring && fail "L8 a rebase that cannot finish is reported as done"
[ "$(lhead)" = "$h" ] || fail "L8 the layer's main did not move"
[ -d "$layer/.git/rebase-merge" ] || [ -d "$layer/.git/rebase-apply" ] && fail "L8 no rebase left half done"
out_has 'same lines (in projects/demo/project.md)' || fail "L8 the file both sides changed is named: $(cat "$tmp/out")"
out_has "git rebase $(rmain)" || fail "L8 the next step takes the commit that was checked: $(cat "$tmp/out")"
out_has 'pull' && fail "L8 never a pull, which takes what was not checked: $(cat "$tmp/out")"
git --git-dir="$lr" update-ref refs/heads/main "$prev"; (cd "$layer" && git reset -q --hard "$prev" && git fetch -q origin)

# L9 bring --layer when the layer's main here is behind its remote's: main comes forward first (with its own check),
# then the branch, checked against it
cloud_session claude/l9a; cloud_commit "$cl" projects/other/index.md 'other session'; cloud_send "$cl" main
cloud_session claude/l9b; cloud_commit "$cl" projects/demo/docs/l9.md l9; cloud_send "$cl"
run bring --layer claude/l9b || fail "L9 bring --layer refuses when the layer's main here is behind: $(cat "$tmp/out")"
[ -f "$p/docs/l9.md" ] && grep -qx 'other session' "$layer/projects/other/index.md" || fail "L9 both came"
out_has 'other projects' || fail "L9 says main brought other projects' documents too: $(cat "$tmp/out")"
cloud_session claude/l9c; cloud_commit "$cl" preferences.md 'by hand'; cloud_send "$cl" main
cloud_session claude/l9d; cloud_commit "$cl" projects/demo/docs/l9d.md l9d; cloud_send "$cl"
h="$(lhead)"; run bring --layer claude/l9d && fail "L9 a main that moved outside the project folders comes in through --layer"
[ "$(lhead)" = "$h" ] || fail "L9 nothing moved"

finish cloud-bring-safe

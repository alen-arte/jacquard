#!/bin/sh
# Tests for what `cloud.sh bring` checks against what this computer ignores: a cloud branch never makes a file ignored
# here show as new (the next git add would commit it) without the user's yes, whatever rule ignores it here (a
# .gitignore, .git/info/exclude, the global excludes file), whatever .gitignore does it (a negation, a new one in a
# subfolder, one in another case), on any branch; and a check that cannot read a name never lets the rest through.
# Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
# back <commit>: this repo as it was before a case, whatever the bring did
back() { git merge --abort 2>/dev/null; git switch -q r1-feat 2>/dev/null; git reset -q --hard "$1"; }
# tracked_ignore <lines>: a .gitignore on r1-feat, sent to the remote, so the next cloud session starts from it
tracked_ignore() { printf '%s\n' "$1" > .gitignore; git add .gitignore; git commit -q -m ignore; git push -q origin r1-feat; }
# stops_3 <case> <file>: the last bring stopped with exit 3, nothing moved, and the file is named
stops_3() { [ "$st" = 3 ] && [ "$(git rev-parse HEAD)" = "$h" ] || fail "$1 stops the bring (exit 3, got $st): $(cat "$tmp/out")"
  out_has "$2" || fail "$1 names $2: $(cat "$tmp/out")"; }
h0="$(git rev-parse HEAD)"

# G1 a negation in a cloud .gitignore beats .git/info/exclude (CLAUDE.local.md is ignored there, not in a .gitignore)
cloud_session claude/g1 r1-feat; cloud_commit "$cs" .gitignore '!CLAUDE.local.md'; cloud_send "$cs"
h="$(git rev-parse HEAD)"; run bring claude/g1; st=$?
stops_3 G1 CLAUDE.local.md
out_has '!CLAUDE.local.md' || fail "G1 names the rule that does it: $(cat "$tmp/out")"
back "$h"

# G2 a negation beats the global excludes file (core.excludesFile)
printf '/.env.local\n' > "$tmp/global-ignore"; git config core.excludesFile "$tmp/global-ignore"; echo 'key=1' > .env.local
cloud_session claude/g2 r1-feat; cloud_commit "$cs" .gitignore '!.env.local'; cloud_send "$cs"
h="$(git rev-parse HEAD)"; run bring claude/g2; st=$?
stops_3 G2 .env.local
grep -qx 'key=1' .env.local || fail "G2 the file stays"
back "$h"; git config --unset core.excludesFile; rm -f .env.local

# G3 a new .gitignore in a subfolder re-includes a file a parent .gitignore ignores here
tracked_ignore '*.pem'; mkdir -p certs; echo cert > certs/dev.pem; h="$(git rev-parse HEAD)"
cloud_session claude/g3 r1-feat; cloud_commit "$cs" certs/.gitignore '!dev.pem'; cloud_send "$cs"
run bring claude/g3; st=$?
stops_3 G3 certs/dev.pem
back "$h"; rm -rf certs

# G5 a folder ignored here as a whole stops being ignored (a line taken out): named, the folder's files would show
tracked_ignore 'secrets/'; mkdir -p secrets; echo k > secrets/a.txt; h="$(git rev-parse HEAD)"
cloud_session claude/g5 r1-feat; cloud_commit "$cs" .gitignore '/other.txt'; cloud_send "$cs"
run bring claude/g5; st=$?
stops_3 G5 secrets
back "$h"; rm -rf secrets

# G9 what still goes on: a line taken out for a file not here, a negation for a file not here, lines only added
tracked_ignore '/gone.txt'; h="$(git rev-parse HEAD)"
cloud_session claude/g9 r1-feat; cloud_commit "$cs" .gitignore '/other.txt'; cloud_send "$cs"
run bring claude/g9 || fail "G9 a line taken out for a file not here stops the bring: $(cat "$tmp/out")"
back "$h"
cloud_session claude/g9b r1-feat; (cd "$cs" && printf '!absent.txt\n' >> .gitignore && git add .gitignore && git commit -q -m neg); cloud_send "$cs"
run bring claude/g9b || fail "G9 a negation for a file not here stops the bring: $(cat "$tmp/out")"
back "$h"
cloud_session claude/g9c r1-feat; (cd "$cs" && printf '*.log\n' >> .gitignore && git add .gitignore && git commit -q -m more); cloud_send "$cs"
run bring claude/g9c || fail "G9 lines only added stop the bring: $(cat "$tmp/out")"
back "$h"

# G10 a .gitignore named in another case (.GitIgnore), on a disk that ignores case: read as the .gitignore it is there;
# a folder named in another case (Sub/.gitignore for sub/) too; two that differ only in case cannot be checked (exit 1)
git rm -q .gitignore; git commit -q -m 'no .gitignore'; git push -q origin r1-feat
git config core.ignorecase true; echo k > key.txt; printf '/key.txt\n/sub/k2.txt\n' >> .git/info/exclude
mkdir -p sub; echo k > sub/k2.txt
cloud_session claude/g10 r1-feat; cloud_commit "$cs" .GitIgnore '!key.txt'; cloud_send "$cs"
h="$(git rev-parse HEAD)"; run bring claude/g10; st=$?
stops_3 G10 key.txt
back "$h"
cloud_session claude/g10b r1-feat; cloud_commit "$cs" Sub/.gitignore '!k2.txt'; cloud_send "$cs"
run bring claude/g10b; st=$?
stops_3 G10b sub/k2.txt
back "$h"
cloud_session claude/g10c r1-feat; cloud_commit "$cs" .GitIgnore '/a'; cloud_commit "$cs" .gitignore '/b'; cloud_send "$cs"
run bring claude/g10c; st=$?
[ "$st" = 1 ] && [ "$(git rev-parse HEAD)" = "$h" ] || fail "G10c two .gitignore names that differ only in case are refused (exit 1, got $st): $(cat "$tmp/out")"
out_has 'differ only in case' || fail "G10c says why: $(cat "$tmp/out")"
back "$h"; git config --unset core.ignorecase; rm -rf key.txt sub

# G11 a git with no merge-tree --write-tree (older than 2.38): the same stop, on what the cloud branch holds
mkdir -p "$tmp/oldgit"; real_git="$(command -v git)"
cat > "$tmp/oldgit/git" <<EOF
#!/bin/sh
for a; do [ "\$a" = merge-tree ] && { echo "usage: git merge-tree <base> <a> <b>" >&2; exit 129; }; done
exec "$real_git" "\$@"
EOF
chmod +x "$tmp/oldgit/git"
cloud_session claude/g11 r1-feat; cloud_commit "$cs" .gitignore '!CLAUDE.local.md'; cloud_send "$cs"
h="$(git rev-parse HEAD)"; PATH="$tmp/oldgit:$PATH" run bring claude/g11; st=$?
stops_3 G11 CLAUDE.local.md
back "$h"

# G11b with that git, a .gitignore line this branch took out since the cloud branch started, and a negation the cloud
# added at the top: the merge takes each .gitignore from the side that changed it, and so does the check
mkdir -p sub; printf 'x\n' > sub/.gitignore; git add sub/.gitignore; git commit -q -m 'sub ignores x'; git push -q origin r1-feat
cloud_session claude/g11b r1-feat; cloud_commit "$cs" .gitignore '!sub/x'; cloud_send "$cs"
printf '\n' > sub/.gitignore; git commit -q -am 'sub ignores nothing'; printf '/sub/x\n' >> .git/info/exclude; echo k > sub/x
h="$(git rev-parse HEAD)"; PATH="$tmp/oldgit:$PATH" run bring claude/g11b; st=$?
stops_3 G11b sub/x
back "$h"
# G11c with that git, a .gitignore both sides changed cannot be checked: refused (exit 1), saying a newer git checks it
cloud_session claude/g11c r1-feat; cloud_commit "$cs" sub/.gitignore 'y'; cloud_send "$cs"
PATH="$tmp/oldgit:$PATH" run bring claude/g11c; st=$?
[ "$st" = 1 ] && [ "$(git rev-parse HEAD)" = "$h" ] || fail "G11c refused (exit 1, got $st): $(cat "$tmp/out")"
out_has '2.38' || fail "G11c says a newer git checks it: $(cat "$tmp/out")"
back "$h"; rm -f sub/x

# G12 what this computer ignores in ways a stand-in must keep: a cache folder whose own .gitignore says *, a folder
# holding only files a rule ignores, a dir-only rule the cloud turns into secrets/* (the folder is no longer ignored,
# its files still are): goes on
tracked_ignore '*.log
secrets/'
mkdir -p .pytest_cache/v build secrets; printf '*\n' > .pytest_cache/.gitignore; echo c > .pytest_cache/v/c
echo l > build/a.log; echo s > secrets/s.txt; h="$(git rev-parse HEAD)"
cloud_session claude/g12 r1-feat; cloud_commit "$cs" g12.txt x; cloud_send "$cs"
run bring claude/g12 || fail "G12 a bring that changes no rule stops: $(cat "$tmp/out")"
back "$h"
cloud_session claude/g12b r1-feat; cloud_commit "$cs" .gitignore '*.log
secrets/*'; cloud_send "$cs"
run bring claude/g12b || fail "G12 secrets/ turned into secrets/* stops the bring: $(cat "$tmp/out")"
back "$h"
cloud_session claude/g12c r1-feat; cloud_commit "$cs" .gitignore '*.log'; cloud_send "$cs"
run bring claude/g12c; st=$?
stops_3 G12c secrets/s.txt
back "$h"; rm -rf .pytest_cache build secrets

# G13 a .gitignore both sides changed, the merge's conflict holding the cloud's negation: as git would write it
tracked_ignore '/x.txt'
cloud_session claude/g13 r1-feat; cloud_commit "$cs" .gitignore '!CLAUDE.local.md'; cloud_send "$cs"
printf '/y.txt\n' > .gitignore; git commit -q -am 'y'; h="$(git rev-parse HEAD)"
run bring claude/g13; st=$?
stops_3 G13 CLAUDE.local.md
back "$h"

# G14 a .gitignore at a path git never writes (inside .git), in a tree not made by git: refused (exit 1)
cloud_session claude/g14 r1-feat
(cd "$cs" && bl="$(printf '!CLAUDE.local.md\n' | git hash-object -w --stdin)" &&
  sub="$(printf '100644 blob %s\t.gitignore\n' "$bl" | git mktree)" &&
  top="$( { git ls-tree HEAD; printf '040000 tree %s\t.git\n' "$sub"; } | git mktree)" &&
  git push -q origin "$(git commit-tree "$top" -p HEAD -m odd):refs/heads/claude/g14") 2>/dev/null
if git --git-dir="$r" rev-parse -q --verify claude/g14 >/dev/null; then
  run bring claude/g14; st=$?
  [ "$st" = 1 ] && [ "$(git rev-parse HEAD)" = "$h" ] || fail "G14 a .gitignore inside .git is refused (exit 1, got $st): $(cat "$tmp/out")"
  [ -e .git/.gitignore ] && fail "G14 nothing written inside .git"
  back "$h"
else echo "· G14 skipped: this git does not let the test build such a tree"; fi

# G8 mise reads these when the folder is entered: they run code, so they stop the bring (exit 3)
for f in .config/mise/config.toml mise/config.toml .config/mise/conf.d/tools.toml; do
  b="claude/g8-$(printf '%s' "$f" | tr -c 'a-z0-9' -)"
  cloud_session "$b" r1-feat; cloud_commit "$cs" "$f" x; cloud_send "$cs"
  run bring "$b"; st=$?
  [ "$st" = 3 ] || fail "G8 $f stops the bring with exit 3 (got $st)"
  back "$h"
done

# G7 a tracked link the cloud turns into a folder, then a path ignored here (no file there yet) later in the same
# check: the name that cannot be checked never lets the ones after it through
mkdir -p real; echo r > real/r.txt; ln -s real lnk; git add real lnk; git commit -q -m link; git push -q origin r1-feat
printf '/z-ignored.txt\n' >> .git/info/exclude; h="$(git rev-parse HEAD)"
cloud_session claude/g7 r1-feat
(cd "$cs" && git rm -q lnk && mkdir lnk && echo x > lnk/x.md && echo cloud > z-ignored.txt && git add -f lnk/x.md z-ignored.txt && git commit -q -m g7)
cloud_send "$cs"
run bring claude/g7; st=$?
[ "$st" = 1 ] && [ "$(git rev-parse HEAD)" = "$h" ] || fail "G7 stops the bring, never accepted (exit 1, got $st): $(cat "$tmp/out")"
[ -e z-ignored.txt ] && fail "G7 the ignored path did not come"
out_has 'ignored on this computer: z-ignored.txt' || fail "G7 the ignored path after the link is named: $(cat "$tmp/out")"
back "$h"; rm -f z-ignored.txt

# G4 on the main branch, a cloud branch from an older main: switching to it drops a .gitignore line main added since,
# so a file ignored here would show as new. Stops, still on main, no branch made
git switch -q main; hm="$(git rev-parse HEAD)"
cloud_session claude/g4; cloud_commit "$cs" g4.txt x; cloud_send "$cs"
printf '/.env.prod\n' > .gitignore; git add .gitignore; git commit -q -m 'ignore .env.prod'; echo 'prod=1' > .env.prod
h="$(git rev-parse HEAD)"; run bring claude/g4; st=$?
[ "$st" = 3 ] && [ "$(git symbolic-ref --short HEAD)" = main ] || fail "G4 on main, stops (exit 3, got $st), still on main: $(cat "$tmp/out")"
git rev-parse -q --verify refs/heads/claude/g4 >/dev/null && fail "G4 no branch was made"
out_has '\.env\.prod' || fail "G4 names the file: $(cat "$tmp/out")"
git switch -q main 2>/dev/null; git reset -q --hard "$hm"; rm -f .env.prod; git switch -q r1-feat

# G6 a crossed history (two merge bases): a file ignored here that the merge would write is found, whichever base
# git would pick. Each side added f, each merged the other's first commit; this one then stopped following f
back "$h0"; git push -q -f origin r1-feat
cloud_session claude/g6 r1-feat; cloud_commit "$cs" f.txt one; cloud_send "$cs"
echo two > f.txt; git add f.txt; git commit -q -m 'f two'; git push -q origin r1-feat
git fetch -q origin; git merge -q --no-edit origin/claude/g6 >/dev/null 2>&1; echo two > f.txt; git add f.txt; git commit -q -m crossed
git rm -q f.txt; git commit -q -m 'stop following f'; printf '/f.txt\n' >> .git/info/exclude; echo secret > f.txt
(cd "$cs" && git fetch -q origin && { git merge -q --no-edit origin/r1-feat >/dev/null 2>&1; echo one > f.txt; git add f.txt; git commit -q -m crossed; })
cloud_send "$cs"; git fetch -q origin
[ "$(git merge-base --all HEAD origin/claude/g6 | grep -c .)" = 2 ] || fail "G6 setup: two merge bases"
h="$(git rev-parse HEAD)"; run bring claude/g6; st=$?
[ "$st" = 1 ] && [ "$(git rev-parse HEAD)" = "$h" ] || fail "G6 a crossed history stops the bring (exit 1, got $st): $(cat "$tmp/out")"
git rev-parse -q --verify MERGE_HEAD >/dev/null && fail "G6 no merge was started"
grep -qx secret f.txt || fail "G6 the ignored file stays"
out_has 'f.txt' || fail "G6 the file is named: $(cat "$tmp/out")"
back "$h"

# L11 the layer, both sides moved: the rebase first puts the cloud's main here whole, so a file this computer stopped
# following since (ignored here now, with local content) is checked against all of it: refused, the file stays
(cd "$layer" && echo v1 > "$p/private.md" && git add -f projects/demo/private.md && git commit -q -m private && git push -q origin main)
cloud_session claude/l11; cloud_commit "$cl" projects/demo/docs/l11.md l11; cloud_send "$cl" main
(cd "$layer" && git rm -q --cached projects/demo/private.md && git commit -q -m 'stop following private.md')
echo 'mine, private' > "$p/private.md"; lh="$(cd "$layer" && git rev-parse main)"
run bring && fail "L11 a rebase writes over a file the layer ignores here"
grep -qx 'mine, private' "$p/private.md" && [ "$(cd "$layer" && git rev-parse main)" = "$lh" ] || fail "L11 nothing moved, the file stays"
out_has 'private.md' || fail "L11 the file is named: $(cat "$tmp/out")"

finish cloud-bring-ignore

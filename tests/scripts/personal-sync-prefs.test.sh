#!/bin/sh
# Tests for scripts/personal-sync.sh on the computer: the preferences every project loads (the layer's preferences.md)
# go up with any project's backup. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
psync() { sh "$sync" "$@" > "$tmp/out" 2>&1; }
sent() { git --git-dir="$lr" log --format=%s main; }
prefs_up() { git --git-dir="$lr" show main:preferences.md; }
echo terms > "$layer/privacy-terms.txt"; commit_layer terms

# F1 they go up when they changed: in a commit of their own, announced
echo f1 >> "$p/index.md"; echo 'new rule' >> "$layer/preferences.md"
psync 'R9: docs' || fail "F1 backup with changed preferences: $(cat "$tmp/out")"
prefs_up | grep -q 'new rule' || fail "F1 the preferences went up"
git --git-dir="$lr" log --format=%s -n 1 main -- preferences.md | grep -qx 'preferences: updated' || fail "F1 their commit says what it holds, not the project's message: $(sent | head -n 3)"
git --git-dir="$lr" log --format=%s -n 1 main -- projects/demo | grep -qx 'R9: docs' || fail "F1 the project's commit keeps its message"
[ "$(git --git-dir="$lr" log -n 1 --format= --name-only --full-diff main -- preferences.md)" = preferences.md ] || fail "F1 the preferences' commit holds nothing else"
out_has 'preferences.md.*+1' || fail "F1 announces them with the lines changed: $(cat "$tmp/out")"
out_has 'new rule' && fail "F1 their content is not printed"

# F2 only the preferences changed: they go up all the same; unchanged, they are not mentioned
echo 'rule two' >> "$layer/preferences.md"; n="$(sent | grep -c .)"
psync 'R9: docs' || fail "F2 backup of the preferences alone: $(cat "$tmp/out")"
prefs_up | grep -q 'rule two' || fail "F2 the preferences went up alone"
[ "$(sent | grep -c .)" = $((n + 1)) ] || fail "F2 one commit, none empty for the project"
echo f2 >> "$p/index.md"; psync || fail "F2 backup with the preferences unchanged: $(cat "$tmp/out")"
out_has 'preferences' && fail "F2 unchanged preferences are not mentioned: $(cat "$tmp/out")"

# F3 the layer's other loose files, even staged, stay out and are not named
echo more >> "$layer/privacy-terms.txt"; (cd "$layer" && git add privacy-terms.txt); echo 'rule three' >> "$layer/preferences.md"
psync || fail "F3 backup with another loose file changed: $(cat "$tmp/out")"
prefs_up | grep -q 'rule three' || fail "F3 the preferences went up"
git --git-dir="$lr" show main:privacy-terms.txt | grep -q more && fail "F3 another loose file went up"
out_has 'privacy-terms' && fail "F3 the other loose file is not named"
(cd "$layer" && git diff --cached --name-only) | grep -qx privacy-terms.txt || fail "F3 its staged change is left as it was"
(cd "$layer" && git reset -q && git checkout -q -- privacy-terms.txt)

# F4 left out and said, while the project's backup goes on: kept_out <case> [<text>] checks that what went up is still
# a plain file without the text
kept_out() {
  echo "$1" >> "$p/index.md"
  psync || fail "$1 the project's backup goes on: $(cat "$tmp/out")"
  git --git-dir="$lr" show main:projects/demo/index.md | grep -q "$1" || fail "$1 the project went up"
  [ "$(git --git-dir="$lr" ls-tree main preferences.md | cut -d' ' -f1)" = 100644 ] && [ -n "$(prefs_up)" ] ||
    fail "$1 what went up before is still there"
  [ -z "${2:-}" ] || ! prefs_up | grep -q "$2" || fail "$1 the preferences went up"
  out_has 'preferences.md.*not backed up' || fail "$1 says so: $(cat "$tmp/out")"
}
# missing, a link in their place, or emptied by a bad write: with the way to get the last ones back
mv "$layer/preferences.md" "$tmp/prefs"; kept_out F4-missing
out_has 'git checkout HEAD -- preferences.md' || fail "F4 says how to get them back: $(cat "$tmp/out")"
ln -s "$tmp/prefs" "$layer/preferences.md"; kept_out F4-link; rm "$layer/preferences.md"
out_has 'the file it points to' || fail "F4 a link's text may be elsewhere: $(cat "$tmp/out")"
: > "$layer/preferences.md"; kept_out F4-empty
printf '\n \n' > "$layer/preferences.md"; kept_out F4-blank; mv "$tmp/prefs" "$layer/preferences.md"
# emptied while git holds a newer version, staged: never the step that would lose it
cp "$layer/preferences.md" "$tmp/prefs"; echo staged-rule >> "$layer/preferences.md"; (cd "$layer" && git add preferences.md)
: > "$layer/preferences.md"; kept_out F4-staged staged-rule
out_has 'git checkout HEAD' && fail "F4 the step given would lose the staged version: $(cat "$tmp/out")"
(cd "$layer" && git show :preferences.md) | grep -q staged-rule || fail "F4 the staged version is still there"
(cd "$layer" && git reset -q); mv "$tmp/prefs" "$layer/preferences.md"
# removed in git but still there, or half merged (a stash that does not fit leaves no mark but the file's)
echo removed-one >> "$layer/preferences.md"; (cd "$layer" && git rm -q --cached preferences.md)
kept_out F4-removed removed-one
(cd "$layer" && git reset -q && git checkout -q -- preferences.md)
echo stashed >> "$layer/preferences.md"; (cd "$layer" && git stash -q)
echo other-line >> "$layer/preferences.md"; psync || fail "F4 setup: $(cat "$tmp/out")"
(cd "$layer" && git stash pop -q >/dev/null 2>&1); grep -q '<<<<' "$layer/preferences.md" || fail "F4 setup: no conflict"
kept_out F4-merged '<<<<'
(cd "$layer" && git reset -q); kept_out F4-marks '<<<<'   # git no longer says so, and the marks are still in the text
out_has 'two versions' || fail "F4 says the text holds two versions: $(cat "$tmp/out")"
(cd "$layer" && git reset -q && git checkout -q -- preferences.md && git stash drop -q)

# F5 their commit fails: said, and the project goes up; the next backup takes them
printf '#!/bin/sh\n! git diff --cached --name-only | grep -qx preferences.md\n' > "$layer/.git/hooks/pre-commit"
chmod +x "$layer/.git/hooks/pre-commit"
echo refused-once >> "$layer/preferences.md"; kept_out F5 refused-once
out_has "git commit -m 'preferences: updated' -- preferences.md" || fail "F5 gives the way to see why: $(cat "$tmp/out")"
rm "$layer/.git/hooks/pre-commit"; psync || fail "F5 the next backup: $(cat "$tmp/out")"
prefs_up | grep -q refused-once || fail "F5 the next backup takes them"

# F7 only the preferences were committed and the remote went ahead: the stop says that commit stays here
cloud_session claude/f7; cloud_commit "$cl" projects/other/f7.md f7; cloud_send "$cl" main
echo 'rule seven' >> "$layer/preferences.md"
psync && fail "F7 stops when the remote went ahead"
out_has 'what was committed stays here' || fail "F7 says so: $(cat "$tmp/out")"
(cd "$layer" && git fetch -q origin && git reset -q --hard origin/main)

# F6 a layer that ignores its preferences: they stay here and nothing stops
(cd "$layer" && git rm -q --cached preferences.md && printf 'private.md\npreferences.md\n' > .gitignore && git add .gitignore && git commit -q -m 'ignore the preferences')
echo f6 >> "$p/index.md"; echo ignored-rule >> "$layer/preferences.md"
psync || fail "F6 backup with the preferences ignored: $(cat "$tmp/out")"
prefs_up >/dev/null 2>&1 && fail "F6 ignored preferences went up"
git --git-dir="$lr" show main:projects/demo/index.md | grep -q f6 || fail "F6 the project still goes up"

finish personal-sync-prefs

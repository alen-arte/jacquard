#!/bin/sh
# Tests for `cloud.sh bring` of the personal layer when it holds changes not backed up: each project sees only its
# own. They stay as they are, staged or not, and stop a bring only where the cloud changed the same file, naming the
# file and whose backup frees it. Setup: cloud-lib.sh (both repos up to date with their remotes).
. "$(dirname "$0")/cloud-lib.sh"
# undo_other: the other project's folder back as the layer's main has it
undo_other() { (cd "$layer" && git reset -q && git checkout -q -- projects/other && rm -f projects/other/new.md); }
# single_worktree: no worktree left behind in the layer
single_worktree() { [ "$(cd "$layer" && git worktree list | grep -c .)" = 1 ]; }

# L10 another project has changes not backed up (one staged, one a new file), this computer has
# a layer commit of its own, the cloud brings a commit of this project: it comes, this computer's goes on top, and the
# other project's changes stay byte for byte, the new file still staged, without a word about that project
echo computer2 > "$p/docs/l10.md"; commit_layer l10
cloud_session claude/l10; cloud_commit "$cl" projects/demo/docs/l10b.md x; cloud_send "$cl" main
echo dirty >> "$layer/projects/other/index.md"
printf 'staged\r\nline\n' > "$layer/projects/other/new.md"; (cd "$layer" && git add projects/other/new.md)
mkdir -p "$tmp/l10"; cp "$layer/projects/other/index.md" "$layer/projects/other/new.md" "$tmp/l10/"
run bring || fail "L10 another project's changes not backed up stop the bring: $(cat "$tmp/out")"
[ -f "$p/docs/l10b.md" ] && [ -f "$p/docs/l10.md" ] || fail "L10 both sides' files are here"
(cd "$layer" && git merge-base --is-ancestor "$(rmain)" main) || fail "L10 the cloud's main is under this computer's commit"
cmp -s "$tmp/l10/index.md" "$layer/projects/other/index.md" && cmp -s "$tmp/l10/new.md" "$layer/projects/other/new.md" ||
  fail "L10 the other project's changes stay byte for byte"
(cd "$layer" && git diff --cached --name-only) | grep -qx projects/other/new.md || fail "L10 the staged file stays staged"
[ -z "$(cd "$layer" && git stash list)" ] || fail "L10 nothing is set aside"
out_has 'other' && fail "L10 the other project is not named: $(cat "$tmp/out")"
single_worktree || fail "L10 no worktree left behind"
undo_other; (cd "$layer" && git push -q origin main)

# L10b this computer renamed a file of this project that has changes not backed up, and the cloud changed it under
# its old name: the move would carry the cloud's change into it, so it stops, nothing touched
echo 'a' > "$p/docs/old.md"; commit_layer old; (cd "$layer" && git push -q origin main)
(cd "$layer" && git mv projects/demo/docs/old.md projects/demo/docs/new.md && git commit -q -m rename)
cloud_session claude/l10b; printf 'a\ncloud\n' > "$cl/projects/demo/docs/old.md"
(cd "$cl" && git commit -q -am 'old, from the cloud'); cloud_send "$cl" main
echo 'mine, not backed up' >> "$p/docs/new.md"; cp "$p/docs/new.md" "$tmp/l10b"
h="$(lhead)"; run bring && fail "L10b a change carried through a rename into a file not backed up is brought over"
[ "$(lhead)" = "$h" ] && cmp -s "$tmp/l10b" "$p/docs/new.md" || fail "L10b nothing touched"
out_has 'projects/demo/docs/new.md' || fail "L10b the file is named: $(cat "$tmp/out")"
single_worktree || fail "L10b no worktree left behind"
(cd "$layer" && git checkout -q -- projects/demo/docs/new.md && git reset -q --hard "$(rmain)")

# L11 a change not backed up in this project, in a file the cloud changed too: stops naming it, nothing touched
echo mine > "$p/docs/l11.md"; commit_layer l11
cloud_session claude/l11; cloud_commit "$cl" projects/demo/docs/roadmap.md 'roadmap from the cloud'; cloud_send "$cl" main
echo 'not backed up' >> "$p/docs/roadmap.md"; cp "$p/docs/roadmap.md" "$tmp/l11"
h="$(lhead)"; run bring && fail "L11 a change not backed up that the cloud also changed is brought over"
[ "$(lhead)" = "$h" ] || fail "L11 the layer's main did not move"
cmp -s "$tmp/l11" "$p/docs/roadmap.md" || fail "L11 the change not backed up is as it was"
out_has 'projects/demo/docs/roadmap.md' && out_has 'not backed up' || fail "L11 the file is named, and why: $(cat "$tmp/out")"
out_has 'personal-sync.sh' || fail "L11 says how to go on: $(cat "$tmp/out")"
(cd "$layer" && git checkout -q -- projects/demo/docs/roadmap.md && git reset -q --hard "$(rmain)")

# L12 the same in another project's folder: stops naming that project and the line that frees it, nothing touched;
# once that project backs it up (personal-sync.sh commits before it stops on the remote), bring goes on: no circle
printf '1\n2\n3\n4\n5\n' > "$layer/projects/other/plan.md"; commit_layer plan; (cd "$layer" && git push -q origin main)
echo mine > "$p/docs/l12.md"; commit_layer l12
cloud_session claude/l12; printf 'one\n2\n3\n4\n5\n' > "$cl/projects/other/plan.md"
(cd "$cl" && git commit -q -am 'other from the cloud'); cloud_send "$cl" main
printf '1\n2\n3\n4\nfive\n' > "$layer/projects/other/plan.md"
h="$(lhead)"; run bring && fail "L12 a change not backed up in another project that the cloud also changed is brought over"
[ "$(lhead)" = "$h" ] || fail "L12 the layer's main did not move"
grep -qx five "$layer/projects/other/plan.md" || fail "L12 the other project's change is as it was"
out_has 'projects/other/plan.md' && out_has 'other: open it and run personal-sync.sh there' ||
  fail "L12 names the file, the project and the line that frees it: $(cat "$tmp/out")"
out_has "git add -A -- projects/other ':(exclude,icase)projects/other/migration-backup'" ||
  fail "L12 the terminal way out leaves a kit update's backup out: $(cat "$tmp/out")"
out_has '<project>' && fail "L12 the project's name is filled in: $(cat "$tmp/out")"
# the other project's own session backs it up: its commit stays, it stops on the remote ahead
wo="$tmp/work-other"; git init -q -b main "$wo"; ln -s "$layer/projects/other" "$wo/notes"
printf '@notes/index.md\n' > "$wo/CLAUDE.local.md"; (cd "$wo" && echo o > o.txt && git add o.txt && git commit -q -m init)
(cd "$wo" && sh "$sync" 'other: docs') > "$tmp/out" 2>&1 && fail "L12 the other project's backup stops on the remote ahead"
(cd "$layer" && git log -1 --format=%s main) | grep -qx 'other: docs' || fail "L12 its commit stays here: $(cat "$tmp/out")"
run bring || fail "L12 once the other project backed it up, bring goes on: $(cat "$tmp/out")"
[ "$(sed -n '1p;5p' "$layer/projects/other/plan.md" | tr '\n' ' ')" = "one five " ] || fail "L12 both sides' lines are here"
(cd "$layer" && git reset -q --hard "$(rmain)")

# L13 the layer's main here only behind: comes forward with another project's change not backed up left as it was
cloud_session claude/l13; cloud_commit "$cl" projects/demo/docs/l13.md x; cloud_send "$cl" main
echo dirty >> "$layer/projects/other/index.md"; cp "$layer/projects/other/index.md" "$tmp/l13"
run bring || fail "L13 a main only behind comes forward: $(cat "$tmp/out")"
[ -f "$p/docs/l13.md" ] && cmp -s "$tmp/l13" "$layer/projects/other/index.md" || fail "L13 it came, the other change intact"
out_has 'other' && fail "L13 the other project is not named: $(cat "$tmp/out")"
undo_other

# L14 bring --layer with a change not backed up in a file the branch changes: stops naming it, nothing touched
cloud_session claude/l14; cloud_commit "$cl" projects/demo/docs/roadmap.md 'roadmap, l14'; cloud_send "$cl"
echo 'not backed up' >> "$p/docs/roadmap.md"; cp "$p/docs/roadmap.md" "$tmp/l14"
h="$(lhead)"; run bring --layer claude/l14 && fail "L14 a branch that changes a file not backed up here is merged"
[ "$(lhead)" = "$h" ] && cmp -s "$tmp/l14" "$p/docs/roadmap.md" || fail "L14 nothing touched"
out_has 'projects/demo/docs/roadmap.md' && out_has 'not backed up' || fail "L14 the file is named, and why: $(cat "$tmp/out")"
(cd "$layer" && git checkout -q -- projects/demo/docs/roadmap.md)

# L15 bring --layer, a real merge (this computer has a commit of its own), with another project's change staged: the
# branch comes, the staged change stays staged
echo mine > "$p/docs/l15.md"; commit_layer l15
cloud_session claude/l15; cloud_commit "$cl" projects/demo/docs/l15b.md x; cloud_send "$cl"
echo staged >> "$layer/projects/other/index.md"; (cd "$layer" && git add projects/other/index.md)
run bring --layer claude/l15 || fail "L15 another project's staged change stops bring --layer: $(cat "$tmp/out")"
[ -f "$p/docs/l15b.md" ] && [ -f "$p/docs/l15.md" ] || fail "L15 both sides' files are here"
(cd "$layer" && git diff --cached --name-only) | grep -qx projects/other/index.md || fail "L15 the staged change stays staged"
single_worktree || fail "L15 no worktree left behind"
undo_other; (cd "$layer" && git reset -q --hard "$(rmain)")

# L16 another project backs up while bring works the new main out: nothing done; that backup stays on main and on disk
echo mine > "$p/docs/l16.md"; commit_layer l16
cloud_session claude/l16; cloud_commit "$cl" projects/demo/docs/l16b.md x; cloud_send "$cl" main
mkdir -p "$tmp/race"; realgit="$(command -v git)"
cat > "$tmp/race/git" <<EOF
#!/bin/sh
"$realgit" "\$@"; st=\$?
case "\$*" in *"worktree add"*) echo race >> projects/other/index.md; "$realgit" commit -q -am 'other: race' ;; esac
exit \$st
EOF
chmod +x "$tmp/race/git"
(PATH="$tmp/race:$PATH"; run bring) && fail "L16 bring moves main past a backup made while it ran"
(cd "$layer" && git log -1 --format=%s main) | grep -qx 'other: race' || fail "L16 the backup made meanwhile stays on main"
grep -qx race "$layer/projects/other/index.md" || fail "L16 and on disk"
out_has 'moved while this ran' || fail "L16 says why: $(cat "$tmp/out")"
single_worktree || fail "L16 no worktree left behind"
(cd "$layer" && git reset -q --hard "$(rmain)")

# L17 crossings in this project and in another: this project's comes first (back it up here)
cloud_session claude/l17; printf 'cloud\n' >> "$cl/projects/demo/docs/roadmap.md"; printf 'cloud\n' >> "$cl/projects/other/index.md"
(cd "$cl" && git commit -q -am 'both, from the cloud'); cloud_send "$cl" main
echo mine >> "$p/docs/roadmap.md"; echo mine >> "$layer/projects/other/index.md"
h="$(lhead)"; run bring && fail "L17 a mixed crossing is brought over"
[ "$(lhead)" = "$h" ] || fail "L17 nothing moved"
out_has 'back them up first' && out_has 'projects/demo/docs/roadmap.md' || fail "L17 this project's crossing is named first: $(cat "$tmp/out")"
(cd "$layer" && git checkout -q -- projects && git reset -q --hard "$(rmain)")

# L18 a crossing that differs only in case (a disk may ignore it): stops
cloud_session claude/l18; cloud_commit "$cl" projects/demo/docs/ROADMAP.md 'upper case'; cloud_send "$cl" main
echo mine >> "$p/docs/roadmap.md"
h="$(lhead)"; run bring && fail "L18 a file differing only in case from one not backed up is brought over"
[ "$(lhead)" = "$h" ] && out_has 'projects/demo/docs/roadmap.md' || fail "L18 stops naming it: $(cat "$tmp/out")"
(cd "$layer" && git checkout -q -- projects)

# L19 the files a stop names inline: the first 5 on one line and how many more; a short list as is; none, nothing
line() { (. "$kit/scripts/common-core.sh"; . "$kit/scripts/common.sh"; printf '%b' "$1" | capped_line); }
[ "$(line 'a\nb\nc\nd\ne\nf\ng\n')" = 'a b c d e … and 2 more' ] || fail "L19 seven files: $(line 'a\nb\nc\nd\ne\nf\ng\n')"
[ "$(line 'x\ny\n')" = 'x y' ] || fail "L19 two files: $(line 'x\ny\n')"
[ -z "$(line '')" ] || fail "L19 no files prints something"

finish cloud-bring-projects

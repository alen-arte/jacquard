#!/bin/sh
# Tests for the preferences in a cloud session: personal-sync.sh shows what changed in them and never sends them;
# scripts/prefs-push.sh sends them, only as the user saw them; a join of the layer keeps a change not sent yet; the
# computer takes them. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
prefs_push="$kit/scripts/prefs-push.sh"
mv "$tmp/bin/gh" "$tmp/gh"   # no gh in the cloud; the computer's cases put it back
psync() { in_cloud "$cs" sh "$sync" "$@" > "$tmp/out" 2>&1; }
ppush() { in_cloud "$cs" sh "$prefs_push" "$@" > "$tmp/out" 2>&1; }
half() { (cd "$cl" && git rev-parse -q --verify MERGE_HEAD >/dev/null); }
session() { cloud_session "claude/$1"; cloud_link; }
mprefs() { git --git-dir="$lr" show main:preferences.md; }
id() { (cd "$cl" && git hash-object -- preferences.md); }   # what the user saw
prefs_here() { (cd "$cl" && git status --porcelain -- preferences.md); }
d=projects/demo/docs
for i in 1 2 3 4 5 6 7 8 9; do echo "rule $i"; done > "$layer/preferences.md"; echo note > "$p/docs/note.md"
commit_layer base; (cd "$layer" && git push -q origin main)

# P1 changed here: the backup shows the lines and the command with this content's id, and sends only the documents
session p1; sed_i 's/rule 9/rule 9 changed/' "$cl/preferences.md"; echo p1 > "$cl/$d/p1.md"
psync || fail "P1 the backup fails: $(cat "$tmp/out")"
git --git-dir="$lr" show "main:$d/p1.md" >/dev/null 2>&1 || fail "P1 the document went up"
mprefs | grep -q changed && fail "P1 the preferences went up without the yes"
out_has '+rule 9 changed' && out_has "prefs-push.sh $(id)" || fail "P1 shows the change and its command: $(cat "$tmp/out")"
psync --closing; out_has '+rule 9 changed' && ! out_has 'prefs-push.sh' || fail "P1 a closing gives the command that asks, with nobody here: $(cat "$tmp/out")"

# P2 sent: a commit of their own on main, nothing else in it, and this session's copy stands on it: nothing more to say
ppush "$(id)" || fail "P2 they do not go up: $(cat "$tmp/out")"
mprefs | grep -qx 'rule 9 changed' || fail "P2 main has them"
[ "$(git --git-dir="$lr" log -1 --format= --name-only main)" = preferences.md ] || fail "P2 their commit holds something else"
[ "$(git --git-dir="$lr" log -1 --format=%s main)" = 'preferences: updated' ] || fail "P2 their commit says what it holds"
[ "$(cd "$cl" && git rev-parse HEAD)" = "$(rmain)" ] && [ -z "$(prefs_here)" ] || fail "P2 the session's copy is not on that commit"
psync; out_has 'preferences.md' && fail "P2 the next backup still names them: $(cat "$tmp/out")"
[ -z "$(git --git-dir="$lr" for-each-ref refs/heads/claude/p1)" ] || fail "P2 a claude/ branch carries them"

# P3 refused, nothing sent: no id, part of one, another one, a change after the user saw it, blank, a link, git's marks
session p3; sed_i 's/rule 1/rule 1 p3/' "$cl/preferences.md"; m="$(rmain)"; was="$(id)"
for arg in '' "$(printf '%s' "$was" | cut -c1-8)" "$(printf '%040d' 0)" --force "x $was"; do
  ppush $arg && fail "P3 goes up with '$arg'"
done
ppush "$was" extra && fail "P3 takes a second argument"
echo later >> "$cl/preferences.md"; ppush "$was" && fail "P3 sends what the user did not see"
out_has 'changed since' || fail "P3 says why: $(cat "$tmp/out")"
cp "$cl/preferences.md" "$tmp/prefs"
printf ' \n' > "$cl/preferences.md"; ppush "$(id)" && fail "P3 blank preferences go up"
rm "$cl/preferences.md"; ln -s "$tmp/prefs" "$cl/preferences.md"; ppush "$(id)" && fail "P3 a link goes up"
rm "$cl/preferences.md"; printf '<<<<<<< one side\na\n=======\nb\n>>>>>>> the other\n' > "$cl/preferences.md"; ppush "$(id)" && fail "P3 two versions go up"
[ "$(rmain)" = "$m" ] || fail "P3 something went up"
psync || fail "P3 the documents' backup stops: $(cat "$tmp/out")"
out_has 'two versions' || fail "P3 the backup says why they cannot go: $(cat "$tmp/out")"
psync --closing; out_has '+>>>>>>> the other' || fail "P3 a closing asks for lines it does not show: $(cat "$tmp/out")"

# P4 never on the computer, never during Away
echo x >> "$layer/preferences.md"
(cd "$w" && sh "$prefs_push" "$(cd "$layer" && git hash-object preferences.md)" > "$tmp/out" 2>&1) && fail "P4 runs on the computer"
out_has 'is for a cloud session; on the computer personal-sync.sh' || fail "P4 names the computer's way: $(cat "$tmp/out")"
(cd "$layer" && git checkout -q -- preferences.md)
session p4; echo p4 >> "$cl/preferences.md"; mkdir -p "$cl/projects/demo/away"; printf 'on\n9999999999\n' > "$cl/projects/demo/away/.away-active"
ppush "$(id)" && fail "P4 runs during Away"

# P5 main moved in something else: they go up over it, and the session's copy comes forward
session p5; echo p5 >> "$cl/preferences.md"; other_session "$d/p5.md" theirs
ppush "$(id)" || fail "P5 they do not go up: $(cat "$tmp/out")"
mprefs | grep -qx p5 && git --git-dir="$lr" show "main:$d/p5.md" | grep -q theirs || fail "P5 main has both"
[ -f "$cl/$d/p5.md" ] && [ -z "$(prefs_here)" ] || fail "P5 the session's copy did not come forward"

# P6 main's preferences changed too, on other lines: nothing goes up, main's change is shown; --start joins both here,
# with a new id to show
session p6; sed_i 's/rule 3/rule 3 mine/' "$cl/preferences.md"; was="$(id)"
other_session preferences.md "$(mprefs | sed 's/rule 7/rule 7 theirs/')"; m="$(rmain)"
ppush "$was" && fail "P6 writes over the other change"
[ "$(rmain)" = "$m" ] && out_has 'rule 7 theirs' && out_has 'personal-sync.sh --start' || fail "P6 shows main's change and the way: $(cat "$tmp/out")"
psync --start || fail "P6 --start stops: $(cat "$tmp/out")"
grep -qx 'rule 3 mine' "$cl/preferences.md" && grep -qx 'rule 7 theirs' "$cl/preferences.md" || fail "P6 both are here: $(cat "$cl/preferences.md")"
[ "$(cd "$cl" && git rev-parse HEAD)" = "$m" ] || fail "P6 main did not come here"
out_has '+rule 3 mine' && ! out_has 'rule 7 theirs' && out_has "prefs-push.sh $(id)" && [ "$(id)" != "$was" ] || fail "P6 shows only what would go up: $(cat "$tmp/out")"
ppush "$(id)" || fail "P6 then they do not go up: $(cat "$tmp/out")"
mprefs | grep -qx 'rule 3 mine' && mprefs | grep -qx 'rule 7 theirs' || fail "P6 main has both"

# P7 the same, with documents of this session to join: the documents go up to main, not to a branch
session p7; sed_i 's/rule 3 mine/rule 3 again/' "$cl/preferences.md"; echo p7 > "$cl/$d/p7.md"
other_session preferences.md "$(mprefs | sed 's/rule 8/rule 8 theirs/')"
psync || fail "P7 the backup fails: $(cat "$tmp/out")"
git --git-dir="$lr" show "main:$d/p7.md" >/dev/null 2>&1 && ! half || fail "P7 the document went to a branch: $(cat "$tmp/out")"
grep -qx 'rule 3 again' "$cl/preferences.md" && grep -qx 'rule 8 theirs' "$cl/preferences.md" || fail "P7 both are here"
mprefs | grep -q again && fail "P7 the preferences went up without the yes"

# P8 the same lines on both sides: both versions in the file, nothing goes up until it is settled
session p8; sed_i 's/rule 5/rule 5 mine/' "$cl/preferences.md"; other_session preferences.md "$(mprefs | sed 's/rule 5/rule 5 theirs/')"
psync --start || fail "P8 --start stops: $(cat "$tmp/out")"
grep -q '^<<<<<<< ' "$cl/preferences.md" && grep -q 'rule 5 mine' "$cl/preferences.md" && grep -q 'rule 5 theirs' "$cl/preferences.md" || fail "P8 a version is lost: $(cat "$cl/preferences.md")"
out_has 'two versions' || fail "P8 says so: $(cat "$tmp/out")"
ppush "$(id)" && fail "P8 the two versions go up"
sed '/^<<<<<<< /d; /^=======$/,/^>>>>>>> /d' "$cl/preferences.md" > "$tmp/n"; cat "$tmp/n" > "$cl/preferences.md"
psync || fail "P8 settled, the backup fails: $(cat "$tmp/out")"
out_has '-rule 5 theirs' && out_has '+rule 5 mine' || fail "P8 shows what the user's version replaces: $(cat "$tmp/out")"
ppush "$(id)" || fail "P8 settled, they do not go up: $(cat "$tmp/out")"

# P9 a join of documents waits for the user, with a preferences change here: the change stays, nothing of it goes up
# until the join is finished; an Away block's closing leaves everything as it was
session p9; sed_i 's/rule 2/rule 2 mine/' "$cl/preferences.md"; echo mine > "$cl/$d/note.md"; cp "$cl/preferences.md" "$tmp/prefs"
rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
(cd "$tmp/os" && echo theirs > "$d/note.md" && sed 's/rule 6/rule 6 theirs/' preferences.md > "$tmp/n" && cat "$tmp/n" > preferences.md && git commit -q -am both && git push -q origin main)
psync --closing || fail "P9 the closing fails: $(cat "$tmp/out")"
cmp -s "$tmp/prefs" "$cl/preferences.md" && ! half || fail "P9 the closing does not leave the preferences as they were: $(diff "$tmp/prefs" "$cl/preferences.md")"
out_has 'only on this machine, so write these lines in the summary' || fail "P9 the closing does not say the preferences are not safe: $(cat "$tmp/out")"
psync; [ $? = 3 ] || fail "P9 does not wait: $(cat "$tmp/out")"
grep -qx 'rule 2 mine' "$cl/preferences.md" && grep -qx 'rule 6 theirs' "$cl/preferences.md" || fail "P9 both sides of the preferences are here"
m="$(rmain)"; ppush "$(id)" && fail "P9 the preferences go up with a join waiting"
out_has 'join' && [ "$(rmain)" = "$m" ] || fail "P9 says why: $(cat "$tmp/out")"
echo settled > "$cl/$d/note.md"; psync --settled || fail "P9 the join does not finish: $(cat "$tmp/out")"
mprefs | grep -q 'rule 2 mine' && fail "P9 the settled join took the preferences up"
out_has '+rule 2 mine' || fail "P9 the preferences still wait, shown: $(cat "$tmp/out")"
ppush "$(id)" || fail "P9 then they do not go up: $(cat "$tmp/out")"

# P8b the same line of the preferences on both sides, with a document of this session: the document goes up to main in
# one run, whatever the number of lines, and the file holds one set of marks; in an Away block's closing the file stays
# as it was, no marks, and the document goes to a branch
prefs_both() { # <session> <sed for mine> <sed for theirs>
  session "$1"; echo "$1" > "$cl/$d/$1.md"; sed_i "$2" "$cl/preferences.md"; cp "$cl/preferences.md" "$tmp/prefs"
  other_session preferences.md "$(mprefs | sed "$3")"
}
marks() { grep -cE '^(<<<<<<<|=======|>>>>>>>)' "$cl/preferences.md"; }
prefs_both p8b 's/^rule 5.*/rule 5 b/' 's/^rule 5.*/rule 5 c/'
psync || fail "P8b the backup stops: $(cat "$tmp/out")"
git --git-dir="$lr" show "main:$d/p8b.md" >/dev/null 2>&1 && ! half && [ "$(marks)" = 3 ] || fail "P8b the document is not on main, or the marks are not one set ($(marks)): $(cat "$tmp/out")"
prefs_both p8c 's/^rule 1.*/rule 1 b/; s/^rule 9.*/rule 9 b/' 's/^rule 1.*/rule 1 c/; s/^rule 9.*/rule 9 c/'
psync || fail "P8c the backup stops: $(cat "$tmp/out")"
git --git-dir="$lr" show "main:$d/p8c.md" >/dev/null 2>&1 && ! half && [ "$(marks)" = 6 ] || fail "P8c two lines: the document is not on main ($(marks) marks): $(cat "$tmp/out")"
prefs_both p8d 's/^rule 5.*/rule 5 d/' 's/^rule 5.*/rule 5 e/'
psync --closing || fail "P8d the closing stops: $(cat "$tmp/out")"
cmp -s "$tmp/prefs" "$cl/preferences.md" && ! half || fail "P8d the closing leaves marks or a half join: $(cat "$cl/preferences.md")"
git --git-dir="$lr" show "claude/p8d:$d/p8d.md" >/dev/null 2>&1 || fail "P8d the document is not safe on a branch: $(cat "$tmp/out")"
out_has '+rule 5 d' && ! out_has 'rule 5 e' && ! out_has 'prefs-push.sh [0-9a-f]' || fail "P8d the summary's lines are not this session's own: $(cat "$tmp/out")"
session p8e; sed_i 's/^rule 5.*/rule 5 f/' "$cl/preferences.md"   # joining a branch another session left keeps going too
psync --start || fail "P8e --start stops: $(cat "$tmp/out")"
git --git-dir="$lr" show "main:$d/p8d.md" >/dev/null 2>&1 || fail "P8e the branch left by the closing did not reach main: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/p8d

# P8f documents and preferences both in the same lines, in a closing: everything here as it was, byte for byte
session p8f; echo mine > "$cl/$d/note.md"; sed_i 's/^rule 5.*/rule 5 g/' "$cl/preferences.md"; cp "$cl/preferences.md" "$tmp/prefs"
both_moved() { # <text of note.md> <sed for the preferences> : one commit of another session on main
  rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
  (cd "$tmp/os" && echo "$1" > "$d/note.md" && sed "$2" preferences.md > "$tmp/n" && cat "$tmp/n" > preferences.md && git commit -q -am both && git push -q origin main)
}
both_moved theirs 's/^rule 5.*/rule 5 h/'
psync --closing || fail "P8f the closing fails: $(cat "$tmp/out")"
cmp -s "$tmp/prefs" "$cl/preferences.md" && [ "$(cat "$cl/$d/note.md")" = mine ] && ! half || fail "P8f the files are not as they were: $(cat "$cl/preferences.md")"
# and a join taken back after its preferences were joined here gives the same file back
cat > "$tmp/undo.sh" <<EOF
. "$kit/scripts/common-core.sh"; . "$kit/scripts/common.sh"; . "$kit/scripts/cloud/rule.sh"
tmpd="$tmp/undo"; mkdir -p "\$tmpd"; closing=0; settled=0; kept=""; name=demo; up_ref=refs/remotes/origin/main; remote=origin
here="$kit/scripts"
for _part in layer-git ignored inbound layer-move prefs meet wait save start; do . "$kit/scripts/cloud/\$_part.sh"; done
cd "$cl" && main_now && complete_history; up="\$(git rev-parse "\$up_ref")"
join "\$up" "\$the_main"; echo "join \$?"; undo_join; echo "undo \$?"
EOF
in_cloud "$cs" sh "$tmp/undo.sh" > "$tmp/out" 2>&1; out_has 'join 2' && out_has 'undo 0' || fail "P8f setup: $(cat "$tmp/out")"
cmp -s "$tmp/prefs" "$cl/preferences.md" && ! half || fail "P8f a join taken back does not give the preferences back: $(cat "$cl/preferences.md")"
git --git-dir="$lr" branch -q -D claude/p8f

# P8g nothing of this session to back up and main's preferences changed: a plain backup joins them, so what it shows is
# only this session's change, with a command that works
session p8g; sed_i 's/^rule 2.*/rule 2 g/' "$cl/preferences.md"; other_session preferences.md "$(mprefs | sed 's/^rule 7.*/rule 7 g/')"
psync || fail "P8g the backup fails: $(cat "$tmp/out")"
out_has '+rule 2 g' && ! out_has '-rule 7 g' || fail "P8g shows another session's change as undone here: $(cat "$tmp/out")"
ppush "$(id)" || fail "P8g the command it gave does not work: $(cat "$tmp/out")"
mprefs | grep -qx 'rule 2 g' && mprefs | grep -qx 'rule 7 g' || fail "P8g main has both"

session p8g2; sed_i 's/^rule 2.*/rule 2 i/' "$cl/preferences.md"; cp "$cl/preferences.md" "$tmp/prefs"   # the same line, in a closing
other_session preferences.md "$(mprefs | sed 's/^rule 2.*/rule 2 j/')"
psync --closing || fail "P8g the closing fails: $(cat "$tmp/out")"
cmp -s "$tmp/prefs" "$cl/preferences.md" && out_has 'nobody is here to choose' || fail "P8g the closing leaves two versions: $(cat "$cl/preferences.md")"

# P8h all the lines that go are shown, however many, with the count, and what to do on a no
session p8h; cp "$cl/preferences.md" "$tmp/prefs"; i=1; while [ $i -le 90 ]; do echo "long $i"; i=$((i + 1)); done >> "$cl/preferences.md"
psync || fail "P8h the backup fails: $(cat "$tmp/out")"
[ "$(grep -c '+long ' "$tmp/out")" = 90 ] && out_has '90 line(s) added, 0 taken out' && out_has 'If they say no' || fail "P8h lines the user would not see: $(tail -n 4 "$tmp/out")"

# P8i missing, blank or a link, with main's preferences moved: put back, said, and the documents go up
for how in missing blank link; do
  session "p8i$how"; echo "$how" > "$cl/$d/p8i.md"; other_session preferences.md "$(mprefs | sed "s/^rule 8.*/rule 8 $how/")"
  rm "$cl/preferences.md"
  case "$how" in blank) printf ' \n' > "$cl/preferences.md" ;; link) ln -s "$tmp/prefs" "$cl/preferences.md" ;; esac
  psync || fail "P8i $how: the backup stops: $(cat "$tmp/out")"
  out_has 'put back' && [ ! -L "$cl/preferences.md" ] && grep -qx "rule 8 $how" "$cl/preferences.md" || fail "P8i $how: not put back: $(cat "$tmp/out")"
  [ "$(git --git-dir="$lr" show "main:$d/p8i.md")" = "$how" ] || fail "P8i $how: the document is not on main: $(cat "$tmp/out")"
done
cmp -s "$tmp/prefs" /dev/null && fail "P8i the file a link named was emptied"

# P8j committed by hand in the layer, with documents, and in a join finished by hand: the documents go up, the
# preferences wait for the yes as any other change
session p8j; echo p8j > "$cl/$d/p8j.md"; sed_i 's/^rule 6.*/rule 6 hand/' "$cl/preferences.md"
(cd "$cl" && git add -A && git commit -q -m wip); psync || fail "P8j the backup stops: $(cat "$tmp/out")"
mprefs | grep -q hand && fail "P8j the preferences went up without the yes"
git --git-dir="$lr" show "main:$d/p8j.md" >/dev/null 2>&1 && out_has '+rule 6 hand' || fail "P8j the document waits, or the change is not shown: $(cat "$tmp/out")"
ppush "$(id)" || fail "P8j then they do not go up: $(cat "$tmp/out")"
session p8k; echo mine > "$cl/$d/note.md"; sed_i 's/^rule 6.*/rule 6 joined/' "$cl/preferences.md"; other_session "$d/note.md" 'theirs again'
psync; [ $? = 3 ] || fail "P8k setup: no join waits: $(cat "$tmp/out")"
echo both > "$cl/$d/note.md"; (cd "$cl" && git add -A && git commit -q -m join); psync; [ $? = 3 ] || fail "P8k it goes on without the yes: $(cat "$tmp/out")"
psync --settled || fail "P8k the yes does not go on: $(cat "$tmp/out")"
mprefs | grep -q 'rule 6 joined' && fail "P8k a join finished by hand took the preferences up"
out_has '+rule 6 joined' || fail "P8k they are not shown: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/p8k

# P9b a join that waits names what came in, and a change to the preferences made here is not part of it
session p9b; echo 'my rule' >> "$cl/preferences.md"; echo mine > "$cl/$d/note.md"; other_session "$d/note.md" theirs
psync; [ $? = 3 ] || fail "P9b does not wait: $(cat "$tmp/out")"
out_has 'read each again' && ! out_has 'preferences.md' || fail "P9b takes the change made here for what came in: $(cat "$tmp/out")"
git --git-dir="$lr" branch -q -D claude/p9b

# P10 cut while the change was set aside for a join: the next run puts it back, even one that brings nothing
session p10; sed_i 's/rule 4/rule 4 mine/' "$cl/preferences.md"; other_session preferences.md "$(mprefs | sed 's/rule 8/rule 8 p10/')"
cat > "$tmp/bin/git" <<EOF
#!/bin/sh
case " \$* " in *" merge "*) p=\$PPID; while [ "\$p" -gt 1 ]; do case "\$(ps -o args= -p \$p)" in "sh $sync"*) kill -KILL \$p ;; esac; p=\$(ps -o ppid= -p \$p | tr -d ' '); done; exit 1 ;; esac
exec $(command -v git) "\$@"
EOF
chmod +x "$tmp/bin/git"; psync --start >/dev/null 2>&1; rm -f "$tmp/bin/git"
grep -q 'rule 4 mine' "$cl/preferences.md" && fail "P10 setup: it was not cut half way"
psync || fail "P10 the next backup fails: $(cat "$tmp/out")"
grep -qx 'rule 4 mine' "$cl/preferences.md" || fail "P10 the next backup leaves the change set aside: $(cat "$tmp/out")"
psync --start || fail "P10 the next run fails: $(cat "$tmp/out")"
grep -qx 'rule 4 mine' "$cl/preferences.md" && grep -q 'rule 8 p10' "$cl/preferences.md" || fail "P10 the change is lost: $(cat "$cl/preferences.md")"

# and cut just after it was back in the file, before that was noted: not joined twice
session p10b; sed_i 's/^rule 5.*/rule 5 k/' "$cl/preferences.md"; other_session preferences.md "$(mprefs | sed 's/^rule 5.*/rule 5 l/')"
psync --start || fail "P10b setup: $(cat "$tmp/out")"; [ "$(marks)" = 3 ] || fail "P10b setup: $(marks) marks"
keep="$cl/.git/jacquard-preferences"; [ -f "$keep.made" ] || id > "$keep.made"
(cd "$cl" && git rev-parse "HEAD~1:preferences.md") > "$keep.base"; sed 's/^rule 5.*/rule 5 k/' "$tmp/prefs" > "$keep"
psync; [ "$(marks)" = 3 ] || fail "P10b the marks are nested: $(cat "$cl/preferences.md")"

# P11 another session moves main at that moment: again, over it; GitHub refusing: nothing went up, and it says so
session p11; echo p11 >> "$cl/preferences.md"; echo 1 > "$tmp/races"
cat > "$tmp/on-git" <<EOF
#!/bin/sh
[ "\$1" = git-receive-pack ] || exit 0
n="\$(cat "$tmp/races")"; [ "\$n" -gt 0 ] || exit 0; echo \$((n - 1)) > "$tmp/races"
cd "$lr" && t="\$(git rev-parse 'main^{tree}')" && git update-ref refs/heads/main "\$(git commit-tree -p main -m race "\$t")"
EOF
chmod +x "$tmp/on-git"; cp "$tmp/on-git" "$tmp/on-git.was"; ppush "$(id)" || fail "P11 a race stops it: $(cat "$tmp/out")"; rm -f "$tmp/on-git"
mprefs | grep -qx p11 || fail "P11 main has them after a race"
printf '#!/bin/sh\nexit 1\n' > "$lr/hooks/pre-receive"; chmod +x "$lr/hooks/pre-receive"
echo p11b >> "$cl/preferences.md"; ppush "$(id)" && fail "P11 says it went up"
out_has 'nothing pushed' || fail "P11 says so: $(cat "$tmp/out")"
grep -qx p11b "$cl/preferences.md" || fail "P11 the change here is lost"
rm -f "$lr/hooks/pre-receive"
sed 's/^n=.*/n=1/; s/; echo .*//' "$tmp/on-git.was" > "$tmp/on-git"; chmod +x "$tmp/on-git"   # a race every time
ppush "$(id)" && fail "P11 goes on past three races"; rm -f "$tmp/on-git"
out_has 'kept moving' || fail "P11 says why it gave up: $(cat "$tmp/out")"

# P12 the computer takes them with the rest, and names them; blank, deleted or a link stops it
mv "$tmp/gh" "$tmp/bin/gh"; run bring || fail "P12 bring stops: $(cat "$tmp/out")"
grep -qx p11 "$layer/preferences.md" && out_has 'preferences.md' || fail "P12 they are here and named: $(cat "$tmp/out")"
prefs_stop() { # <case> : the last commit of $cl, on main, stops the bring; then main goes back
  h="$(lhead)"; cloud_send "$cl" main; run bring && fail "P12 bring takes $1"
  [ "$(lhead)" = "$h" ] && out_has 'preferences.md' || fail "P12 $1 is not named: $(cat "$tmp/out")"
  git --git-dir="$lr" update-ref refs/heads/main "$h"
}
session p12a; cloud_commit "$cl" preferences.md ' '; prefs_stop 'blank preferences'
session p12b; (cd "$cl" && git rm -q preferences.md && git commit -q -m rm); prefs_stop 'deleted preferences'
session p12c; (cd "$cl" && ln -sf /etc/passwd preferences.md && git add -A && git commit -q -m ln); prefs_stop 'a link for the preferences'
# and a change to them here, not backed up: the way out is this project's backup, then bring again
session p12d; cloud_commit "$cl" preferences.md "$(mprefs | sed 's/rule 1/rule 1 cloud/')"; cloud_send "$cl" main
echo here >> "$layer/preferences.md"; run bring && fail "P12 bring takes them over a change here"
out_has 'personal-sync.sh' && ! out_has 'commit it from your terminal' || fail "P12 gives the way out: $(cat "$tmp/out")"
(cd "$w" && sh "$sync" >/dev/null 2>&1); run bring || fail "P12 the way out does not work: $(cat "$tmp/out")"
grep -qx here "$layer/preferences.md" && grep -q 'rule 1 cloud' "$layer/preferences.md" || fail "P12 both are here"

finish prefs-push

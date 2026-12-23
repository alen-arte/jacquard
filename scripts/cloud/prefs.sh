# Jacquard cloud sync, sourced by personal-sync.sh and by prefs-push.sh: the preferences every project loads (the
# layer's preferences.md) in a cloud session. A change made there goes up only through prefs-push.sh, on the user's
# yes; until then it lives in the file here, and a join of the layer goes around it. Runs at the layer's top. Needs
# common-core.sh, rule.sh (prefs_file, prefs_bad), show.sh (show_diff) and the caller's up_ref, up, tmpd, closing.

# prefs_problem: why the file, as it is here, cannot go up, or nothing. An accident here would reach every session.
prefs_problem() {
  if [ -L "$prefs_file" ]; then echo "it is a link"
  elif [ ! -f "$prefs_file" ]; then echo "it is missing"
  else prefs_bad < "$prefs_file"; fi
}
prefs_id() { git hash-object -- "$prefs_file"; }
prefs_at() { git rev-parse -q --verify "$1:$prefs_file" || echo none; }   # the version a commit holds

# prefs_whole: a file missing, blank or turned into a link is an accident with no text to lose, and no join could go
# around it: the last one here comes back, and it is said
prefs_whole() {
  if [ ! -L "$prefs_file" ] && grep -q '[^[:space:]]' "$prefs_file" 2>/dev/null; then return 0; fi
  if [ -L "$prefs_file" ]; then rm -f "$prefs_file"; fi
  if git checkout -q -- "$prefs_file" 2>/dev/null || git checkout -q HEAD -- "$prefs_file" 2>/dev/null; then
    echo "⚠ $prefs_file, which every project loads, was missing, blank or a link here: put back as it was. Say so in one line."
  fi
}

# prefs_show <what they are compared with>: every line that changes, never cut short, and how many
prefs_show() {
  whole=1; show_diff "$1" -- "$prefs_file"; whole=0
  git diff --numstat "$1" -- "$prefs_file" | awk '{ print "  In all: " $1 " line(s) added, " $2 " taken out" }'
}
# prefs_say: at the end of a cloud backup, a change here that main lacks: the lines, and the command that sends exactly
# this content; without the command while main's preferences changed too and were not joined here
prefs_say() {
  [ -n "$(git status --porcelain -- "$prefs_file")" ] || return 0
  _main="$(prefs_at "$up_ref")"
  [ "$_main" != "$(prefs_id 2>/dev/null)" ] || return 0
  _only="Until then the change is only on this machine."
  [ "$closing" = 0 ] || _only="Nobody is here to say yes: the change is only on this machine, so write these lines in the summary."
  _why="$(prefs_problem)"
  if [ -n "$_why" ]; then echo "⚠ $prefs_file, which every project loads, changed here and cannot go up: $_why. $_only"; [ "$closing" = 0 ] || prefs_show HEAD; return 0; fi
  echo "⚠ $prefs_file, which every project loads, changed here and did not go up. What would change:"
  prefs_show HEAD
  if [ "$_main" != none ] && [ "$_main" != "$(prefs_at HEAD)" ]; then
    echo "It changed on the layer's main too, so it cannot go up yet: personal-sync.sh --start joins both changes here, and shows the lines to send. $_only"; return 0
  fi
  if [ "$closing" = 1 ]; then echo "$_only"; return 0; fi   # its button would ask with nobody here
  echo "Show the user these lines as they are, then what they mean, and run ~/.claude/jacquard/scripts/prefs-push.sh $(prefs_id): its approval button is their yes. If they say no, edit the file back (the - lines in, the + lines out), or every backup offers it again. $_only"
}

# prefs_clash <commit>: 0 when a change here and that commit's touch the same lines: joining them leaves two versions
# in the file, which nobody would settle in an Away block's closing
prefs_clash() {
  [ -f "$prefs_file" ] && [ ! -L "$prefs_file" ] && ! git diff --quiet HEAD "$1" -- "$prefs_file" || return 1
  git cat-file blob "HEAD:$prefs_file" > "$tmpd/prefs-base" 2>/dev/null && git cat-file blob "$1:$prefs_file" > "$tmpd/prefs-now" 2>/dev/null || return 1
  ! git merge-file -p "$prefs_file" "$tmpd/prefs-base" "$tmpd/prefs-now" >/dev/null 2>&1
}

# A join and a change to the preferences not sent yet: git would refuse where both touch them, so the change is kept in
# .git while git joins. There: jacquard-preferences, the change on its way, with .base, the version it grew from; and
# once it is back in the file, .mine, .was and .made (this session's own text, its base, what the file became), so
# that a join taken back gives the file back byte for byte.
# prefs_aside [<commit>]: before git joins that commit here, or, without it, before it takes back a join half done
prefs_aside() {
  _keep="$(git rev-parse --git-path jacquard-preferences)"
  [ $# = 0 ] || prefs_done
  [ -f "$prefs_file" ] && [ ! -L "$prefs_file" ] || return 0
  if [ $# = 1 ]; then _at=HEAD; ! git diff --quiet HEAD "$1" -- "$prefs_file" || return 0
  else _at=""; ! git diff --quiet --cached HEAD -- "$prefs_file" || return 0; fi
  _old="$(prefs_at "$_at")"; [ "$_old" != none ] || return 0
  _new="$(prefs_id)"; [ "$_new" != "$_old" ] || return 0
  if [ $# = 0 ] && [ -f "$_keep.mine" ] && [ -f "$_keep.was" ] && [ "$_new" = "$(cat "$_keep.made" 2>/dev/null)" ]; then
    mv "$_keep.was" "$_keep.base"; rm -f "$_keep.made"; mv "$_keep.mine" "$_keep"   # nobody touched it since: the text from before the join
  else printf '%s\n' "$_old" > "$_keep.base"; cp "$prefs_file" "$_keep.new"; mv "$_keep.new" "$_keep"; fi
  if [ $# = 1 ]; then git checkout -q HEAD -- "$prefs_file"; else git checkout -q -- "$prefs_file"; fi
}
# prefs_back: the change kept by prefs_aside, over the preferences as they are now; the same lines changed on both sides
# stay in the file as two versions. Also the first thing a run does: one that was cut may have left it kept.
prefs_back() {
  _keep="$(git rev-parse --git-path jacquard-preferences)"
  [ -f "$_keep" ] || return 0
  if [ -f "$prefs_file" ] && [ ! -L "$prefs_file" ] && [ "$(prefs_id)" = "$(cat "$_keep.made" 2>/dev/null)" ]; then :   # cut right after it was back
  elif [ -f "$prefs_file" ] && [ ! -L "$prefs_file" ] && git cat-file blob "$(cat "$_keep.base")" > "$tmpd/prefs-base" 2>/dev/null; then
    cp "$_keep" "$tmpd/prefs-mine"; cp "$prefs_file" "$tmpd/prefs-now"; _conflicts=0
    git merge-file -q -L "this session" -L before -L "the layer's main" "$tmpd/prefs-mine" "$tmpd/prefs-base" "$tmpd/prefs-now" 2>/dev/null || _conflicts=$?
    [ "$_conflicts" -lt 128 ] || cp "$_keep" "$tmpd/prefs-mine"   # not text: this session's, and prefs_say shows the difference
    git hash-object --path="$prefs_file" "$tmpd/prefs-mine" > "$_keep.made"; cat "$tmpd/prefs-mine" > "$prefs_file"
  else rm -f "$prefs_file"; cp "$_keep" "$prefs_file"; prefs_id > "$_keep.made"; fi
  mv "$_keep" "$_keep.mine"; mv "$_keep.base" "$_keep.was" 2>/dev/null || true
}
# prefs_done: the join is final, or a new one begins: nothing to give back
prefs_done() { _keep="$(git rev-parse --git-path jacquard-preferences)"; rm -f "$_keep.mine" "$_keep.was" "$_keep.made"; }

# prefs_apart: preferences committed by hand in the layer here would go up without the yes, or hold back this session's
# documents: one commit takes them out of the branch, and the file here stays as it is, so they are offered as any
# other change. Runs with up read.
prefs_apart() {
  _here="$(prefs_at HEAD)"; _was=none
  [ "$_here" != "$(prefs_at "$up")" ] || return 0
  for _mb in $(git merge-base --all HEAD "$up"); do
    _was="$(prefs_at "$_mb")"; [ "$_here" != "$_was" ] || return 0
  done
  [ "$_was" != none ] || return 0
  _new="$(export GIT_INDEX_FILE="$tmpd/index"; git read-tree HEAD && git update-index --add --cacheinfo "100644,$_was,$prefs_file" &&
    git commit-tree -p HEAD -m "preferences: out of this branch, they go up on the user's yes" "$(git write-tree)")" || return 0
  git update-ref HEAD "$_new" && git update-index --add --cacheinfo "100644,$_was,$prefs_file"
}

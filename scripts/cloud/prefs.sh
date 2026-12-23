# Jacquard cloud sync, sourced by personal-sync.sh and by prefs-push.sh: the preferences every project loads (the
# layer's preferences.md) in a cloud session. A change made there goes up only through prefs-push.sh, on the user's
# yes; until then it lives in the file here, and a join of the layer goes around it. Runs at the layer's top. Needs
# common-core.sh, wait.sh (show_diff) and the caller's up_ref, tmpd, closing.
prefs_file=preferences.md

# prefs_problem: why the file, as it is here, cannot go up, or nothing. An accident here would reach every session.
prefs_problem() {
  if [ -L "$prefs_file" ]; then echo "it is a link"
  elif ! grep -q '[^[:space:]]' "$prefs_file" 2>/dev/null; then echo "it is missing or empty"
  elif grep -qE '^(<<<<<<<|>>>>>>>) ' "$prefs_file"; then echo "it still holds two versions, between <<<<<<< and >>>>>>>: write what should stay"; fi
}

# prefs_say: at the end of a cloud backup, a change here that main lacks: the lines, and the command that sends exactly
# this content
prefs_say() {
  [ -n "$(git status --porcelain -- "$prefs_file")" ] || return 0
  _from="$up_ref"; git rev-parse -q --verify "$_from" >/dev/null || _from=HEAD
  ! git diff --quiet "$_from" -- "$prefs_file" || return 0
  _only="Until then the change is only on this machine."
  [ "$closing" = 0 ] || _only="Nobody is here to say yes: the change is only on this machine, so write these lines in the summary."
  _why="$(prefs_problem)"
  if [ -n "$_why" ]; then echo "⚠ $prefs_file, which every project loads, changed here and cannot go up: $_why. $_only"; return 0; fi
  echo "⚠ $prefs_file, which every project loads, changed here and did not go up. What would change:"
  show_diff "$_from" -- "$prefs_file"
  echo "Show the user these lines. Only on their yes: ~/.claude/jacquard/scripts/prefs-push.sh $(git hash-object -- "$prefs_file") (it asks them). $_only"
}

# prefs_aside [<commit>]: before git joins that commit here (or, without it, before it takes back a join half done): a
# change to the preferences not sent yet would make git refuse, so when both touch them it is kept inside .git, with
# the version it grew from, and prefs_back puts it back over what came
prefs_aside() {
  _keep="$(git rev-parse --git-path jacquard-preferences)"
  [ -f "$prefs_file" ] && [ ! -L "$prefs_file" ] || return 0
  if [ $# = 1 ]; then _at="HEAD:"; ! git diff --quiet HEAD "$1" -- "$prefs_file" || return 0
  else _at=":"; ! git diff --quiet --cached HEAD -- "$prefs_file" || return 0; fi
  _old="$(git rev-parse -q --verify "$_at$prefs_file")" || return 0
  [ "$(git hash-object -- "$prefs_file")" != "$_old" ] || return 0
  printf '%s\n' "$_old" > "$_keep.base"; cp "$prefs_file" "$_keep.new"; mv "$_keep.new" "$_keep"
  if [ $# = 1 ]; then git checkout -q HEAD -- "$prefs_file"; else git checkout -q -- "$prefs_file"; fi
}
# prefs_back: the change kept by prefs_aside, over the preferences as they are now; the same lines changed on both sides
# stay in the file as two versions. Also the first thing a run does: one that was cut may have left it kept.
prefs_back() {
  _keep="$(git rev-parse --git-path jacquard-preferences)"
  [ -f "$_keep" ] || return 0
  if [ -f "$prefs_file" ] && [ ! -L "$prefs_file" ] && git cat-file blob "$(cat "$_keep.base")" > "$tmpd/prefs-base" 2>/dev/null; then
    cp "$_keep" "$tmpd/prefs-mine"; cp "$prefs_file" "$tmpd/prefs-now"; _st=0
    git merge-file -q -L "this session" -L before -L "the layer's main" "$tmpd/prefs-mine" "$tmpd/prefs-base" "$tmpd/prefs-now" 2>/dev/null || _st=$?
    [ "$_st" -lt 128 ] || cp "$_keep" "$tmpd/prefs-mine"   # not text: this session's, and prefs_say shows the difference
    cat "$tmpd/prefs-mine" > "$prefs_file"
  else rm -f "$prefs_file"; cp "$_keep" "$prefs_file"; fi
  rm -f "$_keep" "$_keep.base"
}

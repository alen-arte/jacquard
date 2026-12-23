# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: --start, at the start of a session, after a pause
# and when its machine was made again. Brings the layer's main here, then what other sessions left on claude/ branches
# of the layer for this project. It never deletes a branch. Needs save.sh, had.sh, wait.sh and what they need.

# left_branches: joins each claude/ branch of the layer that touches this project, the oldest first; one main already has
# under other commit ids is skipped. One whose files main changed since, or that main has in part, waits for the user
# (exit 3): its text may be older than what is there.
left_branches() {
  git fetch -q --prune "$remote" "+refs/heads/claude/*:refs/remotes/$remote/claude/*" 2>/dev/null ||
    { echo "⚠ could not read the layer's claude/ branches: what other sessions left there was not looked at"; return 0; }
  git for-each-ref --sort=committerdate --format='%(objectname) %(refname)' "refs/remotes/$remote/claude/" > "$tmpd/branches"
  while read -r _tip _ref <&3; do
    _b="${_ref#refs/remotes/"$remote"/}"
    branch_ok "$_b" || continue
    ! git merge-base --is-ancestor "$_tip" HEAD || continue
    complete_history || { echo "⚠ the layer's whole history could not be read: branches other sessions left were not joined"; return 0; }
    _base="$(git merge-base HEAD "$_tip")" || { echo "⚠ the layer's $_b shares no history with its main: left alone"; continue; }
    _fs="$(git -c core.quotePath=false diff --name-only --no-renames "$_base" "$_tip" -- "projects/$name")"
    # with a crossed history one base can hide what the branch did: what its commits touched, then
    [ -n "$_fs" ] || ! crossed HEAD "$_tip" || _fs="$(git -c core.quotePath=false log -m --format= --name-only --no-renames "HEAD..$_tip" -- "projects/$name" | sort -u | sed '/^$/d')"
    [ -n "$_fs" ] || continue
    _had="$(copied "$_base" HEAD "$_tip")"; [ "$_had" != all ] || continue
    if [ "$_had" = seen ]; then
      echo "The layer's $_b, left by another session on $(git log -1 --format=%cs "$_tip"): $the_main already had its files as they are there and changed them since. Not joined; say it to the user in one line, in case something they decided is missing. Every start says so until they delete that branch on GitHub"; continue
    fi
    printf "The layer's %s, left by another session on %s, with:\n%s\n" "$_b" "$(git log -1 --format=%cs "$_tip")" "$(printf '%s\n' "$_fs" | plain | capped)"
    # changed on both sides, and not the same way
    both_files "$_base" HEAD "$_tip" > "$tmpd/over"; git -c core.quotePath=false diff --name-only --no-renames HEAD "$_tip" | sort > "$tmpd/differ"
    _over="$(comm -12 "$tmpd/over" "$tmpd/differ")"
    _bad="$(own_plain HEAD "$_tip")" ||
      { echo "⚠ $_b holds more than $name's plain documents ($(printf '%s\n' "$_bad" | capped_line)). Not joined"; continue; }
    _st=0; join "$_tip" "$_b" || _st=$?
    case "$_st" in
      1) echo "⚠ $why. Not joined"; continue ;;
      2) both_sides "$_b"; return 0 ;;
    esac
    # new files alone, none of which main had, cannot undo anything
    if [ "$_had" = some ] || { [ -n "$_over" ] && [ -n "$(git diff --cached -M --diff-filter=a --name-only HEAD)" ]; }; then
      git diff --cached --quiet HEAD || { hold "Files $_b changes also changed on $the_main since, or were there before"; return 0; }
    fi
    keep_join
    echo "✓ $_b joined"
  done 3< "$tmpd/branches"
}

# begin: personal-sync.sh --start
begin() {
  main_now || { echo "⚠ could not reach the layer's remote: going on with the documents as they are here"; return 0; }
  # a history cut short hides that main already holds this branch
  case "$(layer_position HEAD "$up")" in apart|unrelated) complete_history || true ;; esac
  _h="$(git rev-parse HEAD)"
  case "$(layer_position HEAD "$up")" in
    behind)
      come_forward || return 0
      say_changed "$_h" HEAD ;;
    same) ;;
    *) send; [ "$sent" = 1 ] || return 0 ;;
  esac
  left_branches
  send
  [ "$sent" = 0 ] || echo "✓ up to date with the layer's main"
}

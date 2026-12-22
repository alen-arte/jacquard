# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: --start, at the start of a session, after a pause
# and when its machine was made again. Brings the layer's main here, then what other sessions left on claude/ branches
# of the layer for this project. It never deletes a branch. Needs save.sh, meet.sh and what they need.

# absorbed <base> <branch commit>: this session's history already had the branch's work, under other commit ids (a
# computer copies commits when it puts its own on top): every commit by its change, or every file as the branch leaves
# it. Joining it again would bring back text deleted since.
absorbed() {
  [ -n "$(git rev-list -n 1 --merges "HEAD..$2")" ] || git cherry HEAD "$2" | grep -q '^+' || return 0
  git -c core.quotePath=false diff --raw --no-renames --no-abbrev "$1" "$2" > "$tmpd/leaves"
  while IFS="$tab" read -r _m _f; do
    _f="$(unquoted "$_f")" || return 1
    git log -m --format= --raw --no-renames --no-abbrev "$1..HEAD" -- ":(literal)$_f" |
      awk -v b="$(printf '%s' "$_m" | cut -d' ' -f4)" '$4 == b { f = 1 } END { exit !f }' || return 1
  done < "$tmpd/leaves"
}

# show_join <files, one per line>: what the join changes in them, for the user to see before it goes up
show_join() {
  echo "What it changes in files that changed on the layer's main since:"
  printf '%s\n' "$1" | while IFS= read -r _f; do
    _f="$(unquoted "$_f")" || continue
    git -c core.quotePath=false diff --cached --no-ext-diff --no-textconv --no-color -U0 HEAD -- ":(literal)$_f" | sed '1,/^+++ /d' | plain | awk -v f="$_f" '
      NR == 1 { print "  " f }
      { n++; if (n <= 60) print "    " $0 } END { if (n > 60) print "    … and " n - 60 " more lines: read the file" }'
  done
}

# left_branches: joins each claude/ branch of the layer that touches this project, the oldest first. One whose files
# main changed since waits for the user (exit 3): its text may be older than what is there.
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
    [ -n "$_fs" ] || continue
    ! absorbed "$_base" "$_tip" || continue
    printf "The layer's %s, left by another session on %s, with:\n%s\n" "$_b" "$(git log -1 --format=%cs "$_tip")" "$(printf '%s\n' "$_fs" | plain | capped)"
    _over="$(both_files "$_base" HEAD "$_tip")"
    _st=0; join "$_tip" "$_b" || _st=$?
    case "$_st" in
      1) echo "⚠ $why. Not joined"; continue ;;
      2) both_sides "$_b"; exit 3 ;;
    esac
    if [ -n "$_over" ] && ! git diff --cached --quiet HEAD; then
      show_join "$_over"
      echo "Nothing went up yet. Show it to the user. On their yes, run personal-sync.sh --start again: it finishes the join and goes on. What should not come back: take it out of the file first."
      exit 3
    fi
    keep_join
    echo "✓ $_b joined"
  done 3< "$tmpd/branches"
}

# begin: personal-sync.sh --start
begin() {
  main_now || { echo "⚠ could not reach the layer's remote: going on with the documents as they are here"; return 0; }
  _h="$(git rev-parse HEAD)"
  case "$(layer_position HEAD "$up")" in
    behind)
      _w="$(in_place "$up")"
      if [ -n "$_w" ]; then echo "⚠ $the_main brings files that are already here and git does not follow ($_w): move or rename them, then run this again. Nothing changed here"; return 0; fi
      layer_git merge -q --ff-only "$up" >/dev/null 2>&1 ||
        { _w="$(layer_cross HEAD "$up" | capped_line)"; echo "⚠ $the_main could not come in${_w:+: changes here that are not backed up are in files it changes too ($_w)}. Nothing changed here"; return 0; }
      say_changed "$_h" HEAD ;;
    same) ;;
    *) send; [ "$sent" = 1 ] || return 0 ;;
  esac
  left_branches
  send
  [ "$sent" = 0 ] || echo "✓ up to date with the layer's main"
}

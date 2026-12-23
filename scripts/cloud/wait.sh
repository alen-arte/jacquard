# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: a join that waits for the user, because the same
# lines changed on both sides or because it could bring back or undo text. It stays half done in git, which remembers
# both sides: its message says it is this script's (merge_mark) and, once the user could see it, that it waits
# (yes_mark). Only personal-sync.sh --settled finishes it, on the user's yes; any other run shows it again. Needs
# meet.sh and what it needs, and personal-sync.sh's here, closing and settled.
yes_mark="# shown, waiting for the user's yes"
stopped() { printf '%s\n' "$yes_mark" >> "$(git rev-parse --git-path MERGE_MSG)"; exit 3; }
after_yes="Show the user the result. Only on their yes: personal-sync.sh --settled, which finishes the join and goes on. Until then nothing else is backed up."

# side: what the join is compared with: the layer's main when it is what came in, else this session (a branch came in)
side() { case "$(merge_title)" in *"$the_main") echo MERGE_HEAD ;; *) echo HEAD ;; esac; }

# show_join: what the join, as the files are now, changes in this project's documents on the layer's main
show_join() { echo "What it changes on the layer's main:"; show_diff "$(side)" -- "projects/$name"; }
# show_diff <what git diff compares>: the lines that change, file by file, for the user; of a new file, its first
# lines; with whole=1 (the preferences), every line
show_diff() {
  git -c core.quotePath=false diff --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ -M -U0 "$@" | plain | awk -v whole="${whole:-0}" '
    function more() { if (n > m && !whole) print "    … and " n - m " more lines: read the file" }
    /^diff --git / { more(); head = 1; n = 0; m = 60; next }
    head && /^new file / { m = 10; next }
    head && /^--- / { from = substr($0, 5); next }
    head && /^\+\+\+ / { to = substr($0, 5); print "  " (to == "/dev/null" ? substr(from, 3) " (deleted)" : substr(to, 3) (from == "/dev/null" ? " (new)" : "")); next }
    /^@@ / { head = 0 }
    head { next }
    { n++; if (whole || n <= m) print "    " $0 }
    END { more() }'
}
# hold <why>: a clean join that waits: this session's commits go up on a branch when main was what came in, then it is
# shown. In an Away block's closing nobody is there to say yes: all goes back, and returns 0.
hold() {
  _safe=""
  if [ "$(side)" = MERGE_HEAD ]; then
    if set_aside; then _safe=" This session's own commits are safe on the layer's $lb."; else _safe=" ⚠ This session's commits could not go up: they are only on this machine."; fi
  fi
  if [ "$closing" = 1 ]; then undo_join; echo "⚠ $1, and nobody is here to look.$_safe The files here are as they were; the next session joins them (personal-sync.sh --start)."; return 0; fi
  echo "$1.$_safe Nothing went to the layer's main yet."
  say_changed HEAD; show_join
  echo "$after_yes What should not come back: take it out of the file first."
  stopped
}

# both_sides <what>: after join returned 2. Each file is left with its two versions: inside it, between git's marks, or,
# where marks cannot be (an image, a file deleted on one side), the other one beside it as <name>.from-main; then this
# session's commits go up on a branch. A run cut half way does it again. In an Away block's closing nobody is there
# to choose: all goes back, and returns 0.
both_sides() {
  if [ "$closing" = 1 ]; then
    undo_join
    if set_aside; then _safe="This session's own commits are safe on the layer's $lb."; else _safe="⚠ This session's commits could not go up: they are only on this machine."; fi
    echo "⚠ $1 changed the same lines as this session, and nobody is here to choose. $_safe The files here are as they were; the next session joins them (personal-sync.sh --start)."
    return 0
  fi
  git -c core.quotePath=false ls-files -u | awk -F '\t' '
    { split($1, m, " "); if (!($2 in s)) o[++n] = $2; s[$2] = s[$2] m[3] }
    END { for (i = 1; i <= n; i++) print s[o[i]] "\t" o[i] }' > "$tmpd/both"
  while IFS="$tab" read -r _s _f; do
    _f="$(unquoted "$_f")" || continue
    case "$_s" in
      *2*3)
        if grep -q '^<<<<<<< ' "$_f" 2>/dev/null; then echo "$_f: both inside, between <<<<<<< and >>>>>>> (this session's first)"
        else
          git cat-file blob ":3:$_f" > "$_f.from-main"; git cat-file blob ":2:$_f" > "$_f"
          echo "$_f: this session's; the other one is $_f.from-main"
        fi ;;
      *3)
        mkdir -p "$(dirname "$_f")"; git cat-file blob ":3:$_f" > "$_f.from-main"; rm -f "$_f"
        echo "$_f: deleted here; the other side changed it: $_f.from-main" ;;
      *2)
        echo "The other side deleted or moved this file; this session changed it." > "$_f.from-main"
        [ -e "$_f" ] || git cat-file blob ":2:$_f" > "$_f"
        echo "$_f: changed here; the other side deleted or moved it ($_f.from-main only says so)" ;;
    esac
  done < "$tmpd/both" > "$tmpd/said"
  if set_aside; then _safe="This session's own commits are safe on the layer's $lb."
  else _safe="⚠ This session's commits could not go up: they are only on this machine."; fi
  printf '%s changed the same lines as this session. %s These have two versions now:\n%s\n' "$1" "$_safe" "$(plain < "$tmpd/said" | capped 30)"
  say_changed HEAD
  echo "Write in each file what should stay, then delete its .from-main (and the file, if it should go). $after_yes"
  stopped
}

# waiting: 0 when what is half done in the layer is a join this script left
waiting() {
  git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || return 1
  case "$(merge_title)" in "$merge_mark "*) ;; *) return 1 ;; esac
}
# settle <pathspec…>: before anything else in a run. No join waiting: goes on. One a cut run never got to show: done
# again. One that was shown: finished only with --settled, and only when no file still holds two versions; exit 3 else
settle() {
  : > "$tmpd/joined"
  if ! waiting; then
    _left="$(two_versions | sort -u | plain | capped 30)"
    [ -z "$_left" ] || { printf 'Nothing done: these were left from a join, delete them once their file is right, then run this again:\n%s\n' "$_left"; exit 3; }
    [ "$settled" = 0 ] || echo "No join is waiting."
    return 0
  fi
  _title="$(merge_title)"
  if ! grep -qxF "$yes_mark" "$(git rev-parse --git-path MERGE_MSG)"; then
    if [ -n "$(git ls-files -u)" ]; then
      branch="$(git symbolic-ref -q --short HEAD || true)"; remote="$(git config --get "branch.$branch.remote" || echo origin)"
      both_sides "${_title#"$merge_mark "}"
    else undo_join || die "a join was cut half way and files changed since: show the user. Nothing done"; fi
    settle "$@"; return 0   # nothing waits now (exit 3 above otherwise); a .from-main a cut run left is named
  fi
  { git -c core.quotePath=false diff --name-only --no-renames HEAD; git -c core.quotePath=false ls-files -u | cut -f2; } | sort -u > "$tmpd/joined"
  [ "$closing" = 0 ] || { echo "⚠ a join is waiting for the user's yes: nothing was backed up, and this session's changes are only on this machine"; exit 3; }
  _left="$(two_versions | sort -u | plain | capped 30)"
  if [ -n "$_left" ]; then
    printf 'Nothing done: a join is waiting (%s), and these files still hold two versions:\n%s\n' "$(printf '%s\n' "${_title#"$merge_mark "}" | plain)" "$_left"
    echo "Write in each what should stay and delete each .from-main. $after_yes"; exit 3
  fi
  if [ "$settled" = 0 ]; then
    printf "Nothing done: a join is waiting for the user's yes (%s).\n" "$(printf '%s\n' "${_title#"$merge_mark "}" | plain)"
    show_join; echo "$after_yes"; exit 3
  fi
  finish_waiting "$@"
}
# two_versions: this project's files still waiting for a choice: a .from-main left beside, or git's marks inside a file
# the join that waits touches ($tmpd/joined)
two_versions() {
  find "projects/$name" -name '*.from-main'
  while IFS= read -r _f; do
    _f="$(unquoted "$_f")" || continue
    [ ! -f "$_f" ] || ! grep -qE '^(<<<<<<<|>>>>>>>) ' "$_f" || printf '%s\n' "$_f"
  done < "$tmpd/joined"
}
# finish_waiting <pathspec…>: ends the join that waits, once nothing in it is left to choose
finish_waiting() {
  git -c core.quotePath=false ls-files -o --exclude-standard -- "$@" | say_first
  git add -A -- "$@"
  _r="projects/$name/docs/roadmap.md"
  if grep -qxF "$_r" "$tmpd/joined" && [ -f "$_r" ] && sh "$here/roadmap-index.sh" --write "$_r" >/dev/null 2>&1; then git add -- "$_r"; fi
  [ -z "$(git ls-files -u)" ] || die "a join is waiting, with files to settle outside $name's folder ($(git -c core.quotePath=false ls-files -u | cut -f2 | sort -u | plain | capped_line)): show the user. Nothing done"
  # what the user settled must be this project's plain documents too, against the side other sessions already have
  confined "$(side)" "$(git write-tree)" "$name" || die "the join waiting here would send more than $name's plain documents (above): put those files right, then run this again. Nothing done"
  keep_join
  echo "✓ the join that was waiting is finished"
}

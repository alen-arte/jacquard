# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: a join that waits for the user, because the same
# lines changed on both sides or because it could bring back or undo text. It stays half done in git, which remembers
# both sides: its message says it is this script's (merge_mark) and, once the user could see it, that it waits
# (yes_mark). Only personal-sync.sh --settled finishes it, on the user's yes; any other run shows it again. Needs
# meet.sh and what it needs, show.sh, and personal-sync.sh's here, closing and settled.
yes_mark="# shown, waiting for the user's yes"
stopped() { git rev-parse MERGE_HEAD > "$(wait_mark)"; printf '%s\n' "$yes_mark" >> "$(git rev-parse --git-path MERGE_MSG)"; exit 3; }
after_yes="Show the user the result. Only on their yes: personal-sync.sh --settled, which finishes the join and goes on. Until then nothing else is backed up."

# side: what the join is compared with: the layer's main when it is what came in, else this session (a branch came in)
side() { case "$(merge_title)" in *"$the_main") echo MERGE_HEAD ;; *) echo HEAD ;; esac; }

# show_join: what the join, as the files are now, changes in this project's documents on the layer's main, with the new
# files that would go up with the yes
show_join() {
  echo "What it changes on the layer's main:"; show_diff "$(side)" -- "projects/$name"; show_new
}
show_new() { git -c core.quotePath=false ls-files -o --exclude-standard -- "projects/$name" | grep -v '\.from-main$' | plain | sed 's/^/  /; s/$/ (new, written while it waited)/' | capped 30; }
# safe_on: this session's own commits to a claude/ branch, and where they are, in safe
safe_on() {
  if set_aside; then safe="This session's own commits are safe on the layer's $lb."
  else safe="⚠ This session's commits could not go up: they are only on this machine."; fi
}
# own_text <file>: 0 when a file of a conflict holds neither git's marks nor the text of one side: somebody settled it
own_text() {
  [ -f "$1" ] && ! marked < "$1" || return 1
  _id="$(git hash-object -- "$1")"
  [ "$_id" != "$(git rev-parse -q --verify ":2:$1")" ] && [ "$_id" != "$(git rev-parse -q --verify ":3:$1")" ]
}
# settled_here: 0 when a conflict whose run was cut before it was shown has files settled since, added to git (it then
# knows fewer conflicts than its message lists) or not: taking the join back would lose that text
settled_here() {
  git -c core.quotePath=false ls-files -u | cut -f2 | sort -u > "$tmpd/unmerged"
  _n="$(sed '1d; /^[^A-Za-z]*Conflicts:$/,$!d' "$(git rev-parse --git-path MERGE_MSG)" | grep -c "$tab" || true)"
  [ "$_n" -le "$(grep -c . "$tmpd/unmerged" || true)" ] || return 0
  while IFS= read -r _f; do _f="$(unquoted "$_f")" || continue; ! own_text "$_f" || return 0; done < "$tmpd/unmerged"
  return 1
}
# back_or_stay: in an Away block's closing, the join taken back; when that would lose text, it stays as it is and the run stops
back_or_stay() { { ! settled_here && undo_join; } || { echo "⚠ a join is half done, and files changed since: nothing was touched or backed up, and this session's changes are only on this machine"; exit 3; }; }
# hold <why>: a clean join that waits: this session's commits go up on a branch when main was what came in, then it is
# shown. In an Away block's closing nobody is there to say yes: all goes back, and returns 0.
hold() {
  safe=""; [ "$(side)" != MERGE_HEAD ] || safe_on
  if [ "$closing" = 1 ]; then back_or_stay; echo "⚠ $1, and nobody is here to look.${safe:+ $safe} The files here are as they were; the next session joins them (personal-sync.sh --start)."; return 0; fi
  echo "$1.${safe:+ $safe} Nothing went to the layer's main yet."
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
    back_or_stay; safe_on
    echo "⚠ $1 changed the same lines as this session, and nobody is here to choose. $safe The files here are as they were; the next session joins them (personal-sync.sh --start)."
    return 0
  fi
  git -c core.quotePath=false ls-files -u | awk -F '\t' '
    { split($1, m, " "); if (!($2 in s)) o[++n] = $2; s[$2] = s[$2] m[3] }
    END { for (i = 1; i <= n; i++) print s[o[i]] "\t" o[i] }' > "$tmpd/both"
  while IFS="$tab" read -r _s _f; do
    _f="$(unquoted "$_f")" || continue
    case "$_s" in *3)   # a run cut half way, and the file settled since: that text stays
      ! own_text "$_f" || { git cat-file blob ":3:$_f" > "$_f.from-main"; echo "$_f: as it was settled here; the other side's is $_f.from-main"; continue; } ;;
    esac
    case "$_s" in
      *2*3)
        if [ -f "$_f" ] && marked < "$_f"; then echo "$_f: both inside, between <<<<<<< and >>>>>>> (this session's first)"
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
  safe_on
  printf '%s changed the same lines as this session. %s These have two versions now:\n%s\n' "$1" "$safe" "$(plain < "$tmpd/said" | capped 30)"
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
    by_hand; return 0
  fi
  _title="$(merge_title)"
  if ! grep -qxF "$yes_mark" "$(git rev-parse --git-path MERGE_MSG)"; then
    if [ -n "$(git ls-files -u)" ]; then
      layer_head any; branch="$lbranch"; remote="$lrem"
      both_sides "${_title#"$merge_mark "}"
    elif settled_here || ! undo_join; then
      layer_head any; branch="$lbranch"; remote="$lrem"
      hold "A join was cut half way (${_title#"$merge_mark "}) and files changed since, so it cannot be done again"
    fi
    settle "$@"; return 0   # nothing waits now (exit 3 above otherwise); a .from-main a cut run left is named
  fi
  { git -c core.quotePath=false diff --name-only --no-renames HEAD; git -c core.quotePath=false ls-files -u | cut -f2; } | sort -u > "$tmpd/joined"
  [ "$closing" = 0 ] || { echo "⚠ a join is waiting for the user's yes: nothing was backed up, and this session's changes are only on this machine"; exit 3; }
  _left="$(two_versions | sort -u | plain | capped 30)"
  if [ -n "$_left" ]; then
    printf 'Nothing done: a join is waiting (%s), and these files still hold two versions:\n%s\n' "$(printf '%s\n' "${_title#"$merge_mark "}" | plain)" "$_left"
    echo "Write in each what should stay (marks that are only an example: indent them) and delete each .from-main. $after_yes"; exit 3
  fi
  if [ "$settled" = 0 ]; then
    printf "Nothing done: a join is waiting for the user's yes (%s).\n" "$(printf '%s\n' "${_title#"$merge_mark "}" | plain)"
    show_join; echo "$after_yes"; exit 3
  fi
  finish_waiting "$@"
}
# by_hand: a join that waited for the user's yes and was then finished by hand (git commit in the layer) has not had it:
# shown, exit 3, until --settled, which counts only once no file of it holds two versions: a yes is to a text the user
# can read. One taken back by hand waits no more
by_hand() {
  _asked="$(cat "$(wait_mark)" 2>/dev/null || true)"
  if [ -z "$_asked" ]; then [ "$settled" = 0 ] || echo "No join is waiting."; return 0; fi
  if ! git merge-base --is-ancestor "$_asked" HEAD 2>/dev/null; then rm -f "$(wait_mark)"; return 0; fi
  [ "$closing" = 0 ] || { echo "⚠ a join is waiting for the user's yes: nothing was backed up, and this session's changes are only on this machine"; exit 3; }
  layer_head any
  merge_files "refs/remotes/$lrem/main" HEAD > "$tmpd/joined"
  _left="$(two_versions | sort -u | plain | capped 30)"
  if [ -n "$_left" ]; then
    printf 'Nothing done: a join that waited was finished by hand (git commit), and these files still hold two versions, between <<<<<<< and >>>>>>>:\n%s\n' "$_left"
    echo "Write in each what should stay (marks that are only an example: indent them). $after_yes"; exit 3
  fi
  if [ "$settled" = 1 ]; then rm -f "$(wait_mark)"; return 0; fi
  echo "Nothing done: a join that waited for the user's yes was finished by hand (git commit), and has not had it. What it changes on the layer's main:"
  show_diff "refs/remotes/$lrem/main" -- "projects/$name"; show_new
  echo "$after_yes"; exit 3
}
# two_versions: this project's files still waiting for a choice: a .from-main left beside, or git's marks inside a file
# the join that waits touches ($tmpd/joined)
two_versions() {
  find "projects/$name" -name '*.from-main'
  while IFS= read -r _f; do
    _f="$(unquoted "$_f")" || continue
    [ ! -f "$_f" ] || ! marked < "$_f" || printf '%s\n' "$_f"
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

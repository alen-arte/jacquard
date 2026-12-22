# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: joining other sessions' work with this one's, in
# place, in the attached personal layer. A join gets its commit only once its result passed the check. One that waits
# for the user (the same lines on both sides, or an old branch over newer text) stays half done in git, which
# remembers both sides; the next run knows it by its message (merge_mark) and finishes it. Runs at the layer's top.
# Needs common-core.sh, common.sh, rule.sh, layer-git.sh, inbound.sh (in_the_way), ignored.sh (unquoted),
# layer-move.sh (layer_cross), and personal-sync.sh's here, name, branch, remote, up_ref, kept, tmpd and closing.
merge_mark="Joined in a cloud session:"
the_main="the layer's main"

# complete_history: the cloud attaches the layer with its history cut short, and a merge may then not find where two
# sides parted: brings the rest. Returns 1 when it cannot; nothing is joined then.
complete_history() {
  [ "$(git rev-parse --is-shallow-repository)" = true ] || return 0
  git fetch -q --unshallow "$remote" "+refs/heads/main:$up_ref" 2>/dev/null || return 1
  [ "$(git rev-parse --is-shallow-repository)" != true ]
}

# own_plain <up>: 0 when what this session adds to <up> is only this project's plain documents; else prints what is
# not (confined). With a crossed history one base would invent changes or hide them: there it reads the join's result.
own_plain() {
  _b="$(git merge-base "$1" HEAD)"; _r=HEAD
  if crossed "$1" HEAD; then
    _t="$(layer_git merge-tree --write-tree "$1" HEAD 2>/dev/null | sed -n 1p)"   # git 2.38 or newer; an older one reads the base
    [ "$(git cat-file -t "$_t" 2>/dev/null)" != tree ] || { _b="$1"; _r="$_t"; }
  fi
  confined "$_b" "$_r" "$name"
}

# say_changed <from> <to>: the files of this project, and the preferences, that what came in changed
say_changed() {
  _c="$(git -c core.quotePath=false diff --name-only --no-renames "$1" "$2" -- "projects/$name" preferences.md | plain | capped 60)"
  [ -z "$_c" ] || printf 'Changed by what came in (read each again before using or editing it):\n%s\n' "$_c"
}

# in_place <commit>: the files the commit has and HEAD does not that would land on something here git does not follow
# (git writes over an ignored one without a word)
in_place() {
  git -c core.quotePath=false diff --name-only --no-renames --diff-filter=A HEAD "$1" | while IFS= read -r _f; do
    _u="$(unquoted "$_f")" || continue
    [ -z "$(in_the_way "$_u")" ] || printf '%s\n' "$_u"
  done | plain | capped_line
}

# join <commit> <what>: merges it into the session's branch, without the commit. Returns 0: joined, waiting for
# keep_join; 1: not joined, everything as it was, the reason in why; 2: the same lines changed on both sides, half done
join() {
  _w="$(in_place "$1")"
  [ -z "$_w" ] || { why="$2 brings files that are already here and git does not follow ($_w): move or rename them here first"; return 1; }
  if layer_git merge -q --no-commit --no-ff -m "$merge_mark $2" "$1" >/dev/null 2>&1; then
    _bad="$(confined "$up" "$(git write-tree)" "$name")" && return 0
    git merge --abort
    why="joining $2 would send more than $name's plain documents ($(printf '%s\n' "$_bad" | capped_line))"; return 1
  fi
  ! git rev-parse -q --verify MERGE_HEAD >/dev/null || return 2
  _w="$(layer_cross HEAD "$1" | capped_line)"
  why="git could not join $2${_w:+: changes here that are not backed up are in files it changes too ($_w)}"; return 1
}
merge_title() { sed -n 1p "$(git rev-parse --git-path MERGE_MSG)" 2>/dev/null; }
# keep_join: the commit of a join, and what it changed here
keep_join() { _h="$(git rev-parse HEAD)"; layer_git commit -q -m "$(merge_title)"; say_changed "$_h" HEAD; }

# set_aside: this session's commits on a claude/ branch of the layer, so they outlive the session's machine: its own
# branch, or one named after the commit when it has none or GitHub's went another way (a machine made again). Sets
# lb; returns 1 when neither goes up.
set_aside() {
  _own="claude/layer-$name-$(git rev-parse --short=8 HEAD)"
  case "$branch" in claude/*) lb="$branch" ;; *) lb="$_own" ;; esac
  ! git push -q "$remote" "HEAD:refs/heads/$lb" 2>/dev/null || return 0
  [ "$lb" != "$_own" ] || return 1
  lb="$_own"; git push -q "$remote" "HEAD:refs/heads/$lb" 2>/dev/null
}
# aside <why>: the way out when the layer's main cannot take the work now
aside() {
  set_aside || die "$1, and it could not go to a branch of the layer either: nothing pushed$kept"
  echo "⚠ $1: backed up on the layer's $lb instead. The next cloud session joins it (personal-sync.sh --start); on the computer: cloud.sh bring --layer $lb"
}

# both_sides <what>: after join returned 2. This session's commits go up first; then each file is left with its two
# versions: inside it, between git's marks, or, where marks cannot be (an image, a file deleted on one side), the
# other one beside it as <name>.from-main. In an Away block's closing nobody is there to choose: all goes back.
both_sides() {
  if set_aside; then _safe="This session's own commits are safe on the layer's $lb."
  else _safe="⚠ This session's commits could not go up: they are only on this machine."; fi
  if [ "$closing" = 1 ]; then
    git merge --abort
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
          git cat-file blob ":2:$_f" > "$_f"; git cat-file blob ":3:$_f" > "$_f.from-main"
          echo "$_f: this session's; the other one is $_f.from-main"
        fi ;;
      *3)
        mkdir -p "$(dirname "$_f")"; git cat-file blob ":3:$_f" > "$_f.from-main"; rm -f "$_f"
        echo "$_f: deleted here; the other side changed it: $_f.from-main" ;;
      *2)
        [ -e "$_f" ] || git cat-file blob ":2:$_f" > "$_f"
        echo "The other side deleted or moved this file; this session changed it." > "$_f.from-main"
        echo "$_f: changed here; the other side deleted or moved it ($_f.from-main only says so)" ;;
    esac
  done < "$tmpd/both" > "$tmpd/said"
  printf '%s changed the same lines as this session. %s These have two versions now:\n%s\n' "$1" "$_safe" "$(plain < "$tmpd/said" | capped 30)"
  echo "Write in each file what should stay, then delete its .from-main (and the file, if it should go). Show the user the result; on their yes, run personal-sync.sh again: it finishes the join and backs it up."
}

# waiting: 0 when what is half done in the layer is a join this script left for the user
waiting() {
  git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || return 1
  case "$(merge_title)" in "$merge_mark "*) ;; *) return 1 ;; esac
}
# settle <pathspec…>: before anything else in a run. A join that waits is finished when nothing in it is left to choose;
# while a file still holds two versions, or in an Away block's closing (nobody is there to say yes), it stops, exit 3.
settle() {
  : > "$tmpd/joined"; _wait=0
  if waiting; then
    _wait=1
    { git -c core.quotePath=false diff --name-only --no-renames HEAD; git -c core.quotePath=false ls-files -u | cut -f2; } | sort -u > "$tmpd/joined"
    [ "$closing" = 0 ] || { echo "⚠ a join is waiting for the user's yes: nothing was backed up, and this session's changes are only on this machine"; exit 3; }
  fi
  _left="$(two_versions | sort -u | plain | capped 30)"
  if [ -n "$_left" ]; then
    printf 'Nothing done: these files still hold two versions:\n%s\n' "$_left"
    echo "Write in each what should stay, delete each .from-main, show the user the result, and on their yes run this again."; exit 3
  fi
  [ "$_wait" = 0 ] || finish_waiting "$@"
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
  git add -A -- "$@"
  _r="projects/$name/docs/roadmap.md"
  if grep -qxF "$_r" "$tmpd/joined" && [ -f "$_r" ] && sh "$here/roadmap-index.sh" --write "$_r" >/dev/null 2>&1; then git add -- "$_r"; fi
  [ -z "$(git ls-files -u)" ] || die "a join is waiting, with files to settle outside $name's folder ($(git -c core.quotePath=false ls-files -u | cut -f2 | sort -u | plain | capped_line)): show the user. Nothing done"
  # what the user settled must be this project's plain documents too, against the side other sessions already have
  case "$(merge_title)" in *"$the_main") _side=MERGE_HEAD ;; *) _side=HEAD ;; esac
  confined "$_side" "$(git write-tree)" "$name" || die "the join waiting here would send more than $name's plain documents (above): put those files right, then run this again. Nothing done"
  layer_git commit -q -m "$(merge_title)"
  echo "✓ the join that was waiting is finished"
}

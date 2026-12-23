# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: joining other sessions' work with this one's, in
# place, in the attached personal layer. A join gets its commit only once its result passed the check; one that has to
# wait for the user goes on in wait.sh. Runs at the layer's top. Needs common-core.sh, common.sh, rule.sh, layer-git.sh,
# inbound.sh (in_the_way), ignored.sh (unquoted), layer-move.sh (layer_cross), prefs.sh, and personal-sync.sh's name, branch, remote, up_ref, kept and tmpd.
merge_mark="Joined in a cloud session:"
the_main="the layer's main"

# complete_history: the cloud attaches the layer with its history cut short: a merge may then not find where two sides
# parted, and what a commit before the cut held cannot be checked. Brings the rest, and moves no branch (up stays as it
# was read). Returns 1 when it cannot; nothing is joined or sent to main then.
complete_history() {
  [ "$(git rev-parse --is-shallow-repository)" = true ] || return 0
  git fetch -q --unshallow --refmap= "$remote" refs/heads/main 2>/dev/null || return 1
  [ "$(git rev-parse --is-shallow-repository)" != true ]
}

# own_plain <from> <tip>: 0 when all tip adds to <from> is only this project's plain documents (confined); else prints
# what is not. Commit by commit: a key added and then deleted would still go up, readable in the history; of a merge,
# what is in neither of its sides, which somebody wrote in it. Then the whole of it: a merge by hand can undo another
# project's work by keeping one side. Only there do the preferences count, since prefs_apart takes them out with a
# later commit. With a crossed history, against any one of the points where they parted: from an older one, what other
# projects sent through main shows as this side's. A commit where the history is cut came from GitHub: not looked at,
# and with a cut history nothing goes to main (send).
own_plain() {
  _cut="$(git rev-parse --git-path shallow)"
  git rev-list --no-merges "$1..$2" > "$tmpd/adds" && git rev-list --merges "$1..$2" > "$tmpd/merges" || return 1
  while read -r _c; do ! grep -qxF "$_c" "$_cut" 2>/dev/null || continue; confined "$_c^" "$_c" "$name" ":(exclude)$prefs_file" || return 1; done < "$tmpd/adds"
  while read -r _c; do merge_own "$_c" | confined_raw "$name" || return 1; done < "$tmpd/merges"
  _whole=""
  [ -n "$(git merge-base "$1" "$2")" ] || [ ! -s "$_cut" ] || return 0
  for _mb in $(git merge-base --all "$1" "$2"); do ! _whole="$(confined "$_mb" "$2" "$name")" || return 0; done
  printf '%s\n' "${_whole:-  git could not compare them}"; return 1
}
# merge_own <merge>: what the merge's commit holds that differs from every one of its sides, as git diff --raw lists a
# change (only its mode and name are told), the preferences aside
merge_own() {
  git -c core.quotePath=false diff-tree -c -r --raw --no-renames --no-commit-id "$1" -- ":(exclude)$prefs_file" |
    awk -F '\t' '{ n = $1; gsub(/[^:]/, "", n); n = length(n); k = split($1, m, " "); name = substr($0, length($1) + 2); print ":0 " m[n + 1] " 0 0 X\t" name }'
}
# merge_files <from> <tip>: the files that merges only tip has wrote themselves, named as git lists them
merge_files() { for _c in $(git rev-list --merges "$1..$2"); do merge_own "$_c"; done | cut -f2- | sort -u; }
# merge_marks <from> <tip>: those that still hold two versions at tip
merge_marks() {
  merge_files "$1" "$2" | while IFS= read -r _f; do
    _f="$(unquoted "$_f")" || continue
    ! git cat-file blob "$2:$_f" 2>/dev/null | marked || printf '%s\n' "$_f"
  done
}
# plain_here <pathspec…>: 0 when what this run would commit is only plain documents, read in an index of its own: what
# is refused is never committed
plain_here() {
  _t="$(export GIT_INDEX_FILE="$tmpd/index"; git read-tree HEAD && git add -A -- "$@" && git write-tree)" || { echo "  git could not read the folder"; return 1; }
  confined HEAD "$_t" "$name"
}

# say_changed <from> [<to>]: the files of this project, and the preferences, that what came in changed (without to: by
# a join half done, as git holds it, so a change to the preferences made here is not taken for what came in)
say_changed() {
  if [ $# = 1 ]; then set -- --cached "$1"; fi
  _c="$(git -c core.quotePath=false diff --name-only --no-renames "$@" -- "projects/$name" preferences.md | sort -u | plain | capped 60)"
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
# keep_join; 1: not joined, everything as it was, the reason in why (stuck=1: it is in what was written, so no other
# session could join it either); 2: the same lines changed on both sides, half done
join() {
  stuck=0
  _w="$(in_place "$1")"
  [ -z "$_w" ] || { why="$2 brings files that are already here and git does not follow ($_w): move or rename them here first"; return 1; }
  if [ "$closing" = 1 ] && prefs_clash "$1"; then why="the same lines of $prefs_file changed here and in $2, and nobody is here to choose"; return 1; fi
  prefs_aside "$1"
  if layer_git merge -q --no-commit --no-ff -m "$merge_mark $2" "$1" >/dev/null 2>&1; then
    if _bad="$(confined "$up" "$(git write-tree)" "$name")"; then prefs_back; return 0; fi
    git merge --abort; prefs_back; stuck=1
    why="joining $2 would send more than $name's plain documents ($(printf '%s\n' "$_bad" | capped_line))"; return 1
  fi
  prefs_back
  ! git rev-parse -q --verify MERGE_HEAD >/dev/null || return 2
  _w="$(layer_cross HEAD "$1" | capped_line)"
  why="git could not join $2${_w:+: changes here that are not backed up are in files it changes too ($_w)}"; return 1
}
# undo_join: a join half done taken back, everything here as it was. Returns 1 when git cannot (a file edited since).
undo_join() { prefs_aside; _undo=0; git merge --abort 2>/dev/null || _undo=1; prefs_back; [ $_undo = 1 ] || rm -f "$(wait_mark)"; return $_undo; }
# wait_mark: the file inside .git that remembers which commit a join waiting for the user's yes brings in (wait.sh): git
# forgets it when somebody finishes the join by hand
wait_mark() { git rev-parse --git-path jacquard-waiting; }
merge_title() { sed -n 1p "$(git rev-parse --git-path MERGE_MSG)" 2>/dev/null; }
# keep_join: the commit of a join, and what it changed here
keep_join() { _h="$(git rev-parse HEAD)"; layer_git commit -q -m "$(merge_title)"; prefs_done; rm -f "$(wait_mark)"; say_changed "$_h" HEAD; }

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
  if [ "${stuck:-0}" = 1 ]; then
    echo "⚠ $1: nothing went to the layer's main. This session's work is safe on the layer's $lb, but no session can join it as it is. Tell the user: a new session, with these documents' text carried over by hand"; return 0
  fi
  echo "⚠ $1: backed up on the layer's $lb instead. Nothing for the user to do: the next cloud session joins it (personal-sync.sh --start), or a computer (cloud.sh bring --layer $lb)"
}

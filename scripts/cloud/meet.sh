# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: joining other sessions' work with this one's, in
# place, in the attached personal layer. A join gets its commit only once its result passed the check; one that has to
# wait for the user goes on in wait.sh. Runs at the layer's top. Needs common-core.sh, common.sh, rule.sh, layer-git.sh, inbound.sh (in_the_way), ignored.sh (unquoted),
# layer-move.sh (layer_cross), prefs.sh (prefs_aside, prefs_back), and personal-sync.sh's name, branch, remote, up_ref, kept and tmpd.
merge_mark="Joined in a cloud session:"
the_main="the layer's main"

# complete_history: the cloud attaches the layer with its history cut short, and a merge may then not find where two
# sides parted: brings the rest. Returns 1 when it cannot; nothing is joined then.
complete_history() {
  [ "$(git rev-parse --is-shallow-repository)" = true ] || return 0
  git fetch -q --unshallow "$remote" "+refs/heads/main:$up_ref" 2>/dev/null || return 1
  [ "$(git rev-parse --is-shallow-repository)" != true ]
}

# own_plain <from> <tip>: 0 when all tip adds to <from> is only this project's plain documents (confined); else prints
# what is not. Commit by commit: a key added and then deleted would still go up, readable in the history. Then the
# whole of it, since a join finished by hand can hold what no single commit shows; only there do the preferences
# count, since prefs_apart takes them out with a later commit. With a crossed history, against any one of the points
# where they parted: from an older one, what other projects sent through main shows as this side's.
own_plain() {
  git rev-list --no-merges "$1..$2" > "$tmpd/adds" || return 1
  while read -r _c; do confined "$_c^" "$_c" "$name" ":(exclude)$prefs_file" || return 1; done < "$tmpd/adds"
  _whole=""
  for _mb in $(git merge-base --all "$1" "$2"); do ! _whole="$(confined "$_mb" "$2" "$name")" || return 0; done
  printf '%s\n' "${_whole:-  git could not compare them}"; return 1
}
# plain_here <pathspec…>: 0 when what this run would commit is only plain documents, read in an index of its own: what
# is refused is never committed
plain_here() {
  _t="$(export GIT_INDEX_FILE="$tmpd/index"; git read-tree HEAD && git add -A -- "$@" && git write-tree)" || { echo "  git could not read the folder"; return 1; }
  confined HEAD "$_t" "$name"
}

# copied <base> <into> <tip>: how much of what tip adds the history of <into> already had since <base>, under other commit
# ids (a computer copies commits when it puts its own on top): all, some or none. By change, commit by commit, or by
# each file as tip leaves it. Joining "all" again, or a part, can bring back text deleted since.
copied() {
  git cherry "$2" "$3" > "$tmpd/cherry" || { echo some; return 0; }
  _new="$(grep -c '^+' "$tmpd/cherry" || true)"; _had="$(grep -c '^-' "$tmpd/cherry" || true)"
  if [ "$_new" = 0 ] && [ -z "$(git rev-list -n 1 --merges "$2..$3")" ]; then echo all; return 0; fi
  git -c core.quotePath=false log --no-merges --format= --name-only --no-renames "$2..$3" | sort -u | sed '/^$/d' > "$tmpd/adds"
  _all=1
  while IFS= read -r _f; do
    _f="$(unquoted "$_f")" || { _all=0; continue; }
    _blob="$(git rev-parse -q --verify "$3:$_f" || printf '%040d' 0)"
    if git log -m --format= --raw --no-renames --no-abbrev "$1..$2" -- ":(literal)$_f" | awk -v b="$_blob" '$4 == b { f = 1 } END { exit !f }'
    then _had=1; else _all=0; fi
  done < "$tmpd/adds"
  if [ "$_all" = 1 ]; then echo all; elif [ "$_had" != 0 ]; then echo some; else echo none; fi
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
# keep_join; 1: not joined, everything as it was, the reason in why; 2: the same lines changed on both sides, half done
join() {
  _w="$(in_place "$1")"
  [ -z "$_w" ] || { why="$2 brings files that are already here and git does not follow ($_w): move or rename them here first"; return 1; }
  if [ "$closing" = 1 ] && prefs_clash "$1"; then why="the same lines of $prefs_file changed here and in $2, and nobody is here to choose"; return 1; fi
  prefs_aside "$1"
  if layer_git merge -q --no-commit --no-ff -m "$merge_mark $2" "$1" >/dev/null 2>&1; then
    if _bad="$(confined "$up" "$(git write-tree)" "$name")"; then prefs_back; return 0; fi
    git merge --abort; prefs_back
    why="joining $2 would send more than $name's plain documents ($(printf '%s\n' "$_bad" | capped_line))"; return 1
  fi
  prefs_back
  ! git rev-parse -q --verify MERGE_HEAD >/dev/null || return 2
  _w="$(layer_cross HEAD "$1" | capped_line)"
  why="git could not join $2${_w:+: changes here that are not backed up are in files it changes too ($_w)}"; return 1
}
# undo_join: a join half done taken back, everything here as it was. Returns 1 when git cannot.
undo_join() { prefs_aside; _undo=0; git merge --abort 2>/dev/null || _undo=1; prefs_back; return $_undo; }
merge_title() { sed -n 1p "$(git rev-parse --git-path MERGE_MSG)" 2>/dev/null; }
# keep_join: the commit of a join, and what it changed here
keep_join() { _h="$(git rev-parse HEAD)"; layer_git commit -q -m "$(merge_title)"; prefs_done; say_changed "$_h" HEAD; }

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
  echo "⚠ $1: backed up on the layer's $lb instead. Nothing for the user to do: the next cloud session joins it (personal-sync.sh --start), or a computer (cloud.sh bring --layer $lb)"
}

# Jacquard cloud sync, sourced by cloud.sh: the cloud's work comes here by merging, never by copying commits. Code by
# merging its branch; the layer's documents by moving the layer's main forward. Each check runs on the commit id that
# is then merged, never on a branch name a fetch could move in between. Needs rule.sh (confined, layer_position),
# inbound.sh (code_runs, no_overwrite) and find.sh (is_main).
# How git runs here: the project's hooks off (a hook the cloud added never runs on the way in); no directory-rename
# guess (a merge then writes only the paths no_overwrite checked); no submodule cloned from a .gitmodules that came.
nohooks="-c core.hooksPath=/dev/null -c merge.directoryRenames=false -c submodule.recurse=false"

# bring_code <branch> [<tip>]: the cloud remote's branch, merged into this one; on the main branch, a local branch
# of the same name instead. When files that run arrive it stops with exit 3, naming the branch's tip; with that whole
# commit id (the user said yes to what they were shown) it goes on, and only while the branch is still at it.
bring_code() {
  b="$1"; accepted="${2:-}"
  branch_ok "$b" || die "unusual branch name: nothing done"
  ! is_main "$b" || die "$b is the main branch: it changes from your terminal (git pull), never through cloud.sh. Nothing done"
  git fetch -q "$remote" 2>/dev/null || die "could not reach $remote: nothing done"
  ref="refs/remotes/$remote/$b"
  git rev-parse -q --verify "$ref" >/dev/null || die "$remote has no branch $b: nothing done"
  ! git rev-parse -q --verify MERGE_HEAD >/dev/null || die "a merge is half done here: finish it (or git merge --abort) first. Nothing done"
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "changes not committed here: commit them first. Nothing done"
  cur="$(git symbolic-ref -q --short HEAD)" || die "no branch checked out: nothing done"
  tip="$(git rev-parse "$ref")"; ref="$tip"
  if [ -n "$accepted" ]; then
    case "$accepted" in *[!0-9a-f]*) die "unusual commit: nothing done" ;; esac
    [ "${#accepted}" = "${#tip}" ] || die "accept-runs takes the whole commit id cloud.sh bring printed, not part of it: nothing done"
    [ "$accepted" = "$tip" ] || die "$b moved since the user saw it (now at $tip): run cloud.sh bring $b again and show the user what it names. Nothing done"
  fi
  base="$(git merge-base HEAD "$ref")" || die "$b shares no history with $cur: nothing done"
  no_overwrite "$ref" "$b"
  runs="$(code_runs "$base" "$ref")"
  if [ -n "$runs" ]; then
    echo "⚠ $b brings files that run code or give instructions on this computer: $runs"
    [ -n "$accepted" ] || { echo "Nothing done. Show them to the user and say it plainly: this lets code written in the cloud run on your computer, and any of its code runs anyway when the project's checks run. Only if they say yes: cloud.sh accept-runs $b $tip (it asks)."; exit 3; }
  fi
  if is_main "$cur"; then
    ! git rev-parse -q --verify "refs/heads/$b" >/dev/null || die "a local branch $b already exists: switch to it, then cloud.sh bring $b. Nothing done"
    git $nohooks switch -q --no-track -c "$b" "$ref"
    echo "✓ $b is here, on its own branch ($cur did not move): $(git rev-list --count "$cur..$b") commit(s) from the cloud"
    return 0
  fi
  n="$(git rev-list --count "HEAD..$ref")"
  [ "$n" != 0 ] || { echo "✓ $cur already has everything in $b"; return 0; }
  if git $nohooks merge -q --ff-only "$ref" >/dev/null 2>&1; then echo "✓ $cur came forward to $b: $n commit(s) from the cloud"; return 0; fi
  if mo="$(git $nohooks merge -q --no-edit -m "Merge $b from the cloud into $cur" "$ref" 2>&1)"; then echo "✓ $b merged into $cur: $n commit(s) from the cloud"; return 0; fi
  printf '%s\n' "$mo" | plain | capped
  die "merging $b into $cur stopped on a conflict, left half done: resolve each file, show the user what changed, then git commit (it runs the project's hooks). To give up instead: git merge --abort"
}

# say_incoming <base> <tip> [<project>]: in the layer, the check on what comes, then what it brings, named
say_incoming() {
  confined "$1" "$2" "${3:-}" || return 1
  _i="$(layer_instructions "$1" "$2")"
  [ -z "$_i" ] || echo "⚠ instruction files written in the cloud, which sessions here now follow: $_i"
  layer_deleted "$1" "$2"
}

# both_changed <base> <a> <b>: the files changed both from base to a and from base to b, on one line, plain
both_changed() {
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$2" | sort > "$tmpd/ours"
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$3" | sort > "$tmpd/theirs"
  comm -12 "$tmpd/ours" "$tmpd/theirs" | plain | capped 5 | sed 's/^  //' | tr '\n' ' ' | sed 's/ $//'
}

# layer_forward <up>: in the layer, on main, up being the commit of the remote's main just fetched and not in main:
# main forward to it when everything new is a plain document in a project folder; this computer's own commits go on
# top. Says how many files of other projects came too.
layer_forward() {
  _base="$(git merge-base main "$1")" || die "the layer's main shares no history with its remote's: nothing done"
  say_incoming "$_base" "$1" || die "the layer's remote holds changes this computer never takes from the cloud (above): look at them in the personal layer from your terminal. Nothing done"
  no_overwrite "$1" "the layer's main from the cloud"
  _n="$(git rev-list --count "main..$1")"
  _others="$(git -c core.quotePath=false diff --name-only "$_base" "$1" -- projects | grep -v "^projects/$name/" | grep -c . || true)"
  _others="$( [ "$_others" = 0 ] || echo ", with $_others file(s) of other projects")"
  if [ "$(layer_position main "$1")" = behind ]; then
    git $nohooks merge -q --ff-only "$1" >/dev/null 2>&1 || die "the layer could not come forward: a change here not backed up would be overwritten. Back it up first (personal-sync.sh). Nothing done"
    echo "✓ the layer came forward: $_n commit(s) from the cloud$_others"; return 0
  fi
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "the layer has changes not backed up: back them up first (personal-sync.sh). Nothing done"
  git $nohooks rebase -q "$1" >/dev/null 2>&1 || {
    git rebase --abort 2>/dev/null
    die "this computer's layer commits and the cloud's change the same lines (in $(both_changed "$_base" main "$1")): nothing done, the layer is as it was. In the personal layer, from your terminal: git rebase $1 (the cloud's changes checked above, nothing newer), resolve each file, then personal-sync.sh"
  }
  echo "✓ the layer came forward: $_n commit(s) from the cloud$_others, this computer's on top (personal-sync.sh backs them up)"
}

# bring_layer: the layer's main, forward to its remote's (layer_forward)
bring_layer() (
  cd "$layer" || exit 1
  layer_ready
  git fetch -q "$lrem" "+refs/heads/main:refs/remotes/$lrem/main" 2>/dev/null || die "could not reach the layer's remote: nothing done"
  up="$(git rev-parse "refs/remotes/$lrem/main")"
  case "$(layer_position main "$up")" in
    same) echo "✓ the layer is up to date" ;;
    ahead) echo "✓ nothing new in the layer from the cloud (this computer's commits go up with personal-sync.sh)" ;;
    unrelated) die "the layer's main shares no history with its remote's: nothing done" ;;
    *) layer_forward "$up" ;;
  esac
)

# bring_layer_branch <branch>: a layer branch a cloud session left when the layer's main had moved, merged into the
# layer's main when it only touches this project's folder. A main here behind its remote's comes forward first.
bring_layer_branch() (
  b="$1"
  case "$b" in claude/*) ;; *) die "--layer takes a cloud session's claude/… branch of the layer: nothing done" ;; esac
  branch_ok "$b" || die "unusual branch name: nothing done"
  cd "$layer" || exit 1
  layer_ready
  git fetch -q "$lrem" "+refs/heads/$b:refs/remotes/$lrem/$b" "+refs/heads/main:refs/remotes/$lrem/main" 2>/dev/null ||
    die "the layer's remote has no branch $b (or could not be reached): nothing done"
  ref="$(git rev-parse "refs/remotes/$lrem/$b")"; up="$(git rev-parse "refs/remotes/$lrem/main")"
  case "$(layer_position main "$up")" in
    behind|apart) layer_forward "$up" ;;
    unrelated) die "the layer's main shares no history with its remote's: nothing done" ;;
  esac
  [ "$(git rev-list --count "main..$ref")" != 0 ] || { echo "✓ the layer's main already has $b"; exit 0; }
  base="$(git merge-base main "$ref")" || die "$b shares no history with the layer's main: nothing done"
  say_incoming "$base" "$ref" "$name" || die "$b changes more than $name's plain documents (above): nothing done"
  no_overwrite "$ref" "$b"
  git $nohooks merge -q --ff-only "$ref" >/dev/null 2>&1 && { echo "✓ the layer's main came forward to $b; personal-sync.sh backs it up"; exit 0; }
  git $nohooks merge -q --no-edit "$ref" >/dev/null 2>&1 || { git merge --abort 2>/dev/null; die "$b and the layer's main changed the same lines (in $(both_changed "$base" main "$ref")): nothing done. Merge it in the personal layer from your terminal"; }
  echo "✓ $b merged into the layer's main; personal-sync.sh backs it up"
)

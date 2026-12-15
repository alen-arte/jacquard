# Jacquard cloud sync, sourced by cloud.sh: the cloud's work comes here by merging, never by copying commits. Code by
# merging its branch; the layer's documents by moving the layer's main forward. Each check runs on the commit id that
# is then merged, never on a branch name a fetch could move in between, and on what will land, never on what the
# branch alone changed. Needs rule.sh (confined, layer_instructions, layer_deleted, layer_position, crossed),
# inbound.sh (landing, code_runs, no_overwrite), ignored.sh (unignores, no_unchecked) and find.sh (is_main).
# How git runs here (and works a merge out, in landing): the project's hooks off (a hook the cloud added never runs on
# the way in); no directory-rename guess; no submodule cloned from a .gitmodules that came.
safe_git="-c core.hooksPath=/dev/null -c merge.directoryRenames=false -c submodule.recurse=false"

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
  git merge-base HEAD "$ref" >/dev/null || die "$b shares no history with $cur: nothing done"
  # every check on what will land: on main, a new branch at the tip (all of it); else the merge's result
  if is_main "$cur"; then land="$(git rev-parse "$ref^{tree}")"; via=""; else land="$(landing "$ref")"; via="$ref"; fi
  no_overwrite "$land" "$b" || die "nothing done"
  runs="$(code_runs HEAD "$land")"; unign="$(unignores "$land" ${via:+"$via"})"
  no_unchecked "$b" || die "nothing done"
  [ -z "$runs" ] || echo "⚠ $b brings files that run code or give instructions on this computer: $runs. Say it plainly: this lets code written in the cloud run on your computer, and any of its code runs anyway when the project's checks run."
  [ -z "$unign" ] || echo "⚠ $b changes a .gitignore so files this computer keeps out of git would show as new, and the next git add would commit them: $unign"
  if [ -n "$runs$unign" ] && [ -z "$accepted" ]; then
    echo "Nothing done. Show them to the user. Only if they say yes: cloud.sh accept-runs $b $tip (it asks)."; exit 3
  fi
  if is_main "$cur"; then
    ! git rev-parse -q --verify "refs/heads/$b" >/dev/null || die "a local branch $b already exists: switch to it, then cloud.sh bring $b. Nothing done"
    git $safe_git switch -q --no-track -c "$b" "$ref"
    echo "✓ $b is here, on its own branch ($cur did not move): $(git rev-list --count "$cur..$b") commit(s) from the cloud"
    return 0
  fi
  n="$(git rev-list --count "HEAD..$ref")"
  [ "$n" != 0 ] || { echo "✓ $cur already has everything in $b"; return 0; }
  if git $safe_git merge -q --ff-only "$ref" >/dev/null 2>&1; then echo "✓ $cur came forward to $b: $n commit(s) from the cloud"; return 0; fi
  if mo="$(git $safe_git merge -q --no-edit -m "Merge $b from the cloud into $cur" "$ref" 2>&1)"; then echo "✓ $b merged into $cur: $n commit(s) from the cloud"; return 0; fi
  printf '%s\n' "$mo" | plain | capped
  git rev-parse -q --verify MERGE_HEAD >/dev/null ||
    die "git refused to merge $b into $cur before changing anything (above): nothing done. Show the user the files it names"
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

# Each project sees only its own: the layer's changes not backed up (any project's) never stop a bring, and are never
# set aside or touched. The new main is worked out in a worktree of its own; main then moves as a checkout does, which
# leaves every change not backed up as it is, staged or not. Only a file the move would change stops it (layer_cross).

# layer_build <rebase|merge> <commit> [message]: in the layer, the commit main becomes once <commit> comes in (this
# computer's commits rebased on it, or merged with it), worked out in a worktree under $tmpd: nothing here is touched,
# and no hook runs. Prints it; returns 1, with nothing left behind, when git cannot finish it on its own.
layer_build() {
  _wt="$tmpd/layer-build"
  git $safe_git worktree add -q --detach "$_wt" main >/dev/null 2>&1 || return 1
  if (cd "$_wt" && if [ "$1" = rebase ]; then git $safe_git rebase -q "$2"; else git $safe_git merge -q --no-edit -m "$3" "$2"; fi) >/dev/null 2>&1
  then _new="$(cd "$_wt" && git rev-parse HEAD)"; else _new=""; fi
  git worktree remove --force --force "$_wt" >/dev/null 2>&1 || rm -rf "$_wt"; git worktree prune
  [ -n "$_new" ] && printf '%s\n' "$_new"
}

# layer_cross <new>: the followed files with changes not backed up here (staged or not) that moving main to new would
# change, a rename counted at both names, compared in lower case (a disk may ignore case). One per line, plain.
layer_cross() {
  git -c core.quotePath=false diff --name-only --no-renames HEAD > "$tmpd/dirty"
  git -c core.quotePath=false diff --name-only --no-renames main "$1" > "$tmpd/moving"
  awk 'NR == FNR { m[tolower($0)]; next } tolower($0) in m' "$tmpd/moving" "$tmpd/dirty" | plain
}

# layer_move <new> <what not done>: main to new, every change not backed up left as it is; stops on a crossing, naming
# whose it is: this project's, or each other project's with the line that frees it
layer_move() {
  _x="$(layer_cross "$1")"
  if [ -n "$_x" ]; then
    _in="$(printf '%s\n' "$_x" | capped 5 | sed 's/^  //' | tr '\n' ' ' | sed 's/ $//')"
    ! printf '%s\n' "$_x" | grep -q "^projects/$name/" ||
      die "changes not backed up here that the cloud changed too (in $_in): back them up first (personal-sync.sh), then cloud.sh bring again. $2"
    _pj="$(printf '%s\n' "$_x" | sed -n 's#^projects/\([^/]*\)/.*#\1#p' | sort -u | tr '\n' ' ' | sed 's/ $//')"
    die "changes not backed up in ${_pj:-the layer} that the cloud changed too (in $_in): open ${_pj:-that project} and run personal-sync.sh there, then cloud.sh bring here again; with no session there (or an Away running in it), from your terminal in the personal layer: git add projects/<project> && git commit -m '<project>: docs', then cloud.sh bring. $2"
  fi
  # as a checkout moves: files and index change only where main and new differ, refused there on a local change
  _old="$(git rev-parse main)"
  git $safe_git read-tree -m -u "$_old" "$1" 2>/dev/null || die "git refused to move the layer's main past changes not backed up: $2"
  git update-ref -m "cloud.sh bring" refs/heads/main "$1" "$_old" ||
    die "the layer's main moved while this ran: its files are now at $1, main is not. In the personal layer, from your terminal: git status, and show it to the user"
}

# layer_forward <up>: in the layer, on main, up being the commit of the remote's main just fetched and not in main:
# main forward to it when everything new is a plain document in a project folder; this computer's own commits go on
# top.
layer_forward() {
  _base="$(git merge-base main "$1")" || die "the layer's main shares no history with its remote's: nothing done"
  # the check reads one base; a crossed history has more, and the rebase could bring what that base hides
  ! crossed main "$1" ||
    die "the layer's main and its remote's have a crossed history (several merge bases): nothing done. In the personal layer, from your terminal: git log -p main..$1, then only if the user wants it: git rebase $1, then personal-sync.sh"
  say_incoming "$_base" "$1" || die "the layer's remote holds changes this computer never takes from the cloud (above): nothing done. To look at them, in the personal layer from your terminal: git log -p main..$1. Only if the user wants them: git rebase $1 (what was shown, nothing newer), then personal-sync.sh"
  # a fast-forward lands on $1; a rebase first puts $1 here whole, then this computer's commits on top
  no_overwrite "$(git rev-parse "$1^{tree}")" "the layer's main from the cloud" || die "nothing done"
  no_unchecked "the layer's main from the cloud" || die "nothing done"
  _n="$(git rev-list --count "main..$1")"
  if [ "$(layer_position main "$1")" = behind ]; then
    layer_move "$1" "Nothing done"
    echo "✓ the layer came forward: $_n commit(s) from the cloud"; return 0
  fi
  _new="$(layer_build rebase "$1")" ||
    die "this computer's layer commits and the cloud's change the same lines (in $(both_changed "$_base" main "$1")): nothing done, the layer is as it was. In the personal layer, from your terminal: git rebase --autostash $1 (the cloud's changes checked above, nothing newer); in each file it stops on, keep the lines the user wants, git add it, git rebase --continue; then personal-sync.sh"
  layer_move "$_new" "Nothing done"
  echo "✓ the layer came forward: $_n commit(s) from the cloud, this computer's on top (personal-sync.sh backs them up)"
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
  nd="nothing done"   # once main came forward, a later stop says so
  case "$(layer_position main "$up")" in
    behind|apart) layer_forward "$up"; nd="the layer's main did come forward (above); only $b was not brought" ;;
    unrelated) die "the layer's main shares no history with its remote's: nothing done" ;;
  esac
  [ "$(git rev-list --count "main..$ref")" != 0 ] || { echo "✓ the layer's main already has $b"; exit 0; }
  base="$(git merge-base main "$ref")" || die "$b shares no history with the layer's main: $nd"
  land="$(landing "$ref")"
  # and on what the merge changes here, which a crossed history can make more than base..tip
  { say_incoming "$base" "$ref" "$name" && confined main "$land" "$name"; } || die "$b changes more than $name's plain documents (above): $nd"
  no_overwrite "$land" "$b" || die "$nd"
  no_unchecked "$b" || die "$nd"
  new="$(layer_build merge "$ref" "Merge $b from the cloud into the layer's main")" ||
    die "$b and the layer's main changed the same lines (in $(both_changed "$base" main "$ref")): $nd. In the personal layer, from your terminal: git merge --autostash $ref (what was checked above), resolve each file, git add it, git commit; then personal-sync.sh"
  layer_move "$new" "$(printf '%s' "$nd" | sed 's/^n/N/')"
  if [ "$new" = "$ref" ]; then echo "✓ the layer's main came forward to $b; personal-sync.sh backs it up"
  else echo "✓ $b merged into the layer's main; personal-sync.sh backs it up"; fi
)

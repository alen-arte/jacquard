# Jacquard cloud sync, sourced by cloud.sh: the cloud's work comes here by merging, never by copying commits. Code by
# merging its branch; the layer's documents by moving the layer's main forward. Each check runs on the commit id that
# is then merged, never on a branch name a fetch could move in between, and on what will land, never on what the
# branch alone changed. Needs rule.sh (confined, layer_instructions, layer_deleted, layer_position, crossed),
# inbound.sh (landing, code_runs, no_overwrite), ignored.sh (unignores, no_unchecked), find.sh (is_main) and
# layer-move.sh (layer_build, layer_move, no_build), layer-git.sh (safe_git: how git runs here, and in landing).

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

# layer_forward <up>: in the layer, on main, up being the commit of the remote's main just fetched and not in main:
# main forward to it when everything new is a plain document in a project folder; this computer's own commits go on
# top. With a crossed history (this computer and a cloud session joined the same branch) both are merged instead, and
# the check reads the result: one base alone would hide part of what comes. Main is read once (at): a backup another
# project makes meanwhile stops the move.
layer_forward() {
  at="$(git rev-parse refs/heads/main)"
  _base="$(git merge-base "$at" "$1")" || die "the layer's main shares no history with its remote's: nothing done"
  if crossed "$at" "$1"; then layer_uncross "$1"; return 0; fi
  _po="$(prefs_origin "$_base" "$1")"
  say_incoming "$_base" "$1" || die "the layer's remote holds changes this computer never takes from the cloud (above): nothing done.${_po:+ $_po} To look at them, in the personal layer from your terminal: git log -p main..$1. Only if the user wants them: git rebase $1 (what was shown, nothing newer), then personal-sync.sh"
  # a fast-forward lands on $1; a rebase first puts $1 here whole, then this computer's commits on top
  no_overwrite "$(git rev-parse "$1^{tree}")" "the layer's main from the cloud" || die "nothing done"
  no_unchecked "the layer's main from the cloud" || die "nothing done"
  _n="$(git rev-list --count "$at..$1")"
  if [ "$(layer_position "$at" "$1")" = behind ]; then
    layer_move "$at" "$1" "nothing done"
    echo "✓ the layer came forward: $_n commit(s) from the cloud"; return 0
  fi
  _new="$(layer_build "$at" rebase "$1")" ||
    no_build "this computer's layer commits and the cloud's" "$_base" "$at" "$1" "nothing done, the layer is as it was" "git rebase $1 (the cloud's changes checked above, nothing newer); in each file it stops on, keep the lines the user wants, git add it, git rebase --continue"
  layer_move "$at" "$_new" "nothing done"
  echo "✓ the layer came forward: $_n commit(s) from the cloud, this computer's on top (personal-sync.sh backs them up)"
}

# layer_uncross <up>: layer_forward's way with a crossed history, at and _base set
layer_uncross() {
  _new="$(layer_build "$at" merge "$1" "Join the layer's main from its remote")" ||
    no_build "this computer's layer commits and the cloud's" "$_base" "$at" "$1" "nothing done, the layer is as it was" "git merge $1, resolve each file, git add it, git commit"
  _po="$(prefs_origin "$at" "$_new")"
  say_incoming "$at" "$_new" || die "the layer's remote holds changes this computer never takes from the cloud (above): nothing done.${_po:+ $_po} To look at them, in the personal layer from your terminal: git log -p main..$1. Only if the user wants them: git merge $1 (what was shown, nothing newer), then personal-sync.sh"
  no_overwrite "$(git rev-parse "$_new^{tree}")" "the layer's main from the cloud" || die "nothing done"
  no_unchecked "the layer's main from the cloud" || die "nothing done"
  layer_move "$at" "$_new" "nothing done"
  echo "✓ the layer came forward: $(git rev-list --count "$at..$1") commit(s) from the cloud joined with this computer's (personal-sync.sh backs them up)"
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
  at="$(git rev-parse refs/heads/main)"   # read once, as in layer_forward
  [ "$(git rev-list --count "$at..$ref")" != 0 ] || { echo "✓ the layer's main already has $b"; exit 0; }
  base="$(git merge-base "$at" "$ref")" || die "$b shares no history with the layer's main: $nd"
  land="$(landing "$ref")"
  # on what the branch changed and on what the merge changes here; with a crossed history only on the second: one base
  # would count as the branch's what main already has
  from="$base"; to="$ref"; ! crossed "$at" "$ref" || [ -e "$tmpd/landing-guessed" ] || { from="$at"; to="$land"; }
  { say_incoming "$from" "$to" "$name" && confined "$at" "$land" "$name"; } || die "$b changes more than $name's plain documents (above): $nd"
  no_overwrite "$land" "$b" || die "$nd"
  no_unchecked "$b" || die "$nd"
  new="$(layer_build "$at" merge "$ref" "Merge $b from the cloud into the layer's main")" ||
    no_build "$b and the layer's main" "$base" "$at" "$ref" "$nd" "git merge $ref (what was checked above), resolve each file, git add it, git commit"
  layer_move "$at" "$new" "$nd"
  if [ "$new" = "$ref" ]; then echo "✓ the layer's main came forward to $b; personal-sync.sh backs it up"
  else echo "✓ $b merged into the layer's main; personal-sync.sh backs it up"; fi
)

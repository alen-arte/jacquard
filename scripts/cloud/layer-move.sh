# Jacquard cloud sync, sourced by cloud.sh before bring.sh: how the layer's main moves (layer_forward, bring_layer_branch)
# while every project's changes not backed up stay as they are. Needs common-core.sh (die, plain, capped), common.sh
# (project_ok), bring.sh's safe_git (set before any of these runs), cloud.sh's tmpd and name.

# both_changed <base> <a> <b>: the files changed both from base to a and from base to b, on one line, plain
both_changed() {
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$2" | sort > "$tmpd/ours"
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$3" | sort > "$tmpd/theirs"
  comm -12 "$tmpd/ours" "$tmpd/theirs" | plain | capped 5 | sed 's/^  //' | tr '\n' ' ' | sed 's/ $//'
}

# Each project sees only its own: the layer's changes not backed up (any project's) never stop a bring, and are never
# set aside or touched. The new main is worked out in a worktree of its own; main then moves as a checkout does, which
# leaves every change not backed up as it is, staged or not. Only a file the move would change stops it (layer_cross).

# layer_build <at> <rebase|merge> <commit> [message]: in the layer, the commit main becomes once <commit> comes in on top
# of <at>, main as it was read (this computer's commits rebased on it, or merged with it), worked out in a worktree
# under $tmpd: nothing here is touched, and no hook runs. Prints it; returns 1, nothing left behind, when git cannot.
layer_build() {
  _wt="$tmpd/layer-build"
  git worktree prune   # what an interrupted run left, once its folder is gone
  git $safe_git worktree add -q --detach "$_wt" "$1" >/dev/null 2>&1 || return 1
  if (cd "$_wt" && if [ "$2" = rebase ]; then git $safe_git rebase -q "$3"; else git $safe_git merge -q --no-edit -m "$4" "$3"; fi) >/dev/null 2>&1
  then _new="$(cd "$_wt" && git rev-parse HEAD)"; else _new=""; fi
  git worktree remove --force --force "$_wt" >/dev/null 2>&1 || rm -rf "$_wt"; git worktree prune
  [ -n "$_new" ] && printf '%s\n' "$_new"
}

# layer_cross <at> <new>: the followed files with changes not backed up here (staged or not) that moving main from at
# to new would change, a rename counted at both names, compared in lower case (a disk may ignore case). One per line.
layer_cross() {
  git -c core.quotePath=false diff --name-only --no-renames HEAD > "$tmpd/dirty"
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$2" > "$tmpd/moving"
  awk 'NR == FNR { m[tolower($0)]; next } tolower($0) in m' "$tmpd/moving" "$tmpd/dirty" | plain
}

# cross_stop <files> <what not done>: stops on a crossing, naming whose it is: this project's first (back it up here);
# else each other project, with the line that frees it and a terminal way that leaves its kit-update backup out
cross_stop() {
  _in="$(printf '%s\n' "$1" | capped 5 | sed 's/^  //' | tr '\n' ' ' | sed 's/ $//')"
  ! printf '%s\n' "$1" | grep -qi "^projects/$name/" ||
    die "changes not backed up here that the cloud changed too (in $_in): back them up first (personal-sync.sh), then cloud.sh bring again. $2"
  _ways=""
  for _pj in $(printf '%s\n' "$1" | sed -n 's#^projects/\([^/]*\)/.*#\1#p' | sort -u); do
    project_ok "$_pj" || continue
    _ex="':(exclude,icase)projects/$_pj/migration-backup'"
    _ways="$_ways
  · $_pj: open it and run personal-sync.sh there. No session there, or an Away running in it: from your terminal in the personal layer, git add -A -- projects/$_pj $_ex && git commit -m '$_pj: docs' -- projects/$_pj $_ex"
  done
  # a layer file outside the project folders (the preferences): no project backs it up
  ! printf '%s\n' "$1" | grep -qv '^projects/' || _ways="$_ways
  · a layer file of no project (outside projects/): commit it from your terminal in the personal layer"
  die "changes not backed up in another project that the cloud changed too (in $_in): $2. Each frees its own, then cloud.sh bring here again:${_ways:-
  · back them up from the project they belong to}"
}

# layer_move <at> <new> <what not done>: main from at to new, every change not backed up left as it is; stops when
# main is no longer at (another project backed up meanwhile) or on a crossing
layer_move() {
  [ "$(git rev-parse refs/heads/main)" = "$1" ] ||
    die "the layer's main moved while this ran (another project backed up): $3. Run cloud.sh bring again"
  _x="$(layer_cross "$1" "$2")"
  [ -z "$_x" ] || cross_stop "$_x" "$3"
  # as a checkout moves: files and index change only where at and new differ, refused there on a local change
  git $safe_git read-tree -m -u "$1" "$2" 2>/dev/null || die "git refused to move the layer's main past changes not backed up: $3"
  git update-ref -m "cloud.sh bring" refs/heads/main "$2" "$1" ||
    die "the layer's main moved while this ran: its files are now at $2, main is not. In the personal layer, from your terminal: git status, and show it to the user"
}

# no_build <what> <base> <a> <b> <what not done> <terminal step>: why layer_build gave up. The same lines changed on
# both sides, named, with the terminal step; or git could not do it for another reason
no_build() {
  _bc="$(both_changed "$2" "$3" "$4")"
  [ -n "$_bc" ] || die "git could not work out the layer's new main ($1, not the same lines): $5. In the personal layer, from your terminal: git status, and show it to the user"
  die "$1 change the same lines (in $_bc): $5. In the personal layer, from your terminal: $6; git refuses it while the layer has changes not backed up, so back each project up first (personal-sync.sh there); then personal-sync.sh"
}


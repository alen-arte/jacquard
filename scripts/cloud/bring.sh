# Jacquard cloud sync, sourced by cloud.sh: the cloud's work comes here by merging, never by copying commits. Code by
# merging its branch; the layer's documents by moving the layer's main forward. Git runs with the project's hooks
# off: a hook the cloud added never runs on the way in. Needs rule.sh and find.sh (is_main).
nohooks="-c core.hooksPath=/dev/null"

# code_runs <base> <tip>: the files from base to tip that run code or give Claude instructions here, on their own or
# at the next session start, commit, check, package install or opening of the folder in the editor, and anything
# made executable. One line, plain; nothing when none.
code_runs() {
  { git -c core.quotePath=false diff --no-ext-diff --no-textconv --name-only "$1" "$2" \
      | grep -iE '(^|/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|makefile|claude[^/]*\.md|\.mcp\.json|\.envrc|\.npmrc|\.yarnrc[^/]*|\.pnpmfile\.cjs|\.gitattributes|\.gitmodules|conftest\.py|\.pre-commit-config\.yaml|\.?lefthook(-local)?\.ya?ml|[^/]*\.config\.(js|ts|mjs|cjs|mts|cts))$|^\.(husky|claude|vscode|devcontainer|github/workflows)/|(^|/)\.?(git-?)?hooks/' || true
    git -c core.quotePath=false diff --raw --no-renames "$1" "$2" | awk -F '\t' '{ split($1, a, " ") } a[2] == "100755" { print $2 }'
  } | plain | sort -u | tr '\n' ' '
}

# bring_code <branch> <accepted 0|1>: the cloud remote's branch, merged into this one; on the main branch, a local
# branch of the same name instead. Stops with exit 3 when files that run arrive, unless the user accepted them.
bring_code() {
  b="$1"
  branch_ok "$b" || die "unusual branch name: nothing done"
  ! is_main "$b" || die "$b is the main branch: it changes from your terminal (git pull), never through cloud.sh. Nothing done"
  git fetch -q "$remote" 2>/dev/null || die "could not reach $remote: nothing done"
  ref="refs/remotes/$remote/$b"
  git rev-parse -q --verify "$ref" >/dev/null || die "$remote has no branch $b: nothing done"
  ! git rev-parse -q --verify MERGE_HEAD >/dev/null || die "a merge is half done here: finish it (or git merge --abort) first. Nothing done"
  [ -z "$(git status --porcelain --untracked-files=no)" ] || die "changes not committed here: commit them first. Nothing done"
  cur="$(git symbolic-ref -q --short HEAD)" || die "no branch checked out: nothing done"
  base="$(git merge-base HEAD "$ref")" || die "$b shares no history with $cur: nothing done"
  runs="$(code_runs "$base" "$ref")"
  if [ -n "$runs" ]; then
    echo "⚠ $b brings files that run code or give instructions on this computer: $runs"
    [ "$2" = 1 ] || { echo "Nothing done. Show them to the user and say it plainly: this lets code written in the cloud run on your computer. Only if they say yes: cloud.sh accept-runs $b (it asks)."; exit 3; }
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
  if mo="$(git $nohooks merge -q --no-edit "$ref" 2>&1)"; then echo "✓ $b merged into $cur: $n commit(s) from the cloud"; return 0; fi
  printf '%s\n' "$mo" | plain | capped
  die "merging $b into $cur stopped on a conflict, left half done: resolve each file, show the user what changed, then git commit (it runs the project's hooks). To give up instead: git merge --abort"
}

# layer_ready: in the layer: its own repo, on main, nothing half done. Sets lrem (its main's remote).
layer_ready() {
  [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$layer" ] || die "$layer is not the top of a git repo: nothing done"
  [ "$(git symbolic-ref -q --short HEAD || true)" = main ] || die "the personal layer is not on main: nothing done"
  _h="$(half_done)" && die "the personal layer has an operation half done ($_h): finish it first. Nothing done"
  lrem="$(git config --get branch.main.remote || echo origin)"
  remote_ok "$lrem" || die "the layer's main follows an unusual remote: nothing done"
}

# bring_layer: the layer's main, forward to its remote's, when everything new is a plain document in a project folder
bring_layer() (
  cd "$layer" || exit 1
  layer_ready
  git fetch -q "$lrem" "+refs/heads/main:refs/remotes/$lrem/main" 2>/dev/null || die "could not reach the layer's remote: nothing done"
  up="refs/remotes/$lrem/main"
  [ "$(git rev-parse main)" != "$(git rev-parse "$up")" ] || { echo "✓ the layer is up to date"; exit 0; }
  if ! git merge-base --is-ancestor main "$up"; then
    git merge-base --is-ancestor "$up" main && { echo "✓ nothing new in the layer from the cloud (this computer's commits go up with personal-sync.sh)"; exit 0; }
    die "the layer's main and its remote's went apart (commits on both sides): in the personal layer, from your terminal, git pull --rebase; then personal-sync.sh. Nothing done"
  fi
  confined main "$up" || die "the layer's remote holds changes this computer never takes from the cloud (above): look at them in the personal layer from your terminal. Nothing done"
  i="$(layer_instructions main "$up")"
  [ -z "$i" ] || echo "⚠ instruction files written in the cloud, which sessions here now follow: $i"
  n="$(git rev-list --count "main..$up")"
  git $nohooks merge -q --ff-only "$up" >/dev/null 2>&1 || die "the layer could not come forward: a change here not backed up would be overwritten. Back it up first (personal-sync.sh). Nothing done"
  echo "✓ the layer came forward: $n commit(s) from the cloud"
)

# bring_layer_branch <branch>: a layer branch a cloud session left when the layer's main had moved, merged into the
# layer's main when it only touches this project's folder
bring_layer_branch() (
  b="$1"
  case "$b" in claude/*) ;; *) die "--layer takes a cloud session's claude/… branch of the layer: nothing done" ;; esac
  branch_ok "$b" || die "unusual branch name: nothing done"
  cd "$layer" || exit 1
  layer_ready
  git fetch -q "$lrem" "+refs/heads/$b:refs/remotes/$lrem/$b" 2>/dev/null || die "the layer's remote has no branch $b (or could not be reached): nothing done"
  ref="refs/remotes/$lrem/$b"
  [ "$(git rev-list --count "main..$ref")" != 0 ] || { echo "✓ the layer's main already has $b"; exit 0; }
  base="$(git merge-base main "$ref")" || die "$b shares no history with the layer's main: nothing done"
  confined "$base" "$ref" "$name" || die "$b changes more than $name's plain documents (above): nothing done"
  i="$(layer_instructions "$base" "$ref")"
  [ -z "$i" ] || echo "⚠ instruction files written in the cloud, which sessions here now follow: $i"
  git $nohooks merge -q --ff-only "$ref" >/dev/null 2>&1 && { echo "✓ the layer's main came forward to $b; personal-sync.sh backs it up"; exit 0; }
  git $nohooks merge -q --no-edit "$ref" >/dev/null 2>&1 || { git merge --abort 2>/dev/null; die "$b and the layer's main changed the same lines: nothing done. Merge it in the personal layer from your terminal"; }
  echo "✓ $b merged into the layer's main; personal-sync.sh backs it up"
)

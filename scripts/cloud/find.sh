# Jacquard cloud sync, sourced by cloud.sh: what `status` says the cloud brought. It only reads: fetches move only
# remote-tracking refs. Needs rule.sh, inbound.sh (landing) and setup.sh (session_json).

# is_main <branch>: the main branch: the one project.md names (main by default), master, or the cloud remote's default
is_main() {
  _h="$(git symbolic-ref -q --short "refs/remotes/$remote/HEAD" 2>/dev/null || true)"; _h="${_h#"$remote"/}"
  case "$(lower "$1")" in "$(lower "$(main_branch "$local_dir")")"|main|master) return 0 ;; esac
  [ -n "$_h" ] && [ "$(lower "$1")" = "$(lower "$_h")" ]
}

# grew_from <ref>: the local branch the ref grew from, the nearest one whose tip it holds; nothing when none
grew_from() {
  _best=""; _n=""
  for _b in $(git for-each-ref --format='%(refname:short)' refs/heads); do
    git merge-base --is-ancestor "refs/heads/$_b" "$1" 2>/dev/null || continue
    _c="$(git rev-list --count "refs/heads/$_b..$1")"
    if [ -z "$_n" ] || [ "$_c" -lt "$_n" ]; then _best="$_b"; _n="$_c"; fi
  done
  printf '%s' "$_best"
}

# code_status: the cloud remote's branches with commits no local branch has: a cloud session's claude/… branches,
# and a branch ahead of (or apart from) its twin here. Any other branch (a bot's, a teammate's) is not cloud work.
code_status() {
  git fetch -q --prune "$remote" 2>/dev/null || { echo "⚠ could not reach $remote: the cloud's code branches were not checked"; return 0; }
  git for-each-ref --format='%(refname)' "refs/remotes/$remote/" | while read -r _ref; do
    _b="${_ref#refs/remotes/"$remote"/}"
    [ "$_b" != HEAD ] || continue
    branch_ok "$_b" || { echo "⚠ a branch with an unusual name on $remote: left alone"; continue; }
    _n="$(git rev-list --count "$_ref" --not --branches)"
    [ "$_n" != 0 ] || continue
    if is_main "$_b"; then echo "· $_b on $remote has $_n commit(s) yours lacks: it changes from your terminal (git pull)"
    elif git rev-parse -q --verify "refs/heads/$_b" >/dev/null; then
      if git merge-base --is-ancestor "refs/heads/$_b" "$_ref"; then echo "· $_b on $remote is $_n commit(s) ahead of yours: cloud.sh bring $_b"
      else echo "· $_b on $remote and yours went apart ($_n commit(s) only there): cloud.sh bring $_b merges them"; fi
    else
      case "$_b" in claude/*) ;; *) continue ;; esac
      _f="$(grew_from "$_ref")"
      echo "· $_b: $_n commit(s) from the cloud, grown from ${_f:-a branch that is not here}: cloud.sh bring $_b"
    fi
  done
}

# layer_detail <base> <tip>: in the layer, what moving its main from base to tip brings
layer_detail() {
  _i="$(layer_instructions "$1" "$2")"
  [ -z "$_i" ] || echo "  ⚠ instruction files changed: $_i"
  _d="$(layer_deleted "$1" "$2")"; [ -z "$_d" ] || echo "  $_d"
  _c="$(confined "$1" "$2")" || printf '  ✗ cloud.sh bring stops on:\n%s\n' "$_c"
}

# others_only <ref> <up>: run in the layer. 0 when every file the branch's own commits touch (a move as both its
# paths; merges never narrower) is one bring --layer refuses here as another project's folder (confine_problem):
# that project's status names it, when that project is opened here. Anything else (this project's, outside the
# project folders, a name git quotes) keeps the branch named.
others_only() {
  _fs="$(git log -m --format= --name-only --no-renames "$1" --not main "$2")"
  [ -n "$_fs" ] || return 1
  printf '%s\n' "$_fs" | while IFS= read -r _f; do
    [ -n "$_f" ] || continue
    [ "$(confine_problem 100644 "$_f" "$name")" = "another project's folder" ] || exit 1
  done
}

# layer_status: the layer's remote still private; its main ahead of this computer's; this project's layer branches
# left by sessions. A layer it cannot read is one warning: the rest of status still runs.
layer_status() (
  cd "$layer" 2>/dev/null || { echo "⚠ the personal layer could not be opened: not checked"; exit 0; }
  why="$( (layer_ready) 2>&1 )" || { echo "⚠ the layer was not checked: $(printf '%s' "$why" | sed 's/^✗ //' | plain)"; exit 0; }
  layer_ready
  (remote="$lrem"; private_remote) >/dev/null 2>&1 ||
    echo "⚠ the layer's remote is not a private repo only you can see (or it could not be checked): it holds your preferences and every project's documents. Make it private before anything else."
  git fetch -q --prune "$lrem" 2>/dev/null || { echo "⚠ could not reach the layer's remote: the layer was not checked"; exit 0; }
  up="refs/remotes/$lrem/main"
  git rev-parse -q --verify "$up" >/dev/null || exit 0
  n="$(git rev-list --count "main..$up")"
  case "$(layer_position main "$up")" in
    unrelated) echo "⚠ the layer's main shares no history with its remote's: look at it from your terminal"; exit 0 ;;
    behind) echo "· the layer: $n commit(s) from the cloud on its main: cloud.sh bring" ;;
    apart) echo "· the layer: $n commit(s) from the cloud on its main, and this computer has its own: cloud.sh bring puts these on top (or merges both, with a crossed history)" ;;
  esac
  # with a crossed history, what bring would check: the result; a git that cannot work it out (landing) would show this
  # computer's own work as deleted, so what came since the two parted is told instead
  if [ "$n" != 0 ] && crossed main "$up"; then
    _land="$(landing "$up")"
    if [ ! -e "$tmpd/landing-guessed" ]; then layer_detail main "$_land"
    else echo "  (this git is older than 2.38: part of what follows may be here already)"; layer_detail "$(git merge-base main "$up")" "$up"; fi
  elif [ "$n" != 0 ]; then layer_detail "$(git merge-base main "$up")" "$up"; fi
  git for-each-ref --format='%(refname)' "refs/remotes/$lrem/claude/" | while read -r ref; do
    b="${ref#refs/remotes/"$lrem"/}"
    branch_ok "$b" || continue
    k="$(git rev-list --count "$ref" --not main "$up")"
    [ "$k" = 0 ] || others_only "$ref" "$up" || echo "· the layer's $b: $k commit(s) outside its main (a cloud session whose main had moved): cloud.sh bring --layer $b"
  done
)

# json_status: this project's cloud-session.json, when there is one, against what setup would write now
json_status() {
  [ -f "$proj/cloud-session.json" ] || return 0
  _s="$(github_slug "$(git remote get-url --push "$remote" 2>/dev/null)")"
  _new="$(session_json "$_s" 2>/dev/null)" || return 0
  [ "$(cat "$proj/cloud-session.json")" = "$_new" ] ||
    echo "· $local_dir/cloud-session.json is not what this computer would write now (another kit version or other permissions): cloud.sh setup, then personal-sync.sh"
}

# status: each part on its own, so one that fails still lets the others speak
status() {
  said=""
  for part in code_status layer_status json_status; do
    s="$($part 2>&1)" || s="${s:+$s
}⚠ part of status could not run ($part)"
    [ -z "$s" ] || said="${said:+$said
}$s"
  done
  if [ -n "$said" ]; then printf '%s\n' "$said" | plain; else echo "✓ nothing new from the cloud"; fi
}

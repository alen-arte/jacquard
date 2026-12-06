# Jacquard cloud sync, sourced by cloud.sh: what `status` says the cloud brought. It only reads: fetches move only
# remote-tracking refs. Needs rule.sh and setup.sh (session_json).

# is_main <branch>: the main branch: main, master, or the cloud remote's default branch
is_main() {
  _h="$(git symbolic-ref -q --short "refs/remotes/$remote/HEAD" 2>/dev/null || true)"; _h="${_h#"$remote"/}"
  case "$(lower "$1")" in main|master) return 0 ;; esac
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

# code_status: each branch of the cloud remote with commits no local branch has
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
      _f="$(grew_from "$_ref")"
      echo "· $_b: $_n commit(s) from the cloud, grown from ${_f:-a branch that is not here}: cloud.sh bring $_b"
    fi
  done
}

# layer_detail <base> <tip>: in the layer, what moving its main from base to tip brings
layer_detail() {
  _i="$(layer_instructions "$1" "$2")"
  [ -z "$_i" ] || echo "  ⚠ instruction files written in the cloud: $_i"
  _o="$(git -c core.quotePath=false diff --name-only "$1" "$2" -- projects | grep -v "^projects/$name/" | grep -c . || true)"
  [ "$_o" = 0 ] || echo "  $_o file(s) of other projects come too"
  _c="$(confined "$1" "$2")" || printf '  ✗ cloud.sh bring stops on:\n%s\n' "$_c"
}

# layer_status: the layer's remote still private; its main ahead of this computer's; layer branches left by sessions
layer_status() (
  cd "$layer" || exit 0
  lrem="$(git config --get branch.main.remote || echo origin)"
  remote_ok "$lrem" || { echo "⚠ the layer's main follows an unusual remote: not checked"; exit 0; }
  (remote="$lrem"; private_remote) >/dev/null 2>&1 ||
    echo "⚠ the layer's remote is not a private repo only you can see (or it could not be checked): it holds your preferences and every project's documents. Make it private before anything else."
  git fetch -q --prune "$lrem" 2>/dev/null || { echo "⚠ could not reach the layer's remote: the layer was not checked"; exit 0; }
  up="refs/remotes/$lrem/main"
  git rev-parse -q --verify "$up" >/dev/null || exit 0
  n="$(git rev-list --count "main..$up")"
  if [ "$n" != 0 ]; then
    if git merge-base --is-ancestor main "$up"; then echo "· the layer: $n commit(s) from the cloud on its main: cloud.sh bring"
    else echo "· the layer: $n commit(s) on its remote's main, and this computer has its own: in the personal layer, from your terminal, git pull --rebase"; fi
    layer_detail main "$up"
  fi
  git for-each-ref --format='%(refname)' "refs/remotes/$lrem/claude/" | while read -r ref; do
    b="${ref#refs/remotes/"$lrem"/}"
    branch_ok "$b" || continue
    k="$(git rev-list --count "$ref" --not main "$up")"
    [ "$k" = 0 ] || echo "· the layer's $b: $k commit(s) outside its main (a cloud session whose main had moved): cloud.sh bring --layer $b"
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

status() {
  said="$(code_status; layer_status; json_status)"
  if [ -n "$said" ]; then printf '%s\n' "$said" | plain; else echo "✓ nothing new from the cloud"; fi
}

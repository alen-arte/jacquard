# Jacquard: helpers shared by the kit's scripts and hooks, beyond the core. Sourced, never run, always right after
# common-core.sh, which holds the part the push guard pins; every script but the two pinned ones loads both (test
# T1e finds them). Nothing here is pinned, so a change here never stops Claude's pushes by the stub's sums; one to what
# shapes the stub's text (claude_markers, main_branch) makes push-guard.sh check ask for a reinstall, as it should.
# The core is loaded: away_active stands for it, as a function (a program of that name on PATH does not count). Exit 2:
# a refusal for the scripts, and the one exit a hook's caller blocks on (1 would fall back to the permission rules).
[ "$(command -v away_active)" = away_active ] || { echo "✗ common.sh needs common-core.sh loaded first" >&2; exit 2; }

# capped_line [n]: capped's list on one line, for a message that names its files inline (its first 5 by default)
capped_line() { capped "${1:-5}" | sed 's/^  //' | tr '\n' ' ' | sed 's/ $//'; }

# cloud_local_ok <name>: a local folder a cloud session may link: local_ok, and no leading dot but .jacquard's (the
# cloud's settings take it from a file a session could rewrite). Its twin is cloud/settings.py › local_ok.
cloud_local_ok() {
  local_ok "$1" || return 1
  case "$1" in .jacquard) ;; .*) return 1 ;; esac
}
# cloud_folder_ok <folder> <local folder>: the attached repo's folder a cloud session's start command carries, as text:
# a full path of plain parts, none starting with a dot, never the layer's folder; and a local folder not named like it
# or the layer, since the session's folder may hold all three. Its twin is cloud/settings.py › folder_ok.
cloud_folder_ok() {
  case "$1" in /*) ;; *) return 1 ;; esac
  case "$1" in *[!A-Za-z0-9._/-]*|*//*|*/|*/.*) return 1 ;; esac
  case "${1##*/}" in jacquard-personal) return 1 ;; esac
  [ "$2" != "${1##*/}" ] && [ "$2" != jacquard-personal ]
}

# project_ok <name>: a project folder name in the personal layer: lowercase letters, digits, '.', '_' and '-'
project_ok() { case "$1" in ""|[!a-z0-9]*|*[!a-z0-9._-]*) return 1 ;; esac; }
# layer_project: from the repo root, after local_folder: the personal layer and this project's folder in it, which
# the local folder must link to exactly. Sets layer (its real path), proj and name.
layer_project() {
  _l="${JACQUARD_PERSONAL:-$HOME/repos/jacquard-personal}"
  [ -L "$local_dir" ] || die "$local_dir is not a link into the personal layer: run this inside a Jacquard project"
  layer="$(cd "$_l" 2>/dev/null && pwd -P)" || die "no personal layer at $_l"
  proj="$(readlink -f "$local_dir")"; name="${proj#"$layer/projects/"}"
  [ "$proj" = "$layer/projects/$name" ] || die "$local_dir does not point into $layer/projects/: nothing done"
  project_ok "$name" || die "unusual project folder name ($(printf '%s\n' "$name" | plain)): lowercase letters, digits, '.', '_' and '-' only"
}
# layer_head [any]: run at the personal layer's top. Its own repo, on main (on any branch with "any"). Sets lbranch and
# lrem (that branch's remote, origin by default).
layer_head() {
  [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$(pwd -P)" ] || die "$(pwd -P) is not the top of a git repo: nothing done"
  lbranch="$(git symbolic-ref -q --short HEAD || true)"
  branch_ok "$lbranch" || die "the personal layer has no branch checked out: nothing done"
  [ "${1:-}" = any ] || [ "$lbranch" = main ] || die "the personal layer is not on main: nothing done"
  lrem="$(git config --get "branch.$lbranch.remote" || echo origin)"
  remote_ok "$lrem" || die "the layer's $lbranch follows an unusual remote: nothing done"
}
# layer_ready [any]: layer_head, and nothing half done there
layer_ready() {
  layer_head "$@"
  _h="$(half_done)" && die "the personal layer has an operation half done ($_h): finish it first; nothing done"
  return 0
}
# main_branch <local folder>: the project's main branch as its project.md › Git names it; main when it names none
main_branch() {
  _m="$(sed -nE 's/^- \*\*(Shared m|M)ain branch:\*\* *`?([A-Za-z0-9._\/-]+).*/\2/p' "$1/project.md" 2>/dev/null | head -n 1)"
  printf '%s' "${_m:-main}"
}
# kit_version <kit folder>: the kit's version, its CHANGELOG's first x.y.z heading ("## Unreleased" skipped)
kit_version() { awk '/^## [0-9]+\.[0-9]+\.[0-9]+/ { print $2; exit }' "$1/CHANGELOG.md" 2>/dev/null; }

# The local folder $1 as a full path, in local_path (an absolute $1 as is): under CLAUDE_PROJECT_DIR, which hooks get;
# else under the nearest folder up from here that holds $1/index.md (the Bash tool may sit in a subfolder). Returns 1
# when there is none.
find_local() {
  case "$1" in /*) local_path="$1"; return 0 ;; esac
  _d="${CLAUDE_PROJECT_DIR:-}"
  if [ -z "$_d" ]; then
    _d="$(pwd -P)"
    while [ -n "$_d" ] && [ ! -f "$_d/$1/index.md" ]; do [ "$_d" = / ] && _d="" || _d="$(dirname "$_d")"; done
  fi
  [ -n "$_d" ] || return 1
  local_path="$_d/$1"
}

# The variables that mark a command as Claude's: Claude Code's own two, and the one the kit's settings template sets.
# The push guard's stub tells Claude's pushes from the user's by them; a session start without any says so.
claude_markers="CLAUDECODE CLAUDE_CODE_ENTRYPOINT JACQUARD_AGENT"
is_claude() { for _m in $claude_markers; do eval "[ -n \"\${$_m:-}\" ]" && return 0; done; return 1; }

# A hook's input (JSON on stdin, kept in $input): the first occurrence of string field $1. The top-level fields come
# before tool_input, so a value quoted inside a command never counts.
field() { printf '%s' "$input" | tr '\n' ' ' | grep -o "\"$1\" *: *\"[^\"]*\"" | head -n 1 | sed 's/.*: *"\(.*\)"$/\1/'; }
# The Bash tool's command in a hook's input, as JSON wrote it (escapes kept): the first "command" field, which only
# tool_input has (a key quoted inside another value is escaped, so it never matches).
hook_command() { printf '%s' "$input" | tr '\n' ' ' | grep -oE '"command" *: *"([^"\\]|\\.)*"' | head -n 1 | sed -E 's/^"command" *: *"//; s/"$//'; }

# cloud_remote: the cloud remote the user set in this repo's own git config (core/git.md › Cloud sync); empty if none
cloud_remote() { git config --local --get jacquard.cloudRemote; }

# half_done: run inside a repo. Prints the git operation left half done there (a merge, a rebase, a lock), or fails.
half_done() {
  _gd="$(git rev-parse --absolute-git-dir)" || { echo "not a repo"; return 0; }
  for _f in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply index.lock; do
    [ ! -e "$_gd/$_f" ] || { echo "$_f"; return 0; }
  done
  return 1
}

# github_slug <url>: owner/repo of a plain GitHub address (https or ssh), or nothing
github_slug() {
  _s="$(printf '%s\n' "$1" | sed -nE 's#^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$#\2#p')"
  printf '%s' "${_s%.git}"
}

# The one push URL of $remote must be a plain GitHub address of a private repo with no other collaborators.
# Fail closed. Sets slug (owner/repo).
private_remote() {
  command -v gh >/dev/null || die "gh is missing: cannot check $remote is private, nothing pushed"
  urls="$(git remote get-url --push --all "$remote")"
  [ "$(printf '%s\n' "$urls" | grep -c .)" = 1 ] || die "$remote pushes to several URLs: this goes to one private repo only, nothing pushed"
  slug="$(github_slug "$urls")"
  [ -n "$slug" ] || die "$remote pushes to $(printf '%s\n' "$urls" | sed -E 's#//[^/@]*@#//#' | plain), which is not a plain GitHub address: cannot check it is private, nothing pushed"
  [ "$(gh repo view "$slug" --json visibility -q .visibility 2>/dev/null)" = PRIVATE ] \
    || die "$slug is not private (or could not be checked): nothing pushed"
  [ "$(gh api "repos/$slug/collaborators" --jq length 2>/dev/null)" = 1 ] \
    || die "$slug has other collaborators (or could not be checked): this only goes to a repo only you can see; nothing pushed"
}

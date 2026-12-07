# Jacquard: helpers shared by the scripts that run from a project repo (cloud.sh, personal-sync.sh, kit-version.sh, the push guard)
# and by its hooks (away-guard.sh, session-start.sh, bash-guard.sh). Sourced, never run.

# git must act on the repos these scripts name, never on one an inherited environment points to
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
  GIT_NAMESPACE GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT   # the user's own GIT_CONFIG_GLOBAL/NOSYSTEM stay

die() { echo "✗ $*" >&2; exit 1; }
# Text someone else can write (commit subjects, file names, git's messages about them), printed without terminal
# controls: C0, DEL, C1 and bidi overrides.
plain() { LC_ALL=C awk '{ gsub(/[\001-\037\177]/, ""); gsub(/\302[\200-\237]/, ""); gsub(/\342\200[\252-\256]|\342\201[\246-\251]/, ""); print }'; }
# A list read on stdin, indented, its first $1 lines (10 by default) and how many more: a list is never a flood.
capped() { awk -v m="${1:-10}" 'NF { n++; if (n <= m) print "  " $0 } END { if (n > m) print "  … and " n - m " more" }'; }

# The project's local folder, run from the repo root: the one folder whose index.md CLAUDE.local.md imports with a
# relative path (default .jacquard). Sets local_dir.
local_folder() {
  local_dir=""
  if [ -f CLAUDE.local.md ]; then
    local_dir="$(tr -d '\r' < CLAUDE.local.md | sed -n 's#^@\([^~/][^ ]*\)/index\.md$#\1#p')"
    [ "$(printf '%s\n' "$local_dir" | grep -c .)" -le 1 ] || die "CLAUDE.local.md imports more than one local index.md: keep one"
  fi
  # a cloud session has no CLAUDE.local.md: its settings name the folder (cloud/settings.py)
  [ -f CLAUDE.local.md ] || [ "${CLAUDE_CODE_REMOTE:-}" != true ] || local_dir="${JACQUARD_LOCAL_DIR:-}"
  local_dir="${local_dir:-.jacquard}"
  local_ok "$local_dir" || die "unusual local folder name ($(printf '%s\n' "$local_dir" | plain)): letters, digits, '.', '_' and '-' only, never a tool's own folder"
}
# local_ok <name>: a local folder name: plain characters, and never a folder git or a tool reads on its own
local_ok() {
  case "$1" in ""|.|..|*[!A-Za-z0-9._-]*) return 1 ;; esac
  case "$(lower "$1")" in .git|.github|.claude|.husky|.vscode|.devcontainer|.config|.cache) return 1 ;; esac
}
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
# layer_ready [any]: run at the personal layer's top. Its own repo, nothing half done, on main (on any branch with
# "any"). Sets lbranch and lrem (that branch's remote, origin by default).
layer_ready() {
  [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$(pwd -P)" ] || die "$(pwd -P) is not the top of a git repo: nothing done"
  lbranch="$(git symbolic-ref -q --short HEAD || true)"
  branch_ok "$lbranch" || die "the personal layer has no branch checked out: nothing done"
  [ "${1:-}" = any ] || [ "$lbranch" = main ] || die "the personal layer is not on main: nothing done"
  _h="$(half_done)" && die "the personal layer has an operation half done ($_h): finish it first; nothing done"
  lrem="$(git config --get "branch.$lbranch.remote" || echo origin)"
  remote_ok "$lrem" || die "the layer's $lbranch follows an unusual remote: nothing done"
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

# The full ref a protected push names (protected-push.sh, push-guard/hook.sh): a branch name, or refs/tags/<tag>.
# Prints it; fails on anything else (another refs/ path, an option, a refspec, characters outside the list).
dest_ref() {
  case "$1" in ""|-*|*[!A-Za-z0-9._/-]*) return 1 ;; esac
  case "$1" in
    refs/tags/?*) git check-ref-format "$1" || return 1; printf '%s\n' "$1" ;;
    refs/*) return 1 ;;
    *) branch_ok "$1" || return 1; printf 'refs/heads/%s\n' "$1" ;;
  esac
}
# branch_ok <name>: a branch name safe to follow and to print inside a command: plain characters, never read as an
# option, valid for git
branch_ok() {
  case "$1" in ""|-*|*[!A-Za-z0-9._/-]*) return 1 ;; esac
  git check-ref-format --branch "$1" >/dev/null 2>&1
}
# remote_ok <name>: a remote's plain name (never an option, a path or a URL)
remote_ok() { case "$1" in ""|[!A-Za-z0-9]*|*[!A-Za-z0-9._-]*) return 1 ;; esac; }
# lower <text>: in lower case, to compare branch names as a case-insensitive file system would
lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }
# entry_matches <branch> <entry>: an entry of project.md › Git's branch lines covers the branch: a name, the same; a
# pattern <prefix>/*, any branch under the prefix, at any depth (compared literally, never globbed)
entry_matches() { case "$2" in */\*) case "$1" in "${2%\*}"?*) return 0 ;; esac; return 1 ;; esac; [ "$1" = "$2" ]; }
# work_branch <branch>: one of the kit's work branch forms (core/git.md › Branches), which Claude pushes without asking;
# a cloud session's claude/… only toward the cloud remote (push-guard/hook.sh)
work_branch() { printf '%s\n' "$1" | grep -Eqx '(away|claude)/[A-Za-z0-9._/-]+|(r|rf|p)[0-9]+(-[A-Za-z0-9._-]+)?'; }
# str_sum <text> <sum tool…>: the text's sum, without the file name the tool adds
str_sum() { _s="$1"; shift; printf '%s' "$_s" | "$@" | cut -d' ' -f1; }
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

# An Away block is running in the project whose local folder is $1: its marker exists and has not expired (the
# second line, epoch seconds, as away-guard.sh writes it; anything but a past number keeps it on, fail safe).
away_active() {
  [ -f "$1/away/.away-active" ] || return 1
  _exp="$(sed -n 2p "$1/away/.away-active")"
  case "$_exp" in ""|*[!0-9]*) return 0 ;; esac
  [ "$(date +%s)" -le "$_exp" ]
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

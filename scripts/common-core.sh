# Jacquard: the core of the shared helpers, the part the push guard pins with its sum (push-guard/stub.sh › pinned).
# Exactly what the pinned files (push-guard/hook.sh, protected-push.sh) load, and nothing they do not need: a change
# here stops Claude's pushes in every project until /jacquard-update; a change to common.sh does not, unless it changes
# the stub's text (common.sh says which). Loaded alone by the pinned files, and right before common.sh by every script
# that loads that. Sourced, never run; loads nothing itself.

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

# An Away block is running in the project whose local folder is $1: its marker exists and has not expired (the
# second line, epoch seconds, as away-guard.sh writes it; anything but a past number keeps it on, fail safe).
away_active() {
  [ -f "$1/away/.away-active" ] || return 1
  _exp="$(sed -n 2p "$1/away/.away-active")"
  case "$_exp" in ""|*[!0-9]*) return 0 ;; esac
  [ "$(date +%s)" -le "$_exp" ]
}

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

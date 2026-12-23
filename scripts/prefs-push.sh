#!/bin/sh
# Jacquard: the preferences every project loads (the personal layer's preferences.md), from a cloud session to the
# layer's main, on the user's yes (core/git.md › Cloud sync › In a cloud session). The yes is the permission prompt: an
# ask rule and bash-guard.sh make this command always ask. It sends only the content the user was shown, named by its
# id (personal-sync.sh prints the lines and the whole command), as a commit of its own right on main, never through a
# claude/ branch. When main's preferences changed too, nothing goes up: both changes are joined here first, and shown
# again. On the computer, personal-sync.sh backs them up.
# Usage (inside the project repo): prefs-push.sh <id>
# Exit 0: they are on the layer's main · 1: refused, nothing pushed · 2: usage
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; parts="$here/cloud"
. "$here/common-core.sh"
. "$here/common.sh"
. "$parts/rule.sh"
case "$#:${1:-}" in 1:*[!0-9a-f]*|1:) set -- ;; esac
[ $# = 1 ] && { [ ${#1} = 40 ] || [ ${#1} = 64 ]; } ||
  { echo "usage: ${0##*/} <the whole id personal-sync.sh printed with the change>" >&2; exit 2; }
seen="$1"
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || die "prefs-push.sh is for a cloud session; on the computer personal-sync.sh backs up the preferences. Nothing pushed"
repo="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo: run this inside a Jacquard project"
cd "$repo"
local_folder
layer_project
! away_active "$proj" || die "an Away block is running in this project: the preferences wait for Present. Nothing pushed"
cd "$layer"
command -v iconv >/dev/null || die "iconv is missing: nothing pushed"
tmpd="$(mktemp -d)"; trap 'rm -rf "$tmpd"' EXIT; trap 'exit 1' INT TERM HUP
closing=0; settled=0; kept=""
for _part in layer-git ignored inbound layer-move prefs meet wait save; do . "$parts/$_part.sh"; done
prefs_back
! waiting || die "a join of the layer is waiting for the user: finish it first (personal-sync.sh shows it), then run personal-sync.sh to see the preferences again. Nothing pushed"
layer_ready any
branch="$lbranch"; remote="$lrem"; up_ref="refs/remotes/$remote/main"

why="$(prefs_problem)"
[ -z "$why" ] || die "$prefs_file cannot go up: $why. Nothing pushed"
blob="$(git hash-object -w -- "$prefs_file")"   # read once: what is checked is what goes up
[ "$blob" = "$seen" ] || die "$prefs_file changed since the user saw it: run personal-sync.sh, show them the lines again, and use the id it prints. Nothing pushed"

prefs_of() { git rev-parse -q --verify "$1:$prefs_file" || echo none; }
main_now || die "could not reach the layer's main: nothing pushed"
try=1
while :; do
  on_main="$(prefs_of "$up")"
  [ "$on_main" != "$blob" ] || break
  if [ "$on_main" != "$(prefs_of HEAD)" ]; then
    echo "The preferences also changed on the layer's main since this session read them:"
    show_diff HEAD "$up" -- "$prefs_file"
    die "nothing pushed. Run personal-sync.sh --start, which joins both changes in the file here, then show the user the lines it prints: they are not what they said yes to"
  fi
  new="$(export GIT_INDEX_FILE="$tmpd/index"; git read-tree "$up" && git update-index --add --cacheinfo "100644,$blob,$prefs_file" &&
    git commit-tree -p "$up" -m "preferences: updated" "$(git write-tree)")" || die "git could not make the commit: nothing pushed"
  if git push -q "$remote" "$new:refs/heads/main" 2>/dev/null; then git update-ref "$up_ref" "$new"; up="$new"; break; fi
  was="$up"
  main_now || die "could not reach the layer's main: nothing pushed"
  [ "$up" != "$was" ] || die "the layer's remote refused it: nothing pushed"
  [ "$try" -lt 3 ] || die "other sessions kept moving the layer's main: nothing pushed; run this again"
  try=$((try + 1))
done
# this session's copy stands on that commit, or its next join would meet this same change as someone else's
case "$(layer_position HEAD "$up")" in behind) come_forward || true ;; esac
echo "✓ the preferences are on the layer's main: every session that starts from now on loads them"

#!/bin/sh
# Jacquard: a cloud session's start, the SessionStart hook cloud/settings.py writes there. Links the project's local
# folder to its folder in the attached personal layer, keeps the link out of git, then runs the kit's session-start
# jobs as on the computer. Does nothing outside a cloud session. Always exits 0.
# Usage: bootstrap.sh <local folder> <project>   (the hook input on stdin, passed on)
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || exit 0
here="$(cd "$(dirname "$0")/.." && pwd)"
. "$here/common.sh"
l="${1:-}"; n="${2:-}"
case "$n" in [!a-z0-9]*|*[!a-z0-9._-]*|"") n="" ;; esac
local_ok "$l" && [ -n "$n" ] || { echo "Jacquard: this cloud session's settings name an unusual local folder or project: nothing linked. Say so in one line in your first reply."; exit 0; }
root="${CLAUDE_PROJECT_DIR:-$PWD}"
target="$HOME/repos/jacquard-personal/projects/$n"
[ -e "$root/$l" ] || [ -L "$root/$l" ] || ln -s "$target" "$root/$l"
[ "$(readlink "$root/$l")" = "$target" ] ||
  echo "Jacquard: $l in this repo is not the link to the project's folder in the personal layer, so its documents are not here. Say so in one line in your first reply."
ex="$root/.git/info/exclude"
if [ -d "$root/.git" ]; then
  mkdir -p "$root/.git/info"
  grep -qx "/$l" "$ex" 2>/dev/null || printf '/%s\n' "$l" >> "$ex"
fi
exec sh "$here/session-start.sh" "$l"

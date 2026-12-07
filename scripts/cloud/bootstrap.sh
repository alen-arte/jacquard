#!/bin/sh
# Jacquard: a cloud session's start, the SessionStart hook cloud/settings.py writes there. Links the project's local
# folder to its folder in the attached personal layer inside the project's repo (the folder the environment's script
# found), keeps that link out of git and, when the session works in the folder that holds the attached repos, links
# it there too, for the hooks and for paths relative to the session; then runs the kit's session-start jobs as on the
# computer. Does nothing outside a cloud session. Always exits 0.
# Usage: bootstrap.sh <local folder> <project> <project folder>   (the hook input on stdin, passed on)
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || exit 0
here="$(cd "$(dirname "$0")/.." && pwd)"
. "$here/common.sh"
l="${1:-}"; n="${2:-}"; repo="${3:-}"
session="${CLAUDE_PROJECT_DIR:-}"
say() { echo "Jacquard: $*. Say so in one line in your first reply."; }

# folder_ok: the project folder is a full path of plain parts, none starting with a dot (cloud/settings.py ›
# folder_ok); a repo of
# its own (.git a real folder, never a link); the session's folder or one level under it; and the local folder is not
# named like it or the layer, since the session's folder may hold all three
folder_ok() {
  case "$repo" in /*) ;; *) return 1 ;; esac
  case "$repo" in *[!A-Za-z0-9._/-]*|*//*|*/|*/.*) return 1 ;; esac   # */.*: a part that starts with a dot, . and .. too
  [ -d "$repo/.git" ] && [ ! -L "$repo/.git" ] || return 1
  [ -n "$session" ] && { [ "$repo" = "$session" ] || [ "${repo%/*}" = "$session" ]; } || return 1
  [ "$l" != "${repo##*/}" ] && [ "$l" != jacquard-personal ]
}
cloud_local_ok "$l" && project_ok "$n" || { say "this cloud session's settings name an unusual local folder or project: nothing linked"; exit 0; }
if folder_ok; then
  target="$HOME/repos/jacquard-personal/projects/$n"
  [ -e "$repo/$l" ] || [ -L "$repo/$l" ] || ln -s "$target" "$repo/$l"
  if [ "$(readlink "$repo/$l")" = "$target" ]; then
    ex="$repo/.git/info/exclude"; mkdir -p "$repo/.git/info"
    grep -qxF "/$l" "$ex" 2>/dev/null || printf '/%s\n' "$l" >> "$ex"
    if [ "$repo" != "$session" ]; then
      [ -e "$session/$l" ] || [ -L "$session/$l" ] || ln -s "$target" "$session/$l"
      [ "$(readlink "$session/$l")" = "$target" ] ||
        say "$l in the session's folder is not the link to the project's folder in the personal layer, so the kit's hooks do not find its documents"
    fi
  else
    say "$l in this repo is not the link to the project's folder in the personal layer, so its documents are not here (nothing else linked)"
  fi
else
  say "this cloud session's settings name an unusual project folder, or one this session does not work in: nothing linked"
fi
exec sh "$here/session-start.sh" "$l"

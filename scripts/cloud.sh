#!/bin/sh
# Jacquard cloud sync (core/git.md › Cloud sync), on the computer. A cloud session gets the kit from its environment's
# setup script and the personal layer as a second repo attached to the session; it works on its own claude/… branch
# and backs up the layer with personal-sync.sh. This brings that work here by merging, never by copying commits, and
# writes what the next cloud session gets.
#
# Usage (inside the project repo):
#   cloud.sh status                     what the cloud brought: code branches, the layer's main, layer branches; only reads
#   cloud.sh bring                      the layer's main, forward, when all it brings is plain documents in project
#                                       folders, or the preferences; this computer's own layer commits go on top (merged instead with a
#                                       crossed history: both joined the same branch). Changes not backed up
#                                       stay as they are; it stops only where the cloud changed the same file
#   cloud.sh bring --layer <b>          a layer branch a cloud session left (its main had moved): this project's folder
#                                       only; a layer's main behind its remote's comes forward first, with the same check
#   cloud.sh bring <branch>             a branch of the cloud remote, merged into this one; on the main branch, a local
#                                       branch of the same name. Stops (exit 3) when files that run or instruct arrive,
#                                       or a .gitignore stops ignoring files here, naming the branch's whole commit id
#   cloud.sh accept-runs <branch> <tip> the same, once the user said yes to those files, only with that whole commit id
#                                       and while the branch is still at it (no permission rule allows it: it always asks)
# Every bring refuses (exit 1, never accepted) what would write over, or start following, a file git does not follow
# here (an ignored or new file, the local folder's link), and what it cannot check. Every check is on what will land.
#   cloud.sh setup                      writes this project's cloud-session.json in the layer: what its cloud sessions get
#   cloud.sh setup-script [<p>]         prints the setup script of a cloud environment: one environment per project, all
#                                       with this same script; with <p>, that project's cloud-session.json goes inside
#                                       (an alternative, for a session without the layer attached)
# The cloud remote is the one this repo's own git config names (jacquard.cloudRemote), else origin. The push guard
# lets claude/… branches go only to the one it was given (that setting, or origin when project.md › Git names it).
# Exit 0 done · 1 refused · 2 usage · 3 stopped: files that run arrived, or a .gitignore stops ignoring files. Needs git, gh, python3 and iconv.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; parts="$here/cloud"
. "$here/common-core.sh"   # die, remote_ok, local_folder, away_active
. "$here/common.sh"   # cloud_remote, layer_project; its parts use more of both
usage() { echo "usage: cloud.sh status | bring [--layer <branch> | <branch>] | accept-runs <branch> <tip> | setup | setup-script [<project>]" >&2; exit 2; }
[ "${CLAUDE_CODE_REMOTE:-}" != true ] || die "cloud.sh runs on the computer only: in a cloud session, push your claude/… branch; personal-sync.sh --start brings the layer's documents and personal-sync.sh backs them up"
for t in python3 iconv; do command -v "$t" >/dev/null || die "$t is missing: nothing done"; done
kit="${JACQUARD_KIT:-$(cd "$here/.." && pwd)}"   # the installed kit
remote="$(cloud_remote || echo origin)"
remote_ok "$remote" || die "git config jacquard.cloudRemote is an unusual remote name: nothing done"
repo="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo: run this inside a Jacquard project"
cd "$repo"
local_folder
layer_project
! away_active "$proj" || die "an Away block is running in this project: cloud sync waits for Present"
tmpd="$(mktemp -d)"; trap 'rm -rf "$tmpd"' EXIT; trap 'exit 1' INT TERM HUP   # interrupted: the EXIT trap still clears it
tmp_old="$tmpd/old"; tmp_new="$tmpd/new"
. "$parts/rule.sh"; . "$parts/layer-git.sh"; . "$parts/setup.sh"; . "$parts/find.sh"; . "$parts/ignored.sh"; . "$parts/inbound.sh"; . "$parts/layer-move.sh"; . "$parts/bring.sh"

cmd="${1:-}"; [ $# = 0 ] || shift
case "$cmd" in
  status) [ $# = 0 ] || usage; status ;;
  bring)
    case "$#:${1:-}" in
      0:) bring_layer ;;
      2:--layer) bring_layer_branch "$2" ;;
      1:-*) usage ;;
      1:*) bring_code "$1" ;;
      *) usage ;;
    esac ;;
  accept-runs) [ $# = 2 ] || usage; case "$1" in -*) usage ;; esac; bring_code "$1" "$2" ;;
  setup) [ $# = 0 ] || usage; setup ;;
  setup-script) [ $# -le 1 ] || usage; setup_script "${1:-}" ;;
  *) usage ;;
esac

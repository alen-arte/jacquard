#!/bin/sh
# Jacquard cloud sync (core/git.md › Cloud sync), on the computer. A cloud session gets the kit from its environment's
# setup script and the personal layer as a second repo attached to the session; it works on its own claude/… branch
# and backs up the layer with personal-sync.sh. This brings that work here by merging, never by copying commits, and
# writes what the next cloud session gets.
#
# Usage (inside the project repo):
#   cloud.sh status                what the cloud brought: code branches, the layer's main, layer branches; only reads
#   cloud.sh bring                 the layer's main, forward, when all it brings is plain documents in project folders
#   cloud.sh bring --layer <b>     a layer branch a cloud session left (its main had moved): this project's folder only
#   cloud.sh bring <branch>        a branch of the cloud remote, merged into this one; on the main branch, a local
#                                  branch of the same name. Stops (exit 3) when files that run or instruct arrive
#   cloud.sh accept-runs <branch>  the same, once the user said yes to those files (no permission rule allows it)
#   cloud.sh setup                 writes this project's cloud-session.json in the layer: what its cloud sessions get
#   cloud.sh setup-script [<p>]    prints the cloud environment's setup script; with <p>, that project's
#                                  cloud-session.json inside (one environment per project)
# The cloud remote is origin, or the one the user set in this repo's own git config (jacquard.cloudRemote).
# Exit 0 done · 1 refused · 2 usage · 3 stopped: files that run arrived. Needs git, gh, python3 and iconv.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; parts="$here/cloud"
. "$here/common.sh"   # die, plain, capped, local_folder, away_active, private_remote, github_slug, branch_ok, half_done
usage() { echo "usage: cloud.sh status | bring [--layer <branch> | <branch>] | accept-runs <branch> | setup | setup-script [<project>]" >&2; exit 2; }
[ "${CLAUDE_CODE_REMOTE:-}" != true ] || die "cloud.sh runs on the computer only: in a cloud session, push your claude/… branch and back up the layer with personal-sync.sh"
for t in python3 iconv; do command -v "$t" >/dev/null || die "$t is missing: nothing done"; done
kit="${JACQUARD_KIT:-$(cd "$here/.." && pwd)}"   # the installed kit
layer="$(cd "${JACQUARD_PERSONAL:-$HOME/repos/jacquard-personal}" 2>/dev/null && pwd -P)" || die "no personal layer: nothing done"
remote="$(cloud_remote || echo origin)"
remote_ok "$remote" || die "git config jacquard.cloudRemote is an unusual remote name: nothing done"
repo="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo: run this inside a Jacquard project"
cd "$repo"
local_folder
[ -L "$local_dir" ] || die "$local_dir is not a link into the personal layer: run this inside a Jacquard project"
proj="$(readlink -f "$local_dir")"; name="${proj#"$layer/projects/"}"
[ "$proj" = "$layer/projects/$name" ] || die "$local_dir does not point into $layer/projects/: nothing done"
case "$name" in [!a-z0-9]*|*[!a-z0-9._-]*) die "unusual project folder name: nothing done" ;; esac
! away_active "$proj" || die "an Away block is running in this project: cloud sync waits for Present"
. "$parts/rule.sh"; . "$parts/setup.sh"; . "$parts/find.sh"; . "$parts/bring.sh"

cmd="${1:-}"; [ $# = 0 ] || shift
case "$cmd" in
  status) [ $# = 0 ] || usage; status ;;
  bring)
    case "$#:${1:-}" in
      0:) bring_layer ;;
      2:--layer) bring_layer_branch "$2" ;;
      1:-*) usage ;;
      1:*) bring_code "$1" 0 ;;
      *) usage ;;
    esac ;;
  accept-runs) [ $# = 1 ] || usage; case "$1" in -*) usage ;; esac; bring_code "$1" 1 ;;
  setup) [ $# = 0 ] || usage; setup ;;
  setup-script) [ $# -le 1 ] || usage; setup_script "${1:-}" ;;
  *) usage ;;
esac

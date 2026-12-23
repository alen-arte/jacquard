#!/bin/sh
# Jacquard personal-layer backup (core git.md › Personal layer backup): from a project repo, commits that project's
# folder in the personal layer and pushes the layer's main to its private remote. No git command has to reach into
# another repo (git -C, cd elsewhere, push to main stay denied); this script is the one allowed way, and it:
#   - refuses while the Away guard is on (nothing is pushed during a block; its closing runs this once the guard is off) and when the layer has an operation half done;
#   - commits only projects/<name>/ (what the layer ignores and a kit update's migration-backup/ stay out; other
#     projects' changes are left as they are, unnamed: each project sees only its own) and, on the computer, the
#     preferences every project loads, when they changed, in a commit of their own (prefs_commit; a cloud session
#     only shows the change: prefs-push.sh sends it, on the user's yes). The layer's other loose files are backed up
#     by hand;
#   - pushes main fast-forward only, listing what goes up.
# On the computer: the layer is on main, and the remote is a private GitHub repo with no other collaborators; it never
# merges or rebases: when the remote went ahead, it fetches and stops.
# In a cloud session (the layer is the second repo attached to it, on the session's own branch; no gh there): never
# a change to the project's cloud-session.json, which the computer writes; only this project's plain documents go to
# the layer's main (cloud/rule.sh › confined), joined first with what other sessions left there (cloud/save.sh). The
# same lines changed on both sides wait for the user, with this session's commits already safe on a claude/ branch.
# Usage (inside the project repo):
#   personal-sync.sh ['message']             default message: "<name>: docs"
#   personal-sync.sh --start ['message']     cloud only: first brings what other sessions left (cloud/start.sh)
#   personal-sync.sh --settled               cloud only, on the user's yes: finishes the join that waits, then as --start
#   personal-sync.sh --closing ['message']   an Away block's own closing, with nobody there to choose between two
#                                            versions: in the cloud, this session's stay on its branch, all else as it was
# Exit 0: backed up, set aside on a branch, or nothing to back up · 1: refused (nothing pushed) · 2: usage ·
# 3 (cloud): a join waits for the user.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; parts="$here/cloud"
. "$here/common-core.sh"   # die, plain, capped, local_folder, away_active; clears GIT_* paths
. "$here/common.sh"   # layer_project, layer_ready, private_remote
. "$parts/rule.sh"   # layer_position; its parts in the cloud use more

# prefs_commit: on the computer, at the layer's top (a cloud session: cloud/prefs.sh). preferences.md in a commit of its
# own when it changed, saying how many lines, never which. Left out, saying why: missing, blank or a link (an accident
# here would reach every session); removed or half merged in git. Whatever happens to it, the project's backup goes on. Sets prefs (1: committed).
prefs_commit() {
  prefs=0; _f="$prefs_file"; _no="⚠ $_f, which every project loads, was not backed up:"
  _fix="In the personal layer, from your terminal:"
  _s="$(git status --porcelain -- "$_f")" || { echo "$_no git could not read its state. $_fix git status"; return 0; }
  [ -n "$_s" ] || return 0
  if [ -L "$_f" ]; then echo "$_no it is a link, and your latest text may be in the file it points to: put the file itself back"; return 0; fi
  if ! grep -q '[^[:space:]]' "$_f" 2>/dev/null; then
    _way="git checkout HEAD -- $_f brings back the last one; if you meant it, commit it there"
    # that step would lose a newer version git holds staged, and has nothing to bring back when none was committed
    { git rev-parse -q --verify "HEAD:$_f" >/dev/null && git diff --cached --quiet -- "$_f"; } || _way="git status, then settle it there: git may hold a version not backed up"
    echo "$_no it is missing or empty. $_fix $_way"; return 0
  fi
  case "$_s" in D*|U*|?U*|AA*) echo "$_no git has it removed or half merged. $_fix git status, then settle it there"; return 0 ;; esac
  if marked < "$_f"; then echo "$_no $(prefs_bad < "$_f"), then back up again"; return 0; fi
  if git add -- "$_f" 2>/dev/null && git commit -q -m "$prefs_msg" -- "$_f" >/dev/null 2>&1; then
    prefs=1; _n="$(git show --numstat --format= HEAD -- "$_f" | awk '{ print "+" $1 " -" $2 }')"
    echo "Also backing up $_f, which every project loads, in its own commit ($_n lines)"
  elif [ -n "$(git status --porcelain -- "$_f")" ]; then   # else another project's backup took it meanwhile
    echo "$_no git could not commit it; the next backup tries again. If it repeats, this shows why. $_fix git commit -m '$prefs_msg' -- $_f"
  fi
}

# say_first: files backed up for the first time (their names on stdin) also reach every later cloud session: named, so
# real data can still be ignored
say_first() {
  _n="$(plain | capped)"
  [ -z "$_n" ] || printf 'Backed up for the first time (if one holds real data or names, ignore it in the layer and remove it):\n%s\n' "$_n"
}

start=0; settled=0; closing=0
case "${1:-}" in --start) start=1; shift ;; --settled) start=1; settled=1; shift ;; --closing) closing=1; shift ;; esac
case "$#:${1:-}" in 0:|1:|1:[!-]*|1:-[!-]*) ;; *) echo "usage: ${0##*/} [--start | --settled | --closing] ['message']" >&2; exit 2 ;; esac
cloud=0; [ "${CLAUDE_CODE_REMOTE:-}" != true ] || cloud=1
[ "$start$cloud" != 10 ] || die "--start and --settled are for a cloud session; on the computer: cloud.sh status, then cloud.sh bring. Nothing done"
repo="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo: run this inside a Jacquard project"
cd "$repo"
local_folder
layer_project   # the link ends exactly at <layer>/projects/<name>
! away_active "$proj" || die "an Away block is running in this project: the backup waits for Present"

msg="$(printf '%s\n' "${1:-}" | plain | cut -c1-200 | sed -n '1,20p')"
[ -n "$(printf '%s' "$msg" | tr -d ' \n')" ] || msg="$name: docs"
cd "$layer"
# a git repo of its own inside the folder cannot travel inside this one: left out and named
nested="$(find "projects/$name" -mindepth 2 -name .git -prune -print | sed 's#/\.git$##')"
set -- "projects/$name" ":(exclude,icase)projects/$name/migration-backup"   # a kit update's backup: a local safety net
while IFS= read -r d; do [ -z "$d" ] || set -- "$@" ":(exclude)$d"; done <<EOF
$nested
EOF
if [ "$cloud" = 1 ]; then
  command -v iconv >/dev/null || die "iconv is missing: nothing done"
  tmpd="$(mktemp -d)"; trap 'rm -rf "$tmpd"' EXIT; trap 'exit 1' INT TERM HUP
  for _part in layer-git ignored inbound layer-move show had prefs meet wait save start; do . "$parts/$_part.sh"; done
  prefs_back; prefs_whole; settle "$@"
fi
# the layer: a repo of its own, nothing half done; on the computer, on main
if [ "$cloud" = 1 ]; then layer_ready any; else layer_ready; fi
branch="$lbranch"; remote="$lrem"
git remote get-url "$remote" >/dev/null 2>&1 || die "the personal layer has no remote $remote: nothing done"
if [ "$cloud" = 1 ]; then
  [ -z "$(git status --porcelain -- "projects/$name/cloud-session.json")" ] ||
    die "projects/$name/cloud-session.json changed here, and only the computer writes it (cloud.sh setup): put it back as it was, then run this again. Nothing done"
else
  private_remote
  # what is compared before pushing must come from the repo that was checked
  [ "$(git remote get-url "$remote")" = "$urls" ] || die "$remote fetches from one URL and pushes to another: nothing done"
fi

[ "$cloud" = 0 ] || plain_here "$@" ||
  die "$name's folder holds more than plain documents (above): from the cloud only those go up. Put those files right (a key or a settings file: out of the folder), then run this again. Nothing committed, nothing pushed"

# commit this project's folder only (the pathspec keeps anything else already staged out of it)
git add -A -- "$@"
git -c core.quotePath=false diff --cached --name-only --diff-filter=A -- "$@" | say_first
if git diff --cached --quiet -- "$@"; then committed=0; else git commit -q -m "$msg" -- "$@"; committed=1; fi
[ -z "$nested" ] || printf 'Not backed up (a git repo of its own inside the project folder):\n%s\n' "$(printf '%s\n' "$nested" | plain | capped)"
prefs=0; [ "$cloud" = 1 ] || prefs_commit
kept="$( [ $((committed + prefs)) = 0 ] || echo ' (what was committed stays here)')"
up_ref="refs/remotes/$remote/main"

if [ "$cloud" = 1 ]; then if [ "$start" = 1 ]; then begin; else save; fi; prefs_say; exit 0; fi

# on the computer: push main, fast-forward only, after saying what goes up
st=0; git ls-remote --exit-code "$remote" refs/heads/main >/dev/null 2>&1 || st=$?
[ $st = 0 ] || [ $st = 2 ] || die "could not reach $remote: nothing pushed$kept"
if [ $st = 2 ]; then   # first backup: the remote has no main yet
  git update-ref -d "$up_ref" 2>/dev/null || true
  ahead="$(git log --format='%h %s' main | plain)"
  printf 'First backup to %s (%s commits)\n' "$slug" "$(printf '%s\n' "$ahead" | grep -c .)"
  git push -q "$remote" refs/heads/main:refs/heads/main
  echo "✓ personal layer backed up"; exit 0
fi
git fetch -q "$remote" "+refs/heads/main:$up_ref" || die "could not reach $remote: nothing pushed$kept"
case "$(layer_position main "$up_ref")" in
  same) echo "✓ nothing to back up for $name"; exit 0 ;;
  unrelated) die "the layer's main shares no history with its remote's: look at it from your terminal. Nothing pushed$kept" ;;
  behind|apart) die "the layer's remote has commits this computer does not have: bring them in first with cloud.sh bring, which checks what came (from a cloud session or another computer), then run this again. Nothing pushed$kept" ;;
esac
ahead="$(git log --format='%h %s' "$up_ref..main" | plain)"
printf 'Backing up to %s:\n%s\n' "$slug" "$(printf '%s\n' "$ahead" | sed 's/^/  /')"
git push -q "$remote" refs/heads/main:refs/heads/main
echo "✓ personal layer backed up"

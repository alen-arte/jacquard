#!/bin/sh
# Jacquard personal-layer backup (core git.md › Personal layer backup): from a project repo, commits that project's
# folder in the personal layer and pushes the layer's main to its private remote. No git command has to reach into
# another repo (git -C, cd elsewhere, push to main stay denied); this script is the one allowed way, and it:
#   - refuses while the Away guard is on (nothing is pushed during a block; its closing runs this once the guard is off) and when the layer has an operation half done;
#   - commits only projects/<name>/ (what the layer ignores and a kit update's migration-backup/ stay out; other
#     projects' changes are left as they are, unnamed: each project sees only its own) and, on the computer, the
#     preferences every project loads, when they changed, in a commit of their own (prefs_commit). The layer's other
#     loose files are backed up by hand;
#   - pushes main fast-forward only, after listing what goes up; it never merges or rebases.
# On the computer: the layer is on main, and the remote is a private GitHub repo with no other collaborators; when the
# remote went ahead, it fetches and stops.
# In a cloud session (the layer is the second repo attached to it, on the session's own branch; no gh there): never
# a change to the project's cloud-session.json, which the computer writes; only this project's plain documents go to
# the layer's main (cloud/rule.sh › confined); when the layer's main moved since the session started, the session's
# own claude/… layer branch goes up instead (claude/layer-<name>-<commit> when the layer here is on another branch),
# with the same check, for the computer to bring (cloud.sh bring --layer).
# Usage (inside the project repo): personal-sync.sh ['message']   default message: "<name>: docs"
# Exit 0: backed up, or nothing to back up · 1: refused (nothing pushed) · 2: usage.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common-core.sh"   # die, plain, capped, local_folder, away_active; clears GIT_* paths
. "$here/common.sh"   # layer_project, layer_ready, private_remote
. "$here/cloud/rule.sh"   # confined, layer_position

# prefs_commit: run at the layer's top. preferences.md in a commit of its own when it changed, saying how many lines,
# never which. Left out, saying why: in the cloud; missing, blank or a link (an accident here would reach every
# session); removed or half merged in git. Whatever happens to it, the project's backup goes on. Sets prefs (1: committed).
prefs_commit() {
  prefs=0; _f=preferences.md; _no="⚠ $_f, which every project loads, was not backed up:"
  _fix="In the personal layer, from your terminal:"
  _s="$(git status --porcelain -- "$_f")" || { echo "$_no git could not read its state. $_fix git status"; return 0; }
  [ -n "$_s" ] || return 0
  if [ "$cloud" = 1 ]; then echo "$_no only the computer backs it up, so make this change there"; return 0; fi
  if [ -L "$_f" ]; then echo "$_no it is a link, and your latest text may be in the file it points to: put the file itself back"; return 0; fi
  if ! grep -q '[^[:space:]]' "$_f" 2>/dev/null; then
    _way="git checkout HEAD -- $_f brings back the last one; if you meant it, commit it there"
    # that step would lose a newer version git holds staged, and has nothing to bring back when none was committed
    { git rev-parse -q --verify "HEAD:$_f" >/dev/null && git diff --cached --quiet -- "$_f"; } || _way="git status, then settle it there: git may hold a version not backed up"
    echo "$_no it is missing or empty. $_fix $_way"; return 0
  fi
  case "$_s" in D*|U*|?U*|AA*) echo "$_no git has it removed or half merged. $_fix git status, then settle it there"; return 0 ;; esac
  if git add -- "$_f" 2>/dev/null && git commit -q -m "preferences: updated" -- "$_f" >/dev/null 2>&1; then
    prefs=1; _n="$(git show --numstat --format= HEAD -- "$_f" | awk '{ print "+" $1 " -" $2 }')"
    echo "Also backing up $_f, which every project loads, in its own commit ($_n lines)"
  elif [ -n "$(git status --porcelain -- "$_f")" ]; then   # else another project's backup took it meanwhile
    echo "$_no git could not commit it; the next backup tries again. If it repeats, this shows why. $_fix git commit -m 'preferences: updated' -- $_f"
  fi
}

[ $# -le 1 ] || { echo "usage: ${0##*/} ['message']" >&2; exit 2; }
cloud=0; [ "${CLAUDE_CODE_REMOTE:-}" != true ] || cloud=1
repo="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo: run this inside a Jacquard project"
cd "$repo"
local_folder
layer_project   # the link ends exactly at <layer>/projects/<name>
! away_active "$proj" || die "an Away block is running in this project: the backup waits for Present"

# the layer: a repo of its own, nothing half done; on the computer, on main
cd "$layer"
if [ "$cloud" = 1 ]; then layer_ready any; else layer_ready; fi
branch="$lbranch"; remote="$lrem"
git remote get-url "$remote" >/dev/null 2>&1 || die "the personal layer has no remote $remote: nothing done"
if [ "$cloud" = 1 ]; then
  command -v iconv >/dev/null || die "iconv is missing: nothing done"
  [ -z "$(git status --porcelain -- "projects/$name/cloud-session.json")" ] ||
    die "projects/$name/cloud-session.json changed here, and only the computer writes it (cloud.sh setup): put it back as it was, then run this again. Nothing done"
else
  private_remote
  # what is compared before pushing must come from the repo that was checked
  [ "$(git remote get-url "$remote")" = "$urls" ] || die "$remote fetches from one URL and pushes to another: nothing done"
fi

# commit this project's folder only (the pathspec keeps anything else already staged out of it)
msg="$(printf '%s\n' "${1:-}" | plain | cut -c1-200 | sed -n '1,20p')"
[ -n "$(printf '%s' "$msg" | tr -d ' \n')" ] || msg="$name: docs"
# a git repo of its own inside the folder cannot travel inside this one: left out and named
nested="$(find "projects/$name" -mindepth 2 -name .git -prune -print | sed 's#/\.git$##')"
set -- "projects/$name" ":(exclude,icase)projects/$name/migration-backup"   # a kit update's backup: a local safety net
while IFS= read -r d; do [ -z "$d" ] || set -- "$@" ":(exclude)$d"; done <<EOF
$nested
EOF
git add -A -- "$@"
# files backed up for the first time also reach every later cloud session: named, so real data can still be ignored
first="$(git -c core.quotePath=false diff --cached --name-only --diff-filter=A -- "$@" | plain)"
[ -z "$first" ] || printf 'Backed up for the first time (if one holds real data or names, ignore it in the layer and remove it):\n%s\n' \
  "$(printf '%s\n' "$first" | capped)"
if git diff --cached --quiet -- "$@"; then committed=0; else git commit -q -m "$msg" -- "$@"; committed=1; fi
[ -z "$nested" ] || printf 'Not backed up (a git repo of its own inside the project folder):\n%s\n' "$(printf '%s\n' "$nested" | plain | capped)"
prefs_commit
kept="$( [ $((committed + prefs)) = 0 ] || echo ' (what was committed stays here)')"
up="refs/remotes/$remote/main"

if [ "$cloud" = 1 ]; then
  git fetch -q "$remote" "+refs/heads/main:$up" 2>/dev/null || die "could not reach $remote: nothing pushed$kept"
  [ -n "$(git rev-list -n 1 "$up..HEAD")" ] || { echo "✓ nothing to back up for $name"; exit 0; }
  base="$(git merge-base "$up" HEAD)" || die "the layer here shares no history with its remote's main: nothing pushed$kept"
  confined "$base" HEAD "$name" ||
    die "the layer here holds changes besides $name's plain documents (above): from the cloud only those go up. Nothing pushed$kept"
  why="the layer's main moved since this session started"
  if [ "$(layer_position HEAD "$up")" = ahead ]; then
    printf "Backing up to the layer's main:\n%s\n" "$(git log --format='%h %s' "$up..HEAD" | plain | sed 's/^/  /')"
    git push -q "$remote" HEAD:refs/heads/main 2>/dev/null && { echo "✓ personal layer backed up"; exit 0; }
    why="could not send to the layer's main (its remote refused, or another session moved it just now)"
  fi
  # main cannot take it: the work goes up on a claude/ branch the computer brings
  case "$branch" in claude/*) lb="$branch" ;; *) lb="claude/layer-$name-$(git rev-parse --short=8 HEAD)" ;; esac
  git push -q "$remote" "HEAD:refs/heads/$lb" || die "could not back up to the layer's $lb either: nothing pushed$kept"
  echo "⚠ $why: backed up on the layer's $lb instead. On the computer: cloud.sh bring --layer $lb"
  exit 0
fi

# on the computer: push main, fast-forward only, after saying what goes up
st=0; git ls-remote --exit-code "$remote" refs/heads/main >/dev/null 2>&1 || st=$?
[ $st = 0 ] || [ $st = 2 ] || die "could not reach $remote: nothing pushed$kept"
if [ $st = 2 ]; then   # first backup: the remote has no main yet
  git update-ref -d "$up" 2>/dev/null || true
  ahead="$(git log --format='%h %s' main | plain)"
  printf 'First backup to %s (%s commits)\n' "$slug" "$(printf '%s\n' "$ahead" | grep -c .)"
  git push -q "$remote" refs/heads/main:refs/heads/main
  echo "✓ personal layer backed up"; exit 0
fi
git fetch -q "$remote" "+refs/heads/main:$up" || die "could not reach $remote: nothing pushed$kept"
case "$(layer_position main "$up")" in
  same) echo "✓ nothing to back up for $name"; exit 0 ;;
  unrelated) die "the layer's main shares no history with its remote's: look at it from your terminal. Nothing pushed$kept" ;;
  behind|apart) die "the layer's remote has commits this computer does not have: bring them in first with cloud.sh bring, which checks what came (from a cloud session or another computer), then run this again. Nothing pushed$kept" ;;
esac
ahead="$(git log --format='%h %s' "$up..main" | plain)"
printf 'Backing up to %s:\n%s\n' "$slug" "$(printf '%s\n' "$ahead" | sed 's/^/  /')"
git push -q "$remote" refs/heads/main:refs/heads/main
echo "✓ personal layer backed up"

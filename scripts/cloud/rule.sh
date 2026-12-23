# Jacquard cloud sync, sourced by cloud.sh and by personal-sync.sh: the one rule for what may come from the cloud into
# the personal layer, what is named before it does, and where the layer's main stands against its remote's
# (layer_position, crossed). Needs common-core.sh, common.sh (project_ok) and iconv.
tab="$(printf '\t')"

prefs_file=preferences.md; prefs_msg="preferences: updated"   # the preferences every project loads, at the layer's top
# marked: 0 when the text on stdin still holds two versions: one of the marks git leaves around them, at a line's start
marked() { grep -qE '^(<<<<<<<|>>>>>>>) '; }
# prefs_bad: the preferences' text on stdin: why it cannot be what every session loads, or nothing
prefs_bad() {
  _pt="$(cat)"
  if [ -z "$(printf '%s' "$_pt" | tr -d ' \t\r\n')" ]; then echo "it is blank"
  elif printf '%s\n' "$_pt" | marked; then echo "it still holds two versions, between <<<<<<< and >>>>>>>: write what should stay"; fi
}

# doc_problem <name inside a project folder>: why that name may not come from the cloud, or nothing.
# - unusual: a leading colon, a control character, a quote or a backslash (git quotes such names), a name that is not
#   valid UTF-8, or one plain would change (C1 controls, bidi overrides, in any locale);
# - a part that starts with a dot: internal marks (away/.away-active), and also .., .git, .gitignore, .gitattributes;
# - a kit update's backup (migration-backup/), made on the computer only;
# - secret_shape.
doc_problem() {
  case "$1" in :*|*[[:cntrl:]]*|*\"*|*\\*) echo "unusual file name"; return ;; esac
  printf '%s' "$1" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1 || { echo "unusual file name"; return; }
  [ "$(printf '%s' "$1" | plain)" = "$1" ] || { echo "unusual file name"; return; }
  case "$1" in .*|*/.*) echo "name starts with a dot"; return ;; esac
  case "$1" in migration-backup/*) echo "a kit update's backup"; return ;; esac
  ! secret_shape "$1" || echo "looks like settings or keys"
}

# A file shaped like settings, keys or credentials, in any case; never a markdown document, so a plan about
# credentials still comes. It also catches some ordinary files (a Keynote .key): they are named when refused.
secret_shape() {
  _b="$(printf '%s' "${1##*/}" | tr '[:upper:]' '[:lower:]')"
  case "$_b" in *.md) return 1 ;; esac
  case "$_b" in
    *settings*.json|*.pem|*.key|*.p12|*.pfx|*.jks|*.keystore|*.ppk|*.kdbx|id_rsa*|id_dsa*|id_ecdsa*|id_ed25519*) return 0 ;;
    *secret*|*credential*) return 0 ;;   # not *token*: design tokens are ordinary files
  esac
  return 1
}

# confine_problem <new mode> <path in the layer> [<project>] [<new blob>]: why that change may not come from the cloud,
# or nothing. Only a plain file (or its deletion) inside projects/<a project>/, <project>'s when named; never a
# project's cloud-session.json, which the computer writes (cloud.sh setup); a name doc_problem accepts. With no project
# named (the layer's main, where only prefs-push.sh and a computer's backup change them), also the preferences, unless
# deleted, blank or not a plain file.
confine_problem() {
  if [ "$2" = "$prefs_file" ] && [ -z "${3:-}" ]; then
    { [ "$1" = 100644 ] && [ -z "$(git cat-file blob "${4:-none}" 2>/dev/null | prefs_bad)" ]; } ||
      echo "deleted, blank, with two versions inside or not a plain file, and every project loads it"
    return
  fi
  case "$2" in projects/?*/?*) ;; *) echo "outside the project folders"; return ;; esac
  _r="${2#projects/}"; _pj="${_r%%/*}"; _r="${_r#*/}"
  project_ok "$_pj" || { echo "an unusual project folder"; return; }
  [ -z "${3:-}" ] || [ "$_pj" = "$3" ] || { echo "another project's folder"; return; }
  [ "$(lower "$_r")" != cloud-session.json ] || { echo "written on the computer only"; return; }   # any case: a disk may ignore it
  case "$1" in
    100644|000000) ;;
    120000) echo "a link"; return ;;
    160000) echo "a repository inside"; return ;;
    *) echo "not a plain file (executable or special)"; return ;;
  esac
  doc_problem "$_r"
}

# confined <base> <tip> [<project> [<pathspec>]]: run in the layer. 0 when every change from base to tip passes confine_problem;
# else prints each problem, plain and capped, and returns 1 (also when git cannot compare them).
confined() {
  _raw="$(git -c core.quotePath=false diff --raw --no-renames "$1" "$2" -- ${4:+"$4"} 2>/dev/null)" || { echo "  git could not compare them"; return 1; }
  printf '%s\n' "$_raw" | confined_raw "${3:-}"
}
# confined_raw [<project>]: confined, on changes as git diff --raw lists them, on stdin
confined_raw() {
  _bad="$(sed '/^$/d' | while IFS= read -r _l; do
    _m="${_l%%"$tab"*}"; _f="${_l#*"$tab"}"
    _o="$(printf '%s' "$_m" | cut -d' ' -f4)"; _m="$(printf '%s' "$_m" | cut -d' ' -f2)"
    _why="$(confine_problem "$_m" "$_f" "${1:-}" "$_o")"
    [ -z "$_why" ] || printf '%s: %s\n' "$_why" "$_f"
  done)"
  [ -n "$_bad" ] || return 0
  printf '%s\n' "$_bad" | plain | capped
  return 1
}

# layer_position <a> <b>: where commit a stands against b: same, behind (b holds a and more), ahead, apart (each has
# commits the other lacks) or unrelated (no history in common). The one reading of the layer's main against its
# remote's, for status, bring and the cloud's backup.
layer_position() {
  [ "$(git rev-parse "$1")" != "$(git rev-parse "$2")" ] || { echo same; return 0; }
  if git merge-base --is-ancestor "$1" "$2"; then echo behind
  elif git merge-base --is-ancestor "$2" "$1"; then echo ahead
  elif git merge-base "$1" "$2" >/dev/null 2>&1; then echo apart
  else echo unrelated; fi
}
# both_files <base> <a> <b>: the files changed both from base to a and from base to b, as git lists them, one per line
both_files() {
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$2" | sort > "$tmpd/ours"
  git -c core.quotePath=false diff --name-only --no-renames "$1" "$3" | sort > "$tmpd/theirs"
  comm -12 "$tmpd/ours" "$tmpd/theirs"
}
# crossed <a> <b>: a and b have a crossed history (several merge bases): a check that reads one base can miss what
# the merge brings
crossed() { [ "$(git merge-base --all "$1" "$2" | grep -c .)" != 1 ]; }

# layer_deleted <base> <tip>: run in the layer. One line counting the files deleted from base to tip; nothing when none.
layer_deleted() {
  _n="$(git diff --name-only --no-renames --diff-filter=D "$1" "$2" | grep -c . || true)"
  [ "$_n" = 0 ] || echo "$_n file(s) deleted in the cloud"
}

# layer_instructions <base> <tip>: run in the layer. The files from base to tip that every session loads or obeys: the
# preferences, a project's index, project file, Away profile, roles and Away briefs, a document that gains an @ import,
# a script. One line, plain; nothing when none.
layer_instructions() {
  { git -c core.quotePath=false diff --name-only "$1" "$2" \
      | grep -iE '^preferences\.md$|^projects/[^/]+/(index\.md|project\.md|away-profile\.md|roles/.*|away/brief[^/]*\.md)$|\.(sh|bash|zsh|py|js|mjs|cjs|ts)$' || true
    git -c core.quotePath=false diff --no-ext-diff --no-textconv --text -U0 "$1" "$2" -- '*.md' \
      | awk '/^\+\+\+ b\// { f = substr($0, 7); next } /^\+(.*[ \t])?@[^ \t]/ { print f }'
  } | plain | sort -u | tr '\n' ' '
}

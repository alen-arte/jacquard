# structure-check.sh part, sourced: rules on paths and file lists, and the table lookups. Functions only, no
# top-level code. Relies on the main file's set -f (lists of globs are passed unquoted) and reads its exempt,
# test_globs, separate and tab.

# in_list <path> <globs…>: a glob ending in / means everything under that folder
in_list() { _p="$1"; shift; for _g; do case "$_g" in */) _g="$_g*" ;; esac; case "$_p" in $_g) return 0 ;; esac; done; return 1; }
# apart <path>: the closest listed folder that runs separately holding it (the longest match), or "" for the rest
apart() { _best=""; for _g in $separate; do in_list "$1" "$_g" && [ ${#_g} -gt ${#_best} ] && _best="$_g"; done; printf '%s' "$_best"; }
has_ext() { _e="${1##*.}"; [ "$_e" != "$1" ] || return 1; case " $2 " in *" $_e "*) return 0 ;; esac; return 1; }
# filter <list> <extensions> [notests]: the listed files with one of the extensions that are not exempt
filter() {
  while IFS= read -r _f; do
    has_ext "$_f" "$2" || continue
    in_list "$_f" $exempt && continue
    [ "${3:-}" = notests ] && in_list "$_f" $test_globs && continue
    printf '%s\n' "$_f"
  done < "$1"
}
# inside <path>: a relative path that stays in the repo (paths come from git, which can store ".." entries)
inside() { case "$1" in "" | /* | .. | ../* | */../* | */..) return 1 ;; esac; return 0; }
# existing: the listed paths that are regular files in the repo, never through a symlink
existing() { while IFS= read -r _f; do inside "$_f" && [ -f "$_f" ] && [ ! -L "$_f" ] && printf '%s\n' "$_f"; done; }
# lookup <file> <key> <column>: the value in that column of the first line whose other column is <key>
lookup() { awk -F "$tab" -v k="$2" -v c="$3" '$(3 - c) == k { print $c; exit }' "$1"; }
# count_lines <list>: "<lines><TAB><file>" for each listed file
count_lines() { awk -v list="$1" 'BEGIN { while ((getline f < list) > 0) { n = 0; while ((getline l < f) > 0) n++; close(f); print n "\t" f } }'; }

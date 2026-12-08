# structure-check.sh part, sourced: reads project.md › Code limits. Functions only, no top-level code.
# Relies on the main file's set -f (values in backticks are globs, never expanded here).
# read_settings reads: project, root, HOME, tmp. It sets: warn, cap, exempt, tokens, repeat_names, separate, settings,
# and writes $tmp/limits (the section) and $tmp/raised (one "<cap><TAB><path>" line per raised cap).

# _s_ticks <key>: the values in backticks on the lines of the section that contain <key>
_s_ticks() { awk -v key="$1" 'index($0, key) { s = $0; while (match(s, /`[^`]+`/)) { printf "%s ", substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH) } }' "$tmp/limits"; }
# _s_paths <key>: its values in backticks, a leading ./ dropped (git paths have none)
_s_paths() { for _s_v in $(_s_ticks "$1"); do printf '%s ' "${_s_v#./}"; done; }

# Only the Code limits section counts; the path is shown without the home folder
read_settings() {
  case "$project" in "$root"/*) _s_shown="${project#"$root"/}" ;; "$HOME"/*) _s_shown="~/${project#"$HOME"/}" ;; *) _s_shown="$project" ;; esac
  settings="core defaults (no project.md)"
  : > "$tmp/raised"
  if [ -f "$project" ]; then
    awk '/^## / { on = ($0 ~ /^## Code limits/); next } on' "$project" > "$tmp/limits"
    settings="core defaults ($_s_shown has no Code limits section)"
  fi
  [ -s "$tmp/limits" ] || return 0
  settings="$_s_shown"
  _s_n="$(awk 'match($0, /warn at [0-9]+/) { print substr($0, RSTART + 8, RLENGTH - 8); exit }' "$tmp/limits")"; [ -n "$_s_n" ] && warn="$_s_n"
  _s_n="$(awk 'match($0, /cap at [0-9]+/) { print substr($0, RSTART + 7, RLENGTH - 7); exit }' "$tmp/limits")"; [ -n "$_s_n" ] && cap="$_s_n"
  exempt="$exempt $(_s_paths 'Files exempt')"
  awk 'index($0, "Raised caps") { s = $0; while (match(s, /`[^`]+`[ \t]+cap[ \t]+(at[ \t]+)?[0-9]+/)) { m = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
    p = m; sub(/^`/, "", p); sub(/`.*/, "", p); sub(/^\.\//, "", p); n = m; sub(/.*[^0-9]/, "", n); print n "\t" p } }' "$tmp/limits" > "$tmp/raised"
  tokens="$tokens $(_s_paths 'Where configuration, tokens and copy live')"
  repeat_names="$repeat_names $(_s_ticks 'Names that repeat by convention')"
  # a folder may be written without its closing /
  for _s_g in $(_s_paths 'Folders that run separately'); do case "$_s_g" in */ | *\*) ;; *) _s_g="$_s_g/" ;; esac; separate="$separate $_s_g"; done
  return 0
}

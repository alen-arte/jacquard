# Jacquard cloud sync, sourced by cloud.sh and, for spec and unquoted, by personal-sync.sh in the cloud: what this computer ignores, now and once a cloud branch has come in. git is
# asked in two stand-in folders built the same way, holding only folders and .gitignore files, never a link: sim-now
# (every .gitignore git reads here) and sim-then (the landing tree's, plus the ones here the bring leaves). So a name
# beyond a link here can still be checked, and a cloud .gitignore counts only where git would read it. ask_in is the
# one way to ask git in a stand-in. What cannot be checked goes to $tmpd/unchecked; no_unchecked refuses it (never
# accepted). State lives in $tmpd files, not variables: callers run these in $(...) and pipes; the one variable, _ic,
# is set by sim_now, which no_overwrite (the first check of every bring) runs in the caller's shell, before sim_then
# and unignores. Needs common-core.sh (plain, capped, lower), common.sh (capped_line), rule.sh (tab, crossed) and cloud.sh's tmpd.

# fold_case: lower case when this repo ignores case ($_ic, set by sim_now), so a .GitIgnore or a Sub/ folder is where
# a disk that ignores case puts it
fold_case() { if [ "${_ic:-}" = true ]; then tr 'A-Z' 'a-z'; else cat; fi; }
# spec <path>: the path as a pathspec taken as is, any case when this repo ignores case
spec() { if [ "${_ic:-}" = true ]; then printf ':(literal,icase)%s' "$1"; else printf ':(literal)%s' "$1"; fi; }
# odd_part <path>: a part git never writes (empty, ., .., .git in any case): a tree that holds one was not made by git
odd_part() { printf '/%s/' "$(lower "$1")" | grep -qE '/(\.|\.\.|\.git)?/'; }
# unquoted <name as git lists it>: the name; one git quotes for a " or a \ is read back; one it quotes for a control
# character cannot be: returns 1 (any \ left once each \\ and \" is taken out)
unquoted() {
  case "$1" in \"*) ;; *) printf '%s\n' "$1"; return 0 ;; esac
  _u="${1#\"}"; _u="${_u%\"}"
  if printf '%s' "$_u" | sed 's/\\[\\"]//g' | grep -q '\\'; then return 1; fi
  printf '%s\n' "$_u" | sed 's/\\\(["\\]\)/\1/g'
}
# names <what>: reads names as git lists them, prints each read back; one that cannot be goes to unchecked
names() { while IFS= read -r _n; do unquoted "$_n" || printf '%s that cannot be checked: %s\n' "$1" "$_n" >> "$tmpd/unchecked"; done; }
# local_names: reads this computer's names as git ls-files -z lists them, one per line out (a macOS Icon\r included);
# only a name with a line break, which no line can hold, cannot be checked
local_names() {
  _soh="$(printf '\001')"
  tr '\n\000' '\001\n' | while IFS= read -r _n; do
    case "$_n" in *"$_soh"*) echo "a name here with a line break, which cannot be checked" >> "$tmpd/unchecked" ;; *) printf '%s\n' "$_n" ;; esac
  done
}
# is_ignore_file [<field>]: the lines whose name (the whole line, or that tab-separated field) ends in .gitignore, any
# case when this repo ignores case; a name git quoted keeps its closing quote
is_ignore_file() { awk -F '\t' -v k="${1:-0}" -v ic="${_ic:-}" '{ b = $k; sub(/"$/, "", b); sub(/.*\//, "", b); if (ic == "true") b = tolower(b) } b == ".gitignore"'; }
# tree_entries <tree> [<path>]: "path<TAB>mode type object" for each file of that tree (or that one path)
tree_entries() {
  if [ -n "${2:-}" ]; then git -c core.quotePath=false ls-tree "$1" -- ":(literal)$2"; else git -c core.quotePath=false ls-tree -r "$1"; fi |
    awk -F '\t' '{ print $2 "\t" $1 }'
}

# ask_in <stand-in> <check-ignore options…>: git check-ignore on stdin's names, run in that stand-in with this repo's
# info/exclude, case setting and excludes file (a relative one read from this repo's top, as git reads it here)
ask_in() {
  _gd="$(git rev-parse --absolute-git-dir)"; _xf="$(git config core.excludesFile 2>/dev/null || true)"
  case "$_xf" in ""|/*|"~"*) ;; *) _xf="$(git rev-parse --show-toplevel)/$_xf" ;; esac
  _sim="$1"; shift
  if [ -n "$_xf" ]; then set -- -c "core.excludesFile=$_xf" check-ignore --no-index "$@"; else set -- check-ignore --no-index "$@"; fi
  ( cd "$_sim" && git --git-dir="$_gd" --work-tree="$_sim" "$@" )
}
# ignored_in <stand-in>: reads names; prints "ignored<TAB>name" for each one git ignores there and "unreadable<TAB>name"
# for each one it cannot check. check-ignore stops at the first name it cannot read, so then each is asked alone: one
# such name never leaves the rest unchecked. Names are folded for the question and given back as they came; a folder
# is asked without its last / (check-ignore takes secrets/ as ignored by secrets/*; the stand-in holds the folder).
ignored_in() {
  cat > "$tmpd/q-orig"; fold_case < "$tmpd/q-orig" | sed 's|/$||' > "$tmpd/q-fold"; _s=0
  sed 's|^|./|' "$tmpd/q-fold" | tr '\n' '\000' | ask_in "$1" --stdin -z > "$tmpd/q-out" 2>/dev/null || _s=$?
  if [ "$_s" -le 1 ]; then tr '\000' '\n' < "$tmpd/q-out" | sed 's|^\./||' | awk '{ print "ignored\t" $0 }'
  else
    while IFS= read -r _n; do
      _s=0; ask_in "$1" -q -- "./$_n" 2>/dev/null || _s=$?
      case "$_s" in 0) printf 'ignored\t%s\n' "$_n" ;; 1) ;; *) printf 'unreadable\t%s\n' "$_n" ;; esac
    done < "$tmpd/q-fold"
  fi > "$tmpd/q-res"
  paste "$tmpd/q-fold" "$tmpd/q-orig" | awk -F '\t' 'NR == FNR { o[$1] = o[$1] "\t" $2; next }
    { n = split(substr(o[$2], 2), a, "\t"); for (i = 1; i <= n; i++) print $1 "\t" a[i] }' - "$tmpd/q-res"
}

# put <stand-in> <path>: stdin into that path, folded, its folders made
put() { _q="$(printf '%s' "$2" | fold_case)"; mkdir -p "$1/$(dirname "$_q")" 2>/dev/null && cat > "$1/$_q" 2>/dev/null || true; }
# fresh <stand-in>: empty, with a folder for each folder ignored here
fresh() { rm -rf "$1"; mkdir -p "$1"; grep '/$' "$tmpd/entries" | fold_case | while IFS= read -r _d; do mkdir -p "$1/$_d" 2>/dev/null || true; done; }

# sim_now: what this computer ignores now ($tmpd/entries: ignored files, and a whole folder only when the folder itself
# is ignored; git also lists a folder whose files are all ignored: its files are listed instead), and $tmpd/sim-now,
# with every .gitignore git reads here: followed, new, or ignored (never one that is a link). Each entry must read as
# ignored there too: one that does not is something this check cannot see, and cannot be checked.
sim_now() {
  _ic="$(git config --bool core.ignorecase 2>/dev/null || true)"; : > "$tmpd/unchecked"
  git ls-files -z -o -i --exclude-standard --directory | local_names | while IFS= read -r _n; do
    case "$_n" in
      */) if git check-ignore -q --no-index -- "./${_n%/}" 2>/dev/null; then printf '%s\n' "$_n"
          else git ls-files -z -o -i --exclude-standard -- ":(literal)$_n" | local_names; fi ;;
      *) printf '%s\n' "$_n" ;;
    esac
  done > "$tmpd/entries"
  fresh "$tmpd/sim-now"
  { git ls-files -z -c -o --exclude-standard | local_names | is_ignore_file; is_ignore_file < "$tmpd/entries"; } | sort -u > "$tmpd/here-ign"
  while IFS= read -r _p; do
    if [ -f "$_p" ] && [ ! -L "$_p" ]; then put "$tmpd/sim-now" "$_p" < "$_p"
    elif [ ! -e "$_p" ] && git ls-files -t -- ":(literal)$_p" | grep -q '^S '; then
      git cat-file blob ":$_p" | put "$tmpd/sim-now" "$_p"   # skip-worktree (a sparse checkout): git reads the index's
    fi
  done < "$tmpd/here-ign"
  sort "$tmpd/entries" > "$tmpd/entries-s"
  ignored_in "$tmpd/sim-now" < "$tmpd/entries" > "$tmpd/res-now"
  awk -F '\t' '$1 == "ignored" { print $2 }' "$tmpd/res-now" | sort | comm -13 - "$tmpd/entries-s" |
    awk '{ print "ignored here, for a reason this check cannot see: " $0 }' >> "$tmpd/unchecked"
}

# landing_ignores <landing tree> [<tip>]: path, then mode type object, of each .gitignore once the bring is done. With
# tip (a merge) that landing could not work out (a git older than 2.38): each one as the merge takes it, the tip's when
# only the tip changed it; one both sides changed, or a crossed history, cannot be checked.
landing_ignores() {
  if [ -z "${2:-}" ] || [ ! -f "$tmpd/landing-guessed" ]; then tree_entries "$1" | is_ignore_file 1; return 0; fi
  ! crossed HEAD "$2" ||
    { echo "a crossed history (several merge bases): what it does to .gitignore files, only git 2.38 or newer checks" >> "$tmpd/unchecked"; return 0; }
  _lb="$(git merge-base HEAD "$2")"
  { tree_entries HEAD; tree_entries "$2"; } | is_ignore_file 1 | cut -f1 | names "a .gitignore from the cloud" | sort -u | while IFS= read -r _lp; do
    _lt=0; git diff --quiet "$_lb" "$2" -- ":(literal)$_lp" || _lt=1
    _lh=0; git diff --quiet "$_lb" HEAD -- ":(literal)$_lp" || _lh=1
    case "$_lt$_lh" in
      11) echo "$_lp, changed on both sides: what the merge makes of it, only git 2.38 or newer checks" >> "$tmpd/unchecked" ;;
      1?) tree_entries "$2" "$_lp" ;;
      *) tree_entries HEAD "$_lp" ;;
    esac
  done
}

# sim_then <landing tree> [<tip>]: $tmpd/sim-then, with the .gitignore files once the bring is done: the landing
# tree's (regular files only: git never reads one that is a link), and the ones here git does not follow, which stay
sim_then() {
  fresh "$tmpd/sim-then"; : > "$tmpd/placed"; : > "$tmpd/placed-paths"
  landing_ignores "$@" | while IFS="$tab" read -r _p _m; do
    _u="$(unquoted "$_p")" || { echo "a .gitignore from the cloud that cannot be checked: $_p" >> "$tmpd/unchecked"; continue; }
    if odd_part "$_u"; then echo "a .gitignore from the cloud at a path git never writes: $_u" >> "$tmpd/unchecked"; continue; fi
    if [ "${_ic:-}" = true ] && printf '%s' "$_u" | LC_ALL=C grep -q '[^ -~]'; then
      echo "a .gitignore from the cloud whose path has letters beyond ASCII, on a disk that ignores case: $_u" >> "$tmpd/unchecked"; continue; fi
    if grep -qxF -e "$_u" "$tmpd/conflicted" 2>/dev/null; then
      echo "$_u, changed on both sides in the same lines: bring it by hand, then look at git status for new files" >> "$tmpd/unchecked"; continue; fi
    _k="$(printf '%s' "$_u" | fold_case)"
    if grep -qxF -e "$_k" "$tmpd/placed"; then echo "two .gitignore files from the cloud that differ only in case: $_u" >> "$tmpd/unchecked"; continue; fi
    printf '%s\n' "$_k" >> "$tmpd/placed"
    set -- $_m
    case "$1" in
      100644|100755) git cat-file blob "$3" | put "$tmpd/sim-then" "$_u"; printf '%s\n' "$_u" >> "$tmpd/placed-paths" ;;
      *) echo "a .gitignore from the cloud that is a link or a repository (an older git reads through it): $_u" >> "$tmpd/unchecked" ;;
    esac
  done
  while IFS= read -r _p; do
    git cat-file -e "HEAD:$_p" 2>/dev/null && continue                                  # followed: the bring keeps or removes it
    grep -qxF -e "$(printf '%s' "$_p" | fold_case)" "$tmpd/placed" && continue          # the cloud brings one there: no_overwrite stops
    put "$tmpd/sim-then" "$_p" < "$_p"
  done < "$tmpd/here-ign"
}

# unignores <landing tree> [<tip>]: what this computer ignores now that it would no longer ignore once that tree comes
# in (with tip: by a merge), whatever rule ignores it here (a .gitignore, .git/info/exclude, the global excludes file)
# and whatever .gitignore changed: it would show as new, and the next git add would commit it. Each is named with the
# rule that lets it through, or "nothing ignores it there". One line, plain; nothing when none. After sim_now.
unignores() {
  [ -s "$tmpd/entries" ] || return 0
  sim_then "$@"
  ignored_in "$tmpd/sim-then" < "$tmpd/entries" > "$tmpd/res-then"
  awk -F '\t' '$1 == "ignored" { print $2 }' "$tmpd/res-then" | sort | comm -13 - "$tmpd/entries-s" > "$tmpd/loose"
  # a folder no longer ignored as a whole: its files, the ones no longer ignored there (secrets/* keeps them)
  grep -v '/$' "$tmpd/loose" > "$tmpd/freed" || true
  grep '/$' "$tmpd/loose" | while IFS= read -r _d; do git ls-files -z -o -- ":(literal)$_d" | local_names; done | sort > "$tmpd/inside"
  ignored_in "$tmpd/sim-then" < "$tmpd/inside" > "$tmpd/res-inside"
  awk -F '\t' '$1 == "ignored" { print $2 }' "$tmpd/res-inside" | sort | comm -13 - "$tmpd/inside" >> "$tmpd/freed"
  awk -F '\t' '$1 == "unreadable" { print "a name that cannot be checked: " $2 }' "$tmpd/res-then" "$tmpd/res-inside" >> "$tmpd/unchecked"
  : > "$tmpd/report"
  if [ -s "$tmpd/freed" ]; then
    # the stop is decided above; this only names the rule, and a name it leaves out still counts. -z: four fields a
    # name (source, line, pattern, name), none quoted
    fold_case < "$tmpd/freed" | sed 's|^|./|' | tr '\n' '\000' | { ask_in "$tmpd/sim-then" -v -n -z --stdin 2>/dev/null || true; } |
      tr '\000' '\n' | awk 'NR % 4 == 1 { f = $0 } NR % 4 == 3 { r = $0 } NR % 4 == 0 { n = $0; sub(/^\.\//, "", n)
        print n "\t" (r == "" ? "nothing ignores it there" : "let through by " f ": " r) }' > "$tmpd/rules"
    fold_case < "$tmpd/freed" > "$tmpd/freed-f"
    paste "$tmpd/freed" "$tmpd/freed-f" |
      awk -F '\t' 'NR == FNR { r[$1] = $2; next } { print $1 " (" ($2 in r ? r[$2] : "rule not named") ")" }' "$tmpd/rules" - > "$tmpd/report"
  fi
  attr_check "$1" >> "$tmpd/report"
  [ -s "$tmpd/report" ] || return 0
  plain < "$tmpd/report" | capped_line
}

# attr_check <landing tree>: when the bring changes a .gitattributes, whether it changes how git reads a .gitignore
# (an encoding, a filter, ident): the stand-ins hold the bytes, not what git would make of them, so that cannot be
# checked. A git older than 2.40 cannot read attributes from a tree: said, for the user's yes (exit 3).
attr_check() {
  git -c core.quotePath=false diff --name-only --no-renames HEAD "$1" | awk '{ b = tolower($0); sub(/"$/, "", b); sub(/.*\//, "", b) } b == ".gitattributes"' | grep -q . || return 0
  [ -s "$tmpd/placed-paths" ] || return 0
  _s=0; git check-attr --source="$1" --stdin working-tree-encoding filter ident < "$tmpd/placed-paths" > "$tmpd/attrs" 2>/dev/null || _s=$?
  if [ "$_s" != 0 ]; then echo "every .gitignore (a .gitattributes changed: whether it changes how they are read, only git 2.40 or newer checks)"; return 0; fi
  awk '{ n = split($0, p, ": "); v = p[n]; a = p[n - 1] } v != "unspecified" && v != "unset" { print "a .gitattributes from the cloud changes how git reads a .gitignore (" $0 ")" }' "$tmpd/attrs" >> "$tmpd/unchecked"
}

# no_unchecked <what comes>: 0 when every check could be made; else names what could not and returns 1 (never accepted)
no_unchecked() {
  [ -s "$tmpd/unchecked" ] || return 0
  { printf '✗ %s: some of it cannot be checked here, so it does not come:\n' "$1"; sort -u "$tmpd/unchecked" | plain | capped
    echo "This stop cannot be accepted: accept-runs does not take it."; } >&2
  return 1
}

# Jacquard cloud sync, sourced by cloud.sh: what this computer ignores, now and once a cloud branch has come in. git is
# asked in two stand-in folders built the same way, holding only folders and .gitignore files, never a link: sim-now
# (every .gitignore git reads here) and sim-then (the landing tree's, plus the ones here the bring leaves). So a name
# beyond a link here can still be checked, and a cloud .gitignore counts only where git would read it. unignores names
# what would stop being ignored; ignored_in is the one way the inbound checks ask git. What cannot be checked goes to
# $tmpd/unchecked, and no_unchecked refuses it (never accepted). Needs common.sh (plain, capped), rule.sh's tab,
# inbound.sh's spec, bring.sh's safe_git and cloud.sh's tmpd.

# fold_case: lower case when this repo ignores case ($_ic, set by ignore_entries), so a .GitIgnore or a Sub/ folder is
# where a disk that ignores case puts it
fold_case() { if [ "${_ic:-}" = true ]; then tr 'A-Z' 'a-z'; else cat; fi; }
# odd_part <path>: a part git never writes (empty, ., .., .git in any case): a tree that holds one was not made by git
odd_part() { printf '/%s/' "$1" | tr 'A-Z' 'a-z' | grep -qE '/(\.|\.\.|\.git)?/'; }
# unquoted <name as git lists it>: the name; one git quotes for a " or a \ is read back; one it quotes for a control
# character cannot be: returns 1
unquoted() {
  case "$1" in \"*) ;; *) printf '%s\n' "$1"; return 0 ;; esac
  _u="${1#\"}"; _u="${_u%\"}"
  if printf '%s' "$_u" | grep -q '\\[^"\\]'; then return 1; fi
  printf '%s\n' "$_u" | sed 's/\\\(["\\]\)/\1/g'
}
# names <what>: reads names as git lists them, prints each read back; one that cannot be goes to unchecked
names() { while IFS= read -r _n; do unquoted "$_n" || printf '%s that cannot be checked: %s\n' "$1" "$_n" >> "$tmpd/unchecked"; done; }

# ignored_by [<git options>…]: reads names, one per line; prints "ignored<TAB>name" for each one git ignores and
# "unreadable<TAB>name" for each one it cannot check. git check-ignore stops at the first name it cannot read, so then
# each is checked alone: one such name never leaves the rest unchecked. ./ keeps a leading colon from reading as magic.
ignored_by() {
  cat > "$tmpd/ci-in"; _s=0
  sed 's|^|./|' "$tmpd/ci-in" | tr '\n' '\000' | git "$@" check-ignore --no-index --stdin -z > "$tmpd/ci-out" 2>/dev/null || _s=$?
  if [ "$_s" -le 1 ]; then tr '\000' '\n' < "$tmpd/ci-out" | sed 's|^\./||' | awk '{ print "ignored\t" $0 }'; return 0; fi
  while IFS= read -r _n; do
    _s=0; git "$@" check-ignore --no-index -q -- "./$_n" 2>/dev/null || _s=$?
    case "$_s" in 0) printf 'ignored\t%s\n' "$_n" ;; 1) ;; *) printf 'unreadable\t%s\n' "$_n" ;; esac
  done < "$tmpd/ci-in"
}

# ignored_in <stand-in>: ignored_by in that stand-in, with this repo's info/exclude, excludes file and case setting;
# names folded for the question, given back as they came. A folder is asked without its last / (check-ignore takes
# secrets/ as ignored by secrets/*; the stand-in holds the folder, so git reads it as one)
ignored_in() {
  _gd="$(git rev-parse --absolute-git-dir)"
  cat > "$tmpd/q-orig"; fold_case < "$tmpd/q-orig" | sed 's|/$||' > "$tmpd/q-fold"
  ( cd "$1" && ignored_by --git-dir="$_gd" --work-tree="$1" < "$tmpd/q-fold" ) > "$tmpd/q-res"
  paste "$tmpd/q-fold" "$tmpd/q-orig" | awk -F '\t' 'NR == FNR { o[$1] = o[$1] "\t" $2; next }
    { n = split(substr(o[$2], 2), a, "\t"); for (i = 1; i <= n; i++) print $1 "\t" a[i] }' - "$tmpd/q-res"
}

# ignore_entries: what this computer ignores now ($tmpd/entries): ignored files, and a whole folder only when the
# folder itself is ignored (git lists a folder whose files are all ignored too: its files are listed instead)
ignore_entries() {
  _ic="$(git config --bool core.ignorecase 2>/dev/null || true)"
  git -c core.quotePath=false ls-files -o -i --exclude-standard --directory | names "an ignored name here" | while IFS= read -r _n; do
    case "$_n" in
      */) if git check-ignore -q --no-index -- "./${_n%/}" 2>/dev/null; then printf '%s\n' "$_n"
          else git -c core.quotePath=false ls-files -o -i --exclude-standard -- "./$_n" | names "an ignored name here"; fi ;;
      *) printf '%s\n' "$_n" ;;
    esac
  done > "$tmpd/entries"
}

# put <stand-in> <path>: stdin into that path, folded, its folders made
put() { _q="$(printf '%s' "$2" | fold_case)"; mkdir -p "$1/$(dirname "$_q")" 2>/dev/null && cat > "$1/$_q" 2>/dev/null || true; }
# fresh <stand-in>: empty, with a folder for each folder ignored here
fresh() { rm -rf "$1"; mkdir -p "$1"; grep '/$' "$tmpd/entries" | fold_case | while IFS= read -r _d; do mkdir -p "$1/$_d" 2>/dev/null || true; done; }
# is_ignore_file: the names (one per line) whose last part is .gitignore (any case when this repo ignores case)
is_ignore_file() { awk -v ic="${_ic:-}" '{ b = $0; sub(/.*\//, "", b); if (ic == "true") b = tolower(b) } b == ".gitignore"'; }

# sim_now: $tmpd/sim-now, with every .gitignore git reads here: followed, new, or ignored (never one that is a link)
sim_now() {
  ignore_entries; fresh "$tmpd/sim-now"
  { git -c core.quotePath=false ls-files -c -o --exclude-standard | names "a name here"; cat "$tmpd/entries"; } | is_ignore_file | sort -u > "$tmpd/here-ign"
  while IFS= read -r _p; do
    if [ -f "$_p" ] && [ ! -L "$_p" ]; then put "$tmpd/sim-now" "$_p" < "$_p"; fi
  done < "$tmpd/here-ign"
}

# landing_ignores <landing tree> [<tip>]: mode, object and path of each .gitignore once the bring is done. With tip (a
# merge) and a git older than 2.38, which cannot work a merge out: each one as the merge takes it, the tip's when only
# the tip changed it; one both sides changed, or a crossed history, cannot be checked.
landing_ignores() {
  if [ -z "${2:-}" ] || git merge-base --is-ancestor HEAD "$2" || git merge-tree --write-tree HEAD HEAD >/dev/null 2>&1; then
    git -c core.quotePath=false ls-tree -r "$1" | awk -F '\t' '{ print $2 "\t" $1 }' | is_tree_ignore; return 0
  fi
  [ "$(git merge-base --all HEAD "$2" | grep -c .)" = 1 ] ||
    { echo "a crossed history (several merge bases): what it does to .gitignore files, only git 2.38 or newer checks" >> "$tmpd/unchecked"; return 0; }
  _base="$(git merge-base HEAD "$2")"
  { git -c core.quotePath=false ls-tree -r --name-only HEAD; git -c core.quotePath=false ls-tree -r --name-only "$2"; } |
    names "a .gitignore from the cloud" | is_ignore_file | sort -u | while IFS= read -r _p; do
    _t=0; git diff --quiet "$_base" "$2" -- "$(spec "$_p")" || _t=1
    _h=0; git diff --quiet "$_base" HEAD -- "$(spec "$_p")" || _h=1
    case "$_t$_h" in
      11) echo "$_p, changed on both sides: what the merge makes of it, only git 2.38 or newer checks" >> "$tmpd/unchecked" ;;
      1?) git -c core.quotePath=false ls-tree "$2" -- "$(spec "$_p")" | awk -F '\t' '{ print $2 "\t" $1 }' ;;
      *) git -c core.quotePath=false ls-tree HEAD -- "$(spec "$_p")" | awk -F '\t' '{ print $2 "\t" $1 }' ;;
    esac
  done
}
# is_tree_ignore: keeps the "path<TAB>mode type object" lines of .gitignore files
is_tree_ignore() { awk -F '\t' -v ic="${_ic:-}" '{ b = $1; sub(/.*\//, "", b); if (ic == "true") b = tolower(b) } b == ".gitignore"'; }

# sim_then <landing tree> [<tip>]: $tmpd/sim-then, with the .gitignore files once the bring is done: the landing
# tree's (regular files only: git never reads one that is a link), and the ones here git does not follow, which stay
sim_then() {
  fresh "$tmpd/sim-then"; : > "$tmpd/placed"
  landing_ignores "$@" | while IFS="$tab" read -r _p _m; do
    _u="$(unquoted "$_p")" || { echo "a .gitignore from the cloud that cannot be checked: $_p" >> "$tmpd/unchecked"; continue; }
    if odd_part "$_u"; then echo "a .gitignore from the cloud at a path git never writes: $_u" >> "$tmpd/unchecked"; continue; fi
    _k="$(printf '%s' "$_u" | fold_case)"
    if grep -qxF "$_k" "$tmpd/placed"; then echo "two .gitignore files from the cloud that differ only in case: $_u" >> "$tmpd/unchecked"; continue; fi
    printf '%s\n' "$_k" >> "$tmpd/placed"
    set -- $_m
    case "$1" in 100644|100755) git cat-file blob "$3" | put "$tmpd/sim-then" "$_u" ;; esac
  done
  while IFS= read -r _p; do
    git cat-file -e "HEAD:$_p" 2>/dev/null && continue                       # followed: the bring keeps or removes it
    printf '%s' "$_p" | fold_case | grep -qxF -f - "$tmpd/placed" && continue     # the cloud brings one there: no_overwrite stops
    put "$tmpd/sim-then" "$_p" < "$_p"
  done < "$tmpd/here-ign"
}

# unignores <landing tree> [<tip>]: what this computer ignores now that it would no longer ignore once that tree comes
# in (with tip: by a merge), whatever rule ignores it here (a .gitignore, .git/info/exclude, the global excludes file)
# and whatever .gitignore changed: it would show as new, and the next git add would commit it. Each is named with the
# rule that lets it through, or "nothing ignores it there". One line, plain; nothing when none.
unignores() {
  sim_now; [ -s "$tmpd/entries" ] || return 0
  sim_then "$@"
  ignored_in "$tmpd/sim-now" < "$tmpd/entries" > "$tmpd/res-now"
  ignored_in "$tmpd/sim-then" < "$tmpd/entries" > "$tmpd/res-then"
  awk -F '\t' '$1 == "unreadable" { print "a name that cannot be checked: " $2 }' "$tmpd/res-now" "$tmpd/res-then" >> "$tmpd/unchecked"
  awk -F '\t' '$1 == "ignored" { print $2 }' "$tmpd/res-then" | sort > "$tmpd/still"
  awk -F '\t' '$1 == "ignored" { print $2 }' "$tmpd/res-now" | sort | comm -23 - "$tmpd/still" > "$tmpd/loose"
  # a folder no longer ignored as a whole: its files, the ones no longer ignored there (secrets/** keeps them)
  grep -v '/$' "$tmpd/loose" > "$tmpd/freed" || true
  grep '/$' "$tmpd/loose" | while IFS= read -r _d; do git -c core.quotePath=false ls-files -o -- "./$_d" | names "an ignored name here"; done > "$tmpd/inside"
  ignored_in "$tmpd/sim-then" < "$tmpd/inside" > "$tmpd/res-inside"
  awk -F '\t' '$1 == "unreadable" { print "a name that cannot be checked: " $2 }' "$tmpd/res-inside" >> "$tmpd/unchecked"
  sort "$tmpd/inside" > "$tmpd/inside-s"
  awk -F '\t' '$1 == "ignored" { print $2 }' "$tmpd/res-inside" | sort | comm -13 - "$tmpd/inside-s" >> "$tmpd/freed"
  [ -s "$tmpd/freed" ] || return 0
  _gd="$(git rev-parse --absolute-git-dir)"
  fold_case < "$tmpd/freed" | sed 's|^|./|' |
    ( cd "$tmpd/sim-then" && git --git-dir="$_gd" --work-tree="$tmpd/sim-then" check-ignore --no-index -v -n --stdin 2>/dev/null || true ) |
    awk -F '\t' '{ n = $2; sub(/^\.\//, "", n); r = $1; sub(/^[^:]*:[0-9]*:/, "", r); f = $1; sub(/:.*/, "", f)
      if (r == "") print n " (nothing ignores it there)"; else print n " (let through by " f ": " r ")" }' |
    plain | capped 5 | sed 's/^  //' | tr '\n' ' ' | sed 's/ $//'
}

# no_unchecked <what comes>: 0 when every check could be made; else names what could not and returns 1 (never accepted)
no_unchecked() {
  [ -s "$tmpd/unchecked" ] || return 0
  { printf '✗ %s: some of it cannot be checked here, so it does not come:\n' "$1"; sort -u "$tmpd/unchecked" | plain | capped
    echo "This stop cannot be accepted: accept-runs does not take it."; } >&2
  return 1
}

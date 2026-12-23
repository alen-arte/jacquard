# Jacquard cloud sync, sourced by personal-sync.sh in a cloud session: what the layer's main already had of some work,
# maybe under other commit ids (a computer copies its commits when it puts them on top), and what it did with it since.
# Joining that work again can bring back text deleted there; skipping it can lose work nobody has. Needs rule.sh
# (crossed), ignored.sh (unquoted), layer-git.sh and tmpd.

blob_at() { git rev-parse -q --verify "$1:$2" || printf '%040d\n' 0; }   # <commit> <file>: its content there, zeros when it is not

# still_there <commit> <into>: 0 when all that commit changed is in <into> as it is now: joined again, file by file, it
# changes nothing. By merging, never by looking for the text: the same line may be elsewhere in the file. What cannot
# be compared counts as not there
still_there() {
  git -c core.quotePath=false diff --name-only --no-renames "$1^" "$1" > "$tmpd/changed" 2>/dev/null || return 1
  while IFS= read -r _cf; do
    _cf="$(unquoted "$_cf")" || return 1
    [ "$(blob_at "$1" "$_cf")" != "$(blob_at "$2" "$_cf")" ] || continue
    git cat-file blob "$2:$_cf" > "$tmpd/today" 2>/dev/null && git cat-file blob "$1^:$_cf" > "$tmpd/before" 2>/dev/null &&
      git cat-file blob "$1:$_cf" > "$tmpd/after" 2>/dev/null || return 1
    git merge-file -p "$tmpd/today" "$tmpd/before" "$tmpd/after" > "$tmpd/again" 2>/dev/null && cmp -s "$tmpd/again" "$tmpd/today" || return 1
  done < "$tmpd/changed"
}

# chosen <into> <tip>: 0 when somebody chose something in a merge that only tip has: its result is not what git makes alone
chosen() {
  for _m in $(git rev-list --merges "$1..$2"); do
    _alone="$(layer_git merge-tree --write-tree "$_m^1" "$_m^2" 2>/dev/null | sed -n 1p)"
    [ "$_alone" = "$(git rev-parse "$_m^{tree}")" ] || return 0
  done
  return 1
}

# copied <base> <into> <tip>: how much of what tip adds the history of <into> already had since <base>: all; seen (all of
# it, but somebody chose in a merge, so a decision may be missing: say it); some; or none. By change, commit by
# commit, then by each file as tip leaves it. A file both leave the same, or tip as it was at base, brings nothing and
# does not count. With a crossed history (what tip did is read from every base) never all or seen: git has to join it
copied() {
  _crossed=0; ! crossed "$2" "$3" || _crossed=1
  _merges="$(git rev-list -n 1 --merges "$2..$3")"
  git cherry "$2" "$3" > "$tmpd/cherry" || { echo some; return 0; }
  if [ "$_crossed" = 0 ] && [ -z "$_merges" ] && ! grep -q '^+' "$tmpd/cherry"; then echo all; return 0; fi
  _had=0; _new=0
  while read -r _sign _c; do
    [ "$_sign" != - ] || still_there "$_c" "$2" || { _had=1; break; }
  done < "$tmpd/cherry"
  { git -c core.quotePath=false log --no-merges --format= --name-only --no-renames "$2..$3"
    [ -z "$_merges" ] || for _mb in $(git merge-base --all "$2" "$3"); do git -c core.quotePath=false diff --name-only --no-renames "$_mb" "$3"; done; } | sort -u | sed '/^$/d' > "$tmpd/adds"
  while IFS= read -r _f; do
    _f="$(unquoted "$_f")" || { _new=1; continue; }
    _blob="$(blob_at "$3" "$_f")"
    [ "$_blob" != "$(blob_at "$2" "$_f")" ] || continue
    [ "$_crossed" = 1 ] || [ "$_blob" != "$(blob_at "$1" "$_f")" ] || continue
    if git log -m --format= --raw --no-renames --no-abbrev "$3..$2" -- ":(literal)$_f" | awk -v b="$_blob" '$4 == b { f = 1 } END { exit !f }'
    then _had=1; else _new=1; fi
  done < "$tmpd/adds"
  if [ "$_new$_crossed" != 00 ]; then if [ "$_had" = 1 ]; then echo some; else echo none; fi
  elif chosen "$2" "$3"; then echo seen
  else echo all; fi
}

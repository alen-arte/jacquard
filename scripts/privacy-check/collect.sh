# Part of privacy-check.sh, sourced: gathers what would be published, as labelled lines in $out, one function per
# mode (collect_files, collect_staged, collect_objects); each sets what (the summary's count). Needs read.sh; reads
# $ids (objects mode); LICENSE's copyright lines go to $tmp/copyright. The files it shares: privacy-check.sh, "State".

# Added lines of a patch, labelled: only inside hunks, so a line whose text starts with "++ " is kept.
# The top-level LICENSE's added copyright lines go to the copyright stream (exempt from terms only).
# A copyright line is exempt only when it is just years and a holder name (no address, number or email).
holder_re='^Copyright ([(][cC][)] )?[0-9][0-9, -]* [^0-9,@+<>/:]+$'
added() { LC_ALL=C L="$1" awk -v cr="$tmp/copyright" -v re="$holder_re" '
  /^diff --git /{ h = 0; lic = ($0 == "diff --git a/LICENSE b/LICENSE"); next }
  /^@@/{ h = 1; next }
  h && /^\+/{ gsub(/\000/, ""); t = substr($0, 2)
               if (lic && t ~ re && length(t) <= 100) print ENVIRON["L"] "(copyright) " t >> cr; else print ENVIRON["L"] t }'; }
emit_file() { # path as listed by git
  local f="$1"
  printf '%s: (path)\n' "$f" | label "" >> "$out"
  if [ -L "$f" ]; then printf '(link to) %s\n' "$(readlink -- "$f")" | label "$f: " >> "$out"; return; fi
  [ -f "$f" ] || return 0
  [ -r "$f" ] || fail "cannot read $f"
  if [ "$f" = LICENSE ]; then # its copyright lines are exempt from terms (kept for patterns); the rest is checked
    LC_ALL=C awk -v re="$holder_re" '$0 ~ re && length($0) <= 100' "$f" | label "LICENSE: (copyright) " >> "$tmp/copyright"
    LC_ALL=C awk -v re="$holder_re" '!($0 ~ re && length($0) <= 100)' "$f" > "$tmp/license"; inspect "$tmp/license" "$f"
  else
    inspect "$f" "$f" "" "$f"
  fi
}
# What git calls binary is left out of the patch (its raw bytes would only add noise) and read whole here.
emit_blobs() { # label, then numstat -z records on stdin; every added or changed blob is inspected; rev in $blob_rev
  local lbl="$1" rec p kind
  while IFS= read -r -d '' rec; do
    p="${rec#*	}"; p="${p#*	}"
    case "$rec" in "-	-	"*) kind=whole ;; *) kind=blob ;; esac
    git cat-file blob "$blob_rev:$p" > "$tmp/blob" || fail "cannot read $p"
    inspect "$tmp/blob" "$lbl$p" "$kind" "$p"
  done
}
emit_commit() { # commit id
  local c="$1"
  git log -1 --format="(identity) %an <%ae> | %cn <%ce>%n%B" "$c" | label "commit $c: " >> "$out" || fail "cannot read commit $c"
  git diff-tree -m -r --root --no-commit-id --name-only -z "$c" | tr '\0' '\n' | label "commit $c: (path) " >> "$out" || fail "cannot list paths of $c"
  git show -m --format= --root --no-renames --no-textconv --no-ext-diff --src-prefix=a/ --dst-prefix=b/ -p "$c" | added "commit $c: " >> "$out" || fail "cannot read changes of $c"
  blob_rev="$c"
  git diff-tree -m -r --root --no-commit-id --no-renames --no-textconv --no-ext-diff --diff-filter=d --numstat -z "$c" > "$tmp/numstat" || fail "cannot list changes of $c"
  emit_blobs "commit $c: " < "$tmp/numstat"
}

# Files in the working tree: tracked plus untracked-not-ignored (outside git, every file but .git's).
collect_files() {
  local listed scanned f
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git ls-files -z --cached --others --exclude-standard > "$tmp/list" || fail "cannot list files"
  else
    find . -type f -not -path './.git/*' -print0 > "$tmp/list" || fail "cannot list files"
  fi
  listed=$(( $(tr -cd '\0' < "$tmp/list" | wc -c) ))
  while IFS= read -r -d '' f; do emit_file "${f#./}"; done < "$tmp/list"
  scanned=$(grep -a -c ': (path)$' "$out")
  [ "$scanned" -ge "$listed" ] || fail "listed $listed files but scanned $scanned"
  what="$listed files"
}
# What the next commit would record: identity, paths, added lines, and every added or changed blob.
collect_staged() {
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "not a git repository"
  { git var GIT_AUTHOR_IDENT && git var GIT_COMMITTER_IDENT; } | sed -E 's/ [0-9]+ [+-][0-9]{4}$//' | label "staged: (identity) " >> "$out" || fail "cannot read identity"
  git diff --cached --name-only -z | tr '\0' '\n' | label "staged: (path) " >> "$out" || fail "cannot list staged paths"
  git diff --cached --no-renames --no-textconv --no-ext-diff --src-prefix=a/ --dst-prefix=b/ -p | added "staged: " >> "$out" || fail "cannot read staged changes"
  blob_rev=":0"
  git diff --cached --no-renames --no-textconv --no-ext-diff --diff-filter=d --numstat -z > "$tmp/numstat" || fail "cannot list staged changes"
  emit_blobs "staged: " < "$tmp/numstat"
  what="staged changes"
}
# What would be published: each object id in $ids, a commit or a tag.
collect_objects() {
  local n=0 id
  for id in $ids; do
    case "$(git cat-file -t "$id" 2>/dev/null)" in
      commit) emit_commit "$id" ;;
      tag) git cat-file -p "$id" | label "tag $id: " >> "$out" || fail "cannot read tag $id"
           [ "$(git cat-file -t "$id^{}" 2>/dev/null)" = commit ] || fail "tag $id does not point to a commit" ;;
      *) fail "object $id is not a commit or a tag" ;;
    esac
    n=$((n+1))
  done
  what="$n objects"
}

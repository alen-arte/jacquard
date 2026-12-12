# Part of privacy-check.sh, sourced: compares what was gathered with the terms and patterns, and reports findings.
# Needs the caller's fail, tmp, out, terms_file and thresholds (short_term_max, bin_term_min); reads every stream;
# sets nterms (load_terms) and found (match_all). The files it shares: privacy-check.sh, "State".

# setup_fold: defines fold_ascii, which folds UTF-8 to ASCII (accents dropped); stops when this system cannot fold.
setup_fold() {
  fold_ascii() { iconv -f UTF-8 -t ASCII//TRANSLIT -c 2>/dev/null; }
  # Some iconv builds (macOS) write é as 'e: then drop those marks after folding, on both sides alike.
  case "$(printf 'P\303\251rez\n' | fold_ascii)" in
    Perez) ;;
    *[\'\`^\"~]*) fold_ascii() { iconv -f UTF-8 -t ASCII//TRANSLIT -c 2>/dev/null | tr -d "'\`^\"~"; } ;;
    *) fail "accents cannot be folded here (no UTF-8 locale for iconv)" ;;
  esac
}
# load_terms: the terms file into $tmp/terms (and folded, terms.f), $tmp/allow (identities) and $tmp/binok (binaries).
load_terms() {
  local a ok la t lt
  # Terms: strip BOM, CR, surrounding spaces, comments and blank lines; a last line without newline counts.
  [ -f "$terms_file" ] && [ -r "$terms_file" ] || fail "no readable terms file at $terms_file"
  sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -- "$terms_file" \
    | grep -v -e '^$' -e '^#' > "$tmp/raw" || fail "the terms file has no terms"
  grep -v '^[!=]' "$tmp/raw" | awk '!seen[tolower($0)]++' > "$tmp/terms" || fail "the terms file has no terms"
  fold_ascii < "$tmp/terms" > "$tmp/terms.f"
  grep '^!' "$tmp/raw" | cut -c2- | fold_ascii > "$tmp/allow" || true
  # Reviewed binaries: "=<id> <path>", a git blob id (SHA-1 or SHA-256) and a path relative to the repo.
  grep '^=' "$tmp/raw" | cut -c2- > "$tmp/binok" || true
  [ "$(grep -v -c -E '^([0-9a-f]{40}|[0-9a-f]{64}) [^ ].*$' "$tmp/binok")" = 0 ] || fail "an exception line (=...) must be =<id> <path>, with the id from git hash-object <path>"
  nterms=$(( $(wc -l < "$tmp/terms") ))
  # An allow line must be a full identity, "Name <user@host>", and contain one of the terms.
  while IFS= read -r a; do
    printf '%s\n' "$a" | grep -q -E '^[^ <>][^<>]* <[^<>@ ]+@[^<>@ ]+\.[^<>@ ]+>$' || fail "an allow line (!...) must be a full identity: !Name <user@host>"
    ok=0; la=$(printf '%s' "$a" | tr '[:upper:]' '[:lower:]')
    while IFS= read -r t; do
      lt=$(printf '%s' "$t" | tr '[:upper:]' '[:lower:]')
      case "$la" in *"$lt"*) [ "${#la}" -gt "${#lt}" ] && ok=1 ;; esac
    done < "$tmp/terms.f"
    [ "$ok" -eq 1 ] || fail "an allow line (!...) must contain one of your terms"
  done < "$tmp/allow"
}

# Shapes of personal data that need no term: home folders, Windows and WSL paths, artifact links, emails.
patterns=(
  '/home/[A-Za-z0-9_.-]+'
  '/Users/[A-Za-z0-9_.-]+'
  '[A-Za-z]:\\+Users\\+'
  'wsl(\.localhost|\$)'
  'claude\.ai/(code/)?artifact/[A-Za-z0-9-]+'
  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
)
# finding <title> <lines>: one block of the report (its first 20 lines, each cut at 300 characters).
finding() { echo "✗ $1"; printf '%s\n' "$2" | head -20 | cut -c1-300 | sed 's/^/    /'; found=1; }
# scan_stream <name>: folds $tmp/kept.<name> into $tmp/scan.<name>, allowed identities replaced by a marker without
# letters. Runs in the caller's shell, so a lost line stops the check.
scan_stream() {
  fold_ascii < "$tmp/kept.$1" > "$tmp/folded.$1"
  [ "$(( $(wc -l < "$tmp/kept.$1") ))" -eq "$(( $(wc -l < "$tmp/folded.$1") ))" ] || fail "folding lost lines"
  awk -v allowfile="$tmp/allow" '
    BEGIN { while ((getline a < allowfile) > 0) if (a != "") allow[++n] = tolower(a) }
    { line = $0; low = tolower(line)
      for (i = 1; i <= n; i++) while ((p = index(low, allow[i])) > 0) {
        line = substr(line, 1, p-1) "<=>" substr(line, p + length(allow[i])); low = tolower(line) }
      print line }' "$tmp/folded.$1" > "$tmp/scan.$1" || fail "cannot apply allow lines"
}
# pattern_lines <pattern> <stream>: appends the stream's lines with a match to $tmp/lines. Each match is judged on its
# own, so an allowed example next to a real value does not hide it. Line numbers go through files, never through a
# command's arguments (a long list would not fit), and any failure stops the check.
pattern_lines() {
  local st
  grep -a -n -o -i -E -- "$1" "$tmp/scan.$2" > "$tmp/hits"; st=$?
  [ "$st" -le 1 ] || fail "cannot look for a pattern"
  grep -a -v -i -E ':[^:]*[@.]example\.(com|org)$|:noreply@anthropic\.com$' "$tmp/hits" > "$tmp/hits.real"; st=$?
  [ "$st" -le 1 ] || fail "cannot look for a pattern"
  [ -s "$tmp/hits.real" ] || return 0
  cut -d: -f1 "$tmp/hits.real" | sort -un > "$tmp/nums" || fail "cannot look for a pattern"
  awk 'NR == FNR { want[$1]; next } FNR in want' "$tmp/nums" "$tmp/scan.$2" >> "$tmp/lines" || fail "cannot look for a pattern"
}
# match_all: every finding, unreadable content first, then terms, then patterns; sets found (0 or 1). Three streams,
# each in its own file: main (what is published, its decoded base64 and the long runs inside allowed binaries) gets
# every term and the patterns; bin (the short runs inside allowed binaries) only terms of bin_term_min+ characters;
# copyright (the top-level LICENSE's holder lines) only the patterns.
match_all() {
  local i term orig w bin hits p
  cat "$out" "$tmp/decoded" "$tmp/binlong" > "$tmp/kept.main" || fail "cannot gather the main stream"
  cp "$tmp/binstream" "$tmp/kept.bin" || fail "cannot gather the binary stream"
  cp "$tmp/copyright" "$tmp/kept.copyright" || fail "cannot gather the copyright stream"
  scan_stream main; scan_stream bin; scan_stream copyright

  found=0
  [ -s "$tmp/unreadable" ] && finding "cannot be checked (binary, compressed or unknown encoding): remove it or publish it another way.
  An image can carry personal data in its metadata (EXIF: author, camera, place, date), invisible when you look at it;
  a PDF or office document keeps its author in its properties, often compressed where this check cannot see it.
  Removing the metadata is the real protection; the check reads only plain text inside an allowed file.
  To publish an image or PDF: strip its metadata, review it, then allow that exact file with a line =<id> <path>
  in your terms file (<id>: git hash-object <path>, run in the repo). Any later change refuses it again.
  Compressed files (zip, docx, gzip…) can never be allowed, even when listed." "$(cat "$tmp/unreadable")"

  i=0
  while IFS= read -r term; do
    i=$((i+1))
    orig=$(sed -n "${i}p" "$tmp/terms")
    # A term of 5 characters or fewer matches only as a whole word: inside hashes and tokens it shows up by chance.
    # (Only when it starts and ends with a letter or digit: "@ana" keeps matching after any character.)
    w=""; [ "${#orig}" -le "$short_term_max" ] && case "$orig" in [[:alnum:]]*[[:alnum:]]|[[:alnum:]]) w=-w ;; esac
    # Short readable runs inside allowed binaries: longer terms only.
    bin=""; [ "${#orig}" -ge "$bin_term_min" ] && bin=.bin
    hits=$(grep -a -h -i $w -F -- "$term" "$tmp/scan.main" ${bin:+"$tmp/scan.bin"})
    # Terms that do not fold cleanly (non-Latin scripts) are also matched as written.
    case "$term" in *'?'*) hits="$hits$(grep -a -h -i $w -F -- "$orig" "$tmp/kept.main" ${bin:+"$tmp/kept.bin"})" ;; esac
    [ -n "$hits" ] && finding "term #$i" "$hits"
  done < "$tmp/terms.f"

  for p in "${patterns[@]}"; do
    : > "$tmp/lines"; pattern_lines "$p" main; pattern_lines "$p" copyright
    [ -s "$tmp/lines" ] && finding "pattern: $p" "$(cat "$tmp/lines")"
  done
}

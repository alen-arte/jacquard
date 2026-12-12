# Part of privacy-check.sh, sourced: compares what was gathered with the terms and patterns, and reports findings.
# Needs the caller's fail, tmp, out, terms_file and thresholds (short_term_max, bin_term_min).

# setup_fold: defines fold, which folds UTF-8 to ASCII (accents dropped); stops when this system cannot fold.
setup_fold() {
  fold() { iconv -f UTF-8 -t ASCII//TRANSLIT -c 2>/dev/null; }
  # Some iconv builds (macOS) write é as 'e: then drop those marks after folding, on both sides alike.
  case "$(printf 'P\303\251rez\n' | fold)" in
    Perez) ;;
    *[\'\`^\"~]*) fold() { iconv -f UTF-8 -t ASCII//TRANSLIT -c 2>/dev/null | tr -d "'\`^\"~"; } ;;
    *) fail "accents cannot be folded here (no UTF-8 locale for iconv)" ;;
  esac
}
# load_terms: the terms file into $tmp/terms (and folded, terms.f), $tmp/allow (identities) and $tmp/binok (binaries).
load_terms() {
  # Terms: strip BOM, CR, surrounding spaces, comments and blank lines; a last line without newline counts.
  [ -f "$terms_file" ] && [ -r "$terms_file" ] || fail "no readable terms file at $terms_file"
  sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -- "$terms_file" \
    | grep -v -e '^$' -e '^#' > "$tmp/raw" || fail "the terms file has no terms"
  grep -v '^[!=]' "$tmp/raw" | awk '!seen[tolower($0)]++' > "$tmp/terms" || fail "the terms file has no terms"
  fold < "$tmp/terms" > "$tmp/terms.f"
  grep '^!' "$tmp/raw" | cut -c2- | fold > "$tmp/allow" || true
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
# match_all: every finding, unreadable content first, then terms, then patterns; sets found (0 or 1).
match_all() {
  # Readable text from allowed binaries goes last: long runs, then short ones. From short_from on (by line number,
  # so no file name imitates them) patterns are skipped and only terms of bin_term_min+ characters are looked for.
  cat "$out" "$tmp/decoded" "$tmp/binlong" "$tmp/binstream" > "$tmp/kept"
  nkept=$(( $(wc -l < "$tmp/kept") )); short_from=$(( nkept - $(wc -l < "$tmp/binstream") + 1 ))
  # Fold (LICENSE's copyright lines at the end, for patterns only); replace allowed texts with a marker without letters.
  cat "$tmp/kept" "$tmp/copyright" | fold > "$tmp/folded0"
  [ "$(( $(wc -l < "$tmp/kept") + $(wc -l < "$tmp/copyright") ))" -eq "$(( $(wc -l < "$tmp/folded0") ))" ] || fail "folding lost lines"
  awk -v allowfile="$tmp/allow" '
    BEGIN { while ((getline a < allowfile) > 0) if (a != "") allow[++n] = tolower(a) }
    { line = $0; low = tolower(line)
      for (i = 1; i <= n; i++) while ((p = index(low, allow[i])) > 0) {
        line = substr(line, 1, p-1) "<=>" substr(line, p + length(allow[i])); low = tolower(line) }
      print line }' "$tmp/folded0" > "$tmp/scan" || fail "cannot apply allow lines"
  head -n "$(( short_from - 1 ))" "$tmp/scan" > "$tmp/folded"
  head -n "$nkept" "$tmp/scan" | tail -n +"$short_from" > "$tmp/folded.bin" # empty when no short binary runs
  head -n "$(( short_from - 1 ))" "$tmp/kept" > "$tmp/kept.main"; cp "$tmp/binstream" "$tmp/kept.bin"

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
    hits=$(grep -a -h -i $w -F -- "$term" "$tmp/folded" ${bin:+"$tmp/folded.bin"})
    # Terms that do not fold cleanly (non-Latin scripts) are also matched as written.
    case "$term" in *'?'*) hits="$hits$(grep -a -h -i $w -F -- "$orig" "$tmp/kept.main" ${bin:+"$tmp/kept.bin"})" ;; esac
    [ -n "$hits" ] && finding "term #$i" "$hits"
  done < "$tmp/terms.f"

  for p in "${patterns[@]}"; do
    # Each match is judged on its own, so an allowed example next to a real value does not hide it.
    lines=$(grep -a -n -o -i -E -- "$p" "$tmp/scan" \
      | grep -a -v -i -E ':[^:]*[@.]example\.(com|org)$|:noreply@anthropic\.com$' | cut -d: -f1 | sort -un \
      | awk -v a="$short_from" -v b="$nkept" '$1 < a || $1 > b')
    [ -z "$lines" ] && continue
    finding "pattern: $p" "$(for l in $lines; do sed -n "${l}p" "$tmp/scan"; done)"
  done
}

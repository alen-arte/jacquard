# Part of privacy-check.sh, sourced: reads content as text. A file or blob becomes labelled lines in $out; what
# cannot be read goes to $tmp/unreadable; readable runs inside a reviewed binary go to $tmp/binlong and $tmp/binstream.
# decode_base64 adds $tmp/decoded. Needs the caller's fail, tmp, out and thresholds (bin_run_min, bin_pattern_run_min),
# and $tmp/binok from load_terms (match.sh). The files it shares: privacy-check.sh, "State".

# Prefix every line with a label, safely for any file name. Byte-wise tools run with LC_ALL=C (BSD tr and
# awk stop at invalid UTF-8 under a UTF-8 locale).
label() { LC_ALL=C L="$1" awk '{print ENVIRON["L"] $0}'; }
# Content of a file or blob as text: UTF-8 as is, 8-bit text read as Windows-1252, UTF-16 converted;
# anything else is listed as unreadable, unless that path with that exact content is a reviewed binary.
# With "blob", UTF-8 text is skipped: the patch already holds it; "whole" (a blob git calls binary, left
# out of the patch) is read whole. Kind "" is a working-tree file.
inspect() { # source file, label, "" or blob or whole, [path in the repo]
  local src="$1" lbl="$2" kind="${3:-}" path="${4:-}" magic nuls from=""
  magic=$(od -An -tx1 -N6 "$src" | tr -d ' \n') || fail "cannot read $lbl"
  case "$magic" in 1f8b*|504b0304*|504b0506*|504b0708*|425a68*|fd377a585a00*|28b52ffd*|377abcaf271c*)
    printf '%s\n' "$lbl" >> "$tmp/unreadable"; return ;; esac # compressed: never allowed, nothing can read inside
  nuls=$(( $(LC_ALL=C tr -cd '\000' < "$src" | wc -c) ))
  if [ "$nuls" -eq 0 ]; then
    if iconv -f UTF-8 -t UTF-8 < "$src" > /dev/null 2>&1; then
      [ "$kind" = blob ] || label "$lbl: " < "$src" >> "$out" || fail "cannot read $lbl"
    elif iconv -c -f CP1252 -t UTF-8 < "$src" > "$tmp/conv" 2>/dev/null; then
      # Mostly UTF-8 with a stray byte, or 8-bit text: read it both ways.
      [ "$kind" = blob ] || iconv -c -f UTF-8 -t UTF-8 < "$src" 2>/dev/null | label "$lbl: " >> "$out"
      label "$lbl: " < "$tmp/conv" >> "$out"
    else
      unreadable "$src" "$lbl" "$kind" "$path"
    fi
    return
  fi
  case "$magic" in # a BOM, else the NUL of the first character tells the byte order; without a BOM,
    fffe*|feff*) from=UTF-16 ;; # UTF-16 text has NULs in at least a third of its bytes
    00*) [ "${magic:2:2}" != 00 ] && from=UTF-16BE ;;
    ??00*) from=UTF-16LE ;;
  esac
  case "$from" in UTF-16BE|UTF-16LE) [ $(( nuls * 3 )) -ge "$(( $(wc -c < "$src") ))" ] || from="" ;; esac
  if [ -n "$from" ] && iconv -f "$from" -t UTF-8 < "$src" > "$tmp/conv" 2>/dev/null \
     && [ "$(LC_ALL=C tr -d '\t\n\r' < "$tmp/conv" | LC_ALL=C tr -cd '\000-\037' | head -c 1 | wc -c)" -eq 0 ]; then
    label "$lbl: " < "$tmp/conv" >> "$out"
  else
    unreadable "$src" "$lbl" "$kind" "$path"
  fi
}
# Runs of bin_run_min+ bytes of readable Latin text in bytes that are mostly not text: printable ASCII, tab, and
# complete UTF-8 letters of Latin-1 and Latin Extended-A (C2-C5 then 80-BF). Any other byte splits a run.
# One pass per line (a long line of many short pieces stays linear).
latin_runs() { LC_ALL=C tr -c '\040-\176\t\200-\277\302-\305' '\n' | LC_ALL=C awk -v min="$bin_run_min" '{
  n = length($0); start = 0; i = 1
  while (i <= n) {
    c = substr($0, i, 1)
    if (c >= " " && c <= "~" || c == "\t") { if (!start) start = i; i++ }
    else if (c >= "\302" && c <= "\305" && i < n && substr($0, i + 1, 1) >= "\200" && substr($0, i + 1, 1) <= "\277") { if (!start) start = i; i += 2 }
    else { if (start && i - start >= min) print substr($0, start, i - start); start = 0; i++ }
  }
  if (start && n + 1 - start >= min) print substr($0, start, n + 1 - start) }'; }
# unreadable: content inspect cannot read as text is listed in $tmp/unreadable, unless it is a reviewed binary
# (its "=<id> <path>" line matches): then only its readable runs are kept, for matching.
unreadable() { # source file, label, "" or blob or whole, [path in the repo]
  local src="$1" lbl="$2" kind="${3:-}" path="${4:-}" id enc
  # The id of the content as git stores it: a blob is already stored; a working-tree file gets its filters
  if [ -n "$kind" ]; then id=$(git hash-object --no-filters -- "$src" 2>/dev/null); else id=$(git hash-object -- "$src" 2>/dev/null); fi
  case "$path" in *"
"*) id="" ;; esac # a path with a newline never matches
  if [ -n "$path" ] && [ -n "$id" ] && [ -s "$tmp/binok" ] &&
     E="$id $path" awk '$0 == ENVIRON["E"] { found = 1; exit } END { exit !found }' "$tmp/binok"; then
    # A reviewed binary: its readable runs (ASCII or UTF-8, and UTF-16 either way) are still checked. Long runs
    # (XMP, EXIF strings) for every term and the patterns; shorter ones for longer terms only: in random data
    # they give email- and path-shaped noise and short words by chance, and no random run reached 18 bytes.
    # UTF-16 text can start at an odd offset: each byte order is decoded from both offsets.
    { latin_runs < "$src"
      for enc in UTF-16LE UTF-16BE; do
        iconv -c -f "$enc" -t UTF-8 < "$src" 2>/dev/null | latin_runs
        tail -c +2 "$src" | iconv -c -f "$enc" -t UTF-8 2>/dev/null | latin_runs
      done
    } > "$tmp/runs"
    LC_ALL=C awk -v m="$bin_pattern_run_min" 'length($0) >= m' "$tmp/runs" | label "$lbl: (text in binary) " >> "$tmp/binlong"
    LC_ALL=C awk -v m="$bin_pattern_run_min" 'length($0) < m' "$tmp/runs" | label "$lbl: (text in binary) " >> "$tmp/binstream"
    return 0
  fi
  printf '%s\n' "$lbl" >> "$tmp/unreadable"
}
# decode_base64: the base64 runs in $out, decoded into extra labelled lines in $tmp/decoded. Runs of 8+ characters
# with padding, not all lowercase letters. Short runs are decoded at all four alignments (a prefix may be glued to
# them) and only text fragments of 4+ bytes are kept; a long run that decodes to binary, or any run that starts like
# compressed data, goes to $tmp/unreadable. Byte-wise: LC_ALL=C.
decode_base64() {
  LC_ALL=C awk -v unread="$tmp/unreadable" '
  BEGIN { a = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
          for (i = 1; i <= 64; i++) v[substr(a, i, 1)] = i - 1; v["-"] = 62; v["_"] = 63
          for (i = 0; i < 256; i++) chr[i] = sprintf("%c", i); for (i = 0; i <= 16; i++) pw[i] = 2 ^ i }
  function score(s, k,   n, i, bits, nb, b, good, tot) { # share of printable ASCII bytes, from a sample
    n = length(s); if (n > k + 4000) n = k + 4000; bits = 0; nb = 0; good = 0; tot = 0
    for (i = k + 1; i <= n; i++) {
      bits = bits * 64 + v[substr(s, i, 1)]; nb += 6
      if (nb >= 8) { nb -= 8; b = int(bits / pw[nb]); bits -= b * pw[nb]; if (b == 0) continue; tot++; if ((b >= 32 && b < 127) || b == 9 || b == 10 || b == 13) good++ }
    }
    return tot ? good / tot : 0
  }
  function add(c) { if (fl < 4) { frag = frag c; if (++fl == 4) printf "%s(base64) %s", lbl, frag } else printf "%s", c }
  function cut() { if (fl >= 4) printf "\n"; frag = ""; fl = 0; need = 0 }
  # One line per text fragment of 4+ characters: printable ASCII, or a complete UTF-8 sequence.
  function emit(s, k,   n, i, bits, nb, b, pend) {
    n = length(s); bits = 0; nb = 0; frag = ""; fl = 0; need = 0
    for (i = k + 1; i <= n; i++) {
      bits = bits * 64 + v[substr(s, i, 1)]; nb += 6
      if (nb < 8) continue
      nb -= 8; b = int(bits / pw[nb]); bits -= b * pw[nb]
      if (b == 0) continue
      if (need) {
        if (b >= 128 && b < 192) { pend = pend chr[b]; if (--need == 0) add(pend); continue }
        cut()
      }
      if ((b >= 32 && b < 127) || b == 9) add(chr[b])
      else if (b >= 194 && b <= 244) { need = (b >= 240 ? 3 : (b >= 224 ? 2 : 1)); pend = chr[b] }
      else cut()
    }
    cut()
  }
  { p = index($0, ": "); lbl = (p ? substr($0, 1, p + 1) : ""); where = (p ? substr($0, 1, p - 1) : "line " NR)
    body = (p ? substr($0, p + 2) : $0)   # the label (a path) is not decoded
    gsub(/=+/, "& ", body)   # padding ends a run, and counts toward its length
    n = split(body, parts, /[^A-Za-z0-9+\/_=-]+/)
    for (j = 1; j <= n; j++) {
      run = parts[j]; len = length(run); sub(/=+$/, "", run)
      if (len < 8 || run ~ /^[a-z]+$/) continue
      if (len >= 24 && run ~ /^(H4sIA|UEsDB|QlpoO|\/Td6WFo|KLUv\/|eJ[w-z]|eN[o-r]|eAE)/) { print where " (compressed data in base64)" >> unread; continue }
      if (len < 256) { for (k = 0; k < 4; k++) emit(run, k); continue }
      best = -1; for (k = 0; k < 4; k++) { sc = score(run, k); if (sc > best) { best = sc; bk = k } }
      if (best < 0.85) print where " (binary data in base64)" >> unread
      else emit(run, bk)
    } }' "$out" > "$tmp/decoded" || fail "cannot decode base64"
}

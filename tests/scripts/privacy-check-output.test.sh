#!/usr/bin/env bash
# Tests for scripts/privacy-check.sh: the exact report in each mode, and how the script loads its parts.
# Run from anywhere: tests/scripts/privacy-check-output.test.sh. Exits 0 when every case passes.
. "$(dirname "$0")/lib.sh"
. "$here/privacy-check-lib.sh"   # b64
check="$kit/scripts/privacy-check.sh"; script="$check"   # sc and has (lib.sh) run $script
[ -x "$check" ] || { echo "✗ $check missing or not executable"; exit 1; }
h=home; at=@; w=wsl

# One repo with a finding in every stream: plain text, base64, LICENSE's copyright line, an unreadable file,
# and a listed binary with a long run (patterns and terms) and short runs (longer terms only, no patterns).
r="$tmp/r"; mkdir -p "$r" && git init -q "$r"
export JACQUARD_PRIVACY_TERMS="$tmp/terms.txt"
printf 'Muñoz\nsecretterm\nAna\n' > "$JACQUARD_PRIVACY_TERMS"
echo "clean text" > "$r/README.md"
echo "by secretterm and Munoz" > "$r/a.md"
echo "token: $(b64 'contact secretterm now')" > "$r/b.md"
echo "see ${w}.localhost here" > "$r/c.md"
echo "Copyright 2026 secretterm ${w}.localhost" > "$r/LICENSE"
echo "mail someone${at}real-domain.net and /$h/qz/x" > "$r/d.md"
echo "x" | gzip > "$r/z.gz"
{ printf '\211PNG\r\n\032\n\000\000\000\rIHDRx'
  printf '\000\001<stRef:filePath>file:///%s/qz/Desktop/mockup.psd</stRef:filePath>\000' "$h"
  printf '\000\001by Secretterm\000\001/%s/qx\000\001by Ana here\000' "$h"; } > "$r/i.png"
printf '=%s i.png\n' "$(cd "$r" && git hash-object -- i.png)" >> "$JACQUARD_PRIVACY_TERMS"

# expected files|staged: the report for this repo. ~path~ is a text line's label ("path: " in files mode, "staged: "
# staged), %S% the label of a whole-file line ("staged: " staged); %H%, %AT% and %W% stand for the home folder, the @
# and the WSL host, so this file itself passes the check.
expected() {
  if [ "$1" = files ]; then set -- 's|~\([^~]*\)~|\1: |g' ''; else set -- 's|~[^~]*~|staged: |g' 'staged: '; fi
  sed -e "$1" -e "s|%S%|$2|g" -e "s|%H%|$h|g" -e "s|%AT%|$at|g" -e "s|%W%|$w|g" <<'EOF'
✗ cannot be checked (binary, compressed or unknown encoding): remove it or publish it another way.
  An image can carry personal data in its metadata (EXIF: author, camera, place, date), invisible when you look at it;
  a PDF or office document keeps its author in its properties, often compressed where this check cannot see it.
  Removing the metadata is the real protection; the check reads only plain text inside an allowed file.
  To publish an image or PDF: strip its metadata, review it, then allow that exact file with a line =<id> <path>
  in your terms file (<id>: git hash-object <path>, run in the repo). Any later change refuses it again.
  Compressed files (zip, docx, gzip…) can never be allowed, even when listed.
    %S%z.gz
✗ term #1
    ~a.md~by secretterm and Munoz
✗ term #2
    ~a.md~by secretterm and Munoz
    ~b.md~(base64) contact secretterm now
    %S%i.png: (text in binary) by Secretterm
✗ pattern: /%H%/[A-Za-z0-9_.-]+
    ~d.md~mail someone%AT%real-domain.net and /%H%/qz/x
    %S%i.png: (text in binary) <stRef:filePath>file:///%H%/qz/Desktop/mockup.psd</stRef:filePath>
✗ pattern: wsl(\.localhost|\$)
    ~c.md~see %W%.localhost here
    ~LICENSE~(copyright) Copyright 2026 secretterm %W%.localhost
✗ pattern: [A-Za-z0-9._%+-]+%AT%[A-Za-z0-9.-]+\.[A-Za-z]{2,}
    ~d.md~mail someone%AT%real-domain.net and /%H%/qz/x
Privacy check failed: remove the items above before publishing. Terms are numbered in the order of your terms file.
EOF
}
same() { # <case> <expected> <actual>: on a difference, shows it
  [ "$2" = "$3" ] && return 0
  fail "$1 the report differs from the expected one"
  printf '%s\n' "$2" > "$tmp/want"; printf '%s\n' "$3" > "$tmp/got"; diff "$tmp/want" "$tmp/got" | sed 's/^/      /'
}

# Files mode: every block, in order; a pattern lists the main lines first and LICENSE's copyright line last
sc "$r"; [ "$st" = 1 ] || fail "R33-1 the fixture must fail (exit 1, got $st)"
same "R33-1b" "$(expected files)" "$out"
# Staged mode: the same findings, labelled as staged (the LICENSE line keeps its own label there)
(cd "$r" && git add -A)
sc --staged "$r"; [ "$st" = 1 ] || fail "R33-2 the staged fixture must fail (exit 1, got $st)"
same "R33-2b" "$(expected staged)" "$out"
# Objects mode, what the hook runs before publishing: labelled by commit, with the note about later commits
(cd "$r" && git commit -q -m fixture && git rev-parse HEAD) > "$tmp/ids"; sha=$(cat "$tmp/ids")
sc --objects "$r" < "$tmp/ids"; [ "$st" = 1 ] || fail "R33-2c the committed fixture must fail (exit 1, got $st)"
same "R33-2d" "$(expected staged | sed "s|staged: |commit $sha: |g"
  echo "A later commit that deletes them is not enough: the earlier commit still publishes them.")" "$out"

# A term that does not fold to ASCII is also matched as written
printf 'Иван\n' >> "$JACQUARD_PRIVACY_TERMS"; echo "от Иван" > "$r/e.md"
sc "$r"
has '^✗ term #4$' || fail "R33-3 a non-Latin term must be reported"
has 'e\.md: от Иван' || fail "R33-3b the line must be shown as written"
rm "$r/e.md"

# Each pattern match is judged on its own: an example address passes, and does not hide a real one beside it
printf 'Muñoz\nsecretterm\n' > "$JACQUARD_PRIVACY_TERMS"
e="$tmp/e"; mkdir -p "$e" && git init -q "$e"
echo "write to x${at}example.com or noreply${at}anthropic.com" > "$e/a.md"
sc "$e"; [ "$st" = 0 ] || fail "R33-6 example and no-reply addresses must pass"
echo "write to x${at}example.com and someone${at}real-domain.net" > "$e/b.md"
sc "$e"; [ "$st" = 1 ] || fail "R33-6b a real address beside an example one must be found"
has "^    b\.md: write to x${at}example\.com and someone${at}real-domain\.net$" || fail "R33-6c its line must be shown"
# A pattern found on very many lines (their numbers would not fit in one command argument) is still reported
m="$tmp/m"; mkdir -p "$m" && git init -q "$m"
LC_ALL=C awk -v at="$at" 'BEGIN { for (i = 0; i < 40000; i++) print "row " i " someone" at "real-domain.net" }' > "$m/contacts.csv"
sc "$m"; [ "$st" = 1 ] || fail "R33-8 an address on 40000 lines must be found (exit 1, got $st)"
# An allowed identity ("!Name <email>") is replaced before matching; another term on the same line is still found
printf '!Secretterm Dev <dev%sexample.org>\n' "$at" >> "$JACQUARD_PRIVACY_TERMS"
a="$tmp/a"; mkdir -p "$a" && git init -q "$a"
echo "author: Secretterm Dev <dev${at}example.org>" > "$a/a.md"
sc "$a"; [ "$st" = 0 ] || fail "R33-7 an allowed identity must pass"
echo "author: Secretterm Dev <dev${at}example.org>, reviewed by Muñoz" > "$a/a.md"
sc "$a"
has '^✗ term #1$' || fail "R33-7b another term beside an allowed identity must be found"
has '^✗ term #2$' && fail "R33-7c the allowed identity's own term must not be reported"
printf 'Muñoz\nsecretterm\nAna\n' > "$JACQUARD_PRIVACY_TERMS"
printf '=%s i.png\n' "$(cd "$r" && git hash-object -- i.png)" >> "$JACQUARD_PRIVACY_TERMS"

# Through a symbolic link the script still finds its parts
ln -s "$check" "$tmp/link.sh"
"$tmp/link.sh" "$r" >/dev/null 2>&1; [ $? = 1 ] || fail "R33-4 run through a link, the fixture must still fail"
c="$tmp/clean"; mkdir -p "$c" && git init -q "$c" && echo "clean" > "$c/a.md"
"$tmp/link.sh" "$c" >/dev/null 2>&1; [ $? = 0 ] || fail "R33-4b run through a link, a clean repo must pass"

# A missing, empty or unreadable part stops the check: nothing was checked (exit 2), never a pass
for p in read.sh collect.sh match.sh; do
  rm -rf "$tmp/kit"; mkdir -p "$tmp/kit" && cp -R "$kit/scripts" "$tmp/kit/"
  rm -f "$tmp/kit/scripts/privacy-check/$p"
  "$tmp/kit/scripts/privacy-check.sh" "$c" >/dev/null 2>&1; s=$?
  [ "$s" = 2 ] || fail "R33-5 without privacy-check/$p the check must stop with 2 (got $s)"
  printf "" > "$tmp/kit/scripts/privacy-check/$p" 2>/dev/null
  "$tmp/kit/scripts/privacy-check.sh" "$c" >/dev/null 2>&1; s=$?
  [ "$s" = 2 ] || fail "R33-5c with privacy-check/$p empty the check must stop with 2 (got $s)"
done
rm -rf "$tmp/kit"; mkdir -p "$tmp/kit" && cp -R "$kit/scripts" "$tmp/kit/"
if [ -f "$tmp/kit/scripts/privacy-check/read.sh" ]; then
  chmod 000 "$tmp/kit/scripts/privacy-check/read.sh"
  "$tmp/kit/scripts/privacy-check.sh" "$c" >/dev/null 2>&1; s=$?
  [ "$s" = 2 ] || [ "$(id -u)" = 0 ] || fail "R33-5b with an unreadable part the check must stop with 2 (got $s)"
else
  fail "R33-5b privacy-check/read.sh is missing"
fi
# Every function a part defines is in the orchestrator's entry_points, so a part cut short never passes unnoticed
listed=" $(sed -n '/^entry_points="/,/"$/p' "$check" | sed -e 's/^entry_points="//' -e 's/"$//' | tr '\n' ' ') "
for f in "$kit"/scripts/privacy-check/*.sh; do
  for fn in $(sed -n 's/^\([a-z_][a-z0-9_]*\)() {.*/\1/p' "$f"); do
    case "$listed" in *" $fn "*) ;; *) fail "R33-9 $fn ($(basename "$f")) is missing from entry_points" ;; esac
  done
done

finish "privacy-check-output"

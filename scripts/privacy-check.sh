#!/usr/bin/env bash
# Blocks personal data from reaching the public kit. Fails closed.
#
# Usage:
#   scripts/privacy-check.sh [repo_dir] [terms_file]
#       Files in the working tree: tracked plus untracked-not-ignored (content, paths, link targets).
#   scripts/privacy-check.sh --staged [repo_dir] [terms_file]
#       What the next commit would record: added lines, paths, author and committer identity.
#   scripts/privacy-check.sh --objects [repo_dir] [terms_file]   < object ids, one per line
#       What a push would publish: each commit's identity, message, added lines and paths (merges
#       against each parent); each tag's message. Used by scripts/hooks/pre-push.
#
# terms_file: $JACQUARD_PRIVACY_TERMS, else ~/repos/jacquard-personal/privacy-terms.txt.
#   One term per line; "# ..." comments. A line "!Name <email>" allows that exact commit identity
#   (e.g. your public no-reply identity); it must be a full identity and contain one of your terms.
#   A line "=<id> <path>" allows one binary you reviewed by hand (an image without metadata) at that
#   path with that exact content; <id> is `git hash-object <path>`, run in the repo; <path> is relative to
#   the folder checked (the hooks pass the repo root). Any change refuses it again. Compressed files
#   (zip, docx, gzip…) can never be allowed. Readable text inside an allowed binary (ASCII, UTF-8 and
#   UTF-16 runs) is still checked: a backstop, since compressed or numeric metadata stays invisible.
# Matching ignores case and accents (both sides folded to ASCII with iconv; required).
# Encoded content: UTF-16 and 8-bit text that is not UTF-8 (read as Windows-1252) are converted and
# checked; base64 runs (standard or URL-safe, 8+ characters) are decoded at every alignment and their
# text is checked; binary or compressed content, also inside base64, cannot be read, so it is refused
# (a binary listed with "=" excepted).
# The copyright lines of the top-level LICENSE are exempt from terms, not from patterns (files mode).
# Terms of 5 characters or fewer (short_term_max) match only as whole words (a handle like ana_dev needs its own line).
# Inside allowed binaries (thresholds named below): runs of 6+ bytes; every term in runs of 24+, which also
# get patterns; only terms of 4+ characters in shorter runs; base64 is not decoded.
# Findings name terms by number (their order in the terms file), never by text.
# Exit: 0 clean · 1 something found · 2 nothing could be checked.
set -u
set -o pipefail
# A UTF-8 locale where there is one (C.UTF-8 on Linux, en_US.UTF-8 on macOS); iconv names its encodings anyway.
if locale -a 2>/dev/null | grep -qix 'c\.utf-\{0,1\}8'; then export LC_ALL=C.UTF-8
elif locale -a 2>/dev/null | grep -qx 'en_US\.UTF-8'; then export LC_ALL=en_US.UTF-8
else export LC_ALL=C; fi

fail() { echo "✗ $1: nothing was checked." >&2; exit 2; }
# Thresholds, measured on random 1-5 MB binaries (R26, R31): shorter runs and terms match by chance.
short_term_max=5        # terms this short (characters) match only as whole words
bin_run_min=6           # readable runs inside an allowed binary shorter than this (bytes) are ignored
bin_term_min=4          # in runs shorter than bin_pattern_run_min, only terms this long or longer
bin_pattern_run_min=24  # runs this long (bytes) get every term and the patterns
mode=files
case "${1:-}" in --staged) mode=staged; shift ;; --objects) mode=objects; shift ;; esac
repo="${1:-.}"
terms_file="${2:-${JACQUARD_PRIVACY_TERMS:-$HOME/repos/jacquard-personal/privacy-terms.txt}}"

for tool in iconv awk git grep sed od; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is missing"; done
# The parts, from the script's real folder as an absolute path (never from the repo checked), loaded before entering
# the repo. Every entry point must exist afterwards: an empty or cut part would otherwise pass without checking.
self="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "${BASH_SOURCE[0]}")"
here="$(cd -P "$(dirname "$self")" 2>/dev/null && pwd)/privacy-check" || fail "cannot find the check's own folder"
for part in read collect match; do
  [ -r "$here/$part.sh" ] && . "$here/$part.sh" || fail "cannot load $here/$part.sh"
done
# Every function the parts define, top level (a test keeps this list complete).
entry_points="label inspect latin_runs unreadable decode_base64 added emit_file emit_blobs emit_commit collect_files
  collect_staged collect_objects setup_fold load_terms finding scan_stream pattern_lines match_all"
for fn in $entry_points; do
  declare -F "$fn" >/dev/null || fail "a part of the check is incomplete ($fn is missing)"
done

ids=""
[ "$mode" = objects ] && ids=$(cat)
cd "$repo" 2>/dev/null || fail "cannot enter $repo"
tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT
setup_fold
load_terms

# State. The parts share these files in $tmp (written by → read by):
#   stream ($out)        collect, read → decode_base64, match_all: everything that would be published, labelled
#   unreadable           read, decode_base64 → match_all: what cannot be checked
#   copyright            collect → match_all: LICENSE's holder lines (patterns only)
#   binlong, binstream   read → match_all: readable runs inside reviewed binaries (long: all; short: longer terms)
#   decoded              decode_base64 → match_all: text found in base64
#   terms, terms.f, allow, binok   load_terms → match_all, read (binok): the terms file, parsed
# and these globals: what (collect → summary), nterms (load_terms → summary), found (match_all → exit), blob_rev
# (collect, its own). match.sh also shares kept.*, scan.* and lines among its own functions; any other $tmp file is
# scratch inside one function.
out="$tmp/stream"; : > "$out"
: > "$tmp/unreadable"; : > "$tmp/copyright"; : > "$tmp/binstream"; : > "$tmp/binlong"
"collect_$mode"
decode_base64
match_all

if [ "$found" -eq 0 ]; then
  echo "✓ Privacy check passed ($what, $nterms terms)"
else
  echo "Privacy check failed: remove the items above before publishing. Terms are numbered in the order of your terms file."
  [ "$mode" = objects ] && echo "A later commit that deletes them is not enough: the earlier commit still publishes them."
fi
exit "$found"

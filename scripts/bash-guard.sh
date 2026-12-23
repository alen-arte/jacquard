#!/bin/sh
# Jacquard PreToolUse hook on Bash, in Present and in Away: a push that allow rules would let run without a prompt
# reaches them only in its one plain form, with the push guard in place in that repo, and gh runs without a prompt
# only in its plain reads. One rule set for both modes; Away answers "no" where Present asks.
# Usage: bash-guard.sh <local folder>   (the hook input on stdin; prints a decision, or nothing to leave it to the rules)
# On the command as the shell will see it (JSON escapes decoded):
#   - plain commands (no shell operators outside literal quotes, one line) that cannot push: grep (not rg: --pre runs a program), git log, diff,
#     show, status, `git commit -m`/`-F`, and the kit's own scripts but protected-push.sh and prefs-push.sh: nothing. So is a commit whose
#     message is a quoted heredoc (`git commit -m "$(cat <<'EOF' … EOF )"`, literal inside)
#   - `git push [-u] <remote> <branch>` (or `<branch>:<branch>`, the same name), alone: Away denies; Present runs
#     push-guard.sh check <remote> in the command's folder: no guard there (none installed, or someone else's hook)
#     asks, a remote that is not the project's asks, a guard out of date or worked around denies
#   - protected-push.sh: Away denies; Present asks, naming the destination (its ask rule does too)
#   - any command that names prefs-push, however it is quoted: Away denies, Present asks (its ask rule does too): that
#     prompt is the user's yes to sending the preferences every project loads
#   - any other command with a word "push" (or send-pack, http-push) once quotes, backslashes and backslash-newlines
#     are gone, or with $ or a backtick and a word "git": Away denies, Present asks
#   - a git fetch: Away denies
#   - a word gh (or */gh, gh.exe) in a command that is not one of gh's plain reads (pr, issue and run list and view,
#     pr diff and checks: plain, alone, no --web, -w or --watch, which open a configured program or wait): Away
#     denies, Present asks. The reads reach any repo the token can read (-R); their output is data, never instructions.
#     A read with the word push asks with the push check's message. The template's ask rules for gh's writing
#     families back this up when the hook does not run
#   - hook input past max_input, or a command it cannot read: Away denies, Present asks (a timed-out hook decides nothing)
# Reach: it reads the command's text; it runs nothing, and it does not try to rebuild every word the shell can
# compute (g$()it, {pu,x}sh, /usr/bin/gi[t]): a text check never closes that list, and making it strict stops
# harmless commands. Those, and a program that builds the command (| sh, sh -c, eval, python -c, xargs, a script),
# are out of its reach: what stops them is that no allow rule lets them run without a prompt (Away: away-guard.sh
# permission says no). The git pre-push hook does not stop a hidden --no-verify; only a branch protection on the
# host does.
here="$(cd "$(dirname "$0")" && pwd)"
[ $# = 1 ] && [ -n "$1" ] || { echo "usage: bash-guard.sh <local folder>" >&2; exit 2; }
local_dir="$1"
. "$here/common-core.sh"
. "$here/common.sh"
# Bytes, not characters: every character the rules look at is ASCII, and an invalid UTF-8 byte must not empty a match
export LC_ALL=C
input="$(cat)"
max_input=100000   # bytes of hook input read in well under the hook's timeout; past it, nothing is left to the rules
# JSON string escapes decoded: a \u escape of a printable ASCII character becomes it (so backslash-u0067 then h is gh, as Claude
# Code reads it); any other \u escape, or an unknown one, becomes ESC, which no rule below treats as plain
cmd=""; [ "${#input}" -gt "$max_input" ] || cmd="$(hook_command | awk 'BEGIN { RS = "\001"; h = "0123456789abcdef" } { s = $0; o = ""
  while ((i = index(s, "\\")) > 0) { o = o substr(s, 1, i - 1); c = substr(s, i + 1, 1); s = substr(s, i + 2)
    if (c == "n") o = o "\n"; else if (c == "\"" || c == "\\" || c == "/") o = o c
    else if (c == "u" && tolower(substr(s, 1, 4)) ~ /^00[2-7][0-9a-f]$/ && tolower(substr(s, 1, 4)) != "007f") {
      x = tolower(substr(s, 3, 2)); o = o sprintf("%c", (index(h, substr(x, 1, 1)) - 1) * 16 + index(h, substr(x, 2, 1)) - 1); s = substr(s, 5) }
    else { o = o "\033"; if (c == "u") s = substr(s, 5) } }
  printf "%s", o s }')"

decide() {   # decide <deny|ask> <reason>: the hook's answer (the reason loses quotes and backslashes)
  r="$(printf '%s' "$2" | tr -d '"\\' | tr '\n' ' ')"
  printf '{\n  "hookSpecificOutput": {\n    "hookEventName": "PreToolUse",\n    "permissionDecision": "%s",\n    "permissionDecisionReason": "%s"\n  }\n}\n' "$1" "$r"
  exit 0
}
away() { printf '%s' "$input" | sh "$here/away-guard.sh" active "$local_dir" 2>/dev/null; }
park="Away mode is on: Away pushes and fetches nothing during the block (core/git.md › Push). Do not retry it: park the step in the Away journal and continue with other work. If the user is actually back, ask them to type /back."
nl='
'
ctl="$(printf '\033\t\r')"
kit='~/.claude/jacquard/scripts/'

# A guard that times out leaves the command to the allow rules, so a command too long to read (never decoded), or
# one it cannot read, gets a decision before anything slow runs
if [ -z "$cmd" ]; then
  away && decide deny "$park"
  decide ask "This command is too long or unreadable for the push check, so it asks. Approve only if it does what the user asked."
fi

# Plain: what is left after dropping literal quotes ('…', and "…" without $, backtick or backslash) has no operator,
# no backslash, no #, no control character, and the command has no second line (inside quotes or not: a quote after
# a # is no quote to the shell). Quotes are read in one pass, left to right, as the shell reads them: a quote inside
# the other kind is a plain character; a backslash escapes the next one; an unclosed quote leaves ESC, never plain
lit="$(printf '%s' "$cmd" | awk -v q="'" 'BEGIN { RS = "\001" } { s = $0; n = length(s); o = ""; i = 1
  while (i <= n) { c = substr(s, i, 1)
    if (c == "\\") { o = o substr(s, i, 2); i += 2; continue }
    if (c == q) { j = index(substr(s, i + 1), q); if (!j) { o = o "\033" substr(s, i); break } i += j + 1; continue }
    if (c != "\"") { o = o c; i++; continue }
    t = c; lit = 1; i++
    while (i <= n && (c = substr(s, i, 1)) != "\"") {
      if (c == "\\") { t = t substr(s, i, 2); lit = 0; i += 2; continue }
      if (c == "$" || c == "`") lit = 0
      t = t c; i++ }
    if (i > n) { o = o "\033" t; break }
    if (!lit) o = o t "\""; i++ }
  printf "%s", o }')"
case "$cmd" in *"$nl"*) plain=0 ;; *)
  case "$lit" in *'\'*|*[';&|$`<>()#']*|*["$ctl"]*) plain=0 ;; *) plain=1 ;; esac ;;
esac
if [ "$plain" = 1 ]; then
  case "$cmd" in
    grep\ *|"git log"|"git log "*|"git diff"|"git diff "*|"git show"|"git show "*|"git status"|"git status "*|\
    "git commit -m "*|"git commit -F "*) exit 0 ;;
  esac
  printf '%s\n' "$cmd" | grep -Eq '^~/\.claude/jacquard/scripts/[A-Za-z0-9_-]+\.sh( |$)' &&
    ! printf '%s\n' "$cmd" | grep -Eq '^~/\.claude/jacquard/scripts/(protected|prefs)-push\.sh|--widen' && exit 0
fi
if [ "$cmd" = "${kit}push-guard.sh install --widen" ]; then
  away && decide deny "$park"
  decide ask "This lets Claude push more without asking: it installs the push guard with this repo's free branches, main branch, remotes and husky files as they are now. Approve only if the user changed them."
fi
# A commit whose message is a quoted heredoc: literal from the first line to the one EOF line, which ends it
printf '%s\n' "$cmd" | awk -v q="'" 'NR == 1 { ok = ($0 == "git commit -m \"$(cat <<" q "EOF" q); next }
  $0 == "EOF" { eof++; last = NR } { end = $0 } END { exit !(ok && eof == 1 && last == NR - 1 && end == ")\"") }' && exit 0

case "$cmd" in *"$nl"*) ;; *)
  # The plain push: git push [-u] <remote> <branch>, or <branch>:<branch> with the same name on both sides
  # (remote_ok, branch_ok: common-core.sh; an option such as --no-verify is neither)
  remote=""
  if printf '%s\n' "$cmd" | grep -Eqx 'git push( -u)? [^[:space:]]+ [^[:space:]]+'; then
    set -f; set -- $cmd; shift 2; [ "$1" = -u ] && shift
    b="$2"; case "$b" in *:*) [ "${b%%:*}" = "${b#*:}" ] && b="${b%%:*}" || b="" ;; esac
    remote_ok "$1" && branch_ok "$b" && remote="$1"
  fi
  if [ -n "$remote" ]; then
    away && decide deny "$park"
    dir="$(field cwd)"; [ -d "$dir" ] || dir="${CLAUDE_PROJECT_DIR:-.}"
    why="$(cd "$dir" && sh "$here/push-guard.sh" check "$remote" 2>&1)"; st=$?
    case "$st" in
      0) exit 0 ;;
      4) decide ask "No push guard in this repo ($why): nothing stops this push from reaching a protected branch, so it asks. Approve only a push you asked for." ;;
      5) decide ask "$why, so it asks. Approve only a push the user asked for, to a repo of theirs." ;;
      *) decide deny "The push guard here is out of date or worked around: $why. Do not retry: say so to the user (the fix is /jacquard-update, which runs push-guard.sh install)." ;;
    esac
  fi
  if printf '%s\n' "$cmd" | grep -Eqx "${kit}protected-push\\.sh [^[:space:]]+ [^[:space:]]+" &&
     { set -f; set -- $cmd; remote_ok "$2" && dest_ref "$3" >/dev/null; }; then
    away && decide deny "$park"
    decide ask "This pushes $3 to $2, a protected destination (the main branch, a branch that is not free, or a tag). Approve only if the user asked for exactly this push."
  fi ;;
esac

# Words: runs of letters, digits and . _ / ~ -, once quotes and backslashes are gone (pu\sh and pu''sh are push),
# read as written and with every backslash-newline gone, as the shell joins those lines (pu\⏎sh is push)
joined="$(printf '%s' "$cmd" | awk 'BEGIN { RS = "\001" } { gsub(/\\\n/, ""); printf "%s", $0 }')"
words="$(printf '%s\n%s' "$cmd" "$joined" | tr -d "\\\\'\"" | tr -c 'A-Za-z0-9._/~-' '\n')"
has() { printf '%s\n' "$words" | grep -qix "$1"; }
# $ or a backtick next to git: on one line, outside literal quotes; on several, anywhere (a quote after a # or in an
# unquoted heredoc is no quote to the shell, so lit cannot tell what is literal there)
case "$cmd" in *"$nl"*) dyn="$cmd" ;; *) dyn="$lit" ;; esac
if printf '%s\n' "$words" | grep -qi 'prefs-push'; then
  away && decide deny "$park"
  decide ask "This sends the change to your preferences, which every project loads, to your private repo. Approve only if you saw the lines that change and want them."
fi
has fetch && has git && away && decide deny "$park"
if has push || has send-pack || has http-push || printf '%s\n' "$words" | grep -q 'protected-push' ||
   { has git && printf '%s' "$dyn" | grep -q '[$`]'; }; then
  away && decide deny "$park"
  decide ask "This command could push, but it is not the plain form git push <remote> <branch>: protected destinations go only through ~/.claude/jacquard/scripts/protected-push.sh. Approve only a push the user asked for."
fi

# gh: only its plain reads are left to the allow rules; --web, -w and --watch open a configured program or wait
# (in gh run list, -w is --workflow, a read: there only the long forms count)
if printf '%s\n' "$words" | grep -Eqx '(.*/)?gh(\.exe)?'; then
  web_short='-[A-Za-z]*w[A-Za-z]*'; case "$cmd" in "gh run list"*) web_short='--web' ;; esac
  if [ "$plain" = 1 ] && printf '%s\n' "$cmd" | grep -Eqx 'gh (pr (list|view|diff|checks)|issue (list|view)|run (list|view))( .*)?' &&
     ! printf '%s\n' "$words" | grep -Eqx -e '--(web|watch)' -e "$web_short"; then
    exit 0
  fi
  away && decide deny "Away mode is on: a gh command other than a plain read is denied in Away. Do not retry it: park the step in the Away journal and continue with other work."
  decide ask "This gh command is not one of the plain reads (gh pr, issue or run list or view, gh pr diff or checks, alone on one line, without --web or --watch), so it asks. Approve only if it does what the user asked."
fi
exit 0

#!/bin/sh
# Jacquard Away guard: while a session is in Away, nobody is there to answer a
# permission prompt or an MCP server's question, so the block would stall.
# The guard answers "no" for that session only, and tells Claude to park the step.
# It only ever denies or declines; it never allows anything.
#
# Usage: away-guard.sh <on|off|permission|elicitation|active|session-reset> <local folder> [HH:MM]
#   on [HH:MM]     run by /away (after the OK) and /away-resume, with the block's end time if it has one
#   off            run by /back and the end of the block
#   permission     PermissionRequest hook: deny with a park message
#   elicitation    Elicitation hook: decline
#   active         exit 0 when this session's Away guard is on (bash-guard.sh asks; the hook input on stdin)
#   session-reset  run by session-start.sh: a resumed, cleared or forked Away session starts in Present
#   pre-bash, session-start  retired: the PreToolUse and SessionStart entries of settings made before 0.2.16.
#                  They run no job and only say what replaced them: pre-bash blocks the Bash call (exit 2, the only
#                  code that blocks; any other would let it run without bash-guard.sh), session-start tells Claude.
# The marker <project>/<local folder>/away/.away-active holds the Away session's id and, on its
# second line, when the guard expires (epoch seconds): the end time plus a margin, or a default
# when the block has no end time, so a user who comes back without /back is not left with a guard
# that denies every prompt. A marker without that line (kit 0.2.7) never expires.
margin=10800           # after the end time: room for the closing reviews, which run after it
no_end_time=43200      # a block with no end time: 12 h from on
cmd="$1"; local_dir="$2"; end="$3"
fix="Do not edit .claude/settings*.json or the hooks yourself, except in /jacquard-update with the user's yes. The fix: the user runs /jacquard-update, or replaces that entry in .claude/settings.local.json with the one in the kit's templates/project/claude-settings.local.template.json."
case "$cmd" in
  pre-bash) [ -t 0 ] || cat >/dev/null   # the hook input, read to the end so writing it never fails
    echo "Jacquard: this project's settings run away-guard.sh pre-bash, which is retired: the PreToolUse hook runs bash-guard.sh now, and until it does every Bash call is blocked. Do not retry, and do not run the command another way. In Away, park the step. In Present, ask the user to fix it. $fix" >&2
    exit 2 ;;
  session-start) [ -t 0 ] || cat >/dev/null
    echo "Jacquard: this project's settings run away-guard.sh session-start, which is retired: the SessionStart hook runs session-start.sh now, so no session-start job ran (the check that this session marks itself as Claude, which the push guard relies on; the Away reset; the kit-version reminder). Say so in your first reply, offer the user /jacquard-update, and push nothing until it is fixed. $fix"
    exit 0 ;;
  on|off|permission|elicitation|active|session-reset) ;;
  *) echo "usage: away-guard.sh <on|off|permission|elicitation|active|session-reset> <local folder> [HH:MM]" >&2; exit 2 ;;
esac
[ -n "$local_dir" ] || { echo "away-guard: missing local folder" >&2; exit 2; }
[ $# -le 3 ] && { [ -z "$end" ] || [ "$cmd" = on ]; } || { echo "away-guard: only on takes an end time, and nothing after it" >&2; exit 2; }
case "$end" in ""|[01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;; *) echo "away-guard: end time must be HH:MM (00:00–23:59)" >&2; exit 2 ;; esac
case "/$local_dir/" in */../*) echo "away-guard: local folder must not contain .." >&2; exit 2 ;; esac
here="$(dirname "$0")"
. "$here/common-core.sh"
. "$here/common.sh"
find_local "$local_dir" || { echo "✗ away-guard: no $local_dir/index.md here or above $(pwd -P), and no CLAUDE_PROJECT_DIR" >&2; exit 1; }
dir="$local_path/away"
marker="$dir/.away-active"

# Hooks get their input on stdin, and its session id decides; on and off use the environment's.
input=""
case "$cmd" in permission|elicitation|active|session-reset) input="$(cat)" ;; esac
session="$(field session_id)"; session="${session:-$CLAUDE_CODE_SESSION_ID}"
owner() { [ -n "$session" ] && [ -f "$marker" ] && [ "$(head -n 1 "$marker")" = "$session" ]; }
# Expired only when the second line is a number in the past; anything else keeps the guard on (fail safe).
expired() { exp="$(sed -n 2p "$marker")"; case "$exp" in ""|*[!0-9]*) return 1 ;; esac; [ "$(date +%s)" -gt "$exp" ]; }
# This session's guard is on: an expired marker is cleared and no longer counts.
mine() { owner || return 1; expired || return 0; rm -f "$marker"; return 1; }
# Epoch seconds of the next HH:MM (today, else tomorrow), from date's own fields: portable (no date -d)
next_time() {
  set -- $(date '+%s %H %M %S') "${end%:*}" "${end#*:}"
  # Two-digit fields lose a leading zero, so the shell does not read them as octal
  target=$(( $1 - (${2#0} * 3600 + ${3#0} * 60 + ${4#0}) + (${5#0} * 3600 + ${6#0} * 60) ))
  [ "$target" -gt "$1" ] || target=$((target + 86400))
  echo "$target"
}

case "$cmd" in
  on)
    [ -n "$CLAUDE_CODE_SESSION_ID" ] || { echo "✗ away-guard: CLAUDE_CODE_SESSION_ID is not set (older Claude Code?): Away runs without the guard" >&2; exit 1; }
    if [ -f "$marker" ] && ! owner && ! expired; then
      echo "away-guard: another session's Away marker was here; that session loses its guard" >&2
    fi
    if [ -n "$end" ]; then expires=$(( $(next_time) + margin )); else expires=$(( $(date +%s) + no_end_time )); fi
    mkdir -p "$dir" && rm -f "$marker" && printf '%s\n%s\n' "$CLAUDE_CODE_SESSION_ID" "$expires" > "$marker" || exit 1
    echo "✓ Away guard on for this session ($marker), until $(date -d "@$expires" '+%H:%M' 2>/dev/null || date -r "$expires" '+%H:%M' 2>/dev/null)" ;;
  off)
    if owner; then rm -f "$marker"; echo "✓ Away guard off"; else echo "✓ Away guard was not on for this session ($marker)"; fi ;;
  permission)
    # Never its own switch-off, spelled exactly as the rules do (no escapes, nothing chained):
    # if that prompts, the user who ended Away answers it.
    if [ "$(field tool_name)" = Bash ]; then
      raw="$(hook_command)"
      case "$raw" in *'\'*) raw="" ;; esac   # an escape (a quote, a line break) is never the bare command
      case "$raw" in "~/.claude/jacquard/scripts/away-guard.sh off $local_dir"|"$HOME/.claude/jacquard/scripts/away-guard.sh off $local_dir") exit 0 ;; esac
    fi
    mine && cat <<'EOF'
{
  "hookSpecificOutput": {
    "hookEventName": "PermissionRequest",
    "decision": {
      "behavior": "deny",
      "message": "Away mode is on and nobody is here to answer this permission prompt, so it was denied automatically. Do not retry it or wait for an answer: use a safe equivalent the settings already allow, or park the step in the Away journal (what it needed and why) and continue with other work. If the user is actually back, ask them to type /back, which turns this guard off."
    }
  }
}
EOF
    ;;
  active)
    mine || exit 1 ;;
  elicitation)
    mine && cat <<'EOF'
{
  "hookSpecificOutput": {
    "hookEventName": "Elicitation",
    "action": "decline"
  }
}
EOF
    ;;
  session-reset)
    # Compaction continues the same stretch of work: Away stays on
    [ "$(field source)" = compact ] || { mine && rm -f "$marker"; } ;;
esac
exit 0

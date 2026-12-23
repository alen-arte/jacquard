#!/bin/sh
# Tests for scripts/bash-guard.sh, the PreToolUse hook on Bash. Run from anywhere: tests/scripts/bash-guard.test.sh
. "$(dirname "$0")/lib.sh"
. "$here/push-guard-lib.sh"
bg="$kc/scripts/bash-guard.sh"; guard="$kc/scripts/away-guard.sh"
is_json() { command -v python3 >/dev/null || return 0; printf '%s' "$1" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; }

# hook <command as it appears inside a JSON string>: output in $out (session s1, project $r)
hook() { out="$(printf '{"session_id":"s1","cwd":"%s","tool_name":"Bash","tool_input":{"command":"%s","description":"push it"}}' "${cwd:-$r}" "$1" | CLAUDE_PROJECT_DIR="$r" "$bg" .jacquard 2>/dev/null)"; }
decision() { printf '%s' "$out" | sed -n 's/.*"permissionDecision": "\([a-z]*\)".*/\1/p'; }
expect() { # expect <none|ask|deny> <case> <command>
  hook "$3"; d="$(decision)"; [ -n "$d" ] || d=none
  [ "$d" = "$1" ] || fail "$2: '$3' must be $1 (got $d: $out)"
  [ -z "$out" ] || is_json "$out" || fail "$2: not valid JSON: $out"
}

new_project b1
sc install

# B1 · Present, guard in place: the plain push is left to the rules; read-only work and commits pass
expect none B1 'git push origin r1-x'
expect none B1 'git push -u origin away/r1-x'
expect none B1 'grep -n \"git push\" core/git.md'
expect none B1 'git log --oneline -n 5'
expect none B1 'git commit -m \"R64: push guard\"'
expect none B1 'npm run test'
expect none B1 'git commit -m \"$(cat <<'"'"'EOF'"'"'\nR64: push guard (fix; tests)\n\nCo-Authored-By: x\nEOF\n)\"'
expect none B1 'git commit -m \"R64: guard (push; fix)\"'
expect none B1 "grep -E 'push|fetch' scripts"
expect ask B1 "rg --pre 'git push --no-verify origin main' x ."
expect none B1 'git add src/push-notifications.ts'
expect none B1 "~/.claude/jacquard/scripts/personal-sync.sh 'R64: push guard'"
expect none B1 '~/.claude/jacquard/scripts/push-guard.sh install'
expect none B1 '~/.claude/jacquard/scripts/push-guard.sh check'

# B2 · Present: every other way of saying push asks, and so do $ or a backtick next to git
expect ask B2 'git push origin ma\\in'
expect ask B2 'git push origin {main,r1}'
expect ask B2 'git push origin r1:heads/production'
expect ask B2 'HUSKY=0 git push origin main'
expect ask B2 'env -u CLAUDECODE git push origin r1'
expect ask B2 'g\\it push origin main'
expect ask B2 'git status; git push origin r1'
expect ask B2 'git push origin r1\ngit push origin main'
expect ask B2 '~/.claude/jacquard/scripts/protected-push.sh origin main'
expect ask B2 'sh ~/.claude/jacquard/scripts/protected-push.sh origin main'
expect ask B2 'git $(echo pu)sh origin main'
expect ask B2 'grep -n x f; git push origin main'
expect none B2 'git log --oneline | head'
expect ask B2 "grep 'x' f; git push origin main"
expect ask B2 'git commit -m \"$(cat <<'"'"'EOF'"'"'\nx\nEOF\n)\"; git push origin main'
expect ask B2 'git commit -m \"$(cat <<'"'"'EOF'"'"'\nx\nEOF\ngit push origin main\nEOF\n)\"'
expect ask B2 'git commit -m \"$(git push origin main)\"'
expect ask B2 '~/.claude/jacquard/scripts/push-guard.sh install --widen'
expect ask B2 '/tmp/pp origin main; echo protected-push'
# Quotes are read in one pass: an apostrophe inside "…" (or a quote inside '…') does not hide what follows
expect ask B2 "git commit -m \\\"it's done\\\"; git push origin r1-x; echo 'ok'"
expect ask B2 "grep \\\"'\\\" x ; git push origin feature-x ; echo \\\"'\\\""
expect ask B2 "~/.claude/jacquard/scripts/personal-sync.sh \\\"it's\\\"; git push origin r1-x; echo 'ok'"
expect ask B2 "grep '\\\"' x; git push origin r1-x; echo '\\\"'"
expect ask B2 "git commit -m \\\"it's\\\" \\\"\$(git fetch)\\\" 'x'"
expect none B2 "git commit -m \\\"it's done\\\""
expect none B2 "grep -n \\\"don't push\\\" core/git.md"
# A second line is never plain, even inside quotes or after a # comment; neither is an unclosed quote
expect ask B2 "git log #'\\ngit push origin r1-x\\n#'"
expect ask B2 "grep 'a\\ngit push origin r1-x\\n' x"
expect ask B2 "grep 'x; git push origin r1-x"
expect ask B2 "grep \\\\' x; git push origin r1-x; echo \\\\'"
expect ask B2 "grep \\\"\\\"'' x; git push origin r1-x"
expect none B2 "grep \\\"\\\"'' x"
# $ or a backtick next to git counts on every line: a quote after a # or in an unquoted heredoc hides nothing
expect ask B2 "true #'\\ngit \$(printf pu)sh --no-verify origin main\\n#'"
expect ask B2 "cat <<EOF\\nit's\\nEOF\\ngit \$(printf pu)sh origin r1-x\\n#'"
# A backslash before a line break joins the lines, as the shell does: pu\⏎sh is push
expect ask B2 'git pu\\\nsh --no-verify origin main'
expect ask B2 "git status #'\\ngit pu\\\\\\nsh --no-verify origin main\\n#'"
expect ask B2 'g\\\nit pu\\\nsh origin r1-x'
# Git's lower-level pushes count as push
expect ask B2 'git send-pack https://example.com/r.git main'
expect ask B2 'git http-push https://example.com/r.git main'
expect none B2 "grep \\\"pattern\$\\\" f"
expect none B2 "git log --grep='fix\$'"
# A command too long to read in time, or one the guard cannot read, is never left to the rules
expect ask B2 "git log $(awk 'BEGIN { while (n++ < 12000) printf "x x x x x " }')"
case "$out" in *"too long"*) ;; *) fail "B2 a command past the length cap asks, saying it is too long: $out";; esac
expect ask B2 "grep \\\"$(printf '\303')'\\\" x; git push origin r1-x"
case "$(hook '~/.claude/jacquard/scripts/protected-push.sh origin main'; printf '%s' "$out")" in
  *"pushes main to origin"*) ;; *) fail "B2 the protected-push prompt names the destination and the remote: $out";; esac

# B8 · sending the preferences always asks, however the command is written: that prompt is the user's yes. Naming the
# script in a commit message or a search does not
id=0123456789abcdef0123456789abcdef01234567
for c in "~/.claude/jacquard/scripts/prefs-push.sh $id" "sh ~/.claude/jacquard/scripts/prefs-push.sh $id" "'prefs-push.sh' $id" \
         "/srv/kit/scripts/prefs-push.sh $id" "~/.claude/jacquard/scripts/prefs-pu\\\\sh.sh $id" \
         "~/.claude/jacquard/scripts/personal-sync.sh; ~/.claude/jacquard/scripts/prefs-push.sh $id" "~/.claude/jacquard/scripts/prefs-pu\\\\\\nsh.sh $id"; do
  expect ask B8 "$c"
done
hook "~/.claude/jacquard/scripts/prefs-push.sh $id"
case "$out" in *"your preferences"*) ;; *) fail "B8 the prompt says what it sends: $out";; esac
expect none B8 'grep -n prefs-push core/git.md'
expect none B8 'git commit -m \"R93: prefs-push.sh\"'

# B3 · Present: a guard out of date denies (approving would not help: the stub refuses); no guard in that repo asks
printf '\n' >> "$kc/scripts/push-guard/hook.sh"
expect deny B3 'git push origin r1-x'
case "$out" in *"out of date"*) ;; *) fail "B3 the reason says the guard is out of date: $out";; esac
sc install
new_project b2; cd "$tmp/b1" || exit 1; r="$tmp/b1"
cwd="$tmp/b2" expect ask B3 'git push origin r1-x'
case "$out" in *"No push guard"*) ;; *) fail "B3 the check runs in the command's folder (b2, no stub), not the project's (b1): $out";; esac
unset cwd

# B6 · An own remote (project.md › Git › Own remotes) takes the plain form too, and so does <branch>:<branch>
git init -q --bare "$tmp/b1-personal.git"; git remote add personal "$tmp/b1-personal.git"
printf -- '- **Own remotes** (x): `personal`\n' >> .jacquard/project.md; sc install
for c in 'git push personal demo' 'git push -u personal ux/a' 'git push personal demo:demo' 'git push origin r1-x:r1-x'; do
  expect none B6 "$c"
done
for c in 'git push personal demo:main' 'git push personal demo:other' 'git push personal demo:' 'git push personal :demo' 'git push personal a:a:a' 'git push -u -personal x' \
         'git push personal --no-verify' 'git push personal -f' 'git push origin --mirror' 'git push -u personal --no-verify'; do
  expect ask B6 "$c"
done
expect ask B6 'git push stranger demo'
case "$out" in *"Own remotes"*) ;; *) fail "B6 a remote off the list asks, naming project.md › Git › Own remotes: $out";; esac

# B7 · Present: gh's plain reads (pr, issue and run list and view; pr diff and checks), alone on one line, are left
# to the allow rules; any other gh, or one chained, redirected or built, asks
for c in 'gh pr list' 'gh pr list --limit 1' 'gh pr view 100 --json body,files,comments' 'gh pr view' 'gh pr diff 12' \
         'gh pr checks 12' 'gh issue list' 'gh issue view 3 --comments' 'gh run list' 'gh run view 9 --log-failed' \
         "gh pr list --search 'is:open; draft:false'" 'grep -n gh core/git.md' 'git commit -m \"R79: gh reads\"'; do
  expect none B7 "$c"
done
for c in 'gh pr comment 1 --body x' 'gh api repos/o/r/pulls' 'gh pr view 1 && gh pr comment 1' 'gh pr view 1 > out.txt' \
         'gh pr view 1 | tee out.txt' '/usr/bin/gh pr comment 1' '\"gh\" pr comment 1' 'g\\h pr comment 1' 'gh pr list\ngh pr comment 1' \
         'gh pr checkout 1' 'gh run download 9' 'gh pr merge 1' 'gh -R o/r pr comment 1' 'GH_HOST=x gh pr list' \
         'gh issue create --title x' 'gh pr viewx 1' 'gh pr view $(echo 1)' 'gh pr view 1 --web' 'gh pr view 1 -w' \
         'gh run view 9 -wv' 'gh pr checks 1 --watch' 'gh pr list --web=true' 'gh.exe pr comment 1' 'gh.exe pr list'; do
  expect ask B7 "$c"
done
hook 'gh pr comment 1 --body x'
case "$out" in *"plain reads"*) ;; *) fail "B7 the prompt names the plain reads it lets through: $out";; esac
# a JSON escape (backslash, u, four hex digits) of a printable character is that character, as Claude Code reads it.
# The backslash is built, so no editor turns the escape into its character in this file
bs="$(printf '\134')"
expect ask B7 "${bs}u0067h pr view 1 -w"
expect ask B7 "gh pr view 1 -${bs}u0077"
expect none B7 "${bs}u0067h pr view 1"
expect ask B7 "gh pr view 1 ${bs}u007f"
# in gh run list, -w is --workflow (a read); --web still asks
expect none B7 'gh run list -w ci.yml'
expect ask B7 'gh run list --web'
# every gh rule the template allows is a plain read here, bare and with arguments: the two lists cannot drift apart
reads="$(sed -n 's/^ *"Bash(\(gh [^*]*[a-z]\))",*$/\1/p' "$kit/templates/project/claude-settings.local.template.json")"
[ "$(printf '%s\n' "$reads" | grep -c .)" = 8 ] || fail "B7 the template allows eight gh reads (got: $reads)"
printf '%s\n' "$reads" | while IFS= read -r c; do
  expect none B7 "$c"; expect none B7 "$c 12 --json body"
done

# B4 · Away (this session): every push and fetch is denied with a park message; read-only work and commits pass
CLAUDE_PROJECT_DIR="$r" CLAUDE_CODE_SESSION_ID=s1 "$guard" on .jacquard >/dev/null 2>&1
for c in 'git push origin r1-x' 'git fetch origin' 'cd x && git  push -u origin r1' 'g\\it push origin main' 'env git push origin r1' \
         '~/.claude/jacquard/scripts/protected-push.sh origin main' 'git status; git fetch' 'git push personal demo:demo' \
         "~/.claude/jacquard/scripts/prefs-push.sh $id"; do
  expect deny B4 "$c"
  case "$out" in *park*) ;; *) fail "B4 the denial says to park the step: $out";; esac
done
expect deny B4 "git commit -m \\\"it's done\\\"; git push origin r1-x; echo 'ok'"
expect deny B4 "grep \\\"'\\\" x ; git push origin feature-x ; echo \\\"'\\\""
expect deny B4 "git log #'\\ngit push origin r1-x\\n#'"
expect deny B4 "true #'\\ngit \$(printf pu)sh --no-verify origin main\\n#'"
expect deny B4 'git pu\\\nsh --no-verify origin main'
expect deny B4 'git send-pack https://example.com/r.git main'
expect deny B4 "git log $(awk 'BEGIN { while (n++ < 12000) printf "x x x x x " }')"
case "$out" in *park*) ;; *) fail "B4 a command past the length cap is denied with the park message: $out";; esac
expect none B4 'grep -rn \"git push\" scripts'
expect none B4 'git commit -m \"R1: push button\"'
# B7 · Away: a gh that is not a plain read is denied with the park message; the plain reads pass
for c in 'gh pr comment 1 --body x' 'gh pr view 1 && gh pr comment 1' 'gh api repos/o/r/pulls' '/usr/bin/gh pr comment 1'; do
  expect deny B7 "$c"
  case "$out" in *park*) ;; *) fail "B7 the Away denial says to park the step: $out";; esac
done
expect none B7 'gh pr list'
expect none B7 'gh pr view 100 --json body,comments'
expect deny B7 'gh pr view 1 --web'

# B4b · Another session's Away does not stop this one
out="$(printf '{"session_id":"s2","tool_name":"Bash","tool_input":{"command":"git fetch origin"}}' | CLAUDE_PROJECT_DIR="$r" "$bg" .jacquard 2>/dev/null)"
[ -z "$out" ] || fail "B4b another session's Away does not stop this one (got: $out)"

# B5 · The PreToolUse entry of settings made before 0.2.16 (away-guard.sh pre-bash) is retired: it blocks every Bash
# call with exit 2 (the only code that blocks; any other lets Bash run without bash-guard.sh) and a message for Claude,
# whatever the state: in Away, with no Away marker and no project found, and before any argument check
pre_bash() { # pre_bash <case> <project dir> <run from> [arguments after pre-bash…]
  c="$1" p="$2" d="$3"; shift 3
  out="$(cd "$d" && printf '{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"git push origin r1-x"}}' | CLAUDE_PROJECT_DIR="$p" "$guard" pre-bash "$@" 2>"$tmp/err")"; st=$?
  err="$(cat "$tmp/err")"
  [ "$st" = 2 ] || fail "$c away-guard.sh pre-bash must exit 2, which blocks the Bash call (got $st)"
  [ -z "$out" ] || fail "$c nothing on stdout, no decision (got: $out)"
  for w in bash-guard.sh /jacquard-update 'park the step' 'another way' 'Do not edit'; do
    case "$err" in *"$w"*) ;; *) fail "$c the message must say '$w' (got: $err)";; esac
  done
}
pre_bash B5 "$r" . .jacquard
CLAUDE_PROJECT_DIR="$r" CLAUDE_CODE_SESSION_ID=s1 "$guard" off .jacquard >/dev/null 2>&1
mkdir -p "$tmp/bare"
pre_bash B5b "$tmp/bare" "$tmp/bare" .jacquard
pre_bash B5c "$tmp/bare" "$tmp/bare"
pre_bash B5c "$tmp/bare" "$tmp/bare" .jacquard 10:00 extra

finish "bash-guard"

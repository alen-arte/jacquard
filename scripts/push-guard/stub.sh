# Jacquard push guard, sourced by push-guard.sh: what the pre-push stub says and where it goes. One definition for
# install (writes it) and check (compares the installed one with what install would write now). Needs common-core.sh
# and common.sh, run from the repo's top folder with local_dir set (local_folder).

# The kit's files the stub pins: what authorizes a push, and the one file they load (common-core.sh; never common.sh,
# so a change there stops nothing unless it changes the stub's own text). A change to any pinned file stops Claude's
# pushes until install runs again.
pinned="scripts/push-guard/hook.sh scripts/protected-push.sh scripts/common-core.sh"

# line_values <label pattern> <label>: sets vals to the names in backticks on project.md › Git's first line labelled
# "- **<label>**" or "- **<label>:**", after the label, its parenthesis right after it and the first ":" past that; so
# a ":" or a backticked word inside the parenthesis is never a value. A parenthesis holding a ")" cuts early (the
# template has none). A label line with no ":" left stops: a branch that publishes read as none would skip the overlap
# check. It sets vals rather than printing it: a die inside $(…) would end only the subshell, and install would go on.
# The Cloud remote line has the same shape: it is read only to say whether origin is the cloud remote (cloud_remote,
# the repo's own git config, names any other).
line_values() {
  vals=""
  lv="$(sed -n "/^- \*\*$1:\{0,1\}\*\*/{p;q;}" "$local_dir/project.md" 2>/dev/null)"
  [ -n "$lv" ] || return 0
  lv="$(printf '%s\n' "$lv" | sed "s/^- \*\*$1:\*\*/:/; s/^- \*\*$1\*\*//; s/^ *([^)]*)//")"
  case "$lv" in *:*) ;; *) die "project.md › Git › $2: no \":\" after the label, so its values cannot be read: nothing installed" ;; esac
  vals="$(printf '%s\n' "${lv#*:}" | grep -o '`[^`]*`' | tr -d '`' | tr '\n' ' ')"
}

# entry_ok <entry>: a branch name starting with a letter or digit, or <prefix>/* (one *, last, after a /: every
# branch under the prefix, at any depth); one_of <entry>: a branch it covers (the entry itself, or one under the prefix)
one_of() { case "$1" in */\*) printf '%sx' "${1%\*}" ;; *) printf '%s' "$1" ;; esac; }
entry_ok() { e="$(one_of "$1")"; case "$e" in [!A-Za-z0-9]*) return 1 ;; esac; branch_ok "$e"; }
# overlap <entry> <entry>: some branch matches both, case ignored (a case-insensitive file system mixes them up)
overlap() { ov1="$(lower "$1")"; ov2="$(lower "$2")"; entry_matches "$ov1" "$ov2" || entry_matches "$ov2" "$ov1"; }

# read_values: from <local>/project.md › Git, the main branch, the free branches and the own remotes; and the cloud
# remote (cloud_remote: the repo's own git config, which only the user sets). Sets main, free, trusted (the remotes Claude's
# free and work branches may go to: origin, the own remotes, the cloud remote, each one this repo has).
# No main branch named: main (everything not free is protected anyway). No free entry may match the main branch,
# master or a branch that publishes; publish entries follow the same grammar, and never take a work branch's form.
read_values() {
  main="$(main_branch "$local_dir")"
  line_values 'Free branches' 'Free branches'; free="${vals% }"
  line_values 'Branches that publish or deploy' 'Branches that publish or deploy'; publish="$vals"
  line_values 'Branches only the user pushes[^*:]*' 'Branches only the user pushes'; publish="$publish$vals"
  branch_ok "$main" || die "project.md › Git names an unusual main branch: $(printf '%s' "$main" | plain)"
  for p in $publish; do
    entry_ok "$p" || die "project.md › Git: unusual branch that publishes $(printf '%s' "$p" | plain)"
    work_branch "$(lower "$(one_of "$p")")" &&
      die "project.md › Git: $p, a branch that publishes, has a work branch's form (core/git.md › Branches), which Claude pushes without asking: rename it; nothing installed"
  done
  for b in $free; do
    entry_ok "$b" || die "project.md › Git: unusual free branch $(printf '%s' "$b" | plain) (a name, or <prefix>/*)"
    for m in main master "$main"; do
      overlap "$b" "$m" && die "project.md › Git lists $b as free, which covers the main branch: it always asks, nothing installed"
    done
    for p in $publish; do
      overlap "$b" "$p" && die "project.md › Git: free $b and $p, a branch that publishes, overlap: nothing installed"
    done
  done
  line_values 'Own remotes' 'Own remotes'; own="$vals"
  trusted="origin"
  for x in $own; do
    remote_ok "$x" && [ "$x" != origin ] || die "project.md › Git › Own remotes: unusual remote $(printf '%s' "$x" | plain) (a remote's name, never origin)"
    [ -n "$(git config --get "remote.$x.url")" ] || die "project.md › Git › Own remotes names $x, a remote this repo does not have"
    trusted="$trusted $x"
  done
  x="$(cloud_remote)"
  if [ -n "$x" ] && [ "$x" != origin ]; then
    remote_ok "$x" || die "git config jacquard.cloudRemote is an unusual remote name: $(printf '%s' "$x" | plain)"
    case " $trusted " in *" $x "*) ;; *) trusted="$trusted $x" ;; esac
  fi
  # cloudr: where a cloud session's claude/… branches go without asking: the cloud remote, when this project syncs
  # with the cloud (git config, or project.md › Git › Cloud remote naming origin); none otherwise
  cloudr="$x"
  if [ -z "$cloudr" ]; then line_values 'Cloud remote' 'Cloud remote'; [ "${vals% }" != origin ] || cloudr=origin; fi
}
# urls_pinned: <remote>=<sum of the URL git pushes to> for each trusted remote this repo has, on one line. The hook
# compares the URL git hands it, so a pushurl or insteadOf added later, or a URL typed in the command, is not trusted.
urls_pinned() {
  for x in $trusted; do
    u="$(git remote get-url --push "$x" 2>/dev/null)" || continue
    printf '%s=%s ' "$x" "$(str_sum "$u" $tool)"
  done
}
# urls_shown: each trusted remote with its URL, credentials left out, for the user to judge a widening
urls_shown() { for x in $trusted; do printf '%s %s; ' "$x" "$(git remote get-url --push "$x" 2>/dev/null | sed 's|//[^@/]*@|//|' | plain)"; done; }

# hook_target: where git looks for pre-push. Sets target and husky (1 when husky v9 runs the hooks). Any other
# core.hooksPath: refuse (git would never run a stub written elsewhere).
hook_target() {
  hp="$(git config --get core.hooksPath)"
  case "$hp" in
    "") husky=0; target="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)/hooks/pre-push" ;;
    .husky/_) husky=1; target="$(pwd -P)/.husky/pre-push" ;;
    *) die "core.hooksPath is $(printf '%s' "$hp" | plain): git would not run the push guard there" ;;
  esac
}

# The tool that checks sha256 sums, by absolute path (the stub runs with PATH=/usr/bin:/bin).
sum_tool() {
  if [ -x /usr/bin/sha256sum ]; then echo "/usr/bin/sha256sum"; elif [ -x /usr/bin/shasum ]; then echo "/usr/bin/shasum -a 256"
  else die "no sha256sum or shasum in /usr/bin: cannot pin the kit's files"; fi
}
# The pinned files' sum lines as the tool prints them, each in single quotes, on one line (paths have no quotes)
sums_quoted() { for f in $pinned; do $tool "$kit/$f"; done | sed "s/.*/'&'/" | tr '\n' ' '; }
# Pinned in the stub's comments, compared by check: husky's own runner files, and every remote's URL (a sum, so a URL
# with a token in it is never written down)
husky_sums() { [ "$husky" = 1 ] || return 0; $tool .husky/_/h .husky/_/pre-push | awk '{ printf "%s ", $1 }'; }
remotes_sum() { git config --get-regexp '^remote\..*\.url$' | LC_ALL=C sort | $tool | cut -d' ' -f1; }

# stub_kind: what the file at $target is. 0: a Jacquard stub (its privacy line sets privacy=1), 1: the kit repo's old
# privacy stub (sets privacy=1), 2: someone else's hook.
stub_kind() {
  if sed -n 2p "$target" | grep -q '^# Jacquard push guard:'; then grep -q "/scripts/hooks/pre-push' " "$target" && privacy=1; return 0; fi
  [ "$(grep -c . "$target")" = 2 ] && grep -qx 'exec ".*/\.claude/jacquard/scripts/hooks/pre-push" "\$@"' "$target" && { privacy=1; return 1; }
  return 2
}
# stub_value <name>: a value the installed stub holds (JQ_MAIN, JQ_FREE, JQ_LOCAL), or a pinned comment (husky, remotes)
stub_value() { sed -n "s/.* $1='\([^']*\)'.*/\1/p; s/^# $1: //p" "$target" | head -n 1; }

# widening: the stub install would write lets more through than the one at $target ($kind from stub_kind): another main
# branch or local folder, a new free branch, changed husky runner files or remote URLs; with no Jacquard stub there,
# any free branch or husky. Claude may only re-pin; widening asks (install --widen).
widening() {
  if [ "$kind" != 0 ]; then [ -n "$free" ] || [ "$husky" = 1 ] || [ "$trusted" != origin ] || [ -n "$cloudr" ]; return; fi
  [ "$(stub_value JQ_MAIN)" = "$main" ] && [ "$(stub_value JQ_LOCAL)" = "$(pwd -P)/$local_dir" ] || return 0
  [ -z "$cloudr" ] || [ "$(stub_value JQ_CLOUD)" = "$cloudr" ] || return 0
  [ "$(stub_value husky)" = "$(husky_sums)" ] && [ "$(stub_value remotes)" = "$(remotes_sum)" ] || return 0
  old=" $(stub_value JQ_FREE) "
  for b in $free; do case "$old" in *" $b "*) ;; *) return 0 ;; esac; done
  grep -q " JQ_URLS='" "$target" || return 1   # a stub from before own remotes let free branches go anywhere
  old=" $(stub_value JQ_URLS) "
  for u in $(urls_pinned); do case "$old" in *" $u "*) ;; *) return 0 ;; esac; done
  return 1
}

# stub_text <privacy 0|1> <husky sums> <remotes sum>: the stub. Its values are the paths and names validated above, in
# single quotes. The ref lines stay in memory (a file could be rewritten between the check and the push).
stub_text() {
  sh_exe="$(readlink -f /bin/sh 2>/dev/null || echo /bin/sh)"
  for v in "$kit" "$(pwd -P)/$local_dir" "$sh_exe"; do
    case "$v" in *"'"*|*'
'*) die "a path with a quote or a line break cannot go in the stub: $(printf '%s' "$v" | plain)" ;; esac
  done
  cat <<EOF
#!/bin/sh
# Jacquard push guard: written by push-guard.sh install from the installed kit and project.md › Git. Never edit it:
# /jacquard-update writes it again. A push run by Claude goes through the kit's check; yours from a terminal does not.
# husky: $2
# remotes: $3
PATH=/usr/bin:/bin
export PATH
in="\$(cat)"
if [ -n "$(for m in $claude_markers; do printf '${%s:-}' "$m"; done)" ]; then
  printf '%s\n' $(sums_quoted) | $tool -c --status - 2>/dev/null ||
    { echo "✗ Jacquard push guard: the installed kit changed since this hook was written: push refused. Run /jacquard-update, or push from your terminal." >&2; exit 1; }
  printf '%s\n' "\$in" | JQ_MAIN='$main' JQ_FREE='$free' JQ_CLOUD='$cloudr' JQ_URLS='$(urls_pinned)' JQ_SUM='$tool' JQ_LOCAL='$(pwd -P)/$local_dir' JQ_SH_EXE='$sh_exe' /bin/sh '$kit/scripts/push-guard/hook.sh' "\$@" || exit 1
fi
EOF
  [ "$1" = 1 ] && printf "printf '%%s\\\\n' \"\$in\" | '%s/scripts/hooks/pre-push' \"\$@\"\n" "$kit"
  return 0
}

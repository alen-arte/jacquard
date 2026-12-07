#!/bin/bash
# Jacquard: a Claude Code cloud environment's setup script. `cloud.sh setup-script` prints it on the computer, with
# the values below filled in; the user pastes it into the environment's Setup script field. It runs as root before
# each session. It finds the one attached project repo that has a cloud-session.json in the attached personal layer
# (or uses the one printed inside), installs the kit at that file's version from the fixed address below, and writes
# the user's settings and instructions. It never stops the session and never prints a setting's value: what it did
# goes to ~/jacquard-setup.txt.
KIT_URL='@KIT_URL@'        # the kit's public repo: fixed here, never read from the layer
KIT_MIN='@KIT_MIN@'        # never a kit older than the one that printed this script
KIT_REPO='@KIT_REPO@'      # the kit's own repo is never worked in a cloud session
EMBEDDED_NAME='@EMBEDDED_NAME@'
attached_root=/home        # the cloud attaches each repo of the session as a folder of the user's home
attached="${JQ_USER_HOME:-$attached_root/user}"   # JQ_USER_HOME: the tests' stand-in; the cloud never sets it
log="$HOME/jacquard-setup.txt"
note() { printf '%s\n' "$*" >> "$log"; }
embedded="$(cat <<'JACQUARD_CLOUD_SESSION_JSON'
@EMBEDDED@
JACQUARD_CLOUD_SESSION_JSON
)"

# text_field <json file> <key>: a top-level text field, or nothing
text_field() {
  python3 -c 'import json, sys
try: v = json.load(open(sys.argv[1])).get(sys.argv[2])
except Exception: v = None
print(v if isinstance(v, str) else "")' "$1" "$2" 2>/dev/null
}
# repo_of <folder>: owner/repo of the folder's origin, in lower case, whatever form its address has
repo_of() { git -C "$1" remote get-url origin 2>/dev/null | sed -E 's#\.git$##; s#/+$##; s#.*[:/]([^/:]+/[^/:]+)$#\1#' | tr 'A-Z' 'a-z'; }
# at_least <version> <minimum>
at_least() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, "."); split(b, y, "."); for (i = 1; i <= 3; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 } exit 0 }'; }

install_kit() {
  : > "$log"; note "Jacquard setup · $(date -u +%FT%TZ)"
  layer="$attached/jacquard-personal"
  # the candidates: <project> <its cloud-session.json>, one per line
  cands="$HOME/.jacquard-candidates"; : > "$cands"
  if [ -n "$embedded" ]; then
    json="$HOME/.jacquard-cloud-session.json"; printf '%s\n' "$embedded" > "$json"
    printf '%s %s\n' "$EMBEDDED_NAME" "$json" > "$cands"
  else
    for f in "$layer"/projects/*/cloud-session.json; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      n="${f%/cloud-session.json}"; n="${n##*/}"
      printf '%s %s\n' "$n" "$f" >> "$cands"
    done
  fi
  # the one attached repo whose origin is a candidate's repo
  found=0
  while read -r n f; do
    [[ "$n" =~ ^[a-z0-9][a-z0-9._-]*$ ]] || continue
    want="$(text_field "$f" repo | tr 'A-Z' 'a-z')"; [ -n "$want" ] || continue
    for d in "$attached"/*/; do
      [ -d "$d.git" ] && [ "${d%/}" != "$layer" ] && [ "$(repo_of "$d")" = "$want" ] || continue
      found=$((found + 1)); name="$n"; json="$f"; repo="$want"; dir="${d%/}"
    done
  done < "$cands"
  rm -f "$cands"
  [ "$found" = 1 ] || { note "no attached project with a cloud-session.json, or more than one ($found): nothing installed"; return; }

  kitv="$(text_field "$json" kit)"
  [[ "$kitv" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { note "$name: unusual kit version: nothing installed"; return; }
  at_least "$kitv" "$KIT_MIN" || { note "$name: kit $kitv is older than this script's minimum $KIT_MIN: nothing installed"; return; }
  [ "$repo" != "$(printf '%s' "$KIT_REPO" | tr 'A-Z' 'a-z')" ] || { note "the kit's own repo: nothing installed"; return; }

  k="$HOME/.claude/jacquard"; rm -rf "$k"; mkdir -p "$HOME/.claude"
  git clone -q --depth 1 --branch "v$kitv" "$KIT_URL" "$k" >> "$log" 2>&1 || { note "could not fetch the kit v$kitv: nothing installed"; return; }
  python3 "$k/scripts/cloud/settings.py" write "$json" "$HOME/.claude/settings.json.new" "$name" \
    "$k/templates/project/claude-settings.local.template.json" "$dir" >> "$log" 2>&1 \
    || { note "$name: its cloud-session.json or its folder was refused: nothing installed"; rm -rf "$k" "$HOME/.claude/settings.json.new"; return; }
  mv "$HOME/.claude/settings.json.new" "$HOME/.claude/settings.json"
  mkdir -p "$HOME/repos" "$HOME/.claude/skills" "$HOME/.claude/agents"
  ln -sfn "$layer" "$HOME/repos/jacquard-personal"
  cp -R "$k/skills/." "$HOME/.claude/skills/"; cp "$k/agents/"*.md "$HOME/.claude/agents/"
  cat > "$HOME/.claude/CLAUDE.md" <<EOF
# Jacquard (cloud session)

@~/.claude/jacquard/core/standards.md
@~/repos/jacquard-personal/preferences.md
@~/repos/jacquard-personal/projects/$name/index.md

This is a cloud session: \`core/git.md\` › Cloud sync › In a cloud session. The project's repo is \`$dir\`: git and
the kit's scripts run there (\`cd\` there first, as a command of its own), and every subagent's prompt names that
folder, since a subagent starts in the session's folder. When the session starts outside the repo, the repo's own
\`CLAUDE.md\`, \`.claude/settings.json\` and \`.mcp.json\` do not load: read its \`CLAUDE.md\` before working on its code.
EOF
  note "kit v$kitv installed for $name"
}
install_kit
exit 0

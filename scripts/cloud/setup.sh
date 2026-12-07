# Jacquard cloud sync, sourced by cloud.sh: what a cloud session of this project gets. `setup` writes the project's
# cloud-session.json in the personal layer (the cloud repo, the local folder, the kit version, the project's own
# permission rules); `setup-script` prints the cloud environment's script (env-script.sh), with the kit's address and
# minimum version fixed inside, so nothing in the layer can choose another kit.

template="$kit/templates/project/claude-settings.local.template.json"
# kit_slug: owner/repo of the installed kit's origin, or nothing
kit_slug() { github_slug "$(git -C "$kit" remote get-url origin 2>/dev/null)"; }
# session_json <owner/repo>: the cloud-session.json this computer would write now
session_json() { python3 "$parts/settings.py" json "$repo/.claude/settings.local.json" "$template" "$1" "$local_dir" "$(kit_version "$kit")" "${proj##*/}"; }
# rules_of <json text>: "<deny|ask>: <rule>", one per line
rules_of() {
  printf '%s\n' "$1" | python3 -c 'import json, sys; d = json.load(sys.stdin)
for k in ("deny", "ask"):
    for r in d["permissions"][k]: print(f"{k}: {r}")' 2>/dev/null
}

setup() {
  private_remote   # the repo the cloud attaches: private, only the user; sets slug
  [ "$(lower "$slug")" != "$(lower "$(kit_slug)")" ] || die "this is the kit's own repo, which is never worked in a cloud session: nothing written"
  cloud_local_ok "$local_dir" || die "a cloud session cannot use $local_dir as the local folder (a folder name that starts with a dot is .jacquard only): nothing written"
  v="$(kit_version "$kit")"; [ -n "$v" ] || die "the installed kit has no version in its CHANGELOG: nothing written"
  git -C "$kit" tag --points-at HEAD | grep -qxF "v$v" \
    || die "the installed kit is not at its tag v$v, so a cloud session would get another kit: install it from the tag (INSTALL.md), then run this again. Nothing written"
  new="$(session_json "$slug")" || die "could not read this project's permissions: nothing written"
  f="$proj/cloud-session.json"
  [ ! -L "$f" ] || die "$local_dir/cloud-session.json is a link: nothing written"
  old=""; [ ! -f "$f" ] || old="$(cat "$f")"
  [ "$old" != "$new" ] || { echo "✓ $local_dir/cloud-session.json is up to date"; return 0; }
  printf '%s\n' "$new" > "$f"
  echo "✓ $local_dir/cloud-session.json written: cloud sessions of $slug get kit $v and the local folder $local_dir, with the kit's rules plus the project's own. What changed:"
  rules_of "$old" | sort > "$tmp_old"; rules_of "$new" | sort > "$tmp_new"
  { comm -13 "$tmp_old" "$tmp_new" | sed 's/^/added /'; comm -23 "$tmp_old" "$tmp_new" | sed 's/^/removed /'; } | plain | capped 40
  echo "Next: personal-sync.sh backs it up, so the next cloud session finds it."
}

# setup_script [<project>]: the environment's script; with a project, its cloud-session.json inside (one environment
# per project, when the cloud cannot read the attached layer before the session), checked and rewritten as JSON first
setup_script() {
  ks="$(kit_slug)"
  case "$(git -C "$kit" remote get-url origin 2>/dev/null)" in https://github.com/*) ;; *) ks="" ;; esac
  [ -n "$ks" ] || die "the installed kit's origin is not a GitHub https address, which a cloud environment could fetch: nothing printed"
  [ "$(gh repo view "$ks" --json visibility -q .visibility 2>/dev/null)" = PUBLIC ] \
    || die "the kit's repo $ks is not public (or could not be checked): a cloud environment could not fetch it. Nothing printed"
  v="$(kit_version "$kit")"; [ -n "$v" ] || die "the installed kit has no version in its CHANGELOG: nothing printed"
  : > "$tmp_new"; en=""
  if [ -n "${1:-}" ]; then
    project_ok "$1" || die "unusual project name: nothing printed"
    f="$layer/projects/$1/cloud-session.json"
    [ -f "$f" ] && [ ! -L "$f" ] || die "no cloud-session.json for $1: run cloud.sh setup in that project first. Nothing printed"
    python3 "$parts/settings.py" normal "$f" "$1" > "$tmp_new" || die "$1's cloud-session.json is not one this kit writes: run cloud.sh setup there again. Nothing printed"
    en="$1"
  fi
  EMB="$tmp_new" awk -v url="https://github.com/$ks.git" -v min="$v" -v krepo="$ks" -v name="$en" '
    /^@EMBEDDED@$/ { while ((getline l < ENVIRON["EMB"]) > 0) print l; next }
    { gsub(/@KIT_URL@/, url); gsub(/@KIT_MIN@/, min); gsub(/@KIT_REPO@/, krepo); gsub(/@EMBEDDED_NAME@/, name); print }
  ' "$parts/env-script.sh"
}

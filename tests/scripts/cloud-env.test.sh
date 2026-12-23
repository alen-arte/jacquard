#!/bin/sh
# Tests for what runs on the cloud's machine: the environment's script `cloud.sh setup-script` prints, the settings it
# writes (cloud/settings.py) and the cloud's session start (cloud/bootstrap.sh). Setup: cloud-lib.sh, then this
# project's cloud-session.json and the general script, as `cloud.sh setup` and `setup-script` leave them.
. "$(dirname "$0")/cloud-lib.sh"
run setup || fail "setup fails: $(cat "$tmp/out")"
GH_VISIBILITY=PUBLIC run setup-script || fail "setup-script fails: $(cat "$tmp/out")"
cp "$tmp/out" "$tmp/env.sh"
(cd "$layer" && git add -A && git commit -q -m setup && git push -q origin main)
tpl="$kit/templates/project/claude-settings.local.template.json"

# U4 the general script: finds the one attached project with a cloud-session.json, installs the kit at its version,
# links the layer, writes the user's settings and instructions; it never stops the session
cloud_box u4; env_run "$tmp/env.sh" || fail "U4 the script exits 0: $(cat "$tmp/out")"
[ "$(git -C "$rh/.claude/jacquard" describe --tags 2>/dev/null)" = v9.9.9 ] || fail "U4 the kit is installed at v9.9.9"
[ "$(readlink "$rh/repos/jacquard-personal")" = "$uh/jacquard-personal" ] || fail "U4 the layer is linked where the kit expects it"
[ -f "$rh/.claude/skills/away/SKILL.md" ] && [ -f "$rh/.claude/agents/jacquard-qa-reviewer.md" ] || fail "U4 skills and agents copied"
s="$rh/.claude/settings.json"
grep -q 'npx supabase db reset' "$s" || fail "U4 the project's own deny rule is in the settings"
grep -q '"Bash(git clean\*)"' "$s" || fail "U4 the kit's deny rules are in the settings"
grep -q 'cloud-session.json' "$s" || fail "U4 cloud-session.json cannot be edited there"
grep -q "bootstrap.sh" "$s" && grep -q "'notes' 'demo' '$uh/demo'" "$s" || fail "U4 the session start runs the bootstrap with the local folder, the project and the project's folder"
# the rules a computer writes as /path name the session's folder in the cloud: these cover the repo wherever it is
for r in 'Edit(**/.git/**)' 'Edit(**/.husky/pre-push)' 'Edit(**/.husky/_/**)' 'Edit(**/away/.away-active)' \
  'Edit(~/repos/jacquard-personal/projects/*/away/.away-active)'; do
  [ "$(jget "$s" '["permissions"]["deny"]' | grep -cF "\"$r\"")" = 1 ] || fail "U4 $r is denied in the cloud"
done
jget "$s" '["permissions"]["ask"]' | grep -qF '"Edit(**/.claude/**)"' || fail "U4 the repo's own .claude asks in the cloud"
grep -q 'bash-guard.sh' "$s" && grep -q 'away-guard.sh' "$s" || fail "U4 the kit's guards are hooks there"
# gh: its plain reads run there as on the computer, with bash-guard.sh asking for every other gh (a PreToolUse hook)
jget "$s" '["hooks"]["PreToolUse"]' | grep -q 'bash-guard.sh' || fail "U4 bash-guard.sh runs before every command there"
for r in 'Bash(gh pr list *)' 'Bash(gh pr view)' 'Bash(gh run view *)'; do
  jget "$s" '["permissions"]["allow"]' | grep -qF "\"$r\"" || fail "U4 the gh read $r runs without asking there"
done
jget "$s" '["permissions"]["ask"]' | grep -qF '"Bash(gh *)"' && fail "U4 no kit ask rule hides the gh reads there"
jget "$s" '["permissions"]["ask"]' | grep -qF '"Bash(gh pr merge*)"' || fail "U4 gh's writing families ask there too"
grep -q 'protected-push.sh' "$s" && [ "$(jget "$s" '["permissions"]["ask"]' | grep -c protected-push)" = 0 ] || fail "U4 a protected push is denied there, not asked"
c="$rh/.claude/CLAUDE.md"
grep -qx '@~/.claude/jacquard/core/standards.md' "$c" && grep -qx '@~/repos/jacquard-personal/preferences.md' "$c" \
  && grep -qx '@~/repos/jacquard-personal/projects/demo/index.md' "$c" || fail "U4 the instructions import the kit, the preferences and the project's index: $(cat "$c")"
grep -qF "\`$uh/demo\`" "$c" || fail "U4 the instructions name the project's folder, where git and the kit's scripts run: $(cat "$c")"
[ -s "$rh/jacquard-setup.txt" ] || fail "U4 the script writes its log"

# U5 no project found, or two: it says so in its log, installs nothing, exits 0
cloud_box u5; rm -rf "$uh/demo"; env_run "$tmp/env.sh" || fail "U5 the script exits 0 with no project"
[ -e "$rh/.claude/settings.json" ] && fail "U5 no settings without a project"
grep -q 'no attached project' "$rh/jacquard-setup.txt" || fail "U5 the log says why: $(cat "$rh/jacquard-setup.txt")"
cloud_box u5b; git clone -q "$url" "$uh/demo-again"; env_run "$tmp/env.sh"
[ -e "$rh/.claude/settings.json" ] && fail "U5 no settings with two matching projects"

# U6 a cloud-session.json the script refuses: a kit below its minimum, a dangerous local folder, the kit's own repo
bad_json() {  # <case> <python edit of d>
  cloud_box "$1"
  python3 -c 'import json,sys; f=sys.argv[1]; d=json.load(open(f)); exec(sys.argv[2]); json.dump(d, open(f,"w"))' \
    "$uh/jacquard-personal/projects/demo/cloud-session.json" "$2"
  env_run "$tmp/env.sh" || fail "$1 the script exits 0"
  [ -e "$rh/.claude/settings.json" ] && fail "$1 nothing installed ($2)"
}
(cd "$kr" && git tag v9.9.8)   # an older kit that exists: only the minimum keeps it out
bad_json U6a 'd["kit"]="9.9.8"'
bad_json U6b 'd["local"]=".claude"'
bad_json U6g 'd["local"]=".idea"'
bad_json U6c 'd["local"]="../x"'
bad_json U6d 'd["kit"]="9.9.9; touch /tmp/x"'
bad_json U6e 'd["permissions"]["deny"]="Bash(*)"'
cloud_box U6f; (cd "$uh/demo" && git remote set-url origin "git${at}github.com:me/jacquard.git")
python3 -c 'import json,sys; f=sys.argv[1]; d=json.load(open(f)); d["repo"]="me/jacquard"; json.dump(d, open(f,"w"))' "$uh/jacquard-personal/projects/demo/cloud-session.json"
env_run "$tmp/env.sh"; [ -e "$rh/.claude/settings.json" ] && fail "U6f nothing installed for the kit's own repo"

# U7 one environment per project: the script holds the file, and works without the layer on disk
GH_VISIBILITY=PUBLIC run setup-script demo || fail "U7 setup-script demo fails: $(cat "$tmp/out")"
cp "$tmp/out" "$tmp/env-demo.sh"
grep -q 'npx supabase db reset' "$tmp/env-demo.sh" || fail "U7 the file is inside"
cloud_box u7; rm -rf "$uh/jacquard-personal"; env_run "$tmp/env-demo.sh" || fail "U7 the script exits 0"
grep -q 'npx supabase db reset' "$rh/.claude/settings.json" 2>/dev/null || fail "U7 the settings come from the file inside"
run setup-script nope && fail "U7 setup-script takes a project with no cloud-session.json"

# U8 the cloud's session start: links the local folder into the layer, inside the project's repo (kept out of git) and,
# when the session works in the folder that holds the attached repos, there too; then the kit's jobs. Outside the
# cloud it does nothing
cloud_box u8; env_run "$tmp/env.sh"
echo '{"source":"startup"}' | HOME="$rh" CLAUDE_PROJECT_DIR="$uh" sh "$rh/.claude/jacquard/scripts/cloud/bootstrap.sh" notes demo "$uh/demo" >/dev/null 2>&1
[ -e "$uh/demo/notes" ] || [ -e "$uh/notes" ] && fail "U8 nothing outside the cloud"
# two repos attached: the session works in the folder that holds them (as the cloud showed)
boot "$uh" notes demo "$uh/demo" || fail "U8 the bootstrap exits 0: $(cat "$tmp/out")"
[ "$(readlink "$uh/demo/notes")" = "$(tgt)" ] || fail "U8 the local folder is linked in the project's repo"
grep -qx '/notes' "$uh/demo/.git/info/exclude" || fail "U8 the link is kept out of git"
[ "$(readlink "$uh/notes")" = "$(tgt)" ] || fail "U8 the local folder is linked in the session's folder too, for the hooks"
[ -e "$uh/.git" ] && fail "U8 nothing git-like written in the session's folder"
out_has 'kit 0.0.0' || fail "U8 the kit's session-start jobs ran (version line): $(cat "$tmp/out")"
out_has "personal-sync.sh --start from $uh/demo" || fail "U8 no reminder to bring what other sessions left: $(cat "$tmp/out")"
# one repo attached: the session works in the repo; one link
cloud_box u8b; env_run "$tmp/env.sh"
boot "$uh/demo" notes demo "$uh/demo" || fail "U8b the bootstrap exits 0"
[ "$(readlink "$uh/demo/notes")" = "$(tgt)" ] || fail "U8b the local folder is linked in the repo"
[ -e "$uh/notes" ] && fail "U8b no second link when the session works in the repo"
# U8c a project folder it cannot trust: never linked anywhere, said in one line. The folders are written with $uh in
# single quotes, read once this case's machine exists; <prepare> makes what the case needs there
odd_dir() {  # <case> '<session folder>' '<project folder>' ['<prepare>']
  cloud_box "$1"; env_run "$tmp/env.sh"; eval "${4:-:}"
  eval "_s=\"$2\" _d=\"$3\""
  boot "$_s" notes demo "$_d" || fail "$1 the bootstrap exits 0"
  find "$uh" -maxdepth 2 -name notes | grep -q . && fail "$1 nothing linked ($_d)"
  out_has 'nothing linked' || fail "$1 says so: $(cat "$tmp/out")"
}
odd_dir U8c1 '$uh' 'demo'                              # not a full path
odd_dir U8c2 '$uh' '$uh/demo/../demo'                  # a .. part
odd_dir U8c3 '$uh' '$uh/de mo' 'git clone -q "$url" "$uh/de mo"'   # an unusual character, in a real repo
odd_dir U8c4 '$uh/jacquard-personal' '$uh/demo'        # not the session's folder nor one level under it
odd_dir U8c5 '$uh' ''                                  # missing
odd_dir U8c6 '$uh' '$uh/plain' 'mkdir "$uh/plain"'     # not a repo
odd_dir U8c7 '$uh' '$uh/fake' 'mkdir "$uh/fake"; ln -s "$uh/demo/.git" "$uh/fake/.git"'   # .git is a link
grep -qx '/notes' "$uh/demo/.git/info/exclude" 2>/dev/null && fail "U8c7 no exclude written through a .git link"
odd_dir U8c8 '$uh/demo/..' '$uh/demo/../demo'          # a .. part, even one level under a session's folder that has one
odd_dir U8c9 '$uh' '$uh/.demo' 'git clone -q "$url" "$uh/.demo"'  # a part starting with a dot, in a real repo
odd_dir U8c10 '$uh' '$uh/jacquard-personal'            # the layer's folder, a real repo
# U8d the repo already holds something by the local folder's name: the links would disagree, so neither is made
cloud_box U8d; env_run "$tmp/env.sh"; echo tracked > "$uh/demo/notes"
boot "$uh" notes demo "$uh/demo" || fail "U8d the bootstrap exits 0"
[ "$(cat "$uh/demo/notes")" = tracked ] || fail "U8d the repo's own file is left as it was"
[ -e "$uh/notes" ] || [ -L "$uh/notes" ] && fail "U8d no second link when the repo's is not the expected one"
out_has 'not the link' || fail "U8d says so: $(cat "$tmp/out")"
out_has 'personal-sync.sh --start' && fail "U8d reminds to bring documents that are not linked here: $(cat "$tmp/out")"
# U8e a local folder named like an attached repo (the project's own folder, or the layer) is refused
for l in demo jacquard-personal; do
  cloud_box "U8e-$l"; env_run "$tmp/env.sh"
  boot "$uh" "$l" demo "$uh/demo"
  [ -L "$uh/demo/$l" ] || [ "$(readlink "$uh/$l" 2>/dev/null)" = "$(tgt)" ] && fail "U8e a local folder named $l is never linked"
done
cloud_box U8f; env_run "$tmp/env.sh"
boot "$uh" ../x demo "$uh/demo"; [ -e "$uh/x" ] || [ -L "$uh/demo/../x" ] && fail "U8f an unusual local folder is never linked"

# U9 settings.py write refuses a file it cannot trust: nonzero, nothing written
printf '{"repo":"me/demo","local":"notes","kit":"9.9.9","permissions":{"deny":[1],"ask":[]}}' > "$tmp/bad.json"
python3 "$kit/scripts/cloud/settings.py" write "$tmp/bad.json" "$tmp/s.json" demo "$tpl" /srv/box/demo 2>/dev/null \
  && fail "U9 settings.py write takes a rule that is not text"
[ -e "$tmp/s.json" ] && fail "U9 nothing written"
# U9b nor a project folder it cannot put in a command as it is: not a full path, a part starting with a dot, a double
# slash, an unusual character, the layer's folder; nor a local folder named like the project's folder or the layer
printf '{"repo":"me/demo","local":"notes","kit":"9.9.9","permissions":{"deny":[],"ask":[]}}' > "$tmp/ok.json"
odd_folders='demo /srv/box/../demo /srv/./demo /srv/.x/demo /srv//demo /srv/box/demo/ /srv/box/jacquard-personal'
for d in $odd_folders "/srv/de mo" "/srv/x'y" '/srv/$(id)'; do
  python3 "$kit/scripts/cloud/settings.py" write "$tmp/ok.json" "$tmp/s.json" demo "$tpl" "$d" 2>/dev/null \
    && fail "U9b settings.py write takes the project folder $d"
  [ -e "$tmp/s.json" ] && fail "U9b nothing written ($d)"
done
for l in demo jacquard-personal; do
  printf '{"repo":"me/demo","local":"%s","kit":"9.9.9","permissions":{"deny":[],"ask":[]}}' "$l" > "$tmp/l.json"
  python3 "$kit/scripts/cloud/settings.py" write "$tmp/l.json" "$tmp/s.json" demo "$tpl" /srv/box/demo 2>/dev/null \
    && fail "U9b settings.py write takes the local folder $l"
  rm -f "$tmp/s.json"
done
python3 "$kit/scripts/cloud/settings.py" write "$tmp/ok.json" "$tmp/s.json" demo "$tpl" /srv/box/demo \
  || fail "U9b settings.py write takes a plain project folder"

# U10 the folder rules are the same in the shell and in settings.py. The local folder: a tool's folder, in any case,
# refused by both
for l in .git .github .claude .husky .vscode .devcontainer .config .cache .Claude .VSCODE .idea .jacquard notes; do
  printf '{"repo":"me/demo","local":"%s","kit":"9.9.9","permissions":{"deny":[],"ask":[]}}' "$l" > "$tmp/l.json"
  py=0; python3 "$kit/scripts/cloud/settings.py" write "$tmp/l.json" "$tmp/l-out.json" demo "$tpl" /srv/box/demo 2>/dev/null || py=1
  shl=0; (. "$kit/scripts/common-core.sh"; . "$kit/scripts/common.sh"; cloud_local_ok "$l") || shl=1
  [ "$py" = "$shl" ] || fail "U10 settings.py and the shell disagree on $l"
  case "$l" in .jacquard|notes) [ "$py" = 0 ] || fail "U10 $l is a usual local folder" ;; *) [ "$py" = 1 ] || fail "U10 $l is refused" ;; esac
done
# the project folder, with a usual local folder and with one named like an attached repo
for d in $odd_folders /srv/box/demo /srv/box/de.mo "/srv/de mo" "/srv/x'y" '/srv/$(id)' /; do
  for l in notes demo jacquard-personal; do
    py=0; python3 "$kit/scripts/cloud/settings.py" folder "$d" "$l" || py=1
    shl=0; (. "$kit/scripts/common-core.sh"; . "$kit/scripts/common.sh"; cloud_folder_ok "$d" "$l") || shl=1
    [ "$py" = "$shl" ] || fail "U10 settings.py and the shell disagree on the project folder $d with $l"
  done
done

finish cloud-env

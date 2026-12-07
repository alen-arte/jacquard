#!/bin/sh
# Tests for `cloud.sh setup` and `setup-script`, the cloud environment's script they print, the settings it writes
# (cloud/settings.py) and the cloud's session start (cloud/bootstrap.sh). Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
json="$p/cloud-session.json"
jget() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(json.dumps(eval("d"+sys.argv[2])))' "$1" "$2"; }

# U1 setup writes this project's cloud-session.json in the layer: the cloud repo, the local folder, the installed kit's
# version, and only the project's own command rules (not the kit's, not this computer's paths, URLs or domains)
run setup || fail "U1 setup fails: $(cat "$tmp/out")"
[ "$(jget "$json" '["repo"]')" = '"me/demo"' ] || fail "U1 repo: $(cat "$json")"
[ "$(jget "$json" '["local"]')" = '"notes"' ] || fail "U1 local folder: $(cat "$json")"
[ "$(jget "$json" '["kit"]')" = '"9.9.9"' ] || fail "U1 kit version: $(cat "$json")"
grep -q 'npx supabase db reset' "$json" || fail "U1 the project's own deny rule travels"
grep -q 'vercel deploy' "$json" || fail "U1 the project's own ask rule travels"
grep -q 'git clean' "$json" && fail "U1 a kit rule is not repeated (the cloud takes the kit's from the kit)"
grep -q 'gh \*' "$json" && fail "U1 a kit ask rule is not repeated"
grep -qE 'repos/other|\.cache|example\.com|https:|Documents|//mnt|build-host' "$json" && fail "U1 no rule with this computer's paths, a URL or a domain: $(cat "$json")"
grep -q 'npm test' "$json" && fail "U1 allow rules do not travel"
out_has 'npx supabase db reset' || fail "U1 setup shows what the file says: $(cat "$tmp/out")"
out_has 'personal-sync.sh' || fail "U1 setup says the layer backup comes next: $(cat "$tmp/out")"
# mutation: a rule taken out of the computer's permissions changes the file
sed_i 's/"Bash(npx supabase db reset\*)", //' .claude/settings.local.json; run setup
grep -q 'npx supabase db reset' "$json" && fail "U1 a rule taken out here leaves the file too"
out_has 'removed.*npx supabase db reset' || fail "U1 setup names the rule it removed: $(cat "$tmp/out")"
out_has 'vercel deploy' && fail "U1 setup names only what changed: $(cat "$tmp/out")"
sed_i 's/"Bash(git clean\*)", /"Bash(git clean*)", "Bash(npx supabase db reset*)", /' .claude/settings.local.json
run setup; grep -q 'npx supabase db reset' "$json" || fail "U1 the rule is back"
out_has 'added.*npx supabase db reset' || fail "U1 setup names the rule it added: $(cat "$tmp/out")"
# U1b a command rule with an absolute path names this computer: it stays here; a project-relative Edit rule travels
cp .claude/settings.local.json "$tmp/settings.bak"
sed_i 's#"Bash(git clean\*)", #"Bash(git clean*)", "Bash(/opt/tools/deploy.sh *)", "Bash(cat /etc/hosts)", "Bash(deploy --file=/srv/x)", "Bash(KEY=/var/k run)", "Bash(git log origin/main)", "Edit(/src/generated/**)", #' .claude/settings.local.json
run setup || fail "U1b setup fails: $(cat "$tmp/out")"
grep -qE '/opt/tools|/etc/hosts|/srv/x|/var/k' "$json" && fail "U1b a command rule with an absolute path stays on this computer: $(cat "$json")"
grep -q 'origin/main' "$json" || fail "U1b a command rule with a plain slash travels: $(cat "$json")"
grep -q 'src/generated' "$json" || fail "U1b a project-relative Edit rule travels: $(cat "$json")"
out_has 'stay on this computer' && out_has '/opt/tools' || fail "U1b setup names the deny rules that stay here: $(cat "$tmp/out")"
cp "$tmp/settings.bak" .claude/settings.local.json; run setup

# U2 setup refuses: a kit not at its version's tag, a cloud remote that is not private, the kit's own repo
(cd "$kr" && git commit -q --allow-empty -m later)
run setup && fail "U2 setup goes on with the kit past its tag"
(cd "$kr" && git reset -q --hard v9.9.9)
GH_VISIBILITY=PUBLIC run setup && fail "U2 setup goes on with a public cloud remote"
git remote set-url origin "git${at}github.com:me/jacquard.git"
run setup && fail "U2 setup goes on in the kit's own repo"
git remote set-url origin "$url"

# U3 setup-script prints one general script: the kit's address and minimum version inside, no project data
GH_VISIBILITY=PUBLIC run setup-script || fail "U3 setup-script fails: $(cat "$tmp/out")"
cp "$tmp/out" "$tmp/env.sh"
grep -q 'https://github.com/me/jacquard.git' "$tmp/env.sh" || fail "U3 the kit's address is in the script"
grep -q "KIT_MIN='9.9.9'" "$tmp/env.sh" || fail "U3 the minimum kit version is in the script"
grep -qE 'me/demo|notes|supabase' "$tmp/env.sh" && fail "U3 the general script holds no project data"
bash -n "$tmp/env.sh" || fail "U3 the script parses"
run setup-script && fail "U3 setup-script goes on when the kit's repo is not public"
(cd "$kr" && git remote set-url origin "git${at}github.com:me/jacquard.git")
GH_VISIBILITY=PUBLIC run setup-script && fail "U3 setup-script takes a kit address that is not https"
(cd "$kr" && git remote set-url origin https://github.com/me/jacquard.git)

# The cloud: the attached repos under a home of their own, root's home apart, the kit's address served locally
(cd "$layer" && git add -A && git commit -q -m setup && git push -q origin main)
cloud_box() {  # <name>: a fresh machine; sets box, uh (where repos are attached) and rh (root's home)
  box="$tmp/box-$1"; uh="$box/attached"; rh="$box/root"; mkdir -p "$uh" "$rh"
  git clone -q "$url" "$uh/demo"; git clone -q "$lurl" "$uh/jacquard-personal"
}
env_run() {  # <script>: runs the environment's script as the cloud would, before the session
  HOME="$rh" JQ_USER_HOME="$uh" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$kr.insteadOf" \
    GIT_CONFIG_VALUE_0=https://github.com/me/jacquard.git bash "$1" > "$tmp/out" 2>&1
}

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
# the deny rules a computer writes as /path name the session's folder in the cloud: these cover the repo wherever it is
for r in 'Edit(**/.git/**)' 'Edit(**/.husky/pre-push)' 'Edit(**/.husky/_/**)' 'Edit(**/away/.away-active)'; do
  [ "$(jget "$s" '["permissions"]["deny"]' | grep -cF "\"$r\"")" = 1 ] || fail "U4 $r is denied in the cloud"
done
grep -q 'bash-guard.sh' "$s" && grep -q 'away-guard.sh' "$s" || fail "U4 the kit's guards are hooks there"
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
bs() { printf '%s' "$rh/.claude/jacquard/scripts/cloud/bootstrap.sh"; }   # this box's kit
tgt() { printf '%s' "$rh/repos/jacquard-personal/projects/demo"; }         # where this box's local folder points
boot() {  # <session folder> <args…>: the session start as the cloud runs it
  _s="$1"; shift
  echo '{"source":"startup"}' | HOME="$rh" CLAUDE_CODE_REMOTE=true CLAUDE_PROJECT_DIR="$_s" sh "$(bs)" "$@" > "$tmp/out" 2>&1
}
echo '{"source":"startup"}' | HOME="$rh" CLAUDE_PROJECT_DIR="$uh" sh "$(bs)" notes demo "$uh/demo" >/dev/null 2>&1
[ -e "$uh/demo/notes" ] || [ -e "$uh/notes" ] && fail "U8 nothing outside the cloud"
# two repos attached: the session works in the folder that holds them (as the cloud showed)
boot "$uh" notes demo "$uh/demo" || fail "U8 the bootstrap exits 0: $(cat "$tmp/out")"
[ "$(readlink "$uh/demo/notes")" = "$(tgt)" ] || fail "U8 the local folder is linked in the project's repo"
grep -qx '/notes' "$uh/demo/.git/info/exclude" || fail "U8 the link is kept out of git"
[ "$(readlink "$uh/notes")" = "$(tgt)" ] || fail "U8 the local folder is linked in the session's folder too, for the hooks"
[ -e "$uh/.git" ] && fail "U8 nothing git-like written in the session's folder"
out_has 'kit 0.0.0' || fail "U8 the kit's session-start jobs ran (version line): $(cat "$tmp/out")"
# one repo attached: the session works in the repo; one link
cloud_box u8b; env_run "$tmp/env.sh"
boot "$uh/demo" notes demo "$uh/demo" || fail "U8b the bootstrap exits 0"
[ "$(readlink "$uh/demo/notes")" = "$(tgt)" ] || fail "U8b the local folder is linked in the repo"
[ -e "$uh/notes" ] && fail "U8b no second link when the session works in the repo"
# U8c a project folder it cannot trust: never linked anywhere, said in one line
odd_dir() {  # <case> <session folder> <project folder>
  cloud_box "$1"; env_run "$tmp/env.sh"
  boot "$2" notes demo "$3" || fail "$1 the bootstrap exits 0"
  [ -e "$uh/demo/notes" ] || [ -e "$uh/notes" ] || [ -L "$uh/notes" ] && fail "$1 nothing linked ($3)"
  out_has 'nothing linked' || fail "$1 says so: $(cat "$tmp/out")"
}
odd_dir U8c1 "$uh" demo                    # not a full path
odd_dir U8c2 "$uh" "$uh/demo/../demo"      # a .. part
cloud_box U8c3; env_run "$tmp/env.sh"; git clone -q "$url" "$uh/de mo"   # an unusual character, in a real repo
boot "$uh" notes demo "$uh/de mo"; [ -e "$uh/de mo/notes" ] || [ -e "$uh/notes" ] && fail "U8c3 a folder with an unusual character is never linked"
odd_dir U8c4 "$uh/jacquard-personal" "$uh/demo"   # not the session's folder nor one level under it
odd_dir U8c5 "$uh" ""                      # missing
odd_dir U8c8 "$uh/demo/.." "$uh/demo/../demo"   # a .. part, even one level under a session's folder that has one
cloud_box U8c6; env_run "$tmp/env.sh"; mkdir "$uh/plain"
boot "$uh" notes demo "$uh/plain"; [ -e "$uh/plain/notes" ] || [ -e "$uh/notes" ] && fail "U8c6 a folder that is not a repo is never linked"
cloud_box U8c7; env_run "$tmp/env.sh"; mkdir "$uh/fake"; ln -s "$uh/demo/.git" "$uh/fake/.git"
boot "$uh" notes demo "$uh/fake"; [ -e "$uh/fake/notes" ] || [ -e "$uh/notes" ] && fail "U8c7 a repo whose .git is a link is never linked"
grep -qx '/notes' "$uh/demo/.git/info/exclude" 2>/dev/null && fail "U8c7 no exclude written through a .git link"
# U8d the repo already holds something by the local folder's name: the links would disagree, so neither is made
cloud_box U8d; env_run "$tmp/env.sh"; echo tracked > "$uh/demo/notes"
boot "$uh" notes demo "$uh/demo" || fail "U8d the bootstrap exits 0"
[ "$(cat "$uh/demo/notes")" = tracked ] || fail "U8d the repo's own file is left as it was"
[ -e "$uh/notes" ] || [ -L "$uh/notes" ] && fail "U8d no second link when the repo's is not the expected one"
out_has 'not the link' || fail "U8d says so: $(cat "$tmp/out")"
# U8e a local folder named like an attached repo (the project's own folder, or the layer) is refused
for l in demo jacquard-personal; do
  cloud_box "U8e-$l"; env_run "$tmp/env.sh"
  boot "$uh" "$l" demo "$uh/demo"
  [ -L "$uh/demo/$l" ] || [ "$(readlink "$uh/$l" 2>/dev/null)" = "$(tgt)" ] && fail "U8e a local folder named $l is never linked"
done
cloud_box U8f; env_run "$tmp/env.sh"
boot "$uh" ../x demo "$uh/demo"; [ -e "$uh/x" ] || [ -L "$uh/demo/../x" ] && fail "U8f an unusual local folder is never linked"

# U10 the local folder rule is the same in the shell and in settings.py: a tool's folder, in any case, refused by both
for l in .git .github .claude .husky .vscode .devcontainer .config .cache .Claude .VSCODE .idea .jacquard notes; do
  printf '{"repo":"me/demo","local":"%s","kit":"9.9.9","permissions":{"deny":[],"ask":[]}}' "$l" > "$tmp/l.json"
  py=0; python3 "$kit/scripts/cloud/settings.py" write "$tmp/l.json" "$tmp/l-out.json" demo "$kit/templates/project/claude-settings.local.template.json" /srv/box/demo 2>/dev/null || py=1
  shl=0; (. "$kit/scripts/common.sh"; cloud_local_ok "$l") || shl=1
  [ "$py" = "$shl" ] || fail "U10 settings.py and the shell disagree on $l"
  case "$l" in .jacquard|notes) [ "$py" = 0 ] || fail "U10 $l is a usual local folder" ;; *) [ "$py" = 1 ] || fail "U10 $l is refused" ;; esac
done

# U11 setup-script for one project carries its file only after reading it as JSON: a file built to end the script's
# quoting is refused, and nothing is printed
printf '{\nJACQUARD_CLOUD_SESSION_JSON\ntouch "%s/pwned"\n' "$tmp" > "$json"
GH_VISIBILITY=PUBLIC run setup-script demo && fail "U11 setup-script embeds a file that is not a cloud-session.json"
grep -q pwned "$tmp/out" && fail "U11 nothing of it printed"
run setup

# U9 settings.py write refuses a file it cannot trust: nonzero, nothing written
printf '{"repo":"me/demo","local":"notes","kit":"9.9.9","permissions":{"deny":[1],"ask":[]}}' > "$tmp/bad.json"
python3 "$kit/scripts/cloud/settings.py" write "$tmp/bad.json" "$tmp/s.json" demo "$kit/templates/project/claude-settings.local.template.json" /srv/box/demo 2>/dev/null \
  && fail "U9 settings.py write takes a rule that is not text"
[ -e "$tmp/s.json" ] && fail "U9 nothing written"
# U9b nor a project folder it cannot put in a command as it is: not a full path, a . or .. part, a double slash, an
# unusual character, a local folder named like the project's folder or the layer
printf '{"repo":"me/demo","local":"notes","kit":"9.9.9","permissions":{"deny":[],"ask":[]}}' > "$tmp/ok.json"
for d in demo /srv/box/../demo /srv/./demo /srv//demo "/srv/de mo" "/srv/x'y" '/srv/$(id)' /srv/box/demo/; do
  python3 "$kit/scripts/cloud/settings.py" write "$tmp/ok.json" "$tmp/s.json" demo "$kit/templates/project/claude-settings.local.template.json" "$d" 2>/dev/null \
    && fail "U9b settings.py write takes the project folder $d"
  [ -e "$tmp/s.json" ] && fail "U9b nothing written ($d)"
done
for l in demo jacquard-personal; do
  printf '{"repo":"me/demo","local":"%s","kit":"9.9.9","permissions":{"deny":[],"ask":[]}}' "$l" > "$tmp/l.json"
  python3 "$kit/scripts/cloud/settings.py" write "$tmp/l.json" "$tmp/s.json" demo "$kit/templates/project/claude-settings.local.template.json" /srv/box/demo 2>/dev/null \
    && fail "U9b settings.py write takes the local folder $l"
  rm -f "$tmp/s.json"
done
python3 "$kit/scripts/cloud/settings.py" write "$tmp/ok.json" "$tmp/s.json" demo "$kit/templates/project/claude-settings.local.template.json" /srv/box/demo \
  || fail "U9b settings.py write takes a plain project folder"

finish cloud-setup

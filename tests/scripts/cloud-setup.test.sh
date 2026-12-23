#!/bin/sh
# Tests for what runs on the computer: `cloud.sh setup` and `setup-script`. What their script and settings do on the
# cloud's machine: cloud-env.test.sh. Setup: cloud-lib.sh.
. "$(dirname "$0")/cloud-lib.sh"
json="$p/cloud-session.json"

# U1 setup writes this project's cloud-session.json in the layer: the cloud repo, the local folder, the installed kit's
# version, and only the project's own command rules (not the kit's, not this computer's paths, URLs or domains)
run setup || fail "U1 setup fails: $(cat "$tmp/out")"
[ "$(jget "$json" '["repo"]')" = '"me/demo"' ] || fail "U1 repo: $(cat "$json")"
[ "$(jget "$json" '["local"]')" = '"notes"' ] || fail "U1 local folder: $(cat "$json")"
[ "$(jget "$json" '["kit"]')" = '"9.9.9"' ] || fail "U1 kit version: $(cat "$json")"
grep -q 'npx supabase db reset' "$json" || fail "U1 the project's own deny rule travels"
grep -q 'vercel deploy' "$json" || fail "U1 the project's own ask rule travels"
grep -q 'git clean' "$json" && fail "U1 a kit rule is not repeated (the cloud takes the kit's from the kit)"
grep -q 'git merge \*' "$json" && fail "U1 a kit ask rule is not repeated"
grep -qE 'repos/other|\.cache|example\.com|https:|Documents|//mnt|build-host' "$json" && fail "U1 no rule with this computer's paths, a URL or a domain: $(cat "$json")"
grep -q 'npm test' "$json" && fail "U1 allow rules do not travel"
out_has 'npx supabase db reset' || fail "U1 setup shows what the file says: $(cat "$tmp/out")"
out_has 'personal-sync.sh' || fail "U1 setup says the layer backup comes next: $(cat "$tmp/out")"
# a project that has not taken the kit's gh reads yet keeps its old gh ask: it travels, so the cloud asks as it does here
cp .claude/settings.local.json "$tmp/settings.gh"
sed_i 's/"Bash(git merge \*)", /"Bash(git merge *)", "Bash(gh *)", /' .claude/settings.local.json; run setup
grep -q '"Bash(gh \*)"' "$json" || fail "U1 a project's old gh ask rule travels: $(cat "$json")"
cp "$tmp/settings.gh" .claude/settings.local.json; run setup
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
# a kit rule filled with this project's name is the kit's, which the cloud gets anyway: never said to stay here
sed_i 's#"Bash(git clean\*)", #"Bash(git clean*)", "Edit(~/repos/jacquard-personal/projects/demo/away/.away-active)", #' .claude/settings.local.json
run setup || fail "U1b setup fails with the kit rule: $(cat "$tmp/out")"
out_has 'stay on this computer.*away-active' && fail "U1b the kit's rule for the Away marker is not said to stay here: $(cat "$tmp/out")"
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
# U3b a kit cloned over ssh prints the very same script, with the https address the cloud can fetch; an address that is
# not GitHub's prints nothing
for address in "git${at}github.com:me/jacquard.git" "ssh://git${at}github.com/me/jacquard.git" "git${at}github.com:me/jacquard"; do
  (cd "$kr" && git remote set-url origin "$address")
  GH_VISIBILITY=PUBLIC run setup-script || fail "U3b setup-script refuses a kit at $address: $(cat "$tmp/out")"
  cmp -s "$tmp/out" "$tmp/env.sh" || fail "U3b the script for $address is not the https one: $(grep KIT_URL= "$tmp/out")"
  run setup-script && fail "U3b setup-script goes on at $address when the kit's repo is not public"
done
for address in "git${at}gitlab.com:me/jacquard.git" "http://github.com/me/jacquard.git" "$tmp/kit.git"; do
  (cd "$kr" && git remote set-url origin "$address")
  GH_VISIBILITY=PUBLIC run setup-script && fail "U3b setup-script takes $address, which is not GitHub's"
  grep -q KIT_MIN "$tmp/out" && fail "U3b something printed for $address"
done
(cd "$kr" && git remote set-url origin https://github.com/me/jacquard.git)

# U11 setup-script for one project carries its file only after reading it as JSON: a file built to end the script's
# quoting is refused, and nothing is printed
printf '{\nJACQUARD_CLOUD_SESSION_JSON\ntouch "%s/pwned"\n' "$tmp" > "$json"
GH_VISIBILITY=PUBLIC run setup-script demo && fail "U11 setup-script embeds a file that is not a cloud-session.json"
grep -q pwned "$tmp/out" && fail "U11 nothing of it printed"

finish cloud-setup

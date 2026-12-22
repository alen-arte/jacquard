# Shared setup for the cloud tests (cloud-*.test.sh), sourced first. Local bare repos stand in for the private GitHub
# repos of the project (me/demo) and of the personal layer (me/layer), reached through a stub ssh at their GitHub ssh
# addresses; gh is simulated. A "cloud session" is a pair of clones of both, as the cloud makes them: the project and
# the layer on the same claude/… branch. The scripts' own checks are not loosened.
# Leaves the shell in the project ($w) on r1-feat, one commit ahead of main, both repos up to date with their remotes.
# Gives: cloud (the script), sync (personal-sync.sh), layer, p (the project's folder in the layer), commit_layer, lhead,
# rmain, w, r
# (the project's bare repo), lr (the layer's), kr (an installed kit: the kit's working files at tag v9.9.9, its origin
# the public https address of me/jacquard), run, out_has, raw_controls, cloud_session <branch>, cs (the cloud project
# clone), cl (the cloud layer clone), in_cloud <dir> <command…> (with the cloud's local folder variable set); and for
# the cloud's own machine: jget, cloud_box, env_run, boot, tgt.
. "$(dirname "$0")/lib.sh"
cloud="${CLOUD_SH:-$kit/scripts/cloud.sh}"
sync="${PERSONAL_SYNC_SH:-$kit/scripts/personal-sync.sh}"
command -v python3 >/dev/null || { echo "✗ cloud: python3 is missing"; exit 1; }
export GIT_EDITOR=true

mkdir -p "$tmp/bin" "$tmp/remotes/me"
cat > "$tmp/bin/gh" <<'EOF'
#!/bin/sh
case "$*" in
  *visibility*) echo "${GH_VISIBILITY:-PRIVATE}" ;;
  *collaborators*) echo "${GH_COLLABORATORS:-1}" ;;
esac
EOF
# ssh to github.com runs the git command on the local bare repo with the same path; before it, $tmp/on-git <command>
# <repo> when a test leaves one (another session getting there first, GitHub refusing)
cat > "$tmp/bin/ssh" <<'EOF'
#!/bin/sh
for a; do c="$a"; done
eval "set -- $c"
[ ! -x "$GH_STATE/on-git" ] || "$GH_STATE/on-git" "$1" "$2" || exit 1
exec git "${1#git-}" "$GH_STATE/remotes/$2"
EOF
chmod +x "$tmp/bin/gh" "$tmp/bin/ssh"
export PATH="$tmp/bin:$PATH" GH_STATE="$tmp" GIT_SSH_COMMAND="$tmp/bin/ssh" JACQUARD_PERSONAL="$tmp/layer"
unset CLAUDE_CODE_REMOTE CLAUDE_PROJECT_DIR JACQUARD_LOCAL_DIR

# the installed kit: the files a cloud environment uses, from this working copy, as one commit tagged v9.9.9
kr="$tmp/kitrepo"; mkdir -p "$kr"
cp -R "$kit/core" "$kit/scripts" "$kit/skills" "$kit/agents" "$kit/templates" "$kr/"
printf '# Changelog\n\n## 9.9.9\n- test\n' > "$kr/CHANGELOG.md"
(cd "$kr" && git init -q -b main && git add -A && git commit -q -m kit && git tag v9.9.9 &&
  git remote add origin https://github.com/me/jacquard.git)
export JACQUARD_KIT="$kr"

at=@  # kept apart so the address does not read as an email to the privacy check
url="git${at}github.com:me/demo.git"; lurl="git${at}github.com:me/layer.git"

# the personal layer: its own repo with its private remote; what it ignores (private.md) never travels
layer="$tmp/layer"; p="$layer/projects/demo"; lr="$tmp/remotes/me/layer.git"
mkdir -p "$p/docs" "$p/roles" "$p/away" "$layer/projects/other"
git init -q -b main "$layer"
printf 'private.md\n' > "$layer/.gitignore"
echo prefs > "$layer/preferences.md"
echo '**Kit version:** 0.0.0' > "$p/index.md"; echo project > "$p/project.md"; echo profile > "$p/away-profile.md"
echo roadmap > "$p/docs/roadmap.md"; echo role > "$p/roles/qa.md"; echo other > "$layer/projects/other/index.md"
commit_layer() { (cd "$layer" && git add -A && { git diff --cached --quiet || git commit -q -m "${1:-layer}"; }); }
lhead() { (cd "$layer" && git rev-parse main); }   # the layer's main here
rmain() { git --git-dir="$lr" rev-parse main; }    # the layer's main on its remote
commit_layer init
git init -q --bare -b main "$lr"
(cd "$layer" && git remote add origin "$lurl" && git push -q origin main && git branch -q -u origin/main)

# the project, its CLAUDE.local.md with Windows line ends, its private remote
w="$tmp/work"; r="$tmp/remotes/me/demo.git"
git init -q -b main "$w"; cd "$w" || exit 1
ln -s "$p" notes
printf '# local\r\n\r\n@~/.claude/jacquard/core/standards.md\r\n@notes/index.md\r\n' > CLAUDE.local.md
printf '/notes\n/CLAUDE.local.md\n' >> .git/info/exclude
echo '# Project instructions' > CLAUDE.md; echo one > app.txt
git add -A; git commit -q -m init
# its permissions on this computer: some of the kit's own, the project's own, and some that only make sense here
mkdir -p .claude
cat > .claude/settings.local.json <<'EOF'
{ "permissions": {
  "allow": ["Bash(npm test)"],
  "ask": ["Bash(git merge *)", "Bash(vercel deploy*)"],
  "deny": ["Bash(git clean*)", "Bash(npx supabase db reset*)", "Edit(~/repos/other/**)", "Read(~/.cache/notes/**)",
           "WebFetch(domain:example.com)", "Bash(curl https://hooks.example.com/*)", "Read(~/Documents/taxes/**)",
           "Edit(//mnt/d/backup/**)", "Bash(ssh deploy@build-host *)"] } }
EOF
printf '/.claude/settings.local.json\n' >> .git/info/exclude
git init -q --bare -b main "$r"
git remote add origin "$url"; git push -q origin main
git switch -q -c r1-feat
echo two >> app.txt; git commit -q -am "R1: on the computer"; git push -q origin r1-feat

run() { sh "$cloud" "$@" > "$tmp/out" 2>&1; }
sed_i() { sed -i.bak "$1" "$2" && rm -f "$2.bak"; }   # in place, as BSD sed also reads it
out_has() { grep -q -e "$1" "$tmp/out"; }
esc="$(printf '\033')"; c1="$(printf '\302\233')"; bidi="$(printf '\342\200\256')"
raw_controls() { grep -q "$esc" "$tmp/out" || grep -q "$(printf '\007')" "$tmp/out" || LC_ALL=C grep -q -e "$c1" -e "$bidi" "$tmp/out"; }

# cloud_session <claude/…> [<start branch>]: a cloud session's clones, both on that branch, the project's from <start>
# (default main), the layer's from main, its history cut short as the cloud's is. Sets cs and cl.
cloud_session() {
  cs="$tmp/cloud-$$-${1##*/}/demo"; cl="$tmp/cloud-$$-${1##*/}/jacquard-personal"
  git clone -q -b "${2:-main}" "$url" "$cs"; git clone -q --depth 1 --no-single-branch "$lurl" "$cl"
  (cd "$cs" && git switch -q -c "$1"); (cd "$cl" && git switch -q -c "$1")
}
# in_cloud <dir> <command…>: runs a command in a cloud clone, as a cloud session would
in_cloud() { (_d="$1"; shift; cd "$_d" && CLAUDE_CODE_REMOTE=true JACQUARD_LOCAL_DIR=notes JACQUARD_PERSONAL="$cl" "$@"); }
# other_session <file in the layer> <text> [<branch>]: another session's commit on the layer's main (or on that branch,
# grown from main as it is now)
other_session() {
  rm -rf "$tmp/os"; git clone -q "$lurl" "$tmp/os"
  cloud_commit "$tmp/os" "$1" "$2" "other: ${1##*/}"; cloud_send "$tmp/os" "${3:-main}"
}
# cloud_link: the project clone's local folder, as the cloud's session start links it
cloud_link() { ln -s "$cl/projects/demo" "$cs/notes"; printf '/notes\n' >> "$cs/.git/info/exclude"; }
# cloud_commit <dir> <file> <text> [message]: a commit in a cloud clone, the file's parent folders made
cloud_commit() { mkdir -p "$(dirname "$1/$2")"; printf '%s\n' "$3" > "$1/$2"; (cd "$1" && git add -A -- "$2" && git commit -q -m "${4:-cloud}"); }
# cloud_send <dir> [ref]: what the cloud session sends to its remote (its branch, or the ref given)
cloud_send() { (cd "$1" && git push -q origin "HEAD:refs/heads/${2:-$(git symbolic-ref --short HEAD)}"); }

# The cloud's machine, for cloud-env.test.sh: jget <file> <python index> prints that part of a JSON file
jget() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(json.dumps(eval("d"+sys.argv[2])))' "$1" "$2"; }
# cloud_box <name>: a fresh machine, the attached repos under a home of their own, root's home apart. Sets box, uh
# (where repos are attached) and rh (root's home)
cloud_box() {
  box="$tmp/box-$1"; uh="$box/attached"; rh="$box/root"; mkdir -p "$uh" "$rh"
  git clone -q "$url" "$uh/demo"; git clone -q "$lurl" "$uh/jacquard-personal"
}
# env_run <script>: runs the environment's script as the cloud would, before the session, the kit's address served
# from the local kit
env_run() {
  HOME="$rh" JQ_USER_HOME="$uh" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$kr.insteadOf" \
    GIT_CONFIG_VALUE_0=https://github.com/me/jacquard.git bash "$1" > "$tmp/out" 2>&1
}
# boot <session folder> <args…>: the box's session start as the cloud runs it; tgt: where the box's local folder points
boot() {
  _s="$1"; shift
  echo '{"source":"startup"}' | HOME="$rh" CLAUDE_CODE_REMOTE=true CLAUDE_PROJECT_DIR="$_s" \
    sh "$rh/.claude/jacquard/scripts/cloud/bootstrap.sh" "$@" > "$tmp/out" 2>&1
}
tgt() { printf '%s' "$rh/repos/jacquard-personal/projects/demo"; }

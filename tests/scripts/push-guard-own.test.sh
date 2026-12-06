#!/bin/sh
# Tests for each project's own push rules in project.md › Git: free-branch patterns (`ux/*`) and own remotes
# (`personal`), through push-guard.sh install and check, the stub and hook.sh. Run from anywhere.
# O2, R1 and R2 go on in O1's repo, with the stub O1 left: keep them right after it, in that order.
. "$(dirname "$0")/lib.sh"
. "$here/push-guard-lib.sh"
own() { printf -- '- **Own remotes** (x): %s\n' "$1" >> .jacquard/project.md; }
publish() { printf -- '- **Branches that publish or deploy** (x): %s\n' "$1" >> .jacquard/project.md; }

# F1 · `<prefix>/*` frees every branch under the prefix, at any depth, and nothing else; never globbed
new_project f1 '`demo`, `ux/*`'
sc install; [ "$st" = 0 ] || fail "F1 install with a pattern ($out)"
grep -qF "JQ_FREE='demo ux/*'" "$r/.git/hooks/pre-push" || fail "F1 the stub pins the pattern as written"
mkdir -p ux; : > ux/zzz
for b in ux/menu ux/a/b; do commit_on "$b"; agent git push -q origin "$b" 2>/dev/null || fail "F1 Claude pushes $b"; done
for b in uxx/a UX/menu ux-a; do commit_on "$b"; agent git push -q origin "$b" 2>/dev/null && fail "F1 $b is not under ux/*"; done
git switch -q ux/menu; agent git push -q origin ux/menu:main 2>/dev/null && fail "F1 a free source does not free the destination"

# F2 · An entry that is not a name or `<prefix>/*` is refused, and nothing is installed
i=0
for p in '`*`' '`*/x`' '`ux*`' '`ux/**`' '`u*/x`' '`ux/*/a`' '`/*`' '`-x/*`' '`.x/*`' '`ux//*`' '`ux/?`' '`ux/[a]`'; do
  i=$((i + 1)); new_project "f2-$i" "$p"
  sc install; [ "$st" != 0 ] || fail "F2 install must refuse the free entry $p"
  [ -e "$r/.git/hooks/pre-push" ] && fail "F2 a refused install writes nothing ($p)"
done

# F3 · A pattern never covers the main branch or a branch that publishes, in any case
new_project f3 '`release/*`'
publish '`Release/prod`'
sc install; [ "$st" != 0 ] || fail "F3 a pattern over a branch that publishes must be refused"
new_project f4 '`deploy/*`'
pm_edit 's|\*\*Main branch:\*\* main|**Main branch:** deploy/live|'
sc install; [ "$st" != 0 ] || fail "F3 a pattern over the main branch must be refused"
i=0
for fp in '`release/v2`|`release/*`' '`release/v2/*`|`release/*`' '`prod`|`Prod`' '`ux/*`|`ux/*`' '`demo`|`re*`'; do
  i=$((i + 1)); new_project "f3-$i" "${fp%%|*}"
  publish "${fp#*|}"
  sc install; [ "$st" != 0 ] || fail "F3 free ${fp%%|*} with publish ${fp#*|} must be refused"
done

# F5 · A branch that publishes never has the form of the kit's work branches, which go without asking
i=0
for p in '`claude/prod`' '`away/*`' '`Away/x/*`' '`r7-release`' '`claude/a/*`' '`Claude/b`'; do
  i=$((i + 1)); new_project "f5-$i" 'none'; publish "$p"
  sc install; [ "$st" != 0 ] || fail "F5 install must refuse $p, a branch that publishes in a work branch's form"
done
new_project f5-ok 'none'; publish '`release/*`, `rel7`, `awayx/*`'
sc install; [ "$st" = 0 ] || fail "F5 release/*, rel7 and awayx/* are not work branch forms ($out)"

# F4 · A new pattern lets more through: Claude's install asks (--widen); one fewer re-pins
cd "$tmp/f1" && r="$tmp/f1"; git switch -q main
pm_edit 's|`ux/\*`|`ux/*`, `mode/*`|'
agent "$script" install >/dev/null 2>&1 && fail "F4 Claude's install must refuse a new pattern"
agent "$script" install --widen >/dev/null 2>&1 || fail "F4 install --widen adds it"
pm_edit 's|, `mode/\*`||'
agent "$script" install >/dev/null 2>&1 || fail "F4 dropping a pattern is not widening"

# U1 · A stub from before own remotes (no JQ_URLS) let free branches go anywhere: pinning the URLs only narrows
new_project u1
sc install; stub="$r/.git/hooks/pre-push"
sed "s/ JQ_URLS='[^']*'//" "$stub" > "$tmp/old-stub"; rm -f "$stub"; cp "$tmp/old-stub" "$stub"; chmod 555 "$stub"
grep -q "JQ_URLS" "$stub" && fail "U1 setup: the old stub has no JQ_URLS"
agent "$script" install >/dev/null 2>&1 || fail "U1 Claude's install over a stub from before own remotes re-pins"
grep -q "JQ_URLS='origin=" "$stub" || fail "U1 the re-pinned stub pins origin's URL"

# U2 · A first install, no stub yet, with no free branch but an own or a cloud remote, lets more through
new_project u2 'none'
git init -q --bare "$tmp/u2-personal.git"; git remote add personal "$tmp/u2-personal.git"
own '`personal`'
agent "$script" install >/dev/null 2>&1 && fail "U2 Claude's first install with an own remote must ask (--widen)"
new_project u3 'none'
git init -q --bare "$tmp/u3-cloud.git"; git remote add cloud "$tmp/u3-cloud.git"; git config jacquard.cloudRemote cloud
agent "$script" install >/dev/null 2>&1 && fail "U2 Claude's first install with a cloud remote must ask (--widen)"
git config --unset jacquard.cloudRemote; printf '[jacquard]\n\tcloudRemote = cloud\n' > "$tmp/u3-global"
GIT_CONFIG_GLOBAL="$tmp/u3-global" agent "$script" install >/dev/null 2>&1 ||
  fail "U2 only the repo's own git config names the cloud remote, as cloud.sh reads it"

# O1 · An own remote is pinned in the stub and passes check <remote>; branches there follow the same rules
new_project o1
for x in personal spare; do git init -q --bare "$tmp/o1-$x.git"; git remote add "$x" "$tmp/o1-$x.git"; done
own '`personal`'
sc install; [ "$st" = 0 ] || fail "O1 install with an own remote ($out)"
grep -Eq "JQ_URLS='origin=[0-9a-f]{64} personal=[0-9a-f]{64} '" "$r/.git/hooks/pre-push" || fail "O1 the stub pins each own remote with its URL's sum, and no other"
sc check personal; [ "$st" = 0 ] || fail "O1 check passes for a listed own remote ($out)"
sc check origin; [ "$st" = 0 ] || fail "O1 origin always passes check ($out)"
sc check spare; [ "$st" = 5 ] || fail "O1 a remote not on the list exits 5 (got $st: $out)"
sc check -x; [ "$st" = 2 ] || fail "O1 an unusual remote name is a usage error (got $st)"
commit_on demo
agent git push -q personal demo 2>/dev/null || fail "O1 Claude pushes a free branch to an own remote"
agent git push -q personal demo:demo 2>/dev/null || fail "O1 <branch>:<branch> goes the same way"
git switch -q main; commit_on main
agent git push -q personal main 2>/dev/null && fail "O1 main stays protected on an own remote"

# O2 · Adding an own remote widens (--widen), even when its URL was already pinned; dropping one re-pins
pm_edit 's|`personal`|`personal`, `spare`|'
sc check; [ "$st" != 0 ] || fail "O2 check must fail when the own remotes changed after install"
agent "$script" install >/dev/null 2>&1 && fail "O2 Claude's install must refuse a new own remote"
agent "$script" install --widen >/dev/null 2>&1 || fail "O2 install --widen adds it"
pm_edit 's|, `spare`||'
agent "$script" install >/dev/null 2>&1 || fail "O2 dropping an own remote is not widening"

# R1 · A free branch goes without asking only to a listed remote, at the URL pinned for it
commit_on demo
agent git push -q "$tmp/o1-spare.git" demo 2>/dev/null && fail "R1 a free branch to a URL must be refused"
agent git push -q spare demo 2>/dev/null && fail "R1 a free branch to a remote off the list must be refused"
agent git -c "remote.personal.pushurl=$tmp/o1-spare.git" push -q personal demo 2>/dev/null && fail "R1 a listed name pushing to another URL must be refused"
agent git -c "url.$tmp/o1-spare.git.insteadOf=$tmp/o1-personal.git" push -q personal demo 2>/dev/null && fail "R1 an insteadOf added later must be refused"
agent git -c "url.$tmp/o1-spare.git.pushInsteadOf=$tmp/o1-personal.git" push -q personal demo 2>/dev/null && fail "R1 a pushInsteadOf added later must be refused"
git remote add person "$tmp/o1-spare.git"
agent git push -q person demo 2>/dev/null && fail "R1 person is not personal"
git remote remove person; sc install

# R2 · The cloud remote (git config jacquard.cloudRemote) is the project's too; a new one widens
git config jacquard.cloudRemote spare
sc check; [ "$st" != 0 ] || fail "R2 check must fail when the cloud remote changed after install"
agent "$script" install >/dev/null 2>&1 && fail "R2 Claude's install must refuse a new cloud remote"
sc install; commit_on claude/r1-x
agent git push -q spare claude/r1-x 2>/dev/null || fail "R2 the cloud remote takes a cloud session's branch"
agent git push -q personal claude/r1-x 2>/dev/null && fail "R2 a cloud session's branch goes without asking only to the cloud remote"

# R3 · With no cloud remote, claude/… asks everywhere; origin named the cloud remote in project.md widens, then takes
# it; cloud/… is no work branch
new_project r3; sc install
for b in cloud/r1-x claude/r1-x; do
  commit_on "$b"; agent git push -q origin "$b" 2>/dev/null && fail "R3 $b to origin, with no cloud remote, must be refused"
done
printf -- '- **Cloud remote** (only with `cloud_sync: on`): `origin`\n' >> .jacquard/project.md
agent "$script" install >/dev/null 2>&1 && fail "R3 Claude's install must ask (--widen) when origin becomes the cloud remote"
sc install
agent git push -q origin claude/r1-x 2>/dev/null || fail "R3 claude/r1-x to the cloud remote goes"
agent git push -q origin cloud/r1-x 2>/dev/null && fail "R3 cloud/r1-x is no longer a work branch"

# O3 · An own remote is a remote this repo has, named plainly, and never origin
i=0
for x in '`nosuch`' '`origin`' '`-p`' '`p/x`' '`p:x`'; do
  i=$((i + 1)); new_project "o3-$i"; own "$x"
  sc install; [ "$st" != 0 ] || fail "O3 install must refuse the own remote $x"
done

# P1 · The template's own lines, filled in: install reads only the values after the label's parenthesis
tpl_line() { grep -m 1 -F -- "- **$1**" "$kit/templates/project/project.md" | sed "s|{{[^}]*}}|$2|"; }
new_project p1
git init -q --bare "$tmp/p1-personal.git"; git remote add personal "$tmp/p1-personal.git"
{ printf '## Git\n\n- **Main branch:** main\n'; tpl_line 'Free branches' '`ux/*`'
  tpl_line 'Branches that publish or deploy' '`release/*`'; tpl_line 'Own remotes' '`personal`'; } > .jacquard/project.md
grep -c '^- \*\*' .jacquard/project.md | grep -qx 4 || fail "P1 setup: the template has the three lines"
sc install; [ "$st" = 0 ] || fail "P1 install with the template's lines filled in ($out)"
grep -qF "JQ_FREE='ux/*'" "$r/.git/hooks/pre-push" || fail "P1 the stub pins the free pattern alone"
grep -Eq "JQ_URLS='origin=[0-9a-f]{64} personal=[0-9a-f]{64} '" "$r/.git/hooks/pre-push" || fail "P1 the stub pins origin and personal, and no other"
pm_edit 's|`release/\*`|`ux/live`|'
sc install; [ "$st" != 0 ] || fail "P1 the template's publish line is read: ux/live overlaps ux/*"

# P2 · A label's parenthesis may hold a colon and backticked words: none of them is a value; no parenthesis reads the same
new_project p2 'none'
git init -q --bare "$tmp/p2-personal.git"; git remote add personal "$tmp/p2-personal.git"
{ printf '## Git\n\n- **Main branch:** main\n- **Free branches** (pushed freely, such as: `main`): `demo`\n'
  printf -- '- **Own remotes** (besides origin: `nosuch`, `/kickoff`): `personal`\n'; } > .jacquard/project.md
sc install; [ "$st" = 0 ] || fail "P2 words in a label's parenthesis are not values ($out)"
grep -qF "JQ_FREE='demo'" "$r/.git/hooks/pre-push" || fail "P2 the stub pins demo alone"
grep -Eq "JQ_URLS='origin=[0-9a-f]{64} personal=[0-9a-f]{64} '" "$r/.git/hooks/pre-push" || fail "P2 the stub pins origin and personal alone"
printf -- '- **Branches that publish or deploy** (e.g.: `x`): `demo`\n' >> .jacquard/project.md
sc install; [ "$st" != 0 ] || fail "P2 a publish line with a parenthesis is still read: demo is free and publishes"
new_project p2b 'none'
git init -q --bare "$tmp/p2b-personal.git"; git remote add personal "$tmp/p2b-personal.git"
printf -- '- **Own remotes**: `personal`\n' >> .jacquard/project.md
sc install; [ "$st" = 0 ] || fail "P2 a line with no parenthesis reads as before ($out)"
grep -Eq "JQ_URLS='origin=[0-9a-f]{64} personal=[0-9a-f]{64} '" "$r/.git/hooks/pre-push" || fail "P2 no parenthesis: personal pinned"
for sp in '  (' '('; do
  pm_edit '/Own remotes/d'; printf -- '- **Own remotes**%sbesides origin: `nosuch`): `personal`\n' "$sp" >> .jacquard/project.md
  sc install; [ "$st" = 0 ] || fail "P2 any spacing before the parenthesis reads the same ($sp: $out)"
done

# P3 · The 0.2.16 template's publish line, word for word, is still read: its branches stay out of the free ones
new_project p3 '`release/*`'
printf -- '- **Branches only the user pushes, besides main** (production, releases): `release/live`. Claude pushes work, test and dev branches (e.g. `dev`, `demo`); never these.\n' >> .jacquard/project.md
sc install; [ "$st" != 0 ] || fail "P3 the old publish label is read: release/live overlaps release/*"

# P4 · A label line with no ":" after its parenthesis stops the install; only the first line with a label is read
new_project p4a '`demo`'
printf -- '- **Branches that publish or deploy** (production: Vercel) `prod`\n' >> .jacquard/project.md
sc install; [ "$st" != 0 ] || fail "P4 a publish line with no \":\" after its parenthesis must stop the install"
[ -e "$r/.git/hooks/pre-push" ] && fail "P4 nothing installed"
new_project p4b '`demo`'
printf -- '- **Free branches** (x): `dev`\n' >> .jacquard/project.md
sc install; [ "$st" = 0 ] || fail "P4 two free lines install ($out)"
grep -qF "JQ_FREE='demo'" "$r/.git/hooks/pre-push" || fail "P4 only the first free line is read"

# P5 · A label written with its ":" inside the bold, as the Main branch line is, reads the same
new_project p5 'none'
printf -- '## Git\n\n- **Main branch:** main\n- **Free branches:** `demo`\n' > .jacquard/project.md
sc install; [ "$st" = 0 ] || fail "P5 install with **Free branches:** ($out)"
grep -qF "JQ_FREE='demo'" "$r/.git/hooks/pre-push" || fail "P5 **Free branches:** is read"
for l in 'Branches that publish or deploy:' 'Branches only the user pushes, besides main:'; do
  printf -- '- **%s** `demo`\n' "$l" >> .jacquard/project.md
  sc install; [ "$st" != 0 ] || fail "P5 **$l** is read: demo is free and publishes"
  pm_edit '$d'
done

finish "push-guard-own"

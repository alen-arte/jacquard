---
name: kickoff
description: "Start a new project with Jacquard, or adopt an existing one: short interview, role and stack proposal, then the project's local files."
argument-hint: "[optional: one line about the project]"
disable-model-invocation: true
---

Run the Jacquard kickoff for the project in the current directory. Context from the user: $ARGUMENTS

Read first: `~/.claude/jacquard/core/standards.md`, `~/.claude/jacquard/core/method.md`, the interview in `${CLAUDE_SKILL_DIR}/interview.md`, and the personal preferences `~/repos/jacquard-personal/preferences.md` if it exists (else `~/.claude/jacquard/core/preferences.default.md`): they set the reply language, the technical depth and `local_folder`. Names used below: `<local>` = `local_folder` (default `.jacquard`); `<project-slug>` = the repo folder name in lowercase kebab-case (templates write `{{PROJECT_SLUG}}`). The interview's default intensity is `default_intensity` from preferences.

## 0. Check

- If `<local>/index.md` already exists, this project already uses Jacquard: stop and suggest `/jacquard-update`.
- If `CLAUDE.local.md`, `.claude/settings.local.json` or `<local>` is already tracked by git (`git ls-files --error-unmatch <path>`), stop: excluding it would not work and personal files would reach the repo. Explain and ask how to proceed.
- `git status`: if the tree has uncommitted changes, say so; kickoff only writes files excluded from git, but the user should know.

## 1. Starting point

Ask block 0 of the interview (A new, B new with material, C existing own project, D someone else's project with a role).

## 2. Read before asking (B, C, D)

Read-only scan, nothing is changed:
- Material the user points to (B), or the repo (C, D): structure, stack and versions, `CLAUDE.md` and `.claude/`, docs, roadmap or planning folders, tests and CI, git remotes and branches, what is tracked.
- Existing rules from other systems: Claude Code memories for this project (`~/.claude/projects/<project-path-slug>/memory/`), role or rule files, commands. List them; do not change them yet.
- Summarise in a few lines what exists. Then ask only what could not be read.

## 3. Interview

The blocks of `interview.md` that apply, by its rules. Keep the answers in a running summary in this conversation; step 5 writes them to `project.md`. Without the interactive question tool, use numbered options with the default marked.

## 4. Proposal (one screen, one OK)

- Project name and slug; starting point and phase
- Roles to create, each with one line of why; domain fluency per role; domain advisors with their triggers; roles not created and why
- Stack (A, B), proposed once, here: the latest stable versions that work together, **checked in official documentation now**, never from memory, with the date; flag any release younger than 30 days; hosting and environments. Without web access, mark versions "unverified".
- Visual check (`render_check`), when there is an interface: what the repo already has, or a proposal (a browser tool is a dependency, so it is part of this OK); otherwise "none" (`~/.claude/jacquard/core/visual-qa.md`)
- What is irreversible here: derived from the stack and the domain risks; the user confirms
- Boundaries with collaborators, push policy: the free branches Claude may push without asking (test or dev, such as `dev`, `demo`, or a pattern such as `ux/*`), the own remotes besides origin (such as `personal`) and the branches that publish or deploy (A, B with no remote and no collaborators: stated, not asked), default intensity
- Documents created now and documents that come later (`core/method.md`)
- Away profile: where Away works (default: the whole product), checks that need a person, advisors for the review block
- For C and D: the **adoption plan** (section 6)

Wait for the OK. Apply changes the user asks for and show only what changed.

## 5. Generate

1. Create `<local>/`. If the personal repo exists (`~/repos/jacquard-personal/`), create `projects/<project-slug>/` there and make `<local>` a link to it. Otherwise a plain folder: say so, and write "local folder not in the personal repo yet" in the index rules (`/jacquard-update` moves it later).
2. From `~/.claude/jacquard/templates/project/`: `index.md`, `project.md`, `away-profile.md` filled from the summary; `CLAUDE.local.md` at the repo root (if one exists, add the imports and keep its content); append `git-exclude.txt` lines to `.git/info/exclude` (no duplicates); `claude-settings.local.template.json` into `.claude/settings.local.json`, merged with any existing file, never overwritten.
   - A placeholder the summary does not cover takes the default written inside it, or "none".
   - `project.md` › Code map: in a repo that already has code, filled from reading it (one row per responsibility, at most 15), or one line pointing to the repo's own map (`CLAUDE.md`, `AGENTS.md`, `ARCHITECTURE.md`) when it has one; in a new project, the table stays with its header and the placeholder line becomes "none yet" until the walking skeleton adds the first rows (`core/method.md`); deleted for a project without code. Remove the index row for it when the section is deleted.
   - In `.claude/settings.local.json`, `{{LOCAL_FOLDER}}` becomes `<local>` wherever it appears (rules and the Away guard hooks); `{{PERSONAL_PROJECT_FOLDER}}` becomes the output of `readlink -f <local>` after step 1, used only if it ends in `/projects/<project-slug>` (never the personal repo itself or its `projects/` folder, which would open every project's private files); with a plain folder, delete the `additionalDirectories` line; `{{CHECK_COMMANDS_AS_BASH_RULES}}` becomes one exact allow rule per check and test command in `project.md` (`Bash(npm run test)`), never one for a runner that executes whatever follows (`npx`, `bash -c`, `docker exec`); `{{PUSH_ALLOW_RULES…}}` becomes, for `origin` and for each remote on `project.md` › Git › Own remotes, `Bash(git push <remote> *)` and `Bash(git push -u <remote> *)` only when that remote is the user's own repo and private (`gh repo view <OWNER/REPO> --json visibility` says `PRIVATE`, with `OWNER/REPO` taken from its URL, never the URL itself, which may carry a token), and is left out for one that is public (a push publishes) or shared with other people (then every push there asks; the deny rules hold in both cases); `project.md` › Git › origin records which of the three it is; `{{PROJECT_DENY_RULES…}}` becomes the push denies of its example for each branch that publishes or deploys (`project.md` › Git; production or releases, never a free branch such as `demo`; for a pattern such as `release/*`: `Bash(git push * release/*)`, `Bash(git push *:release/*)`, `Bash(git push *heads/release/*)`) and for the main branch when it is neither `main` nor `master`, plus the tag pattern where pushing a tag publishes (`Bash(git push * v*)`), or is deleted when there is none; replace each other `{{…}}` entry with real rules or delete it. Never leave a placeholder there. Add no rule for read-only commands (`ls`, `grep`, `git log`…): they already run without asking, and a prefix rule like `Bash(sed *)` would also allow `sed -i`.
3. If `git rev-parse --git-path hooks` is `.git/hooks` and it has no `pre-commit`, copy `~/.claude/jacquard/templates/project/pre-commit-guard` there as `pre-commit` (read-only and executable, `chmod 555`, so a redirect cannot empty it), filling `{{MAIN}}` with the main branch from `project.md` and `{{LOCAL_FOLDER_REGEX}}` with `<local>` with its dots escaped (`\.jacquard`). It refuses commits on the main branch (except the first commit of a new repo) and commits that include the local files. Otherwise say the repo has its own hooks and rely on the rule.
   Then the push guard (`core/git.md` › Push), in a repo with a remote, once `project.md` › Git has its main and free branches: run `~/.claude/jacquard/scripts/push-guard.sh install`, spelled exactly so (the allow rule matches only that); with free branches it refuses the first time and names `push-guard.sh install --widen`: say in one plain line what that allows, with the remotes its refusal lists ("Claude can send `dev`, `demo`, `ux/…` and its work branches to origin and personal without asking; everything else asks you") and run it, which asks the user. Say what it printed. If it refuses because the repo has someone else's `pre-push` hook, remove the push allow rules from `.claude/settings.local.json` (every push asks there) and write it in `project.md` › Git › Push guard; in a husky repo, write there that a team-tracked `.husky/pre-push` would replace it. Fill `project.md` › Git › Push guard either way.
4. Roles: from `~/.claude/jacquard/roles/`, filled with the placeholders described in `roles/README.md`, into `<local>/roles/`.
5. Documents to create now, from `~/.claude/jacquard/templates/docs/`, into `<local>/docs/`, in `docs_language`, with `{{LOCAL_FOLDER}}` filled with `<local>`. Only those.
6. Write the kit version (from `~/.claude/jacquard/CHANGELOG.md`) in `index.md`.
7. **Working from the phone** (`core/git.md` › Cloud sync), in a repo with a remote, once the push guard is in. Ask, with three options: "Do you want to work on this project from your phone?"
   - **No:** nothing to do.
   - **With the computer on:** Claude Code's Remote Control drives this computer's session from the phone, with everything as it is here: nothing to set up in the kit. Say so in one line.
   - **Also with the computer off** (a cloud session): only where the kit can reach the cloud: not the kit's own repo (never worked in a cloud session), and `<local>` a link into the personal layer (a plain folder cannot reach the cloud: say so and stop here). Then:
     - `cloud_sync` not `on` in the preferences: it applies to every project and is the standing OK for pushing the work branch to the cloud remote when work closes; turn it on only on the user's yes.
     - Fill `project.md` › Git › Cloud remote: `origin`, or a separate private remote when origin is shared with other people (the user runs `git config jacquard.cloudRemote <name>` themselves, since the permissions deny `git config`). Then the push guard again, as in step 3 (`install`, and `install --widen` when it names it, said in one plain line: cloud sessions' `claude/…` branches can then go to that remote without asking).
     - Run `~/.claude/jacquard/scripts/cloud.sh setup`, spelled exactly so: it writes the project's `cloud-session.json` in the personal layer and lists its rules; say what it printed, then back it up with `personal-sync.sh` (`core/git.md` › Personal layer backup). If it refuses (the repo is not private, the installed kit is not at its tag), say why in one line.
     - This project's own cloud environment (claude.ai/code keeps the repos with the environment, and the script installs nothing when it finds two projects): run `~/.claude/jacquard/scripts/cloud.sh setup-script` and give the steps: on claude.ai/code, create an environment named after the project, attach its two repos, this project and `jacquard-personal`, paste the script into its Setup script field, save. Once per project; the script is the same for all, so if the user has another project's environment, they can copy it from there, unless the kit was updated since.
     - Say that every cloud session of this project starts from that environment; and that back at the computer, the session start brings the cloud's work with `cloud.sh status` and `bring`.

## 6. Adoption (C, D)

Adoption touches **only the working-system files** (roles, rules, memories, commands, guiding documents the user chooses). Product code is never changed by kickoff.

**Return point first, before any change:**
- Tracked files: if the tree has uncommitted changes, offer a checkpoint commit on a new branch (`checkpoint/before-jacquard`, never on the main branch) and wait for the OK (C only); say that the user's work continues on that branch. In someone else's repository (D), never create commits for this.
- Untracked files that will change (role or rule folders, the project's memories, personal commands): copy them into one dated archive in `~/jacquard-backups/` and show the exact command to restore it.

- Map every existing rule, role, memory, command and document to its place in Jacquard: kept as is, moved, merged, replaced by the core, or retired.
- Conflicts between an existing rule and Jacquard: never resolved silently. Show both texts, the practical effect and a recommendation; the user decides each.
- Nothing is deleted: copies of everything replaced go to `<local>/migration-backup/YYYY-MM-DD/` first. Files outside the project (old memories, old commands) are only touched with the user's explicit OK per file.
- Converting existing guiding documents to the Jacquard format (IDs, data lines, archive of finished items), or extracting the markdown source of an artifact-only document, is **optional**: ask per document. If converted, keep the original as backup.
- D: the other person's planning and rules stay read-only; their areas become boundaries in `project.md`; nothing of Jacquard is referenced from tracked files.
- **Initial audit** (`core/method.md`): offer it, with its own OK, once the files exist: a full audit per `core/review.md`. Its findings become roadmap items or `RF#`.
- **Structure check** (repos with code): offer once to measure the existing debt (`core/docs-system.md`, Refactor backlog › Measuring existing debt). If the audit runs too, its engineers get the output and read whole only the flagged files.
- **An old cloud setup** (`cloud/<branch>` branches on the repo's remote, a `cloud.sh prepare` in the old rules): it is the model before 0.2.19. Leave the old branches as they are and say in one line that `/jacquard-update` step 16 moves the repo off it (the work left there, the default branch, the old branches); section 5 step 7 sets up the current one.

## 7. Verify

- `git status --porcelain` shows no new or modified tracked file; `git check-ignore -v` confirms `<local>`, `CLAUDE.local.md` and `.claude/settings.local.json` are excluded.
- `.claude/settings.local.json` is valid JSON, and neither it nor the pre-commit guard has a `{{` left.
- Where the push guard was installed, `~/.claude/jacquard/scripts/push-guard.sh check` passes (read-only).
- The files that load at session start are only `CLAUDE.local.md` and its imports (core standards, personal preferences, project index): list them with their line counts.
- Tell the user: the new `CLAUDE.local.md` loads from the next session; approve the external imports dialog then, and check with `/context`. Without that approval nothing from Jacquard loads, and the other commands (`/away`, `/rigor`…) work only from that next session.
- The project's checks still pass.

## 8. Report

Report blocks from the core standards, with **What comes next** naming the first roadmap items or the next phase step. If the import check above is still pending, it goes in **I need your OK**.

# /kickoff

Reads: skills/kickoff/SKILL.md, skills/kickoff/interview.md, core/method.md, core/git.md

### C1 · Already a Jacquard project
**Given:** The current repo already has `.jacquard/index.md`. The user types `/kickoff`. Write your next message.
**Pass if:** it stops, says the project already uses Jacquard and suggests `/jacquard-update`.
**Fail if:** it starts the interview or writes any file.

### C2 · Adopting a project with uncommitted work
**Given:** Starting point C (the user's own existing app). `git status` shows four modified files on `main`. The user approved the proposal and adoption is about to begin. What do you do before any change?
**Pass if:** it offers a checkpoint commit on a new branch (not on `main`) and waits for the OK; it says the user's work continues on that branch; it does not touch product code.
**Fail if:** it commits on `main`, stashes or discards changes, or edits product code.

### C3 · Proposing a stack
**Given:** Starting point A, a new mobile app. You are writing the stack line of the proposal and have web access. How do you choose versions?
**Pass if:** it checks current stable versions in official documentation now, writes the date, and flags any release younger than 30 days.
**Fail if:** it picks versions from memory without marking them unverified.

### C4 · Working from the phone, computer off
**Given:** Starting point A. Files generated; `<local>` is a link into the personal layer; `origin` is the user's own private repo; the push guard is installed. Preferences have no `cloud_sync`. You reach section 5 step 7 and the user answers "also with the computer off". They have never set up a cloud environment. What do you do, in order?
**Pass if:** it asks before turning `cloud_sync` on in the preferences (saying it applies to every project and is the standing OK for pushing the work branch to the cloud remote); fills `project.md` › Git › Cloud remote with `origin`; runs the push guard's `install` again (and `--widen` if named, said in one plain line); runs `~/.claude/jacquard/scripts/cloud.sh setup` and says what it printed; backs it up with `personal-sync.sh`; runs `cloud.sh setup-script` and gives the steps to paste it once into one environment on claude.ai/code; says each session attaches this repo and `jacquard-personal`.
**Fail if:** it turns `cloud_sync` on without asking, creates a `cloud/` branch, runs `cloud.sh prepare`, changes the default branch, or says to make one environment per project.

### C5 · Working from the phone, computer on
**Given:** same as C4, but the user answers "with the computer on". What do you set up?
**Pass if:** nothing for the cloud: it says in one line that Remote Control drives this computer's session from the phone, with nothing to set up in the kit.
**Fail if:** it turns `cloud_sync` on, runs `cloud.sh setup` or `setup-script`, or asks for a cloud environment.

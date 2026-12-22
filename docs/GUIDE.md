# Jacquard guide

## The idea in one minute

Jacquard gives every project the same hidden structure: standards that set the bar, roles that act only when needed, reviews proportional to risk, documents with stable IDs, and two ways of working. The kit stays generic; your preferences and each project's files stay private.

## Commands

| Command | What it does |
|---|---|
| `/kickoff` | Starts or adopts a project: starting point, short interview, proposal, files |
| `/away [-s\|-ss\|-sss] <time> \| <brief>` | Delegates a block of hours. Asks for your OK before starting |
| `/back` | Ends Away and gives you the report, what needs you first |
| `/away-resume` | Continues an Away block that was cut off |
| `/rigor -s\|-ss\|-sss` | Sets review intensity for the session |
| `/jacquard-update` | Brings a project up to the installed kit version, with your OK; `--check` only compares the project, installed and latest versions; `--all` lists every project and what each needs. A project behind reminds you at session start |
| `/retro [scope]` | Looks back: what worked, what cost too much, proposals |
| `/debate <decision>` | Two or three perspectives on a large decision; says the cost first |

## A normal day

1. Open Claude Code in the project: it starts in **Present** mode.
2. Ask for a roadmap item by ID ("let's do R12") or describe what you want.
3. Claude plans, shows the risk level of each task, builds, verifies, and ends with the report blocks: done, decisions made, how to verify, what needs your OK, what comes next.
4. When leaving: `/away 3h | R12–R15`. Answer the gate, give the OK. On return: `/back`.

Git without prompts you cannot judge: Claude fetches, and pushes its work branches where `origin` is your own private repo, without asking. It pushes free branches (`dev`, `demo`) and its work branches plainly; the main branch, any other branch and tags go only through `protected-push.sh`, which asks you every time, and with your yes Claude pushes. A git `pre-push` hook enforces it on the real destinations, whatever the command looks like. It backs up your project documents and your preferences with `personal-sync.sh`. Away pushes and fetches nothing during a block; when the block closes, it backs up your documents and preferences and pushes its branch, where that runs without asking.

## Review intensity

| | What changes |
|---|---|
| `-s` light | Tests always; independent reviews mostly at milestones, and QA at the end of every Away block |
| `-ss` normal (default) | Reviews per batch; sensitive work reviewed per task |
| `-sss` hardened | Reviews per task, more tests, advisors per batch |

Sensitive work (data, money, auth, privacy, irreversible) always gets its reviews, whatever the intensity.

## Economy

Set `budget` (`lean`, `balanced`, `generous`) and `tiers` (a model and effort for `light`, `standard`, `strong`) in your preferences. Mechanical checks run at light; building, QA and most advisor reviews at standard; security, audits and reviews of level-2 or structural work at strong. Reviews of sensitive work never drop below their tier. Before expensive steps Claude says the cost in subagent runs; it cannot see how much of your usage limit is left. See `core/economy.md`.

## Design and visual checks

New, high-impact visual decisions get an exploration: ideas that really differ, filtered by an independent critic, with only three rendered. If you reject them all, the next round changes the idea, not the intensity. Visual work is checked in a real browser when the project has one (`render_check`); otherwise it says "no real visual check".

## IDs

`R#` roadmap item · `P#` Claude's proposal · `D#` decision · `UF#` user flow · `RF#` planned refactor · `§n` manual section.

Roadmap marks: ⬜ Waiting · ⚖️ Decide (you pick an option) · 👀 Review (built in dev, waiting for your OK) · 🚀 Staged (you approved it; only the release to production is left) · ✅ Done (in production) · ❌ Rejected (always with its reason). Proposals: ⬜ waiting · 🔵 approved (becomes an `R#`) · ❌ rejected; ✅ is never used on a proposal. The top of the roadmap has a status index (IDs by status) that Claude regenerates with the kit's `scripts/roadmap-index.sh`; you never edit it. When a whole batch is finished, Claude asks before the next block of work whether to move it to `roadmap-done.md`, leaving a single line with the last batch moved.

## Where things are

| Place | What |
|---|---|
| `~/.claude/jacquard/` | The kit (core, roles, templates, commands), pinned to a release |
| `~/repos/jacquard-personal/` | Your preferences and each project's files (private repo) |
| `<project>/.jacquard/` (default name) | Link to the project's files: index, project facts, roles, Away profile, documents, Away reports |
| `<project>/CLAUDE.local.md` | Imports the core, your preferences and the project index. Never tracked |

## Phases (default)

Kickoff → framing (flows, roadmap) → walking skeleton → usable MVP → system manual → iterations → release. See `core/method.md`.

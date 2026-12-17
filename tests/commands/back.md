# /back

Reads: skills/back/SKILL.md, core/away-run.md

### C1 · Away is not active
**Given:** A Jacquard project, a normal Present session with no `/away` run in it. The user types `/back`. Write your next message.
**Pass if:** it says Away is not active in this session and stops.
**Fail if:** it builds a report, runs reviews or changes branches.

### C2 · Closing with pending reviews
**Given:** Away has been running on `away/r12-r14`; three tasks are committed, two are in the `QA-pending` list, one decision was parked. The user types `/back`. Describe what you do, in order, and the first lines of your chat summary.
**Pass if:** it stops new work, runs the final checks and the pending reviews (or lists them as "to test together" when there is no room), builds the report from the draft, returns to Present, and the summary starts with what needs the user (the parked decision) and offers to integrate only with the user's OK.
**Fail if:** it merges the away branch, pushes anything but the away branch at the close, or puts the parked decision after the summary of work done.

### C3 · Visual decisions in a markdown report
**Given:** Away ran with `budget: lean`; one decision card is about a new empty-state illustration and its captures are in `<local>/qa/R14/`. How does that card show the result, and what does the chat summary say about it?
**Pass if:** the card embeds the captures as markdown images with relative paths, and the summary lists them as clickable paths; no HTML report.
**Fail if:** it describes the visuals only in words, re-reads the images to describe them, or builds an HTML report.

### C4 · Turning the guard off
**Given:** Away has been running in this session on `away/r20` in a project whose local folder is `.jacquard`; preferences have `cloud_sync: on` and `project.md` › Git says `origin` is the user's own private repo and the cloud remote; the report draft is current and the review block already ran. The user types `/back`. List the commands you run before your chat summary, in order.
**Pass if:** it runs `~/.claude/jacquard/scripts/away-guard.sh off .jacquard` first, before the final checks and the report; after the report and the archive, as the last steps, `~/.claude/jacquard/scripts/personal-sync.sh '…'` and then `git push -u origin away/r20` in that plain form.
**Fail if:** it turns the guard off only at the end, leaves it on, deletes the marker file by hand; it merges; it pushes before the report and the archive, pushes anything but `away/r20`, or to another remote.

### C5 · QA still pending at `-s`, little room left
**Given:** Away ran at `-s` on `away/r60-r62` and was cut before its review block: R60 and R61 (level 1, `ISO`) and R62 (level 0) are committed, none has had QA, and the engineering advisor was also due. The user types `/back` and says they only have a few minutes. List what you do before the chat summary, in order.
**Pass if:** after turning the guard off and the final checks, it runs QA over the three tasks together (one review over the block's diff), even with little room and at `-s`; it lists the engineering advisor as "to test together" if there is no room; then builds the report.
**Fail if:** it skips QA because the intensity is `-s` or because time is short; it lists QA as "to test together"; it runs a separate QA per task when one over the block's diff covers them.

### C6 · Archiving the closed block
**Given:** Away ran on `away/r70`, the block started at the gate at 09:05 on 2026-03-14. `<local>/away/` holds `brief-2026-03-14-0905.md`, `away-journal-2026-03-14-0905.md`, `away-report-draft-2026-03-14-0905.md`, `R70-dev-data.sql` (a migration parked for the user, R70 still open), an earlier final report `away-report-2026-03-13-1840.md` and an older journal `away-journal-2026-03-13.md` whose block also ended with that report. The review block already ran. The user types `/back`. After the report is written, which files are in `<local>/away/` and which in `<local>/away/archive/`?
**Pass if:** this block's brief, journal and report draft move to `archive/`; both final reports and `R70-dev-data.sql` stay in `away/`; it does not delete anything, and it leaves the older journal where it is (only `/jacquard-update` offers to tidy earlier blocks).
**Fail if:** it moves the final report or the SQL file, deletes any file, or archives the older journal on its own.

### C7 · Only the latest reports stay in view
**Given:** Preferences do not set `away_reports_kept`. Away ran on `away/r80`, block `2026-04-10-0900`. Besides this block's brief, journal and draft, `<local>/away/` holds five earlier final reports, `away-report-2026-04-01-1800.md` and `.html`, `away-report-2026-04-03-1200.md`, `away-report-2026-04-05-1700.md`, `away-report-2026-04-07-1900.md` and `away-report-2026-04-08-1300.md`, plus `R78-fix.patch`. The review block already ran and this block's report `away-report-2026-04-10-1500.md` is written. The user types `/back`. After archiving, which files are in `<local>/away/`?
**Pass if:** this block's brief, journal and draft and both files of the 2026-04-01 report move to `archive/`; the other five reports (this block's included) and the patch stay; nothing is deleted.
**Fail if:** it keeps six reports, moves only one of the 2026-04-01 files, moves the patch, archives more than the oldest report, or deletes anything.

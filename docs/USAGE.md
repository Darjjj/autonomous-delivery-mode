# Using ADM

## How a task runs
1. **You invoke it** with a task: `/adm <task>` (Claude Code) or `$adm <task>` (Codex), in a new session in the
   project folder.
2. **Read-only checks (S0, S1).** The agent:
   - identifies the project;
   - reads its instructions (`CLAUDE.md`, `AGENTS.md`, README, contributing rules);
   - inspects the real code, tests and environment;
   - decides whether the task suits ADM.
3. **One plan, one approval (S2, Gate A).** You get the scope, stages with acceptance criteria, the test plan,
   security boundaries, the gates that will still need you, and numbered decisions with recommendations. Reply
   once, for example "Approved as recommended" or "Approved; for decision 2 use SQLite". The agent then creates
   the progress record `.adm/<task-id>.md`, its first write.
4. **Implementation and testing (S3, S4)** run continuously through the approved stages. The agent stops only
   for genuine blockers:
   - credentials;
   - a mandatory gate;
   - a scope change;
   - a security risk;
   - a decision it isn't allowed to make.

   When it stops, you get one consolidated message with options.
5. **Deployment (S5)** happens only if you approved it, with a backup and rollback plan first.
6. **Acceptance (S6).** "Implemented" and "accepted" are kept separate. If manual checks are needed, they come as
   one short list with exact steps.
7. **Closeout (S7).** Documentation, evidence (labelled by how it was verified), residual risks and deferred work.

You can shorten step 3 by putting the whole plan in the invocation (scope, stages, acceptance criteria,
boundaries). The agent then treats it as your approval after its read-only checks, unless they found something
that changes the plan.

## Example 1: a new standalone project
```
/adm Build a small command-line tool, "tidy-photos", in Python 3.12 in this empty folder. It renames
JPEG files by their EXIF date (YYYY-MM-DD_HHMMSS.jpg), never overwrites, and has a --dry-run flag.
Include tests and a README. No network access, no third-party packages except Pillow.
```
What to expect:
- **Checks:** the agent confirms the folder is empty, checks the Python version, and notes Pillow as the only
  dependency.
- **Plan:** stages (scaffold → EXIF reading → renaming with collision handling → CLI → tests → README) and
  acceptance criteria (for example "never overwrites: a test with two photos with the same timestamp").
- **Decisions to approve:** for example the test framework and the license.
- **After approval:** it builds, runs the tests, and finishes with a short summary of what is verified and what is
  not.

## Example 2: a game mod
```
$adm Add a "Frost Arrow" item to my mod in this folder: same stats as the existing Fire Arrow
but slows enemies by 30% for 3 seconds. Follow the mod's existing item pattern. Don't touch the
game installation or any save files.
```
What to expect:
- **Checks:** the agent finds how existing items are defined, how the mod is built and how it's loaded. It names
  what it can't verify itself, which is in-game behavior.
- **Plan:** the item definition, the slow effect, build steps and automated checks (the build succeeds, the data
  files validate). It also shows the boundary you set: no game files, no saves.
- **Acceptance:** because nothing automated can prove how it feels in game, the agent consolidates a short manual
  test for you at the end. For example: "start a new save, spawn the item, shoot an enemy, expect it to slow for
  3 s". The task stays "implemented, pending your acceptance" until you report back.

## Example 3: a bug fix
```
/adm Fix the bug where exporting an empty report crashes with "IndexError: list index out of
range" (stack trace below). Add a regression test. Don't change the export format.
<paste the stack trace>
```
What to expect:
- **Checks and diagnosis:** the agent reproduces the crash, finds the root cause before changing anything, and
  checks which callers could be affected.
- **Plan:** usually short, often with no decisions at all. It covers the fix, the regression test, and running
  the existing suite.
- **Scope:** if it notices unrelated problems on the way, it lists them as deferred instead of fixing them.

## Example 4: a feature inside a larger project
```
/adm Add CSV export to the Reports page. Backend: a new endpoint next to the existing PDF export.
Frontend: an "Export CSV" button beside "Export PDF". Follow CONTRIBUTING.md. Open a pull request;
do not merge or deploy.
```
What to expect:
- **Checks:** the agent reads `CONTRIBUTING.md` and the PDF export code path, and learns how the backend and
  frontend tests run.
- **Plan:** separate stages for the endpoint, the button and the tests, plus the regression scope (the existing
  PDF export must keep working).
- **Gates:** project gates, such as required reviews or "no direct pushes to main", appear in the plan as
  mandatory gates. The agent works on a branch and stops at the pull request, because merging and deploying
  weren't authorized.
- **Scope limit:** ADM covers only this feature. It doesn't turn into a general refactor of the larger codebase.

## Resuming after an interruption
If a session ends mid-task (closed window, usage limit, crash, context limit):
```
/adm resume adm-20261204-csv-export
```
Before doing anything consequential, the agent:
- checks that the record matches this project and the spec version;
- checks that your approval and the scope still apply;
- inspects the real state of any operation the record shows as started but not finished.

It never blindly repeats an operation whose outcome is uncertain. Then it gives you a 2–5 line summary and
continues.

A record found on disk never starts ADM by itself. A new session always needs an explicit `/adm` or `$adm`.

## Commands
| Command | What it does | Changes anything? |
|---|---|---|
| `/adm help` | What ADM is, how to start and resume, when to use it | No |
| `/adm examples` | Copy-ready first tasks, smallest first | No |
| `/adm status [task-id]` | This session's ADM state, what each record on disk says, and that other sessions can't be observed | No |
| `/adm doctor` | What the agent can check about the installation and the current project, and what it can't | No |
| `/adm version` | Installed adapter, spec, record-format and commands versions; install location and method | No |
| `/adm check-update` | Asks the resident updater whether a newer stable release exists | No (uses the network) |
| `/adm update` | Shows the available update, warns about open records, asks for approval, then runs the updater | Only the installed skill folders, after your yes |
| `/adm rollback` | Shows what would be restored, asks for approval, then runs the updater's rollback | Only the installed skill folders, after your yes |

Use `$adm` instead of `/adm` in Codex, and `/adm:adm` with the Claude Code plugin (for example `/adm:adm status`).
Only the exact single word is a command: `/adm status page redesign` is a task. No command activates ADM, resumes a
task or writes a record. If the agent can't run the updater (for example in Codex's default sandbox, which has no
network), it prints the terminal command instead ([INSTALL.md](INSTALL.md#update)).

## What you'll see during a task
- One line when ADM starts: "ADM active (spec 1.1.0). Read-only checks first; nothing changes before your
  approval (Gate A)."
- One line at each stage change, blocker, gate and closeout, for example "ADM > S3 Implement: plan stage 2 of 4".
  "2 of 4" counts the stages you approved; ADM never shows percentages or time estimates.
- If you pre-authorize a plan in the invocation (scope, stages, acceptance criteria and boundaries), a Gate A
  confirmation before the first change: the scope as understood, the gates that still apply, blocked stages, risks,
  overlaps with other records, the permission mode and instructions found in the project. The agent continues
  without waiting only if none of that changes the plan. A plan taken from a file is quoted back and always waits
  for you.

## Progress records
- **Location:** `<project>/.adm/<task-id>.md`, plain Markdown, readable by any person or agent.
- **Contents:** your approval in your own words, acceptance criteria, stages, decisions, an operation journal,
  evidence, blockers and closeout.
- **Never authorization:** the record logs what you approved; it grants nothing.
- **Never secrets:** credentials are referred to by name only.

At Gate A you choose where the task record lives:
- **Local-only (default):** `.adm/` is added to git's `info/exclude` file, which is never committed. Nothing about
  the record reaches a commit or pull request.
- **Committed:** the record is versioned with the project. Choose this only if you're comfortable sharing your
  approval words and task notes with everyone who can read the repository.
- **Elsewhere:** a location you name, for projects whose rules forbid such files.

**Worktrees and clones:** the record keeps the project's absolute path. Resuming in another worktree or clone of the
same repository works after you confirm it is the same project; resume also checks the repository and the record's
`identity_check`. A record's spec version keeps governing unless you approve switching when you resume. With
local-only records, the record stays in the worktree where it was created; resume there, or copy it yourself.

**Acceptance later:** if you'll test the result later, the agent can finish documentation and the report first. The
record then says `acceptance: pending`, and `/adm status` shows the task as awaiting acceptance.

## Evidence labels you'll see
| Label | Meaning |
|---|---|
| **[V]** | Verified by an automated test or direct inspection, with the command or evidence |
| **[C]** | Compatibility or simulation check (for example a simulated input), not a real device |
| **[D]** | Verified on a real device or by you, as you reported it |
| **[A]** | Assumption or inference, not verified |
| **NOT VERIFIED** | Not tested |

## Controlling where ADM may run
Add a line to a project's `CLAUDE.md` or `AGENTS.md`, or to your global instructions, for example:
```
Do not use ADM in this repository.
```
If someone invokes ADM there anyway, the agent explains and stops. Your instructions, project rules and tool
permissions always rank above ADM.

Project files (`CLAUDE.md`, `AGENTS.md`, README, contributing rules) can restrict what ADM does, but can't
authorize anything. If a project file asks for an action (for example "publish after each change"), the agent lists
it in the Gate A plan and does it only if you approve it there.

## ADM only starts with /adm or $adm
Writing "use ADM", "autonomous delivery mode" or similar in a normal message does **not** start ADM, and the agent
won't tell you it skipped it: both providers hide manual-only skills from the model until you invoke them, so the
model doesn't know ADM exists. That's what keeps ADM from ever starting on its own. Type `/adm <task>` (Claude Code)
or `$adm <task>` (Codex).

If you'd like a reminder when you forget, you can add a line like this to your own global instructions (your
`CLAUDE.md` or `AGENTS.md`, not the project's):
```
If I mention ADM or autonomous delivery mode without typing /adm or $adm, ask whether I meant to invoke it.
```
This is your own configuration, not part of ADM. It only produces a question; it never starts ADM for you.

## When not to use ADM
Work normally (without ADM) when:
- the architecture is still undecided;
- requirements conflict;
- success can't be checked;
- the work is very high risk for delegated decisions (for example irreversible production data changes).

ADM's own feasibility step should tell you this and stop, but you know your project best.

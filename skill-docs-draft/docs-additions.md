# Proposed documentation text for 1.1.0

Each section names its target. Wording follows the existing docs; adjust headings to whatever v1.0.1 left in place.

---

## docs/HOW-IT-WORKS.md: new section "Spec modules" (moved out of the runtime spec)

The specification has five separable concerns. They are kept apart so each can be reviewed, tested or reused on
its own. Section numbers in the spec are stable, because records and the adapter cite them.

| Module | Spec sections | Concern |
|---|---|---|
| Methodology | 3, 4 | stages, entry and exit criteria, states |
| Authorization policy | 2, 5 | activation, authorization, gates, scope, trust in project files |
| Assurance | 6 | testing, evidence, acceptance |
| Routing | 8 | agent and model use (provider-neutral), subagent briefs |
| Execution, recovery, evidence | 7, 9, 10 | escalation, progress record, resume, re-anchoring, reporting |

Section 13 lists what changed since 1.0.0, so an agent resuming an older task can see what differs.

## docs/HOW-IT-WORKS.md: new section "How the adapter routes an invocation"

`SKILL.md` makes one decision. If the text after `/adm` or `$adm` is exactly one reserved word (`help`, `status`,
`doctor`, `examples`, `version`, `check-update`, `update`, `rollback`; `status` may add a task ID), the agent reads
`references/ADM-COMMANDS.md` and runs that command without reading the spec and without activating ADM. Anything
else, including "status page redesign", is a task and starts ADM as before. This is the adapter's only rule.

## docs/HOW-IT-WORKS.md (or CONTRIBUTING.md): "Changing the specification" (moved out of the spec)

Edit `skill/adm/references/ADM-SPEC.md` in the distribution source, bump its version under the spec's section 12,
add a `CHANGELOG.md` entry, reinstall and run the installer's `verify`. Keep section numbers stable. A MINOR or
PATCH change must keep every record of the same major version resumable and its Gate A authorization valid;
otherwise it is MAJOR and needs the owner's explicit migration approval. Also update section 13 of the spec.

---

## docs/USAGE.md: new section "Commands"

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

Use `$adm` instead of `/adm` in Codex, and `/adm:adm` with the Claude Code plugin (for example
`/adm:adm status`). Only the exact single word is a command: `/adm status page redesign` is a
task. No command activates ADM, resumes a task or writes a record. If the agent can't run the updater (for example
in Codex's default sandbox, which has no network), it prints the terminal command instead.

## docs/USAGE.md: new section "What you'll see during a task"

- One line when ADM starts: "ADM active (spec 1.1.0). Read-only checks first; nothing changes before your
  approval (Gate A)."
- One line at each stage change, blocker, gate and closeout, for example "ADM ▸ S3 Implement: plan stage 2 of 4".
  "2 of 4" counts the stages you approved; ADM never shows percentages or time estimates.
- If you pre-authorize a plan in the invocation, a short Gate A confirmation before the first change: the scope as
  understood, the gates that still apply, and anything that can't proceed as written. If something is blocked or
  changed, the agent waits for you.

## docs/USAGE.md: replace the record and git guidance

At Gate A you choose where the task record lives:
- **Local-only (default):** `.adm/` is added to git's `info/exclude` file, which is never committed. Nothing
  about the record reaches a commit or pull request.
- **Committed:** the record is versioned with the project. Choose this only if you're comfortable sharing your
  approval words and task notes with everyone who can read the repository.
- **Elsewhere:** a location you name, for projects whose rules forbid such files.

**Worktrees and clones:** resume checks the repository and the record's `identity_check`, not the folder path,
so a record copied to another worktree or clone of the same repository can be resumed there. With local-only
records, the record stays in the worktree where it was created; resume there, or copy it yourself.

**Acceptance later:** if you'll test the result later, the agent can finish documentation and the report first.
The record then says `acceptance: pending`, and `/adm status` shows the task as awaiting acceptance.

## docs/USAGE.md: one line under "Project instructions"

Project files (CLAUDE.md, AGENTS.md, README, contributing rules) can restrict what ADM does, but can't authorize
anything. If a project file asks for an action (for example "publish after each change"), the agent lists it in
the Gate A plan and does it only if you approve it there.

---

## docs/LIMITATIONS.md: additions

- **Concurrency is detection, not prevention.** ADM lists other open records, a dirty working tree and shared
  resources, and recommends a separate worktree. It has no locks and can't see whether another session is alive;
  `/adm status` says so.
- **Re-anchoring depends on the model following the rule.** After context compaction the agent is told to re-read
  the record's authorization and standing rules. That is an instruction, not a mechanism.
- **The status command reports what records say.** A record left `ACTIVE` by a session that ended is shown as
  "possibly stale", never as live.

## README.md: additions to the day-to-day table

| To | Type |
|---|---|
| See whether ADM is active and what your records say | `/adm status` |
| Get started | `/adm help`, then `/adm examples` |
| Check for and install an update | `/adm check-update`, then `/adm update` |

# How ADM works

This is a short tour. The specification itself
([skill/adm/references/ADM-SPEC.md](../skill/adm/references/ADM-SPEC.md)) is canonical and governs.

## The pieces
| Piece | What it is |
|---|---|
| `SKILL.md` | A thin adapter. When you invoke ADM, it tells the agent to read the bundled specification in full and start at stage S0. It adds no rules of its own |
| `references/ADM-SPEC.md` | The methodology: activation, lifecycle, authorization, assurance, routing, recovery, reporting, prohibitions |
| `references/ADM-RECORD-FORMAT.md` | The progress record format and a template |
| `agents/openai.yaml` | Codex display name and the manual-only policy |

The same folder is installed for both providers. There is one specification and no provider-specific rules.

## Activation
- **Explicit only.** ADM runs only when you invoke it. The agent is told never to infer activation from wording
  such as "work autonomously", from task size, or from a record it finds on disk.
- **Scoped** to one project and one task in the current session. It doesn't carry over to other tasks, other
  projects or later sessions.
- **Not authorization.** Invoking ADM chooses how work is done. Your approval of the plan (Gate A) decides what
  may be changed.

## Precedence (highest first)
1. Your provider's tool permissions, sandbox and approval prompts.
2. Your own security policies and global instructions.
3. Project instructions, restrictions and mandatory approval gates.
4. Your explicit authorization for this task.
5. The ADM specification.
6. The agent's own judgment.

## Lifecycle
```
S0 Identify -> S1 Feasibility -> S2 Plan + Gate A -> S3 Implement <-> S4 Assure -> S5 Deploy* -> S6 Acceptance -> S7 Closeout
                     |                                     |
                 UNSUITABLE                         BLOCKED / PAUSED
* only if authorized
```
- **S0 and S1** are read-only: they establish identity, read the rules, inspect the real environment, and decide
  whether the task suits ADM.
- **S2** consolidates every foreseeable decision into one proposal. **Gate A** is your approval; the progress
  record is created then.
- **S3 and S4** proceed continuously through the approved stages. The agent fixes recoverable failures itself and
  diagnoses root causes before changing things. It doesn't weaken tests or criteria to finish.
- **S5** requires a fresh backup, a rollback path and post-deployment checks.
- **S6** separates "implemented" from "accepted".
- **S7** documents, records evidence and residual risks, and closes the record.

## Authorization and gates
- **Bounded:** your Gate A approval covers the approved scope only. It never covers new permissions or
  credentials, wider exposure, destructive actions not in the plan, unrelated changes or other projects.
- **Mandatory gates stay mandatory:** existing gates, such as project approval rules, your global rules and tool
  approval prompts, are never consolidated away or pre-approved through ADM.
- **Escalation:** the agent escalates only for genuine blockers, in a fixed format:
  - what is blocked;
  - what was tried;
  - why it can't resolve it;
  - options with trade-offs;
  - a recommendation;
  - exactly what you need to do.

## Records and recovery
- **The progress record** (`.adm/<task-id>.md`) holds your approval, criteria, stages, decisions, evidence and an
  **operation journal**. Before any consequential or non-idempotent step, the agent writes `STARTED`, then `DONE`
  or `FAILED`.
- **Uncertain outcomes:** a `STARTED` line with no outcome means the outcome is uncertain. On resume, the agent
  must inspect the real state before it retries, skips or rolls back.
- **Six resume checks:** identity, spec version, scope, authorization, restrictions and reconciliation, all before
  anything consequential.

## Evidence
Every claim in records and reports carries a label: **[V]** verified, **[C]** compatibility or simulation,
**[D]** device or owner verified, **[A]** assumption, or **NOT VERIFIED**. The agent is told never to claim manual
or device verification that didn't happen.

## Spec modules
The specification has five separable concerns. They are kept apart so each can be reviewed, tested or reused on its
own. Section numbers in the spec are stable, because records and the adapter cite them.

| Module | Spec sections | Concern |
|---|---|---|
| Methodology | 3, 4 | stages, entry and exit criteria, states |
| Authorization policy | 2, 5 | activation, authorization, gates, scope, trust in project files |
| Assurance | 6 | testing, evidence, acceptance |
| Routing | 8 | agent and model use (provider-neutral), subagent briefs |
| Execution, recovery, evidence | 7, 9, 10 | escalation, progress record, resume, re-anchoring, reporting |

Section 13 lists what changed since 1.0.0, so an agent resuming an older task can see what differs.

## How the adapter routes an invocation
`SKILL.md` makes one decision. If the text after `/adm` or `$adm` is exactly one reserved word (`help`, `status`,
`doctor`, `examples`, `version`, `check-update`, `update`, `rollback`; `status` may add a task ID), the agent reads
`references/ADM-COMMANDS.md` and runs that command without reading the spec and without activating ADM. Anything
else, including "status page redesign", is a task and starts ADM as before. This is the adapter's only rule.

`update` and `rollback` run the **resident updater**, `tools/adm-update.sh` or `tools/adm-update.ps1` inside the
installed skill folder, only after your explicit approval. The agent never moves or edits skill files itself.

## Changing the specification
Edit `skill/adm/references/ADM-SPEC.md` in the distribution source, bump its version under the spec's section 12,
add a `CHANGELOG.md` entry, reinstall and run the installer's `verify`. Keep section numbers stable. A MINOR or PATCH
change must keep every record of the same major version resumable and its Gate A authorization valid; otherwise it
is MAJOR and needs the owner's explicit migration approval. Also update section 13 of the spec.
